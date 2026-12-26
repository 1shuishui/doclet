///|
/// MQL query subset matching.
///
/// Supported: implicit AND of field conditions, $and/$or/$nor,
/// $eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch/$size/$regex/
/// $options/$type/$all/$not, nested dotted paths, and array semantics
/// (a condition on an array field matches if any element matches;
/// equality against an array matches the whole array or any element).

///|
/// Does a document match a filter document?
pub fn matches(document : Value, filter : Value) -> Bool {
  match filter {
    Doc(conditions) => {
      if conditions.length() == 0 {
        return true
      }
      if !(document is Doc(_)) {
        return false
      }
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
            k != "$elemMatch" &&
            k != "$size" &&
            k != "$regex" &&
            k != "$options" &&
            k != "$type" &&
            k != "$all" &&
            k != "$not" {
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
        let has_regex = condition.get_field("$regex") is Some(_)
        let regex_opts = match condition.get_field("$options") {
          Some(Str(s)) => s
          _ => ""
        }
        let mut ok = true
        for pair in ops {
          if pair.0 == "$regex" {
            let hit = match (actual, pair.1) {
              (Some(Str(s)), Str(pat)) =>
                regex_match(s, pat, options=regex_opts)
              (Some(Arr(items)), Str(pat)) => {
                let mut found = false
                for item in items {
                  match item {
                    Str(s) =>
                      if regex_match(s, pat, options=regex_opts) {
                        found = true
                        break
                      }
                    _ => ()
                  }
                }
                found
              }
              _ => false
            }
            if !hit {
              ok = false
            }
          } else if pair.0 == "$options" {
            if !has_regex || !(pair.1 is Str(_)) {
              ok = false
            }
          } else if !match_operator(actual, pair.0, pair.1) {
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
fn value_is_type(v : Value, t : String) -> Bool {
  match (v, t) {
    (Null, "null") => true
    (Bool(_), "bool") | (Bool(_), "boolean") => true
    (Int(_), "int") | (Int(_), "int32") => true
    (Double(_), "double") => true
    (Int(_), "number") | (Double(_), "number") => true
    (Str(_), "string") => true
    (Arr(_), "array") => true
    (Doc(_), "object") | (Doc(_), "doc") => true
    _ => false
  }
}

///|
fn value_matches_type_operand(v : Value, operand : Value) -> Bool {
  match operand {
    Str(t) => value_is_type(v, t)
    Arr(ts) => {
      for item in ts {
        match item {
          Str(t) => if value_is_type(v, t) { return true }
          _ => ()
        }
      }
      false
    }
    _ => false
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
  } else if op == "$size" {
    match (actual, operand) {
      (Some(Arr(items)), Int(n)) => items.length() == n
      (Some(Arr(items)), Double(d)) =>
        !d.is_nan() && !d.is_inf() && items.length().to_double() == d
      _ => false
    }
  } else if op == "$type" {
    match actual {
      None => false
      Some(Arr(items)) => {
        if value_matches_type_operand(Arr(items), operand) {
          return true
        }
        for item in items {
          if value_matches_type_operand(item, operand) {
            return true
          }
        }
        false
      }
      Some(v) => value_matches_type_operand(v, operand)
    }
  } else if op == "$all" {
    match (actual, operand) {
      (Some(_), Arr(reqs)) => {
        if reqs.length() == 0 {
          return false
        }
        for req in reqs {
          let hit = match req {
            Doc(fs) =>
              if fs.length() == 1 && fs[0].0 == "$elemMatch" {
                match_operator(actual, "$elemMatch", fs[0].1)
              } else {
                eq_match(actual, req)
              }
            _ => eq_match(actual, req)
          }
          if !hit {
            return false
          }
        }
        true
      }
      _ => false
    }
  } else if op == "$not" {
    if is_valid_not_operand(operand) {
      !match_condition_value(actual, operand)
    } else {
      false
    }
  } else {
    false
  }
}

///|
fn is_valid_not_operand(operand : Value) -> Bool {
  if !is_value_operator_doc(operand) {
    return false
  }
  match operand {
    Doc(pairs) => {
      let mut has_regex = false
      let mut has_options = false
      for pair in pairs {
        if pair.0 == "$regex" {
          has_regex = true
          match pair.1 {
            Str(pat) => if compile_regex(pat, false) is None { return false }
            _ => return false
          }
        } else if pair.0 == "$options" {
          has_options = true
          match pair.1 {
            Str(opts) => if !valid_regex_options(opts) { return false }
            _ => return false
          }
        }
      }
      if has_options && !has_regex {
        return false
      }
      true
    }
    _ => false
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
