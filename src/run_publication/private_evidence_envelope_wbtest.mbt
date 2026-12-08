///|
test "private evidence retains exact nonce ciphertext and tag wire" {
  let encrypted = b"abcdefghijkl" + b"f" + b"0123456789ABCDEF"
  let wire = "{\"version\":\"actql-private-publication-evidence/0.1\",\"nonce\":\"YWJjZGVmZ2hpamts\",\"tag\":\"MDEyMzQ1Njc4OUFCQ0RFRg==\",\"ciphertext\":\"Zg==\"}"
  assert_eq(private_evidence_record_bytes(1), Some(wire.length()))
  assert_true(private_evidence_record_bytes(3 * 1048576) is None)
  assert_eq(
    private_evidence_record_bytes(3 * 1048576, extent=ModelInput),
    Some(private_evidence_envelope_fixed + 4 * 1048576),
  )
  assert_true(
    private_evidence_record_bytes(3 * 1048576 + 1, extent=ModelInput) is None,
  )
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
