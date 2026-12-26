///|
fn bench_collection_10k() -> Collection {
  let docs = new_collection("bench")
  for i = 0; i < 10000; i = i + 1 {
    let _ = docs.insert_one(
      Doc([
        ("n", Int(i)),
        ("city", Str("city\{i % 100}")),
        ("score", Int(i % 1000)),
      ]),
    )
  }
  docs
}

///|
test "collscan_eq_10k" (b : @bench.T) {
  let docs = bench_collection_10k()
  let filter = Doc([("city", Str("city42"))])
  b.bench(fn() { b.keep(docs.find(filter)) })
}

///|
test "ixscan_eq_10k" (b : @bench.T) {
  let docs = bench_collection_10k()
  let _ = docs.create_index(["city"])
  let filter = Doc([("city", Str("city42"))])
  b.bench(fn() { b.keep(docs.find(filter)) })
}

///|
test "collscan_compound_range_10k" (b : @bench.T) {
  let docs = bench_collection_10k()
  let filter = Doc([
    ("city", Str("city42")),
    ("score", Doc([("$gte", Int(500)), ("$lt", Int(700))])),
  ])
  b.bench(fn() { b.keep(docs.find(filter)) })
}

///|
test "ixscan_compound_range_10k" (b : @bench.T) {
  let docs = bench_collection_10k()
  let _ = docs.create_index(["city", "score"])
  let filter = Doc([
    ("city", Str("city42")),
    ("score", Doc([("$gte", Int(500)), ("$lt", Int(700))])),
  ])
  b.bench(fn() { b.keep(docs.find(filter)) })
}

///|
test "create_index_10k" (b : @bench.T) {
  let docs = bench_collection_10k()
  b.bench(fn() {
    let idx : Index = {
      name: "city_1_score_1",
      fields: ["city", "score"],
      unique: false,
      sparse: false,
      is_multikey: false,
      multikey_overflow: false,
      entries: [],
    }
    build_index_entries(idx, docs.docs)
    b.keep(idx.entries.length())
  })
}
