///|
priv struct FeatRng {
  mut state : UInt32
}

///|
fn new_feat_rng(seed : UInt32) -> FeatRng {
  { state: if seed == 0 { 1 } else { seed }, }
}

///|
fn FeatRng::next_u32(self : FeatRng) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
fn FeatRng::next_int(self : FeatRng, limit : Int32) -> Int32 {
  (self.next_u32() % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn feat_sorted_sigs(docs : Array[@doclet.Value]) -> Array[String] {
  let out : Array[String] = []
  for d in docs {
    out.push(d.to_json())
  }
  out.sort()
  out
}

///|
test "projection include exclude nested and array elements" {
  let doc = @doclet.parse_json(
    "{\"_id\":1,\"name\":\"Ada\",\"age\":36,\"user\":{\"name\":\"a\",\"age\":10,\"secret\":\"s\"},\"items\":[{\"sku\":\"x\",\"qty\":2,\"cost\":5},{\"sku\":\"y\",\"qty\":4,\"cost\":8}]}",
  ).unwrap()
  // Inclusion mode keeps _id by default and omits missing fields
  let inc = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"user.name\":1,\"items.sku\":1,\"missing\":1}").unwrap(),
  )
  assert_eq(
    inc.to_json(),
    "{\"_id\":1,\"user\":{\"name\":\"a\"},\"items\":[{\"sku\":\"x\"},{\"sku\":\"y\"}]}",
  )
  // Inclusion mode with _id: 0 merges multiple fields on array elements
  let inc2 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":0,\"items.sku\":1,\"items.qty\":1}").unwrap(),
  )
  assert_eq(
    inc2.to_json(),
    "{\"items\":[{\"sku\":\"x\",\"qty\":2},{\"sku\":\"y\",\"qty\":4}]}",
  )
  // Exclusion mode drops _id, scalar, nested, and array element fields
  let exc = @doclet.project_document(
    doc,
    @doclet.parse_json(
      "{\"_id\":0,\"age\":0,\"user.secret\":0,\"items.cost\":0}",
    ).unwrap(),
  )
  assert_eq(
    exc.to_json(),
    "{\"name\":\"Ada\",\"user\":{\"name\":\"a\",\"age\":10},\"items\":[{\"sku\":\"x\",\"qty\":2},{\"sku\":\"y\",\"qty\":4}]}",
  )
  // _id-only inclusion and exclusion
  assert_eq(
    @doclet.project_document(doc, @doclet.parse_json("{\"_id\":1}").unwrap()).to_json(),
    "{\"_id\":1}",
  )
  assert_true(
    @doclet.project_document(doc, @doclet.parse_json("{\"_id\":0}").unwrap()).get_field(
      "_id",
    )
    is None,
  )
  // Missing-only inclusion with _id: 0 produces empty document
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"missing\":1,\"_id\":0}").unwrap(),
    ).to_json(),
    "{}",
  )
  // Empty/non-doc projection and non-doc input return input unchanged
  assert_eq(
    @doclet.project_document(doc, @doclet.Doc([])).to_json(),
    doc.to_json(),
  )
  assert_eq(
    @doclet.project_document(doc, @doclet.Null).to_json(),
    doc.to_json(),
  )
  assert_eq(
    @doclet.project_document(
      @doclet.Int(42),
      @doclet.parse_json("{\"a\":1}").unwrap(),
    ).to_json(),
    "42",
  )
}

///|
test "find_projected with sort skip limit before projection" {
  let users = @doclet.new_collection("proj_users")
  let _ = users.insert_many([
    @doclet.parse_json("{\"name\":\"Ada\",\"age\":36}").unwrap(),
    @doclet.parse_json("{\"name\":\"Bo\",\"age\":28}").unwrap(),
    @doclet.parse_json("{\"name\":\"Cy\",\"age\":41}").unwrap(),
    @doclet.parse_json("{\"name\":\"Di\",\"age\":31}").unwrap(),
  ])
  // Sort by age desc even though projection excludes age and _id
  let page = users.find_projected(
    @doclet.Doc([]),
    @doclet.parse_json("{\"_id\":0,\"name\":1}").unwrap(),
    options={ sort_field: "age", sort_desc: true, skip: 1, limit: 2, },
  )
  assert_eq(page.length(), 2)
  assert_eq(page[0].to_json(), "{\"name\":\"Ada\"}")
  assert_eq(page[1].to_json(), "{\"name\":\"Di\"}")
}

///|
test "aggregate pipeline match project unwind group sort skip limit count" {
  let notes = @doclet.new_collection("pipe_notes")
  let _ = notes.insert_many([
    @doclet.parse_json(
      "{\"status\":\"active\",\"tags\":[\"ai\",\"db\",\"moonbit\"]}",
    ).unwrap(),
    @doclet.parse_json("{\"status\":\"active\",\"tags\":[\"db\",\"moonbit\"]}").unwrap(),
    @doclet.parse_json("{\"status\":\"active\",\"tags\":[\"db\"]}").unwrap(),
    @doclet.parse_json("{\"status\":\"archived\",\"tags\":[\"ai\"]}").unwrap(),
    @doclet.parse_json("{\"status\":\"active\",\"tags\":[]}").unwrap(),
    @doclet.parse_json("{\"status\":\"active\"}").unwrap(),
    @doclet.parse_json("{\"status\":\"active\",\"tags\":null}").unwrap(),
    @doclet.parse_json("{\"status\":\"active\",\"tags\":\"solo\"}").unwrap(),
  ])
  let top_tags = notes.aggregate([
    @doclet.parse_json("{\"$match\":{\"status\":\"active\"}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$tags\"}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$tags\",\"count\":{\"$sum\":1}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"count\":-1,\"_id\":1}}").unwrap(),
    @doclet.parse_json("{\"$skip\":0}").unwrap(),
    @doclet.parse_json("{\"$limit\":2}").unwrap(),
    @doclet.parse_json("{\"$project\":{\"tag\":\"$_id\",\"count\":1}}").unwrap(),
  ])
  assert_eq(top_tags.length(), 2)
  assert_eq(top_tags[0].get_field("_id").unwrap().to_json(), "\"db\"")
  assert_eq(top_tags[0].get_field("count").unwrap().to_json(), "3")
  assert_eq(top_tags[1].get_field("_id").unwrap().to_json(), "\"moonbit\"")
  assert_eq(top_tags[1].get_field("count").unwrap().to_json(), "2")
  // preserveNullAndEmptyArrays keeps empty, missing, null, and scalar docs
  let preserved = notes.aggregate([
    @doclet.parse_json("{\"$match\":{\"status\":\"active\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$tags\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
    @doclet.parse_json("{\"$count\":\"total\"}").unwrap(),
  ])
  // 3 + 2 + 1 + 1 (empty) + 1 (missing) + 1 (null) + 1 (solo) = 10
  assert_eq(preserved.length(), 1)
  assert_eq(preserved[0].to_json(), "{\"total\":10}")
  // $count on empty stream yields []
  let empty_cnt = notes.aggregate([
    @doclet.parse_json("{\"$match\":{\"status\":\"none\"}}").unwrap(),
    @doclet.parse_json("{\"$count\":\"total\"}").unwrap(),
  ])
  assert_eq(empty_cnt.length(), 0)
}

///|
test "aggregate pipeline compound group id and accumulators" {
  let orders = @doclet.new_collection("pipe_orders")
  let _ = orders.insert_many([
    @doclet.parse_json(
      "{\"city\":\"BJ\",\"meta\":{\"tier\":1},\"amt\":10,\"tag\":\"a\"}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"city\":\"BJ\",\"meta\":{\"tier\":1},\"amt\":20,\"tag\":\"b\"}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"city\":\"BJ\",\"meta\":{\"tier\":1},\"amt\":15,\"tag\":\"a\"}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"city\":\"SH\",\"meta\":{\"tier\":2},\"amt\":\"na\",\"tag\":\"c\"}",
    ).unwrap(),
  ])
  let grouped = orders.aggregate([
    @doclet.parse_json(
      "{\"$group\":{\"_id\":{\"city\":\"$city\",\"tier\":\"$meta.tier\"},\"total\":{\"$sum\":\"$amt\"},\"avg\":{\"$avg\":\"$amt\"},\"min\":{\"$min\":\"$amt\"},\"max\":{\"$max\":\"$amt\"},\"first\":{\"$first\":\"$amt\"},\"last\":{\"$last\":\"$amt\"},\"allTags\":{\"$push\":\"$tag\"},\"uniqTags\":{\"$addToSet\":\"$tag\"},\"n\":{\"$count\":{}}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"_id.city\":1}}").unwrap(),
  ])
  assert_eq(grouped.length(), 2)
  let bj = grouped[0]
  assert_eq(
    bj.get_field("_id").unwrap().to_json(),
    "{\"city\":\"BJ\",\"tier\":1}",
  )
  assert_eq(bj.get_field("total").unwrap().to_json(), "45")
  assert_eq(bj.get_field("avg").unwrap().to_json(), "15")
  assert_eq(bj.get_field("min").unwrap().to_json(), "10")
  assert_eq(bj.get_field("max").unwrap().to_json(), "20")
  assert_eq(bj.get_field("first").unwrap().to_json(), "10")
  assert_eq(bj.get_field("last").unwrap().to_json(), "15")
  assert_eq(bj.get_field("allTags").unwrap().to_json(), "[\"a\",\"b\",\"a\"]")
  assert_eq(bj.get_field("uniqTags").unwrap().to_json(), "[\"a\",\"b\"]")
  assert_eq(bj.get_field("n").unwrap().to_json(), "3")
  let sh = grouped[1]
  assert_eq(sh.get_field("total").unwrap().to_json(), "0")
  assert_eq(sh.get_field("avg").unwrap().to_json(), "null")
  // Whole-collection _id: null and Int32 overflow promotion in $sum
  let big = @doclet.new_collection("big_sum")
  let _ = big.insert_many([
    @doclet.Doc([("v", @doclet.Int(2000000000))]),
    @doclet.Doc([("v", @doclet.Int(2000000000))]),
  ])
  let rolled = big.aggregate([
    @doclet.parse_json(
      "{\"$group\":{\"_id\":null,\"s\":{\"$sum\":\"$v\"},\"c\":{\"$count\":{}}}}",
    ).unwrap(),
  ])
  assert_eq(rolled.length(), 1)
  assert_true(rolled[0].get_field("s").unwrap() is @doclet.Double(_))
  assert_true(
    @doclet.values_equal(
      rolled[0].get_field("s").unwrap(),
      @doclet.Double(4000000000.0),
    ),
  )
  assert_eq(rolled[0].get_field("c").unwrap().to_json(), "2")
  // Empty input to $group returns []
  let empty = @doclet.new_collection("empty_grp")
  assert_eq(
    empty
    .aggregate([
      @doclet.parse_json("{\"$group\":{\"_id\":null,\"c\":{\"$count\":{}}}}").unwrap(),
    ])
    .length(),
    0,
  )
}

///|
test "aggregate pipeline first-stage match uses index and matches collscan" {
  let make = fn() {
    let c = @doclet.new_collection("agg_ix")
    for i = 0; i < 60; i = i + 1 {
      let city = if i % 3 == 0 {
        "BJ"
      } else if i % 3 == 1 {
        "SH"
      } else {
        "GZ"
      }
      let _ = c.insert_one(
        @doclet.Doc([
          ("city", @doclet.Str(city)),
          ("age", @doclet.Int(18 + i % 30)),
          ("score", @doclet.Int(i)),
        ]),
      )
    }
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["city", "age"])
  let pipes : Array[Array[@doclet.Value]] = [
    [
      @doclet.parse_json(
        "{\"$match\":{\"city\":\"BJ\",\"age\":{\"$gte\":25,\"$lt\":40}}}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"$group\":{\"_id\":\"$city\",\"s\":{\"$sum\":\"$score\"},\"c\":{\"$count\":{}}}}",
      ).unwrap(),
    ],
    [
      @doclet.parse_json(
        "{\"$match\":{\"$and\":[{\"city\":\"SH\"},{\"age\":{\"$gte\":20}}]}}",
      ).unwrap(),
      @doclet.parse_json("{\"$match\":{\"score\":{\"$lt\":35}}}").unwrap(),
      @doclet.parse_json("{\"$sort\":{\"score\":-1}}").unwrap(),
    ],
    [
      @doclet.parse_json(
        "{\"$match\":{\"$or\":[{\"city\":\"GZ\"},{\"age\":18}]}}",
      ).unwrap(),
      @doclet.parse_json("{\"$count\":\"n\"}").unwrap(),
    ],
  ]
  for pipe in pipes {
    assert_eq(
      feat_sorted_sigs(scan.aggregate(pipe)),
      feat_sorted_sigs(ix.aggregate(pipe)),
    )
  }
}

///|
test "sparse and sparse unique index semantics and persistence" {
  let col = @doclet.new_collection("sp_users")
  let _ = col.insert_many([
    @doclet.parse_json("{\"name\":\"Ada\",\"email\":\"a@x.com\"}").unwrap(),
    @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
    @doclet.parse_json("{\"name\":\"Cy\"}").unwrap(),
  ])
  // Non-sparse unique index fails because Bo and Cy both miss email
  assert_eq(col.create_unique_index(["email"]), "")
  // Sparse unique index succeeds!
  assert_eq(col.create_sparse_unique_index(["email"]), "email_1")
  // Another doc missing email succeeds
  assert_true(
    col.try_insert_one(@doclet.parse_json("{\"name\":\"Di\"}").unwrap())
    is Some(_),
  )
  // Duplicate non-missing email rejected
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"name\":\"Dup\",\"email\":\"a@x.com\"}").unwrap(),
    )
    is None,
  )
  // Explicit null IS indexed: first succeeds, second rejected
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"name\":\"N1\",\"email\":null}").unwrap(),
    )
    is Some(_),
  )
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"name\":\"N2\",\"email\":null}").unwrap(),
    )
    is None,
  )
  // Equality on non-null uses IXSCAN; equality on null safely falls back to COLLSCAN
  let p_hit = col.explain(
    @doclet.parse_json("{\"email\":\"a@x.com\"}").unwrap(),
  )
  assert_eq(p_hit.stage, "IXSCAN")
  assert_eq(p_hit.keys_examined, 1)
  assert_eq(p_hit.n_returned, 1)
  let p_null = col.explain(@doclet.parse_json("{\"email\":null}").unwrap())
  assert_eq(p_null.stage, "COLLSCAN")
  assert_eq(p_null.n_returned, 4) // Bo, Cy, Di, N1
  // Update missing -> add email -> change email -> unset email
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"email\":\"b@x.com\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.explain(@doclet.parse_json("{\"email\":\"b@x.com\"}").unwrap()).n_returned,
    1,
  )
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"email\":\"b2@x.com\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.explain(@doclet.parse_json("{\"email\":\"b@x.com\"}").unwrap()).n_returned,
    0,
  )
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$unset\":{\"email\":1}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.explain(@doclet.parse_json("{\"email\":\"b2@x.com\"}").unwrap()).n_returned,
    0,
  )
  // Old email is free for reuse
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"name\":\"NewB\",\"email\":\"b2@x.com\"}").unwrap(),
    )
    is Some(_),
  )
  // Snapshot and WAL preserve sparse flag and unique behavior
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let wcol = @doclet.new_collection("wsp")
  let _ = wcol.log_create_index(wal, ["email"], unique=true, sparse=true)
  let _ = wcol.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"A\"}").unwrap(),
  )
  let _ = wcol.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"B\"}").unwrap(),
  )
  let _ = wcol.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"C\",\"email\":\"c@x.com\"}").unwrap(),
  )
  let rec = @doclet.recover_collection(storage, wal, "wsp")
  assert_eq(rec.count(), 3)
  assert_true(
    rec.try_insert_one(@doclet.parse_json("{\"name\":\"D\"}").unwrap())
    is Some(_),
  )
  assert_true(
    rec.try_insert_one(
      @doclet.parse_json("{\"name\":\"E\",\"email\":\"c@x.com\"}").unwrap(),
    )
    is None,
  )
  rec.save_to(storage)
  let loaded = @doclet.load_from(storage, "wsp").unwrap()
  assert_true(
    loaded.try_insert_one(@doclet.parse_json("{\"name\":\"F\"}").unwrap())
    is Some(_),
  )
  assert_true(
    loaded.try_insert_one(
      @doclet.parse_json("{\"name\":\"G\",\"email\":\"c@x.com\"}").unwrap(),
    )
    is None,
  )
}

