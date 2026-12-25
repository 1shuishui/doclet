///|
priv struct Rng {
  mut state : UInt32
}

///|
fn new_rng(seed : UInt32) -> Rng {
  { state: if seed == 0 { 1 } else { seed }, }
}

///|
fn Rng::next_u32(self : Rng) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
fn Rng::next_int(self : Rng, limit : Int32) -> Int32 {
  (self.next_u32() % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn sorted_doc_sigs(docs : Array[@doclet.Value]) -> Array[String] {
  let out : Array[String] = []
  for d in docs {
    let id = match d.get_field("_id") {
      Some(v) => v.to_json()
      None => "missing"
    }
    out.push("\{id}:\{d.to_json()}")
  }
  out.sort()
  out
}

///|
fn assert_same_results(
  scan_col : @doclet.Collection,
  ix_col : @doclet.Collection,
  filter : @doclet.Value,
) -> Unit raise {
  let s = scan_col.explain(filter)
  let x = ix_col.explain(filter)
  assert_eq(s.n_returned, x.n_returned)
  assert_eq(sorted_doc_sigs(s.results), sorted_doc_sigs(x.results))
}

///|
fn rand_city(rng : Rng) -> String {
  match rng.next_int(4) {
    0 => "BJ"
    1 => "SH"
    2 => "GZ"
    _ => "SZ"
  }
}

///|
fn rand_tag(rng : Rng) -> String {
  match rng.next_int(5) {
    0 => "a"
    1 => "b"
    2 => "c"
    3 => "d"
    _ => "e"
  }
}

///|
fn rand_sku(rng : Rng) -> String {
  match rng.next_int(4) {
    0 => "x"
    1 => "y"
    2 => "z"
    _ => "w"
  }
}

///|
fn rand_scalar_val(rng : Rng) -> @doclet.Value {
  match rng.next_int(7) {
    0 => @doclet.Null
    1 => @doclet.Bool(rng.next_int(2) == 0)
    2 => @doclet.Int(rng.next_int(10) - 3)
    3 => @doclet.Double((rng.next_int(20) - 6).to_double() / 2.0)
    4 => @doclet.Str(rand_tag(rng))
    5 => @doclet.Int(rng.next_int(3))
    _ => @doclet.Double(rng.next_int(3).to_double())
  }
}

///|
fn rand_doc(rng : Rng) -> @doclet.Value {
  let fields : Array[(String, @doclet.Value)] = []
  if rng.next_int(10) != 0 {
    fields.push(("city", @doclet.Str(rand_city(rng))))
  }
  match rng.next_int(6) {
    0 => ()
    1 => fields.push(("age", @doclet.Int(10 + rng.next_int(50))))
    2 =>
      fields.push(("age", @doclet.Double(10.5 + rng.next_int(50).to_double())))
    3 => fields.push(("age", @doclet.Null))
    4 => fields.push(("age", @doclet.Str(rand_tag(rng))))
    _ => fields.push(("age", @doclet.Int(20 + rng.next_int(5))))
  }
  match rng.next_int(5) {
    0 => ()
    1 => fields.push(("scores", @doclet.Int(rng.next_int(60))))
    _ => {
      let arr : Array[@doclet.Value] = []
      let n = rng.next_int(5)
      for i = 0; i < n; i = i + 1 {
        if rng.next_int(4) == 0 {
          arr.push(@doclet.Double(rng.next_int(60).to_double() + 0.5))
        } else {
          arr.push(@doclet.Int(rng.next_int(60)))
        }
      }
      fields.push(("scores", @doclet.Arr(arr)))
    }
  }
  match rng.next_int(5) {
    0 => ()
    1 => fields.push(("tags", @doclet.Str(rand_tag(rng))))
    _ => {
      let arr : Array[@doclet.Value] = []
      let n = rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        arr.push(@doclet.Str(rand_tag(rng)))
      }
      fields.push(("tags", @doclet.Arr(arr)))
    }
  }
  match rng.next_int(4) {
    0 => ()
    1 =>
      fields.push(
        ("meta", @doclet.Doc([("active", @doclet.Bool(rng.next_int(2) == 0))])),
      )
    2 => fields.push(("meta", @doclet.Doc([("tier", @doclet.Null)])))
    _ =>
      fields.push(
        (
          "meta",
          @doclet.Doc([
            ("tier", @doclet.Int(rng.next_int(4))),
            ("active", @doclet.Bool(rng.next_int(2) == 0)),
          ]),
        ),
      )
  }
  match rng.next_int(4) {
    0 => ()
    _ => {
      let items : Array[@doclet.Value] = []
      let n = rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        items.push(
          @doclet.Doc([
            ("sku", @doclet.Str(rand_sku(rng))),
            ("qty", @doclet.Int(rng.next_int(8))),
          ]),
        )
      }
      fields.push(("items", @doclet.Arr(items)))
    }
  }
  if rng.next_int(6) != 0 {
    fields.push(("val", rand_scalar_val(rng)))
  }
  @doclet.Doc(fields)
}

