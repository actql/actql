///|
#cfg(target="js")
test "advancing a Source review keeps its exact encrypted prefix under the next checkpoint" {
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let capture = prepare_native_model_waiting_source_capture(
    b"original Source snapshot",
  ).unwrap()
  let seal = scope => {
    @checkpoint.seal_checkpoint(
      {
        checkpoint_id: @checkpoint.effect_source_read_checkpoint_id(
          "original-run", scope,
        ).unwrap(),
        continuation_state_cid: captured_recovery_cid("continuation"),
        subject: @checkpoint.RunUnit(
          run_id="original-run",
          unit_id="original-unit",
          run_definition_cid=captured_recovery_cid("definition"),
        ),
        phase: @checkpoint.Preflight,
        kind: @checkpoint.ReadAccess,
        required_artifact_cid: scope,
        review_projection_cid: captured_recovery_cid("question"),
        requirements: [@checkpoint.InvocationScopeApproved],
        reason_code: "read_access_required",
        human_summary: "Original Source review",
        created_at: "2026-10-11T00:00:00.000Z",
        expires_at: "2026-10-11T01:00:00.000Z",
      },
      @checkpoint.installed_checkpoint_wire_limits(),
    ).unwrap()
  }
  let previous = seal(captured_recovery_cid("first"))
  let next = seal(captured_recovery_cid("next"))
  let (old_target, old_reservation) = model_waiting_source_target(
    previous.checkpoint_cid,
    0,
  )
  let (next_target, next_reservation) = model_waiting_source_target(
    next.checkpoint_cid,
    0,
  )
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("waiting-source-transfer")
  let extent = capture.extent.to_int64()
  let saved = Ref(b"")
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes=extent,
    max_objects=1L,
    store => {
      store
      .with_write(write => {
        store.database.begin_immediate().unwrap()
        let staged = store
          .stage_model_waiting_envelope(
            write,
            old_target,
            old_reservation,
            crypto,
            key,
            capture.aad,
            capture.body,
            @publication.SourceCapture,
          )
          .unwrap()
        saved.val = staged.body
        store.database.commit().unwrap()
        Ok(())
      })
      .unwrap()
      for commit in [false, true] {
        let moved = store
          .with_write(write => {
            store.database.begin_immediate().unwrap()
            let moved = store
              .remove_checkpoint_source_captures(
                write,
                previous,
                [capture.cid],
                crypto,
                key,
                _ => true,
                false,
                Some(next),
              )
              .unwrap()
            if commit {
              store.database.commit().unwrap()
            } else {
              store.database.rollback().unwrap()
            }
            Ok(moved)
          })
          .unwrap()
        assert_eq(moved.length(), 1)
        assert_true(moved[0].target == next_target)
        assert_eq(moved[0].successor_revision(), 0L)
        assert_eq(moved[0].body, saved.val)
        let (present, missing, reservation) = if commit {
          (next_target, old_target, old_reservation)
        } else {
          (old_target, next_target, next_reservation)
        }
        assert_eq(
          store.database.read(present.namespace_name, present.key).unwrap().body,
          saved.val,
        )
        assert_true(
          store.database.read(missing.namespace_name, missing.key)
          is Err(@sqlite.NotFound),
        )
        assert_true(
          store.database.read_capacity("publication_payload", reservation)
          is Err(@sqlite.NotFound),
        )
        let capacity = store.capacity_usage().unwrap()
        assert_eq(
          (capacity.reserved_bytes, capacity.reserved_objects),
          (extent, 1L),
        )
      }
      assert_true(store.close().unwrap())
    },
  )
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes=extent,
    max_objects=1L,
    store => {
      let (row, original) = store
        .with_read(rows => {
          store.read_checkpoint_source_capture(
            rows,
            next,
            0,
            capture.cid,
            crypto,
            key,
            _ => true,
          )
        })
        .unwrap()
      assert_eq(row.body, saved.val)
      assert_eq(original, capture.body)
      assert_true(store.close().unwrap())
    },
  )
}
