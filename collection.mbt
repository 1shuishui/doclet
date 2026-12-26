///|
/// Collection: CRUD, single-field and compound indexes, and the
/// query planner.
///
/// Indexes keep entries sorted by key tuple (supporting multikey
/// array fields); compound indexes follow the leftmost-prefix rule.
/// The planner picks an index when the filter (including flattened
/// top-level $and clauses) constrains a leftmost prefix with equality,
/// optionally followed by a bounded range ($gt/$gte/$lt/$lte) or $in,
/// and executes a binary-search range scan (IXSCAN); otherwise it
/// falls back to COLLSCAN. explain() reports the chosen plan with
/// keys/docs examined counters, MongoDB-style.

///|
let max_multikey_tuples : Int32 = 1024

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
  sparse : Bool
  mut is_multikey : Bool
  mut multikey_overflow : Bool
  mut entries : Array[IndexEntry]
}

///|
/// A collection of documents with its indexes.
pub struct Collection {
  name : String
  mut docs : Array[Value]
  indexes : Array[Index]
  mut next_id : Int32
  mut id_entries : Array[IndexEntry]
}

///|
/// Create an empty collection.
pub fn new_collection(name : String) -> Collection {
  { name, docs: [], indexes: [], next_id: 1, id_entries: [], }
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
fn id_exists(entries : Array[IndexEntry], id : Value) -> Bool {
  let key = [id]
  lower_bound_prefix(entries, key) < upper_bound_prefix(entries, key)
}

///|
fn bump_next_id(self : Collection, doc : Value) -> Unit {
  match doc.get_field("_id") {
    Some(Int(id)) =>
      if id >= self.next_id && id < 2147483647 {
        self.next_id = id + 1
      }
    _ => ()
  }
}

///|
/// Insert if no unique index / _id conflict; None on conflict
/// (nothing is stored).
pub fn Collection::try_insert_one(
  self : Collection,
  document : Value,
) -> Value? {
  let assigned_auto_id = document.get_field("_id") is None
  let mut cand = 0
  let stored = if assigned_auto_id {
    cand = if self.next_id < 1 { 1 } else { self.next_id }
    while cand < 2147483647 && id_exists(self.id_entries, Int(cand)) {
      cand = cand + 1
    }
    document.set_path("_id", Int(cand))
  } else {
    document
  }
  if self.unique_conflict(stored, -1) {
    return None
  }
  if assigned_auto_id {
    if cand < 2147483647 {
      self.next_id = cand + 1
    }
  } else {
    bump_next_id(self, stored)
  }
  self.docs.push(stored)
  let position = self.docs.length() - 1
  match stored.get_field("_id") {
    Some(id) =>
      index_add_entry(self.id_entries, { keys: [id], doc_index: position, })
    None => ()
  }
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
  match document.get_field("_id") {
    Some(id) => {
      let key = [id]
      let lo = lower_bound_prefix(self.id_entries, key)
      let hi = upper_bound_prefix(self.id_entries, key)
      for i = lo; i < hi; i = i + 1 {
        if self.id_entries[i].doc_index != except_position {
          return true
        }
      }
    }
    None => ()
  }
  for index in self.indexes {
    if index.unique {
      if index.sparse && doc_all_fields_missing(index, document) {
        continue
      }
      let (tuples, overflow) = index_key_tuples(index, document)
      if overflow || index.multikey_overflow {
        if unique_conflict_linear(self.docs, index, document, except_position) {
          return true
        }
      } else {
        for tuple in tuples {
          let lo = lower_bound_prefix(index.entries, tuple)
          let hi = upper_bound_prefix(index.entries, tuple)
          for i = lo; i < hi; i = i + 1 {
            if index.entries[i].doc_index != except_position {
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
fn doc_all_fields_missing(index : Index, document : Value) -> Bool {
  for field in index.fields {
    if document.get_path(field) is Some(_) {
      return false
    }
  }
  true
}

///|
fn sorted_value_candidates(v : Value?) -> Array[Value] {
  let cands = value_candidates(v)
  if cands.length() > 1 {
    cands.sort_by(compare_values)
  }
  cands
}

///|
fn sorted_candidates_intersect(a : Array[Value], b : Array[Value]) -> Bool {
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    let cmp = compare_values(a[i], b[j])
    if cmp == 0 {
      return true
    } else if cmp < 0 {
      i = i + 1
    } else {
      j = j + 1
    }
  }
  false
}

///|
fn doc_sorted_candidates(
  index : Index,
  document : Value,
) -> Array[Array[Value]] {
  let out : Array[Array[Value]] = []
  for field in index.fields {
    out.push(sorted_value_candidates(document.get_path(field)))
  }
  out
}

///|
fn candidates_share_key(
  a : Array[Array[Value]],
  b : Array[Array[Value]],
) -> Bool {
  for i = 0; i < a.length(); i = i + 1 {
    if !sorted_candidates_intersect(a[i], b[i]) {
      return false
    }
  }
  true
}

///|
fn unique_conflict_linear(
  docs : Array[Value],
  index : Index,
  document : Value,
  except_position : Int32,
) -> Bool {
  let doc_cands = doc_sorted_candidates(index, document)
  for i = 0; i < docs.length(); i = i + 1 {
    if i != except_position {
      if index.sparse && doc_all_fields_missing(index, docs[i]) {
        continue
      }
      let mut shared = true
      for f = 0; f < index.fields.length(); f = f + 1 {
        let other_cands = sorted_value_candidates(
          docs[i].get_path(index.fields[f]),
        )
        if !sorted_candidates_intersect(doc_cands[f], other_cands) {
          shared = false
          break
        }
      }
      if shared {
        return true
      }
    }
  }
  false
}

///|
fn docs_unique_linear(docs : Array[Value], index : Index) -> Bool {
  let all_cands : Array[Array[Array[Value]]] = []
  for doc in docs {
    if index.sparse && doc_all_fields_missing(index, doc) {
      continue
    }
    all_cands.push(doc_sorted_candidates(index, doc))
  }
  for i = 0; i < all_cands.length(); i = i + 1 {
    for j = i + 1; j < all_cands.length(); j = j + 1 {
      if candidates_share_key(all_cands[i], all_cands[j]) {
        return false
      }
    }
  }
  true
}

///|
/// Insert many documents; returns how many were actually inserted
/// (skipping unique index / _id conflicts).
pub fn Collection::insert_many(
  self : Collection,
  documents : Array[Value],
) -> Int32 {
  let mut inserted = 0
  for document in documents {
    match self.try_insert_one(document) {
      Some(_) => inserted = inserted + 1
      None => ()
    }
  }
  inserted
}

///|
fn format_index_name(fields : Array[String]) -> String {
  let buf = StringBuilder::StringBuilder()
  for i = 0; i < fields.length(); i = i + 1 {
    if i > 0 {
      buf.write_char('_')
    }
    buf.write_string(fields[i])
    buf.write_string("_1")
  }
  buf.to_string()
}

///|
fn fields_equal(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i] != b[i] {
      return false
    }
  }
  true
}

///|
fn index_name_exists(indexes : Array[Index], name : String) -> Bool {
  for idx in indexes {
    if idx.name == name {
      return true
    }
  }
  false
}

///|
fn unique_index_name(indexes : Array[Index], preferred : String) -> String {
  if !index_name_exists(indexes, preferred) {
    return preferred
  }
  let mut suffix = 2
  while true {
    let cand = preferred + "#" + suffix.to_string()
    if !index_name_exists(indexes, cand) {
      return cand
    }
    suffix = suffix + 1
  }
  preferred
}

///|
fn unique_index_valid(self : Collection, index : Index) -> Bool {
  if index.multikey_overflow {
    docs_unique_linear(self.docs, index)
  } else {
    check_unique_entries(index.entries)
  }
}

///|
fn create_index_named(
  self : Collection,
  fields : Array[String],
  preferred_name : String,
  unique : Bool,
  sparse : Bool,
) -> String {
  if fields.length() == 0 {
    return ""
  }
  for i = 0; i < self.indexes.length(); i = i + 1 {
    if fields_equal(self.indexes[i].fields, fields) {
      if !unique && !sparse {
        return self.indexes[i].name
      }
      let next_unique = self.indexes[i].unique || unique
      let next_sparse = self.indexes[i].sparse || sparse
      if next_unique == self.indexes[i].unique &&
        next_sparse == self.indexes[i].sparse {
        return self.indexes[i].name
      }
      let index : Index = {
        name: self.indexes[i].name,
        fields: fields.copy(),
        unique: next_unique,
        sparse: next_sparse,
        is_multikey: false,
        multikey_overflow: false,
        entries: [],
      }
      build_index_entries(index, self.docs)
      if next_unique && !unique_index_valid(self, index) {
        return ""
      }
      self.indexes[i] = index
      return index.name
    }
  }
  let base = if preferred_name.length() > 0 {
    preferred_name
  } else {
    format_index_name(fields)
  }
  let name = unique_index_name(self.indexes, base)
  let index : Index = {
    name,
    fields: fields.copy(),
    unique,
    sparse,
    is_multikey: false,
    multikey_overflow: false,
    entries: [],
  }
  build_index_entries(index, self.docs)
  if unique && !unique_index_valid(self, index) {
    return ""
  }
  self.indexes.push(index)
  name
}

///|
/// Create an index over the given field paths (one field =
/// single-field index, several = compound). Returns the index
/// name, e.g. "age_1" or "city_1_age_1", or "" for empty fields.
/// Idempotent: returns the existing name if already created.
pub fn Collection::create_index(
  self : Collection,
  fields : Array[String],
) -> String {
  create_index_named(self, fields, "", false, false)
}

///|
/// Create a sparse index that skips documents missing all indexed
/// fields. Upgrades an existing non-sparse index on the same fields
/// in place.
pub fn Collection::create_sparse_index(
  self : Collection,
  fields : Array[String],
) -> String {
  create_index_named(self, fields, "", false, true)
}

///|
/// Create a sparse unique index: uniqueness is enforced for indexed
/// documents (including explicit null), while documents missing all
/// indexed fields are omitted and may repeat freely.
pub fn Collection::create_sparse_unique_index(
  self : Collection,
  fields : Array[String],
) -> String {
  create_index_named(self, fields, "", true, true)
}

///|
/// Drop an index by name. Returns true if an index was removed.
pub fn Collection::drop_index(self : Collection, name : String) -> Bool {
  for i = 0; i < self.indexes.length(); i = i + 1 {
    if self.indexes[i].name == name {
      let _ = self.indexes.remove(i)
      return true
    }
  }
  false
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
fn value_candidates(v : Value?) -> Array[Value] {
  match v {
    None => [Null]
    Some(Arr(items)) => {
      let out : Array[Value] = [Arr(items)]
      let elems = items.copy()
      elems.sort_by(compare_values)
      for item in elems {
        if out.length() == 1 || !values_equal(out[out.length() - 1], item) {
          out.push(item)
        }
      }
      out
    }
    Some(x) => [x]
  }
}

///|
fn index_key_tuples(
  index : Index,
  document : Value,
) -> (Array[Array[Value]], Bool) {
  let mut tuples : Array[Array[Value]] = [[]]
  for field in index.fields {
    let candidates = value_candidates(document.get_path(field))
    let cand_len = candidates.length()
    if cand_len > 0 && tuples.length() > max_multikey_tuples / cand_len {
      return ([], true)
    }
    let next : Array[Array[Value]] = []
    for prefix in tuples {
      for cand in candidates {
        let row = prefix.copy()
        row.push(cand)
        next.push(row)
      }
    }
    tuples = next
  }
  (tuples, false)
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
fn compare_prefix(entry_keys : Array[Value], prefix : Array[Value]) -> Int32 {
  let mut result = 0
  let mut i = 0
  while result == 0 && i < prefix.length() && i < entry_keys.length() {
    result = compare_values(entry_keys[i], prefix[i])
    i = i + 1
  }
  result
}

///|
fn compare_index_entries(a : IndexEntry, b : IndexEntry) -> Int32 {
  let cmp = compare_key_tuples(a.keys, b.keys)
  if cmp != 0 {
    cmp
  } else if a.doc_index < b.doc_index {
    -1
  } else if a.doc_index > b.doc_index {
    1
  } else {
    0
  }
}

///|
fn lower_bound_prefix(
  entries : Array[IndexEntry],
  prefix : Array[Value],
) -> Int32 {
  let mut lo = 0
  let mut hi = entries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if compare_prefix(entries[mid].keys, prefix) < 0 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn upper_bound_prefix(
  entries : Array[IndexEntry],
  prefix : Array[Value],
) -> Int32 {
  let mut lo = 0
  let mut hi = entries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if compare_prefix(entries[mid].keys, prefix) <= 0 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
fn index_add_entry(entries : Array[IndexEntry], entry : IndexEntry) -> Unit {
  let mut lo = 0
  let mut hi = entries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if compare_index_entries(entries[mid], entry) <= 0 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  if lo == entries.length() {
    entries.push(entry)
  } else {
    entries.insert(lo, entry)
  }
}

///|
fn index_add(index : Index, document : Value, position : Int32) -> Unit {
  if index.multikey_overflow {
    return
  }
  if index.sparse && doc_all_fields_missing(index, document) {
    return
  }
  let (tuples, overflow) = index_key_tuples(index, document)
  if overflow {
    index.multikey_overflow = true
    index.entries = []
    return
  }
  if tuples.length() > 1 {
    index.is_multikey = true
  }
  for keys in tuples {
    index_add_entry(index.entries, { keys, doc_index: position, })
  }
}

///|
fn build_index_entries(index : Index, docs : Array[Value]) -> Unit {
  index.is_multikey = false
  index.multikey_overflow = false
  let entries : Array[IndexEntry] = []
  for i = 0; i < docs.length(); i = i + 1 {
    if index.sparse && doc_all_fields_missing(index, docs[i]) {
      continue
    }
    let (tuples, overflow) = index_key_tuples(index, docs[i])
    if overflow {
      index.multikey_overflow = true
      index.entries = []
      return
    }
    if tuples.length() > 1 {
      index.is_multikey = true
    }
    for keys in tuples {
      entries.push({ keys, doc_index: i, })
    }
  }
  entries.sort_by(compare_index_entries)
  index.entries = entries
}

///|
fn rebuild_id_index(self : Collection) -> Unit {
  let entries : Array[IndexEntry] = []
  for i = 0; i < self.docs.length(); i = i + 1 {
    match self.docs[i].get_field("_id") {
      Some(id) => entries.push({ keys: [id], doc_index: i, })
      None => ()
    }
  }
  entries.sort_by(compare_index_entries)
  self.id_entries = entries
}

///|
fn rebuild_indexes(self : Collection) -> Unit {
  rebuild_id_index(self)
  for index in self.indexes {
    build_index_entries(index, self.docs)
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
fn remove_doc_key(
  entries : Array[IndexEntry],
  tuple : Array[Value],
  doc_index : Int32,
) -> Unit {
  let lo = lower_bound_prefix(entries, tuple)
  let hi = upper_bound_prefix(entries, tuple)
  for i = lo; i < hi; i = i + 1 {
    if entries[i].doc_index == doc_index {
      let _ = entries.remove(i)
      return
    }
  }
}

///|
fn tuples_equal(a : Array[Array[Value]], b : Array[Array[Value]]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i = 0; i < a.length(); i = i + 1 {
    if a[i].length() != b[i].length() || compare_key_tuples(a[i], b[i]) != 0 {
      return false
    }
  }
  true
}

///|
fn update_doc_indexes(
  self : Collection,
  position : Int32,
  old_doc : Value,
  new_doc : Value,
) -> Unit {
  let old_id = old_doc.get_field("_id")
  let new_id = new_doc.get_field("_id")
  let id_changed = match (old_id, new_id) {
    (Some(a), Some(b)) => !values_equal(a, b)
    (None, None) => false
    _ => true
  }
  if id_changed {
    match old_id {
      Some(oid) => remove_doc_key(self.id_entries, [oid], position)
      None => ()
    }
    match new_id {
      Some(nid) =>
        index_add_entry(self.id_entries, { keys: [nid], doc_index: position, })
      None => ()
    }
  }
  for index in self.indexes {
    let old_skipped = index.sparse && doc_all_fields_missing(index, old_doc)
    let new_skipped = index.sparse && doc_all_fields_missing(index, new_doc)
    if old_skipped && new_skipped {
      continue
    } else if old_skipped && !new_skipped {
      if index.multikey_overflow {
        build_index_entries(index, self.docs)
      } else {
        index_add(index, new_doc, position)
      }
    } else if !old_skipped && new_skipped {
      if index.multikey_overflow {
        build_index_entries(index, self.docs)
      } else {
        let (old_tuples, old_overflow) = index_key_tuples(index, old_doc)
        if old_overflow {
          build_index_entries(index, self.docs)
        } else {
          for tuple in old_tuples {
            remove_doc_key(index.entries, tuple, position)
          }
        }
      }
    } else if index.multikey_overflow {
      build_index_entries(index, self.docs)
    } else {
      let (old_tuples, old_overflow) = index_key_tuples(index, old_doc)
      let (new_tuples, new_overflow) = index_key_tuples(index, new_doc)
      if old_overflow || new_overflow {
        build_index_entries(index, self.docs)
      } else if !tuples_equal(old_tuples, new_tuples) {
        for tuple in old_tuples {
          remove_doc_key(index.entries, tuple, position)
        }
        if new_tuples.length() > 1 {
          index.is_multikey = true
        }
        for tuple in new_tuples {
          index_add_entry(index.entries, { keys: tuple, doc_index: position, })
        }
      }
    }
  }
}

///|
/// Update the first matching document; returns 1 if updated,
/// 0 if no document matched or a unique index / _id conflict
/// rejected the update.
pub fn Collection::update_one(
  self : Collection,
  filter : Value,
  update : Value,
) -> Int32 {
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let old_doc = self.docs[i]
      let candidate = apply_update(old_doc, update)
      if self.unique_conflict(candidate, i) {
        return 0
      }
      self.docs[i] = candidate
      update_doc_indexes(self, i, old_doc, candidate)
      bump_next_id(self, candidate)
      return 1
    }
  }
  0
}

///|
fn docs_unique_valid(
  docs : Array[Value],
  indexes : Array[Index],
  check_ids : Bool,
) -> Bool {
  if check_ids {
    let id_entries : Array[IndexEntry] = []
    for i = 0; i < docs.length(); i = i + 1 {
      match docs[i].get_field("_id") {
        Some(id) => id_entries.push({ keys: [id], doc_index: i, })
        None => ()
      }
    }
    id_entries.sort_by(compare_index_entries)
    if !check_unique_entries(id_entries) {
      return false
    }
  }
  for index in indexes {
    if index.unique {
      let tmp : Index = {
        name: index.name,
        fields: index.fields,
        unique: true,
        sparse: index.sparse,
        is_multikey: false,
        multikey_overflow: false,
        entries: [],
      }
      build_index_entries(tmp, docs)
      if tmp.multikey_overflow {
        if !docs_unique_linear(docs, tmp) {
          return false
        }
      } else if !check_unique_entries(tmp.entries) {
        return false
      }
    }
  }
  true
}

///|
/// Update all matching documents atomically; returns how many
/// were updated, or 0 (leaving all documents unchanged) if the
/// resulting state would violate a unique index or _id constraint.
pub fn Collection::update_many(
  self : Collection,
  filter : Value,
  update : Value,
) -> Int32 {
  let mut updated = 0
  let mut id_changed = false
  let mut has_unique = false
  for index in self.indexes {
    if index.unique {
      has_unique = true
    }
  }
  let next_docs = self.docs.copy()
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let candidate = apply_update(self.docs[i], update)
      let old_id = self.docs[i].get_field("_id")
      let new_id = candidate.get_field("_id")
      let same_id = match (old_id, new_id) {
        (Some(a), Some(b)) => values_equal(a, b)
        (None, None) => true
        _ => false
      }
      if !same_id {
        id_changed = true
      }
      next_docs[i] = candidate
      updated = updated + 1
    }
  }
  if updated == 0 {
    return 0
  }
  if (id_changed || has_unique) &&
    !docs_unique_valid(next_docs, self.indexes, id_changed) {
    return 0
  }
  self.docs = next_docs
  rebuild_indexes(self)
  if id_changed {
    for doc in self.docs {
      bump_next_id(self, doc)
    }
  }
  updated
}

///|
/// Delete the first matching document; returns 1 if removed.
pub fn Collection::delete_one(self : Collection, filter : Value) -> Int32 {
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let _ = self.docs.remove(i)
      rebuild_indexes(self)
      return 1
    }
  }
  0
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
/// for leading fields, plus an optional $in list or bounded range
/// ($gt/$gte and/or $lt/$lte) on the next field.
pub struct IndexProbe {
  index : Index
  equalities : Array[Value]
  has_in : Bool
  in_values : Array[Value]
  lower_op : String // "", "$gt", or "$gte"
  lower_value : Value
  upper_op : String // "", "$lt", or "$lte"
  upper_value : Value
}

///|
fn collect_field_conditions(
  filter : Value,
  out : Array[(String, Value)],
) -> Unit {
  match filter {
    Doc(conditions) =>
      for pair in conditions {
        if pair.0 == "$and" {
          match pair.1 {
            Arr(subs) =>
              for sub in subs {
                collect_field_conditions(sub, out)
              }
            _ => ()
          }
        } else {
          let chars = pair.0.to_array()
          if chars.length() == 0 || chars[0] != '$' {
            out.push(pair)
          }
        }
      }
    _ => ()
  }
}

///|
fn dedup_values(values : Array[Value]) -> Array[Value] {
  let sorted = values.copy()
  sorted.sort_by(compare_values)
  let out : Array[Value] = []
  for v in sorted {
    if out.length() == 0 || !values_equal(out[out.length() - 1], v) {
      out.push(v)
    }
  }
  out
}

///|
fn probe_index(index : Index, filter : Value) -> IndexProbe? {
  if index.multikey_overflow {
    return None
  }
  let conds : Array[(String, Value)] = []
  collect_field_conditions(filter, conds)
  let equalities : Array[Value] = []
  let mut has_in = false
  let mut in_values : Array[Value] = []
  let mut lower_op = ""
  let mut lower_value = Null
  let mut upper_op = ""
  let mut upper_value = Null
  let mut i = 0
  let mut stopped = false
  while i < index.fields.length() && !stopped {
    let field = index.fields[i]
    let mut has_eq = false
    let mut eq_val = Null
    let mut f_lower_op = ""
    let mut f_lower_val = Null
    let mut f_upper_op = ""
    let mut f_upper_val = Null
    let mut f_has_in = false
    let mut f_in_vals : Array[Value] = []
    for pair in conds {
      if pair.0 == field {
        let condition = pair.1
        if is_operator_doc(condition) {
          match condition.get_field("$eq") {
            Some(v) =>
              if !has_eq {
                has_eq = true
                eq_val = v
              }
            None => ()
          }
          match condition.get_field("$gt") {
            Some(v) => {
              let cmp = if f_lower_op == "" {
                1
              } else {
                compare_values(v, f_lower_val)
              }
              if f_lower_op == "" ||
                cmp > 0 ||
                (cmp == 0 && f_lower_op == "$gte") {
                f_lower_op = "$gt"
                f_lower_val = v
              }
            }
            None => ()
          }
          match condition.get_field("$gte") {
            Some(v) => {
              let cmp = if f_lower_op == "" {
                1
              } else {
                compare_values(v, f_lower_val)
              }
              if f_lower_op == "" || cmp > 0 {
                f_lower_op = "$gte"
                f_lower_val = v
              }
            }
            None => ()
          }
          match condition.get_field("$lt") {
            Some(v) => {
              let cmp = if f_upper_op == "" {
                -1
              } else {
                compare_values(v, f_upper_val)
              }
              if f_upper_op == "" ||
                cmp < 0 ||
                (cmp == 0 && f_upper_op == "$lte") {
                f_upper_op = "$lt"
                f_upper_val = v
              }
            }
            None => ()
          }
          match condition.get_field("$lte") {
            Some(v) => {
              let cmp = if f_upper_op == "" {
                -1
              } else {
                compare_values(v, f_upper_val)
              }
              if f_upper_op == "" || cmp < 0 {
                f_upper_op = "$lte"
                f_upper_val = v
              }
            }
            None => ()
          }
          if !f_has_in {
            match condition.get_field("$in") {
              Some(Arr(vals)) => {
                f_has_in = true
                f_in_vals = dedup_values(vals)
              }
              _ => ()
            }
          }
        } else if !has_eq {
          has_eq = true
          eq_val = condition
        }
      }
    }
    if has_eq {
      equalities.push(eq_val)
    } else if f_lower_op != "" || f_upper_op != "" {
      lower_op = f_lower_op
      lower_value = f_lower_val
      upper_op = f_upper_op
      upper_value = f_upper_val
      stopped = true
    } else if f_has_in {
      has_in = true
      in_values = f_in_vals
      stopped = true
    } else {
      stopped = true
    }
    i = i + 1
  }
  if equalities.length() == 0 && !has_in && lower_op == "" && upper_op == "" {
    None
  } else {
    if index.sparse {
      let mut excludes_missing = lower_op != "" || upper_op != ""
      if !excludes_missing {
        for eq in equalities {
          if !(eq is Null) {
            excludes_missing = true
            break
          }
        }
      }
      if !excludes_missing && has_in {
        let mut has_null = false
        for v in in_values {
          if v is Null {
            has_null = true
            break
          }
        }
        if !has_null {
          excludes_missing = true
        }
      }
      if !excludes_missing {
        return None
      }
    }
    Some({
      index,
      equalities,
      has_in,
      in_values,
      lower_op,
      lower_value,
      upper_op,
      upper_value,
    })
  }
}

///|
fn scan_range(
  entries : Array[IndexEntry],
  prefix : Array[Value],
  lower_op : String,
  lower_value : Value,
  upper_op : String,
  upper_value : Value,
) -> (Int32, Int32) {
  let mut scan_lo = if prefix.length() == 0 {
    0
  } else {
    lower_bound_prefix(entries, prefix)
  }
  let mut scan_hi = if prefix.length() == 0 {
    entries.length()
  } else {
    upper_bound_prefix(entries, prefix)
  }
  let col = prefix.length()
  if lower_op != "" && scan_lo < scan_hi {
    let mut lo = scan_lo
    let mut hi = scan_hi
    while lo < hi {
      let mid = lo + (hi - lo) / 2
      let cmp = compare_values(entries[mid].keys[col], lower_value)
      let advance = if lower_op == "$gt" { cmp <= 0 } else { cmp < 0 }
      if advance {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    scan_lo = lo
  }
  if upper_op != "" && scan_lo < scan_hi {
    let mut lo = scan_lo
    let mut hi = scan_hi
    while lo < hi {
      let mid = lo + (hi - lo) / 2
      let cmp = compare_values(entries[mid].keys[col], upper_value)
      let advance = if upper_op == "$lt" { cmp < 0 } else { cmp <= 0 }
      if advance {
        lo = mid + 1
      } else {
        hi = mid
      }
    }
    scan_hi = lo
  }
  (scan_lo, scan_hi)
}

///|
/// Run a query and report the plan. The planner prefers the index
/// with the longest usable leftmost prefix and executes IXSCAN
/// with binary-search range bounds.
pub fn Collection::explain(self : Collection, filter : Value) -> Explain {
  let mut best : IndexProbe? = None
  let mut best_score = 0
  for index in self.indexes {
    match probe_index(index, filter) {
      Some(probe) => {
        let score = probe.equalities.length() * 4 +
          (if probe.has_in { 2 } else { 0 }) +
          (if probe.lower_op == "" { 0 } else { 1 }) +
          (if probe.upper_op == "" { 0 } else { 1 })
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
      let need_dedup = probe.index.is_multikey || probe.has_in
      let seen : @hashset.HashSet[Int32] = @hashset.HashSet([])
      let ranges : Array[(Int32, Int32)] = []
      if probe.has_in {
        for v in probe.in_values {
          let prefix = probe.equalities.copy()
          prefix.push(v)
          ranges.push(
            scan_range(probe.index.entries, prefix, "", Null, "", Null),
          )
        }
      } else {
        let use_upper_op = if probe.index.is_multikey && probe.lower_op != "" {
          ""
        } else {
          probe.upper_op
        }
        let use_upper_val = if use_upper_op == "" {
          Null
        } else {
          probe.upper_value
        }
        ranges.push(
          scan_range(
            probe.index.entries,
            probe.equalities,
            probe.lower_op,
            probe.lower_value,
            use_upper_op,
            use_upper_val,
          ),
        )
      }
      for r in ranges {
        for idx = r.0; idx < r.1; idx = idx + 1 {
          keys_examined = keys_examined + 1
          let doc_idx = probe.index.entries[idx].doc_index
          let fresh = if need_dedup {
            seen.insert_and_check(doc_idx)
          } else {
            true
          }
          if fresh {
            docs_examined = docs_examined + 1
            let document = self.docs[doc_idx]
            if matches(document, filter) {
              results.push(document)
            }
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
    let tagged : Array[(Value, Int32)] = []
    for i = 0; i < results.length(); i = i + 1 {
      let key = match results[i].get_path(options.sort_field) {
        Some(v) => v
        None => Null
      }
      tagged.push((key, i))
    }
    tagged.sort_by((a, b) => {
      let cmp = compare_values(a.0, b.0)
      if cmp != 0 {
        if options.sort_desc {
          -cmp
        } else {
          cmp
        }
      } else if a.1 < b.1 {
        -1
      } else if a.1 > b.1 {
        1
      } else {
        0
      }
    })
    let out : Array[Value] = []
    for i = 0; i < tagged.length(); i = i + 1 {
      if i >= options.skip &&
        (options.limit <= 0 || out.length() < options.limit) {
        out.push(results[tagged[i].1])
      }
    }
    out
  } else {
    let out : Array[Value] = []
    for i = 0; i < results.length(); i = i + 1 {
      if i >= options.skip &&
        (options.limit <= 0 || out.length() < options.limit) {
        out.push(results[i])
      }
    }
    out
  }
}

///|
fn check_unique_entries(entries : Array[IndexEntry]) -> Bool {
  for i = 1; i < entries.length(); i = i + 1 {
    if entries[i].doc_index != entries[i - 1].doc_index &&
      compare_key_tuples(entries[i].keys, entries[i - 1].keys) == 0 {
      return false
    }
  }
  true
}

///|
/// Create a unique index. Returns the index name, or "" without
/// creating anything when fields are empty or existing documents
/// already violate uniqueness. Replaces an existing non-unique
/// index on the same fields in place. Later inserts and updates
/// violating it are rejected.
pub fn Collection::create_unique_index(
  self : Collection,
  fields : Array[String],
) -> String {
  create_index_named(self, fields, "", true, false)
}

///|
fn seed_from_filter(seed : Value, filter : Value) -> Value {
  let mut cur = seed
  match filter {
    Doc(conditions) =>
      for pair in conditions {
        if pair.0 == "$and" {
          match pair.1 {
            Arr(subs) =>
              for sub in subs {
                cur = seed_from_filter(cur, sub)
              }
            _ => ()
          }
        } else {
          let chars = pair.0.to_array()
          if chars.length() == 0 || chars[0] != '$' {
            if !is_operator_doc(pair.1) {
              if !path_crosses_array(cur, pair.0) {
                cur = cur.set_path(pair.0, pair.1)
              }
            } else {
              match pair.1.get_field("$eq") {
                Some(v) =>
                  if !path_crosses_array(cur, pair.0) {
                    cur = cur.set_path(pair.0, v)
                  }
                None => ()
              }
            }
          }
        }
      }
    _ => ()
  }
  cur
}

///|
/// Update the first match, or insert a new document built from
/// the filter's equality fields with the update applied
/// (MongoDB upsert semantics, simplified). Returns "updated",
/// "inserted", or "conflict" when a unique index or _id rejects
/// the update or insert.
pub fn Collection::upsert(
  self : Collection,
  filter : Value,
  update : Value,
) -> String {
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let old_doc = self.docs[i]
      let candidate = apply_update_mode(old_doc, update, false)
      if self.unique_conflict(candidate, i) {
        return "conflict"
      }
      self.docs[i] = candidate
      update_doc_indexes(self, i, old_doc, candidate)
      bump_next_id(self, candidate)
      return "updated"
    }
  }
  let seed = seed_from_filter(Doc([]), filter)
  let document = apply_update_mode(seed, update, true)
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
  if self.docs.length() == 0 {
    return []
  }
  let tagged : Array[(Value, Int32)] = []
  for i = 0; i < self.docs.length(); i = i + 1 {
    let key = match self.docs[i].get_path(group_field) {
      Some(v) => v
      None => Null
    }
    tagged.push((key, i))
  }
  tagged.sort_by((a, b) => {
    let cmp = compare_values(a.0, b.0)
    if cmp != 0 {
      cmp
    } else if a.1 < b.1 {
      -1
    } else if a.1 > b.1 {
      1
    } else {
      0
    }
  })
  let out : Array[Value] = []
  let mut i = 0
  while i < tagged.length() {
    let group_key = tagged[i].0
    let mut count = 0
    let mut sum = 0.0
    let mut numeric_count = 0
    while i < tagged.length() && compare_values(tagged[i].0, group_key) == 0 {
      count = count + 1
      if value_field.length() > 0 {
        match self.docs[tagged[i].1].get_path(value_field) {
          Some(v) =>
            match v.as_double() {
              Some(d) => {
                sum = sum + d
                numeric_count = numeric_count + 1
              }
              None => ()
            }
          None => ()
        }
      }
      i = i + 1
    }
    let fields : Array[(String, Value)] = [
      ("_id", group_key),
      ("count", Int(count)),
    ]
    if value_field.length() > 0 {
      fields.push(("sum", Double(sum)))
      let avg = if numeric_count > 0 {
        sum / numeric_count.to_double()
      } else {
        0.0
      }
      fields.push(("avg", Double(avg)))
    }
    out.push(Doc(fields))
  }
  out
}

///|
/// Return deduplicated values for a field path across matching documents,
/// sorted in the cross-type total order. Array field values are flattened
/// into their elements (MongoDB distinct semantics).
pub fn Collection::distinct(
  self : Collection,
  field : String,
  filter~ : Value = Doc([]),
) -> Array[Value] {
  let found = self.find(filter)
  let collected : Array[Value] = []
  for doc in found {
    match doc.get_path(field) {
      Some(Arr(items)) =>
        for item in items {
          collected.push(item)
        }
      Some(v) => collected.push(v)
      None => ()
    }
  }
  dedup_values(collected)
}

///|
fn find_one_and_update_status(
  self : Collection,
  filter : Value,
  update : Value,
  return_new : Bool,
  upsert : Bool,
) -> (String, Value?) {
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let old_doc = self.docs[i]
      let candidate = apply_update_mode(old_doc, update, false)
      if self.unique_conflict(candidate, i) {
        return ("conflict", None)
      }
      self.docs[i] = candidate
      update_doc_indexes(self, i, old_doc, candidate)
      bump_next_id(self, candidate)
      return ("updated", Some(if return_new { candidate } else { old_doc }))
    }
  }
  if upsert {
    let seed = seed_from_filter(Doc([]), filter)
    let document = apply_update_mode(seed, update, true)
    match self.try_insert_one(document) {
      Some(stored) => ("inserted", if return_new { Some(stored) } else { None })
      None => ("conflict", None)
    }
  } else {
    ("miss", None)
  }
}

///|
/// Atomically find and update the first matching document (or optionally
/// insert when upsert=true). Returns the pre-update document by default,
/// or the post-update/inserted document when return_new=true. Returns None
/// on miss or unique/_id conflict.
pub fn Collection::find_one_and_update(
  self : Collection,
  filter : Value,
  update : Value,
  return_new~ : Bool = false,
  upsert~ : Bool = false,
) -> Value? {
  find_one_and_update_status(self, filter, update, return_new, upsert).1
}

///|
/// Atomically find, remove, and return the first matching document, or
/// None if no document matched.
pub fn Collection::find_one_and_delete(
  self : Collection,
  filter : Value,
) -> Value? {
  for i = 0; i < self.docs.length(); i = i + 1 {
    if matches(self.docs[i], filter) {
      let removed = self.docs.remove(i)
      rebuild_indexes(self)
      return Some(removed)
    }
  }
  None
}

///|
priv struct CollectionRollback {
  docs : Array[Value]
  next_id : Int32
  index_defs : Array[(String, Array[String], Bool, Bool)]
}

///|
fn capture_collection_rollback(col : Collection) -> CollectionRollback {
  let defs : Array[(String, Array[String], Bool, Bool)] = []
  for idx in col.indexes {
    defs.push((idx.name, idx.fields.copy(), idx.unique, idx.sparse))
  }
  { docs: col.docs.copy(), next_id: col.next_id, index_defs: defs, }
}

///|
fn restore_collection_rollback(
  col : Collection,
  snap : CollectionRollback,
) -> Unit {
  col.docs = snap.docs
  col.next_id = snap.next_id
  rebuild_id_index(col)
  col.indexes.clear()
  for def in snap.index_defs {
    let _ = create_index_named(col, def.1, def.0, def.2, def.3)
  }
}

///|
/// Execute a mutation callback inside an atomic transaction on this
/// collection. Returning true commits; returning false rolls back all
/// document, index, and next_id changes.
pub fn Collection::transaction(
  self : Collection,
  body : (Collection) -> Bool,
) -> Bool {
  let snap = capture_collection_rollback(self)
  if body(self) {
    true
  } else {
    restore_collection_rollback(self, snap)
    false
  }
}
