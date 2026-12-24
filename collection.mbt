///|
/// Collection: CRUD, single-field and compound indexes, and the
/// query planner.
///
/// Indexes keep entries sorted by key tuple; compound indexes
/// follow the leftmost-prefix rule. The planner picks an index
/// when the filter constrains a leftmost prefix with equality
/// (optionally followed by one range field), otherwise it falls
/// back to COLLSCAN. explain() reports the chosen plan with
/// keys/docs examined counters, MongoDB-style.

///|
/// One index entry: key tuple + document position.
pub struct IndexEntry {
  keys : Array[Value]
  doc_index : Int32
}

///|
/// A named index over one or more field paths.
pub struct Index {
  name : String
  fields : Array[String]
  unique : Bool
  mut entries : Array[IndexEntry]
}

///|
/// A collection of documents with its indexes.
pub struct Collection {
  name : String
  mut docs : Array[Value]
  indexes : Array[Index]
  mut next_id : Int32
}

///|
/// Create an empty collection.
pub fn new_collection(name : String) -> Collection {
  { name, docs: [], indexes: [], next_id: 1, }
}

///|
/// Number of documents.
pub fn Collection::count(self : Collection) -> Int32 {
  self.docs.length()
}

///|
/// Insert a document; assigns an auto _id when missing. Returns
/// the stored document, or Null when a unique index (or _id)
/// conflict rejects it. Use try_insert_one to distinguish.
pub fn Collection::insert_one(self : Collection, document : Value) -> Value {
  match self.try_insert_one(document) {
    Some(stored) => stored
    None => Null
  }
}

///|
/// Insert if no unique index / _id conflict; None on conflict
/// (nothing is stored).
pub fn Collection::try_insert_one(
  self : Collection,
  document : Value,
) -> Value? {
  let stored = match document.get_field("_id") {
    Some(_) => document
    None => {
      let with_id = document.set_path("_id", Int(self.next_id))
      self.next_id = self.next_id + 1
      with_id
    }
  }
  if self.unique_conflict(stored, -1) {
    return None
  }
  self.docs.push(stored)
  let position = self.docs.length() - 1
  for index in self.indexes {
    index_add(index, stored, position)
  }
  Some(stored)
}

///|
/// Would storing this document violate a unique index or _id?
/// except_position skips one existing document (for updates).
pub fn Collection::unique_conflict(
  self : Collection,
  document : Value,
  except_position : Int32,
) -> Bool {
  let id = document.get_field("_id")
  for i = 0; i < self.docs.length(); i = i + 1 {
    if i != except_position {
      match (id, self.docs[i].get_field("_id")) {
        (Some(a), Some(b)) => if values_equal(a, b) { return true }
        _ => ()
      }
      for index in self.indexes {
        if index.unique &&
          compare_key_tuples(
            index_keys(index, document),
            index_keys(index, self.docs[i]),
          ) ==
          0 {
          return true
        }
      }
    }
  }
  false
}

///|
/// Insert many documents; returns how many were inserted.
pub fn Collection::insert_many(
  self : Collection,
  documents : Array[Value],
) -> Int32 {
  for document in documents {
    let _ = self.insert_one(document)
  }
  documents.length()
}

///|
/// Create an index over the given field paths (one field =
/// single-field index, several = compound). Returns the index
/// name, e.g. "age_1" or "city_1_age_1".
pub fn Collection::create_index(
  self : Collection,
  fields : Array[String],
) -> String {
  let mut name = ""
  for i = 0; i < fields.length(); i = i + 1 {
    if i > 0 {
      name = name + "_"
    }
    name = name + fields[i] + "_1"
  }
  let index : Index = {
    name,
    fields: fields.copy(),
    unique: false,
    entries: [],
  }
  for i = 0; i < self.docs.length(); i = i + 1 {
    index_add(index, self.docs[i], i)
  }
  self.indexes.push(index)
  name
}

///|
/// Names of existing indexes.
pub fn Collection::index_names(self : Collection) -> Array[String] {
  let names : Array[String] = []
  for index in self.indexes {
    names.push(index.name)
  }
  names
}

///|
fn index_keys(index : Index, document : Value) -> Array[Value] {
  let keys : Array[Value] = []
  for field in index.fields {
    match document.get_path(field) {
      Some(v) => keys.push(v)
      None => keys.push(Null)
    }
  }
  keys
}

