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
  debug_inspect(
    @doclet.compare_values(@doclet.Null, @doclet.Int(0)),
    content="-1",
  )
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

///|
fn doc_ids(docs : Array[@doclet.Value]) -> Array[Int32] {
  let ids : Array[Int32] = []
  for d in docs {
    match d.get_field("_id") {
      Some(@doclet.Int(id)) => ids.push(id)
      _ => ()
    }
  }
  ids.sort()
  ids
}

///|
test "binary search ixscan exact examined counters" {
  let col = @doclet.new_collection("metrics")
  for i = 0; i < 200; i = i + 1 {
    let _ = col.insert_one(
      @doclet.Doc([
        ("city", @doclet.Str("c\{i % 10}")),
        ("score", @doclet.Int(i)),
      ]),
    )
  }
  let _ = col.create_index(["city", "score"])
  // Equality prefix: 20 docs out of 200
  let eq_plan = col.explain(@doclet.Doc([("city", @doclet.Str("c3"))]))
  debug_inspect(eq_plan.stage, content="\"IXSCAN\"")
  debug_inspect(eq_plan.keys_examined, content="20")
  debug_inspect(eq_plan.docs_examined, content="20")
  debug_inspect(eq_plan.n_returned, content="20")
  // 0-match equality
  let miss_plan = col.explain(@doclet.Doc([("city", @doclet.Str("missing"))]))
  debug_inspect(miss_plan.stage, content="\"IXSCAN\"")
  debug_inspect(miss_plan.keys_examined, content="0")
  debug_inspect(miss_plan.docs_examined, content="0")
  debug_inspect(miss_plan.n_returned, content="0")
  // Single-sided range: c3 has scores 3,13,...,193 -> >= 150 gives 153,163,173,183,193 (5 docs)
  let s_plan = col.explain(
    @doclet.parse_json("{\"city\":\"c3\",\"score\":{\"$gte\":150}}").unwrap(),
  )
  debug_inspect(s_plan.stage, content="\"IXSCAN\"")
  debug_inspect(s_plan.keys_examined, content="5")
  debug_inspect(s_plan.docs_examined, content="5")
  debug_inspect(s_plan.n_returned, content="5")
  // Bounded range: 50 <= score < 100 in c3 -> 53,63,73,83,93 (5 docs)
  let b_plan = col.explain(
    @doclet.parse_json("{\"city\":\"c3\",\"score\":{\"$gte\":50,\"$lt\":100}}").unwrap(),
  )
  debug_inspect(b_plan.stage, content="\"IXSCAN\"")
  debug_inspect(b_plan.keys_examined, content="5")
  debug_inspect(b_plan.docs_examined, content="5")
  debug_inspect(b_plan.n_returned, content="5")
  // Impossible range: score >= 100 && score < 50
  let imp_plan = col.explain(
    @doclet.parse_json("{\"city\":\"c3\",\"score\":{\"$gte\":100,\"$lt\":50}}").unwrap(),
  )
  debug_inspect(imp_plan.stage, content="\"IXSCAN\"")
  debug_inspect(imp_plan.keys_examined, content="0")
  debug_inspect(imp_plan.docs_examined, content="0")
  debug_inspect(imp_plan.n_returned, content="0")
  // $in on first field (with duplicate value deduplicated)
  let in_plan = col.explain(
    @doclet.parse_json("{\"city\":{\"$in\":[\"c1\",\"c2\",\"c1\"]}}").unwrap(),
  )
  debug_inspect(in_plan.stage, content="\"IXSCAN\"")
  debug_inspect(in_plan.keys_examined, content="40")
  debug_inspect(in_plan.docs_examined, content="40")
  debug_inspect(in_plan.n_returned, content="40")
  // Flattened top-level $and uses compound bounded range
  let and_plan = col.explain(
    @doclet.parse_json(
      "{\"$and\":[{\"city\":\"c3\"},{\"score\":{\"$gt\":50}},{\"score\":{\"$lte\":93}}]}",
    ).unwrap(),
  )
  debug_inspect(and_plan.stage, content="\"IXSCAN\"")
  debug_inspect(and_plan.keys_examined, content="5")
  debug_inspect(and_plan.docs_examined, content="5")
  debug_inspect(and_plan.n_returned, content="5")
  // Empty $in examines nothing
  let empty_in = col.explain(
    @doclet.parse_json("{\"city\":{\"$in\":[]}}").unwrap(),
  )
  debug_inspect(empty_in.stage, content="\"IXSCAN\"")
  debug_inspect(empty_in.keys_examined, content="0")
  debug_inspect(empty_in.n_returned, content="0")
}

