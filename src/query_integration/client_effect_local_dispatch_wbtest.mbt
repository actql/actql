///|
// Original checked/compiled Effect admission and an explicit existing Local
// capacity recipe. This in-memory Core fixture is not a normal physical Host
// funding supplier, a journal start claim or an authorization callback.
fn local_effect_dispatch_fixture(
  empty~ : Bool = false,
) -> (
  @publication_host.PreparedClientEffectRun,
  @strategy.CapturedEffectRunDAG,
  @client_local_host.ClientInstalledSequenceContracts,
  String,
  String?,
) raise {
  let (document, environment, limits) = local_effect_export_fixture(empty~)
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let (_, _, _, bound) = compile_local_effect_dispatch_fixture(prepared)
  let (captured, registry, values, fragment) = open_local_effect_dispatch_fixture(
    prepared, bound,
  )
  (bound, captured, registry, values, fragment)
}

///|
fn compile_local_effect_dispatch_fixture(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> (
  @publication_host.ClientEffectCompilation,
  @publication_host.ClientEffectAllowedRun,
  @publication.PublicationContract,
  @publication_host.PreparedClientEffectRun,
) {
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let compiled = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compiled,
    native_publication_cid("effect-local-dispatch-fixture-context"),
    native_publication_cid("effect-local-dispatch-fixture-policy"),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "scope", "effect-local-dispatch-fixture", "2026-09-25T00:00:00.000Z",
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared, allowed, definition,
  ).unwrap()
  (compiled, allowed, definition, bound)
}

///|
fn open_local_effect_dispatch_fixture(
  prepared : @publication_host.PreparedClientEffectComputation,
  bound : @publication_host.PreparedClientEffectRun,
) -> (
  @strategy.CapturedEffectRunDAG,
  @client_local_host.ClientInstalledSequenceContracts,
  String,
  String?,
) raise {
  let registry = registered_installed_sequence_contracts()
  let values = @identity.stringify_value(
    registered_values(),
    100000,
    10000,
    100,
  )
  let fragment = Some(
    @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
  )
  let capacity = @client_local_host.client_effect_local_ledger_limits(
    prepared,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let run = @publication_host.open_prepared_source_free_client_effect_run(
    bound, capacity,
  ).unwrap()
  (run, registry, values, fragment)
}

///|
fn local_effect_dispatch_stop(run : @strategy.CapturedEffectRunDAG) -> Unit {
  let dag = @strategy.captured_effect_run_dag(run)
  @strategy.stop_captured_dag(dag)
  @strategy.close_captured_task_output(dag, 0)
  @strategy.refresh_captured_retention(dag)
}

///|
test "source-free Effect retains its exact Run while the normal Local dispatcher computes and captures Values" {
  for empty in [false, true] {
    let (bound, captured, registry, values, fragment) = local_effect_dispatch_fixture(
      empty~,
    )
    let original = @strategy.captured_effect_run_dag(captured)
    let checked = @publication_host.prepared_client_effect_run_graph(bound)
    assert_eq(
      @strategy.checked_effect_run_graph(checked).effect_members().length(),
      2,
    )
    let setup = @client_local_host.configure_source_free_effect_local_retained_host(
      bound,
      captured,
      registry,
      values,
      fragment,
      None,
    ).unwrap()
    assert_true(
      physical_equal(
        @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
        original,
      ),
    )
    assert_false(@strategy.captured_task_completed(original, 0))
    let execution = @client_local_host.open_retained_effect_local_tasks_guarded(
        setup,
        captured,
        64,
        1000,
        () => true,
        receive_input=(_, _, _, _) => Err(@client_local_host.UnsupportedGraph),
      )
      .bind(@client_local_host.drive_local_task_execution_scope)
      .unwrap()
    // This independent row literal is not derived from the dispatcher output.
    assert_eq(
      execution.rows().unwrap(),
      if empty {
        []
      } else {
        ["{\"value\":1}"]
      },
    )
    assert_true(@strategy.captured_task_completed(original, 0))
    assert_eq(
      @strategy.checked_effect_run_graph(checked).effect_members().length(),
      2,
    )
    let pins = @strategy.pin_captured_effect_sources(captured, 2).unwrap()
    assert_eq(@strategy.captured_effect_inputs_count(pins), 2)
    for index in 0..<2 {
      let input = @strategy.captured_effect_input_at(pins, index).unwrap()
      assert_true(
        @strategy.captured_any_result_borrow_matches_managed(
          @strategy.captured_effect_input_borrow(input),
          execution.completed_output().unwrap(),
        ),
      )
    }
    assert_true(@strategy.release_captured_effect_inputs(pins))
    assert_true(execution.close())
    let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(original))
    assert_eq(usage.held_bytes, 0L)
    assert_eq(usage.reserved_retention_bytes, 0L)
    assert_eq(usage.reserved_execution_bytes, 0L)
  }
}