///|
test "sparse index differential fuzz collscan vs ixscan" {
  let rng = new_feat_rng(0x5FA95E42U)
  let scan = @doclet.new_collection("sp_scan")
  let ix = @doclet.new_collection("sp_ix")
  let _ = ix.create_sparse_index(["email"])
  let _ = ix.create_sparse_index(["opt_a", "opt_b"])
  let strs = ["a", "b", "c", "d", "e"]
  let rand_sp_doc = fn() {
    let fields : Array[(String, @doclet.Value)] = []
    let r = rng.next_int(10)
    if r < 4 {
      () // missing email
    } else if r == 4 {
      fields.push(("email", @doclet.Null))
    } else {
      fields.push(("email", @doclet.Str(strs[rng.next_int(5)])))
    }
    if rng.next_int(2) == 0 {
      if rng.next_int(4) == 0 {
        fields.push(
          (
            "opt_a",
            @doclet.Arr([
              @doclet.Int(rng.next_int(4)),
              @doclet.Int(rng.next_int(4)),
            ]),
          ),
        )
      } else {
        fields.push(("opt_a", @doclet.Int(rng.next_int(4))))
      }
    }
    if rng.next_int(2) == 0 {
      if rng.next_int(5) == 0 {
        fields.push(("opt_b", @doclet.Null))
      } else {
        fields.push(("opt_b", @doclet.Str(strs[rng.next_int(5)])))
      }
    }
    @doclet.Doc(fields)
  }
  for i = 0; i < 200; i = i + 1 {
    let d = rand_sp_doc()
    let _ = scan.insert_one(d)
    let _ = ix.insert_one(d)
  }
  // Mix a few updates and deletes
  for i = 0; i < 20; i = i + 1 {
    let f = @doclet.Doc([("email", @doclet.Str(strs[rng.next_int(5)]))])
    let u = if i % 2 == 0 {
      @doclet.Doc([("$unset", @doclet.Doc([("email", @doclet.Int(1))]))])
    } else {
      @doclet.Doc([
        ("$set", @doclet.Doc([("opt_a", @doclet.Int(rng.next_int(4)))])),
      ])
    }
    let _ = scan.update_one(f, u)
    let _ = ix.update_one(f, u)
  }
  let rand_q = fn() {
    match rng.next_int(10) {
      0 => @doclet.Doc([("email", @doclet.Str(strs[rng.next_int(5)]))])
      1 => @doclet.Doc([("email", @doclet.Null)])
      2 =>
        @doclet.Doc([
          (
            "email",
            @doclet.Doc([
              (
                "$in",
                @doclet.Arr([@doclet.Str(strs[rng.next_int(5)]), @doclet.Null]),
              ),
            ]),
          ),
        ])
      3 =>
        @doclet.Doc([
          (
            "email",
            @doclet.Doc([
              (
                "$in",
                @doclet.Arr([
                  @doclet.Str(strs[rng.next_int(5)]),
                  @doclet.Str(strs[rng.next_int(5)]),
                ]),
              ),
            ]),
          ),
        ])
      4 =>
        @doclet.Doc([
          (
            "email",
            @doclet.Doc([("$exists", @doclet.Bool(rng.next_int(2) == 0))]),
          ),
        ])
      5 =>
        @doclet.Doc([
          ("opt_a", @doclet.Int(rng.next_int(4))),
          ("opt_b", @doclet.Null),
        ])
      6 =>
        @doclet.Doc([
          ("opt_a", @doclet.Null),
          ("opt_b", @doclet.Str(strs[rng.next_int(5)])),
        ])
      7 => @doclet.Doc([("opt_a", @doclet.Null), ("opt_b", @doclet.Null)])
      8 =>
        @doclet.Doc([
          (
            "opt_a",
            @doclet.Doc([("$gte", @doclet.Int(1)), ("$lte", @doclet.Int(3))]),
          ),
        ])
      _ =>
        @doclet.Doc([
          ("email", @doclet.Doc([("$gt", @doclet.Str(strs[rng.next_int(5)]))])),
        ])
    }
  }
  for i = 0; i < 150; i = i + 1 {
    let filter = match rng.next_int(4) {
      0 => rand_q()
      1 => @doclet.Doc([("$and", @doclet.Arr([rand_q(), rand_q()]))])
      2 => @doclet.Doc([("$or", @doclet.Arr([rand_q(), rand_q()]))])
      _ => @doclet.Doc([("$nor", @doclet.Arr([rand_q(), rand_q()]))])
    }
    assert_eq(
      feat_sorted_sigs(scan.find(filter)),
      feat_sorted_sigs(ix.find(filter)),
    )
  }
}

///|
test "database multi-collection crud snapshot storage and wal recovery" {
  let db = @doclet.new_database("app")
  assert_eq(db.count(), 0)
  let users = db.collection("users")
  let sessions = db.collection("sessions")
  let _ = db.collection("notes")
  assert_eq(db.count(), 3)
  assert_true(db.has_collection("users"))
  assert_true(!db.has_collection("missing"))
  assert_true(db.get_collection("sessions") is Some(_))
  assert_eq(db.collection_names(), ["users", "sessions", "notes"])
  assert_true(db.drop_collection("notes"))
  assert_true(!db.drop_collection("notes"))
  assert_eq(db.count(), 2)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let _ = users.log_create_index(wal, ["email"], unique=true)
  let _ = sessions.log_create_index(wal, ["user", "ts"])
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\",\"email\":\"a@x.com\"}").unwrap(),
  )
  let _ = sessions.log_insert_one(
    wal,
    @doclet.parse_json("{\"user\":\"Ada\",\"ts\":100}").unwrap(),
  )
  db.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "users").length(), 0)
  assert_eq(@doclet.WalStorage::read_all(wal, "sessions").length(), 0)
  // Post-checkpoint WAL mutations
  let _ = users.log_update_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"role\":\"admin\"}}").unwrap(),
  )
  let _ = sessions.log_upsert(
    wal,
    @doclet.parse_json("{\"user\":\"Ada\",\"ts\":200}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"ok\":true}}").unwrap(),
  )
  let recovered = @doclet.recover_database(storage, wal, "app")
  assert_eq(recovered.count(), 2)
  assert_eq(recovered.collection_names(), ["users", "sessions"])
  assert_eq(
    feat_sorted_sigs(
      recovered.get_collection("users").unwrap().find(@doclet.Doc([])),
    ),
    feat_sorted_sigs(users.find(@doclet.Doc([]))),
  )
  assert_eq(
    feat_sorted_sigs(
      recovered.get_collection("sessions").unwrap().find(@doclet.Doc([])),
    ),
    feat_sorted_sigs(sessions.find(@doclet.Doc([]))),
  )
  assert_eq(
    recovered
    .get_collection("sessions")
    .unwrap()
    .explain(@doclet.parse_json("{\"user\":\"Ada\",\"ts\":200}").unwrap()).stage,
    "IXSCAN",
  )
  // Invalid database snapshots rejected safely
  for bad in ["", "null", "[]", "123", "{bad"] {
    assert_true(@doclet.restore_database(bad) is None)
  }
}

///|
test "log_upsert wal replay conflict skipping and recovery" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("up_wal")
  let _ = col.log_create_index(wal, ["code"], unique=true)
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"code\":\"k1\"}").unwrap(),
      @doclet.parse_json("{\"$inc\":{\"hits\":1}}").unwrap(),
    ),
    "inserted",
  )
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"code\":\"k1\"}").unwrap(),
      @doclet.parse_json("{\"$inc\":{\"hits\":1}}").unwrap(),
    ),
    "updated",
  )
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"code\":\"k2\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"hits\":5}}").unwrap(),
    ),
    "inserted",
  )
  let wal_len_before = @doclet.WalStorage::read_all(wal, "up_wal").length()
  // Conflict path must NOT append any WAL record
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"code\":\"k2\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"code\":\"k1\"}}").unwrap(),
    ),
    "conflict",
  )
  assert_eq(
    @doclet.WalStorage::read_all(wal, "up_wal").length(),
    wal_len_before,
  )
  let rec = @doclet.recover_collection(storage, wal, "up_wal")
  assert_eq(rec.count(), 2)
  assert_eq(
    feat_sorted_sigs(rec.find(@doclet.Doc([]))),
    feat_sorted_sigs(col.find(@doclet.Doc([]))),
  )
  let live_next = col
    .try_insert_one(@doclet.parse_json("{\"code\":\"k3\"}").unwrap())
    .unwrap()
  let rec_next = rec
    .try_insert_one(@doclet.parse_json("{\"code\":\"k3\"}").unwrap())
    .unwrap()
  assert_eq(
    live_next.get_field("_id").unwrap().to_json(),
    rec_next.get_field("_id").unwrap().to_json(),
  )
}