///|
fn rand_leaf_query(rng : Rng) -> @doclet.Value {
  match rng.next_int(14) {
    0 => @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])
    1 =>
      @doclet.Doc([
        ("city", @doclet.Doc([("$ne", @doclet.Str(rand_city(rng)))])),
      ])
    2 => {
      let lo = rng.next_int(55)
      let hi = rng.next_int(55)
      let lo_op = if rng.next_int(2) == 0 { "$gte" } else { "$gt" }
      let hi_op = if rng.next_int(2) == 0 { "$lte" } else { "$lt" }
      @doclet.Doc([
        (
          "age",
          @doclet.Doc([(lo_op, @doclet.Int(lo)), (hi_op, @doclet.Int(hi))]),
        ),
      ])
    }
    3 => {
      let lo = rng.next_int(60)
      let hi = rng.next_int(60)
      let lo_op = if rng.next_int(2) == 0 { "$gte" } else { "$gt" }
      let hi_op = if rng.next_int(2) == 0 { "$lte" } else { "$lt" }
      @doclet.Doc([
        (
          "scores",
          @doclet.Doc([(lo_op, @doclet.Int(lo)), (hi_op, @doclet.Int(hi))]),
        ),
      ])
    }
    4 => {
      let arr : Array[@doclet.Value] = []
      let n = rng.next_int(4)
      for i = 0; i < n; i = i + 1 {
        if rng.next_int(5) == 0 {
          arr.push(@doclet.Null)
        } else {
          arr.push(@doclet.Str(rand_tag(rng)))
        }
      }
      @doclet.Doc([("tags", @doclet.Doc([("$in", @doclet.Arr(arr))]))])
    }
    5 => {
      let arr : Array[@doclet.Value] = []
      let n = rng.next_int(3)
      for i = 0; i < n; i = i + 1 {
        arr.push(@doclet.Str(rand_city(rng)))
      }
      @doclet.Doc([("city", @doclet.Doc([("$nin", @doclet.Arr(arr))]))])
    }
    6 =>
      @doclet.Doc([
        (
          "meta.tier",
          @doclet.Doc([("$exists", @doclet.Bool(rng.next_int(2) == 0))]),
        ),
      ])
    7 =>
      @doclet.Doc([
        (
          "meta.tier",
          if rng.next_int(2) == 0 {
            @doclet.Null
          } else {
            @doclet.Doc([("$eq", @doclet.Null)])
          },
        ),
      ])
    8 =>
      @doclet.Doc([
        (
          "items",
          @doclet.Doc([
            (
              "$elemMatch",
              @doclet.Doc([
                (
                  "$or",
                  @doclet.Arr([
                    @doclet.Doc([("sku", @doclet.Str(rand_sku(rng)))]),
                    @doclet.Doc([
                      (
                        "qty",
                        @doclet.Doc([("$gte", @doclet.Int(rng.next_int(7)))]),
                      ),
                    ]),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ])
    9 =>
      @doclet.Doc([
        (
          "scores",
          @doclet.Doc([
            (
              "$elemMatch",
              @doclet.Doc([
                ("$gte", @doclet.Int(rng.next_int(40))),
                ("$lt", @doclet.Int(20 + rng.next_int(40))),
              ]),
            ),
          ]),
        ),
      ])
    10 => @doclet.Doc([("items.sku", @doclet.Str(rand_sku(rng)))])
    11 => @doclet.Doc([("val", @doclet.Doc([("$eq", rand_scalar_val(rng))]))])
    12 => @doclet.Doc([("val", @doclet.Doc([("$lt", rand_scalar_val(rng))]))])
    _ =>
      @doclet.Doc([
        ("tags", @doclet.Doc([("$gte", @doclet.Str(rand_tag(rng)))])),
      ])
  }
}

///|
test "stress differential fuzz collscan vs ixscan" {
  let rng = new_rng(0xC0FFEE42U)
  let scan_col = @doclet.new_collection("scan")
  let ix_col = @doclet.new_collection("ix")
  let _ = ix_col.create_index(["city", "age"])
  let _ = ix_col.create_index(["scores"])
  let _ = ix_col.create_index(["tags"])
  let _ = ix_col.create_index(["meta.tier", "age"])
  let _ = ix_col.create_index(["items.sku"])
  let _ = ix_col.create_index(["val"])
  for i = 0; i < 300; i = i + 1 {
    let d = rand_doc(rng)
    let _ = scan_col.insert_one(d)
    let _ = ix_col.insert_one(d)
  }
  // 220 randomized queries including nested $and/$or/$nor and multikey ranges
  for i = 0; i < 220; i = i + 1 {
    let filter = match rng.next_int(6) {
      0 => rand_leaf_query(rng)
      1 =>
        @doclet.Doc([
          ("$and", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      2 =>
        @doclet.Doc([
          ("$or", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      3 =>
        @doclet.Doc([
          ("$nor", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      4 =>
        @doclet.Doc([
          ("city", @doclet.Str(rand_city(rng))),
          (
            "scores",
            @doclet.Doc([
              ("$gte", @doclet.Int(rng.next_int(50))),
              ("$lt", @doclet.Int(rng.next_int(60))),
            ]),
          ),
        ])
      _ =>
        @doclet.Doc([
          ("meta.tier", @doclet.Int(rng.next_int(4))),
          (
            "$and",
            @doclet.Arr([
              rand_leaf_query(rng),
              @doclet.Doc([
                (
                  "$or",
                  @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)]),
                ),
              ]),
            ]),
          ),
        ])
    }
    assert_same_results(scan_col, ix_col, filter)
  }
}

///|
fn check_no_duplicate_ids(col : @doclet.Collection) -> Unit raise {
  let docs = col.find(@doclet.Doc([]))
  let ids : Array[String] = []
  for d in docs {
    match d.get_field("_id") {
      Some(v) => ids.push(v.to_json())
      None => ()
    }
  }
  ids.sort()
  for i = 1; i < ids.length(); i = i + 1 {
    assert_true(ids[i] != ids[i - 1])
  }
}

///|
fn verify_against_unindexed_clone(col : @doclet.Collection) -> Unit raise {
  let clone = @doclet.new_collection("clone")
  for d in col.find(@doclet.Doc([])) {
    let _ = clone.try_insert_one(d)
  }
  check_no_duplicate_ids(col)
  let probes = [
    "{\"city\":\"BJ\"}", "{\"city\":\"SH\",\"age\":{\"$gte\":20,\"$lt\":45}}", "{\"scores\":{\"$gte\":15,\"$lt\":35}}",
    "{\"tags\":\"a\"}", "{\"tags\":{\"$in\":[\"b\",\"c\",\"b\"]}}", "{\"meta.tier\":1}",
    "{\"meta.tier\":{\"$eq\":null}}", "{\"items.sku\":\"y\"}", "{\"items\":{\"$elemMatch\":{\"$or\":[{\"sku\":\"x\"},{\"qty\":{\"$gte\":5}}]}}}",
    "{\"$and\":[{\"city\":\"GZ\"},{\"age\":{\"$gt\":15}}]}", "{\"$or\":[{\"city\":\"SZ\"},{\"tags\":\"d\"}]}",
    "{\"$nor\":[{\"city\":\"BJ\"},{\"city\":\"SH\"}]}", "{\"val\":{\"$lt\":2}}",
    "{\"code\":{\"$exists\":true}}", "{\"city\":{\"$nin\":[\"BJ\",\"GZ\"]}}",
  ]
  for q in probes {
    let f = @doclet.parse_json(q).unwrap()
    assert_same_results(clone, col, f)
  }
  // Snapshot round-trip preserves counts, indexes, and probe results
  let restored = @doclet.restore_collection(col.snapshot()).unwrap()
  assert_eq(col.count(), restored.count())
  assert_eq(col.index_names(), restored.index_names())
  for q in probes {
    let f = @doclet.parse_json(q).unwrap()
    assert_same_results(clone, restored, f)
  }
}

///|
test "stress random interleaved crud and index drift" {
  let rng = new_rng(0xDEADBEEFU)
  let mut target = @doclet.new_collection("drift")
  let _ = target.create_index(["city", "age"])
  let _ = target.create_index(["scores"])
  let _ = target.create_unique_index(["code"])
  for i = 0; i < 40; i = i + 1 {
    let base = rand_doc(rng).set_path("code", @doclet.Str("c\{i}"))
    let _ = target.try_insert_one(base)
  }
  for step = 0; step < 250; step = step + 1 {
    match rng.next_int(12) {
      0 | 1 => {
        let code = "c\{rng.next_int(80)}"
        let d = rand_doc(rng).set_path("code", @doclet.Str(code))
        let _ = target.try_insert_one(d)
      }
      2 => {
        let batch : Array[@doclet.Value] = []
        for j = 0; j < 3; j = j + 1 {
          batch.push(
            rand_doc(rng).set_path("code", @doclet.Str("b\{step}_\{j}")),
          )
        }
        let _ = target.insert_many(batch)
      }
      3 => {
        let d = rand_doc(rng)
          .set_path("_id", @doclet.Int(1 + rng.next_int(30)))
          .set_path("code", @doclet.Str("x\{step}"))
        let _ = target.try_insert_one(d)
      }
      4 => {
        let filter = @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])
        let update = @doclet.Doc([
          ("$inc", @doclet.Doc([("age", @doclet.Int(1))])),
          ("$push", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ("$set", @doclet.Doc([("meta.tier", @doclet.Int(rng.next_int(4)))])),
        ])
        let _ = target.update_one(filter, update)
      }
      5 => {
        let filter = @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])
        let update = @doclet.Doc([
          ("$set", @doclet.Doc([("code", @doclet.Str("c\{rng.next_int(10)}"))])),
        ])
        let _ = target.update_one(filter, update)
      }
      6 => {
        let filter = @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])
        let update = @doclet.Doc([
          ("$pull", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ("$unset", @doclet.Doc([("meta.tier", @doclet.Int(1))])),
        ])
        let _ = target.update_many(filter, update)
      }
      7 => {
        let code = "u\{rng.next_int(60)}"
        let filter = @doclet.Doc([("code", @doclet.Str(code))])
        let update = @doclet.Doc([
          ("$set", @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])),
          ("$inc", @doclet.Doc([("age", @doclet.Int(2))])),
        ])
        let _ = target.upsert(filter, update)
      }
      8 => {
        let _ = target.delete_one(
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
        )
      }
      9 => {
        let _ = target.delete_many(
          @doclet.Doc([
            ("city", @doclet.Str(rand_city(rng))),
            ("age", @doclet.Doc([("$gt", @doclet.Int(50))])),
          ]),
        )
      }
      10 =>
        match rng.next_int(4) {
          0 => {
            let _ = target.create_index(["tags"])
          }
          1 => {
            let _ = target.drop_index("tags_1")
          }
          2 => {
            let _ = target.create_index(["items.sku"])
          }
          _ => {
            let _ = target.drop_index("items.sku_1")
          }
        }
      _ => target = @doclet.restore_collection(target.snapshot()).unwrap()
    }
    if (step + 1) % 25 == 0 {
      verify_against_unindexed_clone(target)
    }
  }
  verify_against_unindexed_clone(target)
  // Verify unique constraint on code holds strictly
  let codes : Array[String] = []
  for d in target.find(@doclet.Doc([])) {
    match d.get_field("code") {
      Some(v) => codes.push(v.to_json())
      None => ()
    }
  }
  codes.sort()
  for i = 1; i < codes.length(); i = i + 1 {
    assert_true(codes[i] != codes[i - 1])
  }
}

///|
test "stress multikey edge cases and overflow fallback" {
  // Single-field and compound multikey bounded range where separate elements match bounds
  let scan = @doclet.new_collection("mk_scan")
  let ix = @doclet.new_collection("mk_ix")
  let doc1 = @doclet.parse_json("{\"city\":\"BJ\",\"a\":[5,50]}").unwrap()
  let doc2 = @doclet.parse_json("{\"city\":\"BJ\",\"a\":[1,2]}").unwrap()
  let doc3 = @doclet.parse_json("{\"city\":\"SH\",\"a\":[5,50]}").unwrap()
  let _ = scan.insert_many([doc1, doc2, doc3])
  let _ = ix.insert_many([doc1, doc2, doc3])
  let _ = ix.create_index(["a"])
  let f1 = @doclet.parse_json("{\"a\":{\"$gte\":20,\"$lt\":40}}").unwrap()
  debug_inspect(ix.explain(f1).stage, content="\"IXSCAN\"")
  assert_same_results(scan, ix, f1)
  debug_inspect(ix.explain(f1).n_returned, content="2")
  let _ = ix.create_index(["city", "a"])
  let f2 = @doclet.parse_json(
    "{\"city\":\"BJ\",\"a\":{\"$gte\":20,\"$lt\":40}}",
  ).unwrap()
  let p2 = ix.explain(f2)
  debug_inspect(p2.stage, content="\"IXSCAN\"")
  debug_inspect(p2.index_name, content="\"city_1_a_1\"")
  debug_inspect(p2.n_returned, content="1")
  assert_same_results(scan, ix, f2)
  // Overflow (>1024 tuples) falls back safely to COLLSCAN, then recovers on shrink
  let ov = @doclet.new_collection("ov")
  let _ = ov.create_index(["a", "b"])
  let big_a : Array[@doclet.Value] = []
  let big_b : Array[@doclet.Value] = []
  for i = 0; i < 40; i = i + 1 {
    big_a.push(@doclet.Int(i))
    big_b.push(@doclet.Int(i))
  }
  let _ = ov.insert_one(
    @doclet.Doc([
      ("k", @doclet.Str("big")),
      ("a", @doclet.Arr(big_a)),
      ("b", @doclet.Arr(big_b)),
    ]),
  )
  let ov_f = @doclet.parse_json("{\"a\":10,\"b\":20}").unwrap()
  let ov_p = ov.explain(ov_f)
  debug_inspect(ov_p.stage, content="\"COLLSCAN\"")
  debug_inspect(ov_p.n_returned, content="1")
  let _ = ov.update_one(
    @doclet.Doc([("k", @doclet.Str("big"))]),
    @doclet.Doc([
      (
        "$set",
        @doclet.Doc([
          ("a", @doclet.Arr([@doclet.Int(10)])),
          ("b", @doclet.Arr([@doclet.Int(20)])),
        ]),
      ),
    ]),
  )
  let rec_p = ov.explain(ov_f)
  debug_inspect(rec_p.stage, content="\"IXSCAN\"")
  debug_inspect(rec_p.n_returned, content="1")
  // Unique multikey index enforcement
  let umk = @doclet.new_collection("umk")
  let _ = umk.create_unique_index(["tags"])
  debug_inspect(
    umk.try_insert_one(
      @doclet.parse_json("{\"name\":\"d1\",\"tags\":[\"x\",\"x\"]}").unwrap(),
    )
    is Some(_),
    content="true",
  )
  debug_inspect(
    umk.try_insert_one(
      @doclet.parse_json("{\"name\":\"d2\",\"tags\":[\"x\",\"y\"]}").unwrap(),
    )
    is None,
    content="true",
  )
  debug_inspect(
    umk.try_insert_one(
      @doclet.parse_json("{\"name\":\"d2\",\"tags\":[\"y\",\"z\"]}").unwrap(),
    )
    is Some(_),
    content="true",
  )
  // Conflict on update_one rejected
  debug_inspect(
    umk.update_one(
      @doclet.parse_json("{\"name\":\"d2\"}").unwrap(),
      @doclet.parse_json("{\"$push\":{\"tags\":\"x\"}}").unwrap(),
    ),
    content="0",
  )
  // Conflict on update_many rejected atomically
  debug_inspect(
    umk.update_many(
      @doclet.Doc([]),
      @doclet.parse_json("{\"$push\":{\"tags\":\"shared\"}}").unwrap(),
    ),
    content="0",
  )
  // Self-update keeping existing element succeeds
  debug_inspect(
    umk.update_one(
      @doclet.parse_json("{\"name\":\"d1\"}").unwrap(),
      @doclet.parse_json("{\"$push\":{\"tags\":\"w\"}}").unwrap(),
    ),
    content="1",
  )
}

///|
test "stress elemMatch logical and nested operators" {
  let col = @doclet.new_collection("em")
  let _ = col.insert_many([
    @doclet.parse_json(
      "{\"name\":\"a\",\"items\":[{\"sku\":\"x\",\"qty\":1,\"meta\":{\"score\":10}},{\"sku\":\"y\",\"qty\":5,\"meta\":{\"score\":90}}],\"matrix\":[[1,2],[10,20]]}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"name\":\"b\",\"items\":[{\"sku\":\"z\",\"qty\":2,\"meta\":{\"score\":50}}],\"matrix\":[[3,4]],\"scalar\":5,\"empty\":[],\"nil\":null}",
    ).unwrap(),
  ])
  // $or inside $elemMatch
  debug_inspect(
    col.count_documents(
      @doclet.parse_json(
        "{\"items\":{\"$elemMatch\":{\"$or\":[{\"sku\":\"y\"},{\"qty\":99}]}}}",
      ).unwrap(),
    ),
    content="1",
  )
  // $and inside $elemMatch
  debug_inspect(
    col.count_documents(
      @doclet.parse_json(
        "{\"items\":{\"$elemMatch\":{\"$and\":[{\"sku\":\"y\"},{\"meta.score\":{\"$gte\":80}}]}}}",
      ).unwrap(),
    ),
    content="1",
  )
  // $nor inside $elemMatch
  debug_inspect(
    col.count_documents(
      @doclet.parse_json(
        "{\"items\":{\"$elemMatch\":{\"$nor\":[{\"sku\":\"x\"},{\"sku\":\"y\"}]}}}",
      ).unwrap(),
    ),
    content="1",
  )
  // Nested $elemMatch over 2D array
  debug_inspect(
    col.count_documents(
      @doclet.parse_json(
        "{\"matrix\":{\"$elemMatch\":{\"$elemMatch\":{\"$gte\":15}}}}",
      ).unwrap(),
    ),
    content="1",
  )
  // Non-array / missing / empty / null all return 0
  for
    q in [
      "{\"scalar\":{\"$elemMatch\":{\"$eq\":5}}}", "{\"nil\":{\"$elemMatch\":{\"$eq\":null}}}",
      "{\"missing\":{\"$elemMatch\":{\"$exists\":true}}}", "{\"empty\":{\"$elemMatch\":{\"$exists\":true}}}",
    ] {
    debug_inspect(
      col.count_documents(@doclet.parse_json(q).unwrap()),
      content="0",
    )
  }
}

///|
test "stress json precision large ints unicode and malformed inputs" {
  // High-precision float round-trips through JSON and snapshot
  let floats = [
    1.0 / 3.0,
    3.141592653589793,
    -0.000000123456789,
    1.23e+20,
    1.23e-20,
    -0.0,
  ]
  let c = @doclet.new_collection("floats")
  for i = 0; i < floats.length(); i = i + 1 {
    let v = @doclet.Double(floats[i])
    let parsed = @doclet.parse_json(v.to_json()).unwrap()
    assert_true(@doclet.values_equal(v, parsed))
    let _ = c.insert_one(@doclet.Doc([("k", @doclet.Int(i)), ("v", v)]))
  }
  let restored = @doclet.restore_collection(c.snapshot()).unwrap()
  for i = 0; i < floats.length(); i = i + 1 {
    let found = restored.find_one(@doclet.Doc([("k", @doclet.Int(i))])).unwrap()
    assert_true(
      @doclet.values_equal(
        found.get_field("v").unwrap(),
        @doclet.Double(floats[i]),
      ),
    )
  }
  // Large ints fall back to Double; Int32 boundaries stay Int
  debug_inspect(
    @doclet.parse_json("1700000000000").unwrap() is @doclet.Double(_),
    content="true",
  )
  debug_inspect(
    @doclet.parse_json("2147483648").unwrap() is @doclet.Double(_),
    content="true",
  )
  debug_inspect(
    @doclet.parse_json("-2147483649").unwrap() is @doclet.Double(_),
    content="true",
  )
  debug_inspect(
    @doclet.parse_json("2147483647").unwrap() is @doclet.Int(2147483647),
    content="true",
  )
  debug_inspect(
    @doclet.parse_json("-2147483648").unwrap() is @doclet.Int(-2147483648),
    content="true",
  )
  // Unicode escapes, surrogate pairs, and control chars
  assert_eq(
    @doclet.parse_json("\"\\u0041\\u4e2d\\u6587\\uD83D\\uDE00\"")
    .unwrap()
    .to_json(),
    "\"A中文😀\"",
  )
  let ctrl = @doclet.parse_json("\"\\u0001\"").unwrap()
  assert_eq(ctrl.to_json(), "\"\\u0001\"")
  assert_eq(
    @doclet.parse_json(ctrl.to_json()).unwrap().to_json(),
    "\"\\u0001\"",
  )
  // Malformed JSON and invalid escapes all return None promptly
  let bad = [
    "", "   ", "01", "-01", "[01]", ".5", "1.", "1.2.3", "1e", "1e+", "1e2e3", "1e99999999",
    "-1e99999999", "{\"a\":1,}", "[1,2,]", "{\"a\":1} extra", "\"\\u123\"", "\"\\uZZZZ\"",
    "\"\\uD800\"", "\"\\uDC00\"", "\"\\uD800\\u0041\"", "\"abc\\",
  ]
  for text in bad {
    assert_true(@doclet.parse_json(text) is None)
  }
  // 30-level deep nested JSON parses and round-trips cleanly
  let mut deep = "1"
  for i = 0; i < 30; i = i + 1 {
    deep = "{\"a\":" + deep + "}"
  }
  let dv = @doclet.parse_json(deep).unwrap()
  assert_eq(dv.to_json(), deep)
}

///|
test "stress wal crash recovery and next_id safety" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("events")
  let _ = col.log_create_index(wal, ["kind", "seq"])
  let _ = col.log_create_index(wal, ["code"], unique=true)
  for i = 0; i < 100; i = i + 1 {
    if i == 50 {
      col.checkpoint(storage, wal)
      debug_inspect(
        @doclet.WalStorage::read_all(wal, "events").length(),
        content="0",
      )
    }
    match i % 6 {
      0 | 1 | 2 => {
        let _ = col.log_insert_one(
          wal,
          @doclet.Doc([
            ("kind", @doclet.Str(if i % 2 == 0 { "ok" } else { "err" })),
            ("seq", @doclet.Int(i)),
            ("code", @doclet.Str("e\{i}")),
          ]),
        )
      }
      3 => {
        let _ = col.log_update_one(
          wal,
          @doclet.Doc([("kind", @doclet.Str("ok"))]),
          @doclet.Doc([("$inc", @doclet.Doc([("hits", @doclet.Int(1))]))]),
        )
      }
      4 => {
        let _ = col.log_update_many(
          wal,
          @doclet.Doc([("kind", @doclet.Str("err"))]),
          @doclet.Doc([("$set", @doclet.Doc([("flagged", @doclet.Bool(true))]))]),
        )
      }
      _ => {
        let _ = col.log_delete_one(
          wal,
          @doclet.Doc([("kind", @doclet.Str("err"))]),
        )
      }
    }
  }
  let _ = col.log_delete_many(
    wal,
    @doclet.Doc([("seq", @doclet.Doc([("$lt", @doclet.Int(10))]))]),
  )
  let _ = col.log_drop_index(wal, "kind_1_seq_1")
  let _ = col.log_create_index(wal, ["seq"])
  // Inject corrupted/truncated WAL lines
  @doclet.WalStorage::append(wal, "events", "{truncated")
  @doclet.WalStorage::append(wal, "events", "{\"op\":\"insert\",\"doc\":")
  @doclet.WalStorage::append(wal, "events", "{\"op\":\"bogus\"}")
  let recovered = @doclet.recover_collection(storage, wal, "events")
  assert_eq(col.count(), recovered.count())
  assert_eq(col.index_names(), recovered.index_names())
  assert_eq(
    sorted_doc_sigs(col.find(@doclet.Doc([]))),
    sorted_doc_sigs(recovered.find(@doclet.Doc([]))),
  )
  // Unique index still enforced after recovery
  let existing = recovered.find(@doclet.Doc([]))[0]
  let dup_code = existing.get_field("code").unwrap()
  assert_true(
    recovered.try_insert_one(
      @doclet.Doc([
        ("kind", @doclet.Str("ok")),
        ("seq", @doclet.Int(999)),
        ("code", dup_code),
      ]),
    )
    is None,
  )
  // next_id continues cleanly
  let next_live = col.insert_one(
    @doclet.Doc([
      ("kind", @doclet.Str("new")),
      ("seq", @doclet.Int(1000)),
      ("code", @doclet.Str("final")),
    ]),
  )
  let next_rec = recovered.insert_one(
    @doclet.Doc([
      ("kind", @doclet.Str("new")),
      ("seq", @doclet.Int(1000)),
      ("code", @doclet.Str("final")),
    ]),
  )
  assert_eq(
    next_live.get_field("_id").unwrap().to_json(),
    next_rec.get_field("_id").unwrap().to_json(),
  )
  // restore_collection advances next_id past manually lowered nextId
  let manual_snap = "{\"name\":\"m\",\"nextId\":1,\"indexes\":[],\"docs\":[{\"_id\":50,\"x\":1}]}"
  let m = @doclet.restore_collection(manual_snap).unwrap()
  let m_next = m.insert_one(@doclet.Doc([("x", @doclet.Int(2))]))
  debug_inspect(m_next.get_field("_id").unwrap().to_json(), content="\"51\"")
}

///|
test "stress 5000 docs scale across all targets" {
  let col = @doclet.new_collection("scale")
  for i = 0; i < 5000; i = i + 1 {
    let _ = col.insert_one(
      @doclet.Doc([
        ("city", @doclet.Str("city\{i % 50}")),
        ("score", @doclet.Int(i % 1000)),
        ("code", @doclet.Str("k\{i}")),
      ]),
    )
  }
  let _ = col.create_index(["city", "score"])
  let _ = col.create_unique_index(["code"])
  // Equality: 5000 / 50 = 100 docs
  let eq_p = col.explain(@doclet.parse_json("{\"city\":\"city7\"}").unwrap())
  debug_inspect(eq_p.stage, content="\"IXSCAN\"")
  debug_inspect(eq_p.keys_examined, content="100")
  debug_inspect(eq_p.docs_examined, content="100")
  debug_inspect(eq_p.n_returned, content="100")
  // Range: city7 has scores 7,57,107,...,957 (20 unique scores, 5 copies each) -> 200 <= score < 500 gives 207,257,307,357,407,457 -> 30 docs
  let r_p = col.explain(
    @doclet.parse_json(
      "{\"city\":\"city7\",\"score\":{\"$gte\":200,\"$lt\":500}}",
    ).unwrap(),
  )
  debug_inspect(r_p.stage, content="\"IXSCAN\"")
  debug_inspect(r_p.keys_examined, content="30")
  debug_inspect(r_p.docs_examined, content="30")
  debug_inspect(r_p.n_returned, content="30")
  // $in on city
  let in_p = col.explain(
    @doclet.parse_json("{\"city\":{\"$in\":[\"city1\",\"city2\",\"city1\"]}}").unwrap(),
  )
  debug_inspect(in_p.keys_examined, content="200")
  debug_inspect(in_p.n_returned, content="200")
  // 50 unindexed + 50 indexed updates
  for i = 0; i < 50; i = i + 1 {
    debug_inspect(
      col.update_one(
        @doclet.Doc([("code", @doclet.Str("k\{i}"))]),
        @doclet.Doc([("$set", @doclet.Doc([("flag", @doclet.Bool(true))]))]),
      ),
      content="1",
    )
  }
  for i = 50; i < 100; i = i + 1 {
    debug_inspect(
      col.update_one(
        @doclet.Doc([("code", @doclet.Str("k\{i}"))]),
        @doclet.Doc([
          ("$set", @doclet.Doc([("city", @doclet.Str("city_moved"))])),
        ]),
      ),
      content="1",
    )
  }
  debug_inspect(
    col.explain(@doclet.Doc([("city", @doclet.Str("city_moved"))])).n_returned,
    content="50",
  )
  debug_inspect(
    col.delete_one(@doclet.Doc([("code", @doclet.Str("k0"))])),
    content="1",
  )
  debug_inspect(
    col.delete_many(@doclet.Doc([("city", @doclet.Str("city_moved"))])),
    content="50",
  )
  debug_inspect(col.count(), content="4949")
  let top = col.find_with_options(@doclet.Doc([]), {
    sort_field: "score",
    sort_desc: true,
    skip: 0,
    limit: 5,
  })
  debug_inspect(top.length(), content="5")
  let groups = col.aggregate_group("city", "score")
  debug_inspect(groups.length(), content="50")
  // Snapshot round trip
  let restored = @doclet.restore_collection(col.snapshot()).unwrap()
  debug_inspect(restored.count(), content="4949")
  debug_inspect(
    restored.try_insert_one(
      @doclet.parse_json("{\"code\":\"k1\",\"city\":\"city1\",\"score\":1}").unwrap(),
    )
    is None,
    content="true",
  )
}

///|
test "stress update path safety and inc overflow" {
  // $push / $pull / $inc must NOT clobber arrays or scalars along dotted paths
  let doc_arr = @doclet.parse_json("{\"items\":[{\"name\":\"a\",\"qty\":1}]}").unwrap()
  let after_push = @doclet.apply_update(
    doc_arr,
    @doclet.parse_json("{\"$push\":{\"items.name\":\"c\"}}").unwrap(),
  )
  assert_eq(after_push.to_json(), doc_arr.to_json())
  let after_pull = @doclet.apply_update(
    doc_arr,
    @doclet.parse_json("{\"$pull\":{\"items.name\":\"a\"}}").unwrap(),
  )
  assert_eq(after_pull.to_json(), doc_arr.to_json())
  let after_inc = @doclet.apply_update(
    doc_arr,
    @doclet.parse_json("{\"$inc\":{\"items.qty\":1}}").unwrap(),
  )
  assert_eq(after_inc.to_json(), doc_arr.to_json())
  // Non-document scalar intermediate blocks $push and $inc
  let doc_scalar = @doclet.parse_json("{\"x\":5}").unwrap()
  assert_eq(
    @doclet.apply_update(
      doc_scalar,
      @doclet.parse_json("{\"$push\":{\"x.y\":1}}").unwrap(),
    ).to_json(),
    "{\"x\":5}",
  )
  assert_eq(
    @doclet.apply_update(
      doc_scalar,
      @doclet.parse_json("{\"$inc\":{\"x.y\":1}}").unwrap(),
    ).to_json(),
    "{\"x\":5}",
  )
  // Missing intermediate docs are still created cleanly
  let empty = @doclet.Doc([])
  let created = @doclet.apply_update(
    empty,
    @doclet.parse_json(
      "{\"$push\":{\"meta.tags\":\"b\"},\"$inc\":{\"stats.hits\":1}}",
    ).unwrap(),
  )
  assert_eq(created.get_path("meta.tags").unwrap().to_json(), "[\"b\"]")
  assert_eq(created.get_path("stats.hits").unwrap().to_json(), "1")
  // $inc Int32 overflow promotes cleanly to Double instead of wrapping
  let max_doc = @doclet.Doc([("n", @doclet.Int(2147483647))])
  let over = @doclet.apply_update(
    max_doc,
    @doclet.Doc([("$inc", @doclet.Doc([("n", @doclet.Int(1))]))]),
  )
  debug_inspect(
    over.get_field("n").unwrap() is @doclet.Double(_),
    content="true",
  )
  assert_true(
    @doclet.values_equal(
      over.get_field("n").unwrap(),
      @doclet.Double(2147483648.0),
    ),
  )
  let min_doc = @doclet.Doc([("n", @doclet.Int(-2147483648))])
  let under = @doclet.apply_update(
    min_doc,
    @doclet.Doc([("$inc", @doclet.Doc([("n", @doclet.Int(-1))]))]),
  )
  debug_inspect(
    under.get_field("n").unwrap() is @doclet.Double(_),
    content="true",
  )
  assert_true(
    @doclet.values_equal(
      under.get_field("n").unwrap(),
      @doclet.Double(-2147483649.0),
    ),
  )
  let boundary = @doclet.Doc([("n", @doclet.Int(2147483646))])
  let stay_int = @doclet.apply_update(
    boundary,
    @doclet.Doc([("$inc", @doclet.Doc([("n", @doclet.Int(1))]))]),
  )
  debug_inspect(
    stay_int.get_field("n").unwrap() is @doclet.Int(2147483647),
    content="true",
  )
  // Chained operators and empty replacement preserving _id
  let chained = @doclet.apply_update(
    @doclet.parse_json("{\"_id\":7,\"n\":1,\"tags\":[\"a\",\"b\"]}").unwrap(),
    @doclet.parse_json(
      "{\"$set\":{\"s\":\"ok\"},\"$inc\":{\"n\":2},\"$push\":{\"tags\":\"c\"},\"$pull\":{\"tags\":\"a\"}}",
    ).unwrap(),
  )
  assert_eq(chained.get_field("n").unwrap().to_json(), "3")
  assert_eq(chained.get_field("tags").unwrap().to_json(), "[\"b\",\"c\"]")
  assert_eq(chained.get_field("s").unwrap().to_json(), "\"ok\"")
  let replaced = @doclet.apply_update(chained, @doclet.Doc([]))
  assert_eq(replaced.to_json(), "{\"_id\":7}")
}

///|
test "stress json duplicate keys escaped keys and raw control chars" {
  // Duplicate keys in JSON collapse (last-write-wins)
  let dedup = @doclet.parse_json("{\"a\":1,\"a\":2}").unwrap()
  assert_eq(dedup.to_json(), "{\"a\":2}")
  // Hand-constructed duplicate keys collapse on set_path
  let manual = @doclet.Doc([("a", @doclet.Int(1)), ("a", @doclet.Int(2))])
  assert_eq(manual.set_path("a", @doclet.Int(9)).to_json(), "{\"a\":9}")
  // Escaped quotes, backslashes, and unicode inside object keys
  let col = @doclet.new_collection("keys")
  let key_text = "k\"\\中"
  let doc_in = @doclet.parse_json("{\"k\\\"\\\\\\u4e2d\":\"v1\"}").unwrap()
  assert_eq(doc_in.get_field(key_text).unwrap().to_json(), "\"v1\"")
  let _ = col.create_index([key_text])
  let _ = col.insert_one(doc_in)
  let rt = @doclet.restore_collection(col.snapshot()).unwrap()
  let found = rt.find_one(@doclet.Doc([(key_text, @doclet.Str("v1"))])).unwrap()
  assert_eq(found.get_field(key_text).unwrap().to_json(), "\"v1\"")
  // Raw unescaped control characters rejected per RFC 8259
  assert_true(@doclet.parse_json("\"a\nb\"") is None)
  assert_true(@doclet.parse_json("\"a\tb\"") is None)
  assert_true(@doclet.parse_json("\"a\rb\"") is None)
  assert_true(@doclet.parse_json("\"a\u{00}b\"") is None)
  // -0 vs -0.0
  let neg0 = @doclet.parse_json("-0").unwrap()
  debug_inspect(neg0 is @doclet.Int(0), content="true")
  let neg0d = @doclet.parse_json("-0.0").unwrap()
  debug_inspect(neg0d is @doclet.Double(_), content="true")
  assert_true(@doclet.values_equal(neg0d, @doclet.Int(0)))
}

///|
test "stress deep nested paths crud and index" {
  let col = @doclet.new_collection("deep")
  let _ = col.create_index(["a.b.c.d.e"])
  for i = 0; i < 20; i = i + 1 {
    let _ = col.insert_one(
      @doclet.Doc([("k", @doclet.Int(i))]).set_path(
        "a.b.c.d.e",
        @doclet.Int(i * 10),
      ),
    )
  }
  let p = col.explain(@doclet.Doc([("a.b.c.d.e", @doclet.Int(50))]))
  debug_inspect(p.stage, content="\"IXSCAN\"")
  debug_inspect(p.keys_examined, content="1")
  debug_inspect(p.n_returned, content="1")
  let r = col.explain(
    @doclet.parse_json("{\"a.b.c.d.e\":{\"$gte\":100,\"$lte\":130}}").unwrap(),
  )
  debug_inspect(r.stage, content="\"IXSCAN\"")
  debug_inspect(r.keys_examined, content="4")
  debug_inspect(r.n_returned, content="4")
  // $inc and $set and $unset on 5-level path keep index consistent
  debug_inspect(
    col.update_one(
      @doclet.Doc([("k", @doclet.Int(5))]),
      @doclet.Doc([("$inc", @doclet.Doc([("a.b.c.d.e", @doclet.Int(7))]))]),
    ),
    content="1",
  )
  debug_inspect(
    col.explain(@doclet.Doc([("a.b.c.d.e", @doclet.Int(57))])).n_returned,
    content="1",
  )
  debug_inspect(
    col.update_one(
      @doclet.Doc([("k", @doclet.Int(5))]),
      @doclet.Doc([("$unset", @doclet.Doc([("a.b.c.d.e", @doclet.Int(1))]))]),
    ),
    content="1",
  )
  debug_inspect(
    col.explain(@doclet.Doc([("a.b.c.d.e", @doclet.Int(57))])).n_returned,
    content="0",
  )
  let restored = @doclet.restore_collection(col.snapshot()).unwrap()
  debug_inspect(
    restored.explain(@doclet.Doc([("a.b.c.d.e", @doclet.Int(120))])).stage,
    content="\"IXSCAN\"",
  )
  debug_inspect(
    restored.explain(@doclet.Doc([("a.b.c.d.e", @doclet.Int(120))])).n_returned,
    content="1",
  )
}

///|
test "stress aggregate_group edge cases" {
  let empty = @doclet.new_collection("empty")
  debug_inspect(empty.aggregate_group("g", "v").length(), content="0")
  let col = @doclet.new_collection("agg")
  let _ = col.insert_many([
    @doclet.Doc([("g", @doclet.Int(1)), ("v", @doclet.Int(10))]),
    @doclet.Doc([("g", @doclet.Double(1.0)), ("v", @doclet.Double(-2.5))]),
    @doclet.Doc([("g", @doclet.Int(1)), ("v", @doclet.Str("skip"))]),
    @doclet.Doc([("g", @doclet.Null), ("v", @doclet.Int(4))]),
    @doclet.Doc([("v", @doclet.Int(6))]), // missing g merges with Null
    @doclet.Doc([("g", @doclet.Arr([@doclet.Int(1)])), ("v", @doclet.Int(3))]),
    @doclet.Doc([
      ("g", @doclet.Doc([("x", @doclet.Int(1))])),
      ("v", @doclet.Int(5)),
    ]),
  ])
  let groups = col.aggregate_group("g", "v")
  debug_inspect(groups.length(), content="4")
  // Order: Null < Number (1) < Doc < Arr
  assert_eq(groups[0].get_field("_id").unwrap().to_json(), "null")
  assert_eq(groups[0].get_field("count").unwrap().to_json(), "2")
  assert_eq(groups[0].get_field("sum").unwrap().to_json(), "10")
  assert_eq(groups[0].get_field("avg").unwrap().to_json(), "5")
  assert_eq(groups[1].get_field("count").unwrap().to_json(), "3")
  assert_eq(groups[1].get_field("sum").unwrap().to_json(), "7.5")
  assert_eq(groups[1].get_field("avg").unwrap().to_json(), "3.75")
  assert_eq(groups[2].get_field("_id").unwrap().to_json(), "{\"x\":1}")
  assert_eq(groups[3].get_field("_id").unwrap().to_json(), "[1]")
  // 200 distinct groups remain strictly sorted
  let many = @doclet.new_collection("many_g")
  for i = 0; i < 200; i = i + 1 {
    let _ = many.insert_one(
      @doclet.Doc([("g", @doclet.Int(199 - i)), ("v", @doclet.Int(1))]),
    )
  }
  let mg = many.aggregate_group("g", "v")
  debug_inspect(mg.length(), content="200")
  for i = 1; i < mg.length(); i = i + 1 {
    assert_true(
      @doclet.compare_values(
        mg[i - 1].get_field("_id").unwrap(),
        mg[i].get_field("_id").unwrap(),
      ) <
      0,
    )
  }
}

///|
test "stress find_with_options boundaries and desc stability" {
  let col = @doclet.new_collection("opts")
  let _ = col.insert_many([
    @doclet.Doc([("k", @doclet.Int(1)), ("tag", @doclet.Str("first"))]),
    @doclet.Doc([("k", @doclet.Double(1.0)), ("tag", @doclet.Str("second"))]),
    @doclet.Doc([("k", @doclet.Int(2)), ("tag", @doclet.Str("two"))]),
    @doclet.Doc([("tag", @doclet.Str("missing"))]),
  ])
  // Negative skip & limit <= 0 return all in stable order
  let all_asc = col.find_with_options(@doclet.Doc([]), {
    sort_field: "k",
    sort_desc: false,
    skip: -5,
    limit: 0,
  })
  debug_inspect(all_asc.length(), content="4")
  assert_eq(all_asc[0].get_field("tag").unwrap().to_json(), "\"missing\"")
  assert_eq(all_asc[1].get_field("tag").unwrap().to_json(), "\"first\"")
  assert_eq(all_asc[2].get_field("tag").unwrap().to_json(), "\"second\"")
  assert_eq(all_asc[3].get_field("tag").unwrap().to_json(), "\"two\"")
  // Descending: missing (Null) sorts last, ties keep insertion order ("first" before "second")
  let all_desc = col.find_with_options(@doclet.Doc([]), {
    sort_field: "k",
    sort_desc: true,
    skip: 0,
    limit: -1,
  })
  debug_inspect(all_desc.length(), content="4")
  assert_eq(all_desc[0].get_field("tag").unwrap().to_json(), "\"two\"")
  assert_eq(all_desc[1].get_field("tag").unwrap().to_json(), "\"first\"")
  assert_eq(all_desc[2].get_field("tag").unwrap().to_json(), "\"second\"")
  assert_eq(all_desc[3].get_field("tag").unwrap().to_json(), "\"missing\"")
  // skip == len and skip > len
  debug_inspect(
    col
    .find_with_options(@doclet.Doc([]), {
      sort_field: "k",
      sort_desc: false,
      skip: 4,
      limit: 10,
    })
    .length(),
    content="0",
  )
  debug_inspect(
    col
    .find_with_options(@doclet.Doc([]), {
      sort_field: "k",
      sort_desc: false,
      skip: 99,
      limit: 10,
    })
    .length(),
    content="0",
  )
}

///|
test "stress multi-collection storage and wal isolation" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let users = @doclet.new_collection("users")
  let orders = @doclet.new_collection("orders")
  let logs = @doclet.new_collection("logs")
  let _ = users.log_create_index(wal, ["name"], unique=true)
  let _ = orders.log_create_index(wal, ["user"])
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
  )
  let _ = orders.log_insert_one(
    wal,
    @doclet.parse_json("{\"user\":\"Ada\",\"amt\":10}").unwrap(),
  )
  let _ = logs.log_insert_one(
    wal,
    @doclet.parse_json("{\"msg\":\"boot\"}").unwrap(),
  )
  let _ = orders.log_update_one(
    wal,
    @doclet.parse_json("{\"user\":\"Ada\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"amt\":5}}").unwrap(),
  )
  let _ = users.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
  )
  let _ = users.log_delete_one(
    wal,
    @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
  )
  // Checkpoint ONLY users
  users.checkpoint(storage, wal)
  debug_inspect(
    @doclet.WalStorage::read_all(wal, "users").length(),
    content="0",
  )
  debug_inspect(
    @doclet.WalStorage::read_all(wal, "orders").length(),
    content="3",
  )
  debug_inspect(@doclet.WalStorage::read_all(wal, "logs").length(), content="1")
  let r_users = @doclet.recover_collection(storage, wal, "users")
  let r_orders = @doclet.recover_collection(storage, wal, "orders")
  let r_logs = @doclet.recover_collection(storage, wal, "logs")
  assert_eq(
    sorted_doc_sigs(users.find(@doclet.Doc([]))),
    sorted_doc_sigs(r_users.find(@doclet.Doc([]))),
  )
  assert_eq(
    sorted_doc_sigs(orders.find(@doclet.Doc([]))),
    sorted_doc_sigs(r_orders.find(@doclet.Doc([]))),
  )
  assert_eq(
    sorted_doc_sigs(logs.find(@doclet.Doc([]))),
    sorted_doc_sigs(r_logs.find(@doclet.Doc([]))),
  )
  assert_eq(users.index_names(), r_users.index_names())
  assert_eq(orders.index_names(), r_orders.index_names())
  assert_eq(logs.index_names(), r_logs.index_names())
}

///|
test "stress non-doc inputs and 3-way wal fuzz equivalence" {
  // Non-Doc values must never panic
  let c = @doclet.new_collection("safe")
  let _ = c.create_index(["a"])
  let bad_vals : Array[@doclet.Value] = [
    @doclet.Null,
    @doclet.Int(1),
    @doclet.Arr([]),
  ]
  for v in bad_vals {
    debug_inspect(c.find(v).length(), content="0")
    debug_inspect(c.explain(v).n_returned, content="0")
    debug_inspect(c.update_one(v, v), content="0")
    debug_inspect(c.delete_one(v), content="0")
    debug_inspect(c.delete_many(v), content="0")
  }
  let _ = c.insert_one(@doclet.Null)
  debug_inspect(c.count(), content="1")
  // 3-way WAL fuzz: live == recovered == unindexed scan_clone
  let rng = new_rng(0xBAD5EED1U)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let live = @doclet.new_collection("fuzz_wal")
  let _ = live.log_create_index(wal, ["city", "age"])
  let _ = live.log_create_index(wal, ["tags"])
  let _ = live.log_create_index(wal, ["code"], unique=true)
  for step = 0; step < 120; step = step + 1 {
    if step == 40 || step == 80 {
      live.checkpoint(storage, wal)
    }
    match rng.next_int(8) {
      0 | 1 | 2 => {
        let code = "w\{rng.next_int(70)}"
        let d = rand_doc(rng).set_path("code", @doclet.Str(code))
        let _ = live.log_insert_one(wal, d)
      }
      3 => {
        let _ = live.log_update_one(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
          @doclet.Doc([
            ("$inc", @doclet.Doc([("age", @doclet.Int(1))])),
            ("$push", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ]),
        )
      }
      4 => {
        let _ = live.log_update_many(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
          @doclet.Doc([
            ("$pull", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ]),
        )
      }
      5 => {
        let _ = live.log_delete_one(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
        )
      }
      6 => {
        let _ = live.log_delete_many(
          wal,
          @doclet.Doc([
            ("city", @doclet.Str(rand_city(rng))),
            ("age", @doclet.Doc([("$gt", @doclet.Int(52))])),
          ]),
        )
      }
      _ =>
        if rng.next_int(2) == 0 {
          let _ = live.log_drop_index(wal, "tags_1")
        } else {
          let _ = live.log_create_index(wal, ["tags"])
        }
    }
  }
  let recovered = @doclet.recover_collection(storage, wal, "fuzz_wal")
  let scan_clone = @doclet.new_collection("scan_clone")
  for d in live.find(@doclet.Doc([])) {
    let _ = scan_clone.try_insert_one(d)
  }
  assert_eq(live.count(), recovered.count())
  assert_eq(live.index_names(), recovered.index_names())
  let queries = [
    "{}", "{\"city\":\"BJ\"}", "{\"city\":\"SH\",\"age\":{\"$gte\":20,\"$lt\":45}}",
    "{\"tags\":\"a\"}", "{\"tags\":{\"$in\":[\"b\",\"c\"]}}", "{\"tags\":{\"$gte\":\"b\",\"$lt\":\"d\"}}",
    "{\"meta.tier\":1}", "{\"items\":{\"$elemMatch\":{\"$or\":[{\"sku\":\"x\"},{\"qty\":{\"$gte\":5}}]}}}",
    "{\"$and\":[{\"city\":\"GZ\"},{\"age\":{\"$gt\":15}}]}", "{\"$or\":[{\"city\":\"SZ\"},{\"tags\":\"d\"}]}",
    "{\"$nor\":[{\"city\":\"BJ\"},{\"city\":\"SH\"}]}", "{\"code\":{\"$exists\":true}}",
  ]
  for q in queries {
    let f = @doclet.parse_json(q).unwrap()
    assert_same_results(scan_clone, live, f)
    assert_same_results(scan_clone, recovered, f)
  }
}

///|
test "stress non-finite doubles total order and json safety" {
  let values : Array[@doclet.Value] = [
    @doclet.Double(0.0 / 0.0),
    @doclet.Double(1.0 / 0.0),
    @doclet.Double(-1.0 / 0.0),
    @doclet.Double(-1.0),
    @doclet.Double(-0.0),
    @doclet.Int(0),
    @doclet.Double(0.0),
    @doclet.Int(1),
    @doclet.Double(1.5),
    @doclet.Null,
    @doclet.Str("a"),
    @doclet.Doc([]),
    @doclet.Arr([]),
    @doclet.Bool(false),
    @doclet.Bool(true),
  ]
  // Check reflexivity, antisymmetry, and transitivity across every pair/triple
  for i = 0; i < values.length(); i = i + 1 {
    assert_eq(@doclet.compare_values(values[i], values[i]), 0)
    for j = 0; j < values.length(); j = j + 1 {
      let ab = @doclet.compare_values(values[i], values[j])
      let ba = @doclet.compare_values(values[j], values[i])
      assert_eq(ab, -ba)
      if ab <= 0 {
        for k = 0; k < values.length(); k = k + 1 {
          if @doclet.compare_values(values[j], values[k]) <= 0 {
            assert_true(@doclet.compare_values(values[i], values[k]) <= 0)
          }
        }
      }
    }
  }
  assert_eq(@doclet.Double(0.0 / 0.0).to_json(), "null")
  assert_eq(@doclet.Double(1.0 / 0.0).to_json(), "null")
  assert_eq(@doclet.Double(-1.0 / 0.0).to_json(), "null")
  let col = @doclet.new_collection("nonfinite")
  let _ = col.create_index(["v"])
  let _ = col.insert_many([
    @doclet.Doc([("k", @doclet.Str("nan")), ("v", @doclet.Double(0.0 / 0.0))]),
    @doclet.Doc([("k", @doclet.Str("pinf")), ("v", @doclet.Double(1.0 / 0.0))]),
    @doclet.Doc([("k", @doclet.Str("ninf")), ("v", @doclet.Double(-1.0 / 0.0))]),
    @doclet.Doc([("k", @doclet.Str("ok")), ("v", @doclet.Double(2.5))]),
  ])
  debug_inspect(
    col.find(@doclet.Doc([("v", @doclet.Double(2.5))])).length(),
    content="1",
  )
  let restored = @doclet.restore_collection(col.snapshot())
  assert_true(restored is Some(_))
  debug_inspect(restored.unwrap().count(), content="4")
}

///|
test "stress json depth limit whitespace and empty key" {
  // 200-level nested arrays succeed
  let mut arr200 = "1"
  for i = 0; i < 200; i = i + 1 {
    arr200 = "[" + arr200 + "]"
  }
  assert_true(@doclet.parse_json(arr200) is Some(_))
  // 300-level nested arrays and objects are rejected safely
  let mut arr300 = "1"
  let mut obj300 = "1"
  for i = 0; i < 300; i = i + 1 {
    arr300 = "[" + arr300 + "]"
    obj300 = "{\"a\":" + obj300 + "}"
  }
  assert_true(@doclet.parse_json(arr300) is None)
  assert_true(@doclet.parse_json(obj300) is None)
  // Whitespace and truncated literals
  assert_eq(
    @doclet.parse_json(" \r\n\t { \t \"a\" \r\n : \n [ 1 , true , null ] } \t ")
    .unwrap()
    .to_json(),
    "{\"a\":[1,true,null]}",
  )
  for bad in ["tru", "fals", "nul", "trux", "falsee", "null0"] {
    assert_true(@doclet.parse_json(bad) is None)
  }
  // Empty string key end-to-end
  let empty_k = @doclet.parse_json("{\"\":42}").unwrap()
  assert_eq(empty_k.to_json(), "{\"\":42}")
  assert_eq(empty_k.get_field("").unwrap().to_json(), "42")
  let col = @doclet.new_collection("empty_key")
  let _ = col.create_index([""])
  let _ = col.insert_one(empty_k)
  let p = col.explain(@doclet.Doc([("", @doclet.Int(42))]))
  debug_inspect(p.stage, content="\"IXSCAN\"")
  debug_inspect(p.n_returned, content="1")
  debug_inspect(
    col.update_one(
      @doclet.Doc([("", @doclet.Int(42))]),
      @doclet.Doc([("$set", @doclet.Doc([("", @doclet.Int(99))]))]),
    ),
    content="1",
  )
  let rt = @doclet.restore_collection(col.snapshot()).unwrap()
  debug_inspect(
    rt.explain(@doclet.Doc([("", @doclet.Int(99))])).n_returned,
    content="1",
  )
}

///|
test "stress restore_collection invalid snapshots and next_id clamping" {
  for bad in ["123", "null", "[]", "true", "\"str\"", "", "{bad"] {
    assert_true(@doclet.restore_collection(bad) is None)
  }
  // Negative nextId clamped to 1
  let neg = @doclet.restore_collection(
    "{\"name\":\"n\",\"nextId\":-5,\"indexes\":[],\"docs\":[]}",
  ).unwrap()
  let d = neg.insert_one(@doclet.Doc([("x", @doclet.Int(1))]))
  debug_inspect(d.get_field("_id").unwrap().to_json(), content="\"1\"")
  // Max Int32 _id restores cleanly without overflow and stays unique
  let max_snap = "{\"name\":\"mx\",\"nextId\":1,\"indexes\":[],\"docs\":[{\"_id\":2147483647,\"x\":1}]}"
  let mx = @doclet.restore_collection(max_snap).unwrap()
  debug_inspect(mx.count(), content="1")
  assert_true(
    mx.try_insert_one(
      @doclet.Doc([("_id", @doclet.Int(2147483647)), ("x", @doclet.Int(2))]),
    )
    is None,
  )
}

///|
test "stress upsert plain subdoc explicit eq and top-level and" {
  let col = @doclet.new_collection("ups")
  // Plain nested subdocument in filter
  let f1 = @doclet.parse_json("{\"user\":{\"name\":\"Ada\"}}").unwrap()
  debug_inspect(
    col.upsert(f1, @doclet.parse_json("{\"$set\":{\"active\":true}}").unwrap()),
    content="\"inserted\"",
  )
  debug_inspect(
    col.upsert(f1, @doclet.parse_json("{\"$set\":{\"active\":false}}").unwrap()),
    content="\"updated\"",
  )
  let d1 = col.find_one(f1).unwrap()
  assert_eq(d1.get_path("user.name").unwrap().to_json(), "\"Ada\"")
  assert_eq(d1.get_field("active").unwrap().to_json(), "false")
  // Explicit $eq
  let f2 = @doclet.parse_json("{\"city\":{\"$eq\":\"BJ\"}}").unwrap()
  debug_inspect(
    col.upsert(f2, @doclet.parse_json("{\"$inc\":{\"hits\":1}}").unwrap()),
    content="\"inserted\"",
  )
  debug_inspect(
    col.upsert(f2, @doclet.parse_json("{\"$inc\":{\"hits\":1}}").unwrap()),
    content="\"updated\"",
  )
  assert_eq(col.find_one(f2).unwrap().get_field("hits").unwrap().to_json(), "2")
  // Top-level $and equalities
  let f3 = @doclet.parse_json(
    "{\"$and\":[{\"tenant\":\"t1\"},{\"key\":{\"$eq\":\"k1\"}}]}",
  ).unwrap()
  debug_inspect(
    col.upsert(f3, @doclet.parse_json("{\"$set\":{\"v\":9}}").unwrap()),
    content="\"inserted\"",
  )
  let d3 = col.find_one(f3).unwrap()
  assert_eq(d3.get_field("tenant").unwrap().to_json(), "\"t1\"")
  assert_eq(d3.get_field("key").unwrap().to_json(), "\"k1\"")
  assert_eq(d3.get_field("v").unwrap().to_json(), "9")
  // Replacement upsert (no $ operators) on insert & update
  let f4 = @doclet.parse_json("{\"slug\":\"home\"}").unwrap()
  debug_inspect(
    col.upsert(
      f4,
      @doclet.parse_json("{\"slug\":\"home\",\"title\":\"H\"}").unwrap(),
    ),
    content="\"inserted\"",
  )
  let orig_id = col.find_one(f4).unwrap().get_field("_id").unwrap().to_json()
  debug_inspect(
    col.upsert(
      f4,
      @doclet.parse_json("{\"slug\":\"home\",\"title\":\"New\"}").unwrap(),
    ),
    content="\"updated\"",
  )
  let d4 = col.find_one(f4).unwrap()
  assert_eq(d4.get_field("_id").unwrap().to_json(), orig_id)
  assert_eq(d4.get_field("title").unwrap().to_json(), "\"New\"")
}

///|
test "stress planner index selection and explain json contract" {
  let col = @doclet.new_collection("plan")
  let _ = col.insert_many([
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":25,\"tier\":1,\"score\":10}").unwrap(),
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":35,\"tier\":2,\"score\":20}").unwrap(),
    @doclet.parse_json("{\"city\":\"SH\",\"age\":30,\"tier\":1,\"score\":30}").unwrap(),
  ])
  let _ = col.create_index(["city"])
  let _ = col.create_index(["city", "age"])
  let _ = col.create_index(["city", "age", "tier"])
  let _ = col.create_index(["score"])
  // Longest equality prefix
  let p1 = col.explain(
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":25,\"tier\":1}").unwrap(),
  )
  debug_inspect(p1.stage, content="\"IXSCAN\"")
  debug_inspect(p1.index_name, content="\"city_1_age_1_tier_1\"")
  // Equality + bounded range picks compound over city_1
  let p2 = col.explain(
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":{\"$gte\":20,\"$lt\":40}}").unwrap(),
  )
  debug_inspect(p2.stage, content="\"IXSCAN\"")
  debug_inspect(p2.index_name, content="\"city_1_age_1\"")
  // Equality prefix beats $in on another index
  let p3 = col.explain(
    @doclet.parse_json("{\"city\":\"BJ\",\"score\":{\"$in\":[10,20]}}").unwrap(),
  )
  debug_inspect(p3.stage, content="\"IXSCAN\"")
  assert_true(p3.index_name != "score_1")
  // Bounded range beats single-sided range on competing indexes
  let col2 = @doclet.new_collection("plan2")
  let _ = col2.create_index(["a"])
  let _ = col2.create_index(["b"])
  let p_bound = col2.explain(
    @doclet.parse_json("{\"a\":{\"$gte\":1},\"b\":{\"$gte\":1,\"$lte\":5}}").unwrap(),
  )
  debug_inspect(p_bound.index_name, content="\"b_1\"")
  // COLLSCAN fallbacks
  for
    q in [
      "{\"city\":{\"$ne\":\"BJ\"}}", "{\"city\":{\"$nin\":[\"BJ\"]}}", "{\"city\":{\"$exists\":true}}",
      "{\"$or\":[{\"city\":\"BJ\"},{\"score\":30}]}", "{\"$nor\":[{\"city\":\"BJ\"}]}",
      "{\"tier\":1}",
    ] {
    debug_inspect(
      col.explain(@doclet.parse_json(q).unwrap()).stage,
      content="\"COLLSCAN\"",
    )
  }
  // explain().to_json() contract
  let parsed = @doclet.parse_json(p1.to_json()).unwrap()
  for key in ["stage", "indexName", "keysExamined", "docsExamined", "nReturned"] {
    assert_true(parsed.get_field(key) is Some(_))
  }
}

///|
test "stress update operators complete edge matrix" {
  // $set overwriting scalar with nested doc
  assert_eq(
    @doclet.apply_update(
      @doclet.parse_json("{\"a\":1}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"a.b\":2}}").unwrap(),
    ).to_json(),
    "{\"a\":{\"b\":2}}",
  )
  // $unset missing, non-doc intermediate, nested leaf
  assert_eq(
    @doclet.apply_update(
      @doclet.parse_json("{\"a\":1}").unwrap(),
      @doclet.parse_json("{\"$unset\":{\"missing\":1,\"a.b\":1}}").unwrap(),
    ).to_json(),
    "{\"a\":1}",
  )
  assert_eq(
    @doclet.apply_update(
      @doclet.parse_json("{\"a\":{\"b\":1}}").unwrap(),
      @doclet.parse_json("{\"$unset\":{\"a.b\":1}}").unwrap(),
    ).to_json(),
    "{\"a\":{}}",
  )
  // $inc missing, mixed Int+Double, non-numeric no-op
  let inc1 = @doclet.apply_update(
    @doclet.parse_json(
      "{\"s\":\"hi\",\"b\":true,\"n\":null,\"arr\":[1],\"i\":2}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$inc\":{\"mi\":3,\"md\":1.5,\"i\":0.5,\"s\":1,\"b\":1,\"n\":1,\"arr\":1}}",
    ).unwrap(),
  )
  assert_eq(inc1.get_field("mi").unwrap().to_json(), "3")
  assert_eq(inc1.get_field("md").unwrap().to_json(), "1.5")
  assert_eq(inc1.get_field("i").unwrap().to_json(), "2.5")
  assert_eq(inc1.get_field("s").unwrap().to_json(), "\"hi\"")
  assert_eq(inc1.get_field("b").unwrap().to_json(), "true")
  assert_eq(inc1.get_field("n").unwrap().to_json(), "null")
  assert_eq(inc1.get_field("arr").unwrap().to_json(), "[1]")
  // $inc with non-numeric delta is no-op
  assert_eq(
    @doclet.apply_update(
      @doclet.parse_json("{\"i\":2}").unwrap(),
      @doclet.parse_json("{\"$inc\":{\"i\":\"bad\"}}").unwrap(),
    ).to_json(),
    "{\"i\":2}",
  )
  // $push on non-array values is safe no-op
  let pushed = @doclet.apply_update(
    @doclet.parse_json("{\"i\":1,\"s\":\"a\",\"d\":{},\"n\":null}").unwrap(),
    @doclet.parse_json("{\"$push\":{\"i\":2,\"s\":2,\"d\":2,\"n\":2}}").unwrap(),
  )
  assert_eq(pushed.to_json(), "{\"i\":1,\"s\":\"a\",\"d\":{},\"n\":null}")
  // $pull removes Int/Double equals and matching subdocs; safe no-op on non-array/missing
  let pulled = @doclet.apply_update(
    @doclet.parse_json(
      "{\"nums\":[1,1.0,2],\"objs\":[{\"k\":1},{\"k\":2}],\"s\":\"x\"}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$pull\":{\"nums\":1,\"objs\":{\"k\":1},\"s\":1,\"missing\":1}}",
    ).unwrap(),
  )
  assert_eq(pulled.get_field("nums").unwrap().to_json(), "[2]")
  assert_eq(pulled.get_field("objs").unwrap().to_json(), "[{\"k\":2}]")
  assert_eq(pulled.get_field("s").unwrap().to_json(), "\"x\"")
  assert_true(pulled.get_field("missing") is None)
  // Replacement update with a different explicit _id preserves original _id
  let rep = @doclet.apply_update(
    @doclet.parse_json("{\"_id\":10,\"a\":1}").unwrap(),
    @doclet.parse_json("{\"_id\":999,\"b\":2}").unwrap(),
  )
  assert_eq(rep.get_field("_id").unwrap().to_json(), "10")
  assert_eq(rep.get_field("b").unwrap().to_json(), "2")
}

///|
test "stress 500 docs 300 queries fuzz and sort consistency" {
  let rng = new_rng(0x51A7F00DU)
  let scan_col = @doclet.new_collection("scan500")
  let ix_col = @doclet.new_collection("ix500")
  let _ = ix_col.create_index(["city", "age"])
  let _ = ix_col.create_index(["scores"])
  let _ = ix_col.create_index(["tags"])
  let _ = ix_col.create_index(["meta.tier", "age"])
  let _ = ix_col.create_index(["items.sku"])
  let _ = ix_col.create_index(["val"])
  for i = 0; i < 500; i = i + 1 {
    let d = rand_doc(rng)
    let _ = scan_col.insert_one(d)
    let _ = ix_col.insert_one(d)
  }
  for i = 0; i < 300; i = i + 1 {
    let filter = match rng.next_int(6) {
      0 => rand_leaf_query(rng)
      1 =>
        @doclet.Doc([
          ("$and", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      2 =>
        @doclet.Doc([
          ("$or", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      3 =>
        @doclet.Doc([
          ("$nor", @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)])),
        ])
      4 =>
        @doclet.Doc([
          ("city", @doclet.Str(rand_city(rng))),
          (
            "scores",
            @doclet.Doc([
              ("$gte", @doclet.Int(rng.next_int(50))),
              ("$lt", @doclet.Int(rng.next_int(60))),
            ]),
          ),
        ])
      _ =>
        @doclet.Doc([
          ("meta.tier", @doclet.Int(rng.next_int(4))),
          (
            "$and",
            @doclet.Arr([
              rand_leaf_query(rng),
              @doclet.Doc([
                (
                  "$or",
                  @doclet.Arr([rand_leaf_query(rng), rand_leaf_query(rng)]),
                ),
              ]),
            ]),
          ),
        ])
    }
    assert_same_results(scan_col, ix_col, filter)
  }
  // Verify find_with_options sorted key sequences match between COLLSCAN and IXSCAN
  for i = 0; i < 20; i = i + 1 {
    let filter = rand_leaf_query(rng)
    let sort_field = match rng.next_int(4) {
      0 => "age"
      1 => "meta.tier"
      2 => "val"
      _ => "city"
    }
    let opts : @doclet.FindOptions = {
      sort_field,
      sort_desc: rng.next_int(2) == 0,
      skip: rng.next_int(10),
      limit: 1 + rng.next_int(20),
    }
    let s_res = scan_col.find_with_options(filter, opts)
    let x_res = ix_col.find_with_options(filter, opts)
    assert_eq(s_res.length(), x_res.length())
    for j = 0; j < s_res.length(); j = j + 1 {
      let sk = match s_res[j].get_path(sort_field) {
        Some(v) => v
        None => @doclet.Null
      }
      let xk = match x_res[j].get_path(sort_field) {
        Some(v) => v
        None => @doclet.Null
      }
      assert_eq(@doclet.compare_values(sk, xk), 0)
    }
  }
}

///|
priv struct CustomBackend {
  snaps : Array[(String, String)]
  wals : Array[(String, Array[String])]
}

///|
impl @doclet.Storage for CustomBackend with fn save(self, key, snapshot) {
  for i = 0; i < self.snaps.length(); i = i + 1 {
    if self.snaps[i].0 == key {
      self.snaps[i] = (key, snapshot)
      return
    }
  }
  self.snaps.push((key, snapshot))
}

///|
impl @doclet.Storage for CustomBackend with fn load(self, key) {
  for pair in self.snaps {
    if pair.0 == key {
      return Some(pair.1)
    }
  }
  None
}

///|
impl @doclet.WalStorage for CustomBackend with fn append(self, key, record) {
  for i = 0; i < self.wals.length(); i = i + 1 {
    if self.wals[i].0 == key {
      self.wals[i].1.push(record)
      return
    }
  }
  self.wals.push((key, [record]))
}

///|
impl @doclet.WalStorage for CustomBackend with fn read_all(self, key) {
  for pair in self.wals {
    if pair.0 == key {
      return pair.1.copy()
    }
  }
  []
}

///|
impl @doclet.WalStorage for CustomBackend with fn clear(self, key) {
  for i = 0; i < self.wals.length(); i = i + 1 {
    if self.wals[i].0 == key {
      let _ = self.wals.remove(i)
      return
    }
  }
}

///|
test "stress external custom storage and wal trait implementation" {
  let backend : CustomBackend = { snaps: [], wals: [], }
  let col = @doclet.new_collection("ext")
  let _ = col.log_create_index(backend, ["city", "age"])
  let _ = col.log_create_index(backend, ["code"], unique=true)
  let _ = col.log_insert_one(
    backend,
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":25,\"code\":\"a1\"}").unwrap(),
  )
  let _ = col.log_insert_one(
    backend,
    @doclet.parse_json("{\"city\":\"SH\",\"age\":30,\"code\":\"a2\"}").unwrap(),
  )
  let _ = col.log_update_one(
    backend,
    @doclet.parse_json("{\"code\":\"a1\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"age\":5}}").unwrap(),
  )
  col.checkpoint(backend, backend)
  debug_inspect(
    @doclet.WalStorage::read_all(backend, "ext").length(),
    content="0",
  )
  let _ = col.log_insert_one(
    backend,
    @doclet.parse_json("{\"city\":\"GZ\",\"age\":40,\"code\":\"a3\"}").unwrap(),
  )
  let _ = col.log_delete_one(
    backend,
    @doclet.parse_json("{\"code\":\"a2\"}").unwrap(),
  )
  let recovered = @doclet.recover_collection(backend, backend, "ext")
  assert_eq(col.count(), recovered.count())
  assert_eq(col.index_names(), recovered.index_names())
  assert_eq(
    sorted_doc_sigs(col.find(@doclet.Doc([]))),
    sorted_doc_sigs(recovered.find(@doclet.Doc([]))),
  )
  let p = recovered.explain(
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":30}").unwrap(),
  )
  debug_inspect(p.stage, content="\"IXSCAN\"")
  debug_inspect(p.n_returned, content="1")
  assert_true(
    recovered.try_insert_one(
      @doclet.parse_json("{\"city\":\"SZ\",\"age\":20,\"code\":\"a1\"}").unwrap(),
    )
    is None,
  )
  recovered.save_to(backend)
  let loaded = @doclet.load_from(backend, "ext").unwrap()
  assert_eq(
    sorted_doc_sigs(col.find(@doclet.Doc([]))),
    sorted_doc_sigs(loaded.find(@doclet.Doc([]))),
  )
}

///|
test "stress nested arrays of docs and multi-level array paths" {
  let make = fn() {
    let c = @doclet.new_collection("nested_arr")
    let _ = c.insert_many([
      @doclet.parse_json(
        "{\"messages\":[{\"role\":\"user\",\"tags\":[\"urgent\",\"billing\"]},{\"role\":\"assistant\",\"tags\":[\"resolved\"]}],\"departments\":[{\"name\":\"eng\",\"members\":[{\"name\":\"Ada\",\"lvl\":5},{\"name\":\"Bo\",\"lvl\":2}]},{\"name\":\"ops\",\"members\":[{\"name\":\"Cy\",\"lvl\":9}]}]}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"messages\":[{\"role\":\"user\",\"tags\":[\"general\"]}],\"departments\":[{\"name\":\"sales\",\"members\":[{\"name\":\"Di\",\"lvl\":3}]}]}",
      ).unwrap(),
      @doclet.parse_json("{\"messages\":[]}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["messages.tags"])
  let _ = ix.create_index(["departments.members.name"])
  let _ = ix.create_index(["departments.members.lvl"])
  let queries = [
    "{\"messages.tags\":\"urgent\"}", "{\"messages.tags\":\"resolved\"}", "{\"messages.tags\":{\"$in\":[\"billing\",\"general\"]}}",
    "{\"messages.tags\":{\"$gte\":\"r\"}}", "{\"departments.members.name\":\"Ada\"}",
    "{\"departments.members.name\":\"Cy\"}", "{\"departments.members.name\":{\"$in\":[\"Bo\",\"Di\"]}}",
    "{\"departments.members.lvl\":{\"$gte\":4}}", "{\"departments.members.lvl\":{\"$gte\":3,\"$lt\":8}}",
    "{\"messages\":{\"$elemMatch\":{\"tags\":\"urgent\",\"role\":\"user\"}}}",
  ]
  for q in queries {
    let f = @doclet.parse_json(q).unwrap()
    assert_same_results(scan, ix, f)
  }
  debug_inspect(
    ix.explain(@doclet.parse_json("{\"messages.tags\":\"urgent\"}").unwrap()).stage,
    content="\"IXSCAN\"",
  )
  debug_inspect(
    ix.explain(
      @doclet.parse_json("{\"departments.members.name\":\"Cy\"}").unwrap(),
    ).stage,
    content="\"IXSCAN\"",
  )
  debug_inspect(
    ix.explain(
      @doclet.parse_json("{\"departments.members.lvl\":{\"$gte\":5}}").unwrap(),
    ).n_returned,
    content="1",
  )
}

///|
test "stress unknown and malformed query operators" {
  let make = fn() {
    let c = @doclet.new_collection("ops")
    let _ = c.insert_many([
      @doclet.parse_json("{\"city\":\"BJ\",\"age\":25}").unwrap(),
      @doclet.parse_json("{\"city\":\"SH\",\"age\":30}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["city", "age"])
  let bad_queries = [
    "{\"$bad\":null}", "{\"$bad\":{\"$exists\":false}}", "{\"$orr\":[{\"city\":\"BJ\"}]}",
    "{\"city\":{\"$bad\":\"BJ\"}}", "{\"city\":{\"$bad\":null}}", "{\"$and\":\"not_arr\"}",
    "{\"$or\":123}", "{\"$nor\":null}", "{\"city\":{\"$in\":\"not_arr\"}}", "{\"city\":{\"$nin\":123}}",
  ]
  for q in bad_queries {
    let f = @doclet.parse_json(q).unwrap()
    assert_eq(scan.count_documents(f), 0)
    assert_eq(ix.count_documents(f), 0)
  }
}

///|
test "stress empty collection and drain-to-zero refill lifecycle" {
  let col = @doclet.new_collection("drain")
  let empty_f = @doclet.Doc([])
  let city_f = @doclet.parse_json("{\"city\":\"BJ\"}").unwrap()
  debug_inspect(col.find(empty_f).length(), content="0")
  debug_inspect(col.find_one(city_f) is None, content="true")
  debug_inspect(col.count(), content="0")
  debug_inspect(col.count_documents(city_f), content="0")
  debug_inspect(col.explain(city_f).stage, content="\"COLLSCAN\"")
  debug_inspect(
    col.update_one(city_f, @doclet.parse_json("{\"$set\":{\"a\":1}}").unwrap()),
    content="0",
  )
  debug_inspect(
    col.update_many(
      empty_f,
      @doclet.parse_json("{\"$set\":{\"a\":1}}").unwrap(),
    ),
    content="0",
  )
  debug_inspect(col.delete_one(city_f), content="0")
  debug_inspect(col.delete_many(empty_f), content="0")
  debug_inspect(col.drop_index("missing_1"), content="false")
  debug_inspect(
    col.find_with_options(empty_f, @doclet.default_find_options()).length(),
    content="0",
  )
  debug_inspect(col.aggregate_group("city", "age").length(), content="0")
  let _ = col.create_index(["city", "age"])
  let _ = col.create_unique_index(["code"])
  let ep = col.explain(city_f)
  debug_inspect(ep.stage, content="\"IXSCAN\"")
  debug_inspect(ep.keys_examined, content="0")
  debug_inspect(ep.n_returned, content="0")
  let rt = @doclet.restore_collection(col.snapshot()).unwrap()
  debug_inspect(rt.count(), content="0")
  debug_inspect(rt.index_names().length(), content="2")
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let rec_empty = @doclet.recover_collection(storage, wal, "never_existed")
  debug_inspect(rec_empty.count(), content="0")
  // Fill 50 docs, drain one by one to 0, then refill reusing deleted unique keys
  for i = 0; i < 50; i = i + 1 {
    let _ = col.insert_one(
      @doclet.Doc([
        ("city", @doclet.Str("BJ")),
        ("age", @doclet.Int(i)),
        ("code", @doclet.Str("k\{i}")),
      ]),
    )
  }
  debug_inspect(col.count(), content="50")
  for i = 0; i < 50; i = i + 1 {
    debug_inspect(col.delete_one(city_f), content="1")
  }
  debug_inspect(col.count(), content="0")
  let drained_p = col.explain(city_f)
  debug_inspect(drained_p.stage, content="\"IXSCAN\"")
  debug_inspect(drained_p.keys_examined, content="0")
  debug_inspect(drained_p.docs_examined, content="0")
  debug_inspect(drained_p.n_returned, content="0")
  // Refill with previously deleted unique key "k0"
  let _ = col
    .try_insert_one(
      @doclet.parse_json("{\"city\":\"BJ\",\"age\":99,\"code\":\"k0\"}").unwrap(),
    )
    .unwrap()
  debug_inspect(col.explain(city_f).n_returned, content="1")
  // delete_many({}) back to 0 and refill again
  debug_inspect(col.delete_many(empty_f), content="1")
  debug_inspect(col.count(), content="0")
  let _ = col
    .try_insert_one(
      @doclet.parse_json("{\"city\":\"BJ\",\"age\":100,\"code\":\"k0\"}").unwrap(),
    )
    .unwrap()
  debug_inspect(col.explain(city_f).stage, content="\"IXSCAN\"")
  debug_inspect(col.explain(city_f).n_returned, content="1")
}

///|
test "stress int double zero equality across index unique pull and group" {
  let col = @doclet.new_collection("num_eq")
  let _ = col.create_unique_index(["v"])
  debug_inspect(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("i0")), ("v", @doclet.Int(0))]),
    )
    is Some(_),
    content="true",
  )
  debug_inspect(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("d0")), ("v", @doclet.Double(0.0))]),
    )
    is None,
    content="true",
  )
  debug_inspect(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("m0")), ("v", @doclet.Double(-0.0))]),
    )
    is None,
    content="true",
  )
  debug_inspect(
    col.explain(@doclet.Doc([("v", @doclet.Double(0.0))])).n_returned,
    content="1",
  )
  debug_inspect(
    col.explain(@doclet.Doc([("v", @doclet.Double(-0.0))])).n_returned,
    content="1",
  )
  // create_unique_index rejects existing Int(42) and Double(42.0)
  let dup = @doclet.new_collection("dup_num")
  let _ = dup.insert_many([
    @doclet.Doc([("v", @doclet.Int(42))]),
    @doclet.Doc([("v", @doclet.Double(42.0))]),
  ])
  debug_inspect(dup.create_unique_index(["v"]), content="\"\"")
  // Range boundaries on mixed Int and Double
  let make = fn() {
    let c = @doclet.new_collection("mix")
    let _ = c.insert_many([
      @doclet.Doc([("v", @doclet.Double(9.999))]),
      @doclet.Doc([("v", @doclet.Int(10))]),
      @doclet.Doc([("v", @doclet.Double(10.0))]),
      @doclet.Doc([("v", @doclet.Double(10.001))]),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["v"])
  for
    q in [
      "{\"v\":{\"$gt\":10}}", "{\"v\":{\"$gte\":10}}", "{\"v\":{\"$lt\":10}}", "{\"v\":{\"$lte\":10}}",
      "{\"v\":{\"$gte\":10,\"$lte\":10.0}}", "{\"v\":{\"$gt\":9.999,\"$lt\":10.001}}",
    ] {
    assert_same_results(scan, ix, @doclet.parse_json(q).unwrap())
  }
  // $pull with -0.0 removes Int(0) and Double(0.0)
  let pulled = @doclet.apply_update(
    @doclet.Doc([
      (
        "arr",
        @doclet.Arr([@doclet.Int(0), @doclet.Double(0.0), @doclet.Int(1)]),
      ),
    ]),
    @doclet.Doc([("$pull", @doclet.Doc([("arr", @doclet.Double(-0.0))]))]),
  )
  assert_eq(pulled.get_field("arr").unwrap().to_json(), "[1]")
  // aggregate_group merges 0, 0.0, and -0.0 into one group
  let grp = @doclet.new_collection("grp0")
  let _ = grp.insert_many([
    @doclet.Doc([("g", @doclet.Int(0)), ("n", @doclet.Int(1))]),
    @doclet.Doc([("g", @doclet.Double(0.0)), ("n", @doclet.Int(2))]),
    @doclet.Doc([("g", @doclet.Double(-0.0)), ("n", @doclet.Int(3))]),
  ])
  let groups = grp.aggregate_group("g", "n")
  debug_inspect(groups.length(), content="1")
  assert_eq(groups[0].get_field("count").unwrap().to_json(), "3")
  assert_eq(groups[0].get_field("sum").unwrap().to_json(), "6")
}

///|
test "stress 1000 docs batch churn equivalence" {
  let rng = new_rng(0x9E3779B9U)
  let col = @doclet.new_collection("churn")
  let _ = col.create_index(["city", "score"])
  let _ = col.create_index(["tags"])
  let _ = col.create_unique_index(["code"])
  for i = 0; i < 1000; i = i + 1 {
    let tags = [@doclet.Str(rand_tag(rng)), @doclet.Str(rand_tag(rng))]
    let _ = col.try_insert_one(
      @doclet.Doc([
        ("city", @doclet.Str(rand_city(rng))),
        ("score", @doclet.Int(rng.next_int(100))),
        ("tags", @doclet.Arr(tags)),
        ("code", @doclet.Str("c\{i}")),
      ]),
    )
  }
  // 200 updates (unindexed, indexed, and conflicting)
  for i = 0; i < 200; i = i + 1 {
    let target_code = "c\{rng.next_int(1000)}"
    match i % 3 {
      0 => {
        let _ = col.update_one(
          @doclet.Doc([("code", @doclet.Str(target_code))]),
          @doclet.Doc([("$set", @doclet.Doc([("note", @doclet.Str("u\{i}"))]))]),
        )
      }
      1 => {
        let _ = col.update_one(
          @doclet.Doc([("code", @doclet.Str(target_code))]),
          @doclet.Doc([
            ("$set", @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])),
            ("$inc", @doclet.Doc([("score", @doclet.Int(5))])),
            ("$push", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ]),
        )
      }
      _ => {
        let conflict_code = "c\{rng.next_int(1000)}"
        let _ = col.update_one(
          @doclet.Doc([("code", @doclet.Str(target_code))]),
          @doclet.Doc([
            ("$set", @doclet.Doc([("code", @doclet.Str(conflict_code))])),
          ]),
        )
      }
    }
  }
  // 200 deletes
  for i = 0; i < 200; i = i + 1 {
    let _ = col.delete_one(@doclet.Doc([("code", @doclet.Str("c\{i * 3}"))]))
  }
  // 200 upserts (mix of inserts, updates, conflicts)
  for i = 0; i < 200; i = i + 1 {
    let code = if i % 2 == 0 { "up\{i}" } else { "c\{rng.next_int(1000)}" }
    let _ = col.upsert(
      @doclet.Doc([("code", @doclet.Str(code))]),
      @doclet.Doc([
        ("$set", @doclet.Doc([("city", @doclet.Str(rand_city(rng)))])),
        ("$inc", @doclet.Doc([("score", @doclet.Int(1))])),
      ]),
    )
  }
  // Verify 100% equivalence against fresh unindexed clone and snapshot restore
  let clone = @doclet.new_collection("churn_clone")
  for d in col.find(@doclet.Doc([])) {
    let _ = clone.try_insert_one(d)
  }
  let restored = @doclet.restore_collection(col.snapshot()).unwrap()
  assert_eq(col.count(), restored.count())
  assert_eq(col.index_names(), restored.index_names())
  let queries = [
    "{}", "{\"city\":\"BJ\"}", "{\"city\":\"SH\",\"score\":{\"$gte\":20,\"$lt\":70}}",
    "{\"city\":{\"$in\":[\"GZ\",\"SZ\"]}}", "{\"tags\":\"a\"}", "{\"tags\":{\"$in\":[\"b\",\"c\"]}}",
    "{\"tags\":{\"$gte\":\"b\",\"$lt\":\"d\"}}", "{\"$and\":[{\"city\":\"BJ\"},{\"score\":{\"$gte\":50}}]}",
    "{\"$or\":[{\"city\":\"GZ\"},{\"tags\":\"e\"}]}", "{\"$nor\":[{\"city\":\"BJ\"},{\"city\":\"SH\"}]}",
    "{\"note\":{\"$exists\":true}}", "{\"code\":\"up0\"}",
  ]
  for q in queries {
    let f = @doclet.parse_json(q).unwrap()
    assert_same_results(clone, col, f)
    assert_same_results(clone, restored, f)
  }
}