///|
test "multikey array index equivalence" {
  let make = fn() {
    let c = @doclet.new_collection("orders")
    let _ = c.insert_many([
      @doclet.parse_json(
        "{\"tags\":[\"a\",\"b\",\"a\"],\"items\":[{\"sku\":\"x\",\"qty\":1},{\"sku\":\"y\",\"qty\":5}]}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"tags\":[\"b\",\"c\"],\"items\":[{\"sku\":\"y\",\"qty\":2}]}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"tags\":[\"c\"],\"items\":[{\"sku\":\"z\",\"qty\":9}]}",
      ).unwrap(),
      @doclet.parse_json("{\"tags\":[],\"items\":[]}").unwrap(),
      @doclet.parse_json("{\"other\":1}").unwrap(),
    ])
    c
  }
  let scan_col = make()
  let ix_col = make()
  let _ = ix_col.create_index(["tags"])
  let _ = ix_col.create_index(["items.sku"])
  let _ = ix_col.create_index(["items.qty"])
  let queries = [
    "{\"tags\":\"a\"}", "{\"tags\":\"b\"}", "{\"tags\":{\"$in\":[\"a\",\"b\"]}}",
    "{\"tags\":[\"c\"]}", "{\"tags\":{\"$gte\":\"b\",\"$lt\":\"c\"}}", "{\"tags\":[]}",
    "{\"items.sku\":\"y\"}", "{\"items.sku\":{\"$in\":[\"x\",\"z\"]}}", "{\"items.qty\":{\"$gte\":5}}",
    "{\"tags\":null}",
  ]
  for q in queries {
    let filter = @doclet.parse_json(q).unwrap()
    let s = scan_col.explain(filter)
    let x = ix_col.explain(filter)
    debug_inspect(s.stage, content="\"COLLSCAN\"")
    debug_inspect(x.stage, content="\"IXSCAN\"")
    assert_eq(doc_ids(s.results), doc_ids(x.results))
    assert_eq(s.n_returned, x.n_returned)
  }
}

///|
test "drop_index idempotent create and unique upgrade" {
  let users = sample_users()
  debug_inspect(users.create_index([]), content="\"\"")
  debug_inspect(users.create_unique_index([]), content="\"\"")
  let n1 = users.create_index(["name"])
  let n2 = users.create_index(["name"])
  debug_inspect(n1 == n2, content="true")
  debug_inspect(users.index_names().length(), content="1")
  // Upgrade existing non-unique index to unique in place
  debug_inspect(users.create_unique_index(["name"]), content="\"name_1\"")
  debug_inspect(users.index_names().length(), content="1")
  let dup = @doclet.parse_json("{\"name\":\"Ada\"}").unwrap()
  debug_inspect(users.try_insert_one(dup) is None, content="true")
  debug_inspect(users.drop_index("missing_1"), content="false")
  debug_inspect(users.drop_index("name_1"), content="true")
  debug_inspect(users.index_names().length(), content="0")
  // After dropping unique index, duplicate insert succeeds
  debug_inspect(users.try_insert_one(dup) is Some(_), content="true")
  let plan = users.explain(@doclet.Doc([("name", @doclet.Str("Ada"))]))
  debug_inspect(plan.stage, content="\"COLLSCAN\"")
}

