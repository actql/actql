///|
#cfg(target="js")
test "Model Raw Read and Write reconcile only their original Store return" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("model-raw-store")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let bytes = b"{\xc3(}"
  let content = "sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08"
  let definition = captured_recovery_cid("model-raw-definition")
  let scope = captured_recovery_cid("model-raw-scope")
  let policy = captured_recovery_cid("model-raw-policy")
  let profile = captured_recovery_cid("model-raw-profile")
  let raw = (store : Store, label : String) => {
    let attempt = captured_recovery_cid(label)
    let slot = captured_recovery_cid(label + "-slot")
    let holding = captured_recovery_cid(label + "-holding")
    let descriptor =
      $|{"attempt":1,"attempt_cid":"\{attempt}","byte_count":4,"content_cid":"\{content}","effective_data_policy_cid":"\{policy}","http_status":503,"observed_at":"2026-10-12T00:00:01.000Z","phase":"entered","raw_capture_policy_cid":"\{policy}","response_profile_cid":"\{profile}","run_definition_cid":"\{definition}","scope_cid":"\{scope}","slot_cid":"\{slot}","store_authority_cid":"\{authority}","transport_eof":true,"version":"actql-model-raw-response/0.1"}
    let original = @publication.seal_run_evidence_value(
      "model_raw_response", descriptor, 8192, 128, 8,
    ).unwrap()
    let selection = (
      @publication.run_evidence_value_identity(original),
      holding,
      @publication.run_evidence_value_json(original),
      content,
      bytes.length(),
    )
    let private_custody = store
      .prepare_model_raw_payload_in_scope(selection, bytes, crypto, key)
      .unwrap()
    let custody : ModelEvidenceCustody = { private_custody, original, }
    custody
  }
  let pending = Ref(false)
  let refuse_return = Ref(false)
  let entries = Ref(0)
  let route = tag => {
    match tag {
      0 | 4 => {
        if pending.val {
          return 42
        }
        pending.val = true
        entries.val += 1
      }
      3 => {
        if !pending.val {
          return 43
        }
        if refuse_return.val {
          refuse_return.val = false
          return 41
        }
        pending.val = false
      }
      _ => ()
    }
    0
  }
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    route~,
    pending=() => pending.val,
    payload_bytes=65536L,
    store => {
      let original = raw(store, "raw-call")
      let sibling = raw(store, "raw-sibling")
      sibling.persist().unwrap()
      let sibling_cell = sibling.private_custody.holding
      let cell = original.private_custody.holding
      let table = original.private_custody.table
      let sibling_before = store.database.read(table, sibling_cell).unwrap()
      let writes = Ref(0)
      store.observe_allocation(step => {
        if step == "model-evidence-persisted" {
          writes.val += 1
        }
      })
      let owner = store.operation_original.unwrap()
      let reconcile = fn() raise {
        let before = entries.val
        assert_true(owner.pending_scope().unwrap())
        assert_true(original.confirm() is Err(CleanupPending))
        assert_true(original.persist() is Err(CleanupPending))
        assert_false(original.reconcile_original_store_return().unwrap())
        assert_false(owner.pending_scope().unwrap())
        assert_true(physical_equal(store.operation_original.unwrap(), owner))
        assert_eq(entries.val, before)
        assert_eq(writes.val, 1)
      }

      refuse_return.val = true
      assert_true(
        original.persist()
        is Err(OperationRouting(None, @sqlite.OperationRoutingBefore(41))),
      )
      let committed = store.database.read(table, cell).unwrap()
      assert_eq(committed.revision, 0L)
      reconcile()

      refuse_return.val = true
      assert_true(
        original.confirm()
        is Err(OperationRouting(None, @sqlite.OperationRoutingBefore(41))),
      )
      reconcile()
      assert_eq(
        @publication.run_evidence_value_identity(original.confirm().unwrap()),
        @publication.run_evidence_value_identity(original.original),
      )
      let saved = store.database.read(table, cell).unwrap()
      assert_eq(
        (saved.revision, saved.body),
        (committed.revision, committed.body),
      )
      let sibling_after = store.database.read(table, sibling_cell).unwrap()
      assert_eq(
        (sibling_after.revision, sibling_after.body),
        (sibling_before.revision, sibling_before.body),
      )
      let usage = store.capacity_usage().unwrap()
      assert_eq(usage.reserved_objects, 2L)
      assert_eq(
        usage.reserved_bytes,
        original.reserved_bytes() + sibling.reserved_bytes(),
      )
      assert_true(store.close().unwrap())
    },
  )
}

///|
#cfg(target="js")
test "Model Source retirement removes the funded encrypted row and reservation together" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("model-source-retirement")
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let default_extent = @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
  let capture = prepare_native_model_waiting_source_capture(
    Bytes::makei(default_extent.to_int() + 1, index => index.to_byte()),
  ).unwrap()
  let definition = model_evidence_capacity_definition("source-retirement")
  let capacity = 1048576L
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes=capacity,
    record_bytes=capacity,
    journal_bytes=Some(default_extent),
    store => {
      let (target, reservation, aad) = store
        .captured_model_source_target(definition, 0)
        .unwrap()
      let saved = store
        .with_write(write => {
          store.database.begin_immediate().unwrap()
          store
          .stage_captured_model_source(
            write, definition, 0, capture, crypto, key,
          )
          .unwrap()
          let (saved, _) = store
            .read_model_source_capture_envelope(
              write.read_access(),
              target,
              reservation,
              crypto,
              key,
              aad,
              _ => true,
            )
            .unwrap()
          store.database.commit().unwrap()
          Ok(saved)
        })
        .unwrap()
      let extent = saved.body.length().to_int64()
      assert_true(extent > default_extent)
      let required = 7L * extent + 512L
      let read = (rows, budget) => {
        store.read_model_source_capture_envelope(
          rows,
          target,
          reservation,
          crypto,
          key,
          aad,
          requested => requested <= budget,
        )
      }
      assert_true(
        store.with_read(rows => read(rows, required - 1L))
        is Err(InvalidConfiguration),
      )
      for commit in [false, true] {
        assert_eq(store.capacity_usage().unwrap().reserved_bytes, extent)
        assert_eq(store.capacity_usage().unwrap().reserved_objects, 1L)
        let (plaintext, encrypted, default_refusal) = store
          .with_write(write => {
            store.database.begin_immediate().unwrap()
            let (row, plaintext) = read(write.read_access(), required).unwrap()
            let default_refusal = write.remove_exact(
                target.namespace_name,
                target.key,
                row.revision,
                row.body,
              )
              is Err(@sqlite.BodyTooLarge)
            remove_expired_review_original(
              write,
              target.namespace_name,
              target.key,
              reservation,
              row,
            ).unwrap()
            if commit {
              store.database.commit().unwrap()
            } else {
              store.database.rollback().unwrap()
            }
            Ok((plaintext, row.body, default_refusal))
          })
          .unwrap()
        assert_eq(plaintext, capture.body)
        assert_eq(encrypted, saved.body)
        assert_true(default_refusal)
      }
      assert_true(store.close().unwrap())
    },
  )
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes=capacity,
    record_bytes=capacity,
    journal_bytes=Some(default_extent),
    store => {
      let (target, reservation, _) = store
        .captured_model_source_target(definition, 0)
        .unwrap()
      assert_true(
        store.database.observe_body_extent(target.namespace_name, target.key)
        is Err(@sqlite.NotFound),
      )
      assert_true(
        store.database.read_capacity("publication_payload", reservation)
        is Err(@sqlite.NotFound),
      )
      assert_true(store.close().unwrap())
    },
  )
}