///|
test "size query operator and addToSet update operator edge cases" {
  let make = fn() {
    let c = @doclet.new_collection("sz_col")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":\"e0\",\"tags\":[]}").unwrap(),
      @doclet.parse_json("{\"k\":\"e1\",\"tags\":[\"a\"]}").unwrap(),
      @doclet.parse_json("{\"k\":\"e2\",\"tags\":[\"a\",\"b\"]}").unwrap(),
      @doclet.parse_json("{\"k\":\"str\",\"tags\":\"ab\"}").unwrap(),
      @doclet.parse_json("{\"k\":\"nil\",\"tags\":null}").unwrap(),
      @doclet.parse_json("{\"k\":\"miss\"}").unwrap(),
      @doclet.parse_json("{\"k\":\"mat\",\"matrix\":[[1],[2,3]]}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["tags"])
  for
    pair in [
      ("{\"tags\":{\"$size\":0}}", 1),
      ("{\"tags\":{\"$size\":1}}", 1),
      ("{\"tags\":{\"$size\":2.0}}", 1),
      ("{\"tags\":{\"$size\":2.5}}", 0),
      ("{\"tags\":{\"$size\":-1}}", 0),
      ("{\"tags\":{\"$size\":3}}", 0),
      ("{\"matrix\":{\"$elemMatch\":{\"$size\":2}}}", 1),
    ] {
    let f = @doclet.parse_json(pair.0).unwrap()
    assert_eq(scan.count_documents(f), pair.1)
    assert_eq(ix.count_documents(f), pair.1)
  }
  // $addToSet creates missing array, skips Int/Double duplicates, appends new values
  let d0 = @doclet.Doc([])
  let d1 = @doclet.apply_update(
    d0,
    @doclet.parse_json("{\"$addToSet\":{\"nums\":1}}").unwrap(),
  )
  assert_eq(d1.to_json(), "{\"nums\":[1]}")
  let d2 = @doclet.apply_update(
    d1,
    @doclet.parse_json("{\"$addToSet\":{\"nums\":1.0}}").unwrap(),
  )
  assert_eq(d2.to_json(), "{\"nums\":[1]}")
  let d3 = @doclet.apply_update(
    d2,
    @doclet.parse_json("{\"$addToSet\":{\"nums\":2}}").unwrap(),
  )
  assert_eq(d3.to_json(), "{\"nums\":[1,2]}")
  // Safe no-op on scalar/non-doc intermediate paths
  let doc_arr = @doclet.parse_json("{\"items\":[{\"name\":\"a\"}],\"x\":5}").unwrap()
  assert_eq(
    @doclet.apply_update(
      doc_arr,
      @doclet.parse_json("{\"$addToSet\":{\"items.name\":\"b\",\"x.y\":1}}").unwrap(),
    ).to_json(),
    doc_arr.to_json(),
  )
}

///|
test "projection computed aliases empty arrays sparse docs and nan flags" {
  let doc = @doclet.parse_json(
    "{\"_id\":7,\"name\":\"Ada\",\"age\":36,\"secret\":\"s\",\"user\":{\"name\":\"a\",\"age\":10},\"items\":[{\"sku\":\"x\",\"qty\":2},{\"other\":9},{\"sku\":\"y\"}]}",
  ).unwrap()
  // Computed alias alongside inclusion keeps _id, included field, and computed field
  let p1 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"tag\":\"$_id\",\"age\":1}").unwrap(),
  )
  assert_eq(p1.to_json(), "{\"_id\":7,\"age\":36,\"tag\":7}")
  // Computed-only with _id: 0 enters inclusion mode and leaks no extra fields
  let p2 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":0,\"tag\":\"$_id\"}").unwrap(),
  )
  assert_eq(p2.to_json(), "{\"tag\":7}")
  // Computed nested source keeps _id by default
  let p3 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"alias\":\"$user.name\"}").unwrap(),
  )
  assert_eq(p3.to_json(), "{\"_id\":7,\"alias\":\"a\"}")
  // _id computed override present and missing
  let p4 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":\"$name\",\"age\":1}").unwrap(),
  )
  assert_eq(p4.to_json(), "{\"age\":36,\"_id\":\"Ada\"}")
  let p5 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":\"$missing\",\"age\":1}").unwrap(),
  )
  assert_eq(p5.to_json(), "{\"age\":36}")
  // Exclusion combined with computed alias
  let p6 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"secret\":0,\"alias\":\"$name\"}").unwrap(),
  )
  assert_eq(p6.get_field("secret") is None, true)
  assert_eq(p6.get_field("alias").unwrap().to_json(), "\"Ada\"")
  assert_eq(p6.get_field("_id").unwrap().to_json(), "7")
  // Exclusion combined with computed _id override
  let p6b = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":\"$name\",\"secret\":0}").unwrap(),
  )
  assert_eq(p6b.get_field("_id").unwrap().to_json(), "\"Ada\"")
  assert_eq(p6b.get_field("secret") is None, true)
  let p6c = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":\"$missing\",\"secret\":0}").unwrap(),
  )
  assert_eq(p6c.get_field("_id") is None, true)
  assert_eq(p6c.get_field("secret") is None, true)
  // Nested target path, missing source ref, and array source traversal
  let p7 = @doclet.project_document(
    doc,
    @doclet.parse_json(
      "{\"_id\":0,\"a.b\":\"$user.age\",\"miss\":\"$nope\",\"skus\":\"$items.sku\"}",
    ).unwrap(),
  )
  assert_eq(p7.to_json(), "{\"a\":{\"b\":10},\"skus\":[\"x\",\"y\"]}")
  // Path collision must not clobber included array
  let p8 = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"_id\":0,\"items\":1,\"items.x\":\"$name\"}").unwrap(),
  )
  assert_eq(
    p8.get_field("items").unwrap().to_json(),
    doc.get_field("items").unwrap().to_json(),
  )
  // Empty array preservation
  let empty_arr_doc = @doclet.parse_json("{\"_id\":1,\"items\":[]}").unwrap()
  assert_eq(
    @doclet.project_document(
      empty_arr_doc,
      @doclet.parse_json("{\"_id\":0,\"items.sku\":1}").unwrap(),
    ).to_json(),
    "{\"items\":[]}",
  )
  // Sparse array-of-docs maps non-matching Doc elements to {}
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"items.sku\":1}").unwrap(),
    ).to_json(),
    "{\"items\":[{\"sku\":\"x\"},{},{\"sku\":\"y\"}]}",
  )
  // Array of scalars yields empty projected array
  let scalar_arr_doc = @doclet.parse_json("{\"_id\":1,\"items\":[1,2]}").unwrap()
  assert_eq(
    @doclet.project_document(
      scalar_arr_doc,
      @doclet.parse_json("{\"_id\":0,\"items.sku\":1}").unwrap(),
    ).to_json(),
    "{\"items\":[]}",
  )
  // Nested 2D array preserves inner structure and empty arrays
  let mat_doc = @doclet.parse_json(
    "{\"_id\":1,\"items\":[[{\"sku\":\"a\"},{\"other\":1}],[]]}",
  ).unwrap()
  assert_eq(
    @doclet.project_document(
      mat_doc,
      @doclet.parse_json("{\"_id\":0,\"items.sku\":1}").unwrap(),
    ).to_json(),
    "{\"items\":[[{\"sku\":\"a\"},{}],[]]}",
  )
  // Double(NaN) flag ignored
  let nan = 0.0 / 0.0
  assert_eq(
    @doclet.project_document(
      @doclet.Doc([("a", @doclet.Int(1)), ("b", @doclet.Int(2))]),
      @doclet.Doc([("a", @doclet.Double(nan))]),
    ).to_json(),
    "{\"a\":1,\"b\":2}",
  )
  assert_eq(
    @doclet.project_document(
      @doclet.Doc([("_id", @doclet.Int(1)), ("a", @doclet.Int(2))]),
      @doclet.Doc([("a", @doclet.Double(nan)), ("_id", @doclet.Int(0))]),
    ).to_json(),
    "{\"a\":2}",
  )
  // Duplicate spec keys (last-write-wins)
  let simple = @doclet.Doc([
    ("_id", @doclet.Int(1)),
    ("a", @doclet.Int(10)),
    ("b", @doclet.Int(20)),
  ])
  assert_eq(
    @doclet.project_document(
      simple,
      @doclet.Doc([("a", @doclet.Int(1)), ("a", @doclet.Int(0))]),
    ).to_json(),
    "{\"_id\":1,\"b\":20}",
  )
  assert_eq(
    @doclet.project_document(
      simple,
      @doclet.Doc([("a", @doclet.Int(0)), ("a", @doclet.Int(1))]),
    ).to_json(),
    "{\"_id\":1,\"a\":10}",
  )
  // Parent + child overlap
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"user\":1,\"user.name\":1}").unwrap(),
    ).to_json(),
    "{\"user\":{\"name\":\"a\",\"age\":10}}",
  )
  let exc_parent = @doclet.project_document(
    doc,
    @doclet.parse_json("{\"user\":0,\"user.name\":0}").unwrap(),
  )
  assert_true(exc_parent.get_field("user") is None)
  // Verify aggregate $project alias works end-to-end too
  let c = @doclet.new_collection("alias_agg")
  let _ = c.insert_one(@doclet.parse_json("{\"_id\":9,\"k\":\"ok\"}").unwrap())
  let res = c.aggregate([
    @doclet.parse_json("{\"$project\":{\"_id\":0,\"tag\":\"$k\"}}").unwrap(),
  ])
  assert_eq(res.length(), 1)
  assert_eq(res[0].to_json(), "{\"tag\":\"ok\"}")
}

///|
test "unwind dotted nested paths and array crossing safety" {
  let col = @doclet.new_collection("uw_col")
  let doc_nested = @doclet.parse_json(
    "{\"id\":1,\"meta\":{\"keep\":true,\"tags\":[\"x\",\"y\"]}}",
  ).unwrap()
  let doc_empty_nested = @doclet.parse_json(
    "{\"id\":2,\"meta\":{\"keep\":true,\"tags\":[]}}",
  ).unwrap()
  let doc_msgs = @doclet.parse_json(
    "{\"id\":3,\"messages\":[{\"tags\":[\"a\",\"b\"],\"role\":\"user\"},{\"tags\":[\"b\",\"c\"],\"role\":\"bot\"}]}",
  ).unwrap()
  let doc_scalar = @doclet.parse_json("{\"id\":4,\"x\":5}").unwrap()
  let _ = col.insert_many([doc_nested, doc_empty_nested, doc_msgs, doc_scalar])
  // Nested doc path unwinds cleanly preserving sibling fields
  let nested_out = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":1}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$meta.tags\"}").unwrap(),
  ])
  assert_eq(nested_out.length(), 2)
  assert_eq(nested_out[0].get_path("meta.keep").unwrap().to_json(), "true")
  assert_eq(nested_out[0].get_path("meta.tags").unwrap().to_json(), "\"x\"")
  assert_eq(nested_out[1].get_path("meta.tags").unwrap().to_json(), "\"y\"")
  // Empty nested array with preserveNullAndEmptyArrays unsets leaf and keeps sibling
  let empty_nested_out = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":2}}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$meta.tags\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
  ])
  assert_eq(empty_nested_out.length(), 1)
  assert_eq(
    empty_nested_out[0].get_path("meta.keep").unwrap().to_json(),
    "true",
  )
  assert_true(empty_nested_out[0].get_path("meta.tags") is None)
  // Array-crossing path $messages.tags MUST NOT clobber messages array
  let cross_drop = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":3}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$messages.tags\"}").unwrap(),
  ])
  assert_eq(cross_drop.length(), 0)
  let cross_keep = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":3}}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$messages.tags\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
  ])
  assert_eq(cross_keep.length(), 1)
  assert_eq(
    cross_keep[0].to_json(),
    col.find_one(@doclet.parse_json("{\"id\":3}").unwrap()).unwrap().to_json(),
  )
  // Scalar intermediate $x.y
  let scalar_drop = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":4}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$x.y\"}").unwrap(),
  ])
  assert_eq(scalar_drop.length(), 0)
  let scalar_keep = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":4}}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$x.y\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
  ])
  assert_eq(scalar_keep.length(), 1)
  assert_eq(
    scalar_keep[0].to_json(),
    col.find_one(@doclet.parse_json("{\"id\":4}").unwrap()).unwrap().to_json(),
  )
  // Chained $unwind -> $unwind -> $group counts nested tags accurately
  let chained = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"id\":3}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$messages\"}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$messages.tags\"}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$messages.tags\",\"c\":{\"$sum\":1}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"_id\":1}}").unwrap(),
  ])
  assert_eq(chained.length(), 3)
  assert_eq(chained[0].to_json(), "{\"_id\":\"a\",\"c\":1}")
  assert_eq(chained[1].to_json(), "{\"_id\":\"b\",\"c\":2}")
  assert_eq(chained[2].to_json(), "{\"_id\":\"c\",\"c\":1}")
  // Empty and invalid $unwind arguments pass through safely
  for bad in ["", "$"] {
    let r = col.aggregate([@doclet.Doc([("$unwind", @doclet.Str(bad))])])
    assert_eq(r.length(), 4)
  }
  assert_eq(
    col.aggregate([@doclet.Doc([("$unwind", @doclet.Null)])]).length(),
    4,
  )
  assert_eq(
    col.aggregate([@doclet.Doc([("$unwind", @doclet.Doc([]))])]).length(),
    4,
  )
}

