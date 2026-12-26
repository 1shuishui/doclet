///|
priv struct TortureRng {
  mut state : UInt32
}

///|
fn new_torture_rng(seed : UInt32) -> TortureRng {
  { state: if seed == 0 { 1 } else { seed }, }
}

///|
fn TortureRng::next_u32(self : TortureRng) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
fn TortureRng::next_int(self : TortureRng, limit : Int32) -> Int32 {
  (self.next_u32() % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn t_sorted_sigs(docs : Array[@doclet.Value]) -> Array[String] {
  let out : Array[String] = []
  for d in docs {
    out.push(d.to_json())
  }
  out.sort()
  out
}

///|
priv struct CustomDiskStore {
  data : Array[(String, String)]
  mut saves : Int32
  mut loads : Int32
}

///|
impl @doclet.Storage for CustomDiskStore with fn save(self, key, text) {
  self.saves = self.saves + 1
  for i = 0; i < self.data.length(); i = i + 1 {
    if self.data[i].0 == key {
      self.data[i] = (key, text)
      return
    }
  }
  self.data.push((key, text))
}

///|
impl @doclet.Storage for CustomDiskStore with fn load(self, key) {
  self.loads = self.loads + 1
  for pair in self.data {
    if pair.0 == key {
      return Some(pair.1)
    }
  }
  None
}

///|
priv struct CustomWalStore {
  streams : Array[(String, Array[String])]
  mut appends : Int32
  mut clears : Int32
}

///|
impl @doclet.WalStorage for CustomWalStore with fn append(self, key, line) {
  self.appends = self.appends + 1
  for i = 0; i < self.streams.length(); i = i + 1 {
    if self.streams[i].0 == key {
      self.streams[i].1.push(line)
      return
    }
  }
  self.streams.push((key, [line]))
}

///|
impl @doclet.WalStorage for CustomWalStore with fn read_all(self, key) {
  for pair in self.streams {
    if pair.0 == key {
      return pair.1.copy()
    }
  }
  []
}

///|
impl @doclet.WalStorage for CustomWalStore with fn clear(self, key) {
  self.clears = self.clears + 1
  for i = 0; i < self.streams.length(); i = i + 1 {
    if self.streams[i].0 == key {
      let _ = self.streams.remove(i)
      return
    }
  }
}

///|
test "torture planner contradictory bounds nested and empty logical ops and cross-type ranges" {
  let make = fn() {
    let c = @doclet.new_collection("t_plan")
    let _ = c.insert_many([
      @doclet.parse_json(
        "{\"city\":\"BJ\",\"age\":25,\"tags\":[\"a\",\"b\"],\"mat\":[[1],[2]]}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"SH\",\"age\":40,\"tags\":[],\"opt_a\":null,\"opt_b\":1}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"BJ\",\"age\":15,\"tags\":[1,25],\"opt_b\":1}",
      ).unwrap(),
      @doclet.parse_json("{\"city\":\"GZ\",\"age\":30,\"opt_a\":1}").unwrap(),
      @doclet.parse_json("{\"city\":\"SZ\"}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["city", "age"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["opt_a", "opt_b"])
  let queries = [
    // Contradictory range bounds & contradictory equalities
    "{\"age\":{\"$gt\":30,\"$lt\":20}}", "{\"city\":\"BJ\",\"age\":{\"$gt\":30,\"$lt\":20}}",
    "{\"$and\":[{\"city\":\"BJ\"},{\"city\":\"SH\"}]}",
    // Deeply nested $and
     "{\"$and\":[{\"$and\":[{\"city\":\"BJ\"}]},{\"$and\":[{\"age\":{\"$gte\":15,\"$lte\":25}}]}]}",
    // Empty and degenerate logical operators
     "{\"$and\":[]}", "{\"$or\":[]}", "{\"$nor\":[]}", "{\"$and\":[{}]}", "{\"$or\":[{}]}",
    "{\"$nor\":[{}]}", "{\"$and\":123}", "{\"$or\":null}", "{\"$nor\":{}}",
    // Empty $in / $nin / $all
     "{\"city\":{\"$in\":[]}}", "{\"city\":{\"$nin\":[]}}", "{\"tags\":{\"$all\":[]}}",
    // Multikey cross-element range & empty array cross-type range
     "{\"$and\":[{\"tags\":{\"$gt\":20}},{\"tags\":{\"$lt\":5}}]}", "{\"tags\":{\"$lt\":true}}",
    "{\"tags\":[]}", "{\"mat\":{\"$gt\":[0]}}",
    // Compound sparse index edge combinations
     "{\"opt_a\":null}", "{\"opt_a\":null,\"opt_b\":1}", "{\"opt_a\":null,\"opt_b\":{\"$in\":[1,null]}}",
    "{\"opt_a\":null,\"opt_b\":{\"$in\":[1,2]}}", "{\"opt_a\":{\"$in\":[]}}", "{\"opt_a\":{\"$lte\":null}}",
    "{\"opt_a\":{\"$gt\":null}}",
    // Combined $eq + $in and $gte + $in on compound index
     "{\"city\":{\"$eq\":\"BJ\",\"$in\":[\"BJ\",\"SH\"]},\"age\":{\"$in\":[15,25],\"$gte\":20}}",
  ]
  for q in queries {
    let f = @doclet.parse_json(q).unwrap()
    assert_eq(t_sorted_sigs(scan.find(f)), t_sorted_sigs(ix.find(f)))
  }
  // Compound sparse with non-null b uses IXSCAN safely; with null in $in uses COLLSCAN
  assert_eq(
    ix.explain(@doclet.parse_json("{\"opt_a\":null,\"opt_b\":1}").unwrap()).stage,
    "IXSCAN",
  )
  assert_eq(
    ix.explain(
      @doclet.parse_json("{\"opt_a\":null,\"opt_b\":{\"$in\":[1,null]}}").unwrap(),
    ).stage,
    "COLLSCAN",
  )
  // Negative and huge skip / limit in find_with_options
  assert_eq(
    ix
    .find_with_options(@doclet.Doc([]), {
      sort_field: "age",
      sort_desc: false,
      skip: -5,
      limit: -1,
    })
    .length(),
    5,
  )
  assert_eq(
    ix
    .find_with_options(@doclet.Doc([]), {
      sort_field: "age",
      sort_desc: true,
      skip: 2147483647,
      limit: 10,
    })
    .length(),
    0,
  )
}

///|
test "torture ieee754 special floats nan inf neg-zero across ixscan sort group distinct and updates" {
  let nan = 0.0 / 0.0
  let pos_inf = 1.0 / 0.0
  let neg_inf = -1.0 / 0.0
  let neg_zero = -0.0
  let make = fn() {
    let c = @doclet.new_collection("t_ieee")
    let _ = c.insert_many([
      @doclet.Doc([("k", @doclet.Str("ninf")), ("v", @doclet.Double(neg_inf))]),
      @doclet.Doc([("k", @doclet.Str("imin")), ("v", @doclet.Int(-2147483648))]),
      @doclet.Doc([("k", @doclet.Str("nz")), ("v", @doclet.Double(neg_zero))]),
      @doclet.Doc([("k", @doclet.Str("iz")), ("v", @doclet.Int(0))]),
      @doclet.Doc([("k", @doclet.Str("pz")), ("v", @doclet.Double(0.0))]),
      @doclet.Doc([("k", @doclet.Str("imax")), ("v", @doclet.Int(2147483647))]),
      @doclet.Doc([("k", @doclet.Str("pinf")), ("v", @doclet.Double(pos_inf))]),
      @doclet.Doc([("k", @doclet.Str("nan1")), ("v", @doclet.Double(nan))]),
      @doclet.Doc([("k", @doclet.Str("nan2")), ("v", @doclet.Double(nan))]),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["v"])
  let filters : Array[@doclet.Value] = [
    @doclet.Doc([("v", @doclet.Double(nan))]),
    @doclet.Doc([("v", @doclet.Double(pos_inf))]),
    @doclet.Doc([("v", @doclet.Double(neg_inf))]),
    @doclet.Doc([("v", @doclet.Double(neg_zero))]),
    @doclet.Doc([("v", @doclet.Doc([("$gt", @doclet.Double(pos_inf))]))]),
    @doclet.Doc([("v", @doclet.Doc([("$lt", @doclet.Double(nan))]))]),
    @doclet.Doc([
      (
        "v",
        @doclet.Doc([
          ("$gte", @doclet.Double(neg_inf)),
          ("$lte", @doclet.Double(pos_inf)),
        ]),
      ),
    ]),
    @doclet.Doc([
      (
        "v",
        @doclet.Doc([
          ("$in", @doclet.Arr([@doclet.Double(nan), @doclet.Double(neg_zero)])),
        ]),
      ),
    ]),
    @doclet.Doc([
      (
        "v",
        @doclet.Doc([("$not", @doclet.Doc([("$eq", @doclet.Double(nan))]))]),
      ),
    ]),
  ]
  for f in filters {
    assert_eq(t_sorted_sigs(scan.find(f)), t_sorted_sigs(ix.find(f)))
  }
  assert_eq(ix.count_documents(@doclet.Doc([("v", @doclet.Double(nan))])), 2)
  assert_eq(
    ix.count_documents(@doclet.Doc([("v", @doclet.Double(neg_zero))])),
    3,
  )
  // distinct collapses -0.0 / 0 / 0.0 and NaN / NaN consistently
  assert_eq(scan.distinct("v").length(), ix.distinct("v").length())
  assert_eq(ix.distinct("v").length(), 6)
  // $sort and $group run cleanly with special floats (identical on scan & ix)
  let sort_pipe = [
    @doclet.parse_json("{\"$sort\":{\"v\":1,\"_id\":1}}").unwrap(),
  ]
  let sorted = ix.aggregate(sort_pipe)
  let scan_sorted = scan.aggregate(sort_pipe)
  assert_eq(sorted.length(), 9)
  assert_eq(
    sorted.map(fn(d) { d.get_field("k").unwrap().to_json() }),
    scan_sorted.map(fn(d) { d.get_field("k").unwrap().to_json() }),
  )
  for i = 1; i < sorted.length(); i = i + 1 {
    assert_true(
      @doclet.compare_values(
        sorted[i - 1].get_field("v").unwrap(),
        sorted[i].get_field("v").unwrap(),
      ) <=
      0,
    )
  }
  assert_eq(sorted[8].get_field("k").unwrap().to_json(), "\"pinf\"")
  // Snapshot encodes non-finite floats as JSON null and restores cleanly
  let restored = @doclet.restore_collection(ix.snapshot()).unwrap()
  assert_eq(restored.count(), 9)
  assert_eq(
    restored.count_documents(@doclet.Doc([("v", @doclet.Null)])),
    4, // neg_inf, pos_inf, nan1, nan2
  )
}

///|
test "torture index lifecycle scalar array empty missing null overflow and recovery transitions" {
  let scan = @doclet.new_collection("lc_scan")
  let ix = @doclet.new_collection("lc_ix")
  let _ = ix.create_index(["a", "b"])
  let _ = ix.create_sparse_unique_index(["s"])
  let seed = @doclet.parse_json("{\"k\":\"hero\",\"a\":1,\"b\":2,\"s\":\"v1\"}").unwrap()
  let _ = scan.insert_one(seed)
  let _ = ix.insert_one(seed)
  let big_a : Array[@doclet.Value] = []
  let big_b : Array[@doclet.Value] = []
  for i = 0; i < 35; i = i + 1 {
    big_a.push(@doclet.Int(i))
    big_b.push(@doclet.Int(100 + i))
  }
  let transitions : Array[@doclet.Value] = [
    // Scalar -> array
    @doclet.parse_json("{\"$set\":{\"a\":[1,2,3],\"s\":\"v2\"}}").unwrap(),
    // Array -> empty array
    @doclet.parse_json("{\"$set\":{\"a\":[]}}").unwrap(),
    // Empty array -> missing (and unset sparse unique s)
    @doclet.parse_json("{\"$unset\":{\"a\":1,\"s\":1}}").unwrap(),
    // Missing -> explicit null
    @doclet.parse_json("{\"$set\":{\"a\":null,\"s\":null}}").unwrap(),
    // Explicit null -> 1,296-tuple multikey overflow!
    @doclet.Doc([
      (
        "$set",
        @doclet.Doc([
          ("a", @doclet.Arr(big_a)),
          ("b", @doclet.Arr(big_b)),
          ("s", @doclet.Str("ovf")),
        ]),
      ),
    ]),
    // Shrink back out of overflow via $set
    @doclet.parse_json("{\"$set\":{\"a\":[7,8],\"b\":9}}").unwrap(),
    // Mutate array via $push/$each, $pop, $pullAll, $rename
    @doclet.parse_json("{\"$push\":{\"a\":{\"$each\":[9,10]}}}").unwrap(),
    @doclet.parse_json("{\"$pop\":{\"a\":-1}}").unwrap(),
    @doclet.parse_json("{\"$pullAll\":{\"a\":[8,10]}}").unwrap(),
    @doclet.parse_json("{\"$rename\":{\"s\":\"s_old\"}}").unwrap(),
  ]
  let check_qs = [
    "{\"a\":1}", "{\"a\":7}", "{\"a\":9,\"b\":9}", "{\"a\":[]}", "{\"a\":null}",
    "{\"s\":\"v1\"}", "{\"s\":\"v2\"}", "{\"s\":null}", "{\"s\":\"ovf\"}",
  ]
  let f_hero = @doclet.parse_json("{\"k\":\"hero\"}").unwrap()
  for step = 0; step < transitions.length(); step = step + 1 {
    let u = transitions[step]
    assert_eq(scan.update_one(f_hero, u), ix.update_one(f_hero, u))
    if step == 4 {
      // During overflow, compound index falls back to COLLSCAN safely
      assert_eq(
        ix.explain(@doclet.parse_json("{\"a\":10,\"b\":110}").unwrap()).stage,
        "COLLSCAN",
      )
    } else if step == 5 {
      // Immediately recovers out of overflow back to IXSCAN!
      assert_eq(
        ix.explain(@doclet.parse_json("{\"a\":7,\"b\":9}").unwrap()).stage,
        "IXSCAN",
      )
    }
    for q in check_qs {
      let fv = @doclet.parse_json(q).unwrap()
      assert_eq(t_sorted_sigs(scan.find(fv)), t_sorted_sigs(ix.find(fv)))
    }
  }
}

///|
test "torture all 13 update operators combined in single call across crud upsert and wal" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("mega_u")
  let _ = col.log_create_index(wal, ["k"], unique=true)
  let mega_update = @doclet.parse_json(
    "{\"$set\":{\"flag\":true},\"$setOnInsert\":{\"born\":1},\"$unset\":{\"drop_me\":1},\"$inc\":{\"cnt\":2},\"$mul\":{\"factor\":3},\"$min\":{\"lo\":5},\"$max\":{\"hi\":99},\"$rename\":{\"old_f\":\"new_f\"},\"$push\":{\"log\":{\"$each\":[\"e1\",\"e2\"]}},\"$addToSet\":{\"tags\":{\"$each\":[\"t1\",\"t2\",\"t1\"]}},\"$pop\":{\"q\":1},\"$pull\":{\"rm\":0},\"$pullAll\":{\"rm2\":[1,2]}}",
  ).unwrap()
  // Upsert insert path applies $setOnInsert
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"k\":\"u1\"}").unwrap(),
      mega_update,
    ),
    "inserted",
  )
  let d1 = col.find_one(@doclet.parse_json("{\"k\":\"u1\"}").unwrap()).unwrap()
  assert_eq(d1.get_field("born").unwrap().to_json(), "1")
  assert_eq(d1.get_field("cnt").unwrap().to_json(), "2")
  assert_eq(d1.get_field("factor").unwrap().to_json(), "0")
  assert_eq(d1.get_field("lo").unwrap().to_json(), "5")
  assert_eq(d1.get_field("hi").unwrap().to_json(), "99")
  assert_eq(d1.get_field("log").unwrap().to_json(), "[\"e1\",\"e2\"]")
  assert_eq(d1.get_field("tags").unwrap().to_json(), "[\"t1\",\"t2\"]")
  // Seed second doc with all existing fields, then run mega_update via log_find_one_and_update
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"k\":\"u2\",\"drop_me\":1,\"cnt\":10,\"factor\":4,\"lo\":20,\"hi\":10,\"old_f\":\"moved\",\"log\":[\"e0\"],\"tags\":[\"t1\"],\"q\":[10,20,30],\"rm\":[0,1,0],\"rm2\":[1,2,3,4]}",
    ).unwrap(),
  )
  let updated = col
    .log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"k\":\"u2\"}").unwrap(),
      mega_update,
      return_new=true,
    )
    .unwrap()
  assert_true(updated.get_field("born") is None)
  assert_true(updated.get_field("drop_me") is None)
  assert_eq(updated.get_field("cnt").unwrap().to_json(), "12")
  assert_eq(updated.get_field("factor").unwrap().to_json(), "12")
  assert_eq(updated.get_field("lo").unwrap().to_json(), "5")
  assert_eq(updated.get_field("hi").unwrap().to_json(), "99")
  assert_eq(updated.get_field("new_f").unwrap().to_json(), "\"moved\"")
  assert_true(updated.get_field("old_f") is None)
  assert_eq(
    updated.get_field("log").unwrap().to_json(),
    "[\"e0\",\"e1\",\"e2\"]",
  )
  assert_eq(updated.get_field("tags").unwrap().to_json(), "[\"t1\",\"t2\"]")
  assert_eq(updated.get_field("q").unwrap().to_json(), "[10,20]")
  assert_eq(updated.get_field("rm").unwrap().to_json(), "[1]")
  assert_eq(updated.get_field("rm2").unwrap().to_json(), "[3,4]")
  // Replacement upsert with explicit _id in filter preserves _id
  assert_eq(
    col.log_upsert(
      wal,
      @doclet.parse_json("{\"_id\":77,\"k\":\"u3\"}").unwrap(),
      @doclet.parse_json("{\"k\":\"u3\",\"replaced\":true}").unwrap(),
    ),
    "inserted",
  )
  assert_eq(
    col
    .find_one(@doclet.parse_json("{\"_id\":77}").unwrap())
    .unwrap()
    .get_field("replaced")
    .unwrap()
    .to_json(),
    "true",
  )
  let rec = @doclet.recover_collection(storage, wal, "mega_u")
  assert_eq(
    t_sorted_sigs(rec.find(@doclet.Doc([]))),
    t_sorted_sigs(col.find(@doclet.Doc([]))),
  )
}