///|
test "delete_one insert_many count and update unique atomicity" {
  let col = @doclet.new_collection("items")
  let _ = col.create_unique_index(["code"])
  let inserted = col.insert_many([
    @doclet.parse_json("{\"code\":\"a\",\"n\":1}").unwrap(),
    @doclet.parse_json("{\"code\":\"b\",\"n\":2}").unwrap(),
    @doclet.parse_json("{\"code\":\"a\",\"n\":3}").unwrap(),
    @doclet.parse_json("{\"code\":\"c\",\"n\":4}").unwrap(),
  ])
  debug_inspect(inserted, content="3")
  debug_inspect(col.count(), content="3")
  // update_one unique conflict rejected
  debug_inspect(
    col.update_one(
      @doclet.parse_json("{\"code\":\"b\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"code\":\"a\"}}").unwrap(),
    ),
    content="0",
  )
  // update_one _id conflict rejected
  debug_inspect(
    col.update_one(
      @doclet.parse_json("{\"_id\":2}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"_id\":1}}").unwrap(),
    ),
    content="0",
  )
  // upsert conflict on update path
  debug_inspect(
    col.upsert(
      @doclet.parse_json("{\"code\":\"b\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"code\":\"a\"}}").unwrap(),
    ),
    content="\"conflict\"",
  )
  // update_many atomic conflict: all or nothing
  debug_inspect(
    col.update_many(
      @doclet.Doc([]),
      @doclet.parse_json("{\"$set\":{\"code\":\"same\"}}").unwrap(),
    ),
    content="0",
  )
  debug_inspect(
    col.count_documents(@doclet.parse_json("{\"code\":\"a\"}").unwrap()),
    content="1",
  )
  // Non-conflicting batch $inc shift succeeds on unique numeric index
  let nums = @doclet.new_collection("nums")
  let _ = nums.create_unique_index(["n"])
  let _ = nums.insert_many([
    @doclet.parse_json("{\"n\":1}").unwrap(),
    @doclet.parse_json("{\"n\":2}").unwrap(),
    @doclet.parse_json("{\"n\":3}").unwrap(),
  ])
  debug_inspect(
    nums.update_many(
      @doclet.Doc([]),
      @doclet.parse_json("{\"$inc\":{\"n\":1}}").unwrap(),
    ),
    content="3",
  )
  debug_inspect(
    nums.explain(@doclet.parse_json("{\"n\":4}").unwrap()).n_returned,
    content="1",
  )
  // delete_one removes only the first matching doc
  let dup_col = @doclet.new_collection("dups")
  let _ = dup_col.create_index(["k"])
  let _ = dup_col.insert_many([
    @doclet.parse_json("{\"k\":\"x\",\"v\":1}").unwrap(),
    @doclet.parse_json("{\"k\":\"x\",\"v\":2}").unwrap(),
  ])
  debug_inspect(
    dup_col.delete_one(@doclet.parse_json("{\"k\":\"x\"}").unwrap()),
    content="1",
  )
  debug_inspect(dup_col.count(), content="1")
  debug_inspect(
    dup_col
    .find_one(@doclet.parse_json("{\"k\":\"x\"}").unwrap())
    .unwrap()
    .get_field("v")
    .unwrap()
    .to_json(),
    content="\"2\"",
  )
  debug_inspect(
    dup_col.delete_one(@doclet.parse_json("{\"k\":\"none\"}").unwrap()),
    content="0",
  )
}

///|
test "incremental index update and snapshot id uniqueness" {
  let users = sample_users()
  let _ = users.create_index(["city", "age"])
  // Unindexed field update preserves index queries
  debug_inspect(
    users.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"note\":\"hi\"}}").unwrap(),
    ),
    content="1",
  )
  debug_inspect(
    users.explain(
      @doclet.parse_json("{\"city\":\"Beijing\",\"age\":28}").unwrap(),
    ).n_returned,
    content="1",
  )
  // Indexed field update moves entry cleanly
  debug_inspect(
    users.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"city\":\"Shanghai\",\"age\":30}}").unwrap(),
    ),
    content="1",
  )
  debug_inspect(
    users.explain(@doclet.parse_json("{\"city\":\"Beijing\"}").unwrap()).n_returned,
    content="1",
  )
  debug_inspect(
    users.explain(
      @doclet.parse_json("{\"city\":\"Shanghai\",\"age\":30}").unwrap(),
    ).n_returned,
    content="1",
  )
  // _id uniqueness works right after snapshot restore
  let storage = @doclet.new_memory_storage()
  users.save_to(storage)
  let restored = @doclet.load_from(storage, "users").unwrap()
  debug_inspect(
    restored.try_insert_one(
      @doclet.parse_json("{\"_id\":1,\"name\":\"Dup\"}").unwrap(),
    )
    is None,
    content="true",
  )
}

