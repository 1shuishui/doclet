///|
/// Pure MoonBit linear-time Thompson NFA regex engine (zero external deps).
///
/// Supports alternation (|), grouping ((...), (?:...)), anchors (^, $),
/// wildcard (.), character classes ([...], [^...], ranges, \d/\D/\w/\W/\s/\S),
/// escapes (\n, \r, \t, \x), and quantifiers (*, +, ?, {m}, {m,}, {m,n}, lazy ?).
/// Guaranteed O(states * text_len) matching time with safety caps against
/// excessive depth, state blow-up, and huge repetition counts.

///|
let max_regex_depth : Int32 = 64

///|
let max_regex_states : Int32 = 4096

///|
let max_regex_repeat : Int32 = 256

///|
priv enum ClassAtom {
  Single(Char)
  Range(Char, Char)
  Digit
  NotDigit
  Word
  NotWord
  Space
  NotSpace
}

///|
priv enum NfaState {
  Match
  Epsilon(Int32)
  Split(Int32, Int32)
  AnchorStart(Int32)
  AnchorEnd(Int32)
  AnyChar(Bool, Int32)
  Lit(Char, Int32)
  Class(Bool, Array[ClassAtom], Int32)
}

///|
priv struct Nfa {
  states : Array[NfaState]
  start : Int32
}

///|
priv enum RegexAst {
  Empty
  Any
  StartAnchor
  EndAnchor
  Literal(Char)
  CharClass(Bool, Array[ClassAtom])
  Concat(Array[RegexAst])
  Alt(Array[RegexAst])
  Repeat(RegexAst, Int32, Int32?)
}

///|
priv struct RegexParser {
  chars : Array[Char]
  mut pos : Int32
  mut depth : Int32
}

///|
fn ascii_lower(c : Char) -> Char {
  if c >= 'A' && c <= 'Z' {
    match (c.to_int() + 32).to_char() {
      Some(ch) => ch
      None => c
    }
  } else {
    c
  }
}

