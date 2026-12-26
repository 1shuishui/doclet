///|
priv struct ExtRng {
  mut state : UInt32
}

///|
fn new_ext_rng(seed : UInt32) -> ExtRng {
  { state: if seed == 0 { 1 } else { seed }, }
}

///|
fn ExtRng::next_u32(self : ExtRng) -> UInt32 {
  let mut x = self.state
  x = x ^ (x << 13)
  x = x ^ (x >> 17)
  x = x ^ (x << 5)
  self.state = x
  x
}

///|
fn ExtRng::next_int(self : ExtRng, limit : Int32) -> Int32 {
  (self.next_u32() % limit.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn ext_sorted_sigs(docs : Array[@doclet.Value]) -> Array[String] {
  let out : Array[String] = []
  for d in docs {
    out.push(d.to_json())
  }
  out.sort()
  out
}

///|
test "regex engine features flags anchors classes quantifiers and redos immunity" {
  // Basic substring, anchors, alternation, grouping, non-capturing group
  assert_true(@doclet.regex_match("hello world", "world"))
  assert_true(!@doclet.regex_match("hello world", "^world"))
  assert_true(@doclet.regex_match("hello world", "^hello"))
  assert_true(@doclet.regex_match("hello world", "world$"))
  assert_true(!@doclet.regex_match("hello world", "^hello$"))
  assert_true(@doclet.regex_match("cat", "(?:c|b)at"))
  assert_true(@doclet.regex_match("bat", "(c|b)at"))
  assert_true(!@doclet.regex_match("rat", "(c|b)at"))
  // Flags: i (ASCII icase), m (multiline anchors), s (dotall)
  assert_true(@doclet.regex_match("Hello MoonBit", "moonbit", options="i"))
  assert_true(!@doclet.regex_match("Hello MoonBit", "moonbit"))
  assert_true(@doclet.regex_match("Alpha", "^[a-z]+$", options="i"))
  assert_true(!@doclet.regex_match("a\nb", "^b"))
  assert_true(@doclet.regex_match("a\nb", "^b", options="m"))
  assert_true(@doclet.regex_match("a\nb", "a$", options="m"))
  assert_true(!@doclet.regex_match("a\nb", "a.b"))
  assert_true(@doclet.regex_match("a\nb", "a.b", options="s"))
  // Classes, ranges, leading ']', escapes, literal '{'
  assert_true(@doclet.regex_match("user_42", "^\\w+$"))
  assert_true(!@doclet.regex_match("user-42", "^\\w+$"))
  assert_true(@doclet.regex_match("a\t b", "\\s+"))
  assert_true(@doclet.regex_match("xyz", "[^0-9]+"))
  assert_true(!@doclet.regex_match("123", "[^0-9]+"))
  assert_true(@doclet.regex_match("]", "[]a]"))
  assert_true(@doclet.regex_match("-", "[a\\-z]"))
  assert_true(@doclet.regex_match("a{abc}", "a\\{abc\\}"))
  assert_true(@doclet.regex_match("a{abc}", "a{abc}"))
  // Quantifiers including {m}, {m,}, {m,n}, lazy suffixes
  assert_true(@doclet.regex_match("aaa", "^a{3}$"))
  assert_true(!@doclet.regex_match("aa", "^a{3}$"))
  assert_true(@doclet.regex_match("aaaa", "^a{2,}$"))
  assert_true(!@doclet.regex_match("a", "^a{2,}$"))
  assert_true(@doclet.regex_match("aa", "^a{1,3}$"))
  assert_true(!@doclet.regex_match("aaaa", "^a{1,3}$"))
  assert_true(@doclet.regex_match("abbb", "ab+?"))
  assert_true(@doclet.regex_match("ab", "ab*?b"))
  assert_true(@doclet.regex_match("a", "ab??"))
  assert_true(@doclet.regex_match("b", "^a{0}b$"))
  // Invalid patterns safely return false
  for
    bad in [
      "[unclosed", "(unclosed", "a)", "*abc", "a**", "a{5,2}", "a{999}", "trail\\",
      "[z-a]", "a*??",
    ] {
    assert_true(!@doclet.regex_match("abc", bad))
  }
  // Classic ReDoS patterns finish immediately in linear time
  let evil = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa!"
  assert_true(!@doclet.regex_match(evil, "(a+)+$"))
  assert_true(!@doclet.regex_match(evil, "(a|aa)+$"))
  assert_true(@doclet.regex_match(evil, "(a*)*!"))
  assert_true(!@doclet.regex_match("aaaa", "(a*)*b"))
}

///|
test "query operators regex type all and not with index parity" {
  let make = fn() {
    let c = @doclet.new_collection("q_ext")
    let _ = c.insert_many([
      @doclet.parse_json(
        "{\"city\":\"Beijing\",\"score\":10,\"tags\":[\"ai\",\"db\",\"wasm\"],\"val\":42}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"Shanghai\",\"score\":25,\"tags\":[\"db\",\"web\"],\"val\":3.5}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"boston\",\"score\":40,\"tags\":[\"ai\",\"cli\"],\"val\":\"hello\"}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"Shenzhen\",\"score\":5,\"tags\":[],\"val\":true}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"Berlin\",\"score\":15,\"tags\":[\"doc-1\",\"db\"],\"val\":null}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"city\":\"Tokyo\",\"score\":30,\"tags\":[{\"k\":\"v\",\"n\":2},{\"k\":\"w\",\"n\":5}]}",
      ).unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_index(["city", "score"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["val"])
  let cases = [
    ("{\"city\":{\"$regex\":\"^b\",\"$options\":\"i\"}}", 3),
    ("{\"city\":{\"$regex\":\"^B\"}}", 2),
    ("{\"tags\":{\"$regex\":\"^doc-\\\\d+$\"}}", 1),
    ("{\"city\":{\"$options\":\"i\"}}", 0),
    ("{\"val\":{\"$type\":\"int\"}}", 1),
    ("{\"val\":{\"$type\":\"double\"}}", 1),
    ("{\"val\":{\"$type\":\"number\"}}", 2),
    ("{\"val\":{\"$type\":[\"string\",\"bool\"]}}", 2),
    ("{\"val\":{\"$type\":\"null\"}}", 1),
    ("{\"tags\":{\"$type\":\"array\"}}", 6),
    ("{\"tags\":{\"$type\":\"object\"}}", 1),
    ("{\"tags\":{\"$all\":[\"db\",\"ai\"]}}", 1),
    ("{\"tags\":{\"$all\":[\"db\"]}}", 3),
    ("{\"tags\":{\"$all\":[]}}", 0),
    (
      "{\"tags\":{\"$all\":[{\"$elemMatch\":{\"k\":\"v\"}},{\"$elemMatch\":{\"n\":{\"$gt\":4}}}]}}",
      1,
    ),
    ("{\"score\":{\"$not\":{\"$gt\":20}}}", 3),
    ("{\"city\":{\"$not\":{\"$regex\":\"^b\",\"$options\":\"i\"}}}", 3),
    ("{\"val\":{\"$not\":{\"$exists\":true}}}", 1),
  ]
  for pair in cases {
    let f = @doclet.parse_json(pair.0).unwrap()
    assert_eq(scan.count_documents(f), pair.1)
    assert_eq(ix.count_documents(f), pair.1)
    assert_eq(ext_sorted_sigs(scan.find(f)), ext_sorted_sigs(ix.find(f)))
  }
}

///|
test "update operators rename min max mul pop push-each addToSet-each pullAll setOnInsert" {
  // $mul: missing -> 0/0.0, Int->Int, overflow->Double, Double mix, non-numeric no-op
  let m0 = @doclet.parse_json("{\"a\":6,\"big\":100000,\"s\":\"hi\"}").unwrap()
  let m1 = @doclet.apply_update(
    m0,
    @doclet.parse_json(
      "{\"$mul\":{\"a\":7,\"big\":100000,\"mi\":3,\"md\":1.5,\"s\":2}}",
    ).unwrap(),
  )
  assert_eq(m1.get_field("a").unwrap().to_json(), "42")
  assert_true(m1.get_field("big").unwrap() is @doclet.Double(_))
  assert_eq(m1.get_field("mi").unwrap().to_json(), "0")
  assert_eq(m1.get_field("md").unwrap().to_json(), "0")
  assert_eq(m1.get_field("s").unwrap().to_json(), "\"hi\"")
  // $min / $max
  let mm0 = @doclet.parse_json("{\"lo\":10,\"hi\":10,\"name\":\"b\"}").unwrap()
  let mm1 = @doclet.apply_update(
    mm0,
    @doclet.parse_json(
      "{\"$min\":{\"lo\":15,\"fresh_lo\":5,\"name\":\"a\"},\"$max\":{\"hi\":20,\"lo_noop\":1}}",
    ).unwrap(),
  )
  assert_eq(mm1.get_field("lo").unwrap().to_json(), "10")
  assert_eq(mm1.get_field("fresh_lo").unwrap().to_json(), "5")
  assert_eq(mm1.get_field("name").unwrap().to_json(), "\"a\"")
  assert_eq(mm1.get_field("hi").unwrap().to_json(), "20")
  assert_eq(mm1.get_field("lo_noop").unwrap().to_json(), "1")
  // $rename (nested, missing, same name, array guard)
  let r0 = @doclet.parse_json(
    "{\"a\":1,\"meta\":{\"old\":2},\"arr\":[{\"x\":1}]}",
  ).unwrap()
  let r1 = @doclet.apply_update(
    r0,
    @doclet.parse_json(
      "{\"$rename\":{\"a\":\"b\",\"meta.old\":\"meta.new\",\"missing\":\"z\",\"b\":\"b\",\"arr.x\":\"y\"}}",
    ).unwrap(),
  )
  assert_true(r1.get_field("a") is None)
  assert_eq(r1.get_field("b").unwrap().to_json(), "1")
  assert_true(r1.get_path("meta.old") is None)
  assert_eq(r1.get_path("meta.new").unwrap().to_json(), "2")
  assert_true(r1.get_field("z") is None)
  assert_eq(r1.get_field("arr").unwrap().to_json(), "[{\"x\":1}]")
  // $pop (-1 first, 1 last, 0/empty no-op)
  let p0 = @doclet.parse_json("{\"q\":[10,20,30],\"e\":[]}").unwrap()
  let p1 = @doclet.apply_update(
    p0,
    @doclet.parse_json("{\"$pop\":{\"q\":-1,\"e\":1}}").unwrap(),
  )
  assert_eq(p1.get_field("q").unwrap().to_json(), "[20,30]")
  let p2 = @doclet.apply_update(
    p1,
    @doclet.parse_json("{\"$pop\":{\"q\":1}}").unwrap(),
  )
  assert_eq(p2.get_field("q").unwrap().to_json(), "[20]")
  let p3 = @doclet.apply_update(
    p2,
    @doclet.parse_json("{\"$pop\":{\"q\":0}}").unwrap(),
  )
  assert_eq(p3.get_field("q").unwrap().to_json(), "[20]")
  // $push/$each, $addToSet/$each, $pullAll
  let a0 = @doclet.Doc([])
  let a1 = @doclet.apply_update(
    a0,
    @doclet.parse_json(
      "{\"$push\":{\"xs\":{\"$each\":[1,2,3]}},\"$addToSet\":{\"tags\":{\"$each\":[\"a\",\"b\",\"a\",1,1.0]}}}",
    ).unwrap(),
  )
  assert_eq(a1.get_field("xs").unwrap().to_json(), "[1,2,3]")
  assert_eq(a1.get_field("tags").unwrap().to_json(), "[\"a\",\"b\",1]")
  let a2 = @doclet.apply_update(
    a1,
    @doclet.parse_json(
      "{\"$addToSet\":{\"tags\":{\"$each\":[\"b\",\"c\"]}},\"$pullAll\":{\"xs\":[1,3]}}",
    ).unwrap(),
  )
  assert_eq(a2.get_field("tags").unwrap().to_json(), "[\"a\",\"b\",1,\"c\"]")
  assert_eq(a2.get_field("xs").unwrap().to_json(), "[2]")
  // $setOnInsert is ignored by apply_update, applied on upsert insert only
  assert_eq(
    @doclet.apply_update(
      @doclet.Doc([("k", @doclet.Int(1))]),
      @doclet.parse_json("{\"$setOnInsert\":{\"created\":100}}").unwrap(),
    ).to_json(),
    "{\"k\":1}",
  )
  let c = @doclet.new_collection("soi")
  assert_eq(
    c.upsert(
      @doclet.parse_json("{\"k\":\"u1\"}").unwrap(),
      @doclet.parse_json(
        "{\"$set\":{\"hits\":1},\"$setOnInsert\":{\"created\":100}}",
      ).unwrap(),
    ),
    "inserted",
  )
  assert_eq(
    c.upsert(
      @doclet.parse_json("{\"k\":\"u1\"}").unwrap(),
      @doclet.parse_json(
        "{\"$set\":{\"hits\":2},\"$setOnInsert\":{\"created\":999}}",
      ).unwrap(),
    ),
    "updated",
  )
  let u1 = c.find_one(@doclet.parse_json("{\"k\":\"u1\"}").unwrap()).unwrap()
  assert_eq(u1.get_field("hits").unwrap().to_json(), "2")
  assert_eq(u1.get_field("created").unwrap().to_json(), "100")
}

///|
test "distinct find_one_and_update find_one_and_delete and wal logging" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let col = @doclet.new_collection("jobs")
  let _ = col.log_create_index(wal, ["status"])
  let _ = col.log_create_index(wal, ["code"], unique=true)
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"code\":\"j1\",\"status\":\"open\",\"tags\":[\"a\",\"b\"]}",
    ).unwrap(),
  )
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json(
      "{\"code\":\"j2\",\"status\":\"open\",\"tags\":[\"b\",\"c\"]}",
    ).unwrap(),
  )
  let _ = col.log_insert_one(
    wal,
    @doclet.parse_json("{\"code\":\"j3\",\"status\":\"done\",\"tags\":[\"c\"]}").unwrap(),
  )
  // distinct across all and filtered docs (flattens arrays, sorted)
  let all_tags = col.distinct("tags")
  assert_eq(@doclet.Arr(all_tags).to_json(), "[\"a\",\"b\",\"c\"]")
  let open_codes = col.distinct(
    "code",
    filter=@doclet.parse_json("{\"status\":\"open\"}").unwrap(),
  )
  assert_eq(@doclet.Arr(open_codes).to_json(), "[\"j1\",\"j2\"]")
  // find_one_and_update returns old doc by default
  let old_j1 = col
    .log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"code\":\"j1\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"status\":\"running\"}}").unwrap(),
    )
    .unwrap()
  assert_eq(old_j1.get_field("status").unwrap().to_json(), "\"open\"")
  // return_new=true returns updated doc
  let new_j2 = col
    .log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"code\":\"j2\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"status\":\"running\"}}").unwrap(),
      return_new=true,
    )
    .unwrap()
  assert_eq(new_j2.get_field("status").unwrap().to_json(), "\"running\"")
  // upsert=true with return_new=false returns None on insert; return_new=true returns stored doc
  assert_true(
    col.log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"code\":\"j4\"}").unwrap(),
      @doclet.parse_json(
        "{\"$set\":{\"status\":\"open\"},\"$setOnInsert\":{\"src\":\"auto\"}}",
      ).unwrap(),
      upsert=true,
    )
    is None,
  )
  let ins_j5 = col
    .log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"code\":\"j5\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"status\":\"open\"}}").unwrap(),
      return_new=true,
      upsert=true,
    )
    .unwrap()
  assert_eq(ins_j5.get_field("code").unwrap().to_json(), "\"j5\"")
  // Unique conflict returns None and appends no WAL entry
  let wal_len = @doclet.WalStorage::read_all(wal, "jobs").length()
  assert_true(
    col.log_find_one_and_update(
      wal,
      @doclet.parse_json("{\"code\":\"j5\"}").unwrap(),
      @doclet.parse_json("{\"$set\":{\"code\":\"j1\"}}").unwrap(),
      return_new=true,
    )
    is None,
  )
  assert_eq(@doclet.WalStorage::read_all(wal, "jobs").length(), wal_len)
  // find_one_and_delete returns removed doc; miss appends no WAL
  let del = col
    .log_find_one_and_delete(
      wal,
      @doclet.parse_json("{\"code\":\"j3\"}").unwrap(),
    )
    .unwrap()
  assert_eq(del.get_field("code").unwrap().to_json(), "\"j3\"")
  let wal_len2 = @doclet.WalStorage::read_all(wal, "jobs").length()
  assert_true(
    col.log_find_one_and_delete(
      wal,
      @doclet.parse_json("{\"code\":\"nope\"}").unwrap(),
    )
    is None,
  )
  assert_eq(@doclet.WalStorage::read_all(wal, "jobs").length(), wal_len2)
  // WAL recovery matches live collection exactly
  let rec = @doclet.recover_collection(storage, wal, "jobs")
  assert_eq(
    ext_sorted_sigs(rec.find(@doclet.Doc([]))),
    ext_sorted_sigs(col.find(@doclet.Doc([]))),
  )
  assert_eq(rec.index_names(), col.index_names())
}

