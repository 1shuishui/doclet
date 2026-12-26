///|
/// Projection and aggregation pipeline for Doclet collections.
///
/// Supported projection: inclusion or exclusion of top-level, nested
/// dotted paths, and array-of-document paths, plus independent _id
/// control and "$field" computed aliases. Supported pipeline stages:
/// $match, $project, $addFields/$set, $unset, $unwind, $group
/// ($sum/$avg/$min/$max/$first/$last/$push/$addToSet/$count),
/// $sortByCount, $lookup (via Database::aggregate), $sort, $skip,
/// $limit, and $count. A leading $match uses the query planner
/// (IXSCAN when applicable).

///|
priv struct ProjNode {
  mut leaf : Bool
  children : Array[(String, ProjNode)]
}

///|
fn new_proj_node() -> ProjNode {
  { leaf: false, children: [], }
}

///|
fn proj_find_child(node : ProjNode, key : String) -> ProjNode? {
  for pair in node.children {
    if pair.0 == key {
      return Some(pair.1)
    }
  }
  None
}

///|
fn proj_get_or_create(node : ProjNode, key : String) -> ProjNode {
  match proj_find_child(node, key) {
    Some(child) => child
    None => {
      let child = new_proj_node()
      node.children.push((key, child))
      child
    }
  }
}

///|
fn proj_insert_path(
  node : ProjNode,
  parts : Array[String],
  idx : Int32,
) -> Unit {
  if idx >= parts.length() {
    node.leaf = true
  } else {
    let child = proj_get_or_create(node, parts[idx])
    proj_insert_path(child, parts, idx + 1)
  }
}

///|
fn dedup_doc_fields(pairs : Array[(String, Value)]) -> Array[(String, Value)] {
  let out : Array[(String, Value)] = []
  for pair in pairs {
    let mut replaced = false
    for i = 0; i < out.length(); i = i + 1 {
      if out[i].0 == pair.0 {
        out[i] = pair
        replaced = true
        break
      }
    }
    if !replaced {
      out.push(pair)
    }
  }
  out
}

///|
fn proj_flag(v : Value) -> Bool? {
  match v {
    Bool(b) => Some(b)
    Int(n) => Some(n != 0)
    Double(d) => if d.is_nan() { None } else { Some(d != 0.0) }
    _ => None
  }
}

///|
fn apply_include(v : Value, node : ProjNode) -> Value? {
  if node.leaf {
    return Some(v)
  }
  match v {
    Doc(fields) => {
      let out : Array[(String, Value)] = []
      for pair in fields {
        match proj_find_child(node, pair.0) {
          Some(child) =>
            match apply_include(pair.1, child) {
              Some(projected) => out.push((pair.0, projected))
              None => ()
            }
          None => ()
        }
      }
      if out.length() > 0 {
        Some(Doc(out))
      } else {
        None
      }
    }
    Arr(items) => {
      let out : Array[Value] = []
      for item in items {
        match item {
          Doc(_) =>
            match apply_include(item, node) {
              Some(projected) => out.push(projected)
              None => out.push(Doc([]))
            }
          Arr(_) =>
            match apply_include(item, node) {
              Some(projected) => out.push(projected)
              None => ()
            }
          _ => ()
        }
      }
      Some(Arr(out))
    }
    _ => None
  }
}

///|
fn apply_exclude(v : Value, node : ProjNode) -> Value {
  match v {
    Doc(fields) => {
      let out : Array[(String, Value)] = []
      for pair in fields {
        match proj_find_child(node, pair.0) {
          None => out.push(pair)
          Some(child) =>
            if !child.leaf {
              out.push((pair.0, apply_exclude(pair.1, child)))
            }
        }
      }
      Doc(out)
    }
    Arr(items) => {
      let out : Array[Value] = []
      for item in items {
        out.push(apply_exclude(item, node))
      }
      Arr(out)
    }
    _ => v
  }
}

///|
fn apply_computed_fields(
  source : Value,
  base : Value,
  computed : Array[(String, String)],
) -> Value {
  let mut out = base
  for item in computed {
    match source.get_path(item.1) {
      Some(v) => {
        let (writable, _) = lookup_writable_path(out, item.0)
        if writable {
          out = out.set_path(item.0, v)
        }
      }
      None => {
        let (writable, cur) = lookup_writable_path(out, item.0)
        if writable && cur is Some(_) {
          out = out.unset_path(item.0)
        }
      }
    }
  }
  out
}

