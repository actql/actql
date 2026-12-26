///|
fn reviewer_proof_same_row(
  actual : @sqlite.NativeJournalValue,
  expected : @sqlite.NativeJournalValue,
) -> Unit raise {
  assert_eq(actual.revision, expected.revision)
  assert_eq(actual.body, expected.body)
}

///|
// The explicit setup authority seeds Journal rows for proof projection.
test "Reviewer proof snapshot reads the exact original journal without changing its Run" {
  let (journal, request, artifact) = checkpoint_lookup_test_journal(
    "reviewer-proof-snapshot-original",
  )
  let before = journal.database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  let original = local_reviewer_proof_snapshot(
    journal,
    request,
    artifact.checkpoint.run_definition_cid().unwrap(),
    artifact.checkpoint_cid,
  ).unwrap()
  assert_eq(original.artifact, artifact)
  assert_eq(original.state.unwrap().status, @publication.WaitingCheckpoint)
  assert_false(original.cancellation_requested)
  assert_eq(original.reported_unknown_effect_count, 0)
  reviewer_proof_same_row(
    journal.database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap(),
    before,
  )
  let repeated = local_reviewer_proof_snapshot(
    journal,
    request,
    artifact.checkpoint.run_definition_cid().unwrap(),
    artifact.checkpoint_cid,
  ).unwrap()
  assert_true(repeated == original)
  journal.database.close_checked().unwrap()
}

///|
test "Reviewer proof snapshot rejects foreign original Run Checkpoint and unknown request without repair" {
  let (journal, request, artifact) = checkpoint_lookup_test_journal(
    "reviewer-proof-snapshot-foreign",
  )
  for
    (run, checkpoint) in [
      ("sha256:" + "f".repeat(64), artifact.checkpoint_cid),
      (
        artifact.checkpoint.run_definition_cid().unwrap(),
        "sha256:" + "f".repeat(64),
      ),
    ] {
    assert_true(
      local_reviewer_proof_snapshot(journal, request, run, checkpoint)
      is Err(ForeignRun),
    )
  }
  let (other, other_request, _) = checkpoint_lookup_test_journal(
    "reviewer-proof-snapshot-other",
    scope="sha256:" + "b".repeat(64),
  )
  // The foreign Journal's authenticated row is not sought or copied here.
  assert_true(
    local_reviewer_proof_snapshot(
      journal,
      other_request,
      artifact.checkpoint.run_definition_cid().unwrap(),
      artifact.checkpoint_cid,
    )
    is Err(CustodyLost),
  )
  other.database.close_checked().unwrap()
  journal.database.close_checked().unwrap()
}

///|
test "Reviewer proof snapshot missing waiting material does not create a Checkpoint" {
  let (journal, request, artifact) = checkpoint_lookup_test_journal(
    "reviewer-proof-snapshot-missing",
    waiting=false,
  )
  let before = journal.database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_true(
    local_reviewer_proof_snapshot(
      journal,
      request,
      artifact.checkpoint.run_definition_cid().unwrap(),
      artifact.checkpoint_cid,
    )
    is Err(Checkpoint(NeedsOriginalContinuation)),
  )
  reviewer_proof_same_row(
    journal.database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap(),
    before,
  )
  assert_true(journal.retained(request).unwrap().unwrap().checkpoint is None)
  journal.database.close_checked().unwrap()
}