///|
test "stress explicit id and auto id interleaving" {
  let col = @doclet.new_collection("ids")
  // Explicit _id: 1 followed by auto _id must NOT deadlock at 1
  let d1 = col
    .try_insert_one(
      @doclet.Doc([("_id", @doclet.Int(1)), ("name", @doclet.Str("Ada"))]),
    )
    .unwrap()
  assert_eq(d1.get_field("_id").unwrap().to_json(), "1")
  let d2 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Bo"))]))
    .unwrap()
  assert_eq(d2.get_field("_id").unwrap().to_json(), "2")
  // Explicit _id: 10 advances auto _id to 11
  let _ = col
    .try_insert_one(
      @doclet.Doc([("_id", @doclet.Int(10)), ("name", @doclet.Str("Cy"))]),
    )
    .unwrap()
  let d11 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Di"))]))
    .unwrap()
  assert_eq(d11.get_field("_id").unwrap().to_json(), "11")
  // Explicit Double(12.0) _id is skipped by auto _id
  let _ = col
    .try_insert_one(
      @doclet.Doc([("_id", @doclet.Double(12.0)), ("name", @doclet.Str("Ed"))]),
    )
    .unwrap()
  let d13 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Fi"))]))
    .unwrap()
  assert_eq(d13.get_field("_id").unwrap().to_json(), "13")
  // Non-integer _id types are unique and leave auto _id unaffected
  let special_ids : Array[@doclet.Value] = [
    @doclet.Str("u-1"),
    @doclet.Null,
    @doclet.Arr([@doclet.Int(1), @doclet.Int(2)]),
    @doclet.Doc([("k", @doclet.Int(1))]),
  ]
  for sid in special_ids {
    assert_true(
      col.try_insert_one(
        @doclet.Doc([("_id", sid), ("name", @doclet.Str("s"))]),
      )
      is Some(_),
    )
    assert_true(
      col.try_insert_one(
        @doclet.Doc([("_id", sid), ("name", @doclet.Str("dup"))]),
      )
      is None,
    )
  }
  let d14 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Ga"))]))
    .unwrap()
  assert_eq(d14.get_field("_id").unwrap().to_json(), "14")
  // update_one setting _id to 20 advances next_id to 21
  assert_eq(
    col.update_one(
      @doclet.Doc([("name", @doclet.Str("Bo"))]),
      @doclet.Doc([("$set", @doclet.Doc([("_id", @doclet.Int(20))]))]),
    ),
    1,
  )
  let d21 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Ha"))]))
    .unwrap()
  assert_eq(d21.get_field("_id").unwrap().to_json(), "21")
  // update_many setting _id to 25 advances next_id to 26
  assert_eq(
    col.update_many(
      @doclet.Doc([("name", @doclet.Str("Cy"))]),
      @doclet.Doc([("$set", @doclet.Doc([("_id", @doclet.Int(25))]))]),
    ),
    1,
  )
  let d26 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Ia"))]))
    .unwrap()
  assert_eq(d26.get_field("_id").unwrap().to_json(), "26")
  // upsert update path setting _id to 30 advances next_id to 31
  assert_eq(
    col.upsert(
      @doclet.Doc([("name", @doclet.Str("Di"))]),
      @doclet.Doc([("$set", @doclet.Doc([("_id", @doclet.Int(30))]))]),
    ),
    "updated",
  )
  let d31 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("Ja"))]))
    .unwrap()
  assert_eq(d31.get_field("_id").unwrap().to_json(), "31")
  // $unset _id frees the old _id for reuse
  assert_eq(
    col.update_one(
      @doclet.Doc([("_id", @doclet.Int(1))]),
      @doclet.Doc([("$unset", @doclet.Doc([("_id", @doclet.Int(1))]))]),
    ),
    1,
  )
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("_id", @doclet.Int(1)), ("name", @doclet.Str("ReAda"))]),
    )
    is Some(_),
  )
  // Non-sparse unique index refuses creation when multiple docs miss the field (treated as Null)
  assert_eq(col.create_unique_index(["email"]), "")
  // Unique index conflict on auto _id insert must NOT advance next_id
  let ucol = @doclet.new_collection("uid")
  assert_eq(ucol.create_unique_index(["email"]), "email_1")
  let u1 = ucol
    .try_insert_one(
      @doclet.Doc([
        ("name", @doclet.Str("U1")),
        ("email", @doclet.Str("a@x.com")),
      ]),
    )
    .unwrap()
  assert_eq(u1.get_field("_id").unwrap().to_json(), "1")
  assert_true(
    ucol.try_insert_one(
      @doclet.Doc([
        ("name", @doclet.Str("U2")),
        ("email", @doclet.Str("a@x.com")),
      ]),
    )
    is None,
  )
  let u3 = ucol
    .try_insert_one(
      @doclet.Doc([
        ("name", @doclet.Str("U3")),
        ("email", @doclet.Str("b@x.com")),
      ]),
    )
    .unwrap()
  assert_eq(u3.get_field("_id").unwrap().to_json(), "2")
  // Max Int32 explicit _id does not wrap or loop
  assert_true(
    col.try_insert_one(
      @doclet.Doc([
        ("_id", @doclet.Int(2147483647)),
        ("name", @doclet.Str("max")),
      ]),
    )
    is Some(_),
  )
  let d32 = col
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("after_max"))]))
    .unwrap()
  assert_eq(d32.get_field("_id").unwrap().to_json(), "32")
  // Snapshot with nextId == Int32 max and existing max _id cleanly rejects auto _id
  let full_snap = "{\"name\":\"mx\",\"nextId\":2147483647,\"indexes\":[],\"docs\":[{\"_id\":2147483647,\"name\":\"max\"}]}"
  let mx = @doclet.restore_collection(full_snap).unwrap()
  assert_true(
    mx.try_insert_one(@doclet.Doc([("name", @doclet.Str("overflow"))])) is None,
  )
  // Secondary _id index works and dropping it keeps internal _id uniqueness
  let _ = col.create_index(["_id"])
  let id_plan = col.explain(@doclet.Doc([("_id", @doclet.Int(32))]))
  debug_inspect(id_plan.stage, content="\"IXSCAN\"")
  debug_inspect(id_plan.n_returned, content="1")
  assert_true(col.drop_index("_id_1"))
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("_id", @doclet.Int(32)), ("name", @doclet.Str("dup32"))]),
    )
    is None,
  )
}

