///|
/// Update operators: $set, $setOnInsert, $unset, $inc, $mul, $min, $max,
/// $rename, $push ($each), $addToSet ($each), $pop, $pull, $pullAll.
/// An update document without operators replaces the document
/// (keeping _id), following MongoDB semantics.

///|
/// Apply an update document, returning the new document.
pub fn apply_update(document : Value, update : Value) -> Value {
  apply_update_mode(document, update, false)
}

///|
fn apply_update_mode(
  document : Value,
  update : Value,
  is_insert : Bool,
) -> Value {
  match update {
    Doc(fields) => {
      let mut has_ops = false
      for pair in fields {
        let chars = pair.0.to_array()
        if chars.length() > 0 && chars[0] == '$' {
          has_ops = true
        }
      }
      if !has_ops {
        // replacement, preserve _id
        match document.get_field("_id") {
          Some(id) => update.set_path("_id", id)
          None => update
        }
      } else {
        let mut result = document
        for pair in fields {
          result = apply_operator(result, pair.0, pair.1, is_insert)
        }
        result
      }
    }
    _ => document
  }
}

///|
fn apply_operator(
  document : Value,
  op : String,
  operand : Value,
  is_insert : Bool,
) -> Value {
  match operand {
    Doc(fields) => {
      let mut result = document
      for pair in fields {
        let path = pair.0
        let value = pair.1
        if op == "$set" {
          if !path_crosses_array(result, path) {
            result = result.set_path(path, value)
          }
        } else if op == "$setOnInsert" {
          if is_insert && !path_crosses_array(result, path) {
            result = result.set_path(path, value)
          }
        } else if op == "$unset" {
          result = result.unset_path(path)
        } else if op == "$inc" {
          result = inc_path(result, path, value)
        } else if op == "$mul" {
          result = mul_path(result, path, value)
        } else if op == "$min" {
          result = minmax_path(result, path, value, false)
        } else if op == "$max" {
          result = minmax_path(result, path, value, true)
        } else if op == "$rename" {
          result = rename_path(result, path, value)
        } else if op == "$push" {
          result = push_path(result, path, value)
        } else if op == "$addToSet" {
          result = add_to_set_path(result, path, value)
        } else if op == "$pop" {
          result = pop_path(result, path, value)
        } else if op == "$pull" {
          result = pull_path(result, path, value)
        } else if op == "$pullAll" {
          result = pull_all_path(result, path, value)
        }
      }
      result
    }
    _ => document
  }
}

///|
/// Return true when a dotted write path traverses through an array
/// intermediate (which would otherwise overwrite the entire array).
fn path_crosses_array(document : Value, path : String) -> Bool {
  let parts = split_path(path)
  let last = parts.length() - 1
  let mut cur = document
  for i = 0; i < last; i = i + 1 {
    match cur {
      Doc(_) =>
        match cur.get_field(parts[i]) {
          Some(Arr(_)) => return true
          Some(Doc(_) as next) => cur = next
          _ => return false
        }
      _ => return false
    }
  }
  false
}

///|
/// Walk a dotted path for in-place writes without traversing arrays or
/// overwriting non-document intermediates. Returns (writable, current_value).
fn lookup_writable_path(document : Value, path : String) -> (Bool, Value?) {
  let parts = split_path(path)
  let last = parts.length() - 1
  let mut cur = document
  for i = 0; i < last; i = i + 1 {
    match cur {
      Doc(_) =>
        match cur.get_field(parts[i]) {
          None => return (true, None)
          Some(Doc(_) as next) => cur = next
          Some(_) => return (false, None)
        }
      _ => return (false, None)
    }
  }
  match cur {
    Doc(_) => (true, cur.get_field(parts[last]))
    _ => (false, None)
  }
}

///|
fn inc_path(document : Value, path : String, delta : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match (current, delta) {
    (None, Int(d)) => document.set_path(path, Int(d))
    (None, Double(d)) => document.set_path(path, Double(d))
    (Some(Int(c)), Int(d)) => {
      let sum = c.to_int64() + d.to_int64()
      if sum >= -2147483648L && sum <= 2147483647L {
        document.set_path(path, Int(sum.to_int()))
      } else {
        document.set_path(path, Double(c.to_double() + d.to_double()))
      }
    }
    (Some(a), b) =>
      match (a.as_double(), b.as_double()) {
        (Some(x), Some(y)) => document.set_path(path, Double(x + y))
        _ => document
      }
    _ => document
  }
}

///|
fn mul_path(document : Value, path : String, factor : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match (current, factor) {
    (None, Int(_)) => document.set_path(path, Int(0))
    (None, Double(_)) => document.set_path(path, Double(0.0))
    (Some(Int(c)), Int(f)) => {
      let prod = c.to_int64() * f.to_int64()
      if prod >= -2147483648L && prod <= 2147483647L {
        document.set_path(path, Int(prod.to_int()))
      } else {
        document.set_path(path, Double(c.to_double() * f.to_double()))
      }
    }
    (Some(a), b) =>
      match (a.as_double(), b.as_double()) {
        (Some(x), Some(y)) => document.set_path(path, Double(x * y))
        _ => document
      }
    _ => document
  }
}

