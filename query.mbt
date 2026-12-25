///|
/// MQL query subset matching.
///
/// Supported: implicit AND of field conditions, $and/$or/$nor,
/// $eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch, nested dotted
/// paths, and array semantics (a condition on an array field
/// matches if any element matches; equality against an array
/// matches the whole array or any element).

///|
/// Does a document match a filter document?
pub fn matches(document : Value, filter : Value) -> Bool {
  match filter {
    Doc(conditions) => {
      let mut ok = true
      for pair in conditions {
        if !match_condition(document, pair.0, pair.1) {
          ok = false
        }
      }
      ok
    }
    _ => false
  }
}

///|
fn match_condition(document : Value, key : String, condition : Value) -> Bool {
  if key == "$and" {
    match condition {
      Arr(subs) => {
        let mut ok = true
        for sub in subs {
          if !matches(document, sub) {
            ok = false
          }
        }
        ok
      }
      _ => false
    }
  } else if key == "$or" {
    match condition {
      Arr(subs) => {
        let mut ok = false
        for sub in subs {
          if matches(document, sub) {
            ok = true
          }
        }
        ok
      }
      _ => false
    }
  } else if key == "$nor" {
    match condition {
      Arr(subs) => {
        let mut ok = true
        for sub in subs {
          if matches(document, sub) {
            ok = false
          }
        }
        ok
      }
      _ => false
    }
  } else {
    let chars = key.to_array()
    if chars.length() > 0 && chars[0] == '$' {
      false
    } else {
      let actual = document.get_path(key)
      match_condition_value(actual, condition)
    }
  }
}

///|
/// Is this condition an operator document (all keys start with $)?
fn is_operator_doc(condition : Value) -> Bool {
  match condition {
    Doc(fields) =>
      if fields.length() == 0 {
        false
      } else {
        let mut all_ops = true
        for pair in fields {
          let chars = pair.0.to_array()
          if chars.length() == 0 || chars[0] != '$' {
            all_ops = false
          }
        }
        all_ops
      }
    _ => false
  }
}

///|
/// Is this a non-empty document whose keys are all value-level query operators?
/// Logical document operators ($and/$or/$nor) return false.
fn is_value_operator_doc(condition : Value) -> Bool {
  match condition {
    Doc(fields) =>
      if fields.length() == 0 {
        false
      } else {
        for pair in fields {
          let k = pair.0
          if k != "$eq" &&
            k != "$ne" &&
            k != "$gt" &&
            k != "$gte" &&
            k != "$lt" &&
            k != "$lte" &&
            k != "$in" &&
            k != "$nin" &&
            k != "$exists" &&
            k != "$elemMatch" {
            return false
          }
        }
        true
      }
    _ => false
  }
}

///|
fn match_condition_value(actual : Value?, condition : Value) -> Bool {
  if is_operator_doc(condition) {
    match condition {
      Doc(ops) => {
        let mut ok = true
        for pair in ops {
          if !match_operator(actual, pair.0, pair.1) {
            ok = false
          }
        }
        ok
      }
      _ => false
    }
  } else {
    // implicit $eq
    match_operator(actual, "$eq", condition)
  }
}

///|
fn match_operator(actual : Value?, op : String, operand : Value) -> Bool {
  if op == "$exists" {
    let want = match operand {
      Bool(b) => b
      _ => true
    }
    (actual is Some(_)) == want
  } else if op == "$eq" {
    eq_match(actual, operand)
  } else if op == "$ne" {
    !eq_match(actual, operand)
  } else if op == "$in" {
    match operand {
      Arr(options) => {
        let mut ok = false
        for option in options {
          if eq_match(actual, option) {
            ok = true
          }
        }
        ok
      }
      _ => false
    }
  } else if op == "$nin" {
    match operand {
      Arr(options) => {
        let mut ok = true
        for option in options {
          if eq_match(actual, option) {
            ok = false
          }
        }
        ok
      }
      _ => false
    }
  } else if op == "$gt" || op == "$gte" || op == "$lt" || op == "$lte" {
    range_match(actual, op, operand)
  } else if op == "$elemMatch" {
    // one array element must satisfy the whole operand: a
    // value-operator document applies to the element itself,
    // a document (including $and/$or/$nor) matches the element
    // as a document, anything else is equality
    match actual {
      Some(Arr(items)) => {
        let mut ok = false
        for item in items {
          let hit = if is_value_operator_doc(operand) {
            match_condition_value(Some(item), operand)
          } else {
            match operand {
              Doc(_) => matches(item, operand)
              _ => values_equal(item, operand)
            }
          }
          if hit {
            ok = true
          }
        }
        ok
      }
      _ => false
    }
  } else {
    false
  }
}

///|
/// Equality with array semantics: matches the value itself, or any
/// element if the stored value is an array. Missing field equals
/// only Null (MongoDB semantics).
fn eq_match(actual : Value?, operand : Value) -> Bool {
  match actual {
    None => operand is Null
    Some(value) =>
      if values_equal(value, operand) {
        true
      } else {
        match value {
          Arr(items) => {
            let mut ok = false
            for item in items {
              if values_equal(item, operand) {
                ok = true
              }
            }
            ok
          }
          _ => false
        }
      }
  }
}

///|
/// Range comparison; array fields match if any element satisfies.
fn range_match(actual : Value?, op : String, operand : Value) -> Bool {
  match actual {
    None => false
    Some(value) => {
      let candidates = match value {
        Arr(items) => items
        _ => [value]
      }
      let mut ok = false
      for candidate in candidates {
        let cmp = compare_values(candidate, operand)
        let hit = if op == "$gt" {
          cmp > 0
        } else if op == "$gte" {
          cmp >= 0
        } else if op == "$lt" {
          cmp < 0
        } else {
          cmp <= 0
        }
        if hit {
          ok = true
        }
      }
      ok
    }
  }
}