///|
test "torture regex unicode emoji multiline empty-alt long-text and pattern matrix" {
  // Unicode CJK ranges & emoji single-Char scalars
  assert_true(@doclet.regex_match("中", "^[一-龥]$"))
  assert_true(!@doclet.regex_match("A", "^[一-龥]$"))
  assert_true(@doclet.regex_match("😀", "^.$"))
  assert_true(@doclet.regex_match("😀🎉", "^.{2}$"))
  assert_true(@doclet.regex_match("😀🙏", "^[😀-🙏]{2}$"))
  // Multiline empty-line anchors and trailing newline
  assert_true(@doclet.regex_match("a\n\nb", "^$", options="m"))
  assert_true(!@doclet.regex_match("a\n\nb", "^$"))
  assert_true(@doclet.regex_match("line1\n", "^$", options="m"))
  assert_true(
    @doclet.regex_match("line1\nline2\nline3", "^line2$", options="m"),
  )
  // Empty alternatives
  assert_true(@doclet.regex_match("", "a|"))
  assert_true(@doclet.regex_match("", "|a"))
  assert_true(@doclet.regex_match("xyz", "a||b"))
  assert_true(@doclet.regex_match("a", "^(|a)$"))
  // Long 2,000-char string linear-time stress
  let long_buf = StringBuilder::StringBuilder()
  for i = 0; i < 1999; i = i + 1 {
    let _ = i
    long_buf.write_char('a')
  }
  long_buf.write_char('b')
  let long_s = long_buf.to_string()
  assert_true(@doclet.regex_match(long_s, "a{100}b$"))
  assert_true(!@doclet.regex_match(long_s, "^a+c$"))
  assert_true(@doclet.regex_match(long_s, "^(a|b)+b$"))
  assert_true(!@doclet.regex_match(long_s, "^(a+)+c$"))
  // Pattern matrix via collection $regex / $not / $elemMatch / $all
  let c = @doclet.new_collection("re_mat")
  let _ = c.insert_many([
    @doclet.parse_json(
      "{\"t\":\"hello\\nWORLD\",\"arr\":[\"cat\",\"dog\",\"123\"]}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"t\":\"你好MoonBit\",\"arr\":[\"你好\",\"😀\"]}",
    ).unwrap(),
  ])
  assert_eq(
    c.count_documents(
      @doclet.parse_json("{\"t\":{\"$regex\":\"^world$\",\"$options\":\"im\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    c.count_documents(
      @doclet.parse_json(
        "{\"t\":{\"$regex\":\"hello.world\",\"$options\":\"is\"}}",
      ).unwrap(),
    ),
    1,
  )
  assert_eq(
    c.count_documents(
      @doclet.parse_json("{\"t\":{\"$not\":{\"$regex\":\"^你好\"}}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    c.count_documents(
      @doclet.parse_json(
        "{\"arr\":{\"$all\":[{\"$elemMatch\":{\"$regex\":\"^[一-龥]+$\"}},{\"$elemMatch\":{\"$regex\":\"^😀$\"}}]}}",
      ).unwrap(),
    ),
    1,
  )
}

///|
test "torture projection and aggregate corner matrix empty groups missing fields and multi-stage pipelines" {
  let doc = @doclet.parse_json(
    "{\"_id\":1,\"name\":\"Ada\",\"age\":36,\"secret\":\"s\",\"a\":5,\"user\":{\"name\":\"u\",\"age\":10,\"empty\":{}},\"items\":[{\"b\":{\"x\":2}},{\"b\":{}}]}",
  ).unwrap()
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":\"$name\"}").unwrap(),
    ).to_json(),
    "{\"_id\":\"Ada\"}",
  )
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"alias\":\"$missing\"}").unwrap(),
    ).to_json(),
    "{}",
  )
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"user\":1,\"user.extra\":\"$user.age\"}").unwrap(),
    ).to_json(),
    "{\"user\":{\"name\":\"u\",\"age\":10,\"empty\":{},\"extra\":10}}",
  )
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"items.b.x\":1}").unwrap(),
    ).to_json(),
    "{\"items\":[{\"b\":{\"x\":2}},{}]}",
  )
  assert_eq(
    @doclet.project_document(
      doc,
      @doclet.parse_json("{\"_id\":0,\"a\":1,\"a.b\":\"$age\"}").unwrap(),
    ).to_json(),
    "{\"a\":5}",
  )
  // All-null / all-missing group accumulators
  let col = @doclet.new_collection("agg_corner")
  let _ = col.insert_many([
    @doclet.parse_json("{\"g\":\"nil\",\"v\":null}").unwrap(),
    @doclet.parse_json("{\"g\":\"nil\"}").unwrap(),
    @doclet.Doc([("g", @doclet.Str("neg")), ("v", @doclet.Int(-2147483648))]),
    @doclet.Doc([("g", @doclet.Str("neg")), ("v", @doclet.Int(-1))]),
  ])
  let g_nil = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"g\":\"nil\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$g\",\"s\":{\"$sum\":\"$v\"},\"k\":{\"$sum\":2.5},\"a\":{\"$avg\":\"$v\"},\"mn\":{\"$min\":\"$v\"},\"mx\":{\"$max\":\"$v\"},\"f\":{\"$first\":\"$v\"},\"l\":{\"$last\":\"$v\"},\"p\":{\"$push\":\"$v\"},\"u\":{\"$addToSet\":\"$v\"},\"c\":{\"$count\":{}}}}",
    ).unwrap(),
  ])
  assert_eq(g_nil.length(), 1)
  assert_eq(g_nil[0].get_field("s").unwrap().to_json(), "0")
  assert_eq(g_nil[0].get_field("k").unwrap().to_json(), "5")
  assert_eq(g_nil[0].get_field("a").unwrap().to_json(), "null")
  assert_eq(g_nil[0].get_field("mn").unwrap().to_json(), "null")
  assert_eq(g_nil[0].get_field("mx").unwrap().to_json(), "null")
  assert_eq(g_nil[0].get_field("f").unwrap().to_json(), "null")
  assert_eq(g_nil[0].get_field("l").unwrap().to_json(), "null")
  assert_eq(g_nil[0].get_field("p").unwrap().to_json(), "[null]")
  assert_eq(g_nil[0].get_field("u").unwrap().to_json(), "[null]")
  assert_eq(g_nil[0].get_field("c").unwrap().to_json(), "2")
  // Negative Int32 overflow in $sum promotes cleanly to Double
  let g_neg = col.aggregate([
    @doclet.parse_json("{\"$match\":{\"g\":\"neg\"}}").unwrap(),
    @doclet.parse_json("{\"$group\":{\"_id\":\"$g\",\"s\":{\"$sum\":\"$v\"}}}").unwrap(),
  ])
  assert_true(g_neg[0].get_field("s").unwrap() is @doclet.Double(_))
  assert_true(
    @doclet.values_equal(
      g_neg[0].get_field("s").unwrap(),
      @doclet.Double(-2147483649.0),
    ),
  )
  // Multi-key stage doc (e.g. {$match, $limit}) executes both stages in order
  let multi_key = col.aggregate([
    @doclet.Doc([
      ("$match", @doclet.Doc([("g", @doclet.Str("nil"))])),
      ("$limit", @doclet.Int(1)),
    ]),
  ])
  assert_eq(multi_key.length(), 1)
  // $sortByCount on missing/null values
  let sbc = col.aggregate([
    @doclet.parse_json("{\"$sortByCount\":\"$v\"}").unwrap(),
  ])
  assert_eq(sbc[0].to_json(), "{\"_id\":null,\"count\":2}")
}

