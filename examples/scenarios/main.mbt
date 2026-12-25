///|
/// Scenario examples aligned with Doclet / MoonDocDB use cases:
/// 1. AI Agent local state store (sessions, preferences, tool calls)
/// 2. Offline browser notes/todo data layer (tags, $in, $elemMatch)
/// 3. Lightweight tool tasks with WAL incremental logging & recovery
/// 4. Embedded analytics (unique index, upsert, group aggregation)

///|
fn main {
  scenario1_ai_agent()
  scenario2_offline_notes()
  scenario3_tasks_wal()
  scenario4_analytics()
}

///|
fn scenario1_ai_agent() -> Unit {
  println("--- Scenario 1: AI Agent local state ---")
  let sessions = @lib.new_collection("agent_sessions")
  let _ = sessions.create_index(["user_id", "timestamp"])
  let _ = sessions.insert_many([
    @lib.parse_json(
      "{\"user_id\":\"u1\",\"timestamp\":100,\"prefs\":{\"lang\":\"zh\"},\"tool_calls\":[\"search\"]}",
    ).unwrap(),
    @lib.parse_json(
      "{\"user_id\":\"u1\",\"timestamp\":250,\"prefs\":{\"lang\":\"zh\"},\"tool_calls\":[\"code\"]}",
    ).unwrap(),
    @lib.parse_json(
      "{\"user_id\":\"u2\",\"timestamp\":300,\"prefs\":{\"lang\":\"en\"},\"tool_calls\":[]}",
    ).unwrap(),
  ])
  let recent_filter = @lib.parse_json(
    "{\"user_id\":\"u1\",\"timestamp\":{\"$gte\":150,\"$lt\":300}}",
  ).unwrap()
  let plan = sessions.explain(recent_filter)
  println("recent u1 sessions explain: \{plan.to_json()}")
  let _ = sessions.update_one(
    @lib.parse_json("{\"user_id\":\"u1\",\"timestamp\":250}").unwrap(),
    @lib.parse_json(
      "{\"$set\":{\"prefs.theme\":\"dark\"},\"$push\":{\"tool_calls\":\"shell\"}}",
    ).unwrap(),
  )
  let latest = sessions
    .find_one(
      @lib.parse_json("{\"user_id\":\"u1\",\"timestamp\":250}").unwrap(),
    )
    .unwrap()
  println("updated session: \{latest.to_json()}")
}

///|
fn scenario2_offline_notes() -> Unit {
  println("--- Scenario 2: Offline browser notes ---")
  let notes = @lib.new_collection("notes")
  let _ = notes.create_index(["tags"])
  let _ = notes.create_index(["meta.created_at"])
  let _ = notes.insert_many([
    @lib.parse_json(
      "{\"title\":\"ship doclet\",\"tags\":[\"db\",\"moonbit\"],\"meta\":{\"created_at\":10},\"checklist\":[{\"text\":\"binary search\",\"done\":true},{\"text\":\"wal\",\"done\":false}]}",
    ).unwrap(),
    @lib.parse_json(
      "{\"title\":\"write docs\",\"tags\":[\"docs\"],\"meta\":{\"created_at\":20},\"checklist\":[{\"text\":\"readme\",\"done\":true}]}",
    ).unwrap(),
  ])
  let tagged_plan = notes.explain(
    @lib.parse_json("{\"tags\":{\"$in\":[\"moonbit\",\"wasm\"]}}").unwrap(),
  )
  println("notes $in tags explain: \{tagged_plan.to_json()}")
  let unfinished = notes.count_documents(
    @lib.parse_json("{\"checklist\":{\"$elemMatch\":{\"done\":false}}}").unwrap(),
  )
  println("notes with unfinished checklist items: \{unfinished}")
  let storage = @lib.new_memory_storage()
  notes.save_to(storage)
  let restored = @lib.load_from(storage, "notes").unwrap()
  println("restored notes: \{restored.count()}")
}

///|
fn scenario3_tasks_wal() -> Unit {
  println("--- Scenario 3: Tasks with WAL recovery ---")
  let storage = @lib.new_memory_storage()
  let wal = @lib.new_memory_wal_storage()
  let tasks = @lib.new_collection("tasks")
  let _ = tasks.log_create_index(wal, ["owner", "status"])
  let _ = tasks.log_insert_one(
    wal,
    @lib.parse_json(
      "{\"owner\":\"ada\",\"status\":\"open\",\"retries\":0,\"labels\":[\"p1\",\"backend\"]}",
    ).unwrap(),
  )
  let _ = tasks.log_update_one(
    wal,
    @lib.parse_json("{\"owner\":\"ada\",\"status\":\"open\"}").unwrap(),
    @lib.parse_json(
      "{\"$inc\":{\"retries\":1},\"$push\":{\"labels\":\"urgent\"},\"$pull\":{\"labels\":\"backend\"}}",
    ).unwrap(),
  )
  // Simulate crash & recover from snapshot + WAL
  let recovered = @lib.recover_collection(storage, wal, "tasks")
  let open_plan = recovered.explain(
    @lib.parse_json("{\"owner\":\"ada\"}").unwrap(),
  )
  println("recovered tasks explain: \{open_plan.to_json()}")
  // Compact WAL into snapshot
  recovered.checkpoint(storage, wal)
  let remaining = @lib.WalStorage::read_all(wal, "tasks").length()
  println("wal records after checkpoint: \{remaining}")
  let reloaded = @lib.recover_collection(storage, wal, "tasks")
  println("reloaded after checkpoint: \{reloaded.count()} docs")
}

///|
fn scenario4_analytics() -> Unit {
  println("--- Scenario 4: Embedded analytics ---")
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