///|
test "stress nested empty array path semantics" {
  let doc1 = @doclet.parse_json(
    "{\"k\":\"empty_tags\",\"messages\":[{\"tags\":[]}]}",
  ).unwrap()
  let doc2 = @doclet.parse_json(
    "{\"k\":\"no_tags\",\"messages\":[{\"other\":1}]}",
  ).unwrap()
  let doc3 = @doclet.parse_json("{\"k\":\"empty_msgs\",\"messages\":[]}").unwrap()
  let doc4 = @doclet.parse_json(
    "{\"k\":\"mixed\",\"messages\":[{\"tags\":[\"a\"]},{\"tags\":[]}]}",
  ).unwrap()
  let doc5 = @doclet.parse_json(
    "{\"k\":\"deep_empty\",\"groups\":[{\"members\":[{\"tags\":[]}]}]}",
  ).unwrap()
  assert_eq(doc1.get_path("messages.tags").unwrap().to_json(), "[]")
  assert_true(doc2.get_path("messages.tags") is None)
  assert_true(doc3.get_path("messages.tags") is None)
  assert_eq(doc5.get_path("groups.members.tags").unwrap().to_json(), "[]")
  let make = fn() {
    let c = @doclet.new_collection("empty_nested")
    let _ = c.insert_many([doc1, doc2, doc3, doc4, doc5])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["messages.tags"])
  let _ = ix.create_index(["groups.members.tags"])
  let exists_f = @doclet.parse_json("{\"messages.tags\":{\"$exists\":true}}").unwrap()
  assert_eq(scan.count_documents(exists_f), 2)
  assert_same_results(scan, ix, exists_f)
  let empty_eq = @doclet.parse_json("{\"messages.tags\":[]}").unwrap()
  let p_empty = ix.explain(empty_eq)
  debug_inspect(p_empty.stage, content="\"IXSCAN\"")
  assert_eq(p_empty.n_returned, 1)
  assert_same_results(scan, ix, empty_eq)
  let null_f = @doclet.parse_json("{\"messages.tags\":null}").unwrap()
  assert_eq(scan.count_documents(null_f), 3)
  assert_same_results(scan, ix, null_f)
  let gt_f = @doclet.parse_json("{\"messages.tags\":{\"$gt\":\"z\"}}").unwrap()
  assert_eq(scan.count_documents(gt_f), 0)
  assert_same_results(scan, ix, gt_f)
  let deep_eq = @doclet.parse_json("{\"groups.members.tags\":[]}").unwrap()
  let p_deep = ix.explain(deep_eq)
  debug_inspect(p_deep.stage, content="\"IXSCAN\"")
  assert_eq(p_deep.n_returned, 1)
  assert_same_results(scan, ix, deep_eq)
}