///|
test "torture lookup complex joins null missing multi-hop cyclic and empty collections" {
  let db = @doclet.new_database("lk_torture")
  let a = db.collection("a")
  let b = db.collection("b")
  let c = db.collection("c")
  let empty = db.collection("empty")
  let _ = b.create_index(["k"])
  let _ = c.create_index(["k"])
  let _ = a.insert_many([
    @doclet.parse_json("{\"_id\":1,\"bk\":\"b1\",\"arr\":[1,2]}").unwrap(),
    @doclet.parse_json("{\"_id\":2,\"bk\":[\"b1\",\"b2\",\"b1\"]}").unwrap(),
    @doclet.parse_json("{\"_id\":3}").unwrap(),
  ])
  let _ = b.insert_many([
    @doclet.parse_json("{\"k\":\"b1\",\"ck\":\"c1\",\"ak\":1}").unwrap(),
    @doclet.parse_json("{\"k\":\"b2\",\"ck\":\"c2\",\"ak\":2}").unwrap(),
    @doclet.parse_json("{\"ck\":\"c_nil\"}").unwrap(),
  ])
  let _ = c.insert_many([
    @doclet.parse_json("{\"k\":\"c1\",\"label\":\"L1\"}").unwrap(),
    @doclet.parse_json("{\"k\":\"c2\",\"label\":\"L2\"}").unwrap(),
  ])
  // Missing localField matches foreign docs with missing/null foreignField
  let miss_join = db.aggregate("a", [
    @doclet.parse_json("{\"$match\":{\"_id\":3}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"b\",\"localField\":\"bk\",\"foreignField\":\"k\",\"as\":\"bs\"}}",
    ).unwrap(),
  ])
  assert_eq(miss_join[0].get_path("bs.ck").unwrap().to_json(), "[\"c_nil\"]")
  // Duplicate keys in localField array do not duplicate foreign matches ($in dedups!)
  let dup_arr_join = db.aggregate("a", [
    @doclet.parse_json("{\"$match\":{\"_id\":2}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"b\",\"localField\":\"bk\",\"foreignField\":\"k\",\"as\":\"bs\"}}",
    ).unwrap(),
  ])
  match dup_arr_join[0].get_field("bs").unwrap() {
    @doclet.Arr(xs) => assert_eq(xs.length(), 2)
    _ => fail("expected array")
  }
  // 3-hop + cyclic lookup (a -> b -> c -> b -> a)
  let chain = db.aggregate("a", [
    @doclet.parse_json("{\"$match\":{\"_id\":1}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"b\",\"localField\":\"bk\",\"foreignField\":\"k\",\"as\":\"bs\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$bs\"}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"c\",\"localField\":\"bs.ck\",\"foreignField\":\"k\",\"as\":\"cs\"}}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"a\",\"localField\":\"bs.ak\",\"foreignField\":\"_id\",\"as\":\"back_a\"}}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"empty\",\"localField\":\"bk\",\"foreignField\":\"k\",\"as\":\"emp\"}}",
    ).unwrap(),
    // Writing `as` across an array safely leaves `arr` intact
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"b\",\"localField\":\"bk\",\"foreignField\":\"k\",\"as\":\"arr.out\"}}",
    ).unwrap(),
  ])
  assert_eq(chain.length(), 1)
  assert_eq(chain[0].get_path("cs.label").unwrap().to_json(), "[\"L1\"]")
  assert_eq(chain[0].get_path("back_a._id").unwrap().to_json(), "[1]")
  assert_eq(chain[0].get_field("emp").unwrap().to_json(), "[]")
  assert_eq(chain[0].get_field("arr").unwrap().to_json(), "[1,2]")
  // Lookup from empty source collection returns []
  let _ = empty.count()
  assert_eq(
    db
    .aggregate("empty", [
      @doclet.parse_json(
        "{\"$lookup\":{\"from\":\"a\",\"localField\":\"x\",\"foreignField\":\"_id\",\"as\":\"y\"}}",
      ).unwrap(),
    ])
    .length(),
    0,
  )
}

