///|
fn limits(
  bytes~ : Int32 = 10000,
  nodes~ : Int32 = 1000,
  depth~ : Int32 = 100,
) -> ParseLimits {
  { max_input_bytes: bytes, max_nodes: nodes, max_depth: depth, }
}

///|
fn resumable_parse(
  text : String,
  bound : ParseLimits,
  data_keys~ : Bool = false,
) -> Result[ParsedSource, ParseError] raise {
  let parser = start_json_parse(
    text,
    bound,
    source_path="steps.json",
    data_keys~,
  ).unwrap()
  for _ in 0..<100000 {
    match advance_json_parse(parser, 1).unwrap() {
      JsonParseContinue(work~) => assert_true(work > 0 && work <= 1)
      JsonParseComplete(parsed, work~) => {
        assert_true(work > 0 && work <= 1)
        assert_true(advance_json_parse(parser, 1) is Err(Terminal))
        cancel_json_parse(parser)
        return Ok(parsed)
      }
      JsonParseFailed(error, work~) => {
        assert_true(work > 0 && work <= 1)
        assert_true(advance_json_parse(parser, 1) is Err(Terminal))
        return Err(error)
      }
    }
  }
  cancel_json_parse(parser)
  fail("resumable parser did not terminate")
}

///|
test "transition lookahead preserves child attachment delimiters and exact failures" {
  let wire = "{\"a\":[{},true,null],\"b\":[] }"
  let parsed = resumable_parse(wire, limits()).unwrap()
  assert_eq(parsed.usage, { input_bytes: wire.length(), nodes: 6, depth: 3, })
  guard parsed.node.value is Object(fields) else { fail("object") }
  assert_eq(fields.map(f => f.key), ["a", "b"])
  guard fields[0].value.value is Array(items) else { fail("array") }
  guard items[0].value is Object(empty) else { fail("empty object") }
  assert_true(empty.is_empty())
  assert_true(items[1].value is Bool(true))
  assert_true(items[2].value is Null)
  guard fields[1].value.value is Array(empty) else { fail("empty array") }
  assert_true(empty.is_empty())
  for
    (text, issue, offset) in [
      ("{\"a\"1}", ExpectedColon, 4),
      ("[0 1]", ExpectedArraySeparator, 3),
      ("{\"a\":0 \"b\":1}", ExpectedObjectSeparator, 7),
      ("[0,]", UnexpectedToken, 3),
      ("{}x", TrailingContent, 2),
    ] {
    let error = resumable_parse(text, limits()).unwrap_err()
    assert_eq(error.issue, issue)
    guard error.location is Source(span) else { fail("source location") }
    assert_eq(span.start_byte, offset)
  }
}

///|
test "resumable JSON preserves source order, spans, raw strings and usage" {
  let text = "{\"z\":[null,2],\"a\":{\"name\":\"raw\\r\\n\"}}"
  let parsed = resumable_parse(text, limits()).unwrap()
  assert_eq(parsed.usage, { input_bytes: text.length(), nodes: 6, depth: 2, })
  assert_eq(parsed.node.span.start_byte, 0)
  assert_eq(parsed.node.span.end_byte, text.length())
  guard parsed.node.value is Object(fields) else { fail("object") }
  assert_eq(fields.map(f => f.key), ["z", "a"])
  guard fields[0].value.value is Array(items) else { fail("array") }
  assert_true(items[0].value is Null)
  assert_true(items[1].value is Number(2))
  guard fields[1].value.value is Object(nested) else { fail("object") }
  assert_eq(nested[0].key, "name")
  assert_true(nested[0].value.value is String("raw\r\n"))
}

///|
test "resumable JSON preserves duplicate normalization and encoding error precedence" {
  for text in ["{\"é\":1,\"é\":2}", "[1,]", "{} {}", "\ufeff\ufeff{}"] {
    let expected = parse_json_measured(text, limits(), source_path="steps.json")
    guard expected is Err(error) else { fail("expected rejection") }
    assert_eq(resumable_parse(text, limits()).unwrap_err(), error)
  }
  let high = String::from_array([(0xd800).unsafe_to_char()])
  for bound in [limits(), limits(bytes=0)] {
    let text = "?" + high
    assert_eq(
      resumable_parse(text, bound).unwrap_err(),
      parse_json_measured(text, bound, source_path="steps.json").unwrap_err(),
    )
  }
}

///|
test "resumable JSON limits and cancellation retain no partial tree" {
  for bound in [limits(nodes=2), limits(depth=1), limits(bytes=4)] {
    let text = "[[1]]"
    assert_eq(
      resumable_parse(text, bound).unwrap_err(),
      parse_json_measured(text, bound, source_path="steps.json").unwrap_err(),
    )
  }
  let parser = start_json_parse("[1,2,3]", limits()).unwrap()
  assert_true(advance_json_parse(parser, 0) is Err(InvalidQuantum))
  assert_true(advance_json_parse(parser, 1) is Ok(JsonParseContinue(..)))
  cancel_json_parse(parser)
  cancel_json_parse(parser)
  assert_true(advance_json_parse(parser, 1) is Err(Terminal))
  assert_true(parser.document.frames.is_empty())
  assert_true(parser.document.completed is None)
  assert_eq(parser.document.parser.source, "")
}

///|
test "resumable JSON data mode preserves exact keys without weakening duplicate or bounds checks" {
  let text = "{\"é\":1,\"é\":2,\"line\":\"a\\r\\nb\"}"
  let parsed = resumable_parse(text, limits(), data_keys=true).unwrap()
  guard parsed.node.value is Object(fields) else { fail("object") }
  assert_eq(fields.map(f => f.key), ["é", "é", "line"])
  assert_true(fields[2].value.value is String("a\r\nb"))
  assert_true(resumable_parse(text, limits()) is Err(_))
  for invalid in ["{\"é\":1,\"é\":2}", "[1,]"] {
    assert_true(resumable_parse(invalid, limits(), data_keys=true) is Err(_))
  }
  for bound in [limits(nodes=2), limits(depth=0), limits(bytes=4)] {
    assert_true(resumable_parse(text, bound, data_keys=true) is Err(_))
  }
}