///|
test "aggregate pipeline edge cases and 300-doc randomized differential fuzz" {
  let edge = @doclet.new_collection("agg_edge")
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  let _ = edge.insert_many([
    @doclet.Doc([
      ("city", @doclet.Str("BJ")),
      ("tier", @doclet.Int(1)),
      ("amt", @doclet.Int(10)),
      ("v", @doclet.Int(2)),
    ]),
    @doclet.Doc([
      ("city", @doclet.Str("BJ")),
      ("tier", @doclet.Int(1)),
      ("amt", @doclet.Int(20)),
      ("v", @doclet.Int(1)),
    ]),
    @doclet.Doc([
      ("city", @doclet.Str("SH")),
      ("tier", @doclet.Int(2)),
      ("amt", @doclet.Double(nan)),
      ("v", @doclet.Int(3)),
    ]),
    @doclet.Doc([
      ("city", @doclet.Str("SH")),
      ("tier", @doclet.Int(2)),
      ("amt", @doclet.Double(inf)),
      ("v", @doclet.Int(3)),
    ]),
  ])
  // Array _id and $push array expressions evaluate nested $ refs
  let arr_grp = edge.aggregate([
    @doclet.parse_json("{\"$match\":{\"city\":\"BJ\"}}").unwrap(),
    @doclet.Doc([
      (
        "$group",
        @doclet.Doc([
          ("_id", @doclet.Arr([@doclet.Str("$city"), @doclet.Str("$tier")])),
          (
            "pairs",
            @doclet.Doc([
              (
                "$push",
                @doclet.Arr([@doclet.Str("$city"), @doclet.Str("$amt")]),
              ),
            ]),
          ),
        ]),
      ),
    ]),
  ])
  assert_eq(arr_grp.length(), 1)
  assert_eq(arr_grp[0].get_field("_id").unwrap().to_json(), "[\"BJ\",1]")
  assert_eq(
    arr_grp[0].get_field("pairs").unwrap().to_json(),
    "[[\"BJ\",10],[\"BJ\",20]]",
  )
  // Duplicate keys in $group spec (last-write-wins, single key output)
  let dup_grp = edge.aggregate([
    @doclet.parse_json("{\"$match\":{\"city\":\"BJ\"}}").unwrap(),
    @doclet.Doc([
      (
        "$group",
        @doclet.Doc([
          ("_id", @doclet.Str("$city")),
          ("n", @doclet.Doc([("$sum", @doclet.Str("$amt"))])),
          ("n", @doclet.Doc([("$count", @doclet.Doc([]))])),
        ]),
      ),
    ]),
  ])
  assert_eq(dup_grp.length(), 1)
  assert_eq(dup_grp[0].to_json(), "{\"_id\":\"BJ\",\"n\":2}")
  // NaN / Inf in $group accumulators run deterministically without panic
  let weird = edge.aggregate([
    @doclet.parse_json("{\"$match\":{\"city\":\"SH\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$city\",\"s\":{\"$sum\":\"$amt\"},\"a\":{\"$avg\":\"$amt\"},\"mn\":{\"$min\":\"$amt\"},\"mx\":{\"$max\":\"$amt\"},\"u\":{\"$addToSet\":\"$amt\"}}}",
    ).unwrap(),
  ])
  assert_eq(weird.length(), 1)
  assert_true(weird[0].get_field("s").unwrap() is @doclet.Double(_))
  assert_true(weird[0].get_field("a").unwrap() is @doclet.Double(_))
  assert_true(weird[0].get_field("mn") is Some(_))
  assert_true(weird[0].get_field("mx") is Some(_))
  assert_true(weird[0].get_field("u") is Some(_))
  // Duplicate keys in $sort (last-write-wins: descending) + stability on ties
  let dup_sort = edge.aggregate([
    @doclet.Doc([
      ("$sort", @doclet.Doc([("v", @doclet.Int(1)), ("v", @doclet.Int(-1))])),
    ]),
  ])
  assert_eq(dup_sort[0].get_field("v").unwrap().to_json(), "3")
  assert_eq(dup_sort[0].get_field("_id").unwrap().to_json(), "3")
  assert_eq(dup_sort[1].get_field("_id").unwrap().to_json(), "4")
  assert_eq(dup_sort[3].get_field("v").unwrap().to_json(), "1")
  // $skip / $limit edge arguments
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Int(-3))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Int(0))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Int(2147483647))])]).length(),
    0,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Double(1.0e20))])]).length(),
    0,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Double(-5.0))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Double(nan))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$skip", @doclet.Str("bad"))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Int(-3))])]).length(),
    0,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Int(0))])]).length(),
    0,
  )
  assert_eq(
    edge
    .aggregate([@doclet.Doc([("$limit", @doclet.Int(2147483647))])])
    .length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Double(1.0e20))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Double(-5.0))])]).length(),
    0,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Double(nan))])]).length(),
    4,
  )
  assert_eq(
    edge.aggregate([@doclet.Doc([("$limit", @doclet.Str("bad"))])]).length(),
    4,
  )
  // Unknown stage passes docs through untouched
  assert_eq(
    edge.aggregate([@doclet.parse_json("{\"$unknown\":1}").unwrap()]).length(),
    4,
  )
  // 300-doc randomized differential fuzz: COLLSCAN vs IXSCAN pipelines
  let rng = new_feat_rng(0xA66F0221U)
  let scan = @doclet.new_collection("fuzz_scan")
  let ix = @doclet.new_collection("fuzz_ix")
  let _ = ix.create_index(["city", "age"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["opt"])
  let cities = ["BJ", "SH", "GZ", "SZ"]
  let tag_pool = ["ai", "db", "wasm", "cli", "web"]
  for i = 0; i < 300; i = i + 1 {
    let tags : Array[@doclet.Value] = []
    let nt = rng.next_int(4)
    for j = 0; j < nt; j = j + 1 {
      let _ = j
      tags.push(@doclet.Str(tag_pool[rng.next_int(5)]))
    }
    let fields : Array[(String, @doclet.Value)] = [
      ("city", @doclet.Str(cities[rng.next_int(4)])),
      ("age", @doclet.Int(18 + rng.next_int(40))),
      ("score", @doclet.Int(rng.next_int(100))),
      ("tags", @doclet.Arr(tags)),
    ]
    if rng.next_int(2) == 0 {
      fields.push(("opt", @doclet.Int(rng.next_int(5))))
    }
    let doc = @doclet.Doc(fields)
    let _ = scan.insert_one(doc)
    let _ = ix.insert_one(doc)
  }
  for p = 0; p < 30; p = p + 1 {
    let city = cities[rng.next_int(4)]
    let min_age = 18 + rng.next_int(20)
    let max_age = min_age + 5 + rng.next_int(20)
    let pick_tag = tag_pool[rng.next_int(5)]
    let match_stage = match p % 5 {
      0 =>
        @doclet.Doc([
          (
            "$match",
            @doclet.Doc([
              ("city", @doclet.Str(city)),
              (
                "age",
                @doclet.Doc([
                  ("$gte", @doclet.Int(min_age)),
                  ("$lt", @doclet.Int(max_age)),
                ]),
              ),
            ]),
          ),
        ])
      1 =>
        @doclet.Doc([("$match", @doclet.Doc([("tags", @doclet.Str(pick_tag))]))])
      2 =>
        @doclet.Doc([
          ("$match", @doclet.Doc([("opt", @doclet.Int(rng.next_int(5)))])),
        ])
      3 => @doclet.Doc([("$match", @doclet.Doc([("opt", @doclet.Null)]))])
      _ =>
        @doclet.Doc([
          (
            "$match",
            @doclet.Doc([
              (
                "$and",
                @doclet.Arr([
                  @doclet.Doc([("city", @doclet.Str(city))]),
                  @doclet.Doc([
                    ("score", @doclet.Doc([("$gte", @doclet.Int(20))])),
                  ]),
                ]),
              ),
            ]),
          ),
        ])
    }
    let pipe : Array[@doclet.Value] = [match_stage]
    match p % 3 {
      0 => {
        pipe.push(
          @doclet.parse_json(
            "{\"$unwind\":{\"path\":\"$tags\",\"preserveNullAndEmptyArrays\":true}}",
          ).unwrap(),
        )
        pipe.push(
          @doclet.parse_json(
            "{\"$group\":{\"_id\":\"$tags\",\"sum\":{\"$sum\":\"$score\"},\"c\":{\"$count\":{}}}}",
          ).unwrap(),
        )
        pipe.push(
          @doclet.parse_json("{\"$sort\":{\"sum\":-1,\"_id\":1}}").unwrap(),
        )
        pipe.push(@doclet.Doc([("$skip", @doclet.Int(rng.next_int(3)))]))
        pipe.push(@doclet.Doc([("$limit", @doclet.Int(1 + rng.next_int(4)))]))
        pipe.push(
          @doclet.parse_json(
            "{\"$project\":{\"_id\":0,\"tag\":\"$_id\",\"sum\":1,\"c\":1}}",
          ).unwrap(),
        )
      }
      1 => {
        pipe.push(
          @doclet.parse_json("{\"$sort\":{\"score\":-1,\"_id\":1}}").unwrap(),
        )
        pipe.push(@doclet.Doc([("$skip", @doclet.Int(rng.next_int(5)))]))
        pipe.push(@doclet.Doc([("$limit", @doclet.Int(1 + rng.next_int(10)))]))
        pipe.push(
          @doclet.parse_json(
            "{\"$project\":{\"_id\":0,\"who\":\"$city\",\"score\":1}}",
          ).unwrap(),
        )
      }
      _ => pipe.push(@doclet.parse_json("{\"$count\":\"n\"}").unwrap())
    }
    let r_scan = scan.aggregate(pipe)
    let r_ix = ix.aggregate(pipe)
    assert_eq(r_scan.length(), r_ix.length())
    for k = 0; k < r_scan.length(); k = k + 1 {
      assert_eq(r_scan[k].to_json(), r_ix[k].to_json())
    }
  }
}

///|
test "sparse unique multikey overflow colliding names upgrades and atomic rollback" {
  // Sparse unique compound multikey overflow: 36 * 36 = 1296 > 1024 tuples
  let col = @doclet.new_collection("sp_ovf")
  assert_eq(col.create_sparse_unique_index(["a", "b"]), "a_1_b_1")
  let big_a : Array[@doclet.Value] = []
  let big_b : Array[@doclet.Value] = []
  for i = 0; i < 35; i = i + 1 {
    big_a.push(@doclet.Int(i))
    big_b.push(@doclet.Int(100 + i))
  }
  assert_true(
    col.try_insert_one(
      @doclet.Doc([
        ("tag", @doclet.Str("ovf")),
        ("a", @doclet.Arr(big_a)),
        ("b", @doclet.Arr(big_b)),
      ]),
    )
    is Some(_),
  )
  // Multiple docs missing BOTH a and b insert cleanly
  assert_true(
    col.try_insert_one(@doclet.Doc([("tag", @doclet.Str("m1"))])) is Some(_),
  )
  assert_true(
    col.try_insert_one(@doclet.Doc([("tag", @doclet.Str("m2"))])) is Some(_),
  )
  // Overlapping (a, b) rejected
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("a", @doclet.Int(10)), ("b", @doclet.Int(110))]),
    )
    is None,
  )
  // Disjoint (a, b) succeeds
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("a", @doclet.Int(999)), ("b", @doclet.Int(999))]),
    )
    is Some(_),
  )
  // Two docs with same a and missing b conflict
  assert_true(
    col.try_insert_one(@doclet.Doc([("a", @doclet.Int(500))])) is Some(_),
  )
  assert_true(
    col.try_insert_one(@doclet.Doc([("a", @doclet.Int(500))])) is None,
  )
  // Deleting overflowing doc recovers index out of overflow
  assert_eq(col.delete_one(@doclet.Doc([("tag", @doclet.Str("ovf"))])), 1)
  assert_eq(col.explain(@doclet.Doc([("a", @doclet.Int(999))])).stage, "IXSCAN")
  // Colliding index names with sparse indexes
  let c2 = @doclet.new_collection("sp_collide")
  let n1 = c2.create_sparse_index(["a", "b"])
  let n2 = c2.create_sparse_unique_index(["a_1_b"])
  assert_eq(n1, "a_1_b_1")
  assert_eq(n2, "a_1_b_1#2")
  assert_true(
    c2.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is Some(_),
  )
  assert_true(
    c2.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap()) is None,
  )
  assert_true(
    c2.try_insert_one(@doclet.parse_json("{\"a\":1,\"b\":2}").unwrap())
    is Some(_),
  )
  let c2_re = @doclet.restore_collection(c2.snapshot()).unwrap()
  assert_eq(c2_re.index_names(), ["a_1_b_1", "a_1_b_1#2"])
  assert_true(
    c2_re.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is None,
  )
  assert_true(c2_re.drop_index("a_1_b_1"))
  assert_eq(c2_re.index_names(), ["a_1_b_1#2"])
  assert_true(
    c2_re.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is None,
  )
  // Index upgrade ladder & non-downgrade
  let c3 = @doclet.new_collection("sp_up")
  let _ = c3.insert_many([
    @doclet.parse_json("{\"id\":1}").unwrap(),
    @doclet.parse_json("{\"id\":2}").unwrap(),
    @doclet.parse_json("{\"id\":3,\"k\":\"dup\"}").unwrap(),
    @doclet.parse_json("{\"id\":4,\"k\":\"dup\"}").unwrap(),
  ])
  assert_eq(c3.create_index(["k"]), "k_1")
  assert_eq(c3.create_sparse_index(["k"]), "k_1")
  // Upgrade to sparse unique fails while non-missing dup exists
  assert_eq(c3.create_sparse_unique_index(["k"]), "")
  assert_eq(c3.delete_one(@doclet.parse_json("{\"id\":4}").unwrap()), 1)
  assert_eq(c3.create_sparse_unique_index(["k"]), "k_1")
  // Subsequent plain create_index must NOT downgrade unique or sparse
  assert_eq(c3.create_index(["k"]), "k_1")
  assert_true(
    c3.try_insert_one(@doclet.parse_json("{\"id\":5}").unwrap()) is Some(_),
  )
  assert_true(
    c3.try_insert_one(@doclet.parse_json("{\"id\":6,\"k\":\"dup\"}").unwrap())
    is None,
  )
  // update_many atomic rollback on sparse unique conflict
  let c4 = @doclet.new_collection("sp_rb")
  let _ = c4.create_sparse_unique_index(["k"])
  let _ = c4.insert_many([
    @doclet.parse_json("{\"grp\":\"x\",\"k\":\"a\"}").unwrap(),
    @doclet.parse_json("{\"grp\":\"x\",\"k\":\"b\"}").unwrap(),
    @doclet.parse_json("{\"grp\":\"x\"}").unwrap(),
  ])
  assert_eq(
    c4.update_many(
      @doclet.parse_json("{\"grp\":\"x\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"k\":\"z\"}}").unwrap(),
    ),
    0,
  )
  assert_eq(
    c4.explain(@doclet.parse_json("{\"k\":\"a\"}").unwrap()).n_returned,
    1,
  )
  assert_eq(
    c4.explain(@doclet.parse_json("{\"k\":\"b\"}").unwrap()).n_returned,
    1,
  )
  assert_eq(
    c4.explain(@doclet.parse_json("{\"k\":\"z\"}").unwrap()).n_returned,
    0,
  )
  // upsert on sparse unique index + drain-to-zero and refill
  assert_eq(
    c4.upsert(
      @doclet.parse_json("{\"grp\":\"m1\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"v\":1}}").unwrap(),
    ),
    "inserted",
  )
  assert_eq(
    c4.upsert(
      @doclet.parse_json("{\"grp\":\"m2\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"v\":2}}").unwrap(),
    ),
    "inserted",
  )
  assert_eq(
    c4.upsert(
      @doclet.parse_json("{\"grp\":\"m1\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"v\":10}}").unwrap(),
    ),
    "updated",
  )
  assert_eq(
    c4.upsert(
      @doclet.parse_json("{\"grp\":\"m1\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"k\":\"a\"}}").unwrap(),
    ),
    "conflict",
  )
  assert_eq(c4.delete_many(@doclet.Doc([])), 5)
  assert_eq(c4.count(), 0)
  assert_true(
    c4.try_insert_one(@doclet.parse_json("{\"k\":\"a\"}").unwrap()) is Some(_),
  )
}

