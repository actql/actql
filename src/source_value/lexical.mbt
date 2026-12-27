///|
fn hex_value(unit : Int32) -> Int32? {
  if unit >= 0x30 && unit <= 0x39 {
    Some(unit - 0x30)
  } else if unit >= 0x41 && unit <= 0x46 {
    Some(unit - 0x41 + 10)
  } else if unit >= 0x61 && unit <= 0x66 {
    Some(unit - 0x61 + 10)
  } else {
    None
  }
}

///|
fn Parser::parse_hex4(
  self : Parser,
  path : Array[PathSegment],
) -> Int32 raise ParseAbort {
  let mut value = 0
  for digit_index = 0; digit_index < 4; digit_index = digit_index + 1 {
    let point = self.point()
    let unit = match self.peek() {
      Some(unit) => unit
      None => self.fail(UnexpectedEnd, path)
    }
    let digit = match hex_value(unit) {
      Some(value) => value
      None => raise self.failure_at(InvalidUnicodeEscape, path, point)
    }
    ignore(self.advance_scalar(path))
    value = value * 16 + digit
  }
  value
}

///|
fn Parser::parse_escape_scalar(
  self : Parser,
  path : Array[PathSegment],
) -> Int32 raise ParseAbort {
  let first = self.parse_hex4(path)
  if first >= 0xD800 && first <= 0xDBFF {
    if self.peek() != Some(0x5C) {
      self.fail(InvalidUnicodeEscape, path)
    }
    ignore(self.advance_scalar(path))
    if self.peek() != Some(0x75) {
      self.fail(InvalidUnicodeEscape, path)
    }
    ignore(self.advance_scalar(path))
    let low = self.parse_hex4(path)
    if low < 0xDC00 || low > 0xDFFF {
      self.fail(InvalidUnicodeEscape, path)
    }
    return 0x10000 + ((first - 0xD800) << 10) + low - 0xDC00
  }
  if first >= 0xDC00 && first <= 0xDFFF {
    self.fail(InvalidUnicodeEscape, path)
  }
  first
}

///|
/// The same string grammar used by synchronous and resumed JSON readers.
/// Escapes are finite leaves; long decoded Text yields after 64 scalars.
priv struct JsonString {
  start : Point
  content_start : Int32
  mut output : StringBuilder?
  mut escaped_overhead : Int32
  key : Bool
}

///|
fn Parser::start_string(
  self : Parser,
  path : Array[PathSegment],
  key~ : Bool = false,
) -> JsonString raise ParseAbort {
  let start = self.point()
  if self.peek() != Some(0x22) {
    self.fail(InvalidString, path)
  }
  self.consume_ascii(path)
  { start, content_start: self.offset, output: None, escaped_overhead: 0, key, }
}

///|
// Before the first yield, the raw prefix contains at most 64 scalars. A
// builder is needed only for escapes or a continuation beyond that quantum.
fn JsonString::materialize_output(
  cursor : JsonString,
  parser : Parser,
) -> StringBuilder {
  match cursor.output {
    Some(output) => output
    None => {
      let output = StringBuilder()
      output.write_view(parser.source[cursor.content_start:parser.offset])
      cursor.output = Some(output)
      output
    }
  }
}

///|
fn JsonString::advance(
  cursor : JsonString,
  self : Parser,
  path : Array[PathSegment],
) -> (String, Span)? raise ParseAbort {
  let source = self.source
  let length = source.length()
  let mut used = 0
  while used < 64 {
    // Copy an unescaped ASCII span within the same scalar quantum. These
    // units have byte/column width one and cannot change the source line.
    let start = self.offset
    let mut end = start
    while end < length && end - start < 64 - used {
      let unit = source[end].to_int()
      if unit < 0x20 || unit >= 0x80 || unit == 0x22 || unit == 0x5C {
        break
      }
      end += 1
    }
    if end > start {
      let count = end - start
      if !self.fund_projection_bytes(count) {
        self.fail(InputLimit, path)
      }
      if cursor.output is Some(output) {
        output.write_view(source[start:end])
      }
      self.offset = end
      self.byte_offset += count
      self.column += count
      used += count
      if used == 64 {
        break
      }
    }
    // The span stopped on this delimiter. Consume it in the same quantum
    // without starting another span scan. Keep its own funding boundary.
    used += 1
    if end == length {
      self.fail(UnexpectedEnd, path)
    }
    let unit = source[end].to_int()
    if unit == 0x22 {
      let end = self.offset
      self.consume_ascii(path)
      let text = match cursor.output {
        Some(output) => output.to_string()
        None => source.unsafe_substring(start=cursor.content_start, end~)
      }
      let decoded = if cursor.key && self.normalize_key() {
        match @canonical.normalize_nfc_lf(text) {
          Ok(value) => value
          Err(_) => self.fail(InvalidUnicodeEscape, path)
        }
      } else {
        text
      }
      return Some((decoded, self.span(cursor.start)))
    }
    if unit < 0x20 {
      self.fail(InvalidString, path)
    }
    if unit != 0x5C {
      let scalar = self.advance_scalar(path)
      if cursor.output is Some(output) {
        output.write_char(scalar.unsafe_to_char())
      }
      continue
    }
    let output = cursor.materialize_output(self)
    let raw_start = self.byte_offset
    ignore(self.advance_scalar(path))
    let escaped = match self.peek() {
      Some(value) => value
      None => self.fail(UnexpectedEnd, path)
    }
    let escape_start = self.point()
    ignore(self.advance_scalar(path))
    let scalar = match escaped {
      0x22 | 0x5C | 0x2F => escaped
      0x62 => 8
      0x66 => 12
      0x6E => 10
      0x72 => 13
      0x74 => 9
      0x75 => self.parse_escape_scalar(path)
      _ => raise self.failure_at(InvalidEscape, path, escape_start)
    }
    output.write_char(scalar.unsafe_to_char())
    cursor.escaped_overhead += self.byte_offset - raw_start - utf8_width(scalar)
  }
  ignore(cursor.materialize_output(self))
  None
}