///|
test "aggregate stages addFields set unset sortByCount and cross-collection lookup" {
  let db = @doclet.new_database("corp")
  let users = db.collection("users")
  let orders = db.collection("orders")
  let _ = users.insert_many([
    @doclet.parse_json("{\"_id\":1,\"name\":\"Ada\",\"role\":\"eng\"}").unwrap(),
    @doclet.parse_json("{\"_id\":2,\"name\":\"Bo\",\"role\":\"pm\"}").unwrap(),
    @doclet.parse_json("{\"_id\":3,\"name\":\"Cy\",\"role\":\"eng\"}").unwrap(),
  ])
  let _ = orders.insert_many([
    @doclet.parse_json("{\"uid\":1,\"item\":\"laptop\",\"secret\":\"x\"}").unwrap(),
    @doclet.parse_json("{\"uid\":[1,2],\"item\":\"book\",\"secret\":\"y\"}").unwrap(),
    @doclet.parse_json("{\"item\":\"orphan\",\"secret\":\"z\"}").unwrap(),
  ])
  // $addFields / $set (including field swap and array guard), $unset, $sortByCount
  let added = users.aggregate([
    @doclet.parse_json("{\"$match\":{\"_id\":1}}").unwrap(),
    @doclet.parse_json(
      "{\"$addFields\":{\"alias\":\"$name\",\"name\":\"$role\",\"role\":\"$name\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$set\":{\"meta.tag\":\"vip\"}}").unwrap(),
    @doclet.parse_json("{\"$unset\":[\"alias\"]}").unwrap(),
  ])
  assert_eq(added.length(), 1)
  assert_eq(added[0].get_field("name").unwrap().to_json(), "\"eng\"")
  assert_eq(added[0].get_field("role").unwrap().to_json(), "\"Ada\"")
  assert_eq(added[0].get_path("meta.tag").unwrap().to_json(), "\"vip\"")
  assert_true(added[0].get_field("alias") is None)
  let by_role = users.aggregate([
    @doclet.parse_json("{\"$sortByCount\":\"$role\"}").unwrap(),
  ])
  assert_eq(by_role.length(), 2)
  assert_eq(by_role[0].to_json(), "{\"_id\":\"eng\",\"count\":2}")
  assert_eq(by_role[1].to_json(), "{\"_id\":\"pm\",\"count\":1}")
  // Database::aggregate $lookup: scalar, array localField, missing key, missing collection
  let joined = db.aggregate("orders", [
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"uid\",\"foreignField\":\"_id\",\"as\":\"buyers\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unset\":\"secret\"}").unwrap(),
    @doclet.parse_json("{\"$sort\":{\"item\":1}}").unwrap(),
  ])
  assert_eq(joined.length(), 3)
  assert_eq(
    joined[0].get_field("buyers").unwrap().to_json(),
    "[{\"_id\":1,\"name\":\"Ada\",\"role\":\"eng\"},{\"_id\":2,\"name\":\"Bo\",\"role\":\"pm\"}]",
  )
  assert_eq(
    joined[1].get_field("buyers").unwrap().to_json(),
    "[{\"_id\":1,\"name\":\"Ada\",\"role\":\"eng\"}]",
  )
  assert_eq(joined[2].get_field("buyers").unwrap().to_json(), "[]")
  assert_true(joined[0].get_field("secret") is None)
  let miss_from = db.aggregate("orders", [
    @doclet.parse_json("{\"$match\":{\"item\":\"laptop\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"ghost\",\"localField\":\"uid\",\"foreignField\":\"_id\",\"as\":\"g\"}}",
    ).unwrap(),
  ])
  assert_eq(miss_from[0].get_field("g").unwrap().to_json(), "[]")
}