///|
test "database drop collection checkpoint resurrection guard and special names" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("resurrect_db")
  let notes = db.collection("notes")
  let _ = notes.log_insert_one(
    wal,
    @doclet.parse_json("{\"title\":\"ghost\"}").unwrap(),
  )
  assert_eq(@doclet.WalStorage::read_all(wal, "notes").length(), 1)
  assert_true(db.drop_collection("notes"))
  db.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "notes").length(), 0)
  let _ = db.collection("notes")
  db.save_to(storage)
  let rec = @doclet.recover_database(storage, wal, "resurrect_db")
  assert_eq(rec.get_collection("notes").unwrap().count(), 0)
  // Special DB and collection names round-trip
  let sp_names = ["", "a\"b\\c", "用户库", "col.with.dots"]
  for db_name in sp_names {
    let s2 = @doclet.new_memory_storage()
    let w2 = @doclet.new_memory_wal_storage()
    let d = @doclet.new_database(db_name)
    for cname in sp_names {
      let c = d.collection(cname)
      let _ = c.log_insert_one(w2, @doclet.Doc([("k", @doclet.Str(cname))]))
    }
    d.checkpoint(s2, w2)
    let r = @doclet.recover_database(s2, w2, db_name)
    assert_eq(r.name, db_name)
    assert_eq(r.count(), 4)
    for cname in sp_names {
      assert_eq(r.get_collection(cname).unwrap().count(), 1)
    }
  }
  // restore_database ignores malformed entries and keeps last duplicate collection name
  let raw = @doclet.Doc([
    ("name", @doclet.Str("dupdb")),
    (
      "collections",
      @doclet.Arr([
        @doclet.Int(42),
        @doclet.Null,
        @doclet.parse_json(
          "{\"name\":\"t\",\"nextId\":2,\"indexes\":[],\"docs\":[{\"_id\":1,\"v\":\"old\"}]}",
        ).unwrap(),
        @doclet.parse_json(
          "{\"name\":\"t\",\"nextId\":3,\"indexes\":[],\"docs\":[{\"_id\":2,\"v\":\"new\"}]}",
        ).unwrap(),
      ]),
    ),
  ]).to_json()
  let dup_re = @doclet.restore_database(raw).unwrap()
  assert_eq(dup_re.count(), 1)
  let t = dup_re.get_collection("t").unwrap()
  assert_eq(t.count(), 1)
  assert_eq(
    t.find_one(@doclet.Doc([])).unwrap().get_field("v").unwrap().to_json(),
    "\"new\"",
  )
}

///|
test "database multi-collection interleaved wal crash prefix recovery fuzz" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("multi_wal")
  let users = db.collection("users")
  let events = db.collection("events")
  let cache = db.collection("cache")
  let _ = users.log_create_index(wal, ["email"], unique=true, sparse=true)
  let _ = events.log_create_index(wal, ["kind", "ts"])
  let _ = cache.log_create_index(wal, ["key"], unique=true)
  // Pre-checkpoint interleaved mutations
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\",\"email\":\"a@x\"}").unwrap(),
  )
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"NoEmail1\"}").unwrap(),
  )
  let _ = events.log_insert_one(
    wal,
    @doclet.parse_json("{\"kind\":\"click\",\"ts\":1}").unwrap(),
  )
  let _ = cache.log_upsert(
    wal,
    @doclet.parse_json("{\"key\":\"k1\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"hits\":1}}").unwrap(),
  )
  let _ = users.log_update_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"role\":\"admin\"}}").unwrap(),
  )
  let _ = events.log_create_index(wal, ["ts"])
  let _ = events.log_drop_index(wal, "ts_1")
  // Mid-way checkpoint
  db.checkpoint(storage, wal)
  // Post-checkpoint interleaved mutations across all 3 collections
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"NoEmail2\"}").unwrap(),
  )
  let _ = users.log_update_many(
    wal,
    @doclet.parse_json("{\"role\":\"admin\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"ver\":1}}").unwrap(),
  )
  let _ = events.log_insert_one(
    wal,
    @doclet.parse_json("{\"kind\":\"click\",\"ts\":2}").unwrap(),
  )
  let _ = events.log_insert_one(
    wal,
    @doclet.parse_json("{\"kind\":\"view\",\"ts\":3}").unwrap(),
  )
  let _ = events.log_delete_one(wal, @doclet.parse_json("{\"ts\":1}").unwrap())
  let _ = events.log_delete_many(
    wal,
    @doclet.parse_json("{\"kind\":\"none\"}").unwrap(),
  )
  let _ = cache.log_upsert(
    wal,
    @doclet.parse_json("{\"key\":\"k1\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"hits\":2}}").unwrap(),
  )
  let _ = cache.log_upsert(
    wal,
    @doclet.parse_json("{\"key\":\"k2\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"hits\":9}}").unwrap(),
  )
  let _ = users.log_upsert(
    wal,
    @doclet.parse_json("{\"name\":\"Cy\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"email\":\"c@x\"}}").unwrap(),
  )
  let _ = events.log_update_one(
    wal,
    @doclet.parse_json("{\"ts\":2}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"ok\":true}}").unwrap(),
  )
  // Inject malformed JSON & unknown ops into each WAL stream
  let bad_lines = ["{broken", "null", "[]", "{\"op\":\"nope\"}"]
  for cname in ["users", "events", "cache"] {
    for bad in bad_lines {
      @doclet.WalStorage::append(wal, cname, bad)
    }
  }
  // Full recovery matches live db on docs, indexes, explain stage, and next auto _id
  let full = @doclet.recover_database(storage, wal, "multi_wal")
  for cname in ["users", "events", "cache"] {
    let live_c = db.get_collection(cname).unwrap()
    let rec_c = full.get_collection(cname).unwrap()
    assert_eq(
      feat_sorted_sigs(rec_c.find(@doclet.Doc([]))),
      feat_sorted_sigs(live_c.find(@doclet.Doc([]))),
    )
    assert_eq(rec_c.index_names(), live_c.index_names())
    let live_next = live_c
      .try_insert_one(@doclet.Doc([("probe", @doclet.Int(1))]))
      .unwrap()
    let rec_next = rec_c
      .try_insert_one(@doclet.Doc([("probe", @doclet.Int(1))]))
      .unwrap()
    assert_eq(
      rec_next.get_field("_id").unwrap().to_json(),
      live_next.get_field("_id").unwrap().to_json(),
    )
  }
  assert_eq(
    full
    .get_collection("events")
    .unwrap()
    .explain(@doclet.parse_json("{\"kind\":\"click\",\"ts\":2}").unwrap()).stage,
    "IXSCAN",
  )
  // Truncated crash-prefix replays never panic and match unindexed clones
  let u_recs = @doclet.WalStorage::read_all(wal, "users")
  let e_recs = @doclet.WalStorage::read_all(wal, "events")
  let c_recs = @doclet.WalStorage::read_all(wal, "cache")
  let max_len = if u_recs.length() >= e_recs.length() &&
    u_recs.length() >= c_recs.length() {
    u_recs.length()
  } else if e_recs.length() >= c_recs.length() {
    e_recs.length()
  } else {
    c_recs.length()
  }
  let queries = [
    @doclet.Doc([]),
    @doclet.parse_json("{\"email\":\"a@x\"}").unwrap(),
    @doclet.parse_json("{\"email\":null}").unwrap(),
    @doclet.parse_json("{\"kind\":\"click\"}").unwrap(),
    @doclet.parse_json("{\"key\":\"k1\"}").unwrap(),
  ]
  for k = 0; k <= max_len; k = k + 1 {
    let pwal = @doclet.new_memory_wal_storage()
    for i = 0; i < k && i < u_recs.length(); i = i + 1 {
      @doclet.WalStorage::append(pwal, "users", u_recs[i])
    }
    for i = 0; i < k && i < e_recs.length(); i = i + 1 {
      @doclet.WalStorage::append(pwal, "events", e_recs[i])
    }
    for i = 0; i < k && i < c_recs.length(); i = i + 1 {
      @doclet.WalStorage::append(pwal, "cache", c_recs[i])
    }
    let pref = @doclet.recover_database(storage, pwal, "multi_wal")
    for cname in ["users", "events", "cache"] {
      let rc = pref.get_collection(cname).unwrap()
      let plain = @doclet.new_collection("ref_" + cname)
      for d in rc.find(@doclet.Doc([])) {
        let _ = plain.insert_one(d)
      }
      for q in queries {
        assert_eq(feat_sorted_sigs(rc.find(q)), feat_sorted_sigs(plain.find(q)))
      }
    }
  }
}

