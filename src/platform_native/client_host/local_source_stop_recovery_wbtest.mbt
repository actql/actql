///|
test "cancellation while failed Source cleanup is pending retains the original failure and stop request" {
  let name = "source-failure-cleanup-with-cancellation"
  let (database, journal, request, _, _, _, reference) = run_observation_reuse_fixture(
    name,
  )
  defer database.close_checked().unwrap()
  journal.operation_active = false
  journal.invalidate_operation_record()
  let binding = "pending-source-output-store"
  let operations = standalone_journal_access(database)
  journal.bind_publication(request, binding, () => true, operations).unwrap()
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let observe = () => {
    journal.transaction_with_reads(
      () => {
        journal.observe_returned_run(
          start,
          reference,
          binding,
          "sha256:" + "f".repeat(64),
          65536L,
          operations.reads,
        )
      },
      reads=Some(operations.reads),
    )
  }
  assert_true(observe() is Ok(Failed))

  let acknowledged = Ref(false)
  let cleanup = @remote_output.prepare_native_remote_standard_input_failure(
    "source-read-failed",
    () => acknowledged.val,
  ).unwrap()
  let file = NativeLocalFileRun::new()
  file.failure = Some(relation_file_work_failure(Open(Unavailable, cleanup)))
  let return_work = () => {
    close_original_local_run_work(
      file,
      None,
      None,
      () => (),
      () => (),
      () => Ok(()),
      _ => Ok(()),
      (),
    )
  }
  assert_true(return_work() is Err(_))
  let other = epoch_test_database(name)
  defer other.close_checked().unwrap()
  let cancelling = open_native_client_run_journal(other, 8).unwrap()
  cancelling.accept_fixture_cancellation(
    cancelling.retained(request).unwrap().unwrap(),
  )

  // Keep the accepted cancellation as the stop request while the original
  // failure still owns its outstanding physical return.
  assert_true(return_work() is Err(_))
  guard file.failure.unwrap().issue() is Open(_, pending) else {
    fail("lost physical cleanup")
  }
  assert_true(physical_equal(pending, cleanup))
  assert_eq(
    @remote_output.native_remote_standard_input_failure_code(pending),
    "source-read-failed",
  )
  assert_true(
    @remote_output.native_remote_standard_input_failure_cleanup_pending(pending),
  )
  assert_true(
    journal.retained_submission(reference).unwrap().unwrap().run_state_original
    is None,
  )
  assert_true(
    start.require_current(journal, request, () => true)
    is Err(NeedsOriginalReconciliation),
  )

  acknowledged.val = true
  assert_true(return_work().unwrap() is None)
  assert_true(file.failure is None)
  assert_false(
    @remote_output.native_remote_standard_input_failure_cleanup_pending(cleanup),
  )
  assert_true(observe() is Ok(Cancelled))
  journal
  .transaction_with_reads(
    () => {
      let (_, run) = journal
        .saved_run_state_locked(
          reference,
          request,
          reads=Some(operations.reads),
        )
        .unwrap()
      journal.confirmed_save_cancellation(run, "namespace-a", operations.reads)
    },
    reads=Some(operations.reads),
  )
  .unwrap()
  |> ignore
  assert_true(return_work().unwrap() is None)
  assert_true(observe() is Ok(Cancelled))
}
