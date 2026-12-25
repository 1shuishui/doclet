///|
/// Persistence interface.
///
/// Doclet is in-memory first. A collection serializes to a JSON
/// snapshot (documents + index definitions) and can optionally
/// append incremental JSON operation records to a caller-provided
/// WalStorage backend — a file on native, localStorage/IndexedDB
/// on js, or a KV store on wasm.

///|
/// Caller-provided snapshot storage.
pub(open) trait Storage {
  fn save(Self, String, String) -> Unit // key, snapshot text
  fn load(Self, String) -> String? // key
}

///|
/// In-memory Storage implementation (tests, demos, ephemeral use).
pub struct MemoryStorage {
  entries : Array[(String, String)]
}

///|
/// Create empty in-memory storage.
pub fn new_memory_storage() -> MemoryStorage {
  { entries: [], }
}

///|
pub impl Storage for MemoryStorage with fn save(self, key, snapshot) {
  let mut replaced = false
  for i = 0; i < self.entries.length(); i = i + 1 {
    if self.entries[i].0 == key {
      self.entries[i] = (key, snapshot)
      replaced = true
    }
  }
  if !replaced {
    self.entries.push((key, snapshot))
  }
}

///|
pub impl Storage for MemoryStorage with fn load(self, key) {
  let mut found : String? = None
  for pair in self.entries {
    if pair.0 == key {
      found = Some(pair.1)
    }
  }
  found
}

///|
/// Caller-provided write-ahead log (WAL) storage for incremental
/// durability. Each record is a single-line JSON string.
pub(open) trait WalStorage {
  fn append(Self, String, String) -> Unit // key, record line
  fn read_all(Self, String) -> Array[String] // key
  fn clear(Self, String) -> Unit // key
}

///|
/// In-memory WalStorage implementation (tests, demos, ephemeral use).
pub struct MemoryWalStorage {
  entries : Array[(String, Array[String])]
}

///|
/// Create empty in-memory WAL storage.
pub fn new_memory_wal_storage() -> MemoryWalStorage {
  { entries: [], }
}

///|
pub impl WalStorage for MemoryWalStorage with fn append(self, key, record) {
  for i = 0; i < self.entries.length(); i = i + 1 {
    if self.entries[i].0 == key {
      self.entries[i].1.push(record)
      return
    }
  }
  self.entries.push((key, [record]))
}

///|
pub impl WalStorage for MemoryWalStorage with fn read_all(self, key) {
  for pair in self.entries {
    if pair.0 == key {
      return pair.1.copy()
    }
  }
  []
}

///|
pub impl WalStorage for MemoryWalStorage with fn clear(self, key) {
  for i = 0; i < self.entries.length(); i = i + 1 {
    if self.entries[i].0 == key {
      let _ = self.entries.remove(i)
      return
    }
  }
}

///|
/// Serialize a collection to a JSON snapshot.
pub fn Collection::snapshot(self : Collection) -> String {
  let index_defs : Array[Value] = []
  for index in self.indexes {
    let fields : Array[Value] = []
    for field in index.fields {
      fields.push(Str(field))
    }
    index_defs.push(
      Doc([
        ("name", Str(index.name)),
        ("fields", Arr(fields)),
        ("unique", Bool(index.unique)),
      ]),
    )
  }
  Doc([
    ("name", Str(self.name)),
    ("nextId", Int(self.next_id)),
    ("indexes", Arr(index_defs)),
    ("docs", Arr(self.docs.copy())),
  ]).to_json()
}

///|
/// Restore a collection from a JSON snapshot.
pub fn restore_collection(snapshot : String) -> Collection? {
  match parse_json(snapshot) {
    Some(Doc(_) as root) => {
      let name = match root.get_field("name") {
        Some(Str(s)) => s
        _ => "collection"
      }
      let collection = new_collection(name)
      match root.get_field("nextId") {
        Some(Int(n)) => if n >= 1 { collection.next_id = n }
        _ => ()
      }
      match root.get_field("docs") {
        Some(Arr(documents)) =>
          for document in documents {
            collection.docs.push(document)
            match document.get_field("_id") {
              Some(Int(id)) =>
                if id >= collection.next_id && id < 2147483647 {
                  collection.next_id = id + 1
                }
              _ => ()
            }
          }
        _ => ()
      }
      rebuild_id_index(collection)
      match root.get_field("indexes") {
        Some(Arr(defs)) =>
          for def in defs {
            match def.get_field("fields") {
              Some(Arr(field_values)) => {
                let fields : Array[String] = []
                for fv in field_values {
                  match fv {
                    Str(s) => fields.push(s)
                    _ => ()
                  }
                }
                if fields.length() > 0 {
                  let saved_name = match def.get_field("name") {
                    Some(Str(s)) => s
                    _ => ""
                  }
                  let unique = match def.get_field("unique") {
                    Some(Bool(true)) => true
                    _ => false
                  }
                  ignore(
                    create_index_named(collection, fields, saved_name, unique),
                  )
                }
              }
              _ => ()
            }
          }
        _ => ()
      }
      Some(collection)
    }
    _ => None
  }
}

///|
/// Save a collection snapshot through a Storage backend.
pub fn[S : Storage] Collection::save_to(self : Collection, storage : S) -> Unit {
  storage.save(self.name, self.snapshot())
}

///|
/// Load a collection snapshot from a Storage backend.
pub fn[S : Storage] load_from(storage : S, name : String) -> Collection? {
  match storage.load(name) {
    Some(snapshot) => restore_collection(snapshot)
    None => None
  }
}

///|
/// Insert one document and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_insert_one(
  self : Collection,
  wal : W,
  document : Value,
) -> Value? {
  match self.try_insert_one(document) {
    Some(stored) => {
      wal.append(
        self.name,
        Doc([("op", Str("insert")), ("doc", stored)]).to_json(),
      )
      Some(stored)
    }
    None => None
  }
}