///|
test "size and addToSet extreme edge cases with index consistency" {
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  let neg_inf = -1.0 / 0.0
  let neg_zero = -0.0
  let make = fn() {
    let c = @doclet.new_collection("sz_ext")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":\"e0\",\"tags\":[]}").unwrap(),
      @doclet.parse_json("{\"k\":\"e1\",\"tags\":[\"a\"]}").unwrap(),
      @doclet.parse_json("{\"k\":\"m\",\"mat\":[[],[\"x\"],[\"y\",\"z\"]]}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["mat"])
  let checks : Array[(@doclet.Value, Int32)] = [
    (@doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Double(nan))]))]), 0),
    (@doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Double(inf))]))]), 0),
    (
      @doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Double(neg_inf))]))]),
      0,
    ),
    (
      @doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Double(neg_zero))]))]),
      1,
    ),
    (
      @doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Double(1.0e20))]))]),
      0,
    ),
    (@doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Str("1"))]))]), 0),
    (@doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Bool(true))]))]), 0),
    (@doclet.Doc([("tags", @doclet.Doc([("$size", @doclet.Null)]))]), 0),
    (
      @doclet.parse_json(
        "{\"$or\":[{\"mat\":{\"$elemMatch\":{\"$size\":2}}},{\"tags\":{\"$size\":0}}]}",
      ).unwrap(),
      2,
    ),
    (
      @doclet.parse_json(
        "{\"$nor\":[{\"mat\":{\"$elemMatch\":{\"$size\":2}}},{\"tags\":{\"$size\":0}}]}",
      ).unwrap(),
      1,
    ),
    (
      @doclet.parse_json(
        "{\"$and\":[{\"tags\":{\"$size\":1}},{\"tags\":\"a\"}]}",
      ).unwrap(),
      1,
    ),
  ]
  for pair in checks {
    assert_eq(scan.count_documents(pair.0), pair.1)
    assert_eq(ix.count_documents(pair.0), pair.1)
  }
  // $addToSet with nested docs, nested arrays, -0.0/0/0.0, NaN, and non-array existing values
  let mut d = @doclet.Doc([])
  d = @doclet.apply_update(
    d,
    @doclet.parse_json("{\"$addToSet\":{\"xs\":{\"a\":1}}}").unwrap(),
  )
  d = @doclet.apply_update(
    d,
    @doclet.parse_json("{\"$addToSet\":{\"xs\":{\"a\":1.0}}}").unwrap(),
  )
  d = @doclet.apply_update(
    d,
    @doclet.parse_json("{\"$addToSet\":{\"xs\":[1,2]}}").unwrap(),
  )
  d = @doclet.apply_update(
    d,
    @doclet.parse_json("{\"$addToSet\":{\"xs\":[1.0,2]}}").unwrap(),
  )
  assert_eq(d.get_field("xs").unwrap().to_json(), "[{\"a\":1},[1,2]]")
  let mut dz = @doclet.Doc([])
  dz = @doclet.apply_update(
    dz,
    @doclet.Doc([("$addToSet", @doclet.Doc([("z", @doclet.Int(0))]))]),
  )
  dz = @doclet.apply_update(
    dz,
    @doclet.Doc([("$addToSet", @doclet.Doc([("z", @doclet.Double(0.0))]))]),
  )
  dz = @doclet.apply_update(
    dz,
    @doclet.Doc([("$addToSet", @doclet.Doc([("z", @doclet.Double(neg_zero))]))]),
  )
  dz = @doclet.apply_update(
    dz,
    @doclet.Doc([("$addToSet", @doclet.Doc([("z", @doclet.Double(nan))]))]),
  )
  dz = @doclet.apply_update(
    dz,
    @doclet.Doc([("$addToSet", @doclet.Doc([("z", @doclet.Double(nan))]))]),
  )
  match dz.get_field("z").unwrap() {
    @doclet.Arr(items) => {
      assert_eq(items.length(), 2)
      assert_true(@doclet.values_equal(items[0], @doclet.Int(0)))
      assert_true(@doclet.values_equal(items[1], @doclet.Double(nan)))
    }
    _ => fail("expected array")
  }
  for raw in ["{\"t\":null}", "{\"t\":true}", "{\"t\":\"str\"}", "{\"t\":{}}"] {
    let orig = @doclet.parse_json(raw).unwrap()
    let updated = @doclet.apply_update(
      orig,
      @doclet.parse_json("{\"$addToSet\":{\"t\":\"x\"}}").unwrap(),
    )
    assert_eq(updated.to_json(), orig.to_json())
  }
  // $addToSet via update_one / update_many keeps multikey + sparse indexes consistent
  let sc = @doclet.new_collection("ats_scan")
  let ic = @doclet.new_collection("ats_ix")
  let _ = ic.create_sparse_index(["tags"])
  for
    seed in [
      "{\"k\":1}", "{\"k\":2,\"tags\":[\"a\"]}", "{\"k\":3,\"tags\":[\"a\",\"b\"]}",
    ] {
    let v = @doclet.parse_json(seed).unwrap()
    let _ = sc.insert_one(v)
    let _ = ic.insert_one(v)
  }
  let u_ops = [
    (
      @doclet.parse_json("{\"k\":1}").unwrap(),
      @doclet.parse_json("{\"$addToSet\":{\"tags\":\"b\"}}").unwrap(),
      false,
    ),
    (
      @doclet.Doc([]),
      @doclet.parse_json("{\"$addToSet\":{\"tags\":\"a\"}}").unwrap(),
      true,
    ),
    (
      @doclet.Doc([]),
      @doclet.parse_json("{\"$addToSet\":{\"tags\":\"c\"}}").unwrap(),
      true,
    ),
  ]
  for op in u_ops {
    if op.2 {
      assert_eq(sc.update_many(op.0, op.1), ic.update_many(op.0, op.1))
    } else {
      assert_eq(sc.update_one(op.0, op.1), ic.update_one(op.0, op.1))
    }
    for
      q in [
        "{\"tags\":\"a\"}", "{\"tags\":\"b\"}", "{\"tags\":\"c\"}", "{\"tags\":{\"$size\":2}}",
        "{\"tags\":{\"$size\":3}}",
      ] {
      let fv = @doclet.parse_json(q).unwrap()
      assert_eq(feat_sorted_sigs(sc.find(fv)), feat_sorted_sigs(ic.find(fv)))
    }
  }
}

///|
test "auto id boundary near int32 max monotonic cap and explicit id recovery" {
  let c1 = @doclet.new_collection("id_cap1")
  assert_true(
    c1.try_insert_one(@doclet.Doc([("_id", @doclet.Int(2147483646))]))
    is Some(_),
  )
  // Next auto-insert cleanly assigns Int32::max_value without overflow
  let at_max = c1
    .try_insert_one(@doclet.Doc([("k", @doclet.Str("m"))]))
    .unwrap()
  assert_eq(at_max.get_field("_id").unwrap().to_json(), "2147483647")
  // Once 2147483647 is occupied, further auto-inserts return None immediately
  assert_true(c1.try_insert_one(@doclet.Doc([("k", @doclet.Str("x"))])) is None)
  // WAL log_insert_one / log_upsert append 0 records on auto-_id max conflict
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let live = @doclet.new_collection("id_cap_wal")
  assert_true(
    live.log_insert_one(
      wal,
      @doclet.Doc([("_id", @doclet.Int(2147483646)), ("tag", @doclet.Str("hi"))]),
    )
    is Some(_),
  )
  assert_true(
    live.log_insert_one(wal, @doclet.Doc([("tag", @doclet.Str("mx"))]))
    is Some(_),
  )
  let wal_len_before = @doclet.WalStorage::read_all(wal, "id_cap_wal").length()
  assert_true(
    live.log_insert_one(wal, @doclet.Doc([("tag", @doclet.Str("overflow"))]))
    is None,
  )
  assert_eq(
    live.log_upsert(
      wal,
      @doclet.Doc([("tag", @doclet.Str("overflow2"))]),
      @doclet.Doc([("$set", @doclet.Doc([("v", @doclet.Int(1))]))]),
    ),
    "conflict",
  )
  assert_eq(
    @doclet.WalStorage::read_all(wal, "id_cap_wal").length(),
    wal_len_before,
  )
  // Explicit inserts with free _ids still succeed and survive snapshot + WAL recovery
  assert_true(
    live.log_insert_one(
      wal,
      @doclet.Doc([("_id", @doclet.Int(1)), ("tag", @doclet.Str("one"))]),
    )
    is Some(_),
  )
  assert_true(
    live.log_insert_one(
      wal,
      @doclet.Doc([
        ("_id", @doclet.Str("custom")),
        ("tag", @doclet.Str("str_id")),
      ]),
    )
    is Some(_),
  )
  live.save_to(storage)
  let rec = @doclet.recover_collection(storage, wal, "id_cap_wal")
  assert_eq(rec.count(), 4)
  assert_eq(
    feat_sorted_sigs(rec.find(@doclet.Doc([]))),
    feat_sorted_sigs(live.find(@doclet.Doc([]))),
  )
  // Deleting 2147483647 frees it for the next auto-insert
  assert_eq(rec.delete_one(@doclet.Doc([("_id", @doclet.Int(2147483647))])), 1)
  let reclaimed = rec
    .try_insert_one(@doclet.Doc([("tag", @doclet.Str("again"))]))
    .unwrap()
  assert_eq(reclaimed.get_field("_id").unwrap().to_json(), "2147483647")
}

///|
test "elemMatch document filter rejects scalar elements and matches empty doc" {
  let make = fn() {
    let c = @doclet.new_collection("em_doc")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":\"s_num\",\"tags\":[1,2,3]}").unwrap(),
      @doclet.parse_json("{\"k\":\"s_nil\",\"tags\":[\"a\",null]}").unwrap(),
      @doclet.parse_json("{\"k\":\"empty\",\"tags\":[]}").unwrap(),
      @doclet.parse_json("{\"k\":\"mix_nil\",\"tags\":[1,{\"status\":null}]}").unwrap(),
      @doclet.parse_json("{\"k\":\"mix_empty\",\"tags\":[1,{}]}").unwrap(),
      @doclet.parse_json(
        "{\"k\":\"docs\",\"tags\":[{\"status\":\"ok\"},{\"other\":1}]}",
      ).unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["tags"])
  let cases = [
    ("{\"tags\":{\"$elemMatch\":{\"status\":null}}}", 3),
    ("{\"tags\":{\"$elemMatch\":{\"status\":{\"$exists\":false}}}}", 2),
    ("{\"tags\":{\"$elemMatch\":{\"status\":{\"$ne\":\"ok\"}}}}", 3),
    ("{\"tags\":{\"$elemMatch\":{\"$nor\":[{\"a\":1}]}}}", 3),
    ("{\"tags\":{\"$elemMatch\":{}}}", 5),
    ("{\"tags\":{\"$elemMatch\":{\"$gte\":2,\"$lte\":3}}}", 1),
  ]
  for pair in cases {
    let f = @doclet.parse_json(pair.0).unwrap()
    assert_eq(scan.count_documents(f), pair.1)
    assert_eq(ix.count_documents(f), pair.1)
    assert_eq(feat_sorted_sigs(scan.find(f)), feat_sorted_sigs(ix.find(f)))
  }
  // Direct matches() checks on non-document values
  assert_true(
    !@doclet.matches(
      @doclet.Int(1),
      @doclet.parse_json("{\"a\":null}").unwrap(),
    ),
  )
  assert_true(
    !@doclet.matches(
      @doclet.Null,
      @doclet.parse_json("{\"a\":{\"$exists\":false}}").unwrap(),
    ),
  )
  assert_true(@doclet.matches(@doclet.Int(1), @doclet.Doc([])))
}

