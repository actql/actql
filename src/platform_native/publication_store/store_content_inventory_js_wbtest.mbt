///|
#cfg(target="js")
test "a Store reopens 101 original Content receipts without rewriting or reserving them again" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("store-content-inventory")
  let binding : @publication.GeneratedContentBinding = {
    content_store_id: "store-content-inventory",
    content_store_cid: authority,
    workspace_scope_cid: captured_recovery_cid("store-content-workspace"),
    storage_scope: "workspace",
    retention_class: "component",
    expires_at: None,
    availability_evidence_cid: captured_recovery_cid("store-content-available"),
    effective_data_policy_cid: captured_recovery_cid("store-content-policy"),
    data_classification: "internal",
    issuer_contract_cid: captured_recovery_cid("store-content-issuer"),
    capture_authority_cid: captured_recovery_cid("store-content-capture"),
  }
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let originals = Array::makei(101, index => {
    let bytes = @utf8.encode("file-\{index}")
    let original = @publication.prepare_captured_content_reference(
      binding,
      "text/plain",
      "sha256:" + @sha.hex(bytes),
      bytes.length(),
      limits,
    ).unwrap()
    let holding = captured_recovery_cid("store-content-row-\{index}")
    (holding, original, bytes)
  })
  // Five prefix bytes for each file, plus the 193 digits of 0 through 100.
  let payload_bytes = 698L
  let max_objects = 101L
  let generations : Array[@filesystem.NativeFileGeneration] = []
  let identities : Array[String] = []
  captured_recovery_store(
    path,
    authority,
    initialize=true,
    payload_bytes~,
    max_objects~,
    store => {
      for (holding, original, bytes) in originals {
        let custody = store
          .prepare_captured_content_custody(original, holding)
          .unwrap()
        custody.persist(bytes).unwrap()
        custody.confirm(8).unwrap()
        assert_true(custody.matches_confirmed(original))
        generations.push(
          store.root.inspect_generation(custody.name).unwrap().unwrap(),
        )
        let wire = @publication.captured_content_reference_wire(original)
        let issuer = @admitted.bind_reference_issuer(
          (_, received) => received == wire,
          _ => custody.matches_confirmed(original),
        )
        let issued = @publication.issue_captured_content_reference(
          original, issuer, limits,
        ).unwrap()
        guard issued.value is @admitted.Reference(reference) else {
          fail("expected the original Content reference")
        }
        let identity = @admitted.reference_identity_cid(reference)
        assert_false(identities.contains(identity))
        identities.push(identity)
        assert_true(custody.retry_cleanup().unwrap())
      }
      let usage = store.capacity_usage().unwrap()
      assert_eq(
        (usage.reserved_bytes, usage.reserved_objects),
        (payload_bytes, max_objects),
      )
      assert_true(store.close().unwrap())
    },
  )
  captured_recovery_store(
    path,
    authority,
    initialize=false,
    payload_bytes~,
    max_objects~,
    store => {
      assert_eq(store.recover().unwrap().retained, 101)
      let before = store.capacity_usage().unwrap()
      assert_eq(
        (before.reserved_bytes, before.reserved_objects),
        (payload_bytes, max_objects),
      )
      for index, item in originals {
        let (holding, original, bytes) = item
        let restored = store
          .prepare_captured_content_custody(original, holding)
          .unwrap()
        restored.restore().unwrap()
        restored.confirm(8).unwrap()
        let wire = @publication.captured_content_reference_wire(original)
        let issuer = @admitted.bind_reference_issuer(
          (_, received) => received == wire,
          _ => restored.matches_confirmed(original),
        )
        let issued = @publication.issue_captured_content_reference(
          original, issuer, limits,
        ).unwrap()
        guard issued.value is @admitted.Reference(reference) else {
          fail("expected the restored Content reference")
        }
        assert_eq(
          @admitted.reference_identity_cid(reference),
          identities[index],
        )
        let received : Array[Byte] = []
        restored
        .stage_effect_content(Captured(original), reference, 8, () => true, chunk => {
          for byte in chunk {
            received.push(byte)
          }
          Ok(())
        })
        .unwrap()
        assert_eq(Bytes::from_array(received), bytes)
        assert_true(restored.writer is None && restored.reader is None)
        assert_eq(
          store.root.inspect_generation(restored.name).unwrap(),
          Some(generations[index]),
        )
        assert_true(restored.retry_cleanup().unwrap())
      }
      // A retry of an already retained original still succeeds at full quota.
      let (holding, original, bytes) = originals[100]
      let replay = store
        .prepare_captured_content_custody(original, holding)
        .unwrap()
      replay.persist(bytes).unwrap()
      replay.confirm(8).unwrap()
      assert_true(replay.writer is None)
      assert_eq(
        store.root.inspect_generation(replay.name).unwrap(),
        Some(generations[100]),
      )
      assert_true(replay.retry_cleanup().unwrap())
      let after = store.capacity_usage().unwrap()
      assert_eq(
        (after.reserved_bytes, after.reserved_objects),
        (payload_bytes, max_objects),
      )
      assert_true(store.close().unwrap())
    },
  )
}