///|
/// Update the first matching document and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_update_one(
  self : Collection,
  wal : W,
  filter : Value,
  update : Value,
) -> Int32 {
  let n = self.update_one(filter, update)
  if n == 1 {
    wal.append(
      self.name,
      Doc([("op", Str("update_one")), ("filter", filter), ("update", update)]).to_json(),
    )
  }
  n
}

///|
/// Update all matching documents and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_update_many(
  self : Collection,
  wal : W,
  filter : Value,
  update : Value,
) -> Int32 {
  let n = self.update_many(filter, update)
  if n > 0 {
    wal.append(
      self.name,
      Doc([("op", Str("update_many")), ("filter", filter), ("update", update)]).to_json(),
    )
  }
  n
}

///|
/// Delete the first matching document and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_delete_one(
  self : Collection,
  wal : W,
  filter : Value,
) -> Int32 {
  let n = self.delete_one(filter)
  if n == 1 {
    wal.append(
      self.name,
      Doc([("op", Str("delete_one")), ("filter", filter)]).to_json(),
    )
  }
  n
}

///|
/// Delete all matching documents and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_delete_many(
  self : Collection,
  wal : W,
  filter : Value,
) -> Int32 {
  let n = self.delete_many(filter)
  if n > 0 {
    wal.append(
      self.name,
      Doc([("op", Str("delete_many")), ("filter", filter)]).to_json(),
    )
  }
  n
}

///|
/// Create an index (optionally unique) and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_create_index(
  self : Collection,
  wal : W,
  fields : Array[String],
  unique~ : Bool = false,
) -> String {
  let name = if unique {
    self.create_unique_index(fields)
  } else {
    self.create_index(fields)
  }
  if name != "" {
    let field_vals : Array[Value] = []
    for field in fields {
      field_vals.push(Str(field))
    }
    wal.append(
      self.name,
      Doc([
        ("op", Str("create_index")),
        ("fields", Arr(field_vals)),
        ("unique", Bool(unique)),
      ]).to_json(),
    )
  }
  name
}

///|
/// Drop an index by name and append a WAL record on success.
pub fn[W : WalStorage] Collection::log_drop_index(
  self : Collection,
  wal : W,
  name : String,
) -> Bool {
  let dropped = self.drop_index(name)
  if dropped {
    wal.append(
      self.name,
      Doc([("op", Str("drop_index")), ("name", Str(name))]).to_json(),
    )
  }
  dropped
}

///|
/// Replay JSON WAL records onto the collection in order, advancing
/// next_id past any replayed integer _id. Malformed or unknown
/// records are skipped safely. Returns the number of applied records.
pub fn Collection::replay_wal(
  self : Collection,
  records : Array[String],
) -> Int32 {
  let mut applied = 0
  for line in records {
    match parse_json(line) {
      Some(entry) =>
        match entry.get_field("op") {
          Some(Str("insert")) =>
            match entry.get_field("doc") {
              Some(document) =>
                match self.try_insert_one(document) {
                  Some(_) => applied = applied + 1
                  None => ()
                }
              None => ()
            }
          Some(Str("update_one")) =>
            match (entry.get_field("filter"), entry.get_field("update")) {
              (Some(filter), Some(update)) =>
                if self.update_one(filter, update) > 0 {
                  applied = applied + 1
                }
              _ => ()
            }
          Some(Str("update_many")) =>
            match (entry.get_field("filter"), entry.get_field("update")) {
              (Some(filter), Some(update)) =>
                if self.update_many(filter, update) > 0 {
                  applied = applied + 1
                }
              _ => ()
            }
          Some(Str("delete_one")) =>
            match entry.get_field("filter") {
              Some(filter) =>
                if self.delete_one(filter) > 0 {
                  applied = applied + 1
                }
              None => ()
            }
          Some(Str("delete_many")) =>
            match entry.get_field("filter") {
              Some(filter) =>
                if self.delete_many(filter) > 0 {
                  applied = applied + 1
                }
              None => ()
            }
          Some(Str("create_index")) =>
            match entry.get_field("fields") {
              Some(Arr(field_values)) => {
                let fields : Array[String] = []
                for fv in field_values {
                  match fv {
                    Str(s) => fields.push(s)
                    _ => ()
                  }
                }
                if fields.length() > 0 {
                  let unique = match entry.get_field("unique") {
                    Some(Bool(b)) => b
                    _ => false
                  }
                  let name = if unique {
                    self.create_unique_index(fields)
                  } else {
                    self.create_index(fields)
                  }
                  if name != "" {
                    applied = applied + 1
                  }
                }
              }
              _ => ()
            }
          Some(Str("drop_index")) =>
            match entry.get_field("name") {
              Some(Str(name)) =>
                if self.drop_index(name) {
                  applied = applied + 1
                }
              _ => ()
            }
          _ => ()
        }
      None => ()
    }
  }
  applied
}

///|
/// Persist a full snapshot and clear the WAL for this collection.
pub fn[S : Storage, W : WalStorage] Collection::checkpoint(
  self : Collection,
  storage : S,
  wal : W,
) -> Unit {
  self.save_to(storage)
  wal.clear(self.name)
}

///|
/// Recover a collection by loading its latest snapshot (if any)
/// and replaying any subsequent WAL records.
pub fn[S : Storage, W : WalStorage] recover_collection(
  storage : S,
  wal : W,
  name : String,
) -> Collection {
  let collection = match load_from(storage, name) {
    Some(c) => c
    None => new_collection(name)
  }
  let _ = collection.replay_wal(wal.read_all(name))
  collection
}
