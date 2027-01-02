///|
test "Whole Model source holdings restore each occurrence and its encrypted bytes" {
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let (store, authority, library, root) = native_payload_fixture(
    "model-waiting-source", 65536L,
  ).unwrap()
  let captures = [
    prepare_native_model_waiting_source_capture(b"first collected Source").unwrap(),
    prepare_native_model_waiting_source_capture(b"second collected Source").unwrap(),
  ]
  let definition = native_commit_fixture(store, authority, "waiting-source").run_definition
  let foreign = native_commit_fixture(
      store, authority, "foreign-waiting-source",
    ).run_definition
  let before_sources = store.capacity_usage().unwrap()
  let mutations = store
    .with_write(write => {
      store.database.begin_immediate().unwrap()
      let mutations = []
      for index, capture in captures {
        let (target, reservation, _) = store
          .captured_model_source_target(definition, index)
          .unwrap()
        store
        .stage_captured_model_source(
          write, definition, index, capture, crypto, key,
        )
        .unwrap()
        let rows = write.read_access()
        let stored = rows
          .read_with_body_limit(target.namespace_name, target.key, 65536L)
          .unwrap()
        let usage = rows
          .read_capacity("publication_payload", reservation)
          .unwrap()
        mutations.push((stored, usage))
      }
      store.database.commit().unwrap()
      Ok(mutations)
    })
    .unwrap()
  for index, (stored, usage) in mutations {
    assert_eq(usage.reserved_bytes, stored.body.length().to_int64())
    assert_eq(usage.reserved_bytes, captures[index].extent.to_int64())
    assert_eq(usage.reserved_objects, 1L)
  }
  let committed_usage = store.capacity_usage().unwrap()
  assert_eq(
    committed_usage.reserved_bytes - before_sources.reserved_bytes,
    captures[0].extent.to_int64() + captures[1].extent.to_int64(),
  )
  assert_eq(
    committed_usage.reserved_objects - before_sources.reserved_objects,
    captures.length().to_int64(),
  )
  let (pending_target, pending_reservation, pending_aad) = store
    .captured_model_source_target(foreign, 0)
    .unwrap()
  let pending = prepare_native_model_waiting_source_capture(
    b"uncommitted Source for another Run",
  ).unwrap()
  let (staged_wire, observed_wire, observed_original) = store
    .with_write(write => {
      store.database.begin_immediate().unwrap()
      store
      .stage_captured_model_source(write, foreign, 0, pending, crypto, key)
      .unwrap()
      let staged = write
        .read_access()
        .read_with_body_limit(
          pending_target.namespace_name,
          pending_target.key,
          65536L,
        )
        .unwrap()
      let (row, original) = store
        .read_model_source_capture_envelope(
          write.read_access(),
          pending_target,
          pending_reservation,
          crypto,
          key,
          pending_aad,
          _ => true,
        )
        .unwrap()
      store.database.rollback().unwrap()
      Ok((staged.body, row.body, original))
    })
    .unwrap()
  assert_eq(observed_wire, staged_wire)
  assert_eq(observed_original, pending.body)
  let returned_usage = store.capacity_usage().unwrap()
  assert_eq(
    (returned_usage.reserved_bytes, returned_usage.reserved_objects),
    (committed_usage.reserved_bytes, committed_usage.reserved_objects),
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  assert_true(
    reopened.with_read(rows => {
      reopened.read_model_source_capture_envelope(
        rows,
        pending_target,
        pending_reservation,
        crypto,
        key,
        pending_aad,
        _ => true,
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  for index, capture in captures {
    let (target, reservation, aad) = reopened
      .captured_model_source_target(definition, index)
      .unwrap()
    let read = aad => {
      reopened.with_read(rows => {
        reopened.read_model_source_capture_envelope(
          rows,
          target,
          reservation,
          crypto,
          key,
          aad,
          _ => true,
        )
      })
    }
    let (row, original) = read(aad).unwrap()
    assert_eq(row.body, mutations[index].0.body)
    assert_true(row.body != capture.body)
    assert_eq(original, capture.body)
    let (_, _, sibling_aad) = reopened
      .captured_model_source_target(definition, 1 - index)
      .unwrap()
    assert_true(read(sibling_aad) is Err(PrivateEvidence(CipherRejected)))
  }
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
test "a resumable Source body retains the original capture wire limit" {
  let exact = 2_000_000
  let body = Bytes::makei(exact, _ => b'x')
  let captured = prepare_native_model_waiting_source_capture(body).unwrap()
  assert_eq(captured.body, body)
  assert_eq(
    captured.extent,
    @publication.private_evidence_record_bytes(
      exact,
      extent=@publication.SourceCapture,
    ).unwrap(),
  )
  assert_true(
    prepare_native_model_waiting_source_capture(
      Bytes::makei(exact + 1, _ => b'x'),
    )
    is Err(InvalidConfiguration),
  )
}