///|
test "stress compound 3-field index and duplicate field index" {
  let make_cube = fn() {
    let c = @doclet.new_collection("cube")
    for a = 0; a < 4; a = a + 1 {
      for b = 0; b < 4; b = b + 1 {
        for cc = 0; cc < 4; cc = cc + 1 {
          let _ = c.insert_one(
            @doclet.Doc([
              ("a", @doclet.Int(a)),
              ("b", @doclet.Int(b)),
              ("c", @doclet.Int(cc)),
            ]),
          )
        }
      }
    }
    c
  }
  let scan = make_cube()
  let ix = make_cube()
  let _ = ix.create_index(["a", "b", "c"])
  let q1 = @doclet.parse_json("{\"a\":2}").unwrap()
  let p1 = ix.explain(q1)
  debug_inspect(p1.stage, content="\"IXSCAN\"")
  assert_eq(p1.keys_examined, 16)
  assert_eq(p1.docs_examined, 16)
  assert_eq(p1.n_returned, 16)
  assert_same_results(scan, ix, q1)
  let q2 = @doclet.parse_json("{\"a\":2,\"b\":1}").unwrap()
  let p2 = ix.explain(q2)
  debug_inspect(p2.stage, content="\"IXSCAN\"")
  assert_eq(p2.keys_examined, 4)
  assert_eq(p2.docs_examined, 4)
  assert_eq(p2.n_returned, 4)
  assert_same_results(scan, ix, q2)
  let q3 = @doclet.parse_json("{\"a\":2,\"b\":1,\"c\":3}").unwrap()
  let p3 = ix.explain(q3)
  debug_inspect(p3.stage, content="\"IXSCAN\"")
  assert_eq(p3.keys_examined, 1)
  assert_eq(p3.docs_examined, 1)
  assert_eq(p3.n_returned, 1)
  assert_same_results(scan, ix, q3)
  let q4 = @doclet.parse_json("{\"a\":2,\"b\":1,\"c\":{\"$gte\":1,\"$lte\":2}}").unwrap()
  let p4 = ix.explain(q4)
  debug_inspect(p4.stage, content="\"IXSCAN\"")
  assert_eq(p4.keys_examined, 2)
  assert_eq(p4.docs_examined, 2)
  assert_eq(p4.n_returned, 2)
  assert_same_results(scan, ix, q4)
  let q5 = @doclet.parse_json("{\"a\":2,\"b\":{\"$in\":[0,3,0]}}").unwrap()
  let p5 = ix.explain(q5)
  debug_inspect(p5.stage, content="\"IXSCAN\"")
  assert_eq(p5.keys_examined, 8)
  assert_eq(p5.docs_examined, 8)
  assert_eq(p5.n_returned, 8)
  assert_same_results(scan, ix, q5)
  let q6 = @doclet.parse_json("{\"b\":1,\"c\":2}").unwrap()
  let p6 = ix.explain(q6)
  debug_inspect(p6.stage, content="\"COLLSCAN\"")
  assert_eq(p6.n_returned, 4)
  assert_same_results(scan, ix, q6)
  // Duplicate-field index ["a", "a"] with scalars and arrays
  let make_dup = fn() {
    let c = @doclet.new_collection("dup_field")
    let _ = c.insert_many([
      @doclet.parse_json("{\"k\":\"s1\",\"a\":1}").unwrap(),
      @doclet.parse_json("{\"k\":\"a12\",\"a\":[1,2]}").unwrap(),
      @doclet.parse_json("{\"k\":\"a23\",\"a\":[2,3]}").unwrap(),
      @doclet.parse_json("{\"k\":\"ae\",\"a\":[]}").unwrap(),
    ])
    c
  }
  let dscan = make_dup()
  let dix = make_dup()
  let _ = dix.create_index(["a", "a"])
  let dup_queries = [
    "{\"a\":1}", "{\"a\":[1,2]}", "{\"a\":{\"$gte\":2}}", "{\"$and\":[{\"a\":1},{\"a\":2}]}",
  ]
  for q in dup_queries {
    assert_same_results(dscan, dix, @doclet.parse_json(q).unwrap())
  }
  assert_eq(
    dix.update_one(
      @doclet.parse_json("{\"k\":\"a12\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"a\":[3,4]}}").unwrap(),
    ),
    1,
  )
  assert_eq(dix.delete_one(@doclet.parse_json("{\"a\":1}").unwrap()), 1)
  let dclone = @doclet.new_collection("dup_clone")
  for d in dix.find(@doclet.Doc([])) {
    let _ = dclone.try_insert_one(d)
  }
  for q in dup_queries {
    assert_same_results(dclone, dix, @doclet.parse_json(q).unwrap())
  }
}

