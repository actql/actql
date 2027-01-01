///|
test "private evidence retains exact nonce ciphertext and tag wire" {
  let encrypted = b"abcdefghijkl" + b"f" + b"0123456789ABCDEF"
  let wire = "{\"version\":\"actql-private-publication-evidence/0.1\",\"nonce\":\"YWJjZGVmZ2hpamts\",\"tag\":\"MDEyMzQ1Njc4OUFCQ0RFRg==\",\"ciphertext\":\"Zg==\"}"
  // The 132-byte envelope contains 16 quote characters. Embedding it as
  // a JSON string also requires its own opening and closing quotes.
  assert_eq(private_evidence_embedded_record_bytes(1), Some((132, 150L)))
  assert_eq(private_evidence_embedded_record_bytes(0), None)
  assert_eq(
    encode_private_evidence_envelope(encrypted),
    Some(@utf8.encode(wire)),
  )
  assert_eq(
    decode_private_evidence_envelope(@utf8.encode(wire)),
    Some(encrypted),
  )
  for invalid in ["Zh==", "Zg", ""] {
    assert_true(
      decode_private_evidence_envelope(
        @utf8.encode(wire.replace(old="Zg==", new=invalid)),
      )
      is None,
      msg=invalid,
    )
  }
}

///|
test "original Model state keeps the continuation Store envelope limit and AAD" {
  let extent = OriginalModelState
  let maximum = 4 * 1048576
  let cid = "sha256:" + "a".repeat(64)
  let expected_aad = "actql-private-publication-evidence/0.1\u0000original_model_state\u0000" +
    cid
  assert_eq(
    original_model_state_evidence_aad(cid),
    Some(@utf8.encode(expected_aad)),
  )
  assert_eq(extent.limit(), (maximum - 128) / 4 * 3)
  assert_eq(
    private_evidence_record_bytes(extent.limit(), extent~),
    Some(maximum),
  )
  assert_eq(private_evidence_record_bytes(extent.limit() + 1, extent~), None)
  let cipher = Bytes::make(extent.limit() + 28, b'\x00')
  let envelope = encode_private_evidence_envelope(cipher, extent~).unwrap()
  assert_eq(envelope.length(), maximum)
  assert_eq(decode_private_evidence_envelope(envelope, extent~), Some(cipher))
  assert_true(
    decode_private_evidence_envelope(envelope + b" ", extent~) is None,
  )
}

///|
test "Source capture uses the existing continuation Store AAD" {
  let cid = "sha256:" + "a".repeat(64)
  let aad = "actql-private-publication-evidence/0.1\u0000source_capture\u0000" +
    cid
  assert_eq(source_capture_evidence_aad(cid), Some(@utf8.encode(aad)))
  assert_true(source_capture_evidence_aad("sha256:invalid") is None)
}

///|
test "Source capture preserves the existing pre-encryption extent" {
  assert_eq(
    private_evidence_record_bytes(2_000_000, extent=SourceCapture),
    Some(2_666_796),
  )
  assert_true(
    private_evidence_record_bytes(2_000_001, extent=SourceCapture) is None,
  )
}

///|
test "Store record extent follows its configured boundary independently of the Model input limit" {
  let model_input = PrivateEvidenceExtent::ModelInput
  let model_limit = 3145728
  let configured = 3145731
  let store = StoreRecord(configured)
  assert_eq(model_input.limit(), model_limit)
  assert_eq(
    private_evidence_record_bytes(model_limit, extent=model_input),
    Some(4194432),
  )
  assert_eq(
    private_evidence_record_bytes(model_limit + 1, extent=model_input),
    None,
  )
  assert_eq(store.limit(), configured)
  for bytes in [configured - 1, configured] {
    assert_eq(private_evidence_record_bytes(bytes, extent=store), Some(4194436))
  }
  assert_eq(private_evidence_record_bytes(configured + 1, extent=store), None)
}

///|
test "large configured Store extents preserve the signed envelope representation" {
  let extent = StoreRecord(2147483647)
  assert_eq(extent.limit(), 1610612637)
  assert_eq(
    private_evidence_record_bytes(1610612637, extent~),
    Some(2147483644),
  )
  assert_eq(private_evidence_record_bytes(1610612638, extent~), None)
  assert_eq(
    private_evidence_record_bytes(1, extent=StoreRecord(-2147483647)),
    None,
  )
}

///|
test "private envelope bounds JSON before allocating its value tree" {
  let encrypted = b"abcdefghijkl" + b"f" + b"0123456789ABCDEF"
  let wire = encode_private_evidence_envelope(encrypted).unwrap()
  assert_true(private_evidence_envelope_structure(wire))
  let reordered = @utf8.encode(
    " { \"ciphertext\" : \"Zg==\", \"tag\" : \"MDEyMzQ1Njc4OUFCQ0RFRg==\", \"nonce\" : \"YWJjZGVmZ2hpamts\", \"vers\\u0069on\" : \"actql-private-publication-evidence/0.1\" } ",
  )
  assert_true(private_evidence_envelope_structure(reordered))
  assert_eq(decode_private_evidence_envelope(reordered), Some(encrypted))
  let dense = @utf8.encode(
    "{\"ciphertext\":\"a\",".repeat(200_000) +
    "\"ciphertext\":\"Zg==\",\"tag\":\"MDEyMzQ1Njc4OUFCQ0RFRg==\",\"nonce\":\"YWJjZGVmZ2hpamts\",\"version\":\"actql-private-publication-evidence/0.1\"}",
  )
  let extent = StoreRecord(16_777_216)
  assert_true(dense.length() < extent.limit())
  assert_false(private_evidence_envelope_structure(dense))
  assert_true(decode_private_evidence_envelope(dense, extent~) is None)
}

///|
test "an array and a five-byte depth refusal cannot use the private object quote" {
  let array = b"[1,2,3,4]"
  let array_shape = @source.observe_json_wire_structure(array, 1)
  assert_eq(array_shape.node_upper, 5)
  assert_eq(array_shape.arrays, 1)
  assert_false(array_shape.depth_exceeded)
  assert_false(private_evidence_envelope_structure(array))
  assert_true(decode_private_evidence_envelope(array) is None)

  // The scanner's fallback for a depth refusal is the input byte length.
  for nested in [b"[[1]]", b"{\"a\":[1,2]}", b"{\"\":["] {
    let nested_shape = @source.observe_json_wire_structure(nested, 1)
    assert_eq(nested_shape.node_upper, nested.length())
    assert_true(nested_shape.depth_exceeded)
    assert_false(private_evidence_envelope_structure(nested))
    assert_true(decode_private_evidence_envelope(nested) is None)
  }
}
