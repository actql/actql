///|
#cfg(target="native")
test "export submitted Native receipt Checkpoint signing reference" {
  let (database, _, authority, issued) = submitted_test_setup(
    "approval-history-reference",
  )
  defer database.close_checked().unwrap()
  defer authority.crypto.close_checked().unwrap()
  let reference = prepare_native_client_submission_reference(
    issued.epoch,
    "checkpoint-request",
  ).unwrap()
  let (_, _, request, _, definition) = submitted_run_test_input(
    reference, "checkpoint-run",
  )
  let checkpoint = receipt_test_checkpoint(
    definition,
    original_request=Some(request),
  )
  println("ACTQL_CLIENT_CHECKPOINT " + checkpoint.wire)
}

///|
#cfg(target="native")
test "Effect approval reuses acknowledged history across Read entry and inside the original Write" {
  for preceding in [0, 8] {
    let name = "approval-history-" + preceding.to_string()
    let (path, remove) = prepare_test_pinned_journal_path(name)
    defer remove()
    let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
    defer database.close_checked().unwrap()
    initialize_test_pinned_journal_catalog(database)
    let crypto = epoch_test_crypto()
    defer crypto.close_checked().unwrap()
    initialize_native_client_epoch_authority(database, crypto).unwrap()
    let authority = open_native_client_epoch_authority(database, crypto, 100.0).unwrap()
    let scope = "sha256:" + "a".repeat(64)
    let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
    let reference = prepare_native_client_submission_reference(
      epoch, "checkpoint-request",
    ).unwrap()
    let calls : Array[String] = []
    let operations = journal_test_operation_access(database, calls)
    let (_, journal, dispatch, _, _, _, _) = receipt_test_dispatch(
      name,
      original_database=Some(database),
      response_prefix=preceding,
      operations=Some(operations),
      submitted=Some((authority, reference)),
    )
    journal
    .record_effect_row_response_with_operations(
      dispatch,
      response_test_value(),
      4096,
      operations,
    )
    .unwrap()
    let acknowledged_version = dispatch.ledger_tip.val.unwrap().version
    let history : NativeEffectApprovalHistory = {
      journal,
      slot: dispatch.ledger_tip,
      locator: Some(dispatch.dispatching.logical_item_locator_cid),
    }
    fn response_reads() -> Int32 {
      calls
      .iter()
      .filter(call => {
        call.has_prefix("read-bounded:client_effect_response_meta:")
      })
      .count()
    }
    fn reenter(
      history : NativeEffectApprovalHistory?,
      current : () -> Bool,
    ) -> Result[
      NativeClientOriginalCheckpointMetadata?,
      NativeClientOriginalCheckpointLookupIssue,
    ] {
      authority.begin_operation(false)
      journal.operation_active = true
      defer {
        authority.end_operation()
        journal.operation_active = false
        journal.invalidate_operation_record()
      }
      journal.lookup_checkpoint_metadata(
        authority,
        reference,
        scope,
        dispatch.request,
        1003.0,
        current,
        operations,
        approval_history=history,
      )
    }
    calls.clear()
    let expected = reenter(None, () => true).unwrap().unwrap()
    let cold_reads = response_reads()
    assert_eq(cold_reads, preceding + 1)
    assert_eq(
      operations.reads.effect_version().unwrap(),
      Some(acknowledged_version),
    )
    calls.clear()
    let reentered = reenter(Some(history), () => true).unwrap().unwrap()
    assert_eq(reentered.revision, expected.revision)
    assert_eq(reentered.checkpoint_cid, expected.checkpoint_cid)
    assert_false(reentered.cancellation_requested)
    let reentry_reads = response_reads()
    assert_eq(reentry_reads, 0)
    assert_true(
      reenter(Some(history), () => false) is Err(Journal(AuthorizationDenied)),
    )

    fn within_write() -> Result[
      NativeClientOriginalCheckpointMetadata,
      NativeClientRunJournalIssue,
    ] {
      journal.with_effect_ledger_write(
        dispatch.ledger_tip,
        dispatch.dispatching.logical_item_locator_cid,
        operations,
        write => {
          let look = current => {
            journal.lookup_owned_effect_checkpoint_metadata(
              DispatchCheckpoint(dispatch),
              reference,
              dispatch.request,
              scope,
              operations.reads,
              current,
            )
          }
          guard look(() => true) is Ok(Some(before)) else {
            return Err(CustodyLost)
          }
          let loaded = match
            journal.require_effect_dispatch_locked(
              dispatch,
              reads=Some(operations.reads),
              ledger_write=Some(write),
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard look(() => false) is Err(Journal(AuthorizationDenied)) &&
            look(() => true) is Ok(Some(after)) &&
            after.revision == before.revision &&
            after.revision == loaded.revision &&
            after.cancellation_requested == before.cancellation_requested else {
            return Err(CustodyLost)
          }
          Ok(after)
        },
      )
    }
    calls.clear()
    let in_write = within_write().unwrap()
    assert_eq(in_write.revision, expected.revision)
    assert_false(in_write.cancellation_requested)
    assert_eq(response_reads(), 0)
    println(
      "Approval history with \{preceding + 1} responses: cold=\{cold_reads} reentry=\{reentry_reads} owned=\{response_reads()}",
    )

    let sibling = @local_journal.open_host_journal(path, false, 65536L).unwrap()
    defer sibling.close_checked().unwrap()
    let cancelling = open_native_client_run_journal(sibling, 8).unwrap()
    let before_cancel = cancelling.retained(dispatch.request).unwrap().unwrap()
    cancelling.accept_fixture_cancellation(before_cancel)
    assert_true(
      operations.reads.effect_version().unwrap() != Some(acknowledged_version),
    )
    calls.clear()
    let cancelled = reenter(Some(history), () => true).unwrap().unwrap()
    assert_eq(cancelled.checkpoint_cid, expected.checkpoint_cid)
    assert_true(
      cancelled.revision > expected.revision && cancelled.cancellation_requested,
    )
    assert_eq(response_reads(), preceding + 1)
    calls.clear()
    let refreshed = within_write().unwrap()
    assert_true(refreshed.cancellation_requested)
    assert_eq(refreshed.revision, cancelled.revision)
    assert_true(response_reads() >= preceding + 1)

    if preceding > 0 {
      // Change a non-head response on the other connection without changing
      // the Run row or its witness. The SQLite version is the only changed
      // input to the warm prefix check.
      let refreshed_version = dispatch.ledger_tip.val.unwrap().version
      let run_key = @host.client_request_scope_cid(dispatch.request)
      let run = database.read("client_runs", run_key).unwrap()
      let witness = database.read("client_effect_custody", run_key).unwrap()
      let earlier = before_cancel.checkpoint.unwrap().effect_ledger
        .iter()
        .find_first(entry => {
          entry.state is @effect.Dispatching &&
          entry.cid != dispatch.dispatching.cid
        })
        .unwrap()
      let saved = sibling
        .read("client_effect_response_meta", earlier.cid)
        .unwrap()
      sibling
      .begin_immediate()
      .unwrap_or_else(() => abort("old response transaction"))
      sibling
      .remove_exact(
        "client_effect_response_meta",
        earlier.cid,
        saved.revision,
        saved.body,
      )
      .unwrap()
      sibling.commit().unwrap_or_else(() => abort("old response commit"))
      let unchanged_run = database.read("client_runs", run_key).unwrap()
      let unchanged_witness = database
        .read("client_effect_custody", run_key)
        .unwrap()
      assert_eq(
        (unchanged_run.revision, unchanged_run.body),
        (run.revision, run.body),
      )
      assert_eq(
        (unchanged_witness.revision, unchanged_witness.body),
        (witness.revision, witness.body),
      )
      assert_true(
        operations.reads.effect_version().unwrap() != Some(refreshed_version),
      )
      calls.clear()
      assert_true(
        reenter(Some(history), () => true)
        is Err(UnresolvedHistory | Journal(CustodyLost)),
      )
      assert_true(response_reads() > 0)
      calls.clear()
      assert_true(
        journal.with_effect_ledger_write(
          dispatch.ledger_tip,
          dispatch.dispatching.logical_item_locator_cid,
          operations,
          _ => {
            match
              journal.lookup_owned_effect_checkpoint_metadata(
                DispatchCheckpoint(dispatch),
                reference,
                dispatch.request,
                scope,
                operations.reads,
                () => true,
              ) {
              Err(Journal(CustodyLost)) => Err(CustodyLost)
              _ => Ok(())
            }
          },
        )
        is Err(CustodyLost),
      )
      assert_true(response_reads() > 0)
    }
  }
}