///|
test "stress special collection names and wal idempotent edge cases" {
  let names = ["", "col \"quoted\" \\ 中文", "a.b/c:d"]
  for name in names {
    let storage = @doclet.new_memory_storage()
    let wal = @doclet.new_memory_wal_storage()
    let col = @doclet.new_collection(name)
    let _ = col.log_create_index(wal, ["k"])
    let _ = col.log_insert_one(
      wal,
      @doclet.Doc([("k", @doclet.Str("v1")), ("n", @doclet.Int(1))]),
    )
    col.save_to(storage)
    let loaded = @doclet.load_from(storage, name).unwrap()
    assert_eq(loaded.name, name)
    assert_eq(loaded.count(), 1)
    let _ = col.log_update_one(
      wal,
      @doclet.Doc([("k", @doclet.Str("v1"))]),
      @doclet.Doc([("$inc", @doclet.Doc([("n", @doclet.Int(5))]))]),
    )
    col.checkpoint(storage, wal)
    assert_eq(@doclet.WalStorage::read_all(wal, name).length(), 0)
    let rec = @doclet.recover_collection(storage, wal, name)
    assert_eq(rec.name, name)
    assert_eq(rec.count(), 1)
    assert_eq(
      rec
      .find_one(@doclet.Doc([("k", @doclet.Str("v1"))]))
      .unwrap()
      .get_field("n")
      .unwrap()
      .to_json(),
      "6",
    )
  }
  // Failed/no-op WAL operations append ZERO records
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("noop_wal")
  let _ = col.log_create_index(wal, ["code"], unique=true)
  let _ = col.log_insert_one(
    wal,
    @doclet.Doc([("code", @doclet.Str("k1")), ("dup", @doclet.Int(1))]),
  )
  let _ = col.log_insert_one(
    wal,
    @doclet.Doc([("code", @doclet.Str("k2")), ("dup", @doclet.Int(1))]),
  )
  col.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "noop_wal").length(), 0)
  assert_true(
    col.log_insert_one(wal, @doclet.Doc([("code", @doclet.Str("k1"))])) is None,
  )
  assert_eq(
    col.log_update_one(
      wal,
      @doclet.Doc([("code", @doclet.Str("none"))]),
      @doclet.Doc([("$set", @doclet.Doc([("x", @doclet.Int(1))]))]),
    ),
    0,
  )
  assert_eq(
    col.log_update_many(
      wal,
      @doclet.Doc([("code", @doclet.Str("none"))]),
      @doclet.Doc([("$set", @doclet.Doc([("x", @doclet.Int(1))]))]),
    ),
    0,
  )
  assert_eq(
    col.log_delete_one(wal, @doclet.Doc([("code", @doclet.Str("none"))])),
    0,
  )
  assert_eq(
    col.log_delete_many(wal, @doclet.Doc([("code", @doclet.Str("none"))])),
    0,
  )
  assert_eq(col.log_create_index(wal, []), "")
  assert_eq(col.log_create_index(wal, ["dup"], unique=true), "")
  assert_eq(col.log_drop_index(wal, "missing_1"), false)
  assert_eq(@doclet.WalStorage::read_all(wal, "noop_wal").length(), 0)
  // Replaying identical insert records twice is idempotent
  let wal2 = @doclet.new_memory_wal_storage()
  let src = @doclet.new_collection("idem")
  let _ = src.log_insert_one(wal2, @doclet.Doc([("v", @doclet.Int(1))]))
  let _ = src.log_insert_one(wal2, @doclet.Doc([("v", @doclet.Int(2))]))
  let records = @doclet.WalStorage::read_all(wal2, "idem")
  let dst = @doclet.new_collection("idem")
  assert_eq(dst.replay_wal(records), 2)
  assert_eq(dst.replay_wal(records), 0)
  assert_eq(dst.count(), 2)
  // WAL update_one advancing _id to 50 yields next auto _id == 51 on live & recovered
  let _ = col.log_update_one(
    wal,
    @doclet.Doc([("code", @doclet.Str("k1"))]),
    @doclet.Doc([("$set", @doclet.Doc([("_id", @doclet.Int(50))]))]),
  )
  let rec = @doclet.recover_collection(storage, wal, "noop_wal")
  let next_live = col
    .try_insert_one(@doclet.Doc([("code", @doclet.Str("k3"))]))
    .unwrap()
  let next_rec = rec
    .try_insert_one(@doclet.Doc([("code", @doclet.Str("k3"))]))
    .unwrap()
  assert_eq(next_live.get_field("_id").unwrap().to_json(), "51")
  assert_eq(next_rec.get_field("_id").unwrap().to_json(), "51")
}

