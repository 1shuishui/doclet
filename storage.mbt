///|
/// Persistence interface.
///
/// Doclet is in-memory first. A collection serializes to a JSON
/// snapshot (documents + index definitions); where the snapshot
/// lives is the caller's job through the Storage trait — a file on
/// native, localStorage/IndexedDB on js, a KV store on wasm.

///|
/// Caller-provided snapshot storage.
pub trait Storage {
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
    Some(root) => {
      let name = match root.get_field("name") {
        Some(Str(s)) => s
        _ => "collection"
      }
      let collection = new_collection(name)
      match root.get_field("nextId") {
        Some(Int(n)) => collection.next_id = n
        _ => ()
      }
      match root.get_field("docs") {
        Some(Arr(documents)) =>
          for document in documents {
            collection.docs.push(document)
          }
        _ => ()
      }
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
                  match def.get_field("unique") {
                    Some(Bool(true)) =>
                      ignore(collection.create_unique_index(fields))
                    _ => ignore(collection.create_index(fields))
                  }
                }
              }
              _ => ()
            }
          }
        _ => ()
      }
      Some(collection)
    }
    None => None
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
