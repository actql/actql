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
  let continuation = @utf8.encode(
    Json::object({
      "version": Json::string("actql-installed-model-checkpoint-storage/0.1"),
      "run_definition_cid": Json::string("sha256:" + "a".repeat(64)),
      "model_invocation_scope_cid": Json::string("sha256:" + "b".repeat(64)),
      "review_projection_cid": Json::string("sha256:" + "c".repeat(64)),
      "review_storage_cid": Json::string("sha256:" + "d".repeat(64)),
      "continuation_wire": Json::string("original captured invocation"),
      "source_captures": Json::array(
        captures.map(capture => Json::string(capture.cid)),
      ),
    }).stringify(),
  )
  let effect = original_continuation_test_checkpoint(continuation)
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..effect.checkpoint,
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ModelInvocation,
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    @checkpoint.installed_checkpoint_wire_limits(),
  ).unwrap()
  let checkpoint_cid = artifact.checkpoint_cid
  let mutations = store
    .with_write(write => {
      store.database.begin_immediate().unwrap()
      let mutations = []
      for index, capture in captures {
        let (target, reservation) = model_waiting_source_target(
          checkpoint_cid, index,
        )
        match
          store.stage_model_waiting_envelope(
            write,
            target,
            reservation,
            crypto,
            key,
            capture.aad,
            capture.body,
            @publication.SourceCapture,
          ) {
          Ok(mutation) => mutations.push(mutation)
          Err(issue) => {
            store.database.rollback().unwrap()
            return Err(issue)
          }
        }
      }
      store.database.commit().unwrap()
      Ok(mutations)
    })
    .unwrap()
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    captures[0].extent.to_int64() + captures[1].extent.to_int64(),
  )
  let (pending_target, pending_reservation) = model_waiting_source_target(
    "sha256:" + "5".repeat(64),
    0,
  )
  let pending = prepare_native_model_waiting_source_capture(
    b"uncommitted Source for another Checkpoint",
  ).unwrap()
  let committed_usage = store.capacity_usage().unwrap()
  let (staged_wire, observed_wire, observed_original) = store
    .with_write(write => {
      store.database.begin_immediate().unwrap()
      let staged = store
        .stage_model_waiting_envelope(
          write,
          pending_target,
          pending_reservation,
          crypto,
          key,
          pending.aad,
          pending.body,
          @publication.SourceCapture,
        )
        .unwrap()
      let (row, original) = store
        .read_model_source_capture_envelope(
          write.read_access(),
          pending_target,
          pending_reservation,
          crypto,
          key,
          pending.aad,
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
        pending.aad,
        _ => true,
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  for index, capture in captures {
    let (target, reservation) = model_waiting_source_target(
      checkpoint_cid, index,
    )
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
    let (row, original) = read(capture.aad).unwrap()
    assert_eq(row.body, mutations[index].body)
    assert_true(row.body != capture.body)
    assert_eq(original, capture.body)
    assert_true(
      read(captures[1 - index].aad) is Err(PrivateEvidence(CipherRejected)),
    )
  }
  let original = @run_host.admit_client_model_review_continuation(
    artifact,
    continuation,
    65536,
    (_, _, _) => true,
    artifact.checkpoint.created_at,
    () => true,
  ).unwrap()
  let retained_target : @run_host.ClientJournalPhysicalKey = {
    namespace_name: "model_evidence_custody",
    key: checkpoint_cid + "/continuation",
  }
  reopened
  .with_write(write => {
    reopened.database.begin_immediate().unwrap()
    // A stopped owner can retry after a rolled-back return or repeat the
    // exact operation after commit. Neither case selects other evidence.
    reopened
    .remove_model_waiting_sources(
      write,
      original,
      crypto,
      key,
      _ => true,
      repeatable=true,
    )
    .unwrap()
    reopened.database.rollback().unwrap()
    Ok(())
  })
  .unwrap()
  assert_eq(reopened.capacity_usage().unwrap().reserved_objects, 2L)
  let kept = reopened
    .with_write(write => {
      reopened.database.begin_immediate().unwrap()
      let committed = reopened
        .stage_model_waiting_envelope(
          write,
          retained_target,
          "completed-evidence",
          crypto,
          key,
          captures[0].aad,
          continuation,
          @publication.EvidenceLeaf,
        )
        .unwrap()
      for _ in 0..<2 {
        reopened
        .remove_model_waiting_sources(
          write,
          original,
          crypto,
          key,
          _ => true,
          repeatable=true,
        )
        .unwrap()
      }
      reopened.database.commit().unwrap()
      Ok(committed)
    })
    .unwrap()
  let retained = reopened.database
    .read(retained_target.namespace_name, retained_target.key)
    .unwrap()
  assert_eq(retained.body, kept.body)
  assert_eq(reopened.capacity_usage().unwrap().reserved_objects, 1L)
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    kept.body.length().to_int64(),
  )
  for index in 0..<captures.length() {
    let (target, reservation) = model_waiting_source_target(
      checkpoint_cid, index,
    )
    assert_true(
      reopened.database.read(target.namespace_name, target.key)
      is Err(@sqlite.NotFound),
    )
    assert_true(
      reopened.database.read_capacity("publication_payload", reservation)
      is Err(@sqlite.NotFound),
    )
  }
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
}
