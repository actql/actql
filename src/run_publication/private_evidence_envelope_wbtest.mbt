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
