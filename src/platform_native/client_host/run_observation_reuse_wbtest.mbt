///|
// Original request/Run codecs and the actual journal transaction, without
// executing work, publishing a Result or issuing read permission.
fn run_observation_reuse_fixture(
  name : String,
) -> (
  @sqlite.Database,
  NativeClientRunJournal,
  @host.ClientRequestIdentity,
  @host.PreparedClientProgram,
  @host.ClientCompiledRun,
  NativeClientRunRecord,
  NativeClientSubmissionReference,
) raise {
  let (database, journal, authority, reference) = submitted_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, initial_compiled, definition) = submitted_run_test_input(
    reference, name,
  )
  // The later Policy CAS uses the actual captured source-free Result policy,
  // not a missing-dependency placeholder or an inferred permission.
  let compiled = @host.with_client_source_free_result_policy(
    initial_compiled,
    selected_policy_fixture_cid,
    @host.client_local_product_assets().result_policy,
    65536,
    8192,
    64,
  ).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("expected actual checked computation")
  }
  journal.operation_active = true
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1001.0,
  )
  .unwrap()
  |> ignore
  guard journal.operation_run_identity is Some((_, _, _, Some(issued))) else {
    fail("missing first-admission metadata")
  }
  let original = journal.retained(request).unwrap().unwrap()
  assert_true(physical_equal(original.observation_original.unwrap(), issued))
  (database, journal, request, prepared, compiled, original, reference)
}

///|
test "returned Source uses the recorded cancellation after the original start" {
  verify_original_cancelled_return(false)
}

///|
test "Values finalization keeps the original failure through cancellation and physical return" {
  verify_original_cancelled_return(true)
}

