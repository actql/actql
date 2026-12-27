///|
#valtype
priv struct Point {
  byte : Int32
  line : Int32
  column : Int32
}

///|
priv struct Parser {
  mut source : String
  source_path : String
  limits : ParseLimits
  normalize_text : Bool
  effect_literal_keys : Bool
  literal_json : Bool
  path : Array[PathSegment]
  mut offset : Int32
  mut byte_offset : Int32
  mut projection_window : JsonProjectionWindow?
  mut line : Int32
  mut column : Int32
  mut nodes : Int32
  mut deepest : Int32
}

///|
fn Parser::make(
  source : String,
  source_path : String,
  limits : ParseLimits,
  normalize_text~ : Bool = true,
  effect_literal_keys~ : Bool = false,
  literal_json~ : Bool = false,
) -> Parser {
  let bom = source.length() > 0 && source[0].to_int() == 0xfeff
  {
    source,
    source_path,
    limits,
    normalize_text,
    effect_literal_keys,
    literal_json,
    path: [],
    offset: if bom {
      1
    } else {
      0
    },
    byte_offset: if bom {
      3
    } else {
      0
    },
    projection_window: None,
    line: 1,
    column: 1,
    nodes: 0,
    deepest: 0,
  }
}

///|
// Program syntax retains candidate Effect literal data until its target
// contract is checked. Only these root-anchored payload positions opt out of
// identifier normalization; nested lookalike syntax cannot open another one.
fn Parser::normalize_key(self : Parser) -> Bool {
  source_normalizes_key(
    self.normalize_text,
    self.effect_literal_keys,
    self.path,
  )
}

///|
fn source_normalizes_key(
  normalize_text : Bool,
  effect_literal_keys : Bool,
  path : Array[PathSegment],
) -> Bool {
  normalize_text && (!effect_literal_keys || program_json_normalizes_key(path))
}

///|
// Shared by textual and already captured native Program inputs.
fn program_json_normalizes_key(path : Array[PathSegment]) -> Bool {
  if path.length() < 8 {
    return true
  }
  guard path[0] is Key("stages") &&
    path[1] is Index(_) &&
    path[2] is Key("effects") &&
    path[3] is Key(_) &&
    path[6] is Key(_) &&
    path[7] is Key("literal") else {
    return true
  }
  match (path[4], path[5]) {
    (Key("update"), Key("set"))
    | (Key("upsert"), Key("set"))
    | (Key("create"), Key("values"))
    | (Key("command"), Key("input")) => false
    _ => true
  }
}

///|
fn Parser::point(self : Parser) -> Point {
  { byte: self.byte_offset, line: self.line, column: self.column, }
}

///|
fn Parser::span(self : Parser, start : Point) -> Span {
  {
    start_byte: start.byte,
    end_byte: self.byte_offset,
    start_line: start.line,
    start_column: start.column,
    end_line: self.line,
    end_column: self.column,
    source_path: self.source_path,
  }
}

///|
fn Parser::failure_at(
  self : Parser,
  issue : ParseIssue,
  path : Array[PathSegment],
  start : Point,
) -> ParseAbort {
  ParseAbort({
    issue,
    source_path: self.source_path,
    location: Source(self.span(start)),
    path: Some(FixedArray::from_array(path)),
  })
}

///|
fn[T] Parser::fail(
  self : Parser,
  issue : ParseIssue,
  path : Array[PathSegment],
) -> T raise ParseAbort {
  raise self.failure_at(issue, path, self.point())
}

///|
fn utf8_width(scalar : Int32) -> Int32 {
  if scalar <= 0x7f {
    1
  } else if scalar <= 0x7ff {
    2
  } else if scalar <= 0xffff {
    3
  } else {
    4
  }
}

///|
/// Preflight has already established well-formed UTF-16 and bounded byte length.
fn Parser::advance_scalar(
  self : Parser,
  path : Array[PathSegment],
) -> Int32 raise ParseAbort {
  if self.offset >= self.source.length() {
    self.fail(UnexpectedEnd, path)
  }
  let first = self.source[self.offset].to_int()
  if first >= 0xd800 && first <= 0xdbff {
    if !self.fund_projection_bytes(4) {
      self.fail(InputLimit, path)
    }
    let low = self.source[self.offset + 1].to_int()
    let scalar = 0x10000 + ((first - 0xd800) << 10) + low - 0xdc00
    self.offset += 2
    self.byte_offset += 4
    self.column += 1
    return scalar
  }
  let width = utf8_width(first)
  if !self.fund_projection_bytes(width) {
    self.fail(InputLimit, path)
  }
  self.offset += 1
  self.byte_offset += width
  if first == 0x0a {
    if self.offset < 2 || self.source[self.offset - 2].to_int() != 0x0d {
      self.line += 1
    }
    self.column = 1
  } else if first == 0x0d {
    self.line += 1
    self.column = 1
  } else {
    self.column += 1
  }
  first
}

///|
fn Parser::fund_projection_bytes(self : Parser, count : Int32) -> Bool {
  if self.projection_window is Some(window) {
    let needed = self.byte_offset - window.retired_bytes + count
    if needed > window.bytes {
      guard window.fund is Some(fund) && fund(window.nodes, needed) else {
        return false
      }
      window.bytes = needed
    }
  }
  true
}

///|
fn Parser::peek(self : Parser) -> Int32? {
  if self.offset < self.source.length() {
    Some(self.source[self.offset].to_int())
  } else {
    None
  }
}
