///|
test "Native seal resumes a pending parent sync without relinking the final name" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let writer = root.create_writer("seal-sync-stage", 3L).unwrap()
  writer.append(b"abc").unwrap()
  test_fail_root_sync(root, 1)
  assert_true(writer.seal("seal-sync-final") is Err(Seal(_)))
  assert_false(writer.is_sealed())
  assert_true(writer.cleanup_pending())
  assert_true(root.inspect_generation("seal-sync-stage").unwrap() is None)
  let generation = root.inspect_generation("seal-sync-final").unwrap().unwrap()
  assert_true(writer.seal("seal-sync-other") is Err(WriterClosed))
  assert_eq(writer.seal("seal-sync-final").unwrap(), generation)
  assert_eq(writer.seal("seal-sync-final").unwrap(), generation)
  writer.cancel().unwrap()
  root.close().unwrap()
}

///|
test "Native seal stops before close and link when staging sync fails" {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_PRIVATE_ROOT").unwrap()
  let root = open_private_root(path).unwrap()
  let writer = root.create_writer("seal-failed-sync-stage", 3L).unwrap()
  writer.append(b"abc").unwrap()
  assert_true(test_consume_writer_descriptor(writer))
  guard writer.seal("seal-failed-sync-final") is Err(Seal(detail)) else {
    fail("seal should surface the staging sync failure")
  }
  assert_true(detail.contains("sync staging file"))
  assert_eq(writer_close_observation_ffi(writer), 0)
  assert_true(
    root.inspect_generation("seal-failed-sync-final").unwrap() is None,
  )
  guard writer.cancel() is Err(Cleanup(close_detail)) else {
    fail("cleanup should preserve the unconfirmed close")
  }
  assert_eq(writer_close_observation_ffi(writer), -1)
  guard writer.seal("seal-failed-sync-final") is Err(Seal(repeated)) else {
    fail("a repeated seal should return the original close failure")
  }
  assert_eq(repeated, close_detail)
  assert_true(
    root.inspect_generation("seal-failed-sync-stage").unwrap() is Some(_),
  )
  root.close().unwrap()
}