///|
test "collection and database atomic transactions commit and rollback" {
  let col = @doclet.new_collection("tx_col")
  let _ = col.create_unique_index(["code"])
  let _ = col.insert_one(
    @doclet.parse_json("{\"code\":\"a\",\"bal\":100}").unwrap(),
  )
  // Rolled-back Collection::transaction restores docs, indexes, and next_id
  let ok1 = col.transaction(fn(c) {
    let _ = c.insert_one(
      @doclet.parse_json("{\"code\":\"b\",\"bal\":50}").unwrap(),
    )
    let _ = c.create_index(["bal"])
    let _ = c.drop_index("code_1")
    false
  })
  assert_true(!ok1)
  assert_eq(col.count(), 1)
  assert_eq(col.index_names(), ["code_1"])
  assert_true(
    col.try_insert_one(@doclet.parse_json("{\"code\":\"a\"}").unwrap()) is None,
  )
  let after_rb = col
    .try_insert_one(@doclet.parse_json("{\"code\":\"c\",\"bal\":25}").unwrap())
    .unwrap()
  assert_eq(after_rb.get_field("_id").unwrap().to_json(), "2")
  // Committed Collection::transaction keeps changes
  let ok2 = col.transaction(fn(c) {
    let _ = c.update_one(
      @doclet.parse_json("{\"code\":\"a\"}").unwrap(),
      @doclet.parse_json("{\"$inc\":{\"bal\":-25}}").unwrap(),
    )
    true
  })
  assert_true(ok2)
  assert_eq(
    col
    .find_one(@doclet.parse_json("{\"code\":\"a\"}").unwrap())
    .unwrap()
    .get_field("bal")
    .unwrap()
    .to_json(),
    "75",
  )
  // Multi-collection Database::transaction rollback & commit
  let db = @doclet.new_database("tx_db")
  let accs = db.collection("accounts")
  let logs = db.collection("logs")
  let _ = accs.insert_one(
    @doclet.parse_json("{\"user\":\"ada\",\"bal\":100}").unwrap(),
  )
  let _ = logs.insert_one(@doclet.parse_json("{\"msg\":\"init\"}").unwrap())
  let db_rb = db.transaction(fn(tx) {
    let _ = tx
      .collection("accounts")
      .update_one(
        @doclet.parse_json("{\"user\":\"ada\"}").unwrap(),
        @doclet.parse_json("{\"$inc\":{\"bal\":-40}}").unwrap(),
      )
    let _ = tx
      .collection("temp")
      .insert_one(@doclet.Doc([("x", @doclet.Int(1))]))
    let _ = tx.drop_collection("logs")
    false
  })
  assert_true(!db_rb)
  assert_eq(db.collection_names(), ["accounts", "logs"])
  assert_eq(
    accs
    .find_one(@doclet.parse_json("{\"user\":\"ada\"}").unwrap())
    .unwrap()
    .get_field("bal")
    .unwrap()
    .to_json(),
    "100",
  )
  assert_eq(logs.count(), 1)
  let db_ok = db.transaction(fn(tx) {
    let _ = tx
      .collection("accounts")
      .update_one(
        @doclet.parse_json("{\"user\":\"ada\"}").unwrap(),
        @doclet.parse_json("{\"$inc\":{\"bal\":-40}}").unwrap(),
      )
    let _ = tx
      .collection("logs")
      .insert_one(@doclet.parse_json("{\"msg\":\"debit\"}").unwrap())
    true
  })
  assert_true(db_ok)
  assert_eq(
    accs
    .find_one(@doclet.parse_json("{\"user\":\"ada\"}").unwrap())
    .unwrap()
    .get_field("bal")
    .unwrap()
    .to_json(),
    "60",
  )
  assert_eq(logs.count(), 2)
}