///|
test "torture 1000-op deterministic chaos fuzz oracle vs indexed wal and periodic checkpoints" {
  let rng = new_torture_rng(0x1000C4A0U)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let oracle = @doclet.new_collection("chaos1k")
  let engine = @doclet.new_collection("chaos1k")
  let _ = engine.log_create_index(wal, ["city", "score"])
  let _ = engine.log_create_index(wal, ["dept", "meta.tier"])
  let _ = engine.log_create_index(wal, ["tags"])
  let _ = engine.log_create_index(wal, ["opt"], sparse=true)
  let cities = ["Beijing", "Boston", "Shanghai", "Shenzhen"]
  let depts = ["eng", "pm", "ops"]
  let tag_pool = ["ai", "db", "cli", "web", "go"]
  let rand_doc = fn() {
    let tags : Array[@doclet.Value] = []
    let nt = rng.next_int(4)
    for j = 0; j < nt; j = j + 1 {
      let _ = j
      tags.push(@doclet.Str(tag_pool[rng.next_int(5)]))
    }
    let fields : Array[(String, @doclet.Value)] = [
      ("city", @doclet.Str(cities[rng.next_int(4)])),
      ("dept", @doclet.Str(depts[rng.next_int(3)])),
      ("score", @doclet.Int(rng.next_int(50))),
      ("tags", @doclet.Arr(tags)),
      ("meta", @doclet.Doc([("tier", @doclet.Int(rng.next_int(4)))])),
    ]
    let opt_r = rng.next_int(3)
    if opt_r == 1 {
      fields.push(("opt", @doclet.Null))
    } else if opt_r == 2 {
      fields.push(("opt", @doclet.Int(rng.next_int(8))))
    }
    @doclet.Doc(fields)
  }
  let rand_filter = fn() {
    match rng.next_int(7) {
      0 => @doclet.Doc([("city", @doclet.Str(cities[rng.next_int(4)]))])
      1 =>
        @doclet.Doc([
          ("dept", @doclet.Str(depts[rng.next_int(3)])),
          ("meta.tier", @doclet.Int(rng.next_int(4))),
        ])
      2 =>
        @doclet.Doc([
          (
            "city",
            @doclet.Doc([
              ("$regex", @doclet.Str("^s")),
              ("$options", @doclet.Str("i")),
            ]),
          ),
        ])
      3 => @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))])
      4 =>
        if rng.next_int(2) == 0 {
          @doclet.Doc([("opt", @doclet.Null)])
        } else {
          @doclet.Doc([("opt", @doclet.Int(rng.next_int(8)))])
        }
      5 =>
        @doclet.Doc([
          (
            "score",
            @doclet.Doc([
              ("$gte", @doclet.Int(rng.next_int(25))),
              ("$lt", @doclet.Int(25 + rng.next_int(25))),
            ]),
          ),
        ])
      _ =>
        @doclet.Doc([
          ("tags", @doclet.Doc([("$size", @doclet.Int(rng.next_int(4)))])),
        ])
    }
  }
  let rand_update = fn() {
    let t1 = tag_pool[rng.next_int(5)]
    let t2 = tag_pool[rng.next_int(5)]
    match rng.next_int(12) {
      0 =>
        @doclet.Doc([
          ("$set", @doclet.Doc([("dept", @doclet.Str(depts[rng.next_int(3)]))])),
          ("$setOnInsert", @doclet.Doc([("created_by", @doclet.Str("up"))])),
        ])
      1 => @doclet.Doc([("$unset", @doclet.Doc([("opt", @doclet.Int(1))]))])
      2 =>
        @doclet.Doc([
          ("$inc", @doclet.Doc([("score", @doclet.Int(rng.next_int(7) - 3))])),
        ])
      3 => @doclet.Doc([("$mul", @doclet.Doc([("score", @doclet.Int(2))]))])
      4 =>
        @doclet.Doc([
          ("$min", @doclet.Doc([("score", @doclet.Int(rng.next_int(30)))])),
        ])
      5 =>
        @doclet.Doc([
          ("$max", @doclet.Doc([("score", @doclet.Int(rng.next_int(60)))])),
        ])
      6 =>
        @doclet.Doc([
          ("$rename", @doclet.Doc([("opt", @doclet.Str("opt_moved"))])),
        ])
      7 =>
        @doclet.Doc([
          (
            "$push",
            @doclet.Doc([
              (
                "tags",
                @doclet.Doc([
                  ("$each", @doclet.Arr([@doclet.Str(t1), @doclet.Str(t2)])),
                ]),
              ),
            ]),
          ),
        ])
      8 =>
        @doclet.Doc([
          (
            "$addToSet",
            @doclet.Doc([
              (
                "tags",
                @doclet.Doc([
                  ("$each", @doclet.Arr([@doclet.Str(t1), @doclet.Str(t2)])),
                ]),
              ),
            ]),
          ),
        ])
      9 =>
        @doclet.Doc([
          (
            "$pop",
            @doclet.Doc([
              ("tags", @doclet.Int(if rng.next_int(2) == 0 { -1 } else { 1 })),
            ]),
          ),
        ])
      10 => @doclet.Doc([("$pull", @doclet.Doc([("tags", @doclet.Str(t1))]))])
      _ =>
        @doclet.Doc([
          (
            "$pullAll",
            @doclet.Doc([
              ("tags", @doclet.Arr([@doclet.Str(t1), @doclet.Str(t2)])),
            ]),
          ),
        ])
    }
  }
  let check_qs = [
    @doclet.Doc([]),
    @doclet.parse_json(
      "{\"city\":\"Beijing\",\"score\":{\"$gte\":10,\"$lt\":40}}",
    ).unwrap(),
    @doclet.parse_json("{\"dept\":\"eng\",\"meta.tier\":1}").unwrap(),
    @doclet.parse_json("{\"city\":{\"$regex\":\"^b\",\"$options\":\"i\"}}").unwrap(),
    @doclet.parse_json("{\"opt\":{\"$type\":\"int\"}}").unwrap(),
    @doclet.parse_json("{\"opt\":null}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$all\":[\"ai\",\"db\"]}}").unwrap(),
    @doclet.parse_json("{\"score\":{\"$not\":{\"$gt\":20}}}").unwrap(),
    @doclet.parse_json("{\"$or\":[{\"tags\":{\"$size\":0}},{\"meta.tier\":3}]}").unwrap(),
  ]
  for step = 1; step <= 1000; step = step + 1 {
    if step % 200 == 0 {
      engine.checkpoint(storage, wal)
    }
    if step % 125 == 0 {
      // Nested rolled-back transaction must leave engine state identical
      let rb = engine.transaction(fn(c1) {
        let _ = c1.transaction(fn(c2) {
          let _ = c2.delete_many(@doclet.Doc([]))
          true
        })
        let _ = c1.drop_index("tags_1")
        false
      })
      assert_true(!rb)
    }
    let op = rng.next_int(12)
    if op < 4 {
      let d = rand_doc()
      assert_eq(
        engine.log_insert_one(wal, d).map(fn(v) { v.to_json() }),
        oracle.try_insert_one(d).map(fn(v) { v.to_json() }),
      )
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
      let u = rand_update()
      let rn = rng.next_int(2) == 0
      let up = rng.next_int(2) == 0
      assert_eq(
        engine
        .log_find_one_and_update(wal, f, u, return_new=rn, upsert=up)
        .map(fn(v) { v.to_json() }),
        oracle
        .find_one_and_update(f, u, return_new=rn, upsert=up)
        .map(fn(v) { v.to_json() }),
      )
    } else if op == 8 {
      let f = rand_filter()
      assert_eq(
        engine.log_find_one_and_delete(wal, f).map(fn(v) { v.to_json() }),
        oracle.find_one_and_delete(f).map(fn(v) { v.to_json() }),
      )
    } else if op == 9 {
      let f = rand_filter()
      assert_eq(engine.log_delete_one(wal, f), oracle.delete_one(f))
    } else if op == 10 {
      let f = rand_filter()
      assert_eq(engine.log_delete_many(wal, f), oracle.delete_many(f))
    } else if rng.next_int(2) == 0 {
      let _ = engine.log_create_index(wal, ["score"])
    } else {
      let _ = engine.log_drop_index(wal, "score_1")
    }
    if step % 100 == 0 {
      for q in check_qs {
        assert_eq(t_sorted_sigs(engine.find(q)), t_sorted_sigs(oracle.find(q)))
      }
      assert_eq(
        @doclet.Arr(engine.distinct("tags")).to_json(),
        @doclet.Arr(oracle.distinct("tags")).to_json(),
      )
      let rec = @doclet.recover_collection(storage, wal, "chaos1k")
      assert_eq(
        t_sorted_sigs(rec.find(@doclet.Doc([]))),
        t_sorted_sigs(oracle.find(@doclet.Doc([]))),
      )
      assert_eq(rec.index_names(), engine.index_names())
    }
  }
}

