///|
#cfg(target="native")
test "registered Effect Capture uses the confirmed exact checkpoint locator on the original Native Read" {
  let name = "registered-effect-capture-locator"
  let database = epoch_test_database(name)
  defer database.close_checked().unwrap()
  let (journal, request, _) = resume_test_approved(database)
  guard journal.retained(request) is Ok(Some(run)) &&
    run.checkpoint is Some(record) else {
    fail("original Effect checkpoint is unavailable")
  }
  let checkpoint = record.artifact
  let authority = "sha256:" + "a".repeat(64)
  let holding = @publication.effect_computation_record_holding_cid(
    run.definition,
    authority,
  ).unwrap()
  let locator : @host.ClientEffectCaptureLocator = {
    holding_cid: holding,
    ciphertext_cid: "sha256:" + "bc".repeat(32),
    byte_count: 513L,
  }
  let key = @host.client_effect_checkpoint_capture_point(
    checkpoint.checkpoint.run_id().unwrap(),
    checkpoint.checkpoint_cid,
  )
  // Authored from the Node wire layout, independently of the encoder.
  let expected_wire = locator.encode().unwrap()[0:32].to_owned() +
    Bytes::make(32, b'\xbc') +
    b"\x01\x02\x00\x00\x00\x00\x00\x00"
  assert_eq(locator.encode().unwrap(), expected_wire)
  assert_eq("sha256:" + @sha.hex_bytes(expected_wire[0:32].to_owned()), holding)
  let wrong_key = @host.client_effect_checkpoint_capture_point(
    checkpoint.checkpoint.run_id().unwrap(),
    "sha256:" + "f".repeat(64),
  )
  assert_eq(
    database
    .insert(wrong_key.namespace_name, wrong_key.key, expected_wire)
    .unwrap(),
    0L,
  )
  assert_eq(
    database
    .compare_exchange(
      wrong_key.namespace_name,
      wrong_key.key,
      0L,
      expected_wire,
    )
    .unwrap(),
    1L,
  )
  let reader = epoch_test_database(name)
  defer reader.close_checked().unwrap()
  let reopened = open_native_client_run_journal(reader, 8).unwrap()
  let calls : Array[String] = []
  let reads = journal_test_read_access(reader, calls)
  let observe = fn(expected_holding) {
    (reads.transaction)(JournalReadBegin).unwrap()
    defer (reads.transaction)(JournalRollback).unwrap()
    reopened.read_registered_effect_capture_locator(
      checkpoint, expected_holding, reads,
    )
  }
  assert_true(observe(holding) is Err(MissingEffectMaterialOriginal))
  assert_eq(
    database.insert(key.namespace_name, key.key, expected_wire).unwrap(),
    0L,
  )
  assert_true(observe(holding) is Err(MissingEffectMaterialOriginal))
  assert_eq(
    database
    .compare_exchange(key.namespace_name, key.key, 0L, expected_wire)
    .unwrap(),
    1L,
  )
  calls.clear()
  guard observe(holding) is Ok(restored) else {
    fail("the exact revision-1 locator was not read")
  }
  assert_eq(restored.holding_cid, locator.holding_cid)
  assert_eq(restored.ciphertext_cid, locator.ciphertext_cid)
  assert_eq(restored.byte_count, locator.byte_count)
  assert_eq(calls, [
    "read begin",
    "read-bounded:" + key.namespace_name + ":" + key.key,
    "rollback",
  ])
  assert_true(
    reopened.read_registered_effect_capture_locator(
      checkpoint,
      holding,
      journal_test_read_access(database, []),
    )
    is Err(Physical(@sqlite.Collision)),
  )
  assert_true(observe(authority) is Err(ChangedEffectMaterialOriginal))
  assert_eq(
    database
    .compare_exchange(key.namespace_name, key.key, 1L, expected_wire)
    .unwrap(),
    2L,
  )
  assert_true(observe(holding) is Err(ChangedEffectMaterialOriginal))
  assert_eq(database.read(key.namespace_name, key.key).unwrap().revision, 2L)
}