///|
fn compare_key_tuples(a : Array[Value], b : Array[Value]) -> Int32 {
  let mut result = 0
  let mut i = 0
  while result == 0 && i < a.length() && i < b.length() {
    result = compare_values(a[i], b[i])
    i = i + 1
  }
  result
}

///|
fn index_add(index : Index, document : Value, position : Int32) -> Unit {
  let entry : IndexEntry = {
    keys: index_keys(index, document),
    doc_index: position,
  }
  // insertion into sorted position (stable for equal keys)
  let mut at = index.entries.length()
  let mut i = 0
  let mut placed = false
  while i < index.entries.length() && !placed {
    if compare_key_tuples(entry.keys, index.entries[i].keys) < 0 {
      at = i
      placed = true
    }
    i = i + 1
  }
  let next : Array[IndexEntry] = []
  for j = 0; j < index.entries.length(); j = j + 1 {
    if j == at {
      next.push(entry)
    }
    next.push(index.entries[j])
  }
  if at == index.entries.length() {
    next.push(entry)
  }
  index.entries = next
}

///|
fn rebuild_indexes(self : Collection) -> Unit {
  for index in self.indexes {
    index.entries = []
    for i = 0; i < self.docs.length(); i = i + 1 {
      index_add(index, self.docs[i], i)
    }
  }
}

///|
/// Find all documents matching a filter (planner-accelerated).
pub fn Collection::find(self : Collection, filter : Value) -> Array[Value] {
  self.explain(filter).results
}

///|
/// First matching document, if any.
pub fn Collection::find_one(self : Collection, filter : Value) -> Value? {
  let found = self.find(filter)
  if found.length() > 0 {
    Some(found[0])
  } else {
    None
  }
}

///|
/// Count matching documents.
pub fn Collection::count_documents(self : Collection, filter : Value) -> Int32 {
  self.find(filter).length()
}

///|
/// Update the first matching document; returns 1 if updated.
pub fn Collection::update_one(
  self : Collection,
  filter : Value,
  update : Value,
) -> Int32 {
  let mut updated = 0
  let mut i = 0
  while i < self.docs.length() && updated == 0 {
    if matches(self.docs[i], filter) {
      self.docs[i] = apply_update(self.docs[i], update)
      updated = 1
    }
    i = i + 1
  }
  if updated == 1 {
    rebuild_indexes(self)
  }
  updated
}

///|
/// Update all matching documents; returns how many.
pub fn Collection::update_many(
  self : Collection,
  filter : Value,
  update : Value,
) -> Int32 {
  let mut updated = 0
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      self.docs[i] = apply_update(self.docs[i], update)
      updated = updated + 1
    }
  }
  if updated > 0 {
    rebuild_indexes(self)
  }
  updated
}

///|
/// Delete all matching documents; returns how many.
pub fn Collection::delete_many(self : Collection, filter : Value) -> Int32 {
  let kept : Array[Value] = []
  let mut removed = 0
  for document in self.docs {
    if matches(document, filter) {
      removed = removed + 1
    } else {
      kept.push(document)
    }
  }
  self.docs = kept
  if removed > 0 {
    rebuild_indexes(self)
  }
  removed
}

///|
/// Query plan report, MongoDB explain() style.
pub(all) struct Explain {
  stage : String // "COLLSCAN" or "IXSCAN"
  index_name : String // "" for COLLSCAN
  keys_examined : Int32
  docs_examined : Int32
  n_returned : Int32
  results : Array[Value]
}

///|
/// Render an explain report as JSON.
pub fn Explain::to_json(self : Explain) -> String {
  let report = Doc([
    ("stage", Str(self.stage)),
    ("indexName", Str(self.index_name)),
    ("keysExamined", Int(self.keys_examined)),
    ("docsExamined", Int(self.docs_examined)),
    ("nReturned", Int(self.n_returned)),
  ])
  report.to_json()
}

///|
/// A usable index prefix extracted from a filter: equality values
/// for leading fields, plus an optional range on the next field.
pub struct IndexProbe {
  index : Index
  equalities : Array[Value]
  range_op : String // "" when absent
  range_value : Value
}

