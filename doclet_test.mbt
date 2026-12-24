///|
fn sample_users() -> @doclet.Collection {
  let users = @doclet.new_collection("users")
  let _ = users.insert_many([
    @doclet.Doc([
      ("name", @doclet.Str("Ada")),
      ("age", @doclet.Int(36)),
      ("city", @doclet.Str("London")),
      ("tags", @doclet.Arr([@doclet.Str("math"), @doclet.Str("code")])),
      (
        "address",
        @doclet.Doc([("zip", @doclet.Str("E1")), ("country", @doclet.Str("UK"))]),
      ),
    ]),
    @doclet.Doc([
      ("name", @doclet.Str("Bo")),
      ("age", @doclet.Int(28)),
      ("city", @doclet.Str("Beijing")),
      ("tags", @doclet.Arr([@doclet.Str("code")])),
      (
        "address",
        @doclet.Doc([
          ("zip", @doclet.Str("100000")),
          ("country", @doclet.Str("CN")),
        ]),
      ),
    ]),
    @doclet.Doc([
      ("name", @doclet.Str("Cy")),
      ("age", @doclet.Int(41)),
      ("city", @doclet.Str("Beijing")),
      ("tags", @doclet.Arr([@doclet.Str("music")])),
    ]),
  ])
  users
}

///|
test "crud and auto id" {
  let users = sample_users()
  debug_inspect(users.count(), content="3")
  let ada = users.find_one(@doclet.Doc([("name", @doclet.Str("Ada"))])).unwrap()
  debug_inspect(ada.get_field("_id").unwrap().to_json(), content="\"1\"")
  debug_inspect(
    users.count_documents(@doclet.Doc([("city", @doclet.Str("Beijing"))])),
    content="2",
  )
  debug_inspect(
    users.delete_many(@doclet.Doc([("city", @doclet.Str("London"))])),
    content="1",
  )
  debug_inspect(users.count(), content="2")
}

///|
test "mql operators" {
  let users = sample_users()
  let range = @doclet.Doc([
    ("age", @doclet.Doc([("$gte", @doclet.Int(30)), ("$lt", @doclet.Int(40))])),
  ])
  debug_inspect(users.count_documents(range), content="1")
  let either = @doclet.Doc([
    (
      "$or",
      @doclet.Arr([
        @doclet.Doc([("city", @doclet.Str("London"))]),
        @doclet.Doc([("age", @doclet.Doc([("$gt", @doclet.Int(40))]))]),
      ]),
    ),
  ])
  debug_inspect(users.count_documents(either), content="2")
  let in_op = @doclet.Doc([
    (
      "city",
      @doclet.Doc([
        ("$in", @doclet.Arr([@doclet.Str("London"), @doclet.Str("Paris")])),
      ]),
    ),
  ])
  debug_inspect(users.count_documents(in_op), content="1")
  let ne = @doclet.Doc([
    ("city", @doclet.Doc([("$ne", @doclet.Str("Beijing"))])),
  ])
  debug_inspect(users.count_documents(ne), content="1")
  let exists = @doclet.Doc([
    ("address", @doclet.Doc([("$exists", @doclet.Bool(true))])),
  ])
  debug_inspect(users.count_documents(exists), content="2")
  let and_op = @doclet.Doc([
    (
      "$and",
      @doclet.Arr([
        @doclet.Doc([("city", @doclet.Str("Beijing"))]),
        @doclet.Doc([("age", @doclet.Doc([("$lt", @doclet.Int(30))]))]),
      ]),
    ),
  ])
  debug_inspect(users.count_documents(and_op), content="1")
}

///|
test "nested path and array semantics" {
  let users = sample_users()
  debug_inspect(
    users.count_documents(@doclet.Doc([("address.country", @doclet.Str("CN"))])),
    content="1",
  )
  // array field: element equality
  debug_inspect(
    users.count_documents(@doclet.Doc([("tags", @doclet.Str("code"))])),
    content="2",
  )
  // whole-array equality
  debug_inspect(
    users.count_documents(
      @doclet.Doc([("tags", @doclet.Arr([@doclet.Str("music")]))]),
    ),
    content="1",
  )
}

///|
test "update operators" {
  let users = sample_users()
  let _ = users.update_one(
    @doclet.Doc([("name", @doclet.Str("Bo"))]),
    @doclet.Doc([
      ("$inc", @doclet.Doc([("age", @doclet.Int(1))])),
      ("$push", @doclet.Doc([("tags", @doclet.Str("go"))])),
      ("$set", @doclet.Doc([("address.city", @doclet.Str("Beijing"))])),
    ]),
  )
  let bo = users.find_one(@doclet.Doc([("name", @doclet.Str("Bo"))])).unwrap()
  debug_inspect(bo.get_field("age").unwrap().to_json(), content="\"29\"")
  debug_inspect(
    bo.get_path("address.city").unwrap().to_json(),
    content="\"\\\"Beijing\\\"\"",
  )
  let _ = users.update_many(
    @doclet.Doc([("city", @doclet.Str("Beijing"))]),
    @doclet.Doc([
      ("$pull", @doclet.Doc([("tags", @doclet.Str("code"))])),
      ("$unset", @doclet.Doc([("address.zip", @doclet.Int(1))])),
    ]),
  )
  let bo2 = users.find_one(@doclet.Doc([("name", @doclet.Str("Bo"))])).unwrap()
  debug_inspect(
    bo2.get_field("tags").unwrap().to_json(),
    content="\"[\\\"go\\\"]\"",
  )
  debug_inspect(bo2.get_path("address.zip") is None, content="true")
}

