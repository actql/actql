///|
test "original parity SQL 72 and 73 reach terminal Content input with the checked two rows" {
  // The parity corpus SQL is fixed independently of the expected output.
  let cases = [
    (
      (
        #|WITH r AS (SELECT 2 AS id UNION ALL SELECT 1) FROM r |> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'rows.jsonl')
      ),
      false,
    ),
    (
      (
        #|WITH r AS (SELECT 2 AS id UNION ALL SELECT 1) FROM r |> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'rows.jsonl', max_rows = 1)
      ),
      true,
    ),
  ]
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let (environment, publication) = backed_request_publication()
  for (sql, row_guard) in cases {
    let (root, access, initial, parent, input) = backed_request_fixture()
    let root_before = @resources.ledger_usage(root)
    let frame = @resources.backed_preparation_original_frame(initial, input).unwrap()
    let capture_bytes = sql.length().to_int64() + 32L
    reserve_request_snapshot(parent, input, capture_bytes, capture_bytes).unwrap()
    assert_eq(
      prepare_request_native_query_computation(
        parent,
        input,
        sql,
        @frontend.Text,
        submitted_request_source_reader,
        environment,
        publication,
        [],
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      ),
      Pure,
    )
    let prepared = parent.compiled_program.unwrap()
    let compilation_limits = request_program_compilation_limits(parent, input)
    let holder = borrow_request_content_plan_input(parent, input).unwrap()
    guard @publication_host.prepared_client_serialization_occurrences(prepared)
      is [(task, step)] else {
      fail("the original SQL must have one checked serialization occurrence")
    }
    let graph = prepare_request_serialization_graph(
      parent,
      input,
      task,
      step,
      "sha256:" + @sha.hex(@utf8.encode(assets.result_policy)),
      assets.result_policy,
      16,
      128,
      true,
      contracts,
      manifests~,
      compilation_limits~,
    )
    let compilation = prepare_request_serialization_compilation(
      parent,
      input,
      graph,
      contracts,
      manifests~,
      compilation_limits~,
    )
    let authority = "sha256:" + "a".repeat(64)
    let compiled = @publication_host.issue_client_task_compiled_run(
      prepared,
      compilation,
      authority,
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let definition = @publication_host.issue_client_compiled_run_definition(
      compiled, "parity-terminal-sql", "original", "2026-11-27T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let request = @publication_host.prepare_source_free_client_request_identity(
      prepared, authority, "original-parity-terminal-sql",
    ).unwrap()
    let content : Ref[
      (ClientLocalContentStep, ClientSerializationOutputDemand)?,
    ] = Ref(None)
    let returns = Ref(0)
    let unavailable_rejected = Ref(false)
    let ports : ClientTerminalModelContentPorts = {
      physical: {
        cancel: () => true,
        stopped: () => true,
        cleanup: () => {
          returns.val += 1
          Ok(true)
        },
      },
      retain: (step, demand) => {
        guard content.val is None &&
          step.producer.bind(@execution.producer_read_original_output)
          is Some(output) &&
          @execution.completed_row_count(output) == 2 else {
          return false
        }
        let unavailable = @execution.restrict_completed_output(output, () => {
          false
        })
        unavailable_rejected.val = @execution.prepare_serialization_input_read(
            step.barrier,
            unavailable,
          )
          is Err(InputUnavailable)
        content.val = Some((step, demand))
        true
      },
    }
    prepare_request_source_free_terminal_module(
      parent,
      input,
      (request, compiled, definition),
      contracts,
      ports,
      _ => [],
    )
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    let run = begin_request_program_managed_run(parent, request).unwrap()
    let foreign_request = @publication_host.prepare_source_free_client_request_identity(
      prepared, authority, "another-parity-terminal-sql",
    ).unwrap()
    assert_true(
      open_installed_managed_source_free_host(
        run,
        prepared,
        foreign_request,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        false,
      )
      is Err(ForeignOriginal),
    )
    assert_true(content.val is None)
    let setup = open_installed_managed_source_free_host(
        run,
        prepared,
        request,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        false,
      )
      .unwrap()
      .unwrap()
    // The same checked Plan can issue several Definitions under one admission.
    // Keep the Plan and change the execution context that authorizes the Run.
    let foreign_compiled = @publication_host.issue_client_task_compiled_run(
      prepared,
      compilation,
      "sha256:" + "c".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let foreign_definition = @publication_host.issue_client_compiled_run_definition(
      foreign_compiled, "parity-terminal-sql", "original", "2026-11-27T00:00:00.000Z",
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    assert_true(
      @publication_host.check_client_compiled_run_definition(
        compiled, foreign_definition,
      )
      is Err(TaskBinding(ForeignRun)),
    )
    let (execution, settlements, _) = drive_terminal_content_for_test(
      setup,
      task,
      content,
      compiled,
      definition,
      foreign_definition,
      authority,
      "rows.jsonl",
      2,
      b"{\"id\":1}\n{\"id\":2}\n",
      quantum=16,
    )
    assert_true(unavailable_rejected.val)
    if row_guard {
      guard execution is Err(failure) else {
        fail("the original 1-row Content guard accepted two input rows")
      }
      assert_true(
        local_values_execution_failure_issue(failure)
        is Driver(Configuration(SerializationRowLimit)),
      )
      let (step, demand) = content.val.unwrap()
      assert_eq(demand.generation_rows, 1)
      assert_eq(settlements, 0)
      assert_true(client_local_content_byte_completion(step) is None)
      assert_true(client_local_content_step_generation(step) is None)
      assert_true(retry_local_values_execution_failure_cleanup(failure))
    } else {
      let original = execution.unwrap()
      assert_eq(settlements, 1)
      assert_true(@strategy.captured_task_completed(original.run, task))
      assert_true(original.close())
    }
    assert_eq(returns.val, 1)
    assert_true(retire_installed_managed_run(run) is Err(Resource(Unavailable)))
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    assert_eq(@resources.ledger_usage(root), root_before)
    @resources.report_imported_child_ledger(frame).unwrap()
    @resources.retire_backed_execution_live_child_after_owner_ack(access, input).unwrap()
    retire_installed_managed_run(run).unwrap()
  }
}

///|
fn drive_terminal_content_for_test(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  task : Int32,
  content : Ref[(ClientLocalContentStep, ClientSerializationOutputDemand)?],
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  foreign_definition : @publication.PublicationContract,
  authority : String,
  name : String,
  rows : Int32,
  expected : Bytes,
  quantum~ : Int32,
) -> (
  Result[LocalValuesExecution, LocalValuesExecutionFailure],
  Int32,
  @publication_host.ClientSerializationGeneration?,
) raise {
  drive_checked_terminal_content_for_test(
    task,
    () => {
      let (step, demand) = content.val.unwrap()
      settle_terminal_content_for_test(
        step, demand, compiled, definition, foreign_definition, authority, name,
        rows, expected,
      )
      client_local_content_step_generation(step)
    },
    scheduler => {
      execute_source_free_local_tasks_guarded(
        setup,
        quantum,
        100000,
        () => true,
        scheduled_model=Some(scheduler),
      )
    },
  )
}

///|
fn drive_checked_terminal_content_for_test(
  task : Int32,
  settle : () -> @publication_host.ClientSerializationGeneration? raise,
  run : (LocalScheduledModelDriver) -> Result[
    LocalValuesExecution,
    LocalValuesExecutionFailure,
  ],
) -> (
  Result[LocalValuesExecution, LocalValuesExecutionFailure],
  Int32,
  @publication_host.ClientSerializationGeneration?,
) raise {
  let observed : Ref[Error?] = Ref(None)
  let settlements = Ref(0)
  let generation = Ref(None)
  let execution = run((selected, operations) => {
    if selected != task {
      return None
    }
    Some(quantum => {
      let progress = match (operations.advance)(quantum) {
        Ok(value) => value
        Err(issue) => return Err(Driver(issue))
      }
      if progress.complete {
        return Ok(ModelComplete)
      }
      if progress.settlement is Some(1) {
        return Ok(
          ModelAwaitPhysical(() => {
            settlements.val += 1
            try {
              generation.val = settle()
              Ok(())
            } catch {
              issue => {
                observed.val = Some(issue)
                Err(Fenced)
              }
            }
          }),
        )
      }
      if progress.waiting || progress.await_io || progress.settlement is Some(_) {
        return Err(UnsupportedGraph)
      }
      Ok(ModelYield)
    })
  })
  if observed.val is Some(issue) {
    raise issue
  }
  (execution, settlements.val, generation.val)
}

///|
fn settle_terminal_content_for_test(
  step : ClientLocalContentStep,
  demand : ClientSerializationOutputDemand,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  foreign_definition : @publication.PublicationContract,
  authority : String,
  name : String,
  row_count : Int32,
  expected : Bytes,
) -> Unit raise {
  settle_terminal_content_with_limits_for_test(
    step,
    demand.limits,
    compiled,
    definition,
    foreign_definition,
    authority,
    name,
    row_count,
    expected,
  )
}

///|
fn settle_terminal_content_with_limits_for_test(
  step : ClientLocalContentStep,
  limits : ClientSerializationWorkspaceLimits,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  foreign_definition : @publication.PublicationContract,
  authority : String,
  name : String,
  row_count : Int32,
  expected : Bytes,
) -> Unit raise {
  let (input, receipt, encoder) = client_local_content_generation_input(step).unwrap()
  assert_eq(@publication_host.client_serialization_input_rows(input), row_count)
  assert_eq(
    @execution.completed_relation_export_measurement(receipt).row_count,
    row_count,
  )
  let completion = client_local_content_byte_completion(step).unwrap()
  assert_eq(
    (completion.row_count, completion.size_bytes),
    (row_count, expected.length()),
  )
  assert_eq(completion.content_cid, "sha256:" + @sha.hex(expected))
  let evidence = @publication_host.bind_client_serialization_input_identity(
    compiled,
    input,
    receipt,
    limits.contract_bytes,
    limits.contract_nodes,
    limits.contract_depth,
  ).unwrap()
  let policy = @publication_host.client_compiled_run_serialization_policy_body(
    compiled,
  ).unwrap()
  let reference_limits : @admitted.ReferenceLimits = {
    max_bytes: limits.reference_bytes,
    max_nodes: limits.reference_nodes,
    max_depth: limits.reference_depth,
    max_text_units: limits.reference_bytes,
  }
  let candidate = @publication.prepare_generated_content_reference(
    encoder,
    {
      content_store_id: "terminal-sql-parity",
      content_store_cid: "sha256:" + "1".repeat(64),
      workspace_scope_cid: authority,
      storage_scope: "workspace",
      retention_class: "fixture",
      expires_at: None,
      availability_evidence_cid: "sha256:" + "3".repeat(64),
      effective_data_policy_cid: @publication.captured_effect_dependency_body_cid(
        policy,
      ),
      data_classification: "unknown",
      issuer_contract_cid: "sha256:" + "5".repeat(64),
      capture_authority_cid: authority,
    },
    reference_limits,
  ).unwrap()
  let backing = client_local_content_generated_backing(step).unwrap()
  let actual = backing
    .with_generated_bytes(candidate, (bytes, count) => bytes[:count].to_owned())
    .unwrap()
  @memory_test.assert_original_body("content", name, actual, expected)
  let wire = @publication.generated_content_reference_wire(candidate)
  let issuer = @admitted.bind_reference_issuer(
    (_, selected) => selected == wire,
    _ => true,
  )
  let reference = @publication.issue_generated_content_reference(
    candidate, issuer, reference_limits,
  ).unwrap()
  assert_true(
    complete_client_local_content_step(
      step,
      compiled,
      foreign_definition,
      evidence,
      candidate,
      reference,
      () => true,
      limits.export_limits.values,
      256,
    )
    is Err(ForeignRun),
  )
  assert_true(client_local_content_step_generation(step) is None)
  assert_true(
    complete_client_local_content_step(
      step,
      compiled,
      definition,
      evidence,
      candidate,
      reference,
      () => true,
      limits.export_limits.values,
      256,
    )
    is Ok(_),
  )
}

///|
fn prepare_live_terminal_content_for_test(
  f : RequestSerializationPlanFixture,
  ports : ClientTerminalModelContentPorts,
) -> ClientInstalledManagedRun raise {
  prepare_request_source_free_terminal_module(
    f.parent,
    f.input,
    (f.request, f.compiled, f.definition),
    f.contracts,
    ports,
    _ => [],
  )
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  begin_request_program_managed_run(f.parent, f.request).unwrap()
}

///|
fn open_live_terminal_content_for_test(
  f : RequestSerializationPlanFixture,
  run : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue]?,
  ClientInstalledManagedRunIssue,
] {
  let installed = f.contracts.original
  open_installed_managed_source_free_host(
    run,
    f.prepared,
    request,
    f.contracts,
    installed.values_body,
    installed.fragment_body,
    installed.ordered_body,
    false,
  )
}

///|
fn drive_live_terminal_content_for_test(
  f : RequestSerializationPlanFixture,
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  content : Ref[(ClientLocalContentStep, ClientSerializationOutputDemand)?],
  name : String,
  rows : Int32,
  expected : Bytes,
) -> (
  Result[LocalValuesExecution, LocalValuesExecutionFailure],
  Int32,
  @publication_host.ClientSerializationGeneration?,
) raise {
  let component = @publication_host.client_compiled_run_serialization(
    f.compiled,
  ).unwrap()
  let foreign_compiled = @publication_host.issue_client_task_compiled_run(
    f.prepared,
    f.compilation,
    "sha256:" + "c".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let foreign = @publication_host.issue_client_compiled_run_definition(
    foreign_compiled, "another-terminal-run", "changed-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  drive_terminal_content_for_test(
    setup,
    component.task,
    content,
    f.compiled,
    f.definition,
    foreign,
    "sha256:" + "a".repeat(64),
    name,
    rows,
    expected,
    quantum=1024,
  )
}

///|
fn terminal_content_test_ports(
  content : Ref[(ClientLocalContentStep, ClientSerializationOutputDemand)?],
  starts : Ref[Int32],
  physical : ClientLocalContentPhysicalPort,
) -> ClientTerminalModelContentPorts {
  {
    physical,
    retain: (step, demand) => {
      starts.val += 1
      guard content.val is None &&
        step.producer.bind(@execution.producer_read_original_output) is Some(_) else {
        return false
      }
      content.val = Some((step, demand))
      true
    },
  }
}