///|
test "later independent Values issues the original Result and lends its scope to Effect Preview and publication" {
  let (document, environment, limits) = local_effect_export_fixture()
  let prelude =
    #|"stages":[{"id":"prelude","inputs":{},"steps":[{"values":{"schema":{"value":{"type":"number","nullable":false}},"rows":[{"value":9}]},"as":"seed"}],"results":{"out":{"from":"seed","fields":["value"]}}},
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document.replace(old="\"stages\":[", new=prelude),
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  let (compiled, allowed, definition, bound) = compile_local_effect_dispatch_fixture(
    prepared,
  )
  let (captured, _, _, _) = open_local_effect_dispatch_fixture(prepared, bound)
  let dag = @strategy.captured_effect_run_dag(captured)
  let executions = local_effect_execute_independent_values(prepared, dag)
  assert_eq(executions.length(), 2)
  let (operations, completed, _) = executions[1]
  let bridge = @execution.prepare_managed_publication_bridge(
    completed,
    (operations.material)().unwrap(),
    100,
    { max_nodes: 1000, max_text_bytes: 10000, max_depth: 20, max_work: 10000, },
    100,
    10000,
  ).unwrap()
  for row in local_managed_test_rows(operations) {
    @execution.append_managed_publication_bridge_wire(bridge, row, {
      max_bytes: 100,
      max_nodes: 20,
      max_depth: 4,
      max_text_bytes: 100,
    }).unwrap()
  }
  let output = @execution.finish_managed_publication_bridge(bridge).unwrap()
  assert_true(@strategy.captured_task_completed(dag, 0))
  assert_true(@strategy.captured_task_completed(dag, 1))
  let inputs = @strategy.pin_captured_effect_sources(captured, 2).unwrap()
  let source_member = @strategy.captured_effect_input_at(inputs, 0).unwrap()
  assert_eq(@strategy.captured_effect_input_stage(source_member), 1)
  let invocation = issue_test_literal_effect_member(
    captured, prepared, inputs, 0, 65536, 4096, 32,
  ).unwrap()
  let other_owner = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document.replace(old="\"stages\":[", new=prelude),
    Json,
    environment,
    None,
    [],
    limits,
  ).unwrap()
  assert_true(
    issue_test_literal_effect_member(
      captured, other_owner, inputs, 0, 65536, 4096, 32,
    )
    is Err(ForeignCapturedInput),
  )
  assert_true(
    issue_test_literal_effect_member(
      captured, prepared, inputs, 2, 65536, 4096, 32,
    )
    is Err(MissingCapturedInput),
  )
  let token = "later-values-effect"
  let issue_publication = () => {
    @publication_host.issue_client_effect_source_free_invocation_original(
      compiled,
      native_publication_cid(token + "-data-policy"),
      65536,
      4096,
      32,
    ).unwrap()
  }
  let original = issue_publication()
  let retention = native_publication_retention(token, 0)
  let program = @program_check.effect_program_static_checked_computation(
    @publication_host.prepared_client_effect_computation_candidate(prepared),
  )
  let preimage = "{\"local_contracts_cid\":\"" +
    @program_check.unit_contracts_cid(program, 1).unwrap() +
    "\",\"observation_cids\":[],\"policy_cid\":\"" +
    @program_check.checked_local_policy_cid(program) +
    "\",\"unit_definition_cid\":\"" +
    @program_check.unit_definition_cid(program, 1).unwrap() +
    "\",\"used_values_cid\":\"" +
    @program_check.unit_used_values_cid(program, 1).unwrap() +
    "\",\"version\":\"actql-local-computation-semantics/0.1\"}"
  assert_eq(
    @publication_host.client_effect_local_invocation_cid(invocation),
    native_publication_cid(preimage),
  )
  assert_true(
    @publication_host.client_effect_local_invocation_json(invocation).contains(
      "\"self_cid\":\"" + native_publication_cid(preimage) + "\"",
    ),
  )
  let issue_artifact = (artifact_definition, exported, receipt) => {
    @publication_host.issue_source_free_exported_client_effect_local_result_artifact(
      prepared,
      inputs,
      exported,
      artifact_definition,
      invocation,
      receipt,
      retention,
      @publication_host.client_effect_allowed_run_admission(allowed),
      definition,
      @publication_host.client_effect_invocation_original_invocation(original),
      @publication_host.client_effect_invocation_original_observation(original),
      65536,
      4096,
      32,
    )
  }
  let artifacts = []
  for name in ["out", "other"] {
    let index = @mapped.result_index(inputs, name)
    let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
    let occurrence = @strategy.captured_any_result_borrow_occurrence(
      @strategy.captured_effect_local_result_borrow(result),
    )
    let (preparation, receipt) = local_effect_export_receipt(output, occurrence)
    let exported = @strategy.bind_captured_effect_local_result_managed_export(
      inputs, index, completed, bridge, preparation,
    ).unwrap()
    let local_definition = @publication_host.issue_client_effect_local_result_definition(
      prepared, 1, name, 65536, 4096, 32,
    ).unwrap()
    let foreign_definition = @publication_host.issue_client_effect_local_result_definition(
      prepared, 0, "out", 65536, 4096, 32,
    ).unwrap()
    assert_true(
      issue_artifact(foreign_definition, exported, receipt)
      is Err(ForeignDefinition),
    )
    let artifact = issue_artifact(local_definition, exported, receipt).unwrap()
    artifacts.push(artifact)
    let borrow_scope = original => {
      @publication_host.client_effect_source_free_result_original_scope(
        artifact, original,
      )
    }
    let scope = borrow_scope(original).unwrap()
    let empty = @publication.issue_empty_acquisition_scope(65536, 4096, 32).unwrap()
    assert_eq(
      @publication.publication_contract_identity(scope),
      @publication.publication_contract_identity(empty),
    )
    let same_wire_new_invocation = issue_publication()
    assert_eq(
      @publication.publication_contract_identity(
        @publication_host.client_effect_invocation_original_invocation(original),
      ),
      @publication.publication_contract_identity(
        @publication_host.client_effect_invocation_original_invocation(
          same_wire_new_invocation,
        ),
      ),
    )
    assert_true(borrow_scope(same_wire_new_invocation) is None)
    @execution.cancel_completed_relation_export_receipt(receipt)
    @execution.cancel_completed_result_relation_export(preparation) |> ignore
  }
  @execution.close_managed_publication_bridge(bridge)
  assert_true(@strategy.release_captured_effect_inputs(inputs))
  for artifact in artifacts {
    assert_true(
      @publication_host.client_effect_source_free_result_original_scope(
        artifact, original,
      )
      is None,
    )
  }
  for (operations, _, available) in executions.rev_iter() {
    available.val = false
    (operations.close)()
    (operations.cleanup_refresh)() |> ignore
  }
  for task in [1, 0] {
    @strategy.close_captured_task_output(dag, task)
  }
  @strategy.refresh_captured_retention(dag)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(dag))
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "source-free Effect Local configuration rejects another original Run owner without stopping either" {
  let (bound, captured, registry, values, fragment) = local_effect_dispatch_fixture()
  let (foreign, foreign_run, _, _, _) = local_effect_dispatch_fixture()
  assert_true(
    @client_local_host.configure_source_free_effect_local_retained_host(
      foreign,
      captured,
      registry,
      values,
      fragment,
      None,
    )
    is None,
  )
  for run in [captured, foreign_run] {
    let dag = @strategy.captured_effect_run_dag(run)
    assert_eq(@strategy.next_captured_task(dag), Some(0))
    assert_true(@strategy.captured_dag_strategy(dag) is None)
    let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(dag))
    assert_eq(usage.attempts, 0)
    assert_eq(usage.held_bytes, 0L)
    local_effect_dispatch_stop(run)
  }
  // The correct original remains usable until the caller explicitly stops it.
  bound |> ignore
}