///|
test "set operator and upsert seed guard arrays while allowing scalar overwrite" {
  let orig = @doclet.parse_json(
    "{\"items\":[{\"sku\":\"a\"}],\"x\":5,\"meta\":{\"ok\":1,\"arr\":[1,2]}}",
  ).unwrap()
  let noop = @doclet.apply_update(
    orig,
    @doclet.parse_json("{\"$set\":{\"items.sku\":\"b\",\"meta.arr.k\":1}}").unwrap(),
  )
  assert_eq(noop.to_json(), orig.to_json())
  // Replacing the array leaf itself still succeeds
  let replaced = @doclet.apply_update(
    orig,
    @doclet.parse_json("{\"$set\":{\"items\":[9]}}").unwrap(),
  )
  assert_eq(replaced.get_field("items").unwrap().to_json(), "[9]")
  // Overwriting a scalar intermediate and setting nested Doc/missing paths work
  let good = @doclet.apply_update(
    orig,
    @doclet.parse_json(
      "{\"$set\":{\"x.y\":2,\"meta.extra\":9,\"fresh.deep.val\":7}}",
    ).unwrap(),
  )
  assert_eq(good.get_path("x.y").unwrap().to_json(), "2")
  assert_eq(good.get_path("meta.extra").unwrap().to_json(), "9")
  assert_eq(good.get_path("fresh.deep.val").unwrap().to_json(), "7")
  assert_eq(good.get_path("meta.ok").unwrap().to_json(), "1")
  // update_one / update_many on indexed collection keep COLLSCAN == IXSCAN
  let make = fn() {
    let c = @doclet.new_collection("set_guard")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":1,\"items\":[{\"sku\":\"a\"}],\"x\":5}").unwrap(),
      @doclet.parse_json("{\"k\":2,\"items\":[{\"sku\":\"b\"}],\"x\":9}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["k"])
  let bad_u = @doclet.parse_json("{\"$set\":{\"items.sku\":\"z\"}}").unwrap()
  assert_eq(
    scan.update_one(@doclet.parse_json("{\"k\":1}").unwrap(), bad_u),
    ix.update_one(@doclet.parse_json("{\"k\":1}").unwrap(), bad_u),
  )
  assert_eq(
    scan.update_many(@doclet.Doc([]), bad_u),
    ix.update_many(@doclet.Doc([]), bad_u),
  )
  assert_eq(
    feat_sorted_sigs(scan.find(@doclet.Doc([]))),
    feat_sorted_sigs(ix.find(@doclet.Doc([]))),
  )
  assert_eq(
    ix
    .find_one(@doclet.parse_json("{\"k\":1}").unwrap())
    .unwrap()
    .get_field("items")
    .unwrap()
    .to_json(),
    "[{\"sku\":\"a\"}]",
  )
  // upsert seed_from_filter must not clobber array with conflicting dotted equality
  let up = @doclet.new_collection("ups_seed")
  assert_eq(
    up.upsert(
      @doclet.parse_json("{\"items\":[1,2],\"items.x\":3}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"ok\":true}}").unwrap(),
    ),
    "inserted",
  )
  let seeded = up.find_one(@doclet.Doc([])).unwrap()
  assert_eq(seeded.get_field("items").unwrap().to_json(), "[1,2]")
  assert_eq(seeded.get_field("ok").unwrap().to_json(), "true")
}

///|
test "projection missing computed unset group expr dedup and corrupted snapshot docs" {
  let d1 = @doclet.parse_json(
    "{\"_id\":1,\"name\":\"Ada\",\"secret\":\"s\",\"items\":[1,2]}",
  ).unwrap()
  let p1 = @doclet.project_document(
    d1,
    @doclet.parse_json(
      "{\"secret\":0,\"name\":\"$missing\",\"items.x\":\"$missing\"}",
    ).unwrap(),
  )
  assert_true(p1.get_field("secret") is None)
  assert_true(p1.get_field("name") is None)
  assert_eq(p1.get_field("items").unwrap().to_json(), "[1,2]")
  let d2 = @doclet.parse_json(
    "{\"_id\":1,\"user\":{\"name\":\"a\",\"age\":10}}",
  ).unwrap()
  let p2 = @doclet.project_document(
    d2,
    @doclet.parse_json("{\"user\":1,\"user.name\":\"$missing\"}").unwrap(),
  )
  assert_eq(p2.to_json(), "{\"_id\":1,\"user\":{\"age\":10}}")
  // Duplicate key in compound $group _id keeps last value without duplicate JSON key
  let col = @doclet.new_collection("grp_dup_id")
  let _ = col.insert_one(
    @doclet.parse_json("{\"a\":\"old\",\"b\":\"new\"}").unwrap(),
  )
  let grouped = col.aggregate([
    @doclet.Doc([
      (
        "$group",
        @doclet.Doc([
          (
            "_id",
            @doclet.Doc([("k", @doclet.Str("$a")), ("k", @doclet.Str("$b"))]),
          ),
          ("c", @doclet.Doc([("$count", @doclet.Doc([]))])),
        ]),
      ),
    ]),
  ])
  assert_eq(grouped.length(), 1)
  assert_eq(grouped[0].to_json(), "{\"_id\":{\"k\":\"new\"},\"c\":1}")
  // Corrupted snapshot skips non-Doc entries inside docs array
  let bad_snap = "{\"name\":\"bad_docs\",\"nextId\":1,\"indexes\":[],\"docs\":[123,null,\"bad\",[],{\"_id\":5,\"ok\":true}]}"
  let restored = @doclet.restore_collection(bad_snap).unwrap()
  assert_eq(restored.count(), 1)
  assert_eq(
    restored.find_one(@doclet.Doc([])).unwrap().to_json(),
    "{\"_id\":5,\"ok\":true}",
  )
  let next_doc = restored
    .try_insert_one(@doclet.Doc([("ok", @doclet.Bool(false))]))
    .unwrap()
  assert_eq(next_doc.get_field("_id").unwrap().to_json(), "6")
}

///|
test "cross-target numeric json roundtrip and 2000-doc scale aggregate recovery" {
  // Numeric & Unicode JSON round-trips across all targets
  let rt_inputs = [
    "-0", "-0.0", "1e25", "1e-25", "-1e-100", "2147483647", "-2147483648", "2147483648",
    "-2147483649", "\"\\u0000\"", "\"\\uD83D\\uDE00\"",
  ]
  for raw in rt_inputs {
    let v = @doclet.parse_json(raw).unwrap()
    let encoded = v.to_json()
    let reparsed = @doclet.parse_json(encoded).unwrap()
    assert_true(@doclet.values_equal(v, reparsed))
  }
  assert_eq(@doclet.parse_json("\"\\u0000\"").unwrap().to_json(), "\"\\u0000\"")
  for bad in ["\"\\uD800\"", "\"\\uDC00\"", "\"\\uD800abc\"", "1e309"] {
    assert_true(@doclet.parse_json(bad) is None)
  }
  // 2,000-doc scale test with Database checkpoint/recovery + aggregation
  let db_scan = @doclet.new_database("scale_scan")
  let db_ix = @doclet.new_database("scale_ix")
  let scan = db_scan.collection("orders")
  let ix = db_ix.collection("orders")
  let _ = ix.create_index(["region", "score"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["vip"])
  let _ = ix.create_sparse_unique_index(["code"])
  let regions = ["north", "south", "east", "west"]
  let tag_pool = ["a", "b", "c", "d", "e"]
  for i = 0; i < 2000; i = i + 1 {
    let tags : Array[@doclet.Value] = [
      @doclet.Str(tag_pool[i % 5]),
      @doclet.Str(tag_pool[i / 5 % 5]),
    ]
    let fields : Array[(String, @doclet.Value)] = [
      ("region", @doclet.Str(regions[i % 4])),
      ("score", @doclet.Int(i % 200)),
      ("amt", @doclet.Int(1 + i % 50)),
      ("tags", @doclet.Arr(tags)),
    ]
    if i % 10 == 0 {
      fields.push(("vip", @doclet.Bool(true)))
      fields.push(("code", @doclet.Str("VIP-\{i}")))
    }
    let d = @doclet.Doc(fields)
    let _ = scan.insert_one(d)
    let _ = ix.insert_one(d)
  }
  let q = @doclet.parse_json(
    "{\"region\":\"east\",\"score\":{\"$gte\":50,\"$lt\":120}}",
  ).unwrap()
  assert_eq(ix.explain(q).stage, "IXSCAN")
  let proj = @doclet.parse_json("{\"_id\":1,\"region\":1,\"score\":1}").unwrap()
  let opts : @doclet.FindOptions = {
    sort_field: "_id",
    sort_desc: false,
    skip: 5,
    limit: 20,
  }
  assert_eq(
    scan.find_projected(q, proj, options=opts).map(fn(v) { v.to_json() }),
    ix.find_projected(q, proj, options=opts).map(fn(v) { v.to_json() }),
  )
  let pipe = [
    @doclet.Doc([("$match", q)]),
    @doclet.parse_json("{\"$unwind\":\"$tags\"}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$tags\",\"total\":{\"$sum\":\"$amt\"},\"c\":{\"$count\":{}}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"total\":-1,\"_id\":1}}").unwrap(),
    @doclet.parse_json(
      "{\"$project\":{\"_id\":0,\"tag\":\"$_id\",\"total\":1,\"c\":1}}",
    ).unwrap(),
    @doclet.parse_json("{\"$skip\":1}").unwrap(),
    @doclet.parse_json("{\"$limit\":3}").unwrap(),
  ]
  assert_eq(
    scan.aggregate(pipe).map(fn(v) { v.to_json() }),
    ix.aggregate(pipe).map(fn(v) { v.to_json() }),
  )
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  db_ix.checkpoint(storage, wal)
  let recovered = @doclet.recover_database(storage, wal, "scale_ix")
  let rec_orders = recovered.get_collection("orders").unwrap()
  assert_eq(rec_orders.count(), 2000)
  assert_eq(rec_orders.explain(q).stage, "IXSCAN")
  assert_eq(
    rec_orders.aggregate(pipe).map(fn(v) { v.to_json() }),
    scan.aggregate(pipe).map(fn(v) { v.to_json() }),
  )
  assert_true(
    rec_orders.try_insert_one(
      @doclet.parse_json("{\"code\":\"VIP-10\"}").unwrap(),
    )
    is None,
  )
  assert_true(
    rec_orders.try_insert_one(
      @doclet.parse_json("{\"region\":\"east\"}").unwrap(),
    )
    is Some(_),
  )
}

///|
test "corrupted wal non-doc insert duplicate-id snapshot and group acc dedup" {
  let col = @doclet.new_collection("wal_nondoc")
  let applied = col.replay_wal([
    "{\"op\":\"insert\",\"doc\":123}", "{\"op\":\"insert\",\"doc\":null}", "{\"op\":\"insert\",\"doc\":[]}",
    "{\"op\":\"insert\",\"doc\":\"str\"}", "{\"op\":\"insert\",\"doc\":{\"name\":\"ok1\"}}",
    "{\"op\":\"insert\",\"doc\":{\"name\":\"ok2\"}}",
  ])
  assert_eq(applied, 2)
  assert_eq(col.count(), 2)
  assert_eq(
    col
    .find_one(@doclet.Doc([("name", @doclet.Str("ok1"))]))
    .unwrap()
    .get_field("_id")
    .unwrap()
    .to_json(),
    "1",
  )
  // Corrupted snapshot containing duplicate _id keeps first doc and stays updatable
  let dup_snap = "{\"name\":\"dup_id\",\"nextId\":1,\"indexes\":[],\"docs\":[{\"_id\":1,\"v\":\"a\"},{\"_id\":1,\"v\":\"b\"},{\"_id\":2,\"v\":\"c\"}]}"
  let restored = @doclet.restore_collection(dup_snap).unwrap()
  assert_eq(restored.count(), 2)
  assert_eq(
    restored
    .find_one(@doclet.Doc([("_id", @doclet.Int(1))]))
    .unwrap()
    .get_field("v")
    .unwrap()
    .to_json(),
    "\"a\"",
  )
  assert_eq(
    restored
    .find_one(@doclet.Doc([("_id", @doclet.Int(2))]))
    .unwrap()
    .get_field("v")
    .unwrap()
    .to_json(),
    "\"c\"",
  )
  assert_eq(
    restored.update_one(
      @doclet.Doc([("_id", @doclet.Int(1))]),
      @doclet.parse_json("{\"$set\":{\"v\":\"a2\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    restored
    .find_one(@doclet.Doc([("_id", @doclet.Int(1))]))
    .unwrap()
    .get_field("v")
    .unwrap()
    .to_json(),
    "\"a2\"",
  )
  // Duplicate accumulator key in $group spec uses last-write-wins
  let grp_col = @doclet.new_collection("grp_acc_dup")
  let _ = grp_col.insert_many([
    @doclet.parse_json("{\"g\":\"x\",\"a\":1,\"b\":10}").unwrap(),
    @doclet.parse_json("{\"g\":\"x\",\"a\":2,\"b\":20}").unwrap(),
  ])
  let grp = grp_col.aggregate([
    @doclet.Doc([
      (
        "$group",
        @doclet.Doc([
          ("_id", @doclet.Str("$g")),
          (
            "s",
            @doclet.Doc([
              ("$sum", @doclet.Str("$a")),
              ("$sum", @doclet.Str("$b")),
            ]),
          ),
        ]),
      ),
    ]),
  ])
  assert_eq(grp.length(), 1)
  assert_eq(grp[0].to_json(), "{\"_id\":\"x\",\"s\":30}")
}

///|
test "rfc8259 exhaustive json grammar unicode boundaries and depth 256 limit" {
  let bad_inputs = [
    "01", "-01", "-00", "+1", "1.", ".5", "-.", "1e", "1e+", "1e-", "1e+a", "-",
    "[1,]", "{\"a\":1,}", "{a:1}", "'a'", "1 2", "{}[]", " \t\r\n", "\"\\u123\"",
    "\"\\u123G\"", "\"\\uD800\\uD800\"", "\"\\uDC00\\uD800\"", "\"\\uD800\\u0041\"",
    "\"\u{00}\"", "\"\u{09}\"", "\"\u{0a}\"", "\"\u{1f}\"",
  ]
  for bad in bad_inputs {
    assert_true(@doclet.parse_json(bad) is None)
  }
  let good_unicode = [
    "\"\\u0000\"", "\"\\u001f\"", "\"\\u007f\"", "\"\\uD7FF\"", "\"\\uE000\"", "\"\\uFFFF\"",
    "\"\\uD800\\uDC00\"", "\"\\uDBFF\\uDFFF\"",
  ]
  for raw in good_unicode {
    let v = @doclet.parse_json(raw).unwrap()
    let reparsed = @doclet.parse_json(v.to_json()).unwrap()
    assert_true(@doclet.values_equal(v, reparsed))
  }
  let build_arr = fn(depth : Int32) {
    let buf = StringBuilder::StringBuilder()
    for i = 0; i < depth; i = i + 1 {
      let _ = i
      buf.write_char('[')
    }
    buf.write_char('1')
    for i = 0; i < depth; i = i + 1 {
      let _ = i
      buf.write_char(']')
    }
    buf.to_string()
  }
  let build_obj = fn(depth : Int32) {
    let buf = StringBuilder::StringBuilder()
    for i = 0; i < depth; i = i + 1 {
      let _ = i
      buf.write_string("{\"a\":")
    }
    buf.write_char('1')
    for i = 0; i < depth; i = i + 1 {
      let _ = i
      buf.write_char('}')
    }
    buf.to_string()
  }
  assert_true(@doclet.parse_json(build_arr(256)) is Some(_))
  assert_true(@doclet.parse_json(build_arr(257)) is None)
  assert_true(@doclet.parse_json(build_obj(256)) is Some(_))
  assert_true(@doclet.parse_json(build_obj(257)) is None)
}

///|
test "total order axioms reflexivity antisymmetry transitivity across all value types" {
  let nan = 0.0 / 0.0
  let inf = 1.0 / 0.0
  let neg_inf = -1.0 / 0.0
  let neg_zero = -0.0
  let vals : Array[@doclet.Value] = [
    @doclet.Null,
    @doclet.Int(-2147483648),
    @doclet.Int(-1),
    @doclet.Int(0),
    @doclet.Int(1),
    @doclet.Int(2147483647),
    @doclet.Double(neg_inf),
    @doclet.Double(-1.5),
    @doclet.Double(neg_zero),
    @doclet.Double(0.0),
    @doclet.Double(1.5),
    @doclet.Double(inf),
    @doclet.Double(nan),
    @doclet.Str(""),
    @doclet.Str("a"),
    @doclet.Str("ab"),
    @doclet.Str("b"),
    @doclet.Doc([]),
    @doclet.Doc([("a", @doclet.Int(1))]),
    @doclet.Doc([("a", @doclet.Int(2))]),
    @doclet.Doc([("b", @doclet.Int(1))]),
    @doclet.Arr([]),
    @doclet.Arr([@doclet.Int(1)]),
    @doclet.Arr([@doclet.Int(1), @doclet.Int(2)]),
    @doclet.Bool(false),
    @doclet.Bool(true),
  ]
  let n = vals.length()
  for i = 0; i < n; i = i + 1 {
    assert_eq(@doclet.compare_values(vals[i], vals[i]), 0)
    for j = 0; j < n; j = j + 1 {
      let ij = @doclet.compare_values(vals[i], vals[j])
      let ji = @doclet.compare_values(vals[j], vals[i])
      assert_eq(ij, -ji)
      if ij <= 0 {
        for k = 0; k < n; k = k + 1 {
          let jk = @doclet.compare_values(vals[j], vals[k])
          if jk <= 0 {
            let ik = @doclet.compare_values(vals[i], vals[k])
            assert_true(ik <= 0)
            if ij < 0 || jk < 0 {
              assert_true(ik < 0)
            }
          }
        }
      }
    }
  }
}

///|
test "end-to-end 500-op stateful fuzz oracle vs indexed wal recovery" {
  let rng = new_feat_rng(0x500F0229U)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let oracle = @doclet.new_collection("fuzz500")
  let engine = @doclet.new_collection("fuzz500")
  let _ = engine.log_create_index(wal, ["city", "score"])
  let _ = engine.log_create_index(wal, ["tags"])
  let _ = engine.log_create_index(wal, ["opt"], sparse=true)
  let _ = engine.log_create_index(wal, ["meta.tier"])
  let cities = ["BJ", "SH", "GZ", "SZ"]
  let tag_pool = ["ai", "db", "cli", "web", "wasm"]
  let rand_doc = fn() {
    let tags : Array[@doclet.Value] = []
    let nt = rng.next_int(4)
    for j = 0; j < nt; j = j + 1 {
      let _ = j
      tags.push(@doclet.Str(tag_pool[rng.next_int(5)]))
    }
    let fields : Array[(String, @doclet.Value)] = [
      ("city", @doclet.Str(cities[rng.next_int(4)])),
      ("score", @doclet.Int(rng.next_int(40))),
      ("tags", @doclet.Arr(tags)),
      ("meta", @doclet.Doc([("tier", @doclet.Int(rng.next_int(4)))])),
    ]
    let opt_r = rng.next_int(3)
    if opt_r == 1 {
      fields.push(("opt", @doclet.Null))
    } else if opt_r == 2 {
      fields.push(("opt", @doclet.Int(rng.next_int(5))))
    }
    @doclet.Doc(fields)
  }
  let rand_filter = fn() {
    match rng.next_int(6) {
      0 => @doclet.Doc([("city", @doclet.Str(cities[rng.next_int(4)]))])
      1 =>
        @doclet.Doc([
          ("city", @doclet.Str(cities[rng.next_int(4)])),
          (
            "score",
            @doclet.Doc([
              ("$gte", @doclet.Int(rng.next_int(20))),
              ("$lt", @doclet.Int(20 + rng.next_int(20))),
            ]),
          ),
        ])
      2 => @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))])
      3 => @doclet.Doc([("meta.tier", @doclet.Int(rng.next_int(4)))])
      4 =>
        if rng.next_int(2) == 0 {
          @doclet.Doc([("opt", @doclet.Null)])
        } else {
          @doclet.Doc([("opt", @doclet.Int(rng.next_int(5)))])
        }
      _ =>
        @doclet.Doc([
          ("score", @doclet.Doc([("$gte", @doclet.Int(rng.next_int(30)))])),
        ])
    }
  }
  let rand_update = fn() {
    match rng.next_int(6) {
      0 =>
        @doclet.Doc([
          (
            "$set",
            @doclet.Doc([
              ("city", @doclet.Str(cities[rng.next_int(4)])),
              ("meta.tier", @doclet.Int(rng.next_int(4))),
            ]),
          ),
        ])
      1 => @doclet.Doc([("$unset", @doclet.Doc([("opt", @doclet.Int(1))]))])
      2 =>
        @doclet.Doc([
          ("$inc", @doclet.Doc([("score", @doclet.Int(rng.next_int(5) - 2))])),
        ])
      3 =>
        @doclet.Doc([
          (
            "$push",
            @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))]),
          ),
        ])
      4 =>
        @doclet.Doc([
          (
            "$addToSet",
            @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))]),
          ),
        ])
      _ =>
        @doclet.Doc([
          (
            "$pull",
            @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))]),
          ),
        ])
    }
  }
  let check_queries = [
    @doclet.Doc([]),
    @doclet.parse_json("{\"city\":\"BJ\"}").unwrap(),
    @doclet.parse_json("{\"city\":\"SH\",\"score\":{\"$gt\":10,\"$lt\":30}}").unwrap(),
    @doclet.parse_json("{\"city\":{\"$in\":[\"BJ\",\"GZ\"]}}").unwrap(),
    @doclet.parse_json("{\"city\":{\"$nin\":[\"SZ\"]}}").unwrap(),
    @doclet.parse_json("{\"opt\":{\"$exists\":true}}").unwrap(),
    @doclet.parse_json("{\"opt\":null}").unwrap(),
    @doclet.parse_json("{\"opt\":2}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$size\":2}}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$elemMatch\":{\"$eq\":\"ai\"}}}").unwrap(),
    @doclet.parse_json("{\"$or\":[{\"meta.tier\":1},{\"tags\":\"db\"}]}").unwrap(),
    @doclet.parse_json(
      "{\"$nor\":[{\"city\":\"BJ\"},{\"score\":{\"$gte\":25}}]}",
    ).unwrap(),
  ]
  let proj = @doclet.parse_json("{\"_id\":1,\"who\":\"$city\",\"score\":1}").unwrap()
  let proj_opts : @doclet.FindOptions = {
    sort_field: "_id",
    sort_desc: false,
    skip: 0,
    limit: 15,
  }
  let agg_pipe = [
    @doclet.parse_json("{\"$match\":{\"score\":{\"$gte\":5}}}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$tags\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$tags\",\"s\":{\"$sum\":\"$score\"},\"c\":{\"$count\":{}}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"s\":-1,\"_id\":1}}").unwrap(),
    @doclet.parse_json(
      "{\"$project\":{\"_id\":0,\"tag\":\"$_id\",\"s\":1,\"c\":1}}",
    ).unwrap(),
    @doclet.parse_json("{\"$skip\":0}").unwrap(),
    @doclet.parse_json("{\"$limit\":4}").unwrap(),
  ]
  for step = 1; step <= 500; step = step + 1 {
    if step == 125 || step == 250 || step == 375 {
      engine.checkpoint(storage, wal)
    }
    let op = rng.next_int(10)
    if op < 4 {
      let d = rand_doc()
      let r_o = oracle.try_insert_one(d)
      let r_e = engine.log_insert_one(wal, d)
      assert_eq(r_e.map(fn(v) { v.to_json() }), r_o.map(fn(v) { v.to_json() }))
    } else if op == 4 {
      let f = rand_filter()
      let u = rand_update()
      assert_eq(engine.log_update_one(wal, f, u), oracle.update_one(f, u))
    } else if op == 5 {
      let f = rand_filter()
      let u = rand_update()
      assert_eq(engine.log_update_many(wal, f, u), oracle.update_many(f, u))
    } else if op == 6 {
      let f = rand_filter()
      let u = rand_update()
      assert_eq(engine.log_upsert(wal, f, u), oracle.upsert(f, u))
    } else if op == 7 {
      let f = rand_filter()
      assert_eq(engine.log_delete_one(wal, f), oracle.delete_one(f))
    } else if op == 8 {
      let f = rand_filter()
      assert_eq(engine.log_delete_many(wal, f), oracle.delete_many(f))
    } else if rng.next_int(2) == 0 {
      let _ = engine.log_create_index(wal, ["score"])
    } else {
      let _ = engine.log_drop_index(wal, "score_1")
    }
    if step % 50 == 0 {
      for q in check_queries {
        assert_eq(
          feat_sorted_sigs(engine.find(q)),
          feat_sorted_sigs(oracle.find(q)),
        )
      }
      assert_eq(
        engine
        .find_projected(@doclet.Doc([]), proj, options=proj_opts)
        .map(fn(v) { v.to_json() }),
        oracle
        .find_projected(@doclet.Doc([]), proj, options=proj_opts)
        .map(fn(v) { v.to_json() }),
      )
      assert_eq(
        engine.aggregate(agg_pipe).map(fn(v) { v.to_json() }),
        oracle.aggregate(agg_pipe).map(fn(v) { v.to_json() }),
      )
      let rec = @doclet.recover_collection(storage, wal, "fuzz500")
      assert_eq(
        feat_sorted_sigs(rec.find(@doclet.Doc([]))),
        feat_sorted_sigs(oracle.find(@doclet.Doc([]))),
      )
      assert_eq(rec.index_names(), engine.index_names())
    }
  }
}

