///|
/// Doclet demo CLI.
///   moon run cmd/main          CRUD + MQL + explain walkthrough
///   moon run cmd/main -- bench index vs collection scan on 10k docs

///|
fn main {
  let args = @env.args()
  let mut bench = false
  for arg in args {
    if arg == "bench" {
      bench = true
    }
  }
  if bench {
    run_bench()
  } else {
    run_demo()
  }
}

///|
fn run_demo() -> Unit {
  let users = @lib.new_collection("users")
  let _ = users.insert_many([
    @lib.parse_json(
      "{\"name\":\"Ada\",\"age\":36,\"city\":\"London\",\"tags\":[\"math\",\"code\"]}",
    ).unwrap(),
    @lib.parse_json(
      "{\"name\":\"Bo\",\"age\":28,\"city\":\"Beijing\",\"tags\":[\"code\"]}",
    ).unwrap(),
    @lib.parse_json(
      "{\"name\":\"Cy\",\"age\":41,\"city\":\"Beijing\",\"tags\":[\"music\"]}",
    ).unwrap(),
  ])
  println("inserted \{users.count()} users")
  let filter = @lib.parse_json("{\"city\":\"Beijing\",\"age\":{\"$gte\":30}}").unwrap()
  println("query city=Beijing, age>=30 (no index):")
  println("  explain: \{users.explain(filter).to_json()}")
  for found in users.find(filter) {
    println("  \{found.to_json()}")
  }
  let index_name = users.create_index(["city", "age"])
  println("created compound index \{index_name}")
  println("same query with index:")
  println("  explain: \{users.explain(filter).to_json()}")
  let _ = users.update_one(
    @lib.parse_json("{\"name\":\"Bo\"}").unwrap(),
    @lib.parse_json("{\"$inc\":{\"age\":1},\"$push\":{\"tags\":\"go\"}}").unwrap(),
  )
  println("after $inc/$push on Bo:")
  println(
    "  \{users.find_one(@lib.parse_json("{\"name\":\"Bo\"}").unwrap()).unwrap().to_json()}",
  )
  let storage = @lib.new_memory_storage()
  users.save_to(storage)
  let restored = @lib.load_from(storage, "users").unwrap()
  println(
    "snapshot round trip: \{restored.count()} docs, indexes \{restored.index_names().length()}",
  )
}

///|
fn run_bench() -> Unit {
  let docs = @lib.new_collection("bench")
  for i = 0; i < 10000; i = i + 1 {
    let _ = docs.insert_one(
      @lib.Doc([
        ("n", @lib.Int(i)),
        ("city", @lib.Str("city\{i % 100}")),
        ("score", @lib.Int(i % 1000)),
      ]),
    )
  }
  let eq_filter = @lib.Doc([("city", @lib.Str("city42"))])
  let range_filter = @lib.Doc([
    ("city", @lib.Str("city42")),
    ("score", @lib.Doc([("$gte", @lib.Int(500)), ("$lt", @lib.Int(700))])),
  ])
  println("=== Single-field equality: city = \"city42\" (10,000 docs) ===")
  let eq_scan = docs.explain(eq_filter)
  let eq_scan_us = measure_us(10, fn() { let _ = docs.find(eq_filter) })
  println(
    "COLLSCAN: keysExamined=\{eq_scan.keys_examined} docsExamined=\{eq_scan.docs_examined} nReturned=\{eq_scan.n_returned} avg=\{eq_scan_us}us",
  )
  let _ = docs.create_index(["city"])
  let eq_ix = docs.explain(eq_filter)
  let eq_ix_us = measure_us(200, fn() { let _ = docs.find(eq_filter) })
  println(
    "IXSCAN:   keysExamined=\{eq_ix.keys_examined} docsExamined=\{eq_ix.docs_examined} nReturned=\{eq_ix.n_returned} avg=\{eq_ix_us}us",
  )
  println(
    "index examines \{eq_scan.docs_examined / eq_ix.docs_examined}x fewer documents",
  )
  if eq_ix_us > 0.0 {
    println("speedup:  \{eq_scan_us / eq_ix_us}x")
  }
  println("")
  println(
    "=== Compound bounded range: city = \"city42\", 500 <= score < 700 (10,000 docs) ===",
  )
  let docs2 = @lib.new_collection("bench_compound")
  for i = 0; i < 10000; i = i + 1 {
    let _ = docs2.insert_one(
      @lib.Doc([
        ("n", @lib.Int(i)),
        ("city", @lib.Str("city\{i % 100}")),
        ("score", @lib.Int(i % 1000)),
      ]),
    )
  }
  let r_scan = docs2.explain(range_filter)
  let r_scan_us = measure_us(10, fn() { let _ = docs2.find(range_filter) })
  println(
    "COLLSCAN: keysExamined=\{r_scan.keys_examined} docsExamined=\{r_scan.docs_examined} nReturned=\{r_scan.n_returned} avg=\{r_scan_us}us",
  )
  let _ = docs2.create_index(["city", "score"])
  let r_ix = docs2.explain(range_filter)
  let r_ix_us = measure_us(200, fn() { let _ = docs2.find(range_filter) })
  println(
    "IXSCAN:   keysExamined=\{r_ix.keys_examined} docsExamined=\{r_ix.docs_examined} nReturned=\{r_ix.n_returned} avg=\{r_ix_us}us",
  )
  if r_ix.docs_examined > 0 {
    println(
      "index examines \{r_scan.docs_examined / r_ix.docs_examined}x fewer documents",
    )
  }
  if r_ix_us > 0.0 {
    println("speedup:  \{r_scan_us / r_ix_us}x")
  }
  println("Run `moon bench --target native` for statistical microbenchmarks.")
}

///|
fn measure_us(iters : Int32, f : () -> Unit) -> Double {
  let start = @bench.monotonic_clock_start()
  for i = 0; i < iters; i = i + 1 {
    f()
  }
  @bench.monotonic_clock_end(start) / iters.to_double()
}