///|
test "index planner explain" {
  let users = @doclet.new_collection("people")
  for i = 0; i < 100; i = i + 1 {
    let _ = users.insert_one(
      @doclet.Doc([
        ("n", @doclet.Int(i)),
        ("city", @doclet.Str(if i % 10 == 0 { "A" } else { "B" })),
      ]),
    )
  }
  // no index yet: COLLSCAN examines everything
  let scan = users.explain(@doclet.Doc([("city", @doclet.Str("A"))]))
  debug_inspect(scan.stage, content="\"COLLSCAN\"")
  debug_inspect(scan.docs_examined, content="100")
  debug_inspect(scan.n_returned, content="10")
  let _ = users.create_index(["city"])
  let ix = users.explain(@doclet.Doc([("city", @doclet.Str("A"))]))
  debug_inspect(ix.stage, content="\"IXSCAN\"")
  debug_inspect(ix.index_name, content="\"city_1\"")
  debug_inspect(ix.docs_examined, content="10")
  debug_inspect(ix.n_returned, content="10")
}

///|
test "compound index leftmost prefix" {
  let users = sample_users()
  let name = users.create_index(["city", "age"])
  debug_inspect(name, content="\"city_1_age_1\"")
  // prefix equality + range on second field uses the index
  let plan = users.explain(
    @doclet.Doc([
      ("city", @doclet.Str("Beijing")),
      ("age", @doclet.Doc([("$gte", @doclet.Int(30))])),
    ]),
  )
  debug_inspect(plan.stage, content="\"IXSCAN\"")
  debug_inspect(plan.n_returned, content="1")
  // second field alone cannot use the compound index
  let plan2 = users.explain(@doclet.Doc([("age", @doclet.Int(28))]))
  debug_inspect(plan2.stage, content="\"COLLSCAN\"")
}

///|
test "json round trip" {
  let text = "{\"a\":[1,2.5,\"x\",true,null],\"b\":{\"c\":\"d\"}}"
  let value = @doclet.parse_json(text).unwrap()
  debug_inspect(value.to_json() == text, content="true")
  debug_inspect(@doclet.parse_json("{bad") is None, content="true")
  debug_inspect(@doclet.parse_json("[1,]") is None, content="true")
}

///|
test "persistence snapshot round trip" {
  let users = sample_users()
  let _ = users.create_index(["city", "age"])
  let storage = @doclet.new_memory_storage()
  users.save_to(storage)
  let restored = @doclet.load_from(storage, "users").unwrap()
  debug_inspect(restored.count(), content="3")
  debug_inspect(restored.index_names().length(), content="1")
  let plan = restored.explain(@doclet.Doc([("city", @doclet.Str("Beijing"))]))
  debug_inspect(plan.stage, content="\"IXSCAN\"")
  debug_inspect(plan.n_returned, content="2")
}

///|
test "value ordering across types" {
  debug_inspect(
    @doclet.compare_values(@doclet.Int(2), @doclet.Double(2.5)),
    content="-1",
  )
  debug_inspect(
    @doclet.values_equal(@doclet.Int(2), @doclet.Double(2.0)),
    content="true",
  )
  debug_inspect(@doclet.compare_values(Null, @doclet.Int(0)), content="-1")
  debug_inspect(
    @doclet.compare_values(@doclet.Str("a"), @doclet.Bool(true)),
    content="-1",
  )
}

///|
test "elemMatch on array of documents and scalars" {
  let orders = @doclet.new_collection("orders")
  let _ = orders.insert_many([
    @doclet.parse_json(
      "{\"customer\":\"Ada\",\"items\":[{\"sku\":\"a\",\"qty\":1},{\"sku\":\"b\",\"qty\":5}]}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"customer\":\"Bo\",\"items\":[{\"sku\":\"b\",\"qty\":2}]}",
    ).unwrap(),
  ])
  // same element must satisfy both sku and qty
  let both = @doclet.parse_json(
    "{\"items\":{\"$elemMatch\":{\"sku\":\"b\",\"qty\":{\"$gte\":3}}}}",
  ).unwrap()
  debug_inspect(orders.count_documents(both), content="1")
  let scalar = @doclet.new_collection("scores")
  let _ = scalar.insert_one(
    @doclet.parse_json("{\"name\":\"Cy\",\"scores\":[70,95]}").unwrap(),
  )
  let high = @doclet.parse_json(
    "{\"scores\":{\"$elemMatch\":{\"$gte\":90,\"$lt\":100}}}",
  ).unwrap()
  debug_inspect(scalar.count_documents(high), content="1")
  let none = @doclet.parse_json("{\"scores\":{\"$elemMatch\":{\"$gt\":100}}}").unwrap()
  debug_inspect(scalar.count_documents(none), content="0")
}

