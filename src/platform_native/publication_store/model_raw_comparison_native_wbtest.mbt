///|
// Physical inputs only. The synthetic descriptor strings do not authorize
// a Model call or settle an attempt.
#cfg(target="native")
test "authenticated Model Raw descriptors reject unequal and invalid UTF8 without replacing bytes" {
  let (store, _, _, crypto, _) = raw_native_fixture("model-descriptor-bytes").unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:" + "a".repeat(64)
  // Independent Node AES-256-GCM vectors over descriptor bytes, LF and
  // canonical Base64 of the binary body. Choose three or four body bytes
  // so even a truncated descriptor has the original envelope extent.
  let cases = [
    (
      b"\xc3", "\ufffd", 4, "AQEBAQEBAQEBAQEB", "iOwEm3rPSjFq6OHSslU7Fg==", "tMmkZVDLKwHpaQ==",
    ),
    (
      b"\xc3(", "\ufffd(", 3, "AgICAgICAgICAgIC", "tOFXYfVY5y4hCynSS3btGA==", "WAAT+unhfw==",
    ),
    (
      b"\xf0\x9f\x92", "\ufffd", 3, "AwMDAwMDAwMDAwMD", "naNaVrvzBRgcGmWn62VVwQ==",
      "HtSu3ErCalg=",
    ),
    (
      b"a\x00", "a", 4, "BAQEBAQEBAQEBAQE", "eqaHgwJ9zO4+BvnGZaYUxw==", "BYfEyXlt396tOGY=",
    ),
    (
      b"abc", "abd", 3, "BQUFBQUFBQUFBQUF", "O2Pnn2l/lkfxePI1IOqkwQ==", "LVS7e+FtoqQ=",
    ),
    (
      b"e\xcc\x81", "é", 3, "BgYGBgYGBgYGBgYG", "6NeoPACzzoZ01C10/b+jpg==", "WZRsgzjlld8=",
    ),
    (b"\r", "\n", 3, "BwcHBwcHBwcHBwcH", "YMExtyW1gykMlioPbin+IA==", "AmDnDFdB"),
  ]
  for index, item in cases {
    let (bytes, expected, count, nonce, tag, ciphertext) = item
    let (raw, digest, suffix) = if count == 3 {
      (
        b"\x00\xff\r", "sha256:0be1b87a2642f70766b01c6330d0479ba08b54c0ba4ea07416f6ea0bdb456a90",
        b"\nAP8N",
      )
    } else {
      (
        b"\x00\xff\r\n", "sha256:e9489f37fb3051e9efa1dc916004d7274e7b63975e3209708947267f2393a9be",
        b"\nAP8NCg==",
      )
    }
    let holding = native_payload_cid("model-raw-compare-\{index}")
    let selection = (cid, holding, expected, digest, count)
    let owner = store
      .with_read(_ => {
        store.prepare_model_raw_payload_in_scope(selection, raw, crypto, key)
      })
      .unwrap()
    store.with_write(write => owner.persist(write)).unwrap()
    let (extent, _) = store
      .with_read(read => store.observe_entered_model_raw_extent(selection, read))
      .unwrap()
    store
    .with_publication_read(read => read.verify_original(extent, crypto, key))
    .unwrap()
    let wire =
      $|{"version":"actql-private-publication-evidence/0.1","nonce":"\{nonce}","tag":"\{tag}","ciphertext":"\{ciphertext}"}
    let replacement = @utf8.encode(wire)
    assert_eq(replacement.length(), owner.envelope.length())
    assert_eq(
      crypto
      .open_private_evidence(key, "model_raw_response", cid, replacement)
      .unwrap(),
      bytes + suffix,
    )
    // Replace only this test cell, preserving the same revision and quota.
    let before = store.capacity_usage().unwrap()
    let db = store.database
    db.begin_immediate().unwrap()
    db.remove_exact(owner.table, holding, 0L, owner.envelope).unwrap()
    assert_eq(db.insert(owner.table, holding, replacement).unwrap(), 0L)
    db.commit().unwrap()
    assert_true(
      store.with_read(read => owner.read(read)) is Err(StateCollision),
    )
    assert_true(
      store.with_publication_read(read => {
        read.verify_original(extent, crypto, key)
      })
      is Err(StateCollision),
    )
    assert_true(
      store.with_write(write => owner.retry_cleanup(write))
      is Err(StateCollision),
    )
    assert_eq(db.read(owner.table, holding).unwrap().body, replacement)
    let after = store.capacity_usage().unwrap()
    assert_eq(
      (after.reserved_bytes, after.reserved_objects),
      (before.reserved_bytes, before.reserved_objects),
    )
  }
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Model Raw captures an independent 8192-byte response and retains the exact descriptor on reopen" {
  let (store, authority, library, root) = native_payload_fixture(
    "model-original-raw-size",
    113856L,
    max_record_bytes=25620L,
  ).unwrap()
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  // The original physical test selected these 8192 bytes, independently
  // hashed by Node. Native packs descriptor, LF and 10924 Base64 characters
  // into one envelope.
  let original = Bytes::makei(8192, i => (i % 256).to_byte())
  let content = "sha256:dc404a613fedaeb54034514bc6505f56b933caa5250299ba7d094377a51caa46"
  let prefix = "{\"reason\":null,\"risk\":\"e\u0301\"}\r\n"
  let vectors = [
    ("", 14696),
    ("a", 14696),
    ("e\u0301\r\n", 14704),
    ("é\n", 14700),
    ("\u0000💡", 14704),
    (prefix, 14736),
    ("x".repeat(8192), 25620),
  ]
  let receipts = []
  for index, vector in vectors {
    let (descriptor, expected) = vector
    let cid = native_payload_cid("model-selected-descriptor-\{index}")
    let holding = native_payload_cid("model-selected-holding-\{index}")
    let selection = (cid, holding, descriptor, content, 8192)
    // Keep a mutable producer alias to distinguish a real snapshot from
    // borrowing the source through the original Store write.
    let backing = FixedArray::makei(8192, i => original[i])
    let input = backing.unsafe_reinterpret_as_bytes()
    let leaf = store
      .with_read(_ => {
        store.prepare_model_raw_payload_in_scope(selection, input, crypto, key)
      })
      .unwrap()
    assert_eq(leaf.envelope.length(), expected)
    assert_true(
      store.database.read(leaf.table, holding) is Err(@sqlite.NotFound),
    )
    backing.fill(b'X')
    assert_true(input != original)
    store.with_write(write => leaf.persist(write)).unwrap()
    receipts.push((selection, leaf))
  }
  let usage = store.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (113856L, 7L))
  assert_true(store.close().unwrap())
  let cold = open_store_owned_with_custody(
    StandaloneJournal(library),
    root,
    authority,
    113856L,
    7L,
    25620L,
    true,
  ).unwrap()
  for (selection, saved) in receipts {
    let (cid, _, descriptor, _, _) = selection
    let current = { ..saved, store: cold, }
    let (row, retired) = cold.with_read(read => current.read(read)).unwrap()
    assert_false(retired)
    assert_eq(row.body, saved.envelope)
    let plain = crypto
      .open_private_evidence(key, "model_raw_response", cid, row.body)
      .unwrap()
    assert_eq(plain, @utf8.encode(descriptor + "\n" + @base64.encode(original)))
    let foreign = {
      ..current,
      semantic_cid: native_payload_cid("other-model-descriptor"),
    }
    assert_true(
      cold.with_read(read => foreign.read(read))
      is Err(PrivateEvidence(CipherRejected)),
    )
    let (extent, quote) = cold
      .with_read(read => cold.observe_entered_model_raw_extent(selection, read))
      .unwrap()
    assert_eq(quote.envelope_bytes, row.body.length())
    assert_true(
      quote.workspace.owned_wire_bytes >= plain.length().to_int64() + 8192L,
    )
    cold
    .with_publication_read(read => read.verify_original(extent, crypto, key))
    .unwrap()
    if @utf8.encode(descriptor).length() == 8192 {
      let (cid, holding, _, content, count) = selection
      let oversized = (cid, holding, descriptor + "x", content, count)
      let before = cold.capacity_usage().unwrap()
      assert_true(
        cold.with_read(read => {
          cold.observe_entered_model_raw_extent(oversized, read)
        })
        is Err(InvalidConfiguration),
      )
      let after = cold.capacity_usage().unwrap()
      assert_eq(
        (after.reserved_bytes, after.reserved_objects),
        (before.reserved_bytes, before.reserved_objects),
      )
    }
    assert_true(cold.with_write(write => current.retry_cleanup(write)).unwrap())
  }
  let released = cold.capacity_usage().unwrap()
  assert_eq((released.reserved_bytes, released.reserved_objects), (0L, 0L))
  assert_true(cold.close().unwrap())
  crypto.close_checked().unwrap()
}