///|
fn minmax_path(
  document : Value,
  path : String,
  value : Value,
  is_max : Bool,
) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match current {
    None => document.set_path(path, value)
    Some(cur) => {
      let cmp = compare_values(value, cur)
      if (is_max && cmp > 0) || (!is_max && cmp < 0) {
        document.set_path(path, value)
      } else {
        document
      }
    }
  }
}

///|
fn is_path_prefix(a : String, b : String) -> Bool {
  let pa = split_path(a)
  let pb = split_path(b)
  if pa.length() > pb.length() {
    return false
  }
  for i = 0; i < pa.length(); i = i + 1 {
    if pa[i] != pb[i] {
      return false
    }
  }
  true
}

///|
fn rename_path(document : Value, old_path : String, value : Value) -> Value {
  match value {
    Str(new_path) => {
      if old_path == new_path ||
        is_path_prefix(old_path, new_path) ||
        is_path_prefix(new_path, old_path) {
        return document
      }
      let (writable, current) = lookup_writable_path(document, old_path)
      if !writable {
        return document
      }
      match current {
        Some(val) =>
          if !path_crosses_array(document, new_path) {
            let without = document.unset_path(old_path)
            if !path_crosses_array(without, new_path) {
              without.set_path(new_path, val)
            } else {
              document
            }
          } else {
            document
          }
        None => document
      }
    }
    _ => document
  }
}

///|
fn push_single(
  document : Value,
  path : String,
  current : Value?,
  value : Value,
) -> Value {
  match current {
    None => document.set_path(path, Arr([value]))
    Some(Arr(items)) => {
      let next = items.copy()
      next.push(value)
      document.set_path(path, Arr(next))
    }
    Some(_) => document
  }
}

///|
fn push_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match value {
    Doc(fs) =>
      if fs.length() == 1 && fs[0].0 == "$each" {
        match fs[0].1 {
          Arr(batch) =>
            match current {
              None => document.set_path(path, Arr(batch.copy()))
              Some(Arr(items)) => {
                let next = items.copy()
                for item in batch {
                  next.push(item)
                }
                document.set_path(path, Arr(next))
              }
              Some(_) => document
            }
          _ => document
        }
      } else {
        push_single(document, path, current, value)
      }
    _ => push_single(document, path, current, value)
  }
}

///|
fn append_unique_value(items : Array[Value], value : Value) -> Unit {
  for item in items {
    if values_equal(item, value) {
      return
    }
  }
  items.push(value)
}

///|
fn add_to_set_single(
  document : Value,
  path : String,
  current : Value?,
  value : Value,
) -> Value {
  match current {
    None => document.set_path(path, Arr([value]))
    Some(Arr(items)) => {
      for item in items {
        if values_equal(item, value) {
          return document
        }
      }
      let next = items.copy()
      next.push(value)
      document.set_path(path, Arr(next))
    }
    Some(_) => document
  }
}

///|
fn add_to_set_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match value {
    Doc(fs) =>
      if fs.length() == 1 && fs[0].0 == "$each" {
        match fs[0].1 {
          Arr(batch) =>
            match current {
              None => {
                let next : Array[Value] = []
                for item in batch {
                  append_unique_value(next, item)
                }
                document.set_path(path, Arr(next))
              }
              Some(Arr(items)) => {
                let next = items.copy()
                for item in batch {
                  append_unique_value(next, item)
                }
                document.set_path(path, Arr(next))
              }
              Some(_) => document
            }
          _ => document
        }
      } else {
        add_to_set_single(document, path, current, value)
      }
    _ => add_to_set_single(document, path, current, value)
  }
}

///|
fn pop_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  let dir = match value {
    Int(n) => if n < 0 { -1 } else if n > 0 { 1 } else { 0 }
    Double(d) =>
      if d.is_nan() {
        0
      } else if d < 0.0 {
        -1
      } else if d > 0.0 {
        1
      } else {
        0
      }
    _ => 0
  }
  if dir == 0 {
    return document
  }
  match current {
    Some(Arr(items)) => {
      if items.length() == 0 {
        return document
      }
      let next : Array[Value] = []
      if dir < 0 {
        for i = 1; i < items.length(); i = i + 1 {
          next.push(items[i])
        }
      } else {
        for i = 0; i < items.length() - 1; i = i + 1 {
          next.push(items[i])
        }
      }
      document.set_path(path, Arr(next))
    }
    _ => document
  }
}

///|
fn pull_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match current {
    Some(Arr(items)) => {
      let kept : Array[Value] = []
      for item in items {
        if !values_equal(item, value) {
          kept.push(item)
        }
      }
      document.set_path(path, Arr(kept))
    }
    _ => document
  }
}

///|
fn pull_all_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
  match (current, value) {
    (Some(Arr(items)), Arr(targets)) => {
      let kept : Array[Value] = []
      for item in items {
        let mut drop = false
        for target in targets {
          if values_equal(item, target) {
            drop = true
            break
          }
        }
        if !drop {
          kept.push(item)
        }
      }
      document.set_path(path, Arr(kept))
    }
    _ => document
  }
}