///|
fn probe_index(index : Index, filter : Value) -> IndexProbe? {
  let equalities : Array[Value] = []
  let mut range_op = ""
  let mut range_value = Null
  let mut i = 0
  let mut stopped = false
  while i < index.fields.length() && !stopped {
    match filter.get_field(index.fields[i]) {
      None => stopped = true
      Some(condition) =>
        if is_operator_doc(condition) {
          match condition.get_field("$eq") {
            Some(v) => equalities.push(v)
            None => {
              // first range operator wins, then stop (prefix rule)
              let ops = ["$gt", "$gte", "$lt", "$lte"]
              let mut found = false
              for op in ops {
                if !found {
                  match condition.get_field(op) {
                    Some(v) => {
                      range_op = op
                      range_value = v
                      found = true
                    }
                    None => ()
                  }
                }
              }
              stopped = true
            }
          }
        } else {
          equalities.push(condition)
        }
    }
    i = i + 1
  }
  if equalities.length() == 0 && range_op == "" {
    None
  } else {
    Some({ index, equalities, range_op, range_value, })
  }
}

///|
fn probe_matches_entry(probe : IndexProbe, entry : IndexEntry) -> Bool {
  let mut ok = true
  for i = 0; i < probe.equalities.length(); i = i + 1 {
    if !values_equal(entry.keys[i], probe.equalities[i]) {
      ok = false
    }
  }
  if ok && probe.range_op != "" {
    let at = probe.equalities.length()
    if at < entry.keys.length() {
      let cmp = compare_values(entry.keys[at], probe.range_value)
      ok = if probe.range_op == "$gt" {
        cmp > 0
      } else if probe.range_op == "$gte" {
        cmp >= 0
      } else if probe.range_op == "$lt" {
        cmp < 0
      } else {
        cmp <= 0
      }
    }
  }
  ok
}

///|
/// Run a query and report the plan. The planner prefers the index
/// with the longest usable leftmost prefix.
pub fn Collection::explain(self : Collection, filter : Value) -> Explain {
  let mut best : IndexProbe? = None
  let mut best_score = 0
  for index in self.indexes {
    match probe_index(index, filter) {
      Some(probe) => {
        let score = probe.equalities.length() * 2 +
          (if probe.range_op == "" { 0 } else { 1 })
        if score > best_score {
          best_score = score
          best = Some(probe)
        }
      }
      None => ()
    }
  }
  match best {
    None => {
      let results : Array[Value] = []
      for document in self.docs {
        if matches(document, filter) {
          results.push(document)
        }
      }
      {
        stage: "COLLSCAN",
        index_name: "",
        keys_examined: 0,
        docs_examined: self.docs.length(),
        n_returned: results.length(),
        results,
      }
    }
    Some(probe) => {
      let results : Array[Value] = []
      let mut keys_examined = 0
      let mut docs_examined = 0
      for entry in probe.index.entries {
        keys_examined = keys_examined + 1
        if probe_matches_entry(probe, entry) {
          docs_examined = docs_examined + 1
          let document = self.docs[entry.doc_index]
          if matches(document, filter) {
            results.push(document)
          }
        }
      }
      {
        stage: "IXSCAN",
        index_name: probe.index.name,
        keys_examined,
        docs_examined,
        n_returned: results.length(),
        results,
      }
    }
  }
}

///|
/// Options for find_with_options: sort by one field path
/// (ascending unless sort_desc), then skip, then limit
/// (limit <= 0 means no limit). Empty sort_field keeps
/// insertion/planner order.
pub(all) struct FindOptions {
  sort_field : String
  sort_desc : Bool
  skip : Int32
  limit : Int32
}

///|
pub fn default_find_options() -> FindOptions {
  { sort_field: "", sort_desc: false, skip: 0, limit: 0, }
}

///|
/// Find with sort/skip/limit applied after filtering. Sorting is
/// stable and uses the cross-type total order; missing fields
/// sort as Null.
pub fn Collection::find_with_options(
  self : Collection,
  filter : Value,
  options : FindOptions,
) -> Array[Value] {
  let results = self.find(filter)
  if options.sort_field.length() > 0 {
    for i = 1; i < results.length(); i = i + 1 {
      let mut j = i
      while j > 0 {
        let a = match results[j].get_path(options.sort_field) {
          Some(v) => v
          None => Null
        }
        let b = match results[j - 1].get_path(options.sort_field) {
          Some(v) => v
          None => Null
        }
        let cmp = compare_values(a, b)
        let swap = if options.sort_desc { cmp > 0 } else { cmp < 0 }
        if swap {
          let tmp = results[j]
          results[j] = results[j - 1]
          results[j - 1] = tmp
          j = j - 1
        } else {
          j = 0
        }
      }
    }
  }
  let out : Array[Value] = []
  for i = 0; i < results.length(); i = i + 1 {
    if i >= options.skip && (options.limit <= 0 || out.length() < options.limit) {
      out.push(results[i])
    }
  }
  out
}