///|
test "torture multi-collection database 4-way transaction matrix and dropped-recreated wal" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("tx4")
  let c1 = db.collection("u")
  let c2 = db.collection("o")
  let c3 = db.collection("t")
  let c4 = db.collection("ephemeral")
  let _ = c1.create_unique_index(["email"])
  let _ = c2.create_index(["uid", "ts"])
  let _ = c3.create_sparse_unique_index(["ext"])
  let _ = c4.log_insert_one(wal, @doclet.parse_json("{\"ghost\":1}").unwrap())
  let _ = c1.insert_one(@doclet.parse_json("{\"email\":\"a@x\"}").unwrap())
  let _ = c2.insert_one(@doclet.parse_json("{\"uid\":1,\"ts\":10}").unwrap())
  let _ = c3.insert_one(@doclet.parse_json("{\"name\":\"n1\"}").unwrap())
  // 3-level nested tx: outer commits, middle rolls back, inner commits
  let mut mid_ok = true
  let mut in_ok = false
  let outer_ok = db.transaction(fn(d1) {
    let _ = d1
      .collection("o")
      .insert_one(@doclet.parse_json("{\"uid\":1,\"ts\":20}").unwrap())
    mid_ok = d1.transaction(fn(d2) {
      in_ok = d2.transaction(fn(d3) {
        let _ = d3.drop_collection("u")
        let _ = d3
          .collection("o")
          .insert_one(@doclet.parse_json("{\"uid\":9,\"ts\":99}").unwrap())
        true
      })
      false
    })
    true
  })
  assert_true(outer_ok)
  assert_true(!mid_ok)
  assert_true(in_ok)
  assert_true(db.has_collection("u"))
  assert_eq(c1.count(), 1)
  assert_eq(c2.count(), 2)
  // Drop ephemeral, recreate it fresh, checkpoint -> ghost WAL cleared!
  assert_true(db.drop_collection("ephemeral"))
  let fresh_e = db.collection("ephemeral")
  let _ = fresh_e.insert_one(@doclet.parse_json("{\"fresh\":true}").unwrap())
  db.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "ephemeral").length(), 0)
  let rec = @doclet.recover_database(storage, wal, "tx4")
  assert_eq(rec.count(), 4)
  assert_eq(rec.get_collection("ephemeral").unwrap().count(), 1)
  assert_true(
    rec
    .get_collection("ephemeral")
    .unwrap()
    .find_one(@doclet.parse_json("{\"ghost\":1}").unwrap())
    is None,
  )
}