///|
test "Reviewer proof snapshot preserves cancellation revision and uncertain Effect facts" {
  let (journal, request, artifact) = checkpoint_lookup_test_journal(
    "reviewer-proof-snapshot-cancel",
  )
  let original = local_reviewer_proof_snapshot(
    journal,
    request,
    artifact.checkpoint.run_definition_cid().unwrap(),
    artifact.checkpoint_cid,
  ).unwrap()
  let before_cancel = journal.retained(request).unwrap().unwrap()
  journal.accept_fixture_cancellation(before_cancel)
  // Independently stage the uncertain Effect metadata on the same Run.
  // The accepted cancellation is already retained with its original receipt.
  journal
  .transaction(() => {
    let record = journal.retained(request).unwrap().unwrap()
    let checkpoint = record.checkpoint.unwrap()
    let changed : NativeClientRunRecord = {
      ..record,
      revision: record.revision + 1L,
      checkpoint: Some({
        ..checkpoint,
        unknown_effects: ["unresolved-write"],
        settlement_only: false,
      }),
    }
    guard journal.database
      .compare_exchange(
        "client_runs",
        @host.client_request_scope_cid(request),
        record.revision,
        run_record_body(changed).unwrap(),
      )
      .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
      is Ok(next) &&
      next == record.revision + 1L else {
      return Err(Checkpoint(StaleRevision))
    }
    Ok(())
  })
  .unwrap()
  let changed = local_reviewer_proof_snapshot(
    journal,
    request,
    artifact.checkpoint.run_definition_cid().unwrap(),
    artifact.checkpoint_cid,
  ).unwrap()
  assert_eq(changed.artifact, original.artifact)
  assert_eq(changed.revision, original.revision + 2L)
  assert_true(changed.cancellation_requested)
  assert_eq(changed.reported_unknown_effect_count, 1)
  assert_false(changed.settlement_only)
  assert_true(changed != original)
  journal.database.close_checked().unwrap()
}

///|
// Retain the same original Run in the existing closed-command slot.
fn retain_closed_reviewer_snapshot_original(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
) -> Unit {
  let original = journal
    .transaction(() => journal.retained(request))
    .unwrap()
    .unwrap()
  journal.operation_active = true
  journal.operation_record = Some(original)
}

///|
#cfg(target="native")
test "closed Reviewer snapshot does not consume the next actual COMMIT failure" {
  let (host, _, request, artifact) = local_checkpoint_lookup_fixture(
    "reviewer-snapshot-closed-original",
  )
  retain_closed_reviewer_snapshot_original(host.journal, request)
  client_test_fail_commit(host.database, 1)
  let snapshot = local_reviewer_proof_snapshot(
    host.journal,
    request,
    artifact.checkpoint.run_definition_cid().unwrap(),
    artifact.checkpoint_cid,
  ).unwrap()
  assert_eq(snapshot.artifact, artifact)
  assert_eq(snapshot.state.unwrap().status, @publication.WaitingCheckpoint)
  assert_true(
    host.journal.transaction(() => Ok(())) is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, false),
  )
  assert_true(host.journal.fenced)
  host.database.rollback().unwrap()
  host.journal.operation_active = false
  host.journal.invalidate_operation_record()
  host.close().unwrap()
}

///|
#cfg(target="native")
test "invalidated closed Reviewer record still requires the original transaction ACK" {
  let (host, _, request, artifact) = local_checkpoint_lookup_fixture(
    "reviewer-snapshot-invalidated-original",
  )
  retain_closed_reviewer_snapshot_original(host.journal, request)
  host.journal.invalidate_operation_record()
  client_test_fail_commit(host.database, 1)
  assert_true(
    local_reviewer_proof_snapshot(
      host.journal,
      request,
      artifact.checkpoint.run_definition_cid().unwrap(),
      artifact.checkpoint_cid,
    )
    is Err(JournalStepFailed(step, None)) &&
    journal_test_original_commit_failure(step, false),
  )
  assert_true(host.journal.fenced)
  host.database.rollback().unwrap()
  host.journal.operation_active = false
  host.journal.invalidate_operation_record()
  host.close().unwrap()
}

///|
test "closed Reviewer snapshot keeps foreign identity nested transaction and fence refusals" {
  let (journal, request, artifact) = checkpoint_lookup_test_journal(
    "reviewer-snapshot-closed-refusals",
  )
  retain_closed_reviewer_snapshot_original(journal, request)
  assert_true(
    local_reviewer_proof_snapshot(
      journal,
      request,
      "sha256:" + "f".repeat(64),
      artifact.checkpoint_cid,
    )
    is Err(ForeignRun),
  )
  journal.transaction_active = true
  assert_true(
    local_reviewer_proof_snapshot(
      journal,
      request,
      artifact.checkpoint.run_definition_cid().unwrap(),
      artifact.checkpoint_cid,
    )
    is Err(Physical(@sqlite.Busy)),
  )
  journal.transaction_active = false
  journal.fenced = true
  assert_true(
    local_reviewer_proof_snapshot(
      journal,
      request,
      artifact.checkpoint.run_definition_cid().unwrap(),
      artifact.checkpoint_cid,
    )
    is Err(Fenced),
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  journal.database.close_checked().unwrap()
}
