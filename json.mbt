///|
/// JSON encoding/decoding for Value. Used by the CLI, examples and
/// the persistence interface (snapshots are JSON text).

///|
/// Encode a value as compact JSON.
pub fn Value::to_json(self : Value) -> String {
  let buf = StringBuilder::StringBuilder()
  write_json(self, buf)
  buf.to_string()
}

///|
fn write_json(v : Value, buf : StringBuilder) -> Unit {
  match v {
    Null => buf.write_string("null")
    Bool(b) => buf.write_string(if b { "true" } else { "false" })
    Int(i) => buf.write_string(i.to_string())
    Double(d) =>
      buf.write_string(
        if d.is_nan() || d.is_inf() {
          "null"
        } else {
          d.to_string()
        },
      )
    Str(s) => {
      buf.write_char('"')
      write_escaped_json(s, buf)
      buf.write_char('"')
    }
    Arr(items) => {
      buf.write_char('[')
      for i = 0; i < items.length(); i = i + 1 {
        if i > 0 {
          buf.write_char(',')
        }
        write_json(items[i], buf)
      }
      buf.write_char(']')
    }
    Doc(fields) => {
      buf.write_char('{')
      for i = 0; i < fields.length(); i = i + 1 {
        if i > 0 {
          buf.write_char(',')
        }
        buf.write_char('"')
        write_escaped_json(fields[i].0, buf)
        buf.write_string("\":")
        write_json(fields[i].1, buf)
      }
      buf.write_char('}')
    }
  }
}

///|
fn hex_digit(n : Int32) -> String {
  match n {
    0 => "0"
    1 => "1"
    2 => "2"
    3 => "3"
    4 => "4"
    5 => "5"
    6 => "6"
    7 => "7"
    8 => "8"
    9 => "9"
    10 => "a"
    11 => "b"
    12 => "c"
    13 => "d"
    14 => "e"
    _ => "f"
  }
}

///|
fn write_escaped_json(s : String, buf : StringBuilder) -> Unit {
  for c in s.to_array() {
    if c == '"' {
      buf.write_string("\\\"")
    } else if c == '\\' {
      buf.write_string("\\\\")
    } else if c == '\n' {
      buf.write_string("\\n")
    } else if c == '\r' {
      buf.write_string("\\r")
    } else if c == '\t' {
      buf.write_string("\\t")
    } else if c == '\b' {
      buf.write_string("\\b")
    } else if c == '\u{0c}' {
      buf.write_string("\\f")
    } else if c.to_int() < 0x20 {
      let code = c.to_int()
      buf.write_string("\\u00")
      buf.write_string(hex_digit(code / 16))
      buf.write_string(hex_digit(code % 16))
    } else {
      buf.write_char(c)
    }
  }
}

///|
let max_json_depth : Int32 = 256

///|
/// Parse JSON text into a Value. Numbers without '.'/'e' become Int,
/// others Double. Returns None on malformed or deeply nested input.
pub fn parse_json(text : String) -> Value? {
  let parser : JsonParser = { chars: text.to_array(), pos: 0, depth: 0, }
  let value = parse_value(parser)
  skip_ws(parser)
  match value {
    Some(v) => if parser.pos == parser.chars.length() { Some(v) } else { None }
    None => None
  }
}

///|
priv struct JsonParser {
  chars : Array[Char]
  mut pos : Int32
  mut depth : Int32
}

///|
fn skip_ws(p : JsonParser) -> Unit {
  while p.pos < p.chars.length() &&
        (
          p.chars[p.pos] == ' ' ||
          p.chars[p.pos] == '\n' ||
          p.chars[p.pos] == '\t' ||
          p.chars[p.pos] == '\r'
        ) {
    p.pos = p.pos + 1
  }
}

///|
fn peek(p : JsonParser) -> Char? {
  if p.pos < p.chars.length() {
    Some(p.chars[p.pos])
  } else {
    None
  }
}

///|
fn parse_value(p : JsonParser) -> Value? {
  skip_ws(p)
  match peek(p) {
    Some('{') => parse_object(p)
    Some('[') => parse_array(p)
    Some('"') =>
      match parse_string(p) {
        Some(s) => Some(Str(s))
        None => None
      }
    Some('t') => parse_literal(p, "true", Bool(true))
    Some('f') => parse_literal(p, "false", Bool(false))
    Some('n') => parse_literal(p, "null", Null)
    Some(_) => parse_number(p)
    None => None
  }
}

