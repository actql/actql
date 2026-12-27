///|
test "Local crypto authenticates the Native continuation and Effect capture envelopes" {
  let library = @signature.bind_local_crypto(test_local_crypto()).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:" + "0".repeat(64)
  let plain = b"native-private-evidence-fixture"
  // The same independent vector is checked by the Native Store cipher.
  let known = b"{\"version\":\"actql-private-publication-evidence/0.1\",\"nonce\":\"AAECAwQFBgcICQoL\",\"tag\":\"3yJDT2CxbtjfVQftN2GjCg==\",\"ciphertext\":\"KWOicrOA72v/KOHqxYxVCPW/41GeGDpRXg6d8WgbZQ==\"}"
  assert_eq(
    library.open_private_evidence(key, "continuation_record", cid, known),
    Ok(plain),
  )
  let capture = b"{\"version\":\"actql-private-publication-evidence/0.1\",\"nonce\":\"AAECAwQFBgcICQoL\",\"tag\":\"Kl0I/chTHRBRVhomWM83vQ==\",\"ciphertext\":\"KWOicrOA72v/KOHqxYxVCPW/41GeGDpRXg6d8WgbZQ==\"}"
  assert_eq(
    library.open_private_evidence(key, "effect_capture", cid, capture),
    Ok(plain),
  )
  assert_true(
    library.open_private_evidence(key, "continuation_record", cid, capture)
    is Err(CipherRejected),
  )
  let envelope = library
    .seal_private_evidence(key, "continuation_record", cid, plain)
    .unwrap()
  assert_eq(
    library.open_private_evidence(key, "continuation_record", cid, envelope),
    Ok(plain),
  )
  assert_true(
    library.open_private_evidence(key, "checkpoint", cid, envelope)
    is Err(CipherRejected),
  )
  assert_true(
    library.open_private_evidence(
      key,
      "continuation_record",
      "sha256:" + "1".repeat(64),
      envelope,
    )
    is Err(CipherRejected),
  )
  assert_true(
    library.open_private_evidence(
      Bytes::make(32, 0),
      "continuation_record",
      cid,
      envelope,
    )
    is Err(CipherRejected),
  )
  library.close_checked().unwrap()
  assert_true(
    library.open_private_evidence(key, "continuation_record", cid, envelope)
    is Err(CipherRejected),
  )
}