///|
/// Create a unique index. Returns the index name, or "" without
/// creating anything when existing documents already violate
/// uniqueness. Later inserts violating it are rejected
/// (try_insert_one returns None, insert_one returns Null).
pub fn Collection::create_unique_index(
  self : Collection,
  fields : Array[String],
) -> String {
  let probe : Index = {
    name: "",
    fields: fields.copy(),
    unique: true,
    entries: [],
  }
  for i = 0; i < self.docs.length(); i = i + 1 {
    for j = i + 1; j < self.docs.length(); j = j + 1 {
      if compare_key_tuples(
          index_keys(probe, self.docs[i]),
          index_keys(probe, self.docs[j]),
        ) ==
        0 {
        return ""
      }
    }
  }
  let name = self.create_index(fields)
  for index in self.indexes {
    if index.name == name {
      // Index is a struct with a mut field; rebuild with unique set
      let at = self.indexes.length() - 1
      self.indexes[at] = {
        name: index.name,
        fields: index.fields,
        unique: true,
        entries: index.entries,
      }
    }
  }
  name
}

///|
/// Update the first match, or insert a new document built from
/// the filter's equality fields with the update applied
/// (MongoDB upsert semantics, simplified). Returns "updated",
/// "inserted", or "conflict" when a unique index rejects the
/// insert.
pub fn Collection::upsert(
  self : Collection,
  filter : Value,
  update : Value,
) -> String {
  if self.update_one(filter, update) == 1 {
    return "updated"
  }
  let mut seed = Doc([])
  match filter {
    Doc(conditions) =>
      for pair in conditions {
        let chars = pair.0.to_array()
        if chars.length() > 0 && chars[0] != '$' {
          match pair.1 {
            Doc(_) => ()
            _ => seed = seed.set_path(pair.0, pair.1)
          }
        }
      }
    _ => ()
  }
  let document = apply_update(seed, update)
  match self.try_insert_one(document) {
    Some(_) => "inserted"
    None => "conflict"
  }
}

///|
/// Minimal aggregation: group documents by a field path and
/// compute count, plus sum/avg of a numeric field when
/// value_field is non-empty. Returns one document per group,
/// {_id: <key>, count: n, sum: s, avg: a}, sorted by group key
/// in the cross-type total order. Missing group field groups
/// under Null; non-numeric values count but do not add to sum.
pub fn Collection::aggregate_group(
  self : Collection,
  group_field : String,
  value_field : String,
) -> Array[Value] {
  let keys : Array[Value] = []
  let counts : Array[Int32] = []
  let sums : Array[Double] = []
  let numeric_counts : Array[Int32] = []
  for document in self.docs {
    let key = match document.get_path(group_field) {
      Some(v) => v
      None => Null
    }
    let mut at = -1
    for i = 0; i < keys.length(); i = i + 1 {
      if values_equal(keys[i], key) {
        at = i
      }
    }
    if at < 0 {
      keys.push(key)
      counts.push(0)
      sums.push(0.0)
      numeric_counts.push(0)
      at = keys.length() - 1
    }
    counts[at] = counts[at] + 1
    if value_field.length() > 0 {
      match document.get_path(value_field) {
        Some(v) =>
          match v.as_double() {
            Some(d) => {
              sums[at] = sums[at] + d
              numeric_counts[at] = numeric_counts[at] + 1
            }
            None => ()
          }
        None => ()
      }
    }
  }
  let order : Array[Int32] = []
  for i = 0; i < keys.length(); i = i + 1 {
    order.push(i)
  }
  for i = 1; i < order.length(); i = i + 1 {
    let mut j = i
    while j > 0 && compare_values(keys[order[j]], keys[order[j - 1]]) < 0 {
      let tmp = order[j]
      order[j] = order[j - 1]
      order[j - 1] = tmp
      j = j - 1
    }
  }
  let out : Array[Value] = []
  for idx in order {
    let fields : Array[(String, Value)] = [
      ("_id", keys[idx]),
      ("count", Int(counts[idx])),
    ]
    if value_field.length() > 0 {
      fields.push(("sum", Double(sums[idx])))
      let avg = if numeric_counts[idx] > 0 {
        sums[idx] / numeric_counts[idx].to_double()
      } else {
        0.0
      }
      fields.push(("avg", Double(avg)))
    }
    out.push(Doc(fields))
  }
  out
}