///|
test "find sort skip limit" {
  let users = sample_users()
  let by_age = users.find_with_options(@doclet.Doc([]), {
    sort_field: "age",
    sort_desc: false,
    skip: 0,
    limit: 0,
  })
  debug_inspect(
    by_age[0].get_field("name").unwrap().to_json(),
    content="\"\\\"Bo\\\"\"",
  )
  debug_inspect(
    by_age[2].get_field("name").unwrap().to_json(),
    content="\"\\\"Cy\\\"\"",
  )
  let page = users.find_with_options(
    @doclet.Doc([("city", @doclet.Str("Beijing"))]),
    { sort_field: "age", sort_desc: true, skip: 1, limit: 1, },
  )
  debug_inspect(page.length(), content="1")
  debug_inspect(
    page[0].get_field("name").unwrap().to_json(),
    content="\"\\\"Bo\\\"\"",
  )
  // count / $exists already existed; pin them here
  debug_inspect(users.count(), content="3")
  let has_address = @doclet.parse_json("{\"address\":{\"$exists\":true}}").unwrap()
  debug_inspect(users.count_documents(has_address), content="2")
}

///|
test "unique index conflict detection" {
  let users = sample_users()
  // city has duplicates already: unique index refused
  debug_inspect(users.create_unique_index(["city"]), content="\"\"")
  debug_inspect(users.create_unique_index(["name"]), content="\"name_1\"")
  let dup = @doclet.parse_json(
    "{\"name\":\"Ada\",\"age\":20,\"city\":\"Paris\"}",
  ).unwrap()
  debug_inspect(users.try_insert_one(dup) is None, content="true")
  debug_inspect(users.count(), content="3")
  let fresh = @doclet.parse_json(
    "{\"name\":\"Di\",\"age\":22,\"city\":\"Paris\"}",
  ).unwrap()
  debug_inspect(users.try_insert_one(fresh) is Some(_), content="true")
  debug_inspect(users.count(), content="4")
  // duplicate _id also rejected
  let dup_id = @doclet.parse_json("{\"_id\":1,\"name\":\"Ed\"}").unwrap()
  debug_inspect(users.try_insert_one(dup_id) is None, content="true")
}

///|
test "upsert inserts then updates" {
  let users = sample_users()
  let filter = @doclet.parse_json("{\"name\":\"Di\"}").unwrap()
  let update = @doclet.parse_json(
    "{\"$set\":{\"city\":\"Paris\"},\"$inc\":{\"visits\":1}}",
  ).unwrap()
  debug_inspect(users.upsert(filter, update), content="\"inserted\"")
  debug_inspect(users.count(), content="4")
  let di = users.find_one(filter).unwrap()
  debug_inspect(
    di.get_field("city").unwrap().to_json(),
    content="\"\\\"Paris\\\"\"",
  )
  debug_inspect(users.upsert(filter, update), content="\"updated\"")
  debug_inspect(users.count(), content="4")
  let di2 = users.find_one(filter).unwrap()
  debug_inspect(di2.get_field("visits").unwrap().to_json(), content="\"2\"")
}

///|
test "aggregate group by count sum avg" {
  let users = sample_users()
  let groups = users.aggregate_group("city", "age")
  debug_inspect(groups.length(), content="2")
  // sorted by group key in the value total order
  // (MoonBit string order: shorter first, then lexicographic)
  debug_inspect(
    groups[0].get_field("_id").unwrap().to_json(),
    content="\"\\\"London\\\"\"",
  )
  debug_inspect(
    groups[0].get_field("count").unwrap().to_json(),
    content="\"1\"",
  )
  debug_inspect(
    groups[1].get_field("_id").unwrap().to_json(),
    content="\"\\\"Beijing\\\"\"",
  )
  debug_inspect(
    groups[1].get_field("count").unwrap().to_json(),
    content="\"2\"",
  )
  debug_inspect(groups[1].get_field("sum").unwrap().to_json(), content="\"69\"")
  debug_inspect(
    groups[1].get_field("avg").unwrap().to_json(),
    content="\"34.5\"",
  )
  let counts_only = users.aggregate_group("city", "")
  debug_inspect(counts_only[0].get_field("sum") is None, content="true")
}

///|
test "unique index survives snapshot" {
  let users = sample_users()
  let _ = users.create_unique_index(["name"])
  let storage = @doclet.new_memory_storage()
  users.save_to(storage)
  let restored = @doclet.load_from(storage, "users").unwrap()
  let dup = @doclet.parse_json("{\"name\":\"Ada\"}").unwrap()
  debug_inspect(restored.try_insert_one(dup) is None, content="true")
}