///|
test "source-free Effect refuses exhausted original capacity and invalid installation before physical start" {
  for short in [false, true] {
    let (bound, captured, registry, values, fragment) = local_effect_dispatch_fixture()
    assert_true(
      @client_local_host.prepare_installed_sequence_contracts(
        "{}",
        values,
        fragment,
        None,
      )
      is Err(_),
    )
    let dag = @strategy.captured_effect_run_dag(captured)
    let ledger = @strategy.captured_dag_ledger(dag)
    if short {
      let setup = @client_local_host.configure_source_free_effect_local_retained_host(
        bound,
        captured,
        registry,
        values,
        fragment,
        None,
      ).unwrap()
      let installed = @builtin.configured_local_module(
        @builtin.configured_host_modules(setup),
      ).unwrap()
      let empty : Array[@execution.ManagedCompletedOutput[Int32]] = []
      let candidate = @local_driver.prepare_local_managed_dispatch(
          installed,
          empty,
          @execution.process_managed_obligations(
            @strategy.graph_task_owner(@strategy.captured_dag_graph(dag), 0).unwrap(),
          ),
          0L,
        )
        .unwrap()
        .unwrap()
      let limits = @resources.ledger_limits(ledger)
      // Reserve actual execution capacity on this SAME finite Root. The
      // selected maximum is not the smaller metered startup requirement.
      let occupied = @resources.reserve_capacity(
        ledger,
        0L,
        limits.execution_bytes,
      ).unwrap()
      let before = @resources.ledger_usage(ledger)
      assert_true(
        @local_driver.start_local_managed_dispatch_node(candidate)
        is Err(Execution(Physical(@resources.ExecutionLimit))),
      )
      assert_eq(@resources.ledger_usage(ledger), before)
      assert_false(@strategy.captured_task_completed(dag, 0))
      local_effect_dispatch_stop(captured)
      @resources.settle_capacity(ledger, occupied).unwrap()
    } else {
      assert_true(
        @client_local_host.configure_source_free_effect_local_retained_host(
          bound,
          captured,
          registry,
          "{}",
          fragment,
          None,
        )
        is None,
      )
      assert_eq(@strategy.next_captured_task(dag), Some(0))
      local_effect_dispatch_stop(captured)
    }
    let usage = @resources.ledger_usage(ledger)
    assert_eq(usage.attempts, 0)
    assert_eq(usage.held_bytes, 0L)
    assert_eq(usage.reserved_retention_bytes, 0L)
    assert_eq(usage.reserved_execution_bytes, 0L)
  }
}

