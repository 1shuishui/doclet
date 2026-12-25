///|
/// Update operators: $set, $unset, $inc, $push, $pull.
/// An update document without operators replaces the document
/// (keeping _id), following MongoDB semantics.

///|
/// Apply an update document, returning the new document.
pub fn apply_update(document : Value, update : Value) -> Value {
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
          result = apply_operator(result, pair.0, pair.1)
        }
        result
      }
    }
    _ => document
  }
}

///|
fn apply_operator(document : Value, op : String, operand : Value) -> Value {
  match operand {
    Doc(fields) => {
      let mut result = document
      for pair in fields {
        let path = pair.0
        let value = pair.1
        if op == "$set" {
          result = result.set_path(path, value)
        } else if op == "$unset" {
          result = result.unset_path(path)
        } else if op == "$inc" {
          result = inc_path(result, path, value)
        } else if op == "$push" {
          result = push_path(result, path, value)
        } else if op == "$pull" {
          result = pull_path(result, path, value)
        }
      }
      result
    }
    _ => document
  }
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
fn push_path(document : Value, path : String, value : Value) -> Value {
  let (writable, current) = lookup_writable_path(document, path)
  if !writable {
    return document
  }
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
