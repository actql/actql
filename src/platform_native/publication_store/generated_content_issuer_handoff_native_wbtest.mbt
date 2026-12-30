///|
test "Native Store retains the confirmed generated original when issuer authority ends during issuance" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap()
  let library = @sqlite.load_library(path).unwrap()
  let (store, authority, _) = native_content_store_fixture(
    "generated-issuer-handoff",
    18L,
    library,
    diagnostic_ceiling=Some(512),
  )
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let (candidate, output) = native_generated_jsonl(authority, limits)
  let holding = native_payload_cid("generated-issuer-handoff")
  let custody = store
    .prepare_generated_content_custody(candidate, holding)
    .unwrap()
  custody.persist_generated_backing(output).unwrap()
  custody.confirm(4).unwrap()
  let wire = @publication.generated_content_reference_wire(candidate)
  let confirm_original = (_, received) => {
    received == wire && custody.matches_generated_confirmed(candidate)
  }
  let current = Ref(true)
  let expiring_issuer = @admitted.bind_reference_issuer(confirm_original, _ => {
    let permitted = current.val
    current.val = false
    permitted
  })
  let revoked = @publication.issue_generated_content_reference(
    candidate, expiring_issuer, limits,
  ).unwrap()
  guard revoked.value is @admitted.Reference(revoked_reference) else {
    fail("expected the checked reference before its issuer retired")
  }
  assert_false(current.val)
  let staged : Array[Byte] = []
  let stage = (chunk : Bytes) => {
    for byte in chunk {
      staged.push(byte)
    }
    Ok(())
  }
  assert_true(
    custody.stage_effect_content(
      Generated(candidate),
      revoked_reference,
      4,
      () => true,
      stage,
    )
    is Err(RecoveryRequired),
  )
  assert_true(staged.is_empty())
  assert_true(custody.reader is None)
  assert_true(custody.matches_generated_selection(store, candidate, holding))
  assert_true(custody.matches_generated_confirmed(candidate))
  let held = store.capacity_usage().unwrap()
  assert_eq((held.reserved_bytes, held.reserved_objects), (18L, 1L))

  let restored_issuer = @admitted.bind_reference_issuer(confirm_original, _ => {
    true
  })
  let restored = @publication.issue_generated_content_reference(
    candidate, restored_issuer, limits,
  ).unwrap()
  guard restored.value is @admitted.Reference(restored_reference) else {
    fail("expected the original reference under current authority")
  }
  assert_eq(@admitted.reference_wire(restored_reference), wire)
  assert_eq(
    @admitted.reference_identity_cid(restored_reference),
    @admitted.reference_identity_cid(revoked_reference),
  )
  custody
  .stage_effect_content(
    Generated(candidate),
    restored_reference,
    4,
    () => true,
    stage,
  )
  .unwrap()
  assert_eq(Bytes::from_array(staged), b"{\"id\":1}\n{\"id\":2}\n")
  assert_true(custody.reader is None)
  assert_true(custody.retry_cleanup().unwrap())
  let retained = store.capacity_usage().unwrap()
  assert_eq((retained.reserved_bytes, retained.reserved_objects), (18L, 1L))
  assert_true(store.close().unwrap())
  assert_true(library.close_checked() is Err(@sqlite.Physical(_)))
}