///|
test "source-free Effect configurations share one Run and honor its original managed current fence" {
  let (bound, captured, registry, values, fragment) = local_effect_dispatch_fixture()
  let setup = @client_local_host.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  assert_true(@strategy.captured_dag_strategy(dag) is None)
  // Configuration may create another wrapper before the actual task starts;
  // both must keep the exact original Run and finite Ledger, not a new owner.
  let ledger = @strategy.captured_dag_ledger(dag)
  let before = @resources.ledger_usage(ledger)
  let second = @client_local_host.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  assert_true(
    physical_equal(
      @host_driver.dispatch_driver_run(@builtin.configured_host_driver(second)),
      dag,
    ),
  )
  assert_true(physical_equal(@strategy.captured_dag_ledger(dag), ledger))
  assert_eq(@resources.ledger_usage(ledger), before)
  // This controlled fixture denies physical execution; it is not an authority
  // supplier and cannot authorize Compute/Effect/Provider work.
  let failed = @client_local_host.open_retained_effect_local_tasks_guarded(
    setup,
    captured,
    64,
    1000,
    () => false,
    receive_input=(_, _, _, _) => Err(@client_local_host.UnsupportedGraph),
  ).bind(@client_local_host.drive_local_task_execution_scope)
  guard failed is Err(failure) else { fail("current fence was ignored") }
  assert_true(
    @client_local_host.local_values_execution_failure_issue(failure)
    is @client_local_host.Fenced,
  )
  assert_true(
    @client_local_host.retry_local_values_execution_failure_cleanup(failure),
  )
  // Fencing the original Run through one wrapper also fences the other.
  let replay = @client_local_host.open_retained_effect_local_tasks_guarded(
    second,
    captured,
    64,
    1000,
    () => true,
    receive_input=(_, _, _, _) => Err(@client_local_host.UnsupportedGraph),
  ).bind(@client_local_host.drive_local_task_execution_scope)
  guard replay is Err(refused) else { fail("stopped Run was replayed") }
  assert_true(
    @client_local_host.retry_local_values_execution_failure_cleanup(refused),
  )
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(dag))
  assert_eq(usage.attempts, 0)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
fn issue_test_literal_effect_member(
  captured : @strategy.CapturedEffectRunDAG,
  owner : @publication_host.PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[
  @publication_host.ClientEffectLocalInvocation,
  @publication_host.ClientEffectLocalInvocationIssue,
] {
  guard @strategy.captured_effect_inputs_match_captured_run(
      inputs,
      @strategy.captured_effect_run_dag(captured),
    ) &&
    @strategy.captured_effect_inputs_match_computation(
      inputs,
      @publication_host.prepared_client_effect_computation_graph(owner),
    ) else {
    return Err(ForeignCapturedInput)
  }
  let unit = match
    @strategy.captured_effect_table_input_at(inputs, member_index) {
    Some(table) => @strategy.captured_effect_table_input_stage(table)
    None => {
      guard @strategy.captured_effect_input_at(inputs, member_index)
        is Some(result) else {
        return Err(MissingCapturedInput)
      }
      @strategy.captured_effect_input_stage(result)
    }
  }
  match
    @publication_host.issue_completed_client_effect_unit_evidence(
      @publication_host.CapturedPreview(
        owner,
        inputs,
        captured,
        unit,
        [],
        None,
        None,
      ),
      private_table_artifact_retention(),
      bytes,
      nodes,
      depth,
      (_, _, _) => true,
    ) {
    Ok((invocation, None)) => Ok(invocation)
    Ok((_, Some(_))) => Err(NotSourceFree)
    Err(Invocation(issue)) => Err(issue)
    Err(_) => Err(Encoding)
  }
}