///|
fn parse_literal(p : JsonParser, word : String, value : Value) -> Value? {
  let letters = word.to_array()
  let mut ok = true
  for i = 0; i < letters.length(); i = i + 1 {
    if p.pos + i >= p.chars.length() || p.chars[p.pos + i] != letters[i] {
      ok = false
    }
  }
  if ok {
    p.pos = p.pos + letters.length()
    Some(value)
  } else {
    None
  }
}

///|
fn hex_value(c : Char) -> Int32? {
  if c >= '0' && c <= '9' {
    Some(c.to_int() - '0'.to_int())
  } else if c >= 'a' && c <= 'f' {
    Some(c.to_int() - 'a'.to_int() + 10)
  } else if c >= 'A' && c <= 'F' {
    Some(c.to_int() - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn parse_hex4(chars : Array[Char], start : Int32) -> Int32? {
  if start + 4 > chars.length() {
    return None
  }
  let mut code = 0
  for i = 0; i < 4; i = i + 1 {
    match hex_value(chars[start + i]) {
      Some(d) => code = code * 16 + d
      None => return None
    }
  }
  Some(code)
}

///|
fn parse_string(p : JsonParser) -> String? {
  if peek(p) != Some('"') {
    return None
  }
  p.pos = p.pos + 1
  let out = StringBuilder::StringBuilder()
  let mut closed = false
  while p.pos < p.chars.length() && !closed {
    let c = p.chars[p.pos]
    if c == '"' {
      closed = true
      p.pos = p.pos + 1
    } else if c == '\\' {
      if p.pos + 1 >= p.chars.length() {
        return None
      }
      let e = p.chars[p.pos + 1]
      if e == 'n' {
        out.write_char('\n')
        p.pos = p.pos + 2
      } else if e == 't' {
        out.write_char('\t')
        p.pos = p.pos + 2
      } else if e == 'r' {
        out.write_char('\r')
        p.pos = p.pos + 2
      } else if e == 'b' {
        out.write_char('\b')
        p.pos = p.pos + 2
      } else if e == 'f' {
        out.write_char('\u{0c}')
        p.pos = p.pos + 2
      } else if e == '/' {
        out.write_char('/')
        p.pos = p.pos + 2
      } else if e == '"' || e == '\\' {
        out.write_char(e)
        p.pos = p.pos + 2
      } else if e == 'u' {
        match parse_hex4(p.chars, p.pos + 2) {
          Some(code) =>
            if code >= 0xD800 && code <= 0xDBFF {
              // high surrogate: must be followed immediately by \uXXXX low surrogate
              if p.pos + 12 > p.chars.length() ||
                p.chars[p.pos + 6] != '\\' ||
                p.chars[p.pos + 7] != 'u' {
                return None
              }
              match parse_hex4(p.chars, p.pos + 8) {
                Some(lo) =>
                  if lo >= 0xDC00 && lo <= 0xDFFF {
                    let scalar = 0x10000 +
                      ((code - 0xD800) << 10) +
                      (lo - 0xDC00)
                    match scalar.to_char() {
                      Some(ch) => {
                        out.write_char(ch)
                        p.pos = p.pos + 12
                      }
                      None => return None
                    }
                  } else {
                    return None
                  }
                None => return None
              }
            } else if code >= 0xDC00 && code <= 0xDFFF {
              return None
            } else {
              match code.to_char() {
                Some(ch) => {
                  out.write_char(ch)
                  p.pos = p.pos + 6
                }
                None => return None
              }
            }
          None => return None
        }
      } else {
        return None
      }
    } else if c.to_int() < 0x20 {
      return None
    } else {
      out.write_char(c)
      p.pos = p.pos + 1
    }
  }
  if closed {
    Some(out.to_string())
  } else {
    None
  }
}

///|
fn parse_object(p : JsonParser) -> Value? {
  if p.depth >= max_json_depth {
    return None
  }
  p.depth = p.depth + 1
  p.pos = p.pos + 1 // '{'
  let fields : Array[(String, Value)] = []
  skip_ws(p)
  if peek(p) == Some('}') {
    p.pos = p.pos + 1
    p.depth = p.depth - 1
    return Some(Doc(fields))
  }
  let mut ok = true
  let mut done = false
  while ok && !done {
    skip_ws(p)
    match parse_string(p) {
      Some(key) => {
        skip_ws(p)
        if peek(p) != Some(':') {
          ok = false
        } else {
          p.pos = p.pos + 1
          match parse_value(p) {
            Some(v) => {
              let mut replaced = false
              for i = 0; i < fields.length(); i = i + 1 {
                if fields[i].0 == key {
                  fields[i] = (key, v)
                  replaced = true
                  break
                }
              }
              if !replaced {
                fields.push((key, v))
              }
            }
            None => ok = false
          }
        }
      }
      None => ok = false
    }
    if ok {
      skip_ws(p)
      if peek(p) == Some(',') {
        p.pos = p.pos + 1
      } else if peek(p) == Some('}') {
        p.pos = p.pos + 1
        done = true
      } else {
        ok = false
      }
    }
  }
  p.depth = p.depth - 1
  if ok && done {
    Some(Doc(fields))
  } else {
    None
  }
}

///|
fn parse_array(p : JsonParser) -> Value? {
  if p.depth >= max_json_depth {
    return None
  }
  p.depth = p.depth + 1
  p.pos = p.pos + 1 // '['
  let items : Array[Value] = []
  skip_ws(p)
  if peek(p) == Some(']') {
    p.pos = p.pos + 1
    p.depth = p.depth - 1
    return Some(Arr(items))
  }
  let mut ok = true
  let mut done = false
  while ok && !done {
    match parse_value(p) {
      Some(v) => items.push(v)
      None => ok = false
    }
    if ok {
      skip_ws(p)
      if peek(p) == Some(',') {
        p.pos = p.pos + 1
      } else if peek(p) == Some(']') {
        p.pos = p.pos + 1
        done = true
      } else {
        ok = false
      }
    }
  }
  p.depth = p.depth - 1
  if ok && done {
    Some(Arr(items))
  } else {
    None
  }
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn parse_double_finite(text : String) -> Value? {
  try {
    let d = @string.parse_double(text)
    if !d.is_nan() && !d.is_inf() {
      Some(Double(d))
    } else {
      None
    }
  } catch {
    _ => None
  }
}

///|
fn parse_number(p : JsonParser) -> Value? {
  let start = p.pos
  let len = p.chars.length()
  if p.pos < len && p.chars[p.pos] == '-' {
    p.pos = p.pos + 1
  }
  if p.pos >= len {
    return None
  }
  let first = p.chars[p.pos]
  if first == '0' {
    p.pos = p.pos + 1
  } else if first >= '1' && first <= '9' {
    while p.pos < len && is_digit(p.chars[p.pos]) {
      p.pos = p.pos + 1
    }
  } else {
    return None
  }
  let mut is_double = false
  if p.pos < len && p.chars[p.pos] == '.' {
    is_double = true
    p.pos = p.pos + 1
    if p.pos >= len || !is_digit(p.chars[p.pos]) {
      return None
    }
    while p.pos < len && is_digit(p.chars[p.pos]) {
      p.pos = p.pos + 1
    }
  }
  if p.pos < len && (p.chars[p.pos] == 'e' || p.chars[p.pos] == 'E') {
    is_double = true
    p.pos = p.pos + 1
    if p.pos < len && (p.chars[p.pos] == '+' || p.chars[p.pos] == '-') {
      p.pos = p.pos + 1
    }
    if p.pos >= len || !is_digit(p.chars[p.pos]) {
      return None
    }
    while p.pos < len && is_digit(p.chars[p.pos]) {
      p.pos = p.pos + 1
    }
  }
  let buf = StringBuilder::StringBuilder()
  for i = start; i < p.pos; i = i + 1 {
    buf.write_char(p.chars[i])
  }
  let text = buf.to_string()
  if is_double {
    parse_double_finite(text)
  } else {
    Some(Int(@string.parse_int(text))) catch {
      _ => parse_double_finite(text)
    }
  }
}