///|
test "projection field swap nested 2d elemMatch unwind null and duplicate filter keys" {
  // Field swap in inclusion and exclusion modes
  let swap_doc = @doclet.parse_json(
    "{\"_id\":1,\"a\":10,\"b\":20,\"secret\":\"s\"}",
  ).unwrap()
  assert_eq(
    @doclet.project_document(
      swap_doc,
      @doclet.parse_json("{\"_id\":0,\"a\":\"$b\",\"b\":\"$a\"}").unwrap(),
    ).to_json(),
    "{\"a\":20,\"b\":10}",
  )
  let swap_exc = @doclet.project_document(
    swap_doc,
    @doclet.parse_json("{\"secret\":0,\"a\":\"$b\",\"b\":\"$a\"}").unwrap(),
  )
  assert_true(swap_exc.get_field("secret") is None)
  assert_eq(swap_exc.get_field("a").unwrap().to_json(), "20")
  assert_eq(swap_exc.get_field("b").unwrap().to_json(), "10")
  // Nested 2D $elemMatch verified COLLSCAN == IXSCAN
  let make_mat = fn() {
    let c = @doclet.new_collection("mat2d")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":\"hit\",\"matrix\":[[1,2],[3,4]]}").unwrap(),
      @doclet.parse_json("{\"k\":\"miss\",\"matrix\":[[1,2],[3]]}").unwrap(),
      @doclet.parse_json("{\"k\":\"empty\",\"matrix\":[]}").unwrap(),
    ])
    c
  }
  let m_scan = make_mat()
  let m_ix = make_mat()
  let _ = m_ix.create_index(["matrix"])
  let q2d = @doclet.parse_json(
    "{\"matrix\":{\"$elemMatch\":{\"$elemMatch\":{\"$gt\":3}}}}",
  ).unwrap()
  assert_eq(m_scan.count_documents(q2d), 1)
  assert_eq(m_ix.count_documents(q2d), 1)
  assert_eq(
    feat_sorted_sigs(m_scan.find(q2d)),
    feat_sorted_sigs(m_ix.find(q2d)),
  )
  // $unwind emits [null] element even when preserveNullAndEmptyArrays is false
  let uw_nil = @doclet.new_collection("uw_nil")
  let _ = uw_nil.insert_one(@doclet.parse_json("{\"tags\":[null]}").unwrap())
  let uw_out = uw_nil.aggregate([
    @doclet.parse_json("{\"$unwind\":\"$tags\"}").unwrap(),
  ])
  assert_eq(uw_out.length(), 1)
  assert_eq(uw_out[0].get_field("tags").unwrap().to_json(), "null")
  // Hand-constructed duplicate top-level filter keys and duplicate operator keys
  let make_dk = fn() {
    let c = @doclet.new_collection("dup_f")
    let _ = c.insert_many([
      @doclet.parse_json("{\"tags\":[\"a\",\"b\"],\"score\":10}").unwrap(),
      @doclet.parse_json("{\"tags\":[\"a\"],\"score\":25}").unwrap(),
      @doclet.parse_json("{\"tags\":[\"b\"],\"score\":3}").unwrap(),
    ])
    c
  }
  let dk_scan = make_dk()
  let dk_ix = make_dk()
  let _ = dk_ix.create_index(["tags"])
  let _ = dk_ix.create_index(["score"])
  let dup_top = @doclet.Doc([
    ("tags", @doclet.Str("a")),
    ("tags", @doclet.Str("b")),
  ])
  let dup_op = @doclet.Doc([
    ("score", @doclet.Doc([("$gt", @doclet.Int(20)), ("$gt", @doclet.Int(5))])),
  ])
  for fq in [dup_top, dup_op] {
    assert_eq(
      feat_sorted_sigs(dk_scan.find(fq)),
      feat_sorted_sigs(dk_ix.find(fq)),
    )
  }
  // Empty-string and dot-edge keys across insert, index, query, and projection
  let make_edge = fn() {
    let c = @doclet.new_collection("edge_keys")
    let _ = c.insert_one(
      @doclet.Doc([
        ("", @doclet.Str("empty_k")),
        ("", @doclet.Doc([("a", @doclet.Int(1))])),
        ("a", @doclet.Doc([("", @doclet.Int(2))])),
      ]),
    )
    let _ = c.insert_one(@doclet.Doc([("", @doclet.Str("other"))]))
    c
  }
  let e_scan = make_edge()
  let e_ix = make_edge()
  let _ = e_ix.create_index([""])
  let _ = e_ix.create_index([".a"])
  let _ = e_ix.create_index(["a."])
  for
    q in [
      @doclet.Doc([("", @doclet.Str("other"))]),
      @doclet.Doc([(".a", @doclet.Int(1))]),
      @doclet.Doc([("a.", @doclet.Int(2))]),
    ] {
    assert_eq(feat_sorted_sigs(e_scan.find(q)), feat_sorted_sigs(e_ix.find(q)))
  }
  let edge_proj = @doclet.project_document(
    @doclet.Doc([
      ("_id", @doclet.Int(1)),
      ("", @doclet.Doc([("a", @doclet.Int(7))])),
      ("a", @doclet.Doc([("", @doclet.Int(8))])),
    ]),
    @doclet.Doc([
      ("_id", @doclet.Int(0)),
      (".a", @doclet.Int(1)),
      ("a.", @doclet.Int(1)),
    ]),
  )
  assert_eq(edge_proj.to_json(), "{\"\":{\"a\":7},\"a\":{\"\":8}}")
}