///|
test "differential fuzz new query and update operators collscan vs ixscan" {
  let rng = new_ext_rng(0xC09EAF22U)
  let scan = @doclet.new_collection("ext_scan")
  let ix = @doclet.new_collection("ext_ix")
  let _ = ix.create_index(["city", "score"])
  let _ = ix.create_index(["tags"])
  let _ = ix.create_sparse_index(["opt"])
  let cities = ["Beijing", "Boston", "Shanghai", "Shenzhen"]
  let tag_pool = ["ai", "db", "cli", "web", "go"]
  for i = 0; i < 60; i = i + 1 {
    let tags : Array[@doclet.Value] = []
    let nt = rng.next_int(4)
    for j = 0; j < nt; j = j + 1 {
      let _ = j
      tags.push(@doclet.Str(tag_pool[rng.next_int(5)]))
    }
    let fields : Array[(String, @doclet.Value)] = [
      ("city", @doclet.Str(cities[rng.next_int(4)])),
      ("score", @doclet.Int(rng.next_int(30))),
      ("tags", @doclet.Arr(tags)),
    ]
    if rng.next_int(2) == 0 {
      fields.push(("opt", @doclet.Int(rng.next_int(10))))
    }
    let d = @doclet.Doc(fields)
    let _ = scan.insert_one(d)
    let _ = ix.insert_one(d)
  }
  for step = 0; step < 250; step = step + 1 {
    let city = cities[rng.next_int(4)]
    let f = @doclet.Doc([("city", @doclet.Str(city))])
    let t1 = tag_pool[rng.next_int(5)]
    let t2 = tag_pool[rng.next_int(5)]
    let u = match step % 8 {
      0 => @doclet.Doc([("$mul", @doclet.Doc([("score", @doclet.Int(2))]))])
      1 =>
        @doclet.Doc([
          ("$min", @doclet.Doc([("score", @doclet.Int(rng.next_int(20)))])),
        ])
      2 =>
        @doclet.Doc([
          ("$max", @doclet.Doc([("score", @doclet.Int(rng.next_int(40)))])),
        ])
      3 => @doclet.Doc([("$pop", @doclet.Doc([("tags", @doclet.Int(-1))]))])
      4 =>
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
      5 =>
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
      6 =>
        @doclet.Doc([
          ("$pullAll", @doclet.Doc([("tags", @doclet.Arr([@doclet.Str(t1)]))])),
        ])
      _ =>
        @doclet.Doc([("$rename", @doclet.Doc([("opt", @doclet.Str("opt2"))]))])
    }
    if step % 3 == 0 {
      assert_eq(
        scan
        .find_one_and_update(f, u, return_new=true)
        .map(fn(v) { v.to_json() }),
        ix.find_one_and_update(f, u, return_new=true).map(fn(v) { v.to_json() }),
      )
    } else if step % 17 == 0 {
      assert_eq(
        scan.find_one_and_delete(f).map(fn(v) { v.to_json() }),
        ix.find_one_and_delete(f).map(fn(v) { v.to_json() }),
      )
    } else {
      assert_eq(scan.update_one(f, u), ix.update_one(f, u))
    }
    if step % 25 == 0 {
      let queries = [
        @doclet.parse_json("{\"city\":{\"$regex\":\"^b\",\"$options\":\"i\"}}").unwrap(),
        @doclet.parse_json("{\"opt\":{\"$type\":\"int\"}}").unwrap(),
        @doclet.parse_json("{\"tags\":{\"$all\":[\"ai\",\"db\"]}}").unwrap(),
        @doclet.parse_json("{\"score\":{\"$not\":{\"$gte\":20}}}").unwrap(),
      ]
      for q in queries {
        assert_eq(ext_sorted_sigs(scan.find(q)), ext_sorted_sigs(ix.find(q)))
      }
      assert_eq(
        @doclet.Arr(scan.distinct("tags")).to_json(),
        @doclet.Arr(ix.distinct("tags")).to_json(),
      )
    }
  }
}

///|
test "regex and query edge cases unicode empty strings and nested arrays" {
  assert_true(@doclet.regex_match("", ""))
  assert_true(@doclet.regex_match("anything", ""))
  assert_true(@doclet.regex_match("", "^$"))
  assert_true(!@doclet.regex_match("a", "^$"))
  assert_true(@doclet.regex_match("你好世界MoonBit", "世界"))
  assert_true(@doclet.regex_match("price: $10.50 [ok]", "\\$10\\.50 \\[ok\\]"))
  assert_true(@doclet.regex_match("line1\nline2", "^line2$", options="m"))
  assert_true(@doclet.regex_match("line1\nline2", "1.line", options="s"))
  assert_true(!@doclet.regex_match("line1\nline2", "1.line"))
  let col = @doclet.new_collection("q_edges")
  let _ = col.insert_many([
    @doclet.parse_json("{\"k\":\"num\",\"v\":1,\"arr\":[[1,2],[3,4]]}").unwrap(),
    @doclet.parse_json("{\"k\":\"miss\"}").unwrap(),
    @doclet.parse_json("{\"k\":\"nil\",\"v\":null}").unwrap(),
  ])
  assert_eq(
    col.count_documents(
      @doclet.parse_json("{\"v\":{\"$type\":\"int\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.count_documents(
      @doclet.parse_json("{\"v\":{\"$type\":\"null\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.count_documents(@doclet.parse_json("{\"v\":{\"$all\":1}}").unwrap()),
    0,
  )
  assert_eq(
    col.count_documents(
      @doclet.parse_json("{\"arr\":{\"$all\":[[1,2]]}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.count_documents(@doclet.parse_json("{\"v\":{\"$not\":1}}").unwrap()),
    0,
  )
  assert_eq(
    col.count_documents(
      @doclet.parse_json(
        "{\"arr\":{\"$elemMatch\":{\"$not\":{\"$elemMatch\":{\"$gt\":3}}}}}",
      ).unwrap(),
    ),
    1,
  )
}

///|
test "lookup pipeline chained with match unwind group project and sort" {
  let db = @doclet.new_database("shop_chain")
  let users = db.collection("users")
  let products = db.collection("products")
  let orders = db.collection("orders")
  let _ = orders.create_index(["status", "uid"])
  let _ = users.insert_many([
    @doclet.parse_json("{\"_id\":1,\"name\":\"Ada\"}").unwrap(),
    @doclet.parse_json("{\"_id\":2,\"name\":\"Bo\"}").unwrap(),
  ])
  let _ = products.insert_many([
    @doclet.parse_json("{\"sku\":\"p1\",\"price\":10}").unwrap(),
    @doclet.parse_json("{\"sku\":\"p2\",\"price\":25}").unwrap(),
  ])
  let _ = orders.insert_many([
    @doclet.parse_json(
      "{\"status\":\"paid\",\"uid\":1,\"sku\":\"p1\",\"qty\":3}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"status\":\"paid\",\"uid\":1,\"sku\":\"p2\",\"qty\":1}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"status\":\"paid\",\"uid\":2,\"sku\":\"p2\",\"qty\":2}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"status\":\"open\",\"uid\":2,\"sku\":\"p1\",\"qty\":9}",
    ).unwrap(),
  ])
  let summary = db.aggregate("orders", [
    @doclet.parse_json("{\"$match\":{\"status\":\"paid\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"uid\",\"foreignField\":\"_id\",\"as\":\"user\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$user\"}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"products\",\"localField\":\"sku\",\"foreignField\":\"sku\",\"as\":\"prod\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$prod\"}").unwrap(),
    @doclet.parse_json(
      "{\"$group\":{\"_id\":\"$user.name\",\"orders\":{\"$sum\":1},\"items\":{\"$sum\":\"$qty\"}}}",
    ).unwrap(),
    @doclet.parse_json(
      "{\"$project\":{\"_id\":0,\"buyer\":\"$_id\",\"orders\":1,\"items\":1}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"items\":-1,\"buyer\":1}}").unwrap(),
    @doclet.parse_json("{\"$limit\":2}").unwrap(),
  ])
  assert_eq(summary.length(), 2)
  assert_eq(
    summary[0].to_json(),
    "{\"orders\":2,\"items\":4,\"buyer\":\"Ada\"}",
  )
  assert_eq(summary[1].to_json(), "{\"orders\":1,\"items\":2,\"buyer\":\"Bo\"}")
  assert_eq(db.aggregate("nonexistent", []).length(), 0)
}

///|
test "transaction nested rollback and wal checkpoint consistency" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("nested_tx")
  let items = db.collection("items")
  let archive = db.collection("archive")
  let _ = items.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"keep\",\"qty\":5}").unwrap(),
  )
  let _ = archive.log_insert_one(
    wal,
    @doclet.parse_json("{\"name\":\"old\"}").unwrap(),
  )
  // Inner rollback while outer commits
  let mut inner_res = true
  let outer_ok = db.transaction(fn(tx) {
    let _ = tx
      .collection("items")
      .insert_one(
        @doclet.parse_json("{\"name\":\"outer_keep\",\"qty\":1}").unwrap(),
      )
    inner_res = tx.transaction(fn(tx2) {
      let _ = tx2
        .collection("items")
        .insert_one(
          @doclet.parse_json("{\"name\":\"inner_drop\",\"qty\":9}").unwrap(),
        )
      false
    })
    true
  })
  assert_true(!inner_res)
  assert_true(outer_ok)
  assert_eq(items.count(), 2)
  assert_true(
    items.find_one(@doclet.parse_json("{\"name\":\"inner_drop\"}").unwrap())
    is None,
  )
  // Inner commit followed by outer rollback restores dropped collection too
  let mut inner_res2 = false
  let outer_rb = db.transaction(fn(tx) {
    inner_res2 = tx.transaction(fn(tx2) {
      let _ = tx2.drop_collection("archive")
      let _ = tx2
        .collection("items")
        .insert_one(
          @doclet.parse_json("{\"name\":\"doomed\",\"qty\":7}").unwrap(),
        )
      true
    })
    false
  })
  assert_true(inner_res2)
  assert_true(!outer_rb)
  assert_eq(db.collection_names(), ["items", "archive"])
  assert_eq(items.count(), 2)
  assert_eq(archive.count(), 1)
  // Checkpoint + recover preserves exact post-rollback state
  db.checkpoint(storage, wal)
  let rec = @doclet.recover_database(storage, wal, "nested_tx")
  assert_eq(rec.collection_names(), ["items", "archive"])
  assert_eq(rec.get_collection("items").unwrap().count(), 2)
  assert_eq(rec.get_collection("archive").unwrap().count(), 1)
  assert_true(
    rec
    .get_collection("items")
    .unwrap()
    .find_one(@doclet.parse_json("{\"name\":\"doomed\"}").unwrap())
    is None,
  )
}