///|
fn is_digit(unit : Int32) -> Bool {
  unit >= 0x30 && unit <= 0x39
}

///|
fn Parser::consume_ascii(
  self : Parser,
  path : Array[PathSegment],
) -> Unit raise ParseAbort {
  // The caller has matched one non-newline ASCII unit.
  if !self.fund_projection_bytes(1) {
    self.fail(InputLimit, path)
  }
  self.offset += 1
  self.byte_offset += 1
  self.column += 1
}

///|
fn Parser::parse_number_value(
  self : Parser,
  path : Array[PathSegment],
) -> Double raise ParseAbort {
  let start_offset = self.offset
  let negative = self.peek() == Some(0x2D)
  let mut integer = 0
  if negative {
    self.consume_ascii(path)
  }
  match self.peek() {
    Some(0x30) => {
      self.consume_ascii(path)
      if self.peek() is Some(next) && is_digit(next) {
        self.fail(InvalidNumber, path)
      }
    }
    Some(unit) if unit >= 0x31 && unit <= 0x39 => {
      integer = unit - 0x30
      self.consume_ascii(path)
      while self.peek() is Some(next) && is_digit(next) {
        if self.offset - start_offset < 9 {
          integer = integer * 10 + (next - 0x30)
        }
        self.consume_ascii(path)
      }
    }
    _ => self.fail(InvalidNumber, path)
  }
  // Up to nine unsigned digits fit Int32 and are exact in binary64.
  // Keep the original converter for signs, fractions, exponents and literals.
  if !negative && !self.literal_json && self.offset - start_offset <= 9 {
    match self.peek() {
      Some(0x2E) | Some(0x65) | Some(0x45) => ()
      _ => return integer.to_double()
    }
  }
  if self.peek() == Some(0x2E) {
    self.consume_ascii(path)
    if !(self.peek() is Some(next) && is_digit(next)) {
      self.fail(InvalidNumber, path)
    }
    while self.peek() is Some(next) && is_digit(next) {
      self.consume_ascii(path)
    }
  }
  if self.peek() is Some(exponent) && (exponent == 0x65 || exponent == 0x45) {
    self.consume_ascii(path)
    if self.peek() is Some(sign) && (sign == 0x2B || sign == 0x2D) {
      self.consume_ascii(path)
    }
    if !(self.peek() is Some(next) && is_digit(next)) {
      self.fail(InvalidNumber, path)
    }
    while self.peek() is Some(next) && is_digit(next) {
      self.consume_ascii(path)
    }
  }
  let number = self.read_binary64(start_offset, path)
  if self.literal_json {
    self.check_json_number_precision(start_offset, number, path)
  }
  number
}

///|
fn Parser::consume_literal(
  self : Parser,
  spelling : String,
  path : Array[PathSegment],
) -> Unit raise ParseAbort {
  for index = 0; index < spelling.length(); index = index + 1 {
    if self.peek() != Some(spelling[index].to_int()) {
      self.fail(UnexpectedToken, path)
    }
    self.consume_ascii(path)
  }
}

///|
/// Valid preserving JSON has already admitted every raw/escaped scalar.
fn JsonString::decoded_utf8_bytes(cursor : JsonString, span : Span) -> Int32 {
  span.end_byte - span.start_byte - 2 - cursor.escaped_overhead
}
