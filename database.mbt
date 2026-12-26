///|
/// Multi-collection database container.
///
/// Groups named collections behind a single snapshot/restore and
/// checkpoint/recovery API while keeping each collection's indexes
/// and WAL streams isolated by collection name.

///|
/// A database managing multiple named collections.
pub struct Database {
  name : String
  collections : Array[Collection]
  dropped_collections : Array[String]
}

///|
/// Create an empty database.
pub fn new_database(name : String) -> Database {
  { name, collections: [], dropped_collections: [], }
}

///|
/// Number of registered collections.
pub fn Database::count(self : Database) -> Int32 {
  self.collections.length()
}

///|
/// Names of registered collections in creation order.
pub fn Database::collection_names(self : Database) -> Array[String] {
  let names : Array[String] = []
  for col in self.collections {
    names.push(col.name)
  }
  names
}

///|
/// Does a collection with this name exist?
pub fn Database::has_collection(self : Database, name : String) -> Bool {
  self.get_collection(name) is Some(_)
}

///|
/// Look up an existing collection by name.
pub fn Database::get_collection(self : Database, name : String) -> Collection? {
  for col in self.collections {
    if col.name == name {
      return Some(col)
    }
  }
  None
}

///|
/// Get an existing collection or create and register a new one.
pub fn Database::collection(self : Database, name : String) -> Collection {
  match self.get_collection(name) {
    Some(col) => col
    None => {
      let col = new_collection(name)
      self.collections.push(col)
      col
    }
  }
}

///|
/// Remove a collection by name. Returns true if it existed.
pub fn Database::drop_collection(self : Database, name : String) -> Bool {
  for i = 0; i < self.collections.length(); i = i + 1 {
    if self.collections[i].name == name {
      let _ = self.collections.remove(i)
      let mut seen = false
      for d in self.dropped_collections {
        if d == name {
          seen = true
          break
        }
      }
      if !seen {
        self.dropped_collections.push(name)
      }
      return true
    }
  }
  false
}

///|
/// Serialize the entire database (all collections, docs, indexes, and
/// nextId counters) to a single JSON snapshot.
pub fn Database::snapshot(self : Database) -> String {
  let cols : Array[Value] = []
  for col in self.collections {
    cols.push(collection_to_value(col))
  }
  Doc([("name", Str(self.name)), ("collections", Arr(cols))]).to_json()
}

///|
/// Restore a database from a JSON snapshot. Duplicate collection names
/// keep the last entry. Returns None for malformed or non-object JSON.
pub fn restore_database(snapshot : String) -> Database? {
  match parse_json(snapshot) {
    Some(Doc(_) as root) => {
      let name = match root.get_field("name") {
        Some(Str(s)) => s
        _ => "database"
      }
      let db = new_database(name)
      match root.get_field("collections") {
        Some(Arr(entries)) =>
          for entry in entries {
            match collection_from_value(entry) {
              Some(col) => {
                let mut replaced = false
                for i = 0; i < db.collections.length(); i = i + 1 {
                  if db.collections[i].name == col.name {
                    db.collections[i] = col
                    replaced = true
                    break
                  }
                }
                if !replaced {
                  db.collections.push(col)
                }
              }
              None => ()
            }
          }
        _ => ()
      }
      Some(db)
    }
    _ => None
  }
}

///|
/// Save a database snapshot through a Storage backend.
pub fn[S : Storage] Database::save_to(self : Database, storage : S) -> Unit {
  storage.save(self.name, self.snapshot())
}

///|
/// Load a database snapshot from a Storage backend.
pub fn[S : Storage] load_database_from(storage : S, name : String) -> Database? {
  match storage.load(name) {
    Some(snapshot) => restore_database(snapshot)
    None => None
  }
}

///|
/// Persist a full database snapshot and clear the WAL stream of every
/// registered collection.
pub fn[S : Storage, W : WalStorage] Database::checkpoint(
  self : Database,
  storage : S,
  wal : W,
) -> Unit {
  self.save_to(storage)
  for col in self.collections {
    wal.clear(col.name)
  }
  for dropped_name in self.dropped_collections {
    wal.clear(dropped_name)
  }
  self.dropped_collections.clear()
}

///|
/// Recover a database by loading its latest snapshot (if any) and
/// replaying each registered collection's WAL records.
pub fn[S : Storage, W : WalStorage] recover_database(
  storage : S,
  wal : W,
  name : String,
) -> Database {
  let db = match load_database_from(storage, name) {
    Some(loaded) => loaded
    None => new_database(name)
  }
  for col in db.collections {
    let _ = col.replay_wal(wal.read_all(col.name))
  }
  db
}

///|
/// Execute an aggregation pipeline against a named collection in this
/// database, enabling cross-collection $lookup stages. Returns [] if
/// the collection does not exist.
pub fn Database::aggregate(
  self : Database,
  collection_name : String,
  pipeline : Array[Value],
) -> Array[Value] {
  match self.get_collection(collection_name) {
    Some(col) => run_aggregate(col, pipeline, Some(self))
    None => []
  }
}

///|
/// Execute a multi-collection callback inside an atomic transaction.
/// Returning true commits; returning false rolls back every collection's
/// documents, indexes, next_id counters, membership, and dropped list.
pub fn Database::transaction(
  self : Database,
  body : (Database) -> Bool,
) -> Bool {
  let saved_cols : Array[(Collection, CollectionRollback)] = []
  for col in self.collections {
    saved_cols.push((col, capture_collection_rollback(col)))
  }
  let saved_dropped = self.dropped_collections.copy()
  if body(self) {
    true
  } else {
    self.collections.clear()
    for entry in saved_cols {
      restore_collection_rollback(entry.0, entry.1)
      self.collections.push(entry.0)
    }
    self.dropped_collections.clear()
    for d in saved_dropped {
      self.dropped_collections.push(d)
    }
    false
  }
}