///|
test "stress large string and 10k snapshot linear json performance" {
  let mut big = "abc\"\\\n\t\u{01}中文😀0123456789xyz"
  for i = 0; i < 10; i = i + 1 {
    big = big + big
  }
  let big_doc = @doclet.Doc([("payload", @doclet.Str(big))])
  let parsed = @doclet.parse_json(big_doc.to_json()).unwrap()
  assert_true(@doclet.values_equal(big_doc, parsed))
  let big_col = @doclet.new_collection("big_str")
  let _ = big_col.insert_one(big_doc)
  let big_restored = @doclet.restore_collection(big_col.snapshot()).unwrap()
  let got = big_restored.find(@doclet.Doc([]))[0].get_field("payload").unwrap()
  assert_true(@doclet.values_equal(got, @doclet.Str(big)))
  match got {
    @doclet.Str(s) => assert_eq(s.length(), big.length())
    _ => assert_true(false)
  }
  // 10,000-doc snapshot round-trip preserves index and fast IXSCAN
  let col = @doclet.new_collection("snap10k")
  for i = 0; i < 10000; i = i + 1 {
    let _ = col.insert_one(
      @doclet.Doc([
        ("n", @doclet.Int(i)),
        ("city", @doclet.Str("city\{i % 100}")),
        ("score", @doclet.Int(i % 1000)),
      ]),
    )
  }
  let _ = col.create_index(["city", "score"])
  let restored = @doclet.restore_collection(col.snapshot()).unwrap()
  assert_eq(restored.count(), 10000)
  assert_eq(restored.index_names(), ["city_1_score_1"])
  let p = restored.explain(
    @doclet.parse_json(
      "{\"city\":\"city42\",\"score\":{\"$gte\":500,\"$lt\":700}}",
    ).unwrap(),
  )
  debug_inspect(p.stage, content="\"IXSCAN\"")
  assert_eq(p.n_returned, 20)
}

///|
fn rand_messages(rng : Rng) -> @doclet.Value {
  match rng.next_int(5) {
    0 => @doclet.Arr([])
    1 => @doclet.Arr([@doclet.Doc([("tags", @doclet.Arr([]))])])
    2 => @doclet.Arr([@doclet.Doc([("other", @doclet.Int(rng.next_int(3)))])])
    _ => {
      let msgs : Array[@doclet.Value] = []
      let m = 1 + rng.next_int(3)
      for i = 0; i < m; i = i + 1 {
        let tags : Array[@doclet.Value] = []
        let t = rng.next_int(3)
        for j = 0; j < t; j = j + 1 {
          tags.push(@doclet.Str(rand_tag(rng)))
        }
        msgs.push(@doclet.Doc([("tags", @doclet.Arr(tags))]))
      }
      @doclet.Arr(msgs)
    }
  }
}

///|
test "stress cross-type mixed collection 400 docs fuzz" {
  let rng = new_rng(0x7F4A7C15U)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let live = @doclet.new_collection("mix400")
  let _ = live.log_create_index(wal, ["city", "age"])
  let _ = live.log_create_index(wal, ["messages.tags"])
  let _ = live.log_create_index(wal, ["code"], unique=true)
  for step = 0; step < 400; step = step + 1 {
    if step == 200 {
      live.checkpoint(storage, wal)
    }
    let mut d = rand_doc(rng)
      .set_path("code", @doclet.Str("m\{step}"))
      .set_path("messages", rand_messages(rng))
    match rng.next_int(4) {
      0 => () // auto _id
      1 => d = d.set_path("_id", @doclet.Int(10 + rng.next_int(600)))
      2 =>
        d = d.set_path(
          "_id",
          @doclet.Double((10 + rng.next_int(600)).to_double()),
        )
      _ => d = d.set_path("_id", @doclet.Str("sid-\{step}"))
    }
    let _ = live.log_insert_one(wal, d)
  }
  for step = 0; step < 80; step = step + 1 {
    match rng.next_int(8) {
      0 => {
        let mut d = rand_doc(rng)
          .set_path("code", @doclet.Str("x\{step}"))
          .set_path("messages", rand_messages(rng))
        if rng.next_int(2) == 0 {
          d = d.set_path("_id", @doclet.Int(1 + rng.next_int(800)))
        }
        let _ = live.log_insert_one(wal, d)
      }
      1 => {
        let dup_code = "m\{rng.next_int(200)}"
        let _ = live.log_insert_one(
          wal,
          rand_doc(rng).set_path("code", @doclet.Str(dup_code)),
        )
      }
      2 => {
        let _ = live.log_update_one(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
          @doclet.Doc([
            ("$inc", @doclet.Doc([("age", @doclet.Int(1))])),
            ("$set", @doclet.Doc([("messages", rand_messages(rng))])),
          ]),
        )
      }
      3 => {
        let _ = live.log_update_many(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
          @doclet.Doc([
            ("$pull", @doclet.Doc([("tags", @doclet.Str(rand_tag(rng)))])),
          ]),
        )
      }
      4 => {
        let _ = live.log_delete_one(
          wal,
          @doclet.Doc([("city", @doclet.Str(rand_city(rng)))]),
        )
      }
      5 => {
        let _ = live.log_delete_many(
          wal,
          @doclet.Doc([
            ("city", @doclet.Str(rand_city(rng))),
            ("age", @doclet.Doc([("$gt", @doclet.Int(54))])),
          ]),
        )
      }
      6 => {
        let _ = live.log_drop_index(wal, "messages.tags_1")
      }
      _ => {
        let _ = live.log_create_index(wal, ["messages.tags"])
      }
    }
  }
  let recovered = @doclet.recover_collection(storage, wal, "mix400")
  let scan_clone = @doclet.new_collection("mix400_scan")
  for d in live.find(@doclet.Doc([])) {
    let _ = scan_clone.try_insert_one(d)
  }
  assert_eq(live.count(), recovered.count())
  assert_eq(live.index_names(), recovered.index_names())
  let rand_mix_query = fn() {
    match rng.next_int(7) {
      0 => @doclet.Doc([("messages.tags", @doclet.Arr([]))])
      1 =>
        @doclet.Doc([
          ("messages.tags", @doclet.Doc([("$exists", @doclet.Bool(true))])),
        ])
      2 => @doclet.Doc([("messages.tags", @doclet.Null)])
      3 =>
        @doclet.Doc([
          (
            "messages.tags",
            @doclet.Doc([
              (
                "$in",
                @doclet.Arr([
                  @doclet.Str(rand_tag(rng)),
                  @doclet.Str(rand_tag(rng)),
                ]),
              ),
            ]),
          ),
        ])
      4 =>
        @doclet.Doc([
          ("messages.tags", @doclet.Doc([("$gte", @doclet.Str(rand_tag(rng)))])),
        ])
      5 =>
        @doclet.Doc([
          ("city", @doclet.Str(rand_city(rng))),
          (
            "age",
            @doclet.Doc([
              ("$gte", @doclet.Int(rng.next_int(40))),
              ("$lt", @doclet.Int(20 + rng.next_int(45))),
            ]),
          ),
        ])
      _ => rand_leaf_query(rng)
    }
  }
  for i = 0; i < 250; i = i + 1 {
    let filter = match rng.next_int(4) {
      0 => rand_mix_query()
      1 =>
        @doclet.Doc([
          ("$and", @doclet.Arr([rand_mix_query(), rand_mix_query()])),
        ])
      2 =>
        @doclet.Doc([("$or", @doclet.Arr([rand_mix_query(), rand_mix_query()]))])
      _ =>
        @doclet.Doc([
          ("$nor", @doclet.Arr([rand_mix_query(), rand_mix_query()])),
        ])
    }
    assert_same_results(scan_clone, live, filter)
    assert_same_results(scan_clone, recovered, filter)
  }
  // Auto _id after recovery matches live collection exactly
  let extra_live = live
    .try_insert_one(@doclet.Doc([("code", @doclet.Str("final_mix"))]))
    .unwrap()
  let extra_rec = recovered
    .try_insert_one(@doclet.Doc([("code", @doclet.Str("final_mix"))]))
    .unwrap()
  assert_eq(
    extra_live.get_field("_id").unwrap().to_json(),
    extra_rec.get_field("_id").unwrap().to_json(),
  )
}

///|
test "stress colliding index names coexistence upgrade and wal recovery" {
  let col = @doclet.new_collection("idx_col")
  let n1 = col.create_index(["a", "b"])
  let n2 = col.create_index(["a_1_b"])
  assert_eq(n1, "a_1_b_1")
  assert_eq(n2, "a_1_b_1#2")
  assert_eq(col.index_names(), ["a_1_b_1", "a_1_b_1#2"])
  // Idempotent by field list
  assert_eq(col.create_index(["a_1_b"]), "a_1_b_1#2")
  assert_eq(col.index_names().length(), 2)
  let _ = col.insert_many([
    @doclet.parse_json("{\"a\":1,\"b\":2,\"a_1_b\":10}").unwrap(),
    @doclet.parse_json("{\"a\":1,\"b\":2,\"a_1_b\":20}").unwrap(),
  ])
  let p1 = col.explain(@doclet.parse_json("{\"a\":1,\"b\":2}").unwrap())
  debug_inspect(p1.stage, content="\"IXSCAN\"")
  assert_eq(p1.index_name, "a_1_b_1")
  assert_eq(p1.n_returned, 2)
  let p2 = col.explain(@doclet.parse_json("{\"a_1_b\":20}").unwrap())
  debug_inspect(p2.stage, content="\"IXSCAN\"")
  assert_eq(p2.index_name, "a_1_b_1#2")
  assert_eq(p2.n_returned, 1)
  // Upgrading ["a_1_b"] to unique must NOT overwrite ["a", "b"]
  assert_eq(col.create_unique_index(["a_1_b"]), "a_1_b_1#2")
  assert_eq(col.index_names(), ["a_1_b_1", "a_1_b_1#2"])
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"a\":9,\"b\":9,\"a_1_b\":10}").unwrap(),
    )
    is None,
  )
  assert_true(
    col.try_insert_one(
      @doclet.parse_json("{\"a\":1,\"b\":2,\"a_1_b\":30}").unwrap(),
    )
    is Some(_),
  )
  let p3 = col.explain(@doclet.parse_json("{\"a\":1,\"b\":2}").unwrap())
  assert_eq(p3.index_name, "a_1_b_1")
  assert_eq(p3.n_returned, 3)
  // Disambiguated name survives snapshot restore even after first index is dropped
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let wcol = @doclet.new_collection("widx")
  let wn1 = wcol.log_create_index(wal, ["a", "b"])
  let wn2 = wcol.log_create_index(wal, ["a_1_b"])
  assert_eq(wn1, "a_1_b_1")
  assert_eq(wn2, "a_1_b_1#2")
  assert_true(wcol.log_drop_index(wal, wn1))
  wcol.checkpoint(storage, wal)
  let loaded = @doclet.load_from(storage, "widx").unwrap()
  assert_eq(loaded.index_names(), ["a_1_b_1#2"])
  assert_true(wcol.log_drop_index(wal, wn2))
  let rec = @doclet.recover_collection(storage, wal, "widx")
  assert_eq(rec.index_names().length(), 0)
}

///|
test "stress unique multikey overflow exact conflict detection" {
  // Single-field unique multikey overflow (>1024 elements)
  let col = @doclet.new_collection("ov_unique")
  let _ = col.create_unique_index(["tags"])
  let big_tags : Array[@doclet.Value] = []
  for i = 0; i < 1100; i = i + 1 {
    big_tags.push(@doclet.Int(i))
  }
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("big")), ("tags", @doclet.Arr(big_tags))]),
    )
    is Some(_),
  )
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("dup_int")), ("tags", @doclet.Int(500))]),
    )
    is None,
  )
  assert_true(
    col.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("dup_dbl")),
        ("tags", @doclet.Double(500.0)),
      ]),
    )
    is None,
  )
  assert_true(
    col.try_insert_one(
      @doclet.Doc([("k", @doclet.Str("ok")), ("tags", @doclet.Int(2000))]),
    )
    is Some(_),
  )
  assert_eq(
    col.update_one(
      @doclet.Doc([("k", @doclet.Str("ok"))]),
      @doclet.Doc([
        (
          "$set",
          @doclet.Doc([
            ("tags", @doclet.Arr([@doclet.Int(2000), @doclet.Int(500)])),
          ]),
        ),
      ]),
    ),
    0,
  )
  assert_eq(
    col.update_many(
      @doclet.Doc([("k", @doclet.Str("ok"))]),
      @doclet.Doc([
        ("$set", @doclet.Doc([("tags", @doclet.Arr([@doclet.Int(500)]))])),
      ]),
    ),
    0,
  )
  // create_unique_index refuses existing overflowing conflict
  let pre = @doclet.new_collection("pre_ov")
  let _ = pre.insert_many([
    @doclet.Doc([("tags", @doclet.Arr(big_tags.copy()))]),
    @doclet.Doc([("tags", @doclet.Int(500))]),
  ])
  assert_eq(pre.create_unique_index(["tags"]), "")
  // Compound unique multikey overflow (40 x 40 = 1600 tuples)
  let ccol = @doclet.new_collection("ov_comp_unique")
  let _ = ccol.create_unique_index(["a", "b"])
  let r0_39 : Array[@doclet.Value] = []
  let r40_79 : Array[@doclet.Value] = []
  let r39_78 : Array[@doclet.Value] = []
  for i = 0; i < 40; i = i + 1 {
    r0_39.push(@doclet.Int(i))
    r40_79.push(@doclet.Int(40 + i))
    r39_78.push(@doclet.Int(39 + i))
  }
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("big1")),
        ("a", @doclet.Arr(r0_39.copy())),
        ("b", @doclet.Arr(r0_39.copy())),
      ]),
    )
    is Some(_),
  )
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("c1")),
        ("a", @doclet.Int(5)),
        ("b", @doclet.Int(5)),
      ]),
    )
    is None,
  )
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("ok1")),
        ("a", @doclet.Int(5)),
        ("b", @doclet.Int(99)),
      ]),
    )
    is Some(_),
  )
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("disjoint")),
        ("a", @doclet.Arr(r0_39.copy())),
        ("b", @doclet.Arr(r40_79.copy())),
      ]),
    )
    is Some(_),
  )
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("overlap")),
        ("a", @doclet.Arr(r39_78.copy())),
        ("b", @doclet.Arr(r39_78.copy())),
      ]),
    )
    is None,
  )
  assert_eq(
    ccol.update_one(
      @doclet.Doc([("k", @doclet.Str("ok1"))]),
      @doclet.Doc([("$set", @doclet.Doc([("b", @doclet.Int(5))]))]),
    ),
    0,
  )
  // Shrinking overflowing docs recovers IXSCAN and keeps uniqueness enforced
  assert_eq(
    ccol.update_one(
      @doclet.Doc([("k", @doclet.Str("big1"))]),
      @doclet.Doc([
        ("$set", @doclet.Doc([("a", @doclet.Int(1)), ("b", @doclet.Int(1))])),
      ]),
    ),
    1,
  )
  assert_eq(
    ccol.update_one(
      @doclet.Doc([("k", @doclet.Str("disjoint"))]),
      @doclet.Doc([
        ("$set", @doclet.Doc([("a", @doclet.Int(2)), ("b", @doclet.Int(2))])),
      ]),
    ),
    1,
  )
  let p = ccol.explain(
    @doclet.Doc([("a", @doclet.Int(1)), ("b", @doclet.Int(1))]),
  )
  debug_inspect(p.stage, content="\"IXSCAN\"")
  assert_eq(p.n_returned, 1)
  assert_true(
    ccol.try_insert_one(
      @doclet.Doc([
        ("k", @doclet.Str("dup_after_shrink")),
        ("a", @doclet.Int(1)),
        ("b", @doclet.Int(1)),
      ]),
    )
    is None,
  )
}

