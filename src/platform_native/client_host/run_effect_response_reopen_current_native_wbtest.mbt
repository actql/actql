///|
#cfg(target="native")
test "cancelled Effect response reopens only after its Write commits and disclosure is current" {
  for reply_lost in [false, true] {
    let name = "cancelled-effect-response-reopen-" + reply_lost.to_string()
    let (database, journal, request, locator, dispatch) = response_test_dispatch(
      name,
    )
    guard journal.lookup(request, true) is Ok(Retained(before_cancel)) else {
      fail("The original Effect Run is missing")
    }
    journal.accept_fixture_cancellation(before_cancel)
    let unknown = journal
      .record_effect_row_unknown_with_operations(
        dispatch,
        standalone_journal_access(database),
      )
      .unwrap()
    guard journal.lookup(request, true) is Ok(Retained(before_write)) else {
      fail("The cancelled Run is missing")
    }
    let response = response_test_value()
    if reply_lost {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    assert_true(
      journal.record_effect_row_response(dispatch, response, 4096)
      is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, reply_lost),
    )
    if !reply_lost {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()

    let reopened = epoch_test_database(name)
    let cold = open_native_client_run_journal(reopened, 8).unwrap()
    assert_true(
      cold.restore_effect_row_observation(request, locator, () => false)
      is Err(AuthorizationDenied),
    )
    let original = cold
      .restore_effect_row_observation(request, locator, () => true)
      .unwrap()
      .unwrap()
    assert_eq(original.dispatching.cid, dispatch.dispatching.cid)
    assert_eq(original.dispatching.attempt_sequence, 1L)

    let current_reads = Ref(0)
    assert_true(
      cold.effect_row_response(
        original,
        () => {
          current_reads.val += 1
          current_reads.val == 1
        },
        4096,
      )
      is Err(AuthorizationDenied),
    )
    assert_eq(current_reads.val, 2)
    let observed = cold.effect_row_response(original, () => true, 4096).unwrap()
    if reply_lost {
      let confirmed = observed.unwrap()
      assert_eq(confirmed.body, response.body)
      assert_eq(confirmed.status_code, response.status_code)
      assert_eq(confirmed.credential_use_cid, response.credential_use_cid)
    } else {
      assert_true(observed is None)
    }
    assert_false(cold.claim_physical_start(request, true).unwrap())
    guard cold.lookup(request, true) is Ok(Retained(after)) &&
      after.checkpoint is Some(checkpoint) else {
      fail("Confirmation lost the original cancelled Run")
    }
    assert_true(after.cancellation_requested())
    let save_delta = if reply_lost { 1L } else { 0L }
    assert_eq(after.revision, before_write.revision + save_delta)
    let head = effect_ledger_head(
      checkpoint.effect_ledger,
      @effect.logical_item_locator_cid(locator),
    ).unwrap()
    assert_eq(head.cid, unknown.cid)
    reopened.close_checked().unwrap()
  }
}