///|
test "regex torture caps stacked quantifiers epsilon loops char classes and bad options" {
  // Stacked and unattached quantifiers must be rejected
  for
    bad in [
      "a*{2}", "a+{2}", "a?{2}", "a{1,2}{3}", "a*?{2}", "{2}", "{1,3}", "{999}",
      "a|{2}", "^{2}", "^*", "$+", "(?=a)", "(?!a)", "[]", "[^]",
    ] {
    assert_true(!@doclet.regex_match("aaa{2}", bad))
  }
  // Non-quantifier literal braces still work
  assert_true(@doclet.regex_match("{foo}", "{foo}"))
  assert_true(@doclet.regex_match("aa{foo}", "a*{foo}"))
  assert_true(@doclet.regex_match("x", "^a{0,0}x$"))
  // Unknown options rejected strictly
  assert_true(!@doclet.regex_match("abc", "abc", options="z"))
  assert_true(!@doclet.regex_match("abc", "abc", options="ix"))
  assert_true(@doclet.regex_match("ABC", "abc", options="ims"))
  // \f and \v escapes and \s symmetry
  assert_true(@doclet.regex_match("\u{0c}\u{0b}", "^\\f\\v$"))
  assert_true(@doclet.regex_match("\u{0c}\u{0b}", "^[\\f\\v]{2}$"))
  assert_true(@doclet.regex_match("\u{0c}\u{0b}", "^\\s+$"))
  // Pathological epsilon / anchor / nested-quantifier loops finish instantly
  for pat in ["(^|a)*", "($|a)*", "(()*)*", "(a?|b?)*", "(a*)*", "(|a)*"] {
    assert_true(@doclet.regex_match("aaaa", pat))
  }
  let evil = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa!"
  assert_true(!@doclet.regex_match(evil, "((a*)*)*b"))
  assert_true(!@doclet.regex_match(evil, "^([a-zA-Z]+)*$"))
  assert_true(@doclet.regex_match(evil, "([a-zA-Z]+)*$"))
  assert_true(!@doclet.regex_match(evil, "^(a|a?)+$"))
  // Depth cap (64 passes, 65 rejected), repeat cap (256 passes, 257 rejected), state cap (>4096)
  let build_nested = fn(d : Int32) {
    let b = StringBuilder::StringBuilder()
    for i = 0; i < d; i = i + 1 {
      let _ = i
      b.write_char('(')
    }
    b.write_char('a')
    for i = 0; i < d; i = i + 1 {
      let _ = i
      b.write_char(')')
    }
    b.to_string()
  }
  assert_true(@doclet.regex_match("a", build_nested(64)))
  assert_true(!@doclet.regex_match("a", build_nested(65)))
  let a256 = {
    let b = StringBuilder::StringBuilder()
    for i = 0; i < 256; i = i + 1 {
      let _ = i
      b.write_char('a')
    }
    b.to_string()
  }
  assert_true(@doclet.regex_match(a256, "^a{256}$"))
  assert_true(!@doclet.regex_match(a256 + "a", "^a{257}$"))
  assert_true(!@doclet.regex_match(a256, "(a{100}){50}"))
  // Character class edge cases
  assert_true(@doclet.regex_match("_", "[]-a]"))
  assert_true(@doclet.regex_match("-", "[a-]"))
  assert_true(@doclet.regex_match("a", "[a-]"))
  assert_true(@doclet.regex_match("-", "[-a]"))
  assert_true(@doclet.regex_match(".", "[--0]"))
  assert_true(@doclet.regex_match("Z", "[A-\\]]"))
  assert_true(!@doclet.regex_match("]", "[^]a]"))
  assert_true(@doclet.regex_match("b", "[^]a]"))
  assert_true(@doclet.regex_match("5", "[a-\\d-z]"))
  assert_true(@doclet.regex_match("B", "^[a-c]$", options="i"))
  assert_true(@doclet.regex_match("b", "^[A-C]$", options="i"))
}

///|
test "not operator strict validation regex inside elemMatch and all edge cases" {
  let make = fn() {
    let c = @doclet.new_collection("not_strict")
    let _ = c.insert_many([
      @doclet.parse_json(
        "{\"x\":\"Alpha\",\"s\":\"a\",\"tags\":[\"foo-1\",\"bar-2\"],\"n\":null}",
      ).unwrap(),
      @doclet.parse_json(
        "{\"x\":\"Beta\",\"s\":\"b\",\"tags\":[\"FOO-9\"],\"n\":1}",
      ).unwrap(),
      @doclet.parse_json("{\"tags\":[]}").unwrap(),
    ])
    c
  }
  let scan = make()
  let ix = make()
  let _ = ix.create_sparse_index(["x"])
  let _ = ix.create_index(["tags"])
  // Invalid operators inside $not MUST NOT negate false into true
  for
    bad in [
      "{\"x\":{\"$not\":{\"$bogus\":1}}}", "{\"x\":{\"$not\":{\"$and\":[{\"x\":\"Alpha\"}]}}}",
      "{\"x\":{\"$not\":{\"$options\":\"i\"}}}", "{\"x\":{\"$not\":{\"$regex\":\"a\",\"$options\":\"z\"}}}",
      "{\"x\":{\"$not\":{\"$regex\":123}}}", "{\"x\":{\"$not\":{\"$regex\":\"[unclosed\"}}}",
      "{\"x\":{\"$not\":{}}}",
    ] {
    let f = @doclet.parse_json(bad).unwrap()
    assert_eq(scan.count_documents(f), 0)
    assert_eq(ix.count_documents(f), 0)
  }
  // Valid $not matches missing fields too (COLLSCAN == IXSCAN on sparse index)
  let valid_cases = [
    ("{\"x\":{\"$not\":{\"$regex\":\"^a\",\"$options\":\"i\"}}}", 2),
    ("{\"x\":{\"$not\":{\"$eq\":\"Alpha\"}}}", 2),
    ("{\"x\":{\"$not\":{\"$type\":\"string\"}}}", 1),
    (
      "{\"tags\":{\"$elemMatch\":{\"$regex\":\"^foo-\\\\d+$\",\"$options\":\"i\"}}}",
      2,
    ),
    (
      "{\"tags\":{\"$all\":[{\"$elemMatch\":{\"$regex\":\"^foo\",\"$options\":\"i\"}}]}}",
      2,
    ),
    ("{\"s\":{\"$all\":[\"a\",\"a\"]}}", 1),
    ("{\"n\":{\"$all\":[null]}}", 1),
    ("{\"missing_field\":{\"$all\":[null]}}", 0),
  ]
  for pair in valid_cases {
    let f = @doclet.parse_json(pair.0).unwrap()
    assert_eq(scan.count_documents(f), pair.1)
    assert_eq(ix.count_documents(f), pair.1)
    assert_eq(ext_sorted_sigs(scan.find(f)), ext_sorted_sigs(ix.find(f)))
  }
}