///|
test "stress aggregate_group high cardinality 2500 groups" {
  let col = @doclet.new_collection("agg_big")
  for i = 0; i < 5000; i = i + 1 {
    let g = if i < 2500 {
      @doclet.Int(i)
    } else {
      @doclet.Double((i - 2500).to_double())
    }
    let v = if i % 5 == 0 || (i >= 2500 && i % 3 == 0) {
      @doclet.Str("na")
    } else {
      @doclet.Int(i % 10)
    }
    let _ = col.insert_one(@doclet.Doc([("g", g), ("v", v)]))
  }
  let groups = col.aggregate_group("g", "v")
  assert_eq(groups.length(), 2500)
  for i = 0; i < groups.length(); i = i + 1 {
    assert_eq(groups[i].get_field("count").unwrap().to_json(), "2")
    assert_true(groups[i].get_field("_id").unwrap() is @doclet.Int(_))
    if i > 0 {
      assert_true(
        @doclet.compare_values(
          groups[i - 1].get_field("_id").unwrap(),
          groups[i].get_field("_id").unwrap(),
        ) <
        0,
      )
    }
  }
  // Group 0: both non-numeric
  assert_eq(groups[0].get_field("sum").unwrap().to_json(), "0")
  assert_eq(groups[0].get_field("avg").unwrap().to_json(), "0")
  // Group 1: both numeric (1 + 1)
  assert_eq(groups[1].get_field("sum").unwrap().to_json(), "2")
  assert_eq(groups[1].get_field("avg").unwrap().to_json(), "1")
  // Group 2: one numeric (2), one non-numeric ("na")
  assert_eq(groups[2].get_field("sum").unwrap().to_json(), "2")
  assert_eq(groups[2].get_field("avg").unwrap().to_json(), "2")
}

///|
test "stress json exact depth 256 257 width 1000 controls and non-bmp unicode" {
  let mut arr256 = "1"
  let mut obj256 = "1"
  let mut alt256 = "1"
  for i = 0; i < 256; i = i + 1 {
    arr256 = "[" + arr256 + "]"
    obj256 = "{\"a\":" + obj256 + "}"
  }
  for i = 0; i < 128; i = i + 1 {
    alt256 = "[{\"a\":" + alt256 + "}]"
  }
  assert_true(@doclet.parse_json(arr256) is Some(_))
  assert_true(@doclet.parse_json(obj256) is Some(_))
  assert_true(@doclet.parse_json(alt256) is Some(_))
  assert_true(@doclet.parse_json("[" + arr256 + "]") is None)
  assert_true(@doclet.parse_json("{\"a\":" + obj256 + "}") is None)
  assert_true(@doclet.parse_json("[" + alt256 + "]") is None)
  // Wide flat array of 1000 empty objects
  let wide_buf = StringBuilder::StringBuilder()
  wide_buf.write_char('[')
  for i = 0; i < 1000; i = i + 1 {
    if i > 0 {
      wide_buf.write_char(',')
    }
    wide_buf.write_string("{}")
  }
  wide_buf.write_char(']')
  match @doclet.parse_json(wide_buf.to_string()) {
    Some(@doclet.Arr(items)) => assert_eq(items.length(), 1000)
    _ => assert_true(false)
  }
  // Non-BMP Unicode characters directly in JSON round-trip through snapshot
  let non_bmp = @doclet.parse_json("{\"emoji\":\"🚀𠮷🔥\"}").unwrap()
  assert_eq(non_bmp.to_json(), "{\"emoji\":\"🚀𠮷🔥\"}")
  let ucol = @doclet.new_collection("unicode")
  let _ = ucol.insert_one(non_bmp)
  let urest = @doclet.restore_collection(ucol.snapshot()).unwrap()
  assert_eq(
    urest.find(@doclet.Doc([]))[0].get_field("emoji").unwrap().to_json(),
    "\"🚀𠮷🔥\"",
  )
  // Malformed surrogate pairs rejected
  for
    bad in [
      "\"\\uD83D\"", "\"\\uD83D\\u\"", "\"\\uD83D\\uDE\"", "\"\\uD83D\\uDBFF\"",
      "\"\\uDC00\\uD83D\"",
    ] {
    assert_true(@doclet.parse_json(bad) is None)
  }
  // All 32 ASCII control characters (0x00..0x1F)
  let ctrl_buf = StringBuilder::StringBuilder()
  for code = 0; code < 32; code = code + 1 {
    let ch = code.to_char().unwrap()
    ctrl_buf.write_char(ch)
    let raw = "\"" + ch.to_string() + "\""
    assert_true(@doclet.parse_json(raw) is None)
  }
  let all_ctrl = @doclet.Str(ctrl_buf.to_string())
  let parsed_ctrl = @doclet.parse_json(all_ctrl.to_json()).unwrap()
  assert_true(@doclet.values_equal(all_ctrl, parsed_ctrl))
}

///|
test "stress mql boolean algebra and operator duality laws" {
  let rng = new_rng(0x13579BDFU)
  let scan = @doclet.new_collection("alg_scan")
  let ix = @doclet.new_collection("alg_ix")
  let _ = ix.create_index(["city", "age"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_index(["scores"])
  let _ = ix.create_index(["meta.tier"])
  let _ = ix.create_index(["val"])
  let total = 300
  for i = 0; i < total; i = i + 1 {
    let d = rand_doc(rng)
    let _ = scan.insert_one(d)
    let _ = ix.insert_one(d)
  }
  // Empty logical identities
  let and_empty = @doclet.Doc([("$and", @doclet.Arr([]))])
  let or_empty = @doclet.Doc([("$or", @doclet.Arr([]))])
  let nor_empty = @doclet.Doc([("$nor", @doclet.Arr([]))])
  assert_eq(scan.count_documents(and_empty), total)
  assert_eq(scan.count_documents(or_empty), 0)
  assert_eq(scan.count_documents(nor_empty), total)
  assert_same_results(scan, ix, and_empty)
  assert_same_results(scan, ix, or_empty)
  assert_same_results(scan, ix, nor_empty)
  // Boolean algebra laws across 25 randomized pairs
  for i = 0; i < 25; i = i + 1 {
    let a = rand_leaf_query(rng)
    let b = rand_leaf_query(rng)
    let nor_a = @doclet.Doc([("$nor", @doclet.Arr([a]))])
    let and_ab = @doclet.Doc([("$and", @doclet.Arr([a, b]))])
    let or_ab = @doclet.Doc([("$or", @doclet.Arr([a, b]))])
    let nor_ab = @doclet.Doc([("$nor", @doclet.Arr([a, b]))])
    let and_a = @doclet.Doc([("$and", @doclet.Arr([a]))])
    let or_a = @doclet.Doc([("$or", @doclet.Arr([a]))])
    assert_same_results(scan, ix, a)
    assert_same_results(scan, ix, b)
    assert_same_results(scan, ix, nor_a)
    assert_same_results(scan, ix, and_ab)
    assert_same_results(scan, ix, or_ab)
    assert_same_results(scan, ix, nor_ab)
    let ca = ix.count_documents(a)
    let cb = ix.count_documents(b)
    assert_eq(ca + ix.count_documents(nor_a), total)
    assert_eq(ix.count_documents(or_ab) + ix.count_documents(nor_ab), total)
    assert_eq(ix.count_documents(and_ab) + ix.count_documents(or_ab), ca + cb)
    assert_eq(ix.count_documents(and_a), ca)
    assert_eq(ix.count_documents(or_a), ca)
  }
  // Operator complement laws: eq/ne, in/nin, exists true/false
  let checks : Array[(String, Array[@doclet.Value])] = [
    ("city", [@doclet.Null, @doclet.Str("BJ")]),
    ("age", [@doclet.Null, @doclet.Int(25), @doclet.Str("a")]),
    ("tags", [@doclet.Null, @doclet.Str("a"), @doclet.Arr([])]),
    ("scores", [@doclet.Null, @doclet.Int(10)]),
    ("meta.tier", [@doclet.Null, @doclet.Int(1)]),
    ("val", [@doclet.Null, @doclet.Int(0), @doclet.Bool(true)]),
  ]
  for entry in checks {
    let field = entry.0
    for v in entry.1 {
      let eq_f = @doclet.Doc([(field, v)])
      let ne_f = @doclet.Doc([(field, @doclet.Doc([("$ne", v)]))])
      assert_same_results(scan, ix, eq_f)
      assert_same_results(scan, ix, ne_f)
      assert_eq(ix.count_documents(eq_f) + ix.count_documents(ne_f), total)
    }
    let lists : Array[Array[@doclet.Value]] = [[], [@doclet.Null], entry.1]
    for lst in lists {
      let in_f = @doclet.Doc([(field, @doclet.Doc([("$in", @doclet.Arr(lst))]))])
      let nin_f = @doclet.Doc([
        (field, @doclet.Doc([("$nin", @doclet.Arr(lst))])),
      ])
      assert_same_results(scan, ix, in_f)
      assert_same_results(scan, ix, nin_f)
      assert_eq(ix.count_documents(in_f) + ix.count_documents(nin_f), total)
    }
    let ex_t = @doclet.Doc([
      (field, @doclet.Doc([("$exists", @doclet.Bool(true))])),
    ])
    let ex_f = @doclet.Doc([
      (field, @doclet.Doc([("$exists", @doclet.Bool(false))])),
    ])
    assert_same_results(scan, ix, ex_t)
    assert_same_results(scan, ix, ex_f)
    assert_eq(ix.count_documents(ex_t) + ix.count_documents(ex_f), total)
  }
  // Trichotomy law on clean scalar collection
  let tscan = @doclet.new_collection("tri_scan")
  let tix = @doclet.new_collection("tri_ix")
  let _ = tix.create_index(["age"])
  for i = 0; i < 100; i = i + 1 {
    let d = if i % 10 == 0 {
      @doclet.Doc([("k", @doclet.Int(i))])
    } else if i % 2 == 0 {
      @doclet.Doc([("k", @doclet.Int(i)), ("age", @doclet.Int(i / 2))])
    } else {
      @doclet.Doc([
        ("k", @doclet.Int(i)),
        ("age", @doclet.Double((i / 2).to_double() + 0.5)),
      ])
    }
    let _ = tscan.insert_one(d)
    let _ = tix.insert_one(d)
  }
  let present = tscan.count_documents(
    @doclet.Doc([("age", @doclet.Doc([("$exists", @doclet.Bool(true))]))]),
  )
  for
    x in [
      @doclet.Int(0),
      @doclet.Int(15),
      @doclet.Double(25.0),
      @doclet.Int(50),
      @doclet.Int(999),
    ] {
    let lt_f = @doclet.Doc([("age", @doclet.Doc([("$lt", x)]))])
    let eq_f = @doclet.Doc([("age", x)])
    let gt_f = @doclet.Doc([("age", @doclet.Doc([("$gt", x)]))])
    assert_same_results(tscan, tix, lt_f)
    assert_same_results(tscan, tix, eq_f)
    assert_same_results(tscan, tix, gt_f)
    assert_eq(
      tscan.count_documents(lt_f) +
      tscan.count_documents(eq_f) +
      tscan.count_documents(gt_f),
      present,
    )
    assert_eq(
      tix.count_documents(lt_f) +
      tix.count_documents(eq_f) +
      tix.count_documents(gt_f),
      present,
    )
  }
}

///|
test "stress wal crash recovery at every single prefix step" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let live = @doclet.new_collection("prefix_wal")
  let p1_sigs : Array[Array[String]] = []
  let p1_idxs : Array[Array[String]] = []
  let p1_lens : Array[Int32] = []
  let snap1 = fn() {
    p1_sigs.push(sorted_doc_sigs(live.find(@doclet.Doc([]))))
    p1_idxs.push(live.index_names())
    p1_lens.push(@doclet.WalStorage::read_all(wal, "prefix_wal").length())
  }
  snap1()
  let _ = live.log_create_index(wal, ["city", "age"])
  snap1()
  let _ = live.log_create_index(wal, ["code"], unique=true)
  snap1()
  let _ = live.log_create_index(wal, ["a", "b"])
  snap1()
  let _ = live.log_create_index(wal, ["a_1_b"])
  snap1()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"city\":\"BJ\",\"age\":25,\"code\":\"c1\",\"a\":1,\"b\":2,\"a_1_b\":10,\"tags\":[\"x\"]}",
    ).unwrap(),
  )
  snap1()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"_id\":10,\"city\":\"SH\",\"age\":30,\"code\":\"c2\",\"a\":1,\"b\":2,\"a_1_b\":20,\"tags\":[\"y\"]}",
    ).unwrap(),
  )
  snap1()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":40,\"code\":\"c1\"}").unwrap(),
  ) // rejected duplicate
  snap1()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"city\":\"BJ\",\"age\":35,\"code\":\"c3\",\"tags\":[\"x\",\"z\"]}",
    ).unwrap(),
  )
  snap1()
  let _ = live.log_update_one(
    wal,
    @doclet.parse_json("{\"code\":\"c1\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"_id\":20},\"$inc\":{\"age\":1}}").unwrap(),
  )
  snap1()
  let _ = live.log_update_many(
    wal,
    @doclet.parse_json("{\"city\":\"BJ\"}").unwrap(),
    @doclet.parse_json("{\"$push\":{\"tags\":\"bj\"}}").unwrap(),
  )
  snap1()
  let _ = live.log_delete_one(
    wal,
    @doclet.parse_json("{\"code\":\"c2\"}").unwrap(),
  )
  snap1()
  let _ = live.log_drop_index(wal, "a_1_b_1")
  snap1()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json("{\"city\":\"GZ\",\"age\":22,\"code\":\"c4\"}").unwrap(),
  )
  snap1()
  let p1_records = @doclet.WalStorage::read_all(wal, "prefix_wal")
  for s = 0; s < p1_lens.length(); s = s + 1 {
    let prefix : Array[String] = []
    for k = 0; k < p1_lens[s]; k = k + 1 {
      prefix.push(p1_records[k])
    }
    let rec = @doclet.new_collection("prefix_wal")
    let _ = rec.replay_wal(prefix)
    assert_eq(rec.count(), p1_sigs[s].length())
    assert_eq(rec.index_names(), p1_idxs[s])
    assert_eq(sorted_doc_sigs(rec.find(@doclet.Doc([]))), p1_sigs[s])
  }
  // Checkpoint and test Phase 2 at every single WAL prefix after snapshot
  live.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "prefix_wal").length(), 0)
  let p2_sigs : Array[Array[String]] = []
  let p2_idxs : Array[Array[String]] = []
  let p2_lens : Array[Int32] = []
  let snap2 = fn() {
    p2_sigs.push(sorted_doc_sigs(live.find(@doclet.Doc([]))))
    p2_idxs.push(live.index_names())
    p2_lens.push(@doclet.WalStorage::read_all(wal, "prefix_wal").length())
  }
  snap2()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json("{\"city\":\"SZ\",\"age\":28,\"code\":\"c5\"}").unwrap(),
  )
  snap2()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"_id\":50,\"city\":\"BJ\",\"age\":19,\"code\":\"c6\"}",
    ).unwrap(),
  )
  snap2()
  let _ = live.log_update_one(
    wal,
    @doclet.parse_json("{\"code\":\"c5\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"city\":\"SH\"}}").unwrap(),
  )
  snap2()
  let _ = live.log_update_many(
    wal,
    @doclet.parse_json("{\"city\":\"SH\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"age\":2}}").unwrap(),
  )
  snap2()
  let _ = live.log_delete_one(
    wal,
    @doclet.parse_json("{\"code\":\"c4\"}").unwrap(),
  )
  snap2()
  let _ = live.log_delete_many(
    wal,
    @doclet.parse_json("{\"age\":{\"$lt\":25}}").unwrap(),
  )
  snap2()
  let _ = live.log_drop_index(wal, "a_1_b_1#2")
  snap2()
  let _ = live.log_create_index(wal, ["tags"])
  snap2()
  let _ = live.log_insert_one(
    wal,
    @doclet.parse_json("{\"city\":\"BJ\",\"age\":44,\"code\":\"c7\"}").unwrap(),
  )
  snap2()
  let p2_records = @doclet.WalStorage::read_all(wal, "prefix_wal")
  for s = 0; s < p2_lens.length(); s = s + 1 {
    let prefix : Array[String] = []
    for k = 0; k < p2_lens[s]; k = k + 1 {
      prefix.push(p2_records[k])
    }
    let rec = @doclet.load_from(storage, "prefix_wal").unwrap()
    let _ = rec.replay_wal(prefix)
    assert_eq(rec.count(), p2_sigs[s].length())
    assert_eq(rec.index_names(), p2_idxs[s])
    assert_eq(sorted_doc_sigs(rec.find(@doclet.Doc([]))), p2_sigs[s])
  }
}