///|
test "wal logging recovery and checkpoint compaction" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("tasks")
  let _ = col.log_create_index(wal, ["owner"])
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json("{\"owner\":\"ada\",\"title\":\"t1\",\"done\":false}").unwrap(),
  )
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"_id\":10,\"owner\":\"bo\",\"title\":\"t2\",\"done\":false}",
    ).unwrap(),
  )
  let _ = col.log_update_one(
    wal,
    @doclet.parse_json("{\"title\":\"t1\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"done\":true}}").unwrap(),
  )
  let _ = col.log_delete_one(
    wal,
    @doclet.parse_json("{\"title\":\"t2\"}").unwrap(),
  )
  // Corrupt line is skipped safely during replay
  @doclet.WalStorage::append(wal, "tasks", "{not valid json")
  @doclet.WalStorage::append(wal, "tasks", "{\"op\":\"unknown_op\"}")
  let recovered = @doclet.recover_collection(storage, wal, "tasks")
  debug_inspect(recovered.count(), content="1")
  debug_inspect(recovered.index_names().length(), content="1")
  debug_inspect(
    recovered.explain(@doclet.parse_json("{\"owner\":\"ada\"}").unwrap()).stage,
    content="\"IXSCAN\"",
  )
  // next_id advanced past explicit _id 10
  let next = recovered
    .log_insert_one(
      wal,
      @doclet.parse_json("{\"owner\":\"cy\",\"title\":\"t3\"}").unwrap(),
    )
    .unwrap()
  debug_inspect(next.get_field("_id").unwrap().to_json(), content="\"11\"")
  // Checkpoint compacts WAL into snapshot
  recovered.checkpoint(storage, wal)
  debug_inspect(
    @doclet.WalStorage::read_all(wal, "tasks").length(),
    content="0",
  )
  let _ = recovered.log_drop_index(wal, "owner_1")
  let reloaded = @doclet.recover_collection(storage, wal, "tasks")
  debug_inspect(reloaded.count(), content="2")
  debug_inspect(reloaded.index_names().length(), content="0")
}

///|
test "json parser edge cases" {
  debug_inspect(@doclet.parse_json("{123:1}") is None, content="true")
  debug_inspect(@doclet.parse_json("{a\"b\":1}") is None, content="true")
  debug_inspect(@doclet.parse_json("1.2.3") is None, content="true")
  debug_inspect(@doclet.parse_json("1e2e3") is None, content="true")
  debug_inspect(@doclet.parse_json("1.") is None, content="true")
  debug_inspect(@doclet.parse_json("+1") is None, content="true")
  debug_inspect(@doclet.parse_json("1e+") is None, content="true")
  let sci = @doclet.parse_json("1.5e+2").unwrap()
  debug_inspect(
    @doclet.values_equal(sci, @doclet.Double(150.0)),
    content="true",
  )
  let esc = @doclet.parse_json("{\"s\":\"a\\/b\\bc\\fd\"}").unwrap()
  debug_inspect(
    esc.get_field("s").unwrap().to_json(),
    content="\"\\\"a/b\\\\bc\\\\fd\\\"\"",
  )
}