///|
/// Project a document using MongoDB-style inclusion or exclusion rules,
/// including "$field.path" computed aliases. Non-document values and
/// empty/non-document projections return the input value unchanged.
pub fn project_document(document : Value, projection : Value) -> Value {
  match (document, projection) {
    (Doc(_), Doc(spec)) => {
      if spec.length() == 0 {
        return document
      }
      let mut id_flag : Bool? = None
      let mut id_computed = false
      let include_paths : Array[String] = []
      let exclude_paths : Array[String] = []
      let computed : Array[(String, String)] = []
      for pair in dedup_doc_fields(spec) {
        match proj_flag(pair.1) {
          Some(flag) =>
            if pair.0 == "_id" {
              id_flag = Some(flag)
            } else if flag {
              include_paths.push(pair.0)
            } else {
              exclude_paths.push(pair.0)
            }
          None =>
            match pair.1 {
              Str(s) =>
                if is_dollar_ref(s) {
                  if pair.0 == "_id" {
                    id_computed = true
                  }
                  computed.push((pair.0, strip_leading_dollar(s)))
                }
              _ => ()
            }
        }
      }
      if include_paths.length() > 0 ||
        (computed.length() > 0 && exclude_paths.length() == 0) {
        let root = new_proj_node()
        if id_flag != Some(false) && !id_computed {
          proj_insert_path(root, ["_id"], 0)
        }
        for p in include_paths {
          proj_insert_path(root, split_path(p), 0)
        }
        let base = match apply_include(document, root) {
          Some(d) => d
          None => Doc([])
        }
        apply_computed_fields(document, base, computed)
      } else if id_flag == Some(false) || exclude_paths.length() > 0 {
        let root = new_proj_node()
        if id_flag == Some(false) || id_computed {
          proj_insert_path(root, ["_id"], 0)
        }
        for p in exclude_paths {
          proj_insert_path(root, split_path(p), 0)
        }
        let base = apply_exclude(document, root)
        apply_computed_fields(document, base, computed)
      } else if id_flag == Some(true) {
        let root = new_proj_node()
        proj_insert_path(root, ["_id"], 0)
        match apply_include(document, root) {
          Some(d) => d
          None => Doc([])
        }
      } else {
        document
      }
    }
    _ => document
  }
}

///|
/// Find documents matching a filter, apply sort/skip/limit from options,
/// and then project each returned document.
pub fn Collection::find_projected(
  self : Collection,
  filter : Value,
  projection : Value,
  options~ : FindOptions = default_find_options(),
) -> Array[Value] {
  let found = self.find_with_options(filter, options)
  let out : Array[Value] = []
  for doc in found {
    out.push(project_document(doc, projection))
  }
  out
}

///|
fn is_dollar_ref(s : String) -> Bool {
  let chars = s.to_array()
  chars.length() > 1 && chars[0] == '$'
}

///|
fn strip_leading_dollar(s : String) -> String {
  let chars = s.to_array()
  if chars.length() > 0 && chars[0] == '$' {
    let buf = StringBuilder::StringBuilder()
    for i = 1; i < chars.length(); i = i + 1 {
      buf.write_char(chars[i])
    }
    buf.to_string()
  } else {
    s
  }
}

///|
fn eval_group_expr(doc : Value, expr : Value) -> Value? {
  match expr {
    Str(s) =>
      if is_dollar_ref(s) {
        doc.get_path(strip_leading_dollar(s))
      } else {
        Some(Str(s))
      }
    Doc(pairs) => {
      let out : Array[(String, Value)] = []
      for pair in dedup_doc_fields(pairs) {
        let v = match eval_group_expr(doc, pair.1) {
          Some(ev) => ev
          None => Null
        }
        out.push((pair.0, v))
      }
      Some(Doc(out))
    }
    Arr(items) => {
      let out : Array[Value] = []
      for item in items {
        let v = match eval_group_expr(doc, item) {
          Some(ev) => ev
          None => Null
        }
        out.push(v)
      }
      Some(Arr(out))
    }
    _ => Some(expr)
  }
}

///|
fn stage_count_arg(v : Value) -> Int32? {
  match v {
    Int(n) => Some(n)
    Double(d) =>
      if d.is_nan() {
        None
      } else if d < 0.0 {
        Some(0)
      } else if d > 2147483647.0 {
        Some(2147483647)
      } else {
        Some(d.to_int())
      }
    _ => None
  }
}