///|
test "rename ancestor descendant guard indexed unique sparse and _id renames" {
  // Ancestor/descendant and array-crossing renames are safe no-ops
  let d = @doclet.parse_json("{\"a\":{\"b\":1,\"c\":2},\"arr\":[1,2],\"x\":9}").unwrap()
  assert_eq(
    @doclet.apply_update(
      d,
      @doclet.parse_json(
        "{\"$rename\":{\"a\":\"a.b\",\"a.b\":\"a\",\"x\":\"arr.k\"}}",
      ).unwrap(),
    ).to_json(),
    d.to_json(),
  )
  // Sparse-unique index consistency across $rename
  let col = @doclet.new_collection("ren_sp")
  let _ = col.create_sparse_unique_index(["email"])
  let _ = col.insert_many([
    @doclet.parse_json("{\"name\":\"Ada\",\"email\":\"a@x.com\"}").unwrap(),
    @doclet.parse_json("{\"name\":\"Bo\",\"old_email\":\"a@x.com\"}").unwrap(),
  ])
  // Moving Bo.old_email -> Bo.email conflicts with Ada.email
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$rename\":{\"old_email\":\"email\"}}").unwrap(),
    ),
    0,
  )
  // Moving Ada.email -> Ada.backup frees a@x.com in sparse-unique index
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Ada\"}").unwrap(),
      @doclet.parse_json("{\"$rename\":{\"email\":\"backup\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.explain(@doclet.parse_json("{\"email\":\"a@x.com\"}").unwrap()).n_returned,
    0,
  )
  // Now Bo can claim a@x.com cleanly
  assert_eq(
    col.update_one(
      @doclet.parse_json("{\"name\":\"Bo\"}").unwrap(),
      @doclet.parse_json("{\"$rename\":{\"old_email\":\"email\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    col.explain(@doclet.parse_json("{\"email\":\"a@x.com\"}").unwrap()).n_returned,
    1,
  )
  // update_many $rename unique conflict rolls back atomically
  let _ = col.insert_one(
    @doclet.parse_json("{\"name\":\"Cy\",\"backup\":\"a@x.com\"}").unwrap(),
  )
  assert_eq(
    col.update_many(
      @doclet.Doc([]),
      @doclet.parse_json("{\"$rename\":{\"backup\":\"email\"}}").unwrap(),
    ),
    0,
  )
  assert_eq(
    col
    .find_one(@doclet.parse_json("{\"name\":\"Ada\"}").unwrap())
    .unwrap()
    .get_field("backup")
    .unwrap()
    .to_json(),
    "\"a@x.com\"",
  )
  // $rename into _id updates internal _id index and advances next_id
  let cid = @doclet.new_collection("ren_id")
  let _ = cid.insert_one(
    @doclet.parse_json("{\"name\":\"A\",\"alt\":50}").unwrap(),
  )
  assert_eq(
    cid.update_one(
      @doclet.parse_json("{\"name\":\"A\"}").unwrap(),
      @doclet.parse_json("{\"$rename\":{\"alt\":\"_id\"}}").unwrap(),
    ),
    1,
  )
  assert_eq(
    cid
    .find_one(@doclet.parse_json("{\"_id\":50}").unwrap())
    .unwrap()
    .get_field("name")
    .unwrap()
    .to_json(),
    "\"A\"",
  )
  let next = cid
    .try_insert_one(@doclet.Doc([("name", @doclet.Str("B"))]))
    .unwrap()
  assert_eq(next.get_field("_id").unwrap().to_json(), "51")
}

///|
test "mul min max pop pullAll each edge cases and int32 boundary overflow" {
  // Int32::min_value * -1 and max*max promote cleanly to Double
  let b0 = @doclet.Doc([
    ("min_i", @doclet.Int(-2147483648)),
    ("max_i", @doclet.Int(2147483647)),
    ("z", @doclet.Int(0)),
  ])
  let b1 = @doclet.apply_update(
    b0,
    @doclet.Doc([
      (
        "$mul",
        @doclet.Doc([
          ("min_i", @doclet.Int(-1)),
          ("max_i", @doclet.Int(2147483647)),
          ("z", @doclet.Int(5)),
        ]),
      ),
    ]),
  )
  assert_true(b1.get_field("min_i").unwrap() is @doclet.Double(_))
  assert_true(
    @doclet.values_equal(
      b1.get_field("min_i").unwrap(),
      @doclet.Double(2147483648.0),
    ),
  )
  assert_true(b1.get_field("max_i").unwrap() is @doclet.Double(_))
  assert_eq(b1.get_field("z").unwrap().to_json(), "0")
  // $min/$max cross-type ordering and array-crossing guard
  let ct0 = @doclet.parse_json("{\"v\":\"a\",\"items\":[{\"n\":1}]}").unwrap()
  let ct1 = @doclet.apply_update(
    ct0,
    @doclet.parse_json(
      "{\"$min\":{\"v\":99,\"items.n\":0},\"$max\":{\"w\":true}}",
    ).unwrap(),
  )
  assert_eq(ct1.get_field("v").unwrap().to_json(), "99") // Number < String
  assert_eq(ct1.get_field("w").unwrap().to_json(), "true")
  assert_eq(ct1.get_field("items").unwrap().to_json(), "[{\"n\":1}]")
  // $pop with Double, NaN, Str, single element, empty, non-array
  let nan = 0.0 / 0.0
  let p0 = @doclet.Doc([
    ("a", @doclet.Arr([@doclet.Int(1), @doclet.Int(2), @doclet.Int(3)])),
    ("one", @doclet.Arr([@doclet.Int(9)])),
    ("s", @doclet.Str("abc")),
  ])
  let p1 = @doclet.apply_update(
    p0,
    @doclet.Doc([
      (
        "$pop",
        @doclet.Doc([
          ("a", @doclet.Double(-1.5)),
          ("one", @doclet.Double(2.5)),
          ("s", @doclet.Int(1)),
        ]),
      ),
    ]),
  )
  assert_eq(p1.get_field("a").unwrap().to_json(), "[2,3]")
  assert_eq(p1.get_field("one").unwrap().to_json(), "[]")
  assert_eq(p1.get_field("s").unwrap().to_json(), "\"abc\"")
  let p2 = @doclet.apply_update(
    p1,
    @doclet.Doc([
      (
        "$pop",
        @doclet.Doc([("a", @doclet.Double(nan)), ("one", @doclet.Str("1"))]),
      ),
    ]),
  )
  assert_eq(p2.get_field("a").unwrap().to_json(), "[2,3]")
  // $push/$addToSet $each edge cases and $pullAll numeric equality (-0.0 / 0 / 1.0)
  let e0 = @doclet.Doc([])
  let e1 = @doclet.apply_update(
    e0,
    @doclet.parse_json(
      "{\"$push\":{\"empty_p\":{\"$each\":[]},\"lit\":{\"$each\":1,\"x\":2},\"bad\":{\"$each\":1}},\"$addToSet\":{\"empty_s\":{\"$each\":[]}}}",
    ).unwrap(),
  )
  assert_eq(e1.get_field("empty_p").unwrap().to_json(), "[]")
  assert_eq(e1.get_field("empty_s").unwrap().to_json(), "[]")
  assert_eq(e1.get_field("lit").unwrap().to_json(), "[{\"$each\":1,\"x\":2}]")
  assert_true(e1.get_field("bad") is None)
  let pa0 = @doclet.Doc([
    (
      "nums",
      @doclet.Arr([
        @doclet.Int(0),
        @doclet.Double(1.0),
        @doclet.Int(2),
        @doclet.Double(0.0),
      ]),
    ),
  ])
  let pa1 = @doclet.apply_update(
    pa0,
    @doclet.Doc([
      (
        "$pullAll",
        @doclet.Doc([
          ("nums", @doclet.Arr([@doclet.Double(-0.0), @doclet.Int(1)])),
        ]),
      ),
    ]),
  )
  assert_eq(pa1.get_field("nums").unwrap().to_json(), "[2]")
}