///|
fn verify_original_cancelled_return(fail_values : Bool) -> Unit raise {
  let name = if fail_values {
    "values-cancel-during-return"
  } else {
    "placed-returned-source-cancellation"
  }
  let (database, journal, request, prepared, compiled, _, reference) = run_observation_reuse_fixture(
    name,
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  let binding = "original-placed-output-store"
  let operations = standalone_journal_access(database)
  journal.bind_publication(request, binding, () => true, operations).unwrap()
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let observe = current_binding => {
    journal.transaction_with_reads(
      () => {
        journal.observe_returned_run(
          start,
          reference,
          current_binding,
          "sha256:" + "f".repeat(64),
          65536L,
          operations.reads,
        )
      },
      reads=Some(operations.reads),
    )
  }
  assert_true(observe(binding) is Ok(Failed))
  assert_true(observe("foreign-store") is Err(CustodyLost))
  let other = epoch_test_database(name)
  let cancelling = open_native_client_run_journal(other, 8).unwrap()
  let cancel = () => {
    cancelling.accept_fixture_cancellation(
      cancelling.retained(request).unwrap().unwrap(),
    )
  }
  let returned = Ref(false)
  let save_stop = () => {
    journal
    .transaction_with_reads(
      () => {
        let (submitted, run) = journal
          .saved_run_state_locked(
            reference,
            request,
            reads=Some(operations.reads),
          )
          .unwrap()
        journal
        .confirmed_save_cancellation(run, "namespace-a", operations.reads)
        .unwrap()
        guard @host.prepare_client_save_cancellation_observation(
            {
              cancellation_requested: run.cancellation_requested(),
              model_fence_required: false,
              model_fenced: false,
              unresolved_model_calls: false,
              unresolved_effects: false,
              reconciliation_required: false,
              publication_committed: false,
              physical_stop_confirmed: returned.val,
              cleanup_confirmed: returned.val,
              revision_unchanged: true,
            },
            run.definition,
            "2026-12-20T09:00:00.000Z",
            @host.client_compiled_run_result_names(compiled),
          ).unwrap()
          is Some(wire) else {
          return Ok(None)
        }
        journal
        .retain_run_state_locked(
          submitted,
          run,
          wire,
          None,
          () => true,
          operations~,
          control=run.work_control(returned.val),
          returned_source_credentials=[],
        )
        .map(state => Some(state))
      },
      reads=Some(operations.reads),
    )
    .unwrap()
  }
  if fail_values {
    let assets = @host.client_local_product_assets()
    let installed = native_values_work_test_installed_contracts()
    let requirements = @local.prepare_source_free_local_requirements(
      prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
    let setup = @local.open_source_free_local_retained_host_on_ledger(
      prepared,
      ledger,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      requirements=Some(requirements),
    ).unwrap()
    // Exhaust real finalization after one slice. Hold its original cleanup
    // across the second connection's accepted cancellation.
    let ready = Ref(false)
    let original = @local.execute_source_free_local_tasks_guarded(
      setup,
      1,
      1,
      () => start.require_current(journal, request, () => true) is Ok(_),
      cleanup_ready=Some(() => ready.val),
    ).unwrap_err()
    let failure = local_values_work_failure(
      Execution(@local.local_values_execution_failure_issue(original)),
      cleanup=() => {
        @local.retry_local_values_execution_failure_cleanup(original)
      },
      task=@local.local_values_execution_failure_task(original),
    )
    let file = NativeLocalFileRun::new()
    let close = () => {
      close_original_local_run_work(
        file,
        None,
        Some(failure),
        () => (),
        () => (),
        () => Ok(()),
        _ => {
          returned.val = true
          Ok(())
        },
        (),
      )
    }
    assert_true(failure.issue is Execution(FinalizationLimit))
    assert_true(close() is Err(_))
    let pending = @resources.ledger_usage(ledger)
    assert_eq(pending.attempts, 1)
    assert_true(@resources.ledger_usage_has_pending_resources(pending))
    cancel()
    assert_true(close() is Err(_))
    assert_false(returned.val)
    assert_true(save_stop() is None)
    assert_true(@local.local_values_execution_failure_cleanup_pending(original))
    assert_eq(@resources.ledger_usage(ledger), pending)
    assert_true(
      journal.retained_submission(reference).unwrap().unwrap().run_state_original
      is None,
    )
    ready.val = true
    assert_true(close().unwrap() is None)
    assert_true(returned.val)
    assert_false(
      @local.local_values_execution_failure_cleanup_pending(original),
    )
    assert_true(failure.issue is Execution(FinalizationLimit))
    let released = @resources.ledger_usage(ledger)
    assert_eq(released.attempts, pending.attempts)
    assert_false(@resources.ledger_usage_has_pending_resources(released))
  } else {
    cancel()
    returned.val = true
  }
  assert_true(observe(binding) is Ok(Cancelled))
  assert_true(
    start.require_current(journal, request, () => true)
    is Err(NeedsOriginalReconciliation),
  )
  assert_true(
    journal.retained_submission(reference).unwrap().unwrap().run_state_original
    is None,
  )
  let saved = save_stop().unwrap()
  assert_true(saved.cancellation_requested())
  assert_false(saved.has_published_manifest())
  assert_true(
    saved.owner_observation()
    is Some({ status: Cancelled, physical_stop_confirmed: true, .. }),
  )
  assert_true(saved.is_unpublished_terminal())
  assert_true(observe(binding) is Ok(AlreadyTerminal))
  let other_reads = standalone_journal_access(other).reads
  let (submitted, run) = cancelling
    .transaction_with_reads(
      () => {
        cancelling.saved_run_state_locked(
          reference,
          request,
          reads=Some(other_reads),
        )
      },
      reads=Some(other_reads),
    )
    .unwrap()
  let restored = restore_native_saved_run_state(submitted, run, other_reads).unwrap().0.unwrap()
  assert_eq(restored.wire(), saved.wire())
  assert_false(journal.claim_physical_start(request, true).unwrap())
  other.close_checked().unwrap()
  database.close_checked().unwrap()
}

///|
test "Source failure waits for the same physical close before retrying its terminal write" {
  let name = "returned-source-terminal-write-refusal"
  let (database, journal, request, _, compiled, _, reference) = run_observation_reuse_fixture(
    name,
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  let binding = "returned-source-output-store"
  let operations = standalone_journal_access(database)
  journal.bind_publication(request, binding, () => true, operations).unwrap()
  let start = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  let reads = Some(operations.reads)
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
      reads~,
    )
  }
  let retain = (operation : NativeClientJournalOperationAccess) => {
    journal.transaction_with_reads(
      () => {
        let (submitted, run) = journal
          .saved_run_state_locked(reference, request, reads~)
          .unwrap()
        let wire = @publication.issue_effect_free_unpublished_run_state_wire(
          name,
          "2026-12-20T09:00:00.000Z",
          @host.client_compiled_run_result_names(compiled),
          true,
          false,
          65536,
          8192,
          64,
          observed_terminal_outcome=Some(Failed),
        ).unwrap()
        journal.retain_run_state_locked(
          submitted,
          run,
          wire,
          None,
          () => true,
          operations=operation,
          control=run.work_control(true),
          returned_source_credentials=[],
        )
      },
      reads~,
    )
  }
  let file = NativeLocalFileRun::new()
  let stop_confirmed = Ref(false)
  let close_attempts = Ref(0)
  let original = @remote_output.prepare_native_remote_standard_input_failure(
    "source-read-failed",
    () => {
      close_attempts.val += 1
      stop_confirmed.val
    },
  ).unwrap()
  file.failure = Some(relation_file_work_failure(Open(Unavailable, original)))
  let returned = Ref(false)
  let finish = (operation : NativeClientJournalOperationAccess) => {
    if close_original_local_run_work(
        file,
        None,
        None,
        () => (),
        () => (),
        () => Ok(()),
        _ => {
          returned.val = true
          Ok(())
        },
        (),
      )
      is Err(_) {
      Ok(None)
    } else {
      retain(operation).map(saved => Some(saved))
    }
  }
  for pending_attempt in 1..<=2 {
    assert_true(finish(operations) is Ok(None))
    assert_eq(close_attempts.val, pending_attempt)
    assert_false(returned.val)
    guard file.failure.unwrap().issue() is Open(_, pending) else {
      fail("lost physical cleanup")
    }
    assert_true(physical_equal(pending, original))
    assert_true(
      @remote_output.native_remote_standard_input_failure_cleanup_pending(
        original,
      ),
    )
    assert_true(
      journal.retained_submission(reference).unwrap().unwrap().run_state_original
      is None,
    )
    assert_eq(
      journal.retained(request).unwrap().unwrap().revision,
      start.observed_revision,
    )
  }
  stop_confirmed.val = true
  assert_true(
    finish({
      ..operations,
      compare_exchange: (_, _, _, _) => Err(@sqlite.Collision),
    })
    is Err(Physical(@sqlite.Collision)),
  )
  assert_true(
    journal.retained_submission(reference).unwrap().unwrap().run_state_original
    is None,
  )
  assert_true(returned.val)
  assert_true(file.failure is None)
  assert_false(
    @remote_output.native_remote_standard_input_failure_cleanup_pending(
      original,
    ),
  )
  assert_eq(close_attempts.val, 3)
  assert_true(observe() is Ok(Failed))
  let saved = finish(operations).unwrap().unwrap()
  assert_eq(close_attempts.val, 3)
  assert_true(saved.is_unpublished_terminal())
  assert_true(
    saved.owner_observation()
    is Some({ status: Failed, physical_stop_confirmed: true, .. }),
  )
  assert_eq(saved.control_revision(), start.observed_revision + 1L)
  assert_true(observe() is Ok(AlreadyTerminal))
  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold_journal = open_native_client_run_journal(reopened, 8).unwrap()
  let cold_reads = standalone_journal_access(reopened).reads
  let (stored_reference, stored_run) = cold_journal
    .transaction_with_reads(
      () => {
        cold_journal.saved_run_state_locked(
          reference,
          request,
          reads=Some(cold_reads),
        )
      },
      reads=Some(cold_reads),
    )
    .unwrap()
  let cold = restore_native_saved_run_state(
    stored_reference, stored_run, cold_reads,
  ).unwrap().0.unwrap()
  assert_eq(cold.wire(), saved.wire())
  assert_eq(cold.control_revision(), saved.control_revision())
  assert_false(cold_journal.claim_physical_start(request, true).unwrap())
  database.close_checked().unwrap()
}

///|
test "unchanged Run compiler metadata is admitted once across unrelated row revisions" {
  let (database, journal, request, prepared, compiled, first, _) = run_observation_reuse_fixture(
    "observation-unrelated-cas",
  )
  let original = first.observation_original.unwrap()
  let plan = original.observation.plan().unwrap()
  let (updated, observed) = journal
    .transaction(() => {
      let updated = journal
        .save({
          ..first,
          publication_binding: Some("sha256:" + "b".repeat(64)),
        })
        .unwrap()
      Ok((updated, journal.retained(request).unwrap().unwrap()))
    })
    .unwrap()
  assert_false(physical_equal(updated, observed))
  assert_eq(observed.publication_binding, updated.publication_binding)
  assert_eq(observed.revision, first.revision + 1L)
  assert_true(physical_equal(observed.observation_original.unwrap(), original))
  let policies = run_policy_originals_wire(prepared, compiled~).unwrap()
  let next = journal
    .transaction(() => {
      journal
      .save({ ..observed, publication_policy_originals: Some(policies), })
      .unwrap()
      |> ignore
      journal.retained(request)
    })
    .unwrap()
    .unwrap()
  assert_eq(next.publication_policy_originals, Some(policies))
  assert_true(physical_equal(next.observation_original.unwrap(), original))
  assert_true(
    physical_equal(
      next.observation_original.unwrap().observation.plan().unwrap(),
      plan,
    ),
  )
  assert_eq(next.run_observation_originals, first.run_observation_originals)
  journal.operation_active = false
  journal.invalidate_operation_record()
  guard journal.lookup(request, true).unwrap() is Retained(fresh) else {
    fail("missing committed original")
  }
  assert_false(physical_equal(fresh.observation_original.unwrap(), original))
  assert_eq(
    fresh.observation_original.unwrap().observation.plan().unwrap().view,
    plan.view,
  )
  database.close_checked().unwrap()
}

///|
test "changed compiler metadata and failed transaction cannot revive retained Run originals" {
  let (database, journal, request, _, _, first, _) = run_observation_reuse_fixture(
    "observation-changed-cas",
  )
  let original = first.observation_original.unwrap()
  assert_false(
    original.matches(original.wire, first.definition, Some("foreign-program")),
  )
  let changed = original.wire.replace(old="\"plan\"", new="\"foreign_plan\"")
  assert_false(
    original.matches(changed, first.definition, original.program_cid),
  )
  let invalidated = Ref(false)
  let result : Result[Unit, NativeClientRunJournalIssue] = journal.transaction(() => {
    let emitted = journal
      .save({ ..first, run_observation_originals: Some(changed), })
      .unwrap()
    invalidated.val = emitted.observation_original is None
    match journal.retained(request) {
      Err(CustodyLost) => Err(CustodyLost)
      _ => Ok(())
    }
  })
  assert_true(invalidated.val)
  assert_true(result is Err(CustodyLost))
  assert_true(journal.operation_run_identity is None)
  assert_true(journal.admitted_record is None)
  let restored = journal.retained(request).unwrap().unwrap()
  assert_eq(restored.revision, first.revision)
  assert_eq(restored.run_observation_originals, first.run_observation_originals)
  assert_false(physical_equal(restored.observation_original.unwrap(), original))
  journal.operation_active = false
  journal.invalidate_operation_record()
  database.close_checked().unwrap()
}