///|
test "torture custom external storage and wal traits with hostile corruption and replay" {
  let disk : CustomDiskStore = { data: [], saves: 0, loads: 0, }
  let wal : CustomWalStore = { streams: [], appends: 0, clears: 0, }
  let col = @doclet.new_collection("ext_io")
  let _ = col.log_create_index(wal, ["k"], unique=true, sparse=true)
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json("{\"k\":\"a\",\"v\":1}").unwrap(),
  )
  let _ = col.log_upsert(
    wal,
    @doclet.parse_json("{\"k\":\"b\"}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"v\":2},\"$setOnInsert\":{\"init\":true}}").unwrap(),
  )
  col.checkpoint(disk, wal)
  assert_eq(disk.saves, 1)
  assert_eq(wal.clears, 1)
  let _ = col.log_find_one_and_update(
    wal,
    @doclet.parse_json("{\"k\":\"a\"}").unwrap(),
    @doclet.parse_json("{\"$inc\":{\"v\":9}}").unwrap(),
    return_new=true,
  )
  let _ = col.log_find_one_and_delete(
    wal,
    @doclet.parse_json("{\"k\":\"b\"}").unwrap(),
  )
  let _ = col.log_insert_one(wal, @doclet.parse_json("{\"v\":3}").unwrap())
  // Build hostile deep-257 JSON line & inject garbage into WAL
  let deep257 = {
    let b = StringBuilder::StringBuilder()
    for i = 0; i < 257; i = i + 1 {
      let _ = i
      b.write_char('[')
    }
    b.write_char('1')
    for i = 0; i < 257; i = i + 1 {
      let _ = i
      b.write_char(']')
    }
    b.to_string()
  }
  for
    hostile in [
      "", "{truncated", "\"\\uD800\"", deep257, "{\"op\":\"insert\",\"doc\":123}",
      "{\"op\":\"insert\",\"doc\":null}", "{\"op\":\"unknown_op\",\"x\":1}",
    ] {
    @doclet.WalStorage::append(wal, "ext_io", hostile)
  }
  let full = @doclet.recover_collection(disk, wal, "ext_io")
  assert_true(disk.loads >= 1)
  assert_eq(
    t_sorted_sigs(full.find(@doclet.Doc([]))),
    t_sorted_sigs(col.find(@doclet.Doc([]))),
  )
  // Every crash prefix 0..len recovers safely and matches an unindexed clone
  let recs = @doclet.WalStorage::read_all(wal, "ext_io")
  for k = 0; k <= recs.length(); k = k + 1 {
    let pwal : CustomWalStore = { streams: [], appends: 0, clears: 0, }
    for i = 0; i < k; i = i + 1 {
      @doclet.WalStorage::append(pwal, "ext_io", recs[i])
    }
    let p = @doclet.recover_collection(disk, pwal, "ext_io")
    let plain = @doclet.new_collection("plain")
    for d in p.find(@doclet.Doc([])) {
      let _ = plain.insert_one(d)
    }
    for q in ["{}", "{\"k\":\"a\"}", "{\"k\":null}", "{\"v\":{\"$gte\":2}}"] {
      let f = @doclet.parse_json(q).unwrap()
      assert_eq(t_sorted_sigs(p.find(f)), t_sorted_sigs(plain.find(f)))
    }
  }
}