///|
fn run_unwind(docs : Array[Value], arg : Value) -> Array[Value] {
  let (raw_path, preserve) = match arg {
    Str(s) => (s, false)
    Doc(_) => {
      let p = match arg.get_field("path") {
        Some(Str(s)) => s
        _ => ""
      }
      let keep = match arg.get_field("preserveNullAndEmptyArrays") {
        Some(Bool(b)) => b
        _ => false
      }
      (p, keep)
    }
    _ => ("", false)
  }
  let path = strip_leading_dollar(raw_path)
  if path.length() == 0 {
    return docs
  }
  let out : Array[Value] = []
  for doc in docs {
    let (writable, current) = lookup_writable_path(doc, path)
    if !writable {
      if preserve {
        out.push(doc)
      }
    } else {
      match current {
        Some(Arr(items)) =>
          if items.length() > 0 {
            for item in items {
              out.push(doc.set_path(path, item))
            }
          } else if preserve {
            out.push(doc.unset_path(path))
          }
        None | Some(Null) => if preserve { out.push(doc) }
        Some(_) => out.push(doc)
      }
    }
  }
  out
}

///|
fn compute_accumulator(
  docs : Array[Value],
  tagged : Array[(Value, Int32)],
  run_start : Int32,
  run_end : Int32,
  spec : Value,
) -> Value {
  match spec {
    Doc(pairs) => {
      let deduped = dedup_doc_fields(pairs)
      if deduped.length() == 0 {
        return Null
      }
      let op = deduped[0].0
      let expr = deduped[0].1
      if op == "$sum" {
        let mut int_sum = 0L
        let mut dbl_sum = 0.0
        let mut all_int = true
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(Int(n)) => {
              int_sum = int_sum + n.to_int64()
              dbl_sum = dbl_sum + n.to_double()
            }
            Some(Double(d)) => {
              all_int = false
              dbl_sum = dbl_sum + d
            }
            _ => ()
          }
        }
        if all_int && int_sum >= -2147483648L && int_sum <= 2147483647L {
          Int(int_sum.to_int())
        } else {
          Double(dbl_sum)
        }
      } else if op == "$avg" {
        let mut sum = 0.0
        let mut n = 0
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(v) =>
              match v.as_double() {
                Some(d) => {
                  sum = sum + d
                  n = n + 1
                }
                None => ()
              }
            None => ()
          }
        }
        if n > 0 {
          Double(sum / n.to_double())
        } else {
          Null
        }
      } else if op == "$min" {
        let mut best : Value? = None
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(Null) | None => ()
            Some(v) =>
              match best {
                None => best = Some(v)
                Some(cur) => if compare_values(v, cur) < 0 { best = Some(v) }
              }
          }
        }
        match best {
          Some(v) => v
          None => Null
        }
      } else if op == "$max" {
        let mut best : Value? = None
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(Null) | None => ()
            Some(v) =>
              match best {
                None => best = Some(v)
                Some(cur) => if compare_values(v, cur) > 0 { best = Some(v) }
              }
          }
        }
        match best {
          Some(v) => v
          None => Null
        }
      } else if op == "$first" {
        match eval_group_expr(docs[tagged[run_start].1], expr) {
          Some(v) => v
          None => Null
        }
      } else if op == "$last" {
        match eval_group_expr(docs[tagged[run_end - 1].1], expr) {
          Some(v) => v
          None => Null
        }
      } else if op == "$push" {
        let out : Array[Value] = []
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(v) => out.push(v)
            None => ()
          }
        }
        Arr(out)
      } else if op == "$addToSet" {
        let out : Array[Value] = []
        for k = run_start; k < run_end; k = k + 1 {
          match eval_group_expr(docs[tagged[k].1], expr) {
            Some(v) => {
              let mut exists = false
              for seen in out {
                if values_equal(seen, v) {
                  exists = true
                  break
                }
              }
              if !exists {
                out.push(v)
              }
            }
            None => ()
          }
        }
        Arr(out)
      } else if op == "$count" {
        Int(run_end - run_start)
      } else {
        Null
      }
    }
    _ => Null
  }
}