///|
fn is_ascii_alpha(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn ascii_swap_case(c : Char) -> Char {
  if c >= 'a' && c <= 'z' {
    match (c.to_int() - 32).to_char() {
      Some(ch) => ch
      None => c
    }
  } else if c >= 'A' && c <= 'Z' {
    match (c.to_int() + 32).to_char() {
      Some(ch) => ch
      None => c
    }
  } else {
    c
  }
}

///|
fn is_digit_char(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_word_char(c : Char) -> Bool {
  is_ascii_alpha(c) || is_digit_char(c) || c == '_'
}

///|
fn is_space_char(c : Char) -> Bool {
  c == ' ' ||
  c == '\t' ||
  c == '\n' ||
  c == '\r' ||
  c == '\u{0c}' ||
  c == '\u{0b}'
}

///|
fn match_atom(c : Char, atom : ClassAtom, icase : Bool) -> Bool {
  match atom {
    Single(ch) =>
      if icase {
        ascii_lower(c) == ascii_lower(ch)
      } else {
        c == ch
      }
    Range(lo, hi) =>
      (c >= lo && c <= hi) ||
      (
        icase &&
        is_ascii_alpha(c) &&
        ({
          let s = ascii_swap_case(c)
          s >= lo && s <= hi
        })
      )
    Digit => is_digit_char(c)
    NotDigit => !is_digit_char(c)
    Word => is_word_char(c)
    NotWord => !is_word_char(c)
    Space => is_space_char(c)
    NotSpace => !is_space_char(c)
  }
}

///|
fn match_class(
  c : Char,
  negated : Bool,
  atoms : Array[ClassAtom],
  icase : Bool,
) -> Bool {
  let mut hit = false
  for atom in atoms {
    if match_atom(c, atom, icase) {
      hit = true
      break
    }
  }
  if negated {
    !hit
  } else {
    hit
  }
}

///|
fn parse_escape_atom(c : Char) -> ClassAtom {
  match c {
    'd' => Digit
    'D' => NotDigit
    'w' => Word
    'W' => NotWord
    's' => Space
    'S' => NotSpace
    'n' => Single('\n')
    'r' => Single('\r')
    't' => Single('\t')
    'f' => Single('\u{0c}')
    'v' => Single('\u{0b}')
    _ => Single(c)
  }
}

///|
fn parse_class_escape(p : RegexParser) -> ClassAtom? {
  if p.pos >= p.chars.length() {
    return None
  }
  let e = p.chars[p.pos]
  p.pos = p.pos + 1
  Some(parse_escape_atom(e))
}

///|
fn parse_char_class(p : RegexParser) -> RegexAst? {
  // Assumes '[' already consumed
  let len = p.chars.length()
  if p.pos >= len {
    return None
  }
  let negated = if p.chars[p.pos] == '^' {
    p.pos = p.pos + 1
    true
  } else {
    false
  }
  let atoms : Array[ClassAtom] = []
  let mut first = true
  while p.pos < len {
    let c = p.chars[p.pos]
    if c == ']' && !first {
      p.pos = p.pos + 1
      return Some(CharClass(negated, atoms))
    }
    first = false
    let atom = if c == '\\' {
      p.pos = p.pos + 1
      match parse_class_escape(p) {
        Some(a) => a
        None => return None
      }
    } else {
      p.pos = p.pos + 1
      Single(c)
    }
    // Check for range lo-hi when lo is a single char and next char is not ']'
    match atom {
      Single(lo) =>
        if p.pos + 1 < len && p.chars[p.pos] == '-' && p.chars[p.pos + 1] != ']' {
          p.pos = p.pos + 1 // skip '-'
          let end_atom = if p.chars[p.pos] == '\\' {
            p.pos = p.pos + 1
            match parse_class_escape(p) {
              Some(a) => a
              None => return None
            }
          } else {
            let ch = p.chars[p.pos]
            p.pos = p.pos + 1
            Single(ch)
          }
          match end_atom {
            Single(hi) => {
              if hi < lo {
                return None
              }
              atoms.push(Range(lo, hi))
            }
            _ => {
              atoms.push(Single(lo))
              atoms.push(Single('-'))
              atoms.push(end_atom)
            }
          }
        } else {
          atoms.push(atom)
        }
      _ => atoms.push(atom)
    }
  }
  None
}

///|
fn parse_brace_quantifier(p : RegexParser) -> (Bool, Int32, Int32?) {
  // Returns (ok, min, max_opt). On syntax mismatch, leaves p.pos unchanged
  // and returns (false, 0, None). On range overflow/inversion, returns
  // (false, -1, None) to signal regex rejection.
  let saved = p.pos
  let len = p.chars.length()
  if p.pos >= len || p.chars[p.pos] != '{' {
    return (false, 0, None)
  }
  p.pos = p.pos + 1
  if p.pos >= len || !is_digit_char(p.chars[p.pos]) {
    p.pos = saved
    return (false, 0, None)
  }
  let mut min_val = 0
  let mut min_overflow = false
  while p.pos < len && is_digit_char(p.chars[p.pos]) {
    let d = p.chars[p.pos].to_int() - '0'.to_int()
    if min_val > max_regex_repeat {
      min_overflow = true
    } else {
      min_val = min_val * 10 + d
      if min_val > max_regex_repeat {
        min_overflow = true
      }
    }
    p.pos = p.pos + 1
  }
  if p.pos >= len {
    p.pos = saved
    return (false, 0, None)
  }
  if p.chars[p.pos] == '}' {
    p.pos = p.pos + 1
    if min_overflow {
      return (false, -1, None)
    }
    return (true, min_val, Some(min_val))
  }
  if p.chars[p.pos] != ',' {
    p.pos = saved
    return (false, 0, None)
  }
  p.pos = p.pos + 1
  if p.pos >= len {
    p.pos = saved
    return (false, 0, None)
  }
  if p.chars[p.pos] == '}' {
    p.pos = p.pos + 1
    if min_overflow {
      return (false, -1, None)
    }
    return (true, min_val, None)
  }
  if !is_digit_char(p.chars[p.pos]) {
    p.pos = saved
    return (false, 0, None)
  }
  let mut max_val = 0
  let mut max_overflow = false
  while p.pos < len && is_digit_char(p.chars[p.pos]) {
    let d = p.chars[p.pos].to_int() - '0'.to_int()
    if max_val > max_regex_repeat {
      max_overflow = true
    } else {
      max_val = max_val * 10 + d
      if max_val > max_regex_repeat {
        max_overflow = true
      }
    }
    p.pos = p.pos + 1
  }
  if p.pos >= len || p.chars[p.pos] != '}' {
    p.pos = saved
    return (false, 0, None)
  }
  p.pos = p.pos + 1
  if min_overflow || max_overflow || max_val < min_val {
    return (false, -1, None)
  }
  (true, min_val, Some(max_val))
}

///|
fn parse_regex_atom(p : RegexParser) -> RegexAst? {
  let len = p.chars.length()
  if p.pos >= len {
    return None
  }
  let c = p.chars[p.pos]
  if c == '*' || c == '+' || c == '?' {
    return None
  }
  if c == '{' {
    let (ok, min_v, _) = parse_brace_quantifier(p)
    if ok || min_v == -1 {
      return None
    }
  }
  if c == '(' {
    if p.depth >= max_regex_depth {
      return None
    }
    p.pos = p.pos + 1
    p.depth = p.depth + 1
    if p.pos + 1 < len && p.chars[p.pos] == '?' && p.chars[p.pos + 1] == ':' {
      p.pos = p.pos + 2
    }
    let inner = match parse_regex_alt(p) {
      Some(node) => node
      None => {
        p.depth = p.depth - 1
        return None
      }
    }
    p.depth = p.depth - 1
    if p.pos >= len || p.chars[p.pos] != ')' {
      return None
    }
    p.pos = p.pos + 1
    Some(inner)
  } else if c == '[' {
    p.pos = p.pos + 1
    parse_char_class(p)
  } else if c == '\\' {
    p.pos = p.pos + 1
    if p.pos >= len {
      return None
    }
    let e = p.chars[p.pos]
    p.pos = p.pos + 1
    match parse_escape_atom(e) {
      Single(ch) => Some(Literal(ch))
      atom => Some(CharClass(false, [atom]))
    }
  } else if c == '.' {
    p.pos = p.pos + 1
    Some(Any)
  } else if c == '^' {
    p.pos = p.pos + 1
    Some(StartAnchor)
  } else if c == '$' {
    p.pos = p.pos + 1
    Some(EndAnchor)
  } else {
    p.pos = p.pos + 1
    Some(Literal(c))
  }
}

///|
fn parse_regex_piece(p : RegexParser) -> RegexAst? {
  let atom = match parse_regex_atom(p) {
    Some(a) => a
    None => return None
  }
  let len = p.chars.length()
  if p.pos >= len {
    return Some(atom)
  }
  let c = p.chars[p.pos]
  let mut node = atom
  let mut quantified = false
  if c == '*' {
    p.pos = p.pos + 1
    node = Repeat(atom, 0, None)
    quantified = true
  } else if c == '+' {
    p.pos = p.pos + 1
    node = Repeat(atom, 1, None)
    quantified = true
  } else if c == '?' {
    p.pos = p.pos + 1
    node = Repeat(atom, 0, Some(1))
    quantified = true
  } else if c == '{' {
    let (ok, min_v, max_v) = parse_brace_quantifier(p)
    if ok {
      node = Repeat(atom, min_v, max_v)
      quantified = true
    } else if min_v == -1 {
      return None
    }
  }
  if quantified {
    match atom {
      StartAnchor | EndAnchor => return None
      _ => ()
    }
  }
  if quantified && p.pos < len {
    if p.chars[p.pos] == '?' {
      p.pos = p.pos + 1
    }
    if p.pos < len {
      let after = p.chars[p.pos]
      if after == '*' || after == '+' || after == '?' {
        return None
      }
      if after == '{' {
        let (ok2, min2, _) = parse_brace_quantifier(p)
        if ok2 || min2 == -1 {
          return None
        }
      }
    }
  }
  Some(node)
}

///|
fn parse_regex_concat(p : RegexParser) -> RegexAst? {
  let parts : Array[RegexAst] = []
  let len = p.chars.length()
  while p.pos < len && p.chars[p.pos] != '|' && p.chars[p.pos] != ')' {
    match parse_regex_piece(p) {
      Some(piece) => parts.push(piece)
      None => return None
    }
  }
  if parts.length() == 0 {
    Some(Empty)
  } else if parts.length() == 1 {
    Some(parts[0])
  } else {
    Some(Concat(parts))
  }
}

///|
fn parse_regex_alt(p : RegexParser) -> RegexAst? {
  let branches : Array[RegexAst] = []
  match parse_regex_concat(p) {
    Some(first) => branches.push(first)
    None => return None
  }
  while p.pos < p.chars.length() && p.chars[p.pos] == '|' {
    p.pos = p.pos + 1
    match parse_regex_concat(p) {
      Some(next) => branches.push(next)
      None => return None
    }
  }
  if branches.length() == 1 {
    Some(branches[0])
  } else {
    Some(Alt(branches))
  }
}

///|
fn emit_state(states : Array[NfaState], st : NfaState) -> Int32? {
  if states.length() >= max_regex_states {
    return None
  }
  let id = states.length()
  states.push(st)
  Some(id)
}

///|
fn emit_ast(
  states : Array[NfaState],
  ast : RegexAst,
  next : Int32,
  dotall : Bool,
) -> Int32? {
  match ast {
    Empty => Some(next)
    Any => emit_state(states, AnyChar(dotall, next))
    StartAnchor => emit_state(states, AnchorStart(next))
    EndAnchor => emit_state(states, AnchorEnd(next))
    Literal(c) => emit_state(states, Lit(c, next))
    CharClass(neg, atoms) => emit_state(states, Class(neg, atoms, next))
    Concat(parts) => {
      let mut cur = next
      let mut i = parts.length() - 1
      while i >= 0 {
        match emit_ast(states, parts[i], cur, dotall) {
          Some(id) => cur = id
          None => return None
        }
        i = i - 1
      }
      Some(cur)
    }
    Alt(branches) => {
      if branches.length() == 0 {
        return Some(next)
      }
      let mut cur = match
        emit_ast(states, branches[branches.length() - 1], next, dotall) {
        Some(id) => id
        None => return None
      }
      let mut i = branches.length() - 2
      while i >= 0 {
        let lhs = match emit_ast(states, branches[i], next, dotall) {
          Some(id) => id
          None => return None
        }
        cur = match emit_state(states, Split(lhs, cur)) {
          Some(id) => id
          None => return None
        }
        i = i - 1
      }
      Some(cur)
    }
    Repeat(inner, min_v, max_opt) => {
      let mut cur = next
      match max_opt {
        None => {
          let loop_id = match emit_state(states, Epsilon(next)) {
            Some(id) => id
            None => return None
          }
          let body_id = match emit_ast(states, inner, loop_id, dotall) {
            Some(id) => id
            None => return None
          }
          states[loop_id] = Split(body_id, next)
          cur = loop_id
        }
        Some(max_v) => {
          let opt_count = max_v - min_v
          for k = 0; k < opt_count; k = k + 1 {
            let _ = k
            let body_id = match emit_ast(states, inner, cur, dotall) {
              Some(id) => id
              None => return None
            }
            cur = match emit_state(states, Split(body_id, cur)) {
              Some(id) => id
              None => return None
            }
          }
        }
      }
      for k = 0; k < min_v; k = k + 1 {
        let _ = k
        cur = match emit_ast(states, inner, cur, dotall) {
          Some(id) => id
          None => return None
        }
      }
      Some(cur)
    }
  }
}

///|
fn compile_regex(pattern : String, dotall : Bool) -> Nfa? {
  let parser : RegexParser = { chars: pattern.to_array(), pos: 0, depth: 0, }
  let ast = match parse_regex_alt(parser) {
    Some(a) => a
    None => return None
  }
  if parser.pos != parser.chars.length() {
    return None
  }
  let states : Array[NfaState] = []
  let match_id = match emit_state(states, Match) {
    Some(id) => id
    None => return None
  }
  match emit_ast(states, ast, match_id, dotall) {
    Some(start) => Some({ states, start, })
    None => None
  }
}

///|
fn add_closure(
  states : Array[NfaState],
  start_id : Int32,
  pos : Int32,
  chars : Array[Char],
  multiline : Bool,
  visited : Array[Int32],
  stamp : Int32,
  out : Array[Int32],
) -> Bool {
  let len = chars.length()
  let stack : Array[Int32] = [start_id]
  let mut matched = false
  while stack.length() > 0 {
    let id = stack.pop().unwrap()
    if visited[id] == stamp {
      continue
    }
    visited[id] = stamp
    match states[id] {
      Match => matched = true
      Epsilon(next) => stack.push(next)
      Split(a, b) => {
        stack.push(b)
        stack.push(a)
      }
      AnchorStart(next) =>
        if pos == 0 || (multiline && pos > 0 && chars[pos - 1] == '\n') {
          stack.push(next)
        }
      AnchorEnd(next) =>
        if pos == len || (multiline && pos < len && chars[pos] == '\n') {
          stack.push(next)
        }
      AnyChar(_, _) | Lit(_, _) | Class(_, _, _) => out.push(id)
    }
  }
  matched
}

///|
fn valid_regex_options(options : String) -> Bool {
  for c in options.to_array() {
    if c != 'i' && c != 'm' && c != 's' {
      return false
    }
  }
  true
}

///|
/// Match `text` against a regex `pattern` (unanchored unless `^`/`$` is used).
/// Supported option characters in `options`: `i` (ASCII case-insensitive),
/// `m` (multiline anchors), `s` (dot matches newline). Invalid patterns,
/// unknown option flags, or overly complex patterns safely return `false`.
pub fn regex_match(
  text : String,
  pattern : String,
  options~ : String = "",
) -> Bool {
  let mut icase = false
  let mut multiline = false
  let mut dotall = false
  for c in options.to_array() {
    if c == 'i' {
      icase = true
    } else if c == 'm' {
      multiline = true
    } else if c == 's' {
      dotall = true
    } else {
      return false
    }
  }
  let nfa = match compile_regex(pattern, dotall) {
    Some(n) => n
    None => return false
  }
  let chars = text.to_array()
  let len = chars.length()
  let visited : Array[Int32] = Array::make(nfa.states.length(), 0)
  let mut stamp = 1
  let mut cur : Array[Int32] = []
  if add_closure(
      nfa.states,
      nfa.start,
      0,
      chars,
      multiline,
      visited,
      stamp,
      cur,
    ) {
    return true
  }
  for pos = 0; pos < len; pos = pos + 1 {
    let ch = chars[pos]
    stamp = stamp + 1
    let next : Array[Int32] = []
    for id in cur {
      match nfa.states[id] {
        AnyChar(d, target) =>
          if d || ch != '\n' {
            if add_closure(
                nfa.states,
                target,
                pos + 1,
                chars,
                multiline,
                visited,
                stamp,
                next,
              ) {
              return true
            }
          }
        Lit(expected, target) => {
          let hit = if icase {
            ascii_lower(ch) == ascii_lower(expected)
          } else {
            ch == expected
          }
          if hit {
            if add_closure(
                nfa.states,
                target,
                pos + 1,
                chars,
                multiline,
                visited,
                stamp,
                next,
              ) {
              return true
            }
          }
        }
        Class(neg, atoms, target) =>
          if match_class(ch, neg, atoms, icase) {
            if add_closure(
                nfa.states,
                target,
                pos + 1,
                chars,
                multiline,
                visited,
                stamp,
                next,
              ) {
              return true
            }
          }
        _ => ()
      }
    }
    if add_closure(
        nfa.states,
        nfa.start,
        pos + 1,
        chars,
        multiline,
        visited,
        stamp,
        next,
      ) {
      return true
    }
    cur = next
  }
  false
}
