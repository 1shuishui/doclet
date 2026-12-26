///|
/// Scenario examples aligned with Doclet / MoonDocDB use cases:
/// 1. AI Agent local state store (sessions, preferences, tool calls, projection)
/// 2. Offline browser notes/todo data layer (tags, $in, $elemMatch, $addToSet)
/// 3. Lightweight tool tasks with WAL incremental logging, log_upsert & recovery
/// 4. Embedded analytics (Database, sparse unique index, aggregation pipeline)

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
  let projected = sessions.find_projected(
    recent_filter,
    @lib.parse_json(
      "{\"_id\":0,\"user_id\":1,\"prefs.theme\":1,\"tool_calls\":1}",
    ).unwrap(),
  )
  println("projected session: \{projected[0].to_json()}")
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
  let _ = notes.update_one(
    @lib.parse_json("{\"title\":\"ship doclet\"}").unwrap(),
    @lib.parse_json("{\"$addToSet\":{\"tags\":\"wasm\"}}").unwrap(),
  )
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
  let db = @lib.new_database("workbench")
  let tasks = db.collection("tasks")
  let _ = tasks.log_create_index(wal, ["owner", "status"])
  let _ = tasks.log_create_index(wal, ["external_id"], unique=true, sparse=true)
  let _ = tasks.log_insert_one(
    wal,
    @lib.parse_json(
      "{\"owner\":\"ada\",\"status\":\"open\",\"retries\":0,\"labels\":[\"p1\",\"backend\"]}",
    ).unwrap(),
  )
  let _ = tasks.log_upsert(
    wal,
    @lib.parse_json("{\"owner\":\"bo\",\"status\":\"open\"}").unwrap(),
    @lib.parse_json("{\"$set\":{\"retries\":0,\"labels\":[\"docs\"]}}").unwrap(),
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
  // Compact entire database snapshot & clear WAL
  db.checkpoint(storage, wal)
  let remaining = @lib.WalStorage::read_all(wal, "tasks").length()
  println("wal records after checkpoint: \{remaining}")
  let reloaded = @lib.recover_database(storage, wal, "workbench")
  let reloaded_tasks = reloaded.collection("tasks").count()
  println(
    "reloaded database: \{reloaded.count()} collections, \{reloaded_tasks} tasks",
  )
}

///|
fn scenario4_analytics() -> Unit {
  println("--- Scenario 4: Embedded analytics ---")
  let metrics = @lib.new_collection("metrics")
  let _ = metrics.create_unique_index(["day", "route"])
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/home\"}").unwrap(),
    @lib.parse_json("{\"$inc\":{\"hits\":1},\"$addToSet\":{\"tags\":\"web\"}}").unwrap(),
  )
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/home\"}").unwrap(),
    @lib.parse_json("{\"$inc\":{\"hits\":1},\"$addToSet\":{\"tags\":\"core\"}}").unwrap(),
  )
  let _ = metrics.upsert(
    @lib.parse_json("{\"day\":\"2026-12-24\",\"route\":\"/api\"}").unwrap(),
    @lib.parse_json("{\"$set\":{\"hits\":5},\"$addToSet\":{\"tags\":\"core\"}}").unwrap(),
  )
  for group in metrics.aggregate_group("day", "hits") {
    println("daily hits: \{group.to_json()}")
  }
  let top_tags = metrics.aggregate([
    @lib.parse_json("{\"$match\":{\"day\":\"2026-12-24\"}}").unwrap(),
    @lib.parse_json("{\"$unwind\":\"$tags\"}").unwrap(),
    @lib.parse_json("{\"$group\":{\"_id\":\"$tags\",\"count\":{\"$sum\":1}}}").unwrap(),
    @lib.parse_json("{\"$sort\":{\"count\":-1,\"_id\":1}}").unwrap(),
    @lib.parse_json("{\"$limit\":2}").unwrap(),
  ])
  for row in top_tags {
    println("top tag: \{row.to_json()}")
  }
  // New core features: distinct, $regex, $lookup, and Database::transaction
  let api_routes = metrics.distinct(
    "route",
    filter=@lib.parse_json(
      "{\"route\":{\"$regex\":\"^/api\",\"$options\":\"i\"}}",
    ).unwrap(),
  )
  println("distinct /api routes: \{@lib.Arr(api_routes).to_json()}")
  let shop = @lib.new_database("shop")
  let orders = shop.collection("orders")
  let users = shop.collection("users")
  let _ = users.insert_one(
    @lib.parse_json("{\"_id\":1,\"name\":\"Ada\"}").unwrap(),
  )
  let _ = orders.insert_one(
    @lib.parse_json("{\"item\":\"book\",\"uid\":1,\"qty\":2}").unwrap(),
  )
  let joined = shop.aggregate("orders", [
    @lib.parse_json(
      "{\"$lookup\":{\"from\":\"users\",\"localField\":\"uid\",\"foreignField\":\"_id\",\"as\":\"buyer\"}}",
    ).unwrap(),
    @lib.parse_json("{\"$project\":{\"_id\":0,\"item\":1,\"buyer.name\":1}}").unwrap(),
  ])
  println("lookup order: \{joined[0].to_json()}")
  let committed = shop.transaction(fn(tx) {
    let _ = tx
      .collection("orders")
      .insert_one(@lib.parse_json("{\"item\":\"temp\",\"uid\":1}").unwrap())
    false // roll back
  })
  println(
    "tx committed: \{committed}, orders after rollback: \{orders.count()}",
  )
}
