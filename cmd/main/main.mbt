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
  let filter = @lib.Doc([("city", @lib.Str("city42"))])
  let scan = docs.explain(filter)
  println(
    "COLLSCAN: docsExamined=\{scan.docs_examined} nReturned=\{scan.n_returned}",
  )
  let _ = docs.create_index(["city"])
  let ix = docs.explain(filter)
  println(
    "IXSCAN:   docsExamined=\{ix.docs_examined} keysExamined=\{ix.keys_examined} nReturned=\{ix.n_returned}",
  )
  println(
    "index examines \{scan.docs_examined / ix.docs_examined}x fewer documents",
  )
}
