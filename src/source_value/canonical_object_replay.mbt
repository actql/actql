///|
/// Tokens from an exact canonical object. A receiver must discard provisional
/// output if the replay fails, including a mismatch reported at the end.
pub(all) enum CanonicalObjectToken {
  OpenObject
  OpenArray
  CloseObject
  CloseArray
  Name(String)
  Text(String)
  NumberValue(Double)
  BooleanValue(Bool)
  NullValue
}

///|
priv enum CanonicalObjectPosition {
  First
  Member
  Item
  AfterItem
}

///|
fn Parser::canonical_object_string(
  self : Parser,
  key : Bool,
) -> String raise ParseAbort {
  let cursor = self.start_string(self.path, key~)
  while true {
    if cursor.advance(self, self.path) is Some((text, _)) {
      return text
    }
  } nobreak {
    self.fail(UnexpectedEnd, self.path)
  }
}

///|
/// Verify and replay an already canonical DATA object without constructing its
/// source tree. Input and output share the existing scalar readers and checked
/// canonical writer. The two stacks retain only open containers and their
/// most recent keys. `observe_span` sees the half-open original UTF-16 range
/// before each token, including the colon of a Name. A token receiver never
/// grants admission to an input.
pub fn replay_canonical_object(
  source : String,
  limits : ParseLimits,
  receive : (CanonicalObjectToken) -> Unit raise @encode.EncodeFailure,
  observe_span? : (Int32, Int32) -> Unit,
) -> Unit raise @encode.EncodeFailure {
  guard valid_limits(limits) &&
    @scalar.admit_utf8_length(source, limits.max_input_bytes) is Ok(_) &&
    source.length() > 0 &&
    source[0] == '{' else {
    raise @encode.InvalidStructure
  }
  let parser = Parser::make(
    source,
    "<canonical object>",
    limits,
    normalize_text=false,
  )
  let writer = @encode.comparing_writer(
    source,
    limits.max_input_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  errdefer @encode.cancel_writer(writer)
  // The separator is owned by the currently open container, not by the leaf.
  let containers : Array[Bool] = []
  let mut position = Item
  while true {
    let start = parser.offset
    let next = parser.peek()
    let event : CanonicalObjectToken = try {
      match position {
        First =>
          if next == Some(if containers.last().unwrap() { 0x7d } else { 0x5d }) {
            position = AfterItem
            continue
          } else {
            position = if containers.last().unwrap() { Member } else { Item }
            continue
          }
        Member => {
          let name = parser.canonical_object_string(true)
          guard parser.peek() == Some(0x3a) else {
            parser.fail(ExpectedColon, parser.path)
          }
          parser.consume_ascii(parser.path)
          position = Item
          Name(name)
        }
        Item => {
          position = AfterItem
          match next {
            Some(0x7b) | Some(0x5b) => {
              let object = next == Some(0x7b)
              parser.consume_ascii(parser.path)
              containers.push(object)
              position = First
              if object {
                OpenObject
              } else {
                OpenArray
              }
            }
            Some(0x22) => Text(parser.canonical_object_string(false))
            Some(0x6e) => {
              parser.consume_literal("null", parser.path)
              NullValue
            }
            Some(0x74) => {
              parser.consume_literal("true", parser.path)
              BooleanValue(true)
            }
            Some(0x66) => {
              parser.consume_literal("false", parser.path)
              BooleanValue(false)
            }
            Some(unit) if is_digit(unit) || unit == 0x2d =>
              NumberValue(parser.parse_number_value(parser.path))
            _ => parser.fail(UnexpectedToken, parser.path)
          }
        }
        AfterItem =>
          match containers.last() {
            None => {
              guard next is None else {
                parser.fail(TrailingContent, parser.path)
              }
              break
            }
            Some(object) if next == Some(if object { 0x7d } else { 0x5d }) => {
              parser.consume_ascii(parser.path)
              ignore(containers.pop())
              if object {
                CloseObject
              } else {
                CloseArray
              }
            }
            Some(object) if next == Some(0x2c) => {
              parser.consume_ascii(parser.path)
              position = if object { Member } else { Item }
              continue
            }
            _ => parser.fail(UnexpectedToken, parser.path)
          }
      }
    } catch {
      ParseAbort(_) => raise @encode.InvalidStructure
    }
    match event {
      OpenObject => @encode.begin_ordered_object(writer)
      OpenArray => @encode.begin_array(writer)
      CloseObject => @encode.end_object(writer)
      CloseArray => @encode.end_array(writer)
      Name(name) => @encode.ordered_key(writer, name)
      Text(value) => @encode.string_value(writer, value)
      NumberValue(value) => @encode.number_value(writer, value)
      BooleanValue(value) => @encode.bool_value(writer, value)
      NullValue => @encode.null_value(writer)
    }
    if observe_span is Some(observe) {
      observe(start, parser.offset)
    }
    receive(event)
  }
  let (equal, _, _, _) = @encode.finish_comparison_usage(writer)
  guard equal else { raise @encode.InvalidStructure }
}
