///|
#derive(Eq)
priv enum Lexeme {
  Word(String)
  QuotedName(String)
  Text(String)
  Symbol(Int32)
  Pipe
  End
}

///|
#derive(Eq)
priv struct Token {
  value : Lexeme
  start : Int32
  end : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum LexicalIssue {
  UnexpectedEnd
  UnexpectedToken
  InvalidEscape
  InvalidScalar
  EmptyIdentifier
  UnterminatedComment
}

///|
#derive(Debug)
priv suberror LexicalAbort {
  LexicalAbort(LexicalIssue, Int32)
}

///|
// Only constructed after the complete input passes original-Unicode admission.
priv struct Scanner {
  text : String
  budget : Budget
  document : @origin.Document
  mut offset : Int32
  mut byte_offset : Int32
}

///|
fn Scanner::peek(self : Scanner, ahead~ : Int32 = 0) -> Int32? {
  let offset = self.offset + ahead
  if offset < self.text.length() {
    Some(self.text[offset].to_int())
  } else {
    None
  }
}

///|
fn Scanner::advance(self : Scanner) -> Int32 raise {
  self.budget.charge(LoweringWork, 1, self.byte_offset)
  let first = match self.peek() {
    Some(n) => n
    None => raise LexicalAbort(UnexpectedEnd, self.byte_offset)
  }
  let scalar = if first >= 0xd800 && first <= 0xdbff {
    let second = self.text[self.offset + 1].to_int()
    self.offset += 2
    0x10000 + ((first - 0xd800) << 10) + second - 0xdc00
  } else {
    self.offset += 1
    first
  }
  self.byte_offset += if scalar < 0x80 {
    1
  } else if scalar < 0x800 {
    2
  } else if scalar < 0x10000 {
    3
  } else {
    4
  }
  scalar
}

///|
fn Scanner::trivia(self : Scanner) -> Unit raise {
  if self.offset == 0 && self.peek() == Some(0xfeff) {
    ignore(self.advance())
  }
  while true {
    match self.peek() {
      Some(0x20 | 0x09 | 0x0a | 0x0d) => ignore(self.advance())
      Some(0x2d) if self.peek(ahead=1) == Some(0x2d) =>
        while self.peek() is Some(n) && n != 0x0a && n != 0x0d {
          ignore(self.advance())
        }
      Some(0x2f) if self.peek(ahead=1) == Some(0x2a) => {
        let start = self.byte_offset
        ignore(self.advance())
        ignore(self.advance())
        while true {
          if self.peek() == None {
            raise LexicalAbort(UnterminatedComment, start)
          }
          if self.peek() == Some(0x2a) && self.peek(ahead=1) == Some(0x2f) {
            ignore(self.advance())
            ignore(self.advance())
            break
          }
          ignore(self.advance())
        }
      }
      _ => break
    }
  }
}

///|
fn identifier_start(n : Int32) -> Bool {
  n == 0x5f || (n >= 0x41 && n <= 0x5a) || (n >= 0x61 && n <= 0x7a)
}

///|
fn Scanner::escaped_scalar(self : Scanner, digits : Int32) -> Int32 raise {
  let start = self.byte_offset
  let mut value = 0
  for _ in 0..<digits {
    let digit = match self.peek() {
      Some(n) if n >= 0x30 && n <= 0x39 => n - 0x30
      Some(n) if n >= 0x41 && n <= 0x46 => n - 0x41 + 10
      Some(n) if n >= 0x61 && n <= 0x66 => n - 0x61 + 10
      _ => raise LexicalAbort(InvalidEscape, self.byte_offset)
    }
    // Reject overflow before accumulation, including eight-digit escapes.
    if value > (0x10ffff - digit) / 16 {
      raise LexicalAbort(InvalidScalar, start)
    }
    value = value * 16 + digit
    ignore(self.advance())
  }
  if value >= 0xd800 && value <= 0xdfff {
    raise LexicalAbort(InvalidScalar, start)
  }
  value
}

///|
fn Scanner::quoted(self : Scanner, delimiter : Int32) -> String raise {
  let start = self.byte_offset
  ignore(self.advance())
  let output = StringBuilder()
  while true {
    let n = match self.peek() {
      Some(n) => n
      None => raise LexicalAbort(UnexpectedEnd, self.byte_offset)
    }
    if n == delimiter {
      ignore(self.advance())
      let result = output.to_string()
      if delimiter == 0x60 && result.is_empty() {
        raise LexicalAbort(EmptyIdentifier, start)
      }
      return result
    }
    if n < 0x20 {
      raise LexicalAbort(UnexpectedToken, self.byte_offset)
    }
    let scalar = if n == 0x5c {
      ignore(self.advance())
      let at = self.byte_offset
      let escaped = self.advance()
      match escaped {
        0x5c => 0x5c
        0x27 if delimiter == 0x27 => 0x27
        0x60 if delimiter == 0x60 => 0x60
        0x6e if delimiter == 0x27 => 0x0a
        0x72 if delimiter == 0x27 => 0x0d
        0x74 if delimiter == 0x27 => 0x09
        0x75 => self.escaped_scalar(4)
        0x55 => self.escaped_scalar(8)
        _ => raise LexicalAbort(InvalidEscape, at)
      }
    } else {
      self.advance()
    }
    if delimiter == 0x60 && (scalar == 0x0a || scalar == 0x0d) {
      raise LexicalAbort(InvalidScalar, self.byte_offset)
    }
    self.budget.charge(
      LiteralBytes,
      if scalar < 0x80 {
        1
      } else if scalar < 0x800 {
        2
      } else if scalar < 0x10000 {
        3
      } else {
        4
      },
      self.byte_offset,
    )
    output.write_char(scalar.unsafe_to_char())
  } nobreak {
    raise LexicalAbort(UnexpectedEnd, self.byte_offset)
  }
}

///|
fn Scanner::next(self : Scanner) -> Token raise {
  self.trivia()
  self.budget.charge(Tokens, 1, self.byte_offset)
  let start = self.byte_offset
  let value = match self.peek() {
    None => End
    Some(0x27) => Text(self.quoted(0x27))
    Some(0x60) => QuotedName(self.quoted(0x60))
    Some(n) if identifier_start(n) => {
      let output = StringBuilder()
      while self.peek() is Some(n) &&
            (identifier_start(n) || (n >= 0x30 && n <= 0x39)) {
        output.write_char(self.advance().unsafe_to_char())
      }
      Word(output.to_string())
    }
    Some(0x7c) if self.peek(ahead=1) == Some(0x3e) => {
      ignore(self.advance())
      ignore(self.advance())
      Pipe
    }
    Some(0x7b | 0x7d | 0x3d | 0x3b | 0x28 | 0x29 | 0x3a | 0x2c | 0x5b | 0x5d) =>
      Symbol(self.advance())
    _ => raise LexicalAbort(UnexpectedToken, start)
  }
  { value, start, end: self.byte_offset, }
}