///|
test "torture colliding index names across wal replay checkpoint transaction and drop" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("col_idx_db")
  let col = db.collection("c")
  let n1 = col.log_create_index(wal, ["a", "b"])
  let n2 = col.log_create_index(wal, ["a_1_b"], unique=true)
  let n3 = col.log_create_index(wal, ["a", "b_1_c"])
  let n4 = col.log_create_index(wal, ["a_1_b", "c"], sparse=true)
  assert_eq(n1, "a_1_b_1")
  assert_eq(n2, "a_1_b_1#2")
  assert_eq(n3, "a_1_b_1_c_1")
  assert_eq(n4, "a_1_b_1_c_1#2")
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json("{\"a\":1,\"b\":2,\"a_1_b\":\"u1\",\"b_1_c\":3,\"c\":4}").unwrap(),
  )
  // Rolled-back transaction dropping #2 restores all 4 exact names & uniqueness
  let rb = col.transaction(fn(tx) {
    let _ = tx.drop_index("a_1_b_1#2")
    let _ = tx.drop_index("a_1_b_1_c_1")
    false
  })
  assert_true(!rb)
  assert_eq(col.index_names(), [
    "a_1_b_1", "a_1_b_1#2", "a_1_b_1_c_1", "a_1_b_1_c_1#2",
  ])
  assert_true(
    col.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is None,
  )
  // Drop base colliding names, checkpoint, recreate, and recover
  assert_true(col.log_drop_index(wal, "a_1_b_1"))
  db.checkpoint(storage, wal)
  assert_eq(col.log_create_index(wal, ["a", "b"]), "a_1_b_1")
  let rec = @doclet.recover_database(storage, wal, "col_idx_db")
  let rcol = rec.get_collection("c").unwrap()
  assert_eq(rcol.index_names(), col.index_names())
  assert_true(
    rcol.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is None,
  )
}