///|
test "lookup operator injection immunity self join and addFields missing unset" {
  let db = @doclet.new_database("sec_db")
  let users = db.collection("users")
  let orders = db.collection("orders")
  let _ = users.insert_many([
    @doclet.parse_json("{\"_id\":1,\"name\":\"u1\"}").unwrap(),
    @doclet.parse_json("{\"_id\":2,\"name\":\"u2\"}").unwrap(),
    @doclet.parse_json("{\"_id\":{\"$ne\":1},\"name\":\"literal_op\"}").unwrap(),
  ])
  let _ = orders.insert_many([
    @doclet.parse_json("{\"ord\":1,\"k\":\"inj1\",\"ref\":{\"$ne\":1}}").unwrap(),
    @doclet.parse_json("{\"ord\":2,\"k\":\"inj2\",\"ref\":{\"$exists\":true}}").unwrap(),
    @doclet.parse_json("{\"ord\":0,\"k\":\"empty\",\"ref\":[]}").unwrap(),
  ])
  let res = db.aggregate("orders", [
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"ref\",\"foreignField\":\"_id\",\"as\":\"hit\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sort\":{\"ord\":1}}").unwrap(),
  ])
  assert_eq(res.length(), 3)
  assert_eq(res[0].get_field("hit").unwrap().to_json(), "[]")
  assert_eq(
    res[1].get_field("hit").unwrap().to_json(),
    "[{\"_id\":{\"$ne\":1},\"name\":\"literal_op\"}]",
  )
  assert_eq(res[2].get_field("hit").unwrap().to_json(), "[]")
  // $-prefixed foreignField safely yields []
  let bad_ff = db.aggregate("orders", [
    @doclet.parse_json("{\"$match\":{\"k\":\"inj1\"}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"ref\",\"foreignField\":\"$or\",\"as\":\"bad\"}}",
    ).unwrap(),
  ])
  assert_eq(bad_ff[0].get_field("bad").unwrap().to_json(), "[]")
  // Self-join on employees collection
  let emps = db.collection("emps")
  let _ = emps.insert_many([
    @doclet.parse_json("{\"_id\":1,\"name\":\"CEO\"}").unwrap(),
    @doclet.parse_json("{\"_id\":2,\"name\":\"VP\",\"mgr\":1}").unwrap(),
  ])
  let self_joined = db.aggregate("emps", [
    @doclet.parse_json("{\"$match\":{\"_id\":2}}").unwrap(),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"emps\",\"localField\":\"mgr\",\"foreignField\":\"_id\",\"as\":\"boss\"}}",
    ).unwrap(),
  ])
  assert_eq(
    self_joined[0].get_path("boss.name").unwrap().to_json(),
    "[\"CEO\"]",
  )
  // $addFields missing ref unsets existing writable field & preserves non-writable array
  let af = emps.aggregate([
    @doclet.parse_json("{\"$match\":{\"_id\":2}}").unwrap(),
    @doclet.parse_json("{\"$set\":{\"arr\":[1,2]}}").unwrap(),
    @doclet.parse_json(
      "{\"$addFields\":{\"mgr\":\"$missing\",\"arr.x\":\"$missing\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unset\":[]}").unwrap(),
  ])
  assert_true(af[0].get_field("mgr") is None)
  assert_eq(af[0].get_field("arr").unwrap().to_json(), "[1,2]")
}

