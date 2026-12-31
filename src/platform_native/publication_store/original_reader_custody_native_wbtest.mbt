///|
// A refusal before close is retryable. A lost ACK after the descriptor
// was consumed has a different outcome in effect_result_payload_native_wbtest.
#cfg(target="native")
test "failed verification keeps the primary and returns only its own reader on retry" {
  let (store, authority, library, path) = native_payload_fixture(
    "verification-reader-close", 64L,
  ).unwrap()
  let sibling = payload_cleanup_reader(store, authority)
  let generation = sibling.material_generation_cid
  let seal = store.inspect_payload(generation).unwrap()
  assert_eq(sibling.next(2).unwrap().bytes, b"pa")
  let before = store.capacity_usage().unwrap()

  // The verifier borrows the same sealed bytes through a separate directory
  // handle. Fail its read, then refuse two returns before touching its FD.
  let root = @filesystem.open_root(path).unwrap()
  let reader = root.open_reader(seal.object_name, seal.generation).unwrap()
  assert_eq(reader.next(1).unwrap().bytes, b"p")
  let primary = reader.finish().unwrap_err()
  assert_true(primary is @filesystem.IncompleteRead)
  let attempts = Ref(0)
  let give_back = () => {
    attempts.val += 1
    if attempts.val <= 2 {
      Err(@filesystem.Read("reader return deferred"))
    } else {
      reader.close()
    }
  }
  let observed = store.with_read(_ => {
    store.fail_payload_verification(
      Child(root, Some(give_back)),
      Filesystem(primary),
    )
  })
  assert_true(
    observed
    is Err(
      OperationCleanup(
        Some(Filesystem(@filesystem.IncompleteRead)),
        Filesystem(@filesystem.Read("reader return deferred")),
      ),
    ),
  )
  assert_eq(attempts.val, 1)
  assert_true(
    store.close() is Err(Filesystem(@filesystem.Read("reader return deferred"))),
  )
  assert_eq(attempts.val, 2)
  guard store.pending_payload_verification is Some(Child(retained, Some(_))) else {
    fail("unconfirmed reader and directory were released")
  }
  assert_true(physical_equal(root, retained))
  assert_true(store.open_payload_reader(generation) is Err(CleanupPending))
  assert_true(store.reclaim_payload(generation) is Err(ReaderBusy))
  assert_false(store.closed)
  assert_false(sibling.closed)

  assert_true(store.close() is Err(CleanupPending))
  assert_eq(attempts.val, 3)
  assert_true(store.pending_payload_verification is None)
  assert_true(reader.finish() is Err(@filesystem.ReaderClosed))
  assert_eq(store.active_readers.get(generation), Some(1))
  assert_eq(sibling.next(8).unwrap().bytes, b"yload")
  assert_true(sibling.next(8).unwrap().eof)
  sibling.finish().unwrap()
  let after = store.capacity_usage().unwrap()
  assert_eq(after.reserved_bytes, before.reserved_bytes)
  assert_eq(after.reserved_objects, before.reserved_objects)
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())
  assert_eq(attempts.val, 3)

  let reopened = open_store(library, path, authority, 64L, 8L, 65536L).unwrap()
  let cold = reopened
    .open_payload_reader(generation, expected_seal=seal)
    .unwrap()
  assert_eq(cold.next(8).unwrap().bytes, b"payload")
  cold.finish().unwrap()
  assert_true(reopened.close().unwrap())
}

///|
#cfg(target="native")
test "each selected Effect Preview read checks the original extent and current ciphertext" {
  let (store, _, _, crypto, _) = raw_native_fixture("preview-original-read").unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let holding = native_payload_cid("preview-original-holding")
  let semantic = native_payload_cid("preview-original-semantic")
  let table = "effect_preview_custody"
  let wire = "{\"review\":\"original\"}"
  let custody = prepare_private_effect_custody(
    store, holding, "effect_preview", semantic, wire, table, "effect-preview", "retired",
    crypto, key,
  ).unwrap()
  store.with_write(write => custody.persist(write)).unwrap()
  let db = store.database
  let before = store.capacity_usage().unwrap()
  let header = db.observe_body_extent(table, holding).unwrap()
  assert_eq(header.body_bytes, custody.envelope.length().to_int64())
  // Independent SHA-256 of the literal UTF-8 wire. Only the observed extent
  // crosses Read scopes, never a previously accepted plaintext.
  let extent : EffectPreviewReadExtent = {
    store,
    holding,
    physical: { header, parts: None, },
    semantic_cid: semantic,
    projection_cid: "sha256:b2e93121f91940c32e3790f9e43b7df7b1eb4c992b5bbabcd5670524b3724bc0",
  }
  let read = selected => {
    store.with_publication_read(current => {
      current.read_effect_preview_original_bytes(selected, crypto, key)
    })
  }
  // Break the opening byte before the first selected read. The extent and
  // revision still match. Refusal must leave the original reservation live.
  let damaged = b"!" + custody.envelope[1:].to_owned()
  db.begin_immediate().unwrap()
  db.remove_exact(table, holding, 0L, custody.envelope).unwrap()
  assert_eq(db.insert(table, holding, damaged).unwrap(), 0L)
  assert_true(read(extent) is Err(PrivateEvidence(InvalidInput)))
  assert_eq(db.read(table, holding).unwrap().body, damaged)
  let retained = store.capacity_usage().unwrap()
  assert_eq(retained.reserved_bytes, before.reserved_bytes)
  assert_eq(retained.reserved_objects, before.reserved_objects)
  db.rollback().unwrap()
  for delta in [-1L, 1L] {
    let changed = { ..header, body_bytes: header.body_bytes + delta, }
    assert_true(
      read({ ..extent, physical: { ..extent.physical, header: changed, }, })
      is Err(Database(@sqlite.Collision)),
    )
  }
  assert_eq(read(extent).unwrap(), @utf8.encode(wire))
  db.begin_immediate().unwrap()
  db.remove_exact(table, holding, 0L, custody.envelope).unwrap()
  assert_true(read(extent) is Err(Database(@sqlite.NotFound)))
  assert_true(db.read(table, holding) is Err(@sqlite.NotFound))
  let replacement = crypto
    .seal_private_evidence(
      key, "effect_preview", semantic, b"{\"review\":\"replaced\"}",
    )
    .unwrap()
  assert_eq(replacement.length(), custody.envelope.length())
  assert_eq(db.insert(table, holding, replacement).unwrap(), 0L)
  assert_true(read(extent) is Err(StateCollision))
  assert_eq(db.read(table, holding).unwrap().body, replacement)
  let after = store.capacity_usage().unwrap()
  assert_eq(after.reserved_bytes, before.reserved_bytes)
  assert_eq(after.reserved_objects, before.reserved_objects)
  db.rollback().unwrap()
  assert_eq(read(extent).unwrap(), @utf8.encode(wire))
  assert_true(store.with_write(write => custody.retry_cleanup(write)).unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 0L)
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}