///|
test "query update and sort edge cases" {
  let users = sample_users()
  // $nor and $nin
  let nor_f = @doclet.parse_json(
    "{\"$nor\":[{\"city\":\"Beijing\"},{\"name\":\"Ada\"}]}",
  ).unwrap()
  debug_inspect(users.count_documents(nor_f), content="0")
  let nin_f = @doclet.parse_json("{\"city\":{\"$nin\":[\"Beijing\"]}}").unwrap()
  debug_inspect(users.count_documents(nin_f), content="1")
  // missing field matches $eq: null, does not match $lt
  debug_inspect(
    users.count_documents(
      @doclet.parse_json("{\"address\":{\"$eq\":null}}").unwrap(),
    ),
    content="1",
  )
  debug_inspect(
    users.count_documents(
      @doclet.parse_json("{\"address.zip\":{\"$lt\":\"999999\"}}").unwrap(),
    ),
    content="2",
  )
  // replacement update preserves _id
  let _ = users.update_one(
    @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
    @doclet.parse_json("{\"name\":\"Ada2\",\"city\":\"London\"}").unwrap(),
  )
  let ada2 = users
    .find_one(@doclet.parse_json("{\"name\":\"Ada2\"}").unwrap())
    .unwrap()
  debug_inspect(ada2.get_field("_id").unwrap().to_json(), content="\"1\"")
  // stable sort preserves insertion order on ties
  let ties = @doclet.new_collection("ties")
  let _ = ties.insert_many([
    @doclet.parse_json("{\"g\":1,\"tag\":\"first\"}").unwrap(),
    @doclet.parse_json("{\"g\":1,\"tag\":\"second\"}").unwrap(),
    @doclet.parse_json("{\"g\":1,\"tag\":\"third\"}").unwrap(),
  ])
  let sorted = ties.find_with_options(@doclet.Doc([]), {
    sort_field: "g",
    sort_desc: false,
    skip: 0,
    limit: 0,
  })
  debug_inspect(
    sorted[0].get_field("tag").unwrap().to_json(),
    content="\"\\\"first\\\"\"",
  )
  debug_inspect(
    sorted[2].get_field("tag").unwrap().to_json(),
    content="\"\\\"third\\\"\"",
  )
  // skip beyond length returns empty
  let empty = ties.find_with_options(@doclet.Doc([]), {
    sort_field: "g",
    sort_desc: false,
    skip: 10,
    limit: 5,
  })
  debug_inspect(empty.length(), content="0")
}

///|
test "standard dataset collscan vs ixscan equivalence" {
  let make = fn() {
    let c = @doclet.new_collection("dataset")
    for i = 0; i < 120; i = i + 1 {
      let city = if i % 4 == 0 {
        "Beijing"
      } else if i % 4 == 1 {
        "London"
      } else if i % 4 == 2 {
        "Tokyo"
      } else {
        "Paris"
      }
      let doc = if i % 6 == 0 {
        @doclet.Doc([
          ("city", @doclet.Str(city)),
          ("age", @doclet.Int(18 + i % 40)),
          (
            "tags",
            @doclet.Arr([@doclet.Str("t\{i % 5}"), @doclet.Str("t\{i % 3}")]),
          ),
        ])
      } else {
        @doclet.Doc([
          ("city", @doclet.Str(city)),
          ("age", @doclet.Int(18 + i % 40)),
          ("tags", @doclet.Arr([@doclet.Str("t\{i % 5}")])),
          ("profile", @doclet.Doc([("tier", @doclet.Int(i % 3))])),
        ])
      }
      let _ = c.insert_one(doc)
    }
    c
  }
  let scan_col = make()
  let ix_col = make()
  let _ = ix_col.create_index(["city", "age"])
  let _ = ix_col.create_index(["tags"])
  let _ = ix_col.create_index(["profile.tier"])
  let queries = [
    "{\"city\":\"Beijing\"}", "{\"city\":\"Beijing\",\"age\":{\"$gte\":25,\"$lte\":45}}",
    "{\"$and\":[{\"city\":\"London\"},{\"age\":{\"$gt\":20}},{\"age\":{\"$lt\":35}}]}",
    "{\"city\":{\"$in\":[\"Tokyo\",\"Paris\"]},\"age\":{\"$gte\":30}}", "{\"tags\":\"t2\",\"city\":\"Beijing\"}",
    "{\"profile.tier\":1,\"$or\":[{\"city\":\"Paris\"},{\"age\":{\"$lt\":22}}]}",
    "{\"profile.tier\":{\"$eq\":null}}", "{\"profile.tier\":{\"$lt\":2}}",
  ]
  for q in queries {
    let filter = @doclet.parse_json(q).unwrap()
    let s = scan_col.explain(filter)
    let x = ix_col.explain(filter)
    assert_eq(doc_ids(s.results), doc_ids(x.results))
    assert_eq(s.n_returned, x.n_returned)
  }
}