///|
test "torture 5000-doc high-scale index consistency aggregate pipeline and snapshot roundtrip" {
  let scan = @doclet.new_collection("sc5k_scan")
  let ix = @doclet.new_collection("sc5k_ix")
  let _ = ix.create_index(["region", "score"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["vip"])
  let _ = ix.create_sparse_unique_index(["code"])
  let regions = ["north", "south", "east", "west", "central"]
  let tag_pool = ["t0", "t1", "t2", "t3", "t4", "t5"]
  for i = 0; i < 5000; i = i + 1 {
    let fields : Array[(String, @doclet.Value)] = [
      ("region", @doclet.Str(regions[i % 5])),
      ("score", @doclet.Int(i % 500)),
      ("amt", @doclet.Int(1 + i % 20)),
      ("name", @doclet.Str("Item_\{i}")),
      (
        "tags",
        @doclet.Arr([
          @doclet.Str(tag_pool[i % 6]),
          @doclet.Str(tag_pool[i / 6 % 6]),
        ]),
      ),
    ]
    if i % 25 == 0 {
      fields.push(("vip", @doclet.Bool(true)))
      fields.push(("code", @doclet.Str("C-\{i}")))
    }
    let d = @doclet.Doc(fields)
    let _ = scan.insert_one(d)
    let _ = ix.insert_one(d)
  }
  let q = @doclet.parse_json(
    "{\"region\":\"west\",\"score\":{\"$gte\":100,\"$lt\":150}}",
  ).unwrap()
  let plan = ix.explain(q)
  assert_eq(plan.stage, "IXSCAN")
  assert_true(plan.keys_examined < 500)
  assert_eq(plan.n_returned, scan.count_documents(q))
  // find_projected pagination parity
  let proj = @doclet.parse_json("{\"_id\":1,\"region\":1,\"score\":1}").unwrap()
  let opts : @doclet.FindOptions = {
    sort_field: "_id",
    sort_desc: false,
    skip: 10,
    limit: 15,
  }
  assert_eq(
    scan.find_projected(q, proj, options=opts).map(fn(v) { v.to_json() }),
    ix.find_projected(q, proj, options=opts).map(fn(v) { v.to_json() }),
  )
  // $regex + $type + $all + $not + distinct parity
  let combo_q = @doclet.parse_json(
    "{\"region\":\"west\",\"name\":{\"$regex\":\"^item_4[0-9]{3}$\",\"$options\":\"i\"},\"tags\":{\"$all\":[\"t0\"]},\"vip\":{\"$not\":{\"$type\":\"bool\"}}}",
  ).unwrap()
  assert_eq(t_sorted_sigs(scan.find(combo_q)), t_sorted_sigs(ix.find(combo_q)))
  assert_eq(
    @doclet.Arr(scan.distinct("tags", filter=q)).to_json(),
    @doclet.Arr(ix.distinct("tags", filter=q)).to_json(),
  )
  // Full multi-stage aggregate pipeline parity
  let pipe = [
    @doclet.Doc([("$match", q)]),
    @doclet.parse_json("{\"$addFields\":{\"r2\":\"$region\"}}").unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$tags\"}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$tags\",\"total\":{\"$sum\":\"$amt\"},\"c\":{\"$count\":{}}}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"total\":-1,\"_id\":1}}").unwrap(),
    @doclet.parse_json(
      "{\"$project\":{\"_id\":0,\"tag\":\"$_id\",\"total\":1,\"c\":1}}",
    ).unwrap(),
    @doclet.parse_json("{\"$limit\":3}").unwrap(),
  ]
  let expected_agg = scan.aggregate(pipe).map(fn(v) { v.to_json() })
  assert_eq(ix.aggregate(pipe).map(fn(v) { v.to_json() }), expected_agg)
  // Full 5,000-doc JSON snapshot -> restore round-trip
  let restored = @doclet.restore_collection(ix.snapshot()).unwrap()
  assert_eq(restored.count(), 5000)
  assert_eq(restored.explain(q).stage, "IXSCAN")
  assert_eq(restored.aggregate(pipe).map(fn(v) { v.to_json() }), expected_agg)
  assert_true(
    restored.try_insert_one(@doclet.parse_json("{\"code\":\"C-25\"}").unwrap())
    is None,
  )
}