///|
fn run_group(docs : Array[Value], arg : Value) -> Array[Value] {
  if docs.length() == 0 {
    return []
  }
  match arg {
    Doc(spec) => {
      let id_expr = match arg.get_field("_id") {
        Some(e) => e
        None => Null
      }
      let tagged : Array[(Value, Int32)] = []
      for i = 0; i < docs.length(); i = i + 1 {
        let key = match eval_group_expr(docs[i], id_expr) {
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
        let run_start = i
        let group_key = tagged[i].0
        while i < tagged.length() && compare_values(tagged[i].0, group_key) == 0 {
          i = i + 1
        }
        let run_end = i
        let fields : Array[(String, Value)] = [("_id", group_key)]
        for pair in dedup_doc_fields(spec) {
          if pair.0 != "_id" {
            fields.push(
              (
                pair.0,
                compute_accumulator(docs, tagged, run_start, run_end, pair.1),
              ),
            )
          }
        }
        out.push(Doc(fields))
      }
      out
    }
    _ => docs
  }
}

///|
fn run_sort(docs : Array[Value], arg : Value) -> Array[Value] {
  match arg {
    Doc(spec) => {
      if spec.length() == 0 || docs.length() <= 1 {
        return docs
      }
      let fields : Array[String] = []
      let descs : Array[Bool] = []
      for pair in dedup_doc_fields(spec) {
        fields.push(pair.0)
        let desc = match pair.1 {
          Int(n) => n < 0
          Double(d) => d < 0.0
          _ => false
        }
        descs.push(desc)
      }
      let tagged : Array[(Array[Value], Int32)] = []
      for i = 0; i < docs.length(); i = i + 1 {
        let keys : Array[Value] = []
        for field in fields {
          let key = match docs[i].get_path(field) {
            Some(v) => v
            None => Null
          }
          keys.push(key)
        }
        tagged.push((keys, i))
      }
      tagged.sort_by((a, b) => {
        let mut result = 0
        for k = 0; k < descs.length(); k = k + 1 {
          let cmp = compare_values(a.0[k], b.0[k])
          if cmp != 0 {
            result = if descs[k] { -cmp } else { cmp }
            break
          }
        }
        if result != 0 {
          result
        } else if a.1 < b.1 {
          -1
        } else if a.1 > b.1 {
          1
        } else {
          0
        }
      })
      let out : Array[Value] = []
      for entry in tagged {
        out.push(docs[entry.1])
      }
      out
    }
    _ => docs
  }
}

///|
fn run_add_fields(docs : Array[Value], arg : Value) -> Array[Value] {
  match arg {
    Doc(spec) => {
      let deduped = dedup_doc_fields(spec)
      if deduped.length() == 0 {
        return docs
      }
      let out : Array[Value] = []
      for doc in docs {
        let mut cur = doc
        for pair in deduped {
          match eval_group_expr(doc, pair.1) {
            Some(v) =>
              if !path_crosses_array(cur, pair.0) {
                cur = cur.set_path(pair.0, v)
              }
            None => {
              let (writable, existing) = lookup_writable_path(cur, pair.0)
              if writable && existing is Some(_) {
                cur = cur.unset_path(pair.0)
              }
            }
          }
        }
        out.push(cur)
      }
      out
    }
    _ => docs
  }
}

///|
fn run_unset_stage(docs : Array[Value], arg : Value) -> Array[Value] {
  let paths : Array[String] = []
  match arg {
    Str(p) => paths.push(p)
    Arr(ps) =>
      for item in ps {
        match item {
          Str(p) => paths.push(p)
          _ => ()
        }
      }
    _ => ()
  }
  if paths.length() == 0 {
    return docs
  }
  let out : Array[Value] = []
  for doc in docs {
    let mut cur = doc
    for p in paths {
      cur = cur.unset_path(p)
    }
    out.push(cur)
  }
  out
}

///|
fn run_lookup(docs : Array[Value], arg : Value, db : Database?) -> Array[Value] {
  let (from_name, local_field, foreign_field, as_field) = match arg {
    Doc(_) => {
      let f = match arg.get_field("from") {
        Some(Str(s)) => s
        _ => ""
      }
      let lf = match arg.get_field("localField") {
        Some(Str(s)) => s
        _ => ""
      }
      let ff = match arg.get_field("foreignField") {
        Some(Str(s)) => s
        _ => ""
      }
      let a = match arg.get_field("as") {
        Some(Str(s)) => s
        _ => ""
      }
      (f, lf, ff, a)
    }
    _ => ("", "", "", "")
  }
  if from_name.length() == 0 ||
    local_field.length() == 0 ||
    foreign_field.length() == 0 ||
    as_field.length() == 0 {
    return docs
  }
  let foreign_starts_dollar = {
    let fchars = foreign_field.to_array()
    fchars.length() > 0 && fchars[0] == '$'
  }
  let foreign_col = if foreign_starts_dollar {
    None
  } else {
    match db {
      Some(d) => d.get_collection(from_name)
      None => None
    }
  }
  let out : Array[Value] = []
  for doc in docs {
    let matched : Array[Value] = match foreign_col {
      None => []
      Some(fcol) =>
        match doc.get_path(local_field) {
          None => fcol.find(Doc([(foreign_field, Null)]))
          Some(Arr(items)) =>
            if items.length() == 0 {
              []
            } else {
              fcol.find(Doc([(foreign_field, Doc([("$in", Arr(items))]))]))
            }
          Some(v) => fcol.find(Doc([(foreign_field, Doc([("$eq", v)]))]))
        }
    }
    if !path_crosses_array(doc, as_field) {
      out.push(doc.set_path(as_field, Arr(matched)))
    } else {
      out.push(doc)
    }
  }
  out
}

///|
fn run_stage(
  docs : Array[Value],
  op : String,
  arg : Value,
  db : Database?,
) -> Array[Value] {
  if op == "$match" {
    let out : Array[Value] = []
    for doc in docs {
      if matches(doc, arg) {
        out.push(doc)
      }
    }
    out
  } else if op == "$project" {
    let out : Array[Value] = []
    for doc in docs {
      out.push(project_document(doc, arg))
    }
    out
  } else if op == "$addFields" || op == "$set" {
    run_add_fields(docs, arg)
  } else if op == "$unset" {
    run_unset_stage(docs, arg)
  } else if op == "$unwind" {
    run_unwind(docs, arg)
  } else if op == "$group" {
    run_group(docs, arg)
  } else if op == "$sortByCount" {
    run_sort(
      run_group(docs, Doc([("_id", arg), ("count", Doc([("$sum", Int(1))]))])),
      Doc([("count", Int(-1)), ("_id", Int(1))]),
    )
  } else if op == "$lookup" {
    run_lookup(docs, arg, db)
  } else if op == "$sort" {
    run_sort(docs, arg)
  } else if op == "$skip" {
    match stage_count_arg(arg) {
      Some(n) =>
        if n <= 0 {
          docs
        } else if n >= docs.length() {
          []
        } else {
          let out : Array[Value] = []
          for i = n; i < docs.length(); i = i + 1 {
            out.push(docs[i])
          }
          out
        }
      None => docs
    }
  } else if op == "$limit" {
    match stage_count_arg(arg) {
      Some(n) =>
        if n <= 0 {
          []
        } else if n >= docs.length() {
          docs
        } else {
          let out : Array[Value] = []
          for i = 0; i < n; i = i + 1 {
            out.push(docs[i])
          }
          out
        }
      None => docs
    }
  } else if op == "$count" {
    match arg {
      Str(name) =>
        if name.length() == 0 || docs.length() == 0 {
          []
        } else {
          [Doc([(name, Int(docs.length()))])]
        }
      _ => docs
    }
  } else {
    docs
  }
}

///|
fn run_aggregate(
  col : Collection,
  pipeline : Array[Value],
  db : Database?,
) -> Array[Value] {
  let mut start = 0
  let mut docs = if pipeline.length() > 0 {
    match pipeline[0] {
      Doc(pairs) =>
        if pairs.length() == 1 && pairs[0].0 == "$match" {
          start = 1
          col.find(pairs[0].1)
        } else {
          col.docs.copy()
        }
      _ => col.docs.copy()
    }
  } else {
    col.docs.copy()
  }
  for i = start; i < pipeline.length(); i = i + 1 {
    match pipeline[i] {
      Doc(pairs) =>
        for pair in pairs {
          docs = run_stage(docs, pair.0, pair.1, db)
        }
      _ => ()
    }
  }
  docs
}

///|
/// Execute a MongoDB-style aggregation pipeline on this collection.
/// A leading $match stage runs through the query planner (IXSCAN when
/// an eligible index exists).
pub fn Collection::aggregate(
  self : Collection,
  pipeline : Array[Value],
) -> Array[Value] {
  run_aggregate(self, pipeline, None)
}
