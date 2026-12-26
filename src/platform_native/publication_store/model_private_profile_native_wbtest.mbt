///|
// These are physical Model evidence fixtures. They issue no Model invocation,
// selection, settlement or permissions.
#cfg(target="native")
fn model_profile_leaf(
  store : Store,
  crypto : @signature.Library,
  ordinal : Int32,
  wire : String,
) -> Result[PrivateEffectEvidenceCustody, NativePublicationStoreIssue] {
  prepare_private_effect_custody(
    store,
    native_payload_cid("original-model-holding-\{ordinal}"),
    "model_invocation_evidence",
    native_payload_cid("original-model-evidence-\{ordinal}"),
    wire,
    "model_evidence_custody",
    "model-evidence",
    "{\"cleanup_complete\":true}",
    crypto,
    Bytes::makei(32, i => i.to_byte()),
  )
}

///|
#cfg(target="native")
test "Model private Store charges the exact UTF8 envelope sizes and reopens original bytes" {
  let (store, authority, library, root) = native_payload_fixture(
    "model-envelope-profile",
    66604L,
    max_record_bytes=65668L,
  ).unwrap()
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  // Authored UTF-8 sizes and an independent 128-byte envelope plus four
  // ciphertext characters per three input bytes, including a partial group.
  let vectors = [
    ("a", 1, 132),
    ("ab", 2, 132),
    ("abc", 3, 132),
    ("é", 2, 132),
    ("e\u0301", 3, 132),
    ("\r\n", 2, 132),
    ("{\"p\":null}", 10, 144),
    ("x".repeat(49153), 49153, 65668),
  ]
  let saved = []
  for index, vector in vectors {
    let (wire, plain, encrypted) = vector
    let layout = store.private_evidence_custody_construction(wire).unwrap()
    assert_eq(layout.envelope_bytes, encrypted)
    assert_true(
      layout.workspace.owned_wire_bytes >= (plain + encrypted).to_int64(),
    )
    let leaf = model_profile_leaf(store, crypto, index, wire).unwrap()
    assert_eq(leaf.reserved_bytes(), encrypted.to_int64())
    store.with_write(write => leaf.persist(write)).unwrap()
    let row = store.database.read(leaf.table, leaf.holding).unwrap()
    assert_eq(row.body.length(), encrypted)
    assert_eq(row.body, leaf.envelope)
    assert_false(physical_equal(row.body, leaf.envelope))
    saved.push(row.body)
  }
  let usage = store.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (66604L, 8L))
  assert_true(store.close().unwrap())
  let cold = open_store_owned_with_custody(
    StandaloneJournal(library),
    root,
    authority,
    66604L,
    8L,
    65668L,
    true,
  ).unwrap()
  for index, vector in vectors {
    let (wire, plain, _) = vector
    let leaf = model_profile_leaf(cold, crypto, index, wire).unwrap()
    let (row, retired) = cold.with_read(read => leaf.read(read)).unwrap()
    assert_false(retired)
    assert_eq(row.body, saved[index])
    let bytes = crypto
      .open_private_evidence(
        leaf.key,
        "model_invocation_evidence",
        leaf.semantic_cid,
        row.body,
      )
      .unwrap()
    assert_eq(bytes.length(), plain)
    assert_eq(bytes, @utf8.encode(wire))
    assert_true(cold.with_write(write => leaf.retry_cleanup(write)).unwrap())
    assert_false(cold.with_write(write => leaf.retry_cleanup(write)).unwrap())
  }
  let released = cold.capacity_usage().unwrap()
  assert_eq((released.reserved_bytes, released.reserved_objects), (0L, 0L))
  assert_true(cold.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
test "Model private envelope at its byte limit is admitted and one byte short leaves no holding" {
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  for
    (size, wire) in [
      (132L, "abc"),
      (11052L, "x".repeat(8192)),
      (16384L, "{\"reason\":null,\"risk\":\"e\u0301\"}\r\n" + " ".repeat(12162)),
    ] {
    let (exact, _, _, _) = native_payload_fixture(
      "model-envelope-exact-\{size}",
      size,
      max_record_bytes=size,
    ).unwrap()
    assert_eq(
      exact.private_evidence_custody_construction(wire).unwrap().envelope_bytes.to_int64(),
      size,
    )
    let leaf = model_profile_leaf(exact, crypto, 0, wire).unwrap()
    assert_eq(leaf.reserved_bytes(), size)
    // The last complete group fits exactly. A new group needs four more bytes.
    if size == 16384L {
      assert_eq(@utf8.encode(wire).length(), 12192)
      assert_true(
        exact.private_evidence_custody_construction(wire + "x") is None,
      )
      assert_true(
        model_profile_leaf(exact, crypto, 1, wire + "x")
        is Err(InvalidConfiguration),
      )
    }
    assert_eq(exact.capacity_usage().unwrap().reserved_objects, 0L)
    exact.with_write(write => leaf.persist(write)).unwrap()
    assert_eq(exact.capacity_usage().unwrap().reserved_bytes, size)
    assert_true(exact.with_write(write => leaf.retry_cleanup(write)).unwrap())
    assert_false(exact.with_write(write => leaf.retry_cleanup(write)).unwrap())
    assert_eq(exact.capacity_usage().unwrap().reserved_bytes, 0L)
    assert_true(exact.close().unwrap())
    let (short, _, _, _) = native_payload_fixture(
      "model-envelope-short-\{size}",
      size,
      max_record_bytes=size - 1L,
    ).unwrap()
    assert_true(short.private_evidence_custody_construction(wire) is None)
    assert_true(
      model_profile_leaf(short, crypto, 0, wire) is Err(InvalidConfiguration),
    )
    assert_true(
      short.database.read(leaf.table, leaf.holding) is Err(@sqlite.NotFound),
    )
    let usage = short.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
    assert_true(short.close().unwrap())
  }
  crypto.close_checked().unwrap()
}
