///|
#cfg(target="native")
test "Model evidence recovery returns the original directory after its cursor closes" {
  let (store, authority, library, path) = native_payload_fixture(
    "model-recovery-directory-return", 65536L,
  ).unwrap()
  let borrowed : Ref[
    (@filesystem.Root, @filesystem.Root, @filesystem.NativeFileNameCursor)?,
  ] = Ref(None)
  let refusal : Result[Unit?, NativePublicationStoreIssue] = store.with_model_evidence_pending(
    create=true,
    (files, pending) => {
      borrowed.val = Some(
        (files, pending, pending.open_file_name_cursor().unwrap()),
      )
      Err(StateCollision)
    },
  )
  assert_true(
    refusal
    is Err(OperationCleanup(Some(StateCollision), Filesystem(Cleanup(_)))),
  )
  guard borrowed.val is Some((files, pending, cursor)) else {
    fail("The recovery did not acquire its physical directory cursor")
  }
  let directory = files.inspect_directory("pending").unwrap().unwrap()

  assert_true(store.close() is Err(Filesystem(Cleanup(_))))
  guard store.pending_payload_verification is Some(Child(original, Some(_))) else {
    fail("The Store released the unreturned recovery directory")
  }
  assert_true(physical_equal(files, original))
  assert_eq(files.inspect_directory("pending").unwrap(), Some(directory))
  let attempted = Ref(false)
  assert_true(
    store.with_model_evidence_pending(create=false, (_, _) => {
      attempted.val = true
      Ok(())
    })
    is Err(CleanupPending),
  )
  assert_false(attempted.val)

  assert_true(cursor.next().unwrap() is None)
  cursor.close().unwrap()
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())
  assert_true(store.pending_payload_verification is None)
  assert_true(pending.open_file_name_cursor() is Err(_))
  assert_true(files.inspect_directory("pending") is Err(_))

  let reopened = open_store(library, path, authority, 65536L, 8L, 65536L).unwrap()
  assert_eq(
    reopened
    .with_model_evidence_pending(create=false, (files, _) => {
      files.inspect_directory("pending").map_err(issue => Filesystem(issue))
    })
    .unwrap(),
    Some(Some(directory)),
  )
  assert_true(reopened.close().unwrap())
}
