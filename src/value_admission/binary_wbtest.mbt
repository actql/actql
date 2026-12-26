///|
test "BYTES admits only canonical padded base64 and preserves original octets" {
  let contract = typed_steps_contract("{\"type\":\"bytes\",\"nullable\":false}")
  let limits = { max_nodes: 1, max_depth: 0, max_text_bytes: 4, }
  for
    (wire, expected) in [
      ("", []),
      ("Zg==", [102]),
      ("Zm8=", [102, 111]),
      ("Zm9v", [102, 111, 111]),
      ("AP+A", [0, 255, 128]),
    ] {
    let source = Json::string(wire).stringify()
    let (checked, nodes, text) = admit_usage(
      contract,
      json_steps_cursor(source),
      limits,
    ).unwrap()
    guard checked.value is Binary(bytes) else { abort("expected BYTES") }
    assert_eq((nodes, text), (1, wire.length()))
    assert_eq(bytes_count(bytes), expected.length())
    assert_eq(bytes_wire_text(bytes), wire)
    assert_eq(
      Array::makei(expected.length(), index => {
        bytes_at(bytes, index).unwrap().to_int()
      }),
      expected,
    )
    assert_true(bytes_at(bytes, expected.length()) is None)
    assert_eq(typed_steps_wire(checked), source)
    assert_true(
      recheck_runtime_value(checked.value, contract, limits) is Some(_),
    )
  }

  for
    wire in [
      "Zg", "Zh==", "Zm9=", "Zm8_", "Zg==AAAA", "AA=\n", "====", "雪aaa",
    ] {
    let source = Json::string(wire).stringify()
    assert_true(
      admit_wire(contract, json_steps_cursor(source), {
        ..limits,
        max_text_bytes: 32,
      })
      is Err(ValueIssue(InvalidBytes, ..)),
      msg=wire,
    )
  }
  assert_true(
    admit_wire(contract, json_steps_cursor("\"Zg==\""), {
      ..limits,
      max_text_bytes: 3,
    })
    is Err(ValueIssue(BudgetExceeded, ..)),
  )
  assert_true(
    admit_wire(contract, json_steps_cursor("null"), limits)
    is Err(ValueIssue(UnexpectedNull, ..)),
  )
  assert_true(
    admit_wire(
      @contract.with_nullability(contract, true),
      json_steps_cursor("null"),
      limits,
    ).unwrap().value
    is Null,
  )
}

///|
test "BYTES retains distinct typed identity and bounds wire construction" {
  let bytes = b"\x00\xFF\x80"
  assert_true(bytes_value(bytes, 3) is None)
  let value = bytes_value(bytes, 4).unwrap()
  let limits = { max_nodes: 1, max_depth: 1, max_text_bytes: 4, }
  let contract = @contract.primitive(@contract.BytesType, nullable=false)
  let text = @contract.primitive(@contract.StringType, nullable=false)
  assert_true(recheck_runtime_value(value, text, limits) is None)
  let checked = recheck_runtime_value(value, contract, limits).unwrap()
  assert_eq(typed_steps_wire(checked), "\"AP+A\"")
  assert_eq(
    complete_order_key(checked, limits).unwrap(),
    "[\"bytes\",\"AP+A\"]",
  )
  assert_false(@contract.key_comparable(contract, text))
}

///|
test "canonical base64 transport preserves byte views and bounded padding" {
  let bytes = b"\xFF\x00\xFF\x80\xFF"
  assert_eq(encode_canonical_base64(bytes[1:4]), "AP+A")
  assert_eq(decode_canonical_base64("AP+A"[:], 3), Some(b"\x00\xFF\x80"))
  assert_eq(decode_canonical_base64("Zg=="[:], 1), Some(b"f"))
  assert_eq(decode_canonical_base64(""[:], 0), Some(b""))
  for wire in ["Zg", "Zh==", "Zm9=", "Zg==AAAA", "AA=\n", "Zm8_", "Zm9v"] {
    assert_true(decode_canonical_base64(wire[:], 2) is None, msg=wire)
  }
  assert_true(decode_canonical_base64("Zg=="[:], 0) is None)
  assert_true(decode_canonical_base64(""[:], -1) is None)
}

///|
test "canonical BYTES construction preserves padded content and exact wire bounds" {
  let backing = Bytes::makei(1027, index => (index * 173 + 27).to_byte())
  let contract = @contract.primitive(@contract.BytesType, nullable=false)
  for size in [0, 1, 2, 3, 31, 32, 33, 255, 256, 257, 1024] {
    let input = backing[1:size + 1]
    let expected = @base64.encode(input)
    let size_limit = expected.length()
    assert_eq(canonical_base64_wire_length(size), Some(size_limit.to_int64()))
    let limits = { max_nodes: 1, max_depth: 1, max_text_bytes: size_limit, }
    assert_eq(encode_canonical_base64(input), expected)
    assert_eq(
      decode_canonical_base64(expected[:], size),
      Some(input.to_owned()),
    )
    assert_true(bytes_value(input.to_owned(), size_limit - 1) is None)
    let checked = recheck_runtime_value(
      bytes_value(input.to_owned(), size_limit).unwrap(),
      contract,
      limits,
    ).unwrap()
    assert_eq(typed_steps_wire(checked), Json::string(expected).stringify())
  }
}

///|
test "constructed BYTES keep the canonical wire CIDs of fixed vectors" {
  for
    (size, expected) in [
      (
        32, "sha256:8025f5b85b2ed2e6eb5ba1b87f2a0b677ab8c2f987c5a4faff5ef9e3f678c436",
      ),
      (
        256, "sha256:98010873b52674d1c793b0d3239f582387bd9933bfaf30bba4da3c27c6e3d0b8",
      ),
    ] {
    let bytes = Bytes::makei(size, index => ((index + 1) * 173 + 27).to_byte())
    let value = bytes_value(bytes, 344).unwrap()
    let checked = recheck_runtime_value(
      value,
      @contract.primitive(@contract.BytesType, nullable=false),
      { max_nodes: 1, max_depth: 1, max_text_bytes: 344, },
    ).unwrap()
    let wire = @json.parse(typed_steps_wire(checked))
    let canonical = @identity.from_json(wire, 4, 4, 1024)
    assert_eq(@identity.cid_value(canonical, 1024, 4, 4), expected)
  }
}

///|
test "padded wire sizing stays wide through the last bounded octet" {
  assert_true(canonical_base64_wire_length(-1) is None)
  assert_eq(canonical_base64_wire_length(1610612733), Some(2147483644L))
  assert_eq(canonical_base64_wire_length(1610612734), Some(2147483648L))
  assert_eq(canonical_base64_wire_length(2147483647), Some(2863311532L))
  // These have the same padded width but their decoded lengths differ.
  assert_eq(decode_canonical_base64("Zg=="[:], 1), Some(b"f"))
  assert_true(decode_canonical_base64("Zm8="[:], 1) is None)
  assert_true(decode_canonical_base64("Zm9v"[:], 2) is None)
}
