///|
/// Scenario examples: embedded app state, offline-first cache,
/// and test fixtures without a database server.

///|
fn main {
  // Scenario 1: embedded app state (todo app, no server)
  let todos = @lib.new_collection("todos")
  let _ = todos.create_index(["done", "priority"])
  let _ = todos.insert_many([
    @lib.parse_json("{\"title\":\"ship doclet\",\"done\":false,\"priority\":1}").unwrap(),
    @lib.parse_json("{\"title\":\"write docs\",\"done\":false,\"priority\":2}").unwrap(),
    @lib.parse_json("{\"title\":\"old task\",\"done\":true,\"priority\":3}").unwrap(),
  ])
  let open = todos.find(@lib.parse_json("{\"done\":false}").unwrap())
  println("open todos: \{open.length()}")

  // Scenario 2: offline-first cache with snapshot persistence
  let cache = @lib.new_collection("cache")
  let _ = cache.insert_one(
    @lib.parse_json("{\"key\":\"profile\",\"value\":{\"name\":\"Ada\"}}").unwrap(),
  )
  let storage = @lib.new_memory_storage()
  cache.save_to(storage)
  let restored = @lib.load_from(storage, "cache").unwrap()
  println("restored cache docs: \{restored.count()}")

  // Scenario 3: aggregation-style counting with MQL operators
  let events = @lib.new_collection("events")
  for i = 0; i < 50; i = i + 1 {
    let _ = events.insert_one(
      @lib.Doc([
        ("kind", @lib.Str(if i % 5 == 0 { "error" } else { "ok" })),
        ("ms", @lib.Int(i * 10)),
      ]),
    )
  }
  let slow_errors = events.count_documents(
    @lib.parse_json("{\"kind\":\"error\",\"ms\":{\"$gte\":200}}").unwrap(),
  )
  println("slow errors: \{slow_errors}")
  scenario4()
}

///|
/// Scenario 4 is appended in main2 below via run_scenario4.
fn scenario4() -> Unit {
  // Embedded analytics: unique keys, upsert, group aggregation
  let metrics = @lib.new_collection("metrics")
  let _ = metrics.create_unique_index(["day", "route"])
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/home\"}").unwrap(),
    @lib.parse_json("{\"$inc\":{\"hits\":1}}").unwrap(),
  )
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/home\"}").unwrap(),
    @lib.parse_json("{\"$inc\":{\"hits\":1}}").unwrap(),
  )
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/api\"}").unwrap(),
    @lib.parse_json("{\"$set\":{\"hits\":5}}").unwrap(),
  )
  for group in metrics.aggregate_group("day", "hits") {
    println("daily hits: \{group.to_json()}")
  }
  let top = metrics.find_with_options(@lib.Doc([]), {
    sort_field: "hits",
    sort_desc: true,
    skip: 0,
    limit: 1,
  })
  println("top route: \{top[0].to_json()}")
}