///|
test "full-spectrum 500-op stateful fuzz oracle with all new ops transactions and wal" {
  let rng = new_ext_rng(0xF0115F02U)
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let oracle = @doclet.new_collection("full500")
  let engine = @doclet.new_collection("full500")
  let _ = engine.log_create_index(wal, ["city", "score"])
  let _ = engine.log_create_index(wal, ["tags"])
  let _ = engine.log_create_index(wal, ["opt"], sparse=true)
  let _ = engine.log_create_index(wal, ["meta.tier"])
  let cities = ["Beijing", "Boston", "Shanghai", "Shenzhen"]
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
      fields.push(("opt", @doclet.Int(rng.next_int(6))))
    }
    @doclet.Doc(fields)
  }
  let rand_filter = fn() {
    match rng.next_int(6) {
      0 => @doclet.Doc([("city", @doclet.Str(cities[rng.next_int(4)]))])
      1 =>
        @doclet.Doc([
          (
            "city",
            @doclet.Doc([
              ("$regex", @doclet.Str("^b")),
              ("$options", @doclet.Str("i")),
            ]),
          ),
        ])
      2 => @doclet.Doc([("tags", @doclet.Str(tag_pool[rng.next_int(5)]))])
      3 => @doclet.Doc([("meta.tier", @doclet.Int(rng.next_int(4)))])
      4 =>
        if rng.next_int(2) == 0 {
          @doclet.Doc([("opt", @doclet.Null)])
        } else {
          @doclet.Doc([("opt", @doclet.Doc([("$type", @doclet.Str("int"))]))])
        }
      _ =>
        @doclet.Doc([
          (
            "score",
            @doclet.Doc([("$not", @doclet.Doc([("$lt", @doclet.Int(10))]))]),
          ),
        ])
    }
  }
  let rand_update = fn() {
    let t1 = tag_pool[rng.next_int(5)]
    let t2 = tag_pool[rng.next_int(5)]
    match rng.next_int(12) {
      0 =>
        @doclet.Doc([
          (
            "$set",
            @doclet.Doc([("city", @doclet.Str(cities[rng.next_int(4)]))]),
          ),
          ("$setOnInsert", @doclet.Doc([("origin", @doclet.Str("upsert"))])),
        ])
      1 => @doclet.Doc([("$unset", @doclet.Doc([("opt", @doclet.Int(1))]))])
      2 =>
        @doclet.Doc([
          ("$inc", @doclet.Doc([("score", @doclet.Int(rng.next_int(5) - 2))])),
        ])
      3 => @doclet.Doc([("$mul", @doclet.Doc([("score", @doclet.Int(2))]))])
      4 =>
        @doclet.Doc([
          ("$min", @doclet.Doc([("score", @doclet.Int(rng.next_int(20)))])),
        ])
      5 =>
        @doclet.Doc([
          ("$max", @doclet.Doc([("score", @doclet.Int(rng.next_int(40)))])),
        ])
      6 =>
        @doclet.Doc([
          ("$rename", @doclet.Doc([("opt", @doclet.Str("opt_bak"))])),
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
  let check_queries = [
    @doclet.Doc([]),
    @doclet.parse_json("{\"city\":{\"$regex\":\"^b\",\"$options\":\"i\"}}").unwrap(),
    @doclet.parse_json(
      "{\"city\":\"Shanghai\",\"score\":{\"$gte\":10,\"$lt\":35}}",
    ).unwrap(),
    @doclet.parse_json("{\"opt\":{\"$type\":\"int\"}}").unwrap(),
    @doclet.parse_json("{\"opt\":null}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$all\":[\"ai\",\"db\"]}}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$size\":2}}").unwrap(),
    @doclet.parse_json("{\"tags\":{\"$elemMatch\":{\"$regex\":\"^w\"}}}").unwrap(),
    @doclet.parse_json("{\"score\":{\"$not\":{\"$gt\":25}}}").unwrap(),
    @doclet.parse_json("{\"$or\":[{\"meta.tier\":1},{\"tags\":\"wasm\"}]}").unwrap(),
    @doclet.parse_json(
      "{\"$nor\":[{\"city\":\"Beijing\"},{\"opt\":{\"$exists\":true}}]}",
    ).unwrap(),
    @doclet.parse_json("{\"city\":{\"$in\":[\"Boston\",\"Shenzhen\"]}}").unwrap(),
  ]
  let pipe = [
    @doclet.parse_json("{\"$match\":{\"score\":{\"$gte\":0}}}").unwrap(),
    @doclet.parse_json("{\"$addFields\":{\"c2\":\"$city\"}}").unwrap(),
    @doclet.parse_json("{\"$unset\":\"opt_bak\"}").unwrap(),
    @doclet.parse_json(
      "{\"$unwind\":{\"path\":\"$tags\",\"preserveNullAndEmptyArrays\":true}}",
    ).unwrap(),
    @doclet.parse_json("{\"$sortByCount\":\"$tags\"}").unwrap(),
  ]
  for step = 1; step <= 500; step = step + 1 {
    if step == 150 || step == 300 || step == 450 {
      engine.checkpoint(storage, wal)
    }
    // Periodically exercise rolled-back Collection::transaction (must be pure no-op)
    if step % 75 == 0 {
      let ok = engine.transaction(fn(c) {
        let _ = c.delete_many(@doclet.Doc([]))
        let _ = c.drop_index("tags_1")
        false
      })
      assert_true(!ok)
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
    if step % 50 == 0 {
      for q in check_queries {
        assert_eq(
          ext_sorted_sigs(engine.find(q)),
          ext_sorted_sigs(oracle.find(q)),
        )
      }
      assert_eq(
        @doclet.Arr(engine.distinct("tags")).to_json(),
        @doclet.Arr(oracle.distinct("tags")).to_json(),
      )
      assert_eq(
        engine.aggregate(pipe).map(fn(v) { v.to_json() }),
        oracle.aggregate(pipe).map(fn(v) { v.to_json() }),
      )
      let rec = @doclet.recover_collection(storage, wal, "full500")
      assert_eq(
        ext_sorted_sigs(rec.find(@doclet.Doc([]))),
        ext_sorted_sigs(oracle.find(@doclet.Doc([]))),
      )
      assert_eq(rec.index_names(), engine.index_names())
    }
  }
}

///|
test "database transaction complex rollback dropped-wal isolation and colliding indexes" {
  let storage = @doclet.new_memory_storage()
  let wal = @doclet.new_memory_wal_storage()
  let db = @doclet.new_database("complex_tx")
  let legacy = db.collection("legacy")
  let active = db.collection("active")
  let _ = legacy.log_insert_one(
    wal,
    @doclet.parse_json("{\"k\":\"old\"}").unwrap(),
  )
  assert_true(db.drop_collection("legacy"))
  let n1 = active.create_sparse_index(["a", "b"])
  let n2 = active.create_sparse_unique_index(["a_1_b"])
  assert_eq(n1, "a_1_b_1")
  assert_eq(n2, "a_1_b_1#2")
  let _ = active.insert_one(
    @doclet.parse_json("{\"a\":1,\"b\":2,\"a_1_b\":\"u1\"}").unwrap(),
  )
  // Roll back destructive transaction touching colliding indexes & collections
  let committed = db.transaction(fn(tx) {
    let _ = tx.drop_collection("active")
    let fake = tx.collection("active")
    let _ = fake.insert_one(@doclet.parse_json("{\"fake\":true}").unwrap())
    let _ = tx
      .collection("new_col")
      .insert_one(@doclet.Doc([("x", @doclet.Int(1))]))
    false
  })
  assert_true(!committed)
  assert_eq(db.collection_names(), ["active"])
  assert_eq(active.count(), 1)
  assert_eq(active.index_names(), ["a_1_b_1", "a_1_b_1#2"])
  // Unique constraint on #2 index still enforced after rollback
  assert_true(
    active.try_insert_one(@doclet.parse_json("{\"a_1_b\":\"u1\"}").unwrap())
    is None,
  )
  // Checkpoint still clears pre-transaction dropped legacy WAL
  db.checkpoint(storage, wal)
  assert_eq(@doclet.WalStorage::read_all(wal, "legacy").length(), 0)
  let rec = @doclet.recover_database(storage, wal, "complex_tx")
  assert_eq(rec.collection_names(), ["active"])
  assert_eq(rec.get_collection("active").unwrap().count(), 1)
  assert_eq(rec.get_collection("active").unwrap().index_names(), [
    "a_1_b_1", "a_1_b_1#2",
  ])
}

///|
test "2000-doc scale regex distinct indexed lookup and transaction rollback" {
  let db_scan = @doclet.new_database("sc2k_scan")
  let db_ix = @doclet.new_database("sc2k_ix")
  let u_scan = db_scan.collection("users")
  let u_ix = db_ix.collection("users")
  let o_scan = db_scan.collection("orders")
  let o_ix = db_ix.collection("orders")
  let _ = u_ix.create_unique_index(["uid"])
  let _ = o_ix.create_index(["region", "score"])
  let _ = o_ix.create_index(["tags"])
  for i = 0; i < 200; i = i + 1 {
    let u = @doclet.Doc([
      ("uid", @doclet.Int(i)),
      ("uname", @doclet.Str("User_\{i}")),
      ("tier", @doclet.Str(if i % 2 == 0 { "gold" } else { "std" })),
    ])
    let _ = u_scan.insert_one(u)
    let _ = u_ix.insert_one(u)
  }
  let regions = ["north", "south", "east", "west"]
  let tag_pool = ["t0", "t1", "t2", "t3", "t4"]
  for i = 0; i < 2000; i = i + 1 {
    let o = @doclet.Doc([
      ("uid", @doclet.Int(i % 200)),
      ("region", @doclet.Str(regions[i % 4])),
      ("score", @doclet.Int(i % 100)),
      (
        "tags",
        @doclet.Arr([
          @doclet.Str(tag_pool[i % 5]),
          @doclet.Str(tag_pool[i / 5 % 5]),
        ]),
      ),
    ])
    let _ = o_scan.insert_one(o)
    let _ = o_ix.insert_one(o)
  }
  // $regex scale check
  let re_q = @doclet.parse_json(
    "{\"uname\":{\"$regex\":\"^user_1[0-9]{2}$\",\"$options\":\"i\"}}",
  ).unwrap()
  assert_eq(u_scan.count_documents(re_q), 100)
  assert_eq(u_ix.count_documents(re_q), 100)
  // distinct with filtered index probe
  let reg_f = @doclet.parse_json(
    "{\"region\":\"east\",\"score\":{\"$gte\":20,\"$lt\":50}}",
  ).unwrap()
  assert_eq(o_ix.explain(reg_f).stage, "IXSCAN")
  assert_eq(
    @doclet.Arr(o_scan.distinct("tags", filter=reg_f)).to_json(),
    @doclet.Arr(o_ix.distinct("tags", filter=reg_f)).to_json(),
  )
  // Indexed $lookup + $unwind + $sortByCount parity
  let pipe = [
    @doclet.Doc([("$match", reg_f)]),
    @doclet.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"uid\",\"foreignField\":\"uid\",\"as\":\"u\"}}",
    ).unwrap(),
    @doclet.parse_json("{\"$unwind\":\"$u\"}").unwrap(),
    @doclet.parse_json("{\"$sortByCount\":\"$u.tier\"}").unwrap(),
  ]
  assert_eq(
    db_scan.aggregate("orders", pipe).map(fn(v) { v.to_json() }),
    db_ix.aggregate("orders", pipe).map(fn(v) { v.to_json() }),
  )
  // Rolled-back transaction deleting half the collection restores cleanly
  let ok = db_ix.transaction(fn(tx) {
    let _ = tx
      .collection("orders")
      .delete_many(@doclet.parse_json("{\"score\":{\"$lt\":50}}").unwrap())
    let _ = tx.collection("orders").drop_index("region_1_score_1")
    false
  })
  assert_true(!ok)
  assert_eq(o_ix.count(), 2000)
  assert_eq(o_ix.explain(reg_f).stage, "IXSCAN")
}
