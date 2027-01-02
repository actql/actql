///|
async test "prepublication output keeps its original Run and hold until return is retried" {
  let text = "SELECT 7 AS n"
  let (journal, intent, reference, submitted) = prepare_s7_memory_submission(
    text,
    None,
  )
  let plan = plan(
    @input.local_submitted_preparation_input(submitted),
    "original-policy-run",
    original=Some((submitted, reference)),
  )
  s7_memory_stage_run(journal, reference, intent, plan)
  let port = @memory_test.funded_memory_port()
  let key = @host.client_request_scope_cid(plan.request)
  let run_target : @host.ClientJournalPhysicalKey = {
    namespace_name: "client_runs",
    key,
  }
  let current = account(Allow)
  let grant = permit(plan.input, current)
  let authorized = () => {
    @authorization.dispatch_authorization_matches(
      grant,
      current,
      tuple(),
      Activation,
      @host.prepared_client_identity(plan.prepared).program_definition_cid,
      context_cid(),
    )
  }
  for physical_start_claimed in [false, true] {
    assert_true(
      @memory_test.memory_step_disposition(journal, port, BeginImmediate)
      is TransactionAcknowledged,
    )
    let row = s7_memory_point(journal, "client_runs", key).unwrap().unwrap()
    let (record, policy, observation) = @host.decode_client_run_journal_row_with_observation_originals(
      row.body,
    ).unwrap()
    if physical_start_claimed {
      assert_true(
        @host.prepare_client_run_physical_start(
          plan.request,
          record.request,
          plan.definition,
          @publication.publication_contract_identity(plan.definition),
          record.dispatch_reserved,
          !record.physical_start_claimed,
          authorized(),
        )
        is Ok(true),
      )
    } else {
      assert_true(
        @host.prepare_client_run_start(
          plan.request,
          record.request,
          plan.definition,
          @publication.publication_contract_identity(plan.definition),
          record.dispatch_reserved,
          authorized(),
        )
        is Ok(ReserveDispatch),
      )
    }
    let source_progress = if physical_start_claimed {
      Some(
        record
        .initial_source_progress(
          None,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
          (_, _, _) => true,
        )
        .unwrap(),
      )
    } else {
      None
    }
    let body = @host.client_run_journal_row_body(
      {
        ..record,
        dispatch_reserved: true,
        physical_start_claimed,
        source_progress,
      },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap()
    assert_eq(
      (port.compare_exchange)(journal, run_target, row.revision, body).unwrap(),
      row.revision + 1L,
    )
    assert_true(
      @memory_test.memory_step_disposition(journal, port, Commit)
      is TransactionAcknowledged,
    )
  }
  let journal_counts = @memory_test.memory_write_counts(journal)
  let ledger = source_free_root()
  let host = source_free_shared_host(plan, ledger).unwrap()
  let run = fixture_dag(host)
  let graph = @strategy.captured_dag_graph(run)
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  let occurrence = @strategy.graph_result_occurrence(graph, 0).unwrap()
  let held_output : Ref[@strategy.CapturedAnyResultBorrow?] = Ref(None)
  let original_output = Ref(false)
  let can_return = Ref(false)
  let returns = Ref(0)
  let scope = @local.open_source_free_local_tasks_guarded(
    host.setup,
    32,
    10000,
    () => true,
    cleanup_ready=Some(() => {
      guard held_output.val is Some(borrow) else { return true }
      returns.val += 1
      can_return.val && @strategy.release_captured_any_result_borrow(borrow)
    }),
  ).unwrap()
  let selected = []
  let stopped = @local.drive_scheduled_local_tasks(
    scope,
    index => {
      selected.push(index)
      @strategy.authorize_captured_task_activation(
        run,
        index,
        @strategy.task_activation_covered(),
      ).map_err(_ => ())
    },
    () => 0.0,
    () => true,
    after_commit=Some(index => {
      if index != result_task {
        return true
      }
      match
        @strategy.borrow_captured_any_result_output(run, index, occurrence, 1) {
        Ok(original) => {
          original_output.val = @strategy.captured_any_result_borrow_matches_run(
            original, run,
          )
          held_output.val = Some(original)
        }
        Err(_) => ()
      }
      @strategy.stop_captured_dag(run)
      false
    }),
  )
  guard stopped is Err((failure, cause)) else {
    fail("the original Run reached publication")
  }
  guard held_output.val is Some(borrow) else {
    fail("the stopped work must retain its completed output before publication")
  }
  assert_true(cause is None)
  assert_true(@local.local_values_execution_failure_issue(failure) is Fenced)
  assert_true(@strategy.captured_task_completed(run, result_task))
  let held = @resources.ledger_usage(ledger)
  assert_eq(held.attempts, 1)
  assert_true(held.holdings > 0 && held.held_bytes > 0L)
  assert_true(original_output.val)
  assert_false(@strategy.captured_any_result_borrow_available(borrow))
  assert_true(@local.local_values_execution_failure_cleanup_pending(failure))
  assert_eq(selected, [0])
  assert_eq(returns.val, 1)
  assert_false(@local.retry_local_values_execution_failure_cleanup(failure))
  assert_eq(@resources.ledger_usage(ledger), held)

  check_original_s7_named_publication(
    "SELECT 3 AS n",
    ["{\"n\":3}"],
    "[{\"n\":3}]",
    ["n"],
    "{\"n\":{\"nullable\":false,\"type\":\"number\"}}",
  )
  assert_eq(@resources.ledger_usage(ledger), held)
  assert_eq(@memory_test.memory_write_counts(journal), journal_counts)
  assert_eq(returns.val, 2)

  can_return.val = true
  assert_true(@local.retry_local_values_execution_failure_cleanup(failure))
  assert_false(@local.local_values_execution_failure_cleanup_pending(failure))
  assert_true(@local.retry_local_values_execution_failure_cleanup(failure))
  assert_eq(returns.val, 3)
  assert_false(@strategy.captured_any_result_borrow_available(borrow))
  assert_eq(selected, [0])
  let released = @resources.ledger_usage(ledger)
  assert_eq(released.attempts, held.attempts)
  assert_eq(released.holdings, 0)
  assert_eq(released.held_bytes, 0L)
  assert_eq(released.live_reservations, 0)
  assert_eq(released.reserved_retention_bytes, 0L)
  assert_eq(released.reserved_execution_bytes, 0L)
  assert_eq(released.reserved_transfer_bytes, 0L)

  let journal = s7_memory_cold_reopen(journal)
  assert_true(
    @memory_test.memory_step_disposition(journal, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let saved = @host.read_client_saved_submission(
      reference,
      (table, entry) => s7_memory_point(journal, table, entry),
      s7_memory_inspect_run,
      "original cleanup Run",
    )
    .unwrap()
    .unwrap()
  let row = @host.client_saved_submission_run_row(saved).unwrap()
  assert_eq(row.key, key)
  assert_eq(row.revision, 2L)
  let record = @host.decode_client_run_journal_row(row.body).unwrap()
  assert_true(record.dispatch_reserved && record.physical_start_claimed)
  assert_true(
    @host.prepare_client_run_physical_start(
      plan.request,
      record.request,
      plan.definition,
      @publication.publication_contract_identity(plan.definition),
      record.dispatch_reserved,
      !record.physical_start_claimed,
      authorized(),
    )
    is Ok(false),
  )
  s7_memory_assert_empty(journal, ["publication_contract", "result_payload"])
  assert_true(
    @memory_test.memory_step_disposition(journal, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(journal), journal_counts)
  @memory_test.close_memory_journal(journal).unwrap() |> ignore
}
