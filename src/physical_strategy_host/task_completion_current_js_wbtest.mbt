///|
#external
priv type TaskCompletionFixtureRequire

///|
#module("node:module")
extern "js" fn task_completion_fixture_require(
  url : String,
) -> TaskCompletionFixtureRequire = "createRequire"

///|
extern "js" fn task_completion_fixture_url() -> String =
  #|() => import.meta.url

///|
extern "js" fn task_completion_fixture_original(
  load : TaskCompletionFixtureRequire,
  graph : @graph.CheckedDAG,
  capacity : Int64,
  current : () -> Unit,
) -> @resources.OriginalNodeManagedRunReference =
  #|(load, graph, capacity, current) =>
  #|  load('../../../../../adapters/host-node/ordinary-node-resource-runtime.cjs')
  #|    .retainOrdinaryManagedRun(graph, {
  #|      planningWork: 10000, attempts: 4, holdings: 4,
  #|      transferBytes: 0n, retainedBytes: capacity, executionBytes: capacity,
  #|    }, current, () => false)

///|
extern "js" fn task_completion_fixture_contract(
  load : TaskCompletionFixtureRequire,
  values : Bool,
) -> String =
  #|(load, values) => {
  #|  const contract = load('../../../../../spec/contracts/actql-aoa.json');
  #|  return JSON.stringify(values ? contract.execution_contracts['REL.values'] :
  #|    load('../../../../../' + contract.pipeline_registry_file));
  #|}

///|
let task_completion_fixture_program : String =
  #|{"version":"actql/0.1","id":"boundary.single-operation","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":1}]},"as":"data"}],"results":{"rows":{"from":"data","fields":["n"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}

///|
fn task_completion_fixture_graph(
  program~ : String = task_completion_fixture_program,
  stages~ : Int32 = 1,
  tasks~ : Int32? = None,
) -> @graph.CheckedDAG raise {
  let wire =
    #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}
  let admitted = @environment.read(
    @utf8.encode(wire),
    "sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904",
    { max_bytes: 4096, max_nodes: 4096, max_depth: 32, max_members: 32, },
  ).unwrap()
  let environment = @checked.checking_environment(
    admitted,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  )
  let outcome = @checked.check_document(
    program,
    environment,
    None,
    {
      input: {
        source: { max_input_bytes: 4096, max_nodes: 4096, max_depth: 32, },
        tree: {
          max_nodes: 4096,
          max_depth: 32,
          max_string_bytes: 4096,
          max_total_string_bytes: 4096,
        },
        max_stages: stages,
      },
      compilation: {
        work: 100000 * stages,
        artifacts: { bytes: 65536 * stages, nodes: 8192 * stages, depth: 32, },
        structure: {
          stages,
          steps: Int32::max(4 * stages, tasks.unwrap_or(0)),
          results: 4 * stages,
          parameters: 4,
          bindings: 128 * stages,
          slots: 128 * stages,
          references: 128 * stages,
          requirements: 128 * stages,
          tokens: 128 * stages,
        },
        traversal: {
          nodes: 8192,
          depth: 32,
          text_bytes: 65536,
          string_bytes: 8192,
          name_bytes: 8192,
          pointer_units: 8192,
          comparison_pairs: 8192 * stages,
        },
        values: { nodes: 8192, depth: 32, text_bytes: 65536, },
        policy: { bytes: 65536, nodes: 8192, depth: 32, },
        patterns: { bytes: 65536, nodes: 8192, depth: 32, },
      },
    },
    format=Json,
  )
  let checked = match outcome {
    @checked.Checked(value) => value
    @checked.Rejected(issue) =>
      fail(
        "Checked task fixture: " +
        @debug.to_string(@checked.diagnostic_category(issue)) +
        " " +
        @checked.diagnostic_location(issue)
        .map(@checked.diagnostic_location_source_path)
        .unwrap_or(""),
      )
    @checked.NeedsInputs(_) =>
      fail("Checked task fixture needs an original input")
  }
  let owners = Array::makei(stages, stage => {
    let lowered = @lower.prepare(
      @checked.unit_pipeline(checked, stage).unwrap(),
      {
        max_nodes: 1000,
        max_references: 1000,
        max_work: 10000,
        max_identifier_bytes: 4096,
      },
    ).unwrap()
    @lower.bind_parameters(lowered, None, max_parameters=4, max_name_bytes=4096).unwrap()
  })
  prepare_checked_dag(
    checked,
    owners,
    tasks.unwrap_or(stages),
    10000,
    source_free_root=true,
  ).unwrap()
}

///|
fn task_completion_fixture_output(
  load : TaskCompletionFixtureRequire,
  graph : @graph.CheckedDAG,
) -> @execution.CompletedOutput raise {
  let completed = task_completion_fixture_sequence(load, graph, 0, [], [
    @pipeline.Step(0),
  ])
  @execution.completed_output(completed, @pipeline.Step(0)).unwrap()
}

///|
fn task_completion_fixture_sequence(
  load : TaskCompletionFixtureRequire,
  graph : @graph.CheckedDAG,
  task : Int32,
  inputs : Array[@execution.ProducerRead],
  targets : Array[@pipeline.Target],
) -> @execution.CompletedSequence raise {
  let contract = fn(values) raise {
    let original = @source.parse_json_bytes_preserving(
      @utf8.encode(task_completion_fixture_contract(load, values)),
      { max_input_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
    ).unwrap()
    @identity.from_source(original, 100000, 100, 1000000, data_keys=true)
  }
  let contracts = @execution.admit_relation_registry(
    contract(false),
    contract(true),
    { max_body_bytes: 1000000, max_body_nodes: 100000, max_body_depth: 100, },
  ).unwrap()
  let owner = graph_task_owner(graph, task).unwrap()
  let prepared = @lower.prepare_sequence(owner, {
    max_steps: Int32::max(4, @lower.node_count(@lower.bound_preparation(owner))),
    max_rows: 10,
    max_cells: 100,
    max_bindings: 16,
    max_name_bytes: 4096,
    expressions: {
      max_nodes: 1000,
      max_work: 10000,
      max_depth: 32,
      max_literal_nodes: 1000,
      max_literal_text_bytes: 4096,
    },
  }).unwrap()
  let prepared_owner = @lower.bound_preparation(owner)
  let retained_ids = targets.map(target => {
    match target {
      @pipeline.Input(index) => @lower.input_id(prepared_owner, index).unwrap()
      @pipeline.Step(index) =>
        @lower.node_id(@lower.node_at(prepared_owner, index).unwrap())
    }
  })
  let sequence = match
    @execution.prepare_generated_sequence(
      contracts,
      prepared,
      [],
      retained_ids,
      10000,
      10000,
    ) {
    Ok(value) => value
    Err(MissingFragmentContext(step)) =>
      fail("Fixture sequence requires a Fragment at step " + step.to_string())
    Err(Wiring(_)) => fail("Fixture sequence refused its retained wiring")
    Err(_) => fail("Fixture sequence preparation refused")
  }
  let limits : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  @execution.execute_fixed_producer_inputs(sequence, inputs, {
    rows: {
      max_rows: 10,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: limits,
      output_values: limits,
    },
    max_work: 100000,
    max_frames: 100,
  }).unwrap()
}

///|
// Exercise the shared boundary, quota and codec using this test's reentered
// materialized settlement. Installed sampling owns a managed resident pin.
fn materialized_sample_prefix_fixture(
  run : CapturedDAG,
  source : CapturedTaskBoundary,
  pin : CapturedOutputPin,
  max_items : Int32,
  schema : @execution.RelationSchemaIdentityLimits,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedRelationSamplePrefix, CapturedRelationSamplePrefixIssue] {
  guard captured_task_output_pin_matches_committed_relation(run, source, pin) else {
    return Err(StaleOriginal)
  }
  let boundary = match
    fork_captured_relation_sample(
      run, source, max_items, schema, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  // The exact coordinate was checked on this immutable graph before the
  // fork. Recheck the live pin and commit after reentry without rescanning
  // the graph on each encoder debit.
  let current = () => {
    captured_committed_relation_pin_current(run, boundary, pin)
  }
  if !current() {
    return_captured_task_boundary(boundary) |> ignore
    return Err(StaleOriginal)
  }
  let prefix = encode_captured_relation_prefix(
    run,
    captured_output_pin_materialized(pin),
    max_items,
    schema,
    max_bytes,
    max_nodes,
    max_depth,
    current,
    current,
  )
  match prefix {
    Err(issue) => {
      return_captured_task_boundary(boundary) |> ignore
      Err(issue)
    }
    Ok(payload) => Ok({ boundary, payload: Some(payload), resident: None, })
  }
}

///|
fn materialized_sample_evidence_fixture(
  run : CapturedDAG,
  sample : CapturedRelationSamplePrefix,
  pin : CapturedOutputPin,
) -> (@encode.EncodedDocument, Int32, Int32, Int32, Int64, Int32)? {
  guard sample.payload is Some(_) &&
    captured_task_output_pin_matches_committed_relation(
      run,
      sample.boundary,
      pin,
    ) else {
    return None
  }
  captured_relation_sample_evidence(run, sample)
}

///|
test "Debug task commit preserves the first identical settlement reentered by the original Ledger current callback" {
  let graph = task_completion_fixture_graph()
  assert_eq(checked_task_control_entry_boundary_issue(graph), None)
  let fused = task_completion_fixture_graph(
    program=(
      #|{"version":"actql/0.1","id":"boundary.fused","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":1}]},"as":"data"},{"from":"data","take":{"count":1},"as":"picked"}],"results":{"rows":{"from":"picked","fields":["n"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
  )
  assert_eq(checked_task_control_entry_boundary_issue(fused), Some(0))
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let visit : Ref[(() -> Unit)?] = Ref(None)
  // The fixture funds the new overlapping codec owners. The Sample controls
  // below consume the remaining space to exercise the actual exact limit.
  let fixture_capacity = 262144L
  let original = task_completion_fixture_original(
    load,
    graph,
    fixture_capacity,
    () => {
      if visit.val is Some(callback) {
        visit.val = None
        callback()
      }
    },
  )
  let admission = @resources.prepare_node_managed_run_admission(original, graph).unwrap()
  let ledger = @resources.start_node_managed_run_admission(admission).unwrap()
  let run = open_source_free_dag(graph, ledger).unwrap()
  let hooks = prepare_captured_task_boundary_hooks(
    run,
    graph,
    captured_dag_strategy_revision(run),
  ).unwrap()
  let current = @authorization.admit_account_configuration({
    account_id: "local",
    entries: [
      {
        entry_id: "debug",
        outcome: Allow,
        scope: {
          principal: All,
          connection: All,
          resource: All,
          operation: AnyOf(["pause", "resume"]),
        },
        exclusions: [],
      },
    ],
    bootstrap: None,
  }).unwrap()
  let subject = "sha256:" + "a".repeat(64)
  let context = "sha256:" + "b".repeat(64)
  let pause : @authorization.AccessTuple = {
    principal: "user",
    connection: "local",
    resource: "runs",
    operation: "pause",
  }
  let permit = fn(tuple) {
    @authorization.bind_dispatch_authorization(
      current,
      tuple,
      Activation,
      subject,
      context,
    ).unwrap()
  }
  prepare_captured_task_control(
    run,
    hooks,
    permit(pause),
    current,
    pause,
    subject,
    context,
  ).unwrap()
  let other = open_source_free_dag(graph, ledger).unwrap()
  assert_eq(
    acknowledge_captured_relation_sample_start(
      other, hooks, subject, context, 2,
    ),
    Err(ForeignOwner),
  )
  assert_eq(
    acknowledge_captured_relation_sample_start(run, hooks, context, subject, 2),
    Err(AuthorizationMismatch),
  )
  assert_eq(
    acknowledge_captured_relation_sample_start(run, hooks, subject, context, 0),
    Err(StaleRevision),
  )
  acknowledge_captured_relation_sample_start(run, hooks, subject, context, 2).unwrap()
  assert_eq(
    acknowledge_captured_relation_sample_start(run, hooks, subject, context, 3),
    Err(AlreadyStarted),
  )
  let resume_tuple = { ..pause, operation: "resume", }
  command_captured_task_control(
    run,
    hooks,
    0,
    ResumeStep,
    permit(resume_tuple),
    current,
    resume_tuple,
    subject,
    context,
  ).unwrap()
  let control = hooks.control.unwrap()
  assert_eq(control.remaining, 1)
  assert_eq(captured_task_control_state(run, hooks), Ok((1, Stepping(0))))
  let output = task_completion_fixture_output(load, graph)
  assert_eq(@execution.completed_row_count(output), 1)
  // An abandoned reservation consumes its issued serial, never an attempt.
  let abandoned = @resources.reserve_attempt(ledger, 0L, 0L, 0L).unwrap()
  @resources.settle_reservation(ledger, abandoned).unwrap()
  let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
  let holding = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  assert_eq(
    @resources.completed_output_attempt_sequence(ledger, reservation),
    0,
  )
  let commit = fn() {
    commit_materialized_task_output(
      run,
      0,
      output,
      holding,
      ForeignCandidate,
      reservation,
      64L,
      0L,
    )
  }
  let generation = captured_dag_generation(run)
  let nested = Ref(None)
  // The holding probe is callback-free. Arm last so only settlement observes
  // this callback, and both invocations present the identical notification.
  visit.val = Some(() => {
    let result = commit()
    nested.val = Some((result, @resources.ledger_usage(ledger)))
  })
  let outer = commit()
  let (inner, usage) = nested.val.unwrap()
  assert_true(inner is Ok(_))
  assert_true(visit.val is None)
  assert_true(physical_equal(materialized_task_output(run, 0).unwrap(), output))
  assert_true(captured_task_allocation_matches(run, 0, holding))
  assert_true(@resources.holding_available(ledger, holding))
  assert_false(@resources.reservation_open(reservation))
  assert_eq(@resources.ledger_usage(ledger), usage)
  assert_eq(usage.attempts, 1)
  assert_eq(usage.holdings, 1)
  assert_eq(usage.held_bytes, 64L)
  assert_eq(
    (captured_dag_generation(run), control.remaining),
    (generation + 1, 0),
  )
  assert_true(outer is Err(ForeignCandidate))
  assert_eq(captured_task_control_state(run, hooks), Ok((2, Completed)))
  let boundary = read_captured_task_boundary(run, hooks, Settled)
    .unwrap()
    .unwrap()
  assert_eq(captured_task_boundary_task(boundary), 0)
  assert_eq(captured_task_boundary_generation(boundary), generation + 1)
  let pin = pin_captured_task_output(run, 0, @pipeline.Step(0), 1).unwrap()
  assert_true(
    captured_task_output_pin_matches_committed_relation(run, boundary, pin),
  )
  let schema : @execution.RelationSchemaIdentityLimits = {
    max_fields: 1,
    max_bytes: 64,
    max_nodes: 8,
    max_depth: 4,
  }
  let capacity = captured_sample_prefix_bytes(schema, 512, 32, 8).unwrap()
  let before = @resources.ledger_usage(ledger)
  let interrupted_pin = pin_captured_task_output(run, 0, @pipeline.Step(0), 2).unwrap()
  let released = Ref(false)
  visit.val = Some(() => {
    released.val = release_captured_output_pin(interrupted_pin)
  })
  assert_true(
    materialized_sample_prefix_fixture(
      run, boundary, interrupted_pin, 1, schema, 512, 32, 8,
    )
    is Err(StaleOriginal),
  )
  assert_true(released.val)
  let after_interruption = @resources.ledger_usage(ledger)
  assert_eq(after_interruption.live_reservations, before.live_reservations)
  assert_eq(
    after_interruption.reserved_retention_bytes,
    before.reserved_retention_bytes,
  )
  assert_eq(
    after_interruption.reserved_execution_bytes,
    before.reserved_execution_bytes,
  )
  let fill = fixture_capacity -
    before.reserved_retention_bytes -
    before.held_bytes -
    capacity
  assert_true(fill >= 0L)
  let pressure = @resources.reserve_capacity(ledger, fill + 1L, 0L).unwrap()
  let full = @resources.ledger_usage(ledger)
  assert_true(
    materialized_sample_prefix_fixture(
      run, boundary, pin, 1, schema, 512, 32, 8,
    )
    is Err(Boundary(Resource(RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(ledger), full)
  @resources.settle_capacity(ledger, pressure).unwrap()
  let fit = @resources.reserve_capacity(ledger, fill, 0L).unwrap()
  let exact = @resources.ledger_usage(ledger)
  let sample = materialized_sample_prefix_fixture(
    run, boundary, pin, 1, schema, 512, 32, 8,
  ).unwrap()
  let charged = @resources.ledger_usage(ledger)
  assert_eq(
    charged.reserved_retention_bytes - exact.reserved_retention_bytes,
    capacity,
  )
  assert_eq(
    charged.reserved_execution_bytes - exact.reserved_execution_bytes,
    capacity,
  )
  fn inspect_sample() raise {
    let (document, count, total, committed, attempt, start) = materialized_sample_evidence_fixture(
      run, sample, pin,
    ).unwrap()
    assert_true(@encode.document_bytes(document) <= 512)
    assert_eq((count, total, committed), (1, 1, generation + 1))
    assert_eq((attempt, start), (1L, 2))
  }
  inspect_sample()
  @resources.settle_capacity(ledger, fit).unwrap()
  // A separate Run over the same compiler graph cannot reuse a real pin or
  // its committed generation, even while the original loan remains live.
  assert_false(
    captured_task_output_pin_matches_committed_relation(other, boundary, pin),
  )
  stop_captured_dag(other)
  return_captured_task_boundary(boundary).unwrap()
  // The original commit remains current and the independent Sample lease
  // still owns the encoded payload after the temporary observation returns.
  inspect_sample()
  return_captured_relation_sample_prefix(sample).unwrap()
  assert_true(materialized_sample_evidence_fixture(run, sample, pin) is None)
  let current_boundary = read_captured_task_boundary(run, hooks, Settled)
    .unwrap()
    .unwrap()
  // One Work unit short with the exact same schema, output pin and byte
  // limits. The committed output must survive, and this path yields no prefix.
  let work = charged.planning_work - exact.planning_work
  assert_true(work > 0)
  let budget = @resources.ledger_limits(ledger).planning_work
  let spent = @resources.ledger_usage(ledger).planning_work
  @resources.charge_planning(ledger, budget - spent - work + 1).unwrap()
  let before_work_refusal = @resources.ledger_usage(ledger)
  assert_true(
    materialized_sample_prefix_fixture(
      run, current_boundary, pin, 1, schema, 512, 32, 8,
    )
    is Err(Work(@resources.PlanningLimit)),
  )
  let after_work_refusal = @resources.ledger_usage(ledger)
  assert_eq(
    after_work_refusal.live_reservations,
    before_work_refusal.live_reservations,
  )
  assert_eq(
    after_work_refusal.reserved_retention_bytes,
    before_work_refusal.reserved_retention_bytes,
  )
  assert_eq(
    after_work_refusal.reserved_execution_bytes,
    before_work_refusal.reserved_execution_bytes,
  )
  assert_true(
    captured_task_output_pin_matches_committed_relation(
      run, current_boundary, pin,
    ),
  )
  assert_false(
    captured_task_output_pin_matches_committed_relation(run, boundary, pin),
  )
  assert_true(release_captured_output_pin(pin))
  assert_false(
    captured_task_output_pin_matches_committed_relation(
      run, current_boundary, pin,
    ),
  )
  return_captured_task_boundary(current_boundary).unwrap()
  let target = captured_task_target(run, 0).unwrap()
  assert_true(@resources.holding_available(ledger, holding))
  assert_true(captured_task_output(run, 0, target) is Some(_))
  close_captured_task_output(run, 0)
  assert_true(captured_task_output(run, 0, target) is None)
  assert_false(@resources.holding_available(ledger, holding))
  stop_captured_dag(run)
  refresh_captured_retention(run)
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_false(@resources.holding_available(ledger, holding))
  @resources.cleanup_node_managed_run_admission(admission).unwrap()
}

///|
fn task_completion_join_dependency_program(
  second_rows~ : String = "[{\"n\":2}]",
) -> String {
  let original =
    #|{"version":"actql/0.1","id":"boundary.join-dependencies","stages":[{"id":"first","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]},"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}},{"id":"second","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":__SECOND_ROWS__},"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}},{"id":"joined","inputs":{"a":{"result":{"stage":"first","result":"rows"}},"b":{"result":{"stage":"second","result":"rows"}}},"steps":[{"from":"a","join":{"kind":"inner","with":"b","on":[{"left":"n","right":"n"}],"select":{"n":"left.n"},"max_output_rows":1},"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}},{"id":"other","inputs":{"a":{"result":{"stage":"first","result":"rows"}}},"steps":[{"from":"a","select":["n"],"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}}],"results":{"joined":{"from":{"stage":"joined","result":"rows"}},"other":{"from":{"stage":"other","result":"rows"}}}}
  original.replace(old="__SECOND_ROWS__", new=second_rows)
}

///|
fn retain_completion_receipts_for_fixture(run : CapturedDAG) -> Unit {
  // These proof fixtures use completed VALUES in place of physical Model
  // outputs. Open the same receipt slots as a checked Model dependency.
  for lifetime in run.lifetimes {
    lifetime.completion = Some(pending_captured_task_completion)
  }
}

///|
test "completed JOIN keeps both exact producer ports through the same proof" {
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let graph = task_completion_fixture_graph(
    program=task_completion_join_dependency_program(),
    stages=4,
  )
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 4,
    holdings: 4,
    transfer_bytes: 4096L,
    retained_bytes: 262144L,
    execution_bytes: 262144L,
  }).unwrap()
  let run = open_source_free_dag(graph, ledger).unwrap()
  retain_completion_receipts_for_fixture(run)
  let target = @pipeline.Step(0)
  let commit = (task, output) => {
    let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
    let holding = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
    @resources.consume_reserved_attempt(ledger, reservation).unwrap()
    commit_materialized_task_output(
      run,
      task,
      output,
      holding,
      ForeignCandidate,
      reservation,
      64L,
      0L,
    ).unwrap()
  }
  let first = task_completion_fixture_output(load, graph)
  let second = @execution.completed_output(
    task_completion_fixture_sequence(load, graph, 1, [], [target]),
    target,
  ).unwrap()
  commit(0, first)
  commit(1, second)
  let last = graph_data_count(graph) - 1
  assert_false(captured_completion_derives_from(run, 2, 0, first, last, 1, 4))
  let left = captured_task_input(run, 2, 16, 4096).unwrap()
  let right = captured_task_input(run, 2, 16, 4096, input_index=1).unwrap()
  let output = @execution.completed_output(
    task_completion_fixture_sequence(load, graph, 2, [left, right], [target]),
    target,
  ).unwrap()
  commit(2, output)
  assert_eq(@execution.completed_row_count(output), 1)
  assert_true(captured_completion_derives_from(run, 2, 0, first, last, 1, 4))
  assert_true(captured_completion_derives_from(run, 2, 1, second, last, 1, 4))
  assert_false(captured_completion_derives_from(run, 2, 0, second, last, 1, 4))
  assert_false(captured_completion_derives_from(run, 2, 0, output, last, 1, 4))
  assert_true(run.inputs[2].all(input => input is None))
  let observations = Ref(0)
  let expired = @execution.restrict_completed_output(second, () => {
    observations.val += 1
    false
  })
  // Committed input evidence remains after clearing the temporary input slots.
  // Comparing immutable occurrences borrows no availability callback.
  assert_true(captured_completion_derives_from(run, 2, 1, expired, last, 1, 4))
  assert_eq(observations.val, 0)
  assert_false(@execution.completed_output_available(expired))
  assert_eq(observations.val, 1)
  assert_false(captured_completion_derives_from(run, 2, 1, second, last, 0, 4))
  assert_false(captured_completion_derives_from(run, 2, 1, second, last, 1, 1))
  assert_true(retire_captured_task_outputs(run))
  assert_false(captured_completion_derives_from(run, 2, 1, second, last, 1, 4))
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
let task_completion_same_unit_join_program =
  #|{"version":"actql/0.1","id":"boundary.ready-operation-lineage","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]},"as":"a"},{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]},"as":"b"},{"from":"a","join":{"kind":"inner","with":"b","on":[{"left":"n","right":"n"}],"select":{"n":"left.n"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["n"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}

///|
test "ready and active operations prove model lineage from the exact DAG ports" {
  let program = task_completion_same_unit_join_program
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let graph = task_completion_fixture_graph(program~, tasks=Some(3))
  assert_eq(graph_task_selected_step(graph, 2), Some(2))
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 3,
    holdings: 3,
    transfer_bytes: 4096L,
    retained_bytes: 262144L,
    execution_bytes: 262144L,
  }).unwrap()
  let run = open_source_free_dag(graph, ledger).unwrap()
  retain_completion_receipts_for_fixture(run)
  let targets = [@pipeline.Step(0), @pipeline.Step(1)]
  let completion = task_completion_fixture_sequence(load, graph, 0, [], targets)
  // The two producer ports contain equal rows and share the same execution.
  // The DAG must still distinguish the exact output target for each port.
  let outputs = targets.map(target => {
    @execution.completed_output(completion, target).unwrap()
  })
  let foreign_graph = task_completion_fixture_graph(program~, tasks=Some(3))
  let foreign_completion = task_completion_fixture_sequence(
    load,
    foreign_graph,
    0,
    [],
    targets,
  )
  let foreign = @execution.completed_output(foreign_completion, targets[0]).unwrap()
  for task, output in outputs {
    let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
    let holding = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
    @resources.consume_reserved_attempt(ledger, reservation).unwrap()
    commit_materialized_task_output(
      run,
      task,
      output,
      holding,
      ForeignCandidate,
      reservation,
      64L,
      0L,
    ).unwrap()
  }
  let proves = (slot, source, task, original, work) => {
    captured_operation_input_matches_model(
      run,
      graph,
      2,
      (2, slot),
      source,
      task,
      original,
      2,
      work,
    )
  }
  let first = @execution.completed_output_original_occurrence(outputs[0])
  let second = @execution.completed_output_original_occurrence(outputs[1])
  assert_eq(next_captured_task(run), Some(2))
  assert_true(run.running is None)
  assert_false(proves(0, first, 0, outputs[0], 8))
  let left = captured_task_input(run, 2, 16, 4096, input_index=0).unwrap()
  assert_true(
    proves(
      0,
      @execution.producer_read_source_occurrence(left),
      0,
      outputs[0],
      8,
    ),
  )
  assert_false(proves(0, second, 1, outputs[1], 8))
  assert_false(proves(0, first, 0, outputs[1], 8))
  assert_false(proves(1, first, 0, outputs[0], 8))
  let right = captured_task_input(run, 2, 16, 4096, input_index=1).unwrap()
  assert_true(
    proves(
      1,
      @execution.producer_read_source_occurrence(right),
      1,
      outputs[1],
      8,
    ),
  )
  assert_false(proves(1, second, 1, outputs[1], 0))
  let check_originals = () => {
    assert_true(proves(0, first, 0, outputs[0], 8))
    assert_true(proves(1, second, 1, outputs[1], 8))
    assert_false(proves(0, first, 0, foreign, 8))
    assert_false(proves(0, second, 1, outputs[1], 8))
    assert_false(proves(0, first, 0, outputs[1], 8))
    assert_false(
      captured_operation_input_matches_model(
        run,
        foreign_graph,
        2,
        (2, 0),
        first,
        0,
        outputs[0],
        2,
        8,
      ),
    )
  }
  check_originals()
  let reservation = @resources.reserve_attempt(ledger, 0L, 0L, 0L).unwrap()
  @resources.consume_reserved_attempt(ledger, reservation).unwrap()
  // Register the checked fixture inputs at the scheduler boundary. No
  // physical provider is needed to exercise the active-input proof.
  let execution = register_captured_managed_execution(
    run,
    2,
    "lineage-fixture",
    reservation,
    0L,
    [left, right].map(@execution.ordinary_relation_input_binding),
    [],
    {
      cancel: () => (),
      dispose: () => (),
      settled: () => (),
      retention_released: () => true,
      scratch_released: () => true,
      released: () => (),
      ready: () => Ok(()),
    },
    () => Ok(0L),
  )
  assert_true(run.running is Some((2, _)))
  check_originals()
  close_task_execution(run, execution)
  settle_task_execution(run, execution, true).unwrap()
  assert_true(retire_captured_task_outputs(run))
  assert_false(proves(0, first, 0, outputs[0], 8))
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
test "one completed Unit Result authenticates both joined ports within its full task inventory" {
  let program =
    #|{"version":"actql/0.1","id":"boundary.unit-result-lineage","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]},"as":"a"},{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":2}]},"as":"b"},{"from":"a","select":["n"],"as":"left_rows"},{"from":"b","select":["n"],"as":"right_rows"},{"from":"left_rows","join":{"kind":"inner","with":"right_rows","on":[{"left":"n","right":"n"}],"select":{"left_n":"left.n","right_n":"right.n"}},"as":"joined"},{"from":"joined","select":["left_n","right_n"],"as":"answer_rows"}],"results":{"rows":{"from":"answer_rows","fields":["left_n","right_n"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let graph = task_completion_fixture_graph(program~, tasks=Some(6))
  assert_eq(graph_task_count(graph), 6)
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 6,
    holdings: 6,
    transfer_bytes: 4096L,
    retained_bytes: 262144L,
    execution_bytes: 262144L,
  }).unwrap()
  let run = open_source_free_dag(graph, ledger).unwrap()
  retain_completion_receipts_for_fixture(run)
  let targets = Array::makei(6, task => @pipeline.Step(task))
  let completion = task_completion_fixture_sequence(load, graph, 0, [], targets)
  let outputs = targets.map(target => {
    @execution.completed_output(completion, target).unwrap()
  })
  let commit = fn(task, output) raise {
    let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
    let holding = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
    @resources.consume_reserved_attempt(ledger, reservation).unwrap()
    match
      commit_materialized_task_output(
        run,
        task,
        output,
        holding,
        ForeignCandidate,
        reservation,
        64L,
        0L,
      ) {
      Ok(_) => ()
      Err(_) =>
        fail(
          "Fixture could not commit the checked output of task " +
          task.to_string(),
        )
    }
  }
  commit(0, outputs[0])
  commit(1, outputs[1])
  let originals = [(0, outputs[0]), (1, outputs[1])]
  assert_false(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, originals),
  )
  for task in 2..<6 {
    let inputs = [captured_task_input(run, task, 16, 4096).unwrap()]
    if task == 4 {
      inputs.push(
        captured_task_input(run, task, 16, 4096, input_index=1).unwrap(),
      )
    }
    // Seal the reads from the checked receiving ports on the output evaluated
    // by the fixture. Evaluation of the whole stage has no physical read
    // occurrences at its individual task boundaries.
    guard graph_task_selected_step(graph, task) is Some(step) &&
      @execution.anchor_completed_output_operation_inputs(
        outputs[task],
        step,
        inputs,
      )
      is Some(output) else {
      fail(
        "Fixture could not anchor the checked inputs of task " +
        task.to_string(),
      )
    }
    commit(task, output)
  }
  let slots = captured_model_unit_result_proof_task_slots(run, 0).unwrap()
  assert_eq(slots, 6)
  assert_true(
    captured_model_unit_outputs_fit_committed_result(
      run, 0, 5, originals, slots,
    ),
  )
  assert_false(
    captured_model_unit_outputs_fit_committed_result(
      run,
      0,
      5,
      originals,
      slots - 1,
    ),
  )
  assert_true(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, [
      (1, outputs[1]),
      (0, outputs[0]),
    ]),
  )
  assert_false(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, [
      (0, outputs[0]),
      (1, outputs[0]),
    ]),
  )
  let denied = @execution.restrict_completed_output(outputs[1], () => false)
  let revoked = [(0, outputs[0]), (1, denied)]
  assert_true(
    captured_model_unit_outputs_match_committed_result(run, 0, 0, revoked),
  )
  assert_false(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, revoked),
  )
  let original = run.lifetimes[4].completion.unwrap()
  run.lifetimes[4].completion = Some({ ..original, committed_inputs: Some(1), })
  assert_false(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, originals),
  )
  run.lifetimes[4].completion = Some(original)
  assert_true(retire_captured_task_outputs(run))
  assert_false(
    captured_model_unit_outputs_match_committed_result(run, 0, 5, originals),
  )
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
test "retained JOIN observes each original producer's measured input bytes" {
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let program = task_completion_join_dependency_program(
    second_rows="[{\"n\":2},{\"n\":12345}]",
  )
  let graph = task_completion_fixture_graph(program~, stages=4)
  let target = @pipeline.Step(0)
  let left = task_completion_fixture_output(load, graph)
  let right = @execution.completed_output(
    task_completion_fixture_sequence(load, graph, 1, [], [target]),
    target,
  ).unwrap()
  let receiving = @resources.create_ledger({
    planning_work: 10000,
    attempts: 4,
    holdings: 4,
    transfer_bytes: 4096L,
    retained_bytes: 262144L,
    execution_bytes: 262144L,
  }).unwrap()
  let projection = prepare_retained_task_projection(graph, 2).unwrap()
  let wire_bytes = fn(output : @execution.CompletedOutput) {
    let mut bytes = 0
    for row in 0..<@execution.completed_row_count(output) {
      let wire = @execution.completed_output_row_wire(
        output, row, 4096, 128, 12,
      ).unwrap()
      bytes += @utf8.encode(wire).length()
    }
    bytes
  }
  let sizes = [wire_bytes(left), wire_bytes(right)]
  assert_eq(@execution.completed_row_count(left), 1)
  assert_eq(@execution.completed_row_count(right), 2)
  assert_true(sizes[0] < sizes[1])
  assert_true(
    open_retained_task_inputs_dag(
      projection,
      [(right, Some(sizes[1])), (left, Some(sizes[0]))],
      receiving,
    )
    is Err(ForeignCapture),
  )
  assert_true(
    open_retained_task_inputs_dag(
      projection,
      [(left, Some(sizes[0])), (right, Some(-1))],
      receiving,
    )
    is Err(ForeignCapture),
  )
  let run = open_retained_task_inputs_dag(
    projection,
    [(left, Some(sizes[0])), (right, Some(sizes[1]))],
    receiving,
  ).unwrap()
  assert_eq(next_captured_task(run), Some(2))
  for task in 0..<2 {
    let measured = captured_execution_input_statistics(run, task).unwrap()
    assert_eq(
      (measured.rows, measured.canonical_wire_bytes),
      (task + 1, sizes[task]),
    )
    assert_eq(
      graph_task_original_index(captured_dag_graph(run), task),
      Some(task),
    )
  }
  assert_true(captured_execution_input_statistics(run, 2) is None)
  let different_observation = open_retained_task_inputs_dag(
    projection,
    [(left, None), (right, Some(sizes[1]))],
    receiving,
  ).unwrap()
  assert_true(
    captured_execution_input_statistics(different_observation, 0) is None,
  )
  assert_eq(
    captured_execution_input_statistics(different_observation, 1).unwrap().canonical_wire_bytes,
    sizes[1],
  )
  assert_eq(@resources.ledger_usage(receiving).attempts, 0)
  stop_captured_dag(run)
  assert_true(captured_execution_input_statistics(run, 1) is None)
}

///|
test "the projected Task keeps the checked output obligation to its omitted consumer" {
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let extra =
    #|,{"id":"downstream","inputs":{"source":{"result":{"stage":"joined","result":"rows"}}},"steps":[{"from":"source","select":["n"],"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}}],"results":{"downstream":{"from":{"stage":"downstream","result":"rows"}},
  let root_results =
    #|],"results":{"joined":
  let first_result =
    #|"joined":
  let program = task_completion_join_dependency_program().replace(
    old=root_results,
    new=extra + first_result,
  )
  let graph = task_completion_fixture_graph(program~, stages=5)
  let projection = prepare_retained_task_projection(graph, 2).unwrap()
  let left = task_completion_fixture_output(load, graph)
  let target = @pipeline.Step(0)
  let right = @execution.completed_output(
    task_completion_fixture_sequence(load, graph, 1, [], [target]),
    target,
  ).unwrap()
  let receiving = @resources.create_ledger({
    planning_work: 10000,
    attempts: 4,
    holdings: 4,
    transfer_bytes: 4096L,
    retained_bytes: 262144L,
    execution_bytes: 262144L,
  }).unwrap()
  let run = open_retained_task_inputs_dag(
    projection,
    [(left, None), (right, None)],
    receiving,
  ).unwrap()
  defer stop_captured_dag(run)
  let original = checked_process_task_managed_obligations(graph, 2, 1).unwrap()
  let projected = checked_process_task_managed_obligations(
    captured_dag_graph(run),
    2,
    1,
  ).unwrap()
  assert_true(@execution.managed_obligations_retain_source(original))
  assert_false(@execution.managed_obligations_retain_source(projected))
  let actual = captured_next_managed_obligations(run, 1).unwrap()
  assert_eq(
    @execution.managed_obligations_cid(actual).unwrap(),
    @execution.managed_obligations_cid(original).unwrap(),
  )
}

///|
test "paused dependency rejects the different raw Input of its computed producer" {
  let producer_stages =
    #|{"version":"actql/0.1","id":"boundary.original-dependency","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":0},{"n":2}]},"as":"data"}],"results":{"rows":{"from":"data","fields":["n"]}}},{"id":"mixed","inputs":{"source":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"source","take":{"count":1,"offset":1},"as":"subset"}],"results":{"raw":{"from":"source","fields":["n"]},"computed":{"from":"subset","fields":["n"]}}}
  let raw_stage =
    #|,{"id":"raw_reader","inputs":{"source":{"result":{"stage":"mixed","result":"raw"}}},"steps":[{"from":"source","select":["n"],"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}}
  let computed_stage =
    #|,{"id":"computed_reader","inputs":{"source":{"result":{"stage":"mixed","result":"computed"}}},"steps":[{"from":"source","select":["n"],"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}}
  let computed_result =
    #|],"results":{"computed":{"from":{"stage":"computed_reader","result":"rows"}}
  let raw_result =
    #|,"raw":{"from":{"stage":"raw_reader","result":"rows"}}
  let mixed_graph = task_completion_fixture_graph(
    program=producer_stages +
      raw_stage +
      computed_stage +
      computed_result +
      raw_result +
      "}}",
    stages=4,
  )
  assert_eq(checked_task_control_entry_boundary_issue(mixed_graph), None)
  assert_eq(graph_data_count(mixed_graph), 3)
  let raw_edge = graph_data_at(mixed_graph, 1).unwrap()
  let good_edge = graph_data_at(mixed_graph, 2).unwrap()
  assert_eq(
    (raw_edge.producer, raw_edge.consumer, raw_edge.input, raw_edge.target),
    (1, 2, 0, @pipeline.Input(0)),
  )
  assert_eq(
    (good_edge.producer, good_edge.consumer, good_edge.input, good_edge.target),
    (1, 3, 0, @pipeline.Step(0)),
  )
  let load = task_completion_fixture_require(task_completion_fixture_url())
  let mixed_seed = task_completion_fixture_output(load, mixed_graph)
  let binding = @execution.bind_completed_input(
    graph_task_owner(mixed_graph, 1).unwrap(),
    0,
    graph_task_owner(mixed_graph, 0).unwrap(),
    mixed_seed,
  ).unwrap()
  let raw_producer = @execution.prepare_producer_read(
    graph_task_owner(mixed_graph, 1).unwrap(),
    binding,
    10000,
    4096,
  ).unwrap()
  let mixed = task_completion_fixture_sequence(
    load,
    mixed_graph,
    1,
    [raw_producer],
    [@pipeline.Input(0), @pipeline.Step(0)],
  )
  let raw = @execution.completed_output(mixed, @pipeline.Input(0)).unwrap()
  let computed = @execution.completed_output(mixed, @pipeline.Step(0)).unwrap()
  assert_eq(@execution.completed_column_name(raw, 0), Some("n"))
  assert_eq(@execution.completed_column_name(computed, 0), Some("n"))
  assert_eq(@execution.completed_row_count(raw), 2)
  assert_eq(@execution.completed_row_count(computed), 1)
  assert_true(@execution.completed_cell(raw, 0, 0) is Some(Number(0.0)))
  assert_true(@execution.completed_cell(computed, 0, 0) is Some(Number(2.0)))
  assert_false(@execution.completed_output_same_occurrence(raw, computed))
  assert_true(
    paused_dependency_target(mixed_graph, raw_edge)
    is Err(DependencyUnavailable(UnsupportedGraph)),
  )
  assert_eq(
    paused_dependency_target(mixed_graph, good_edge).unwrap().target,
    good_edge.target,
  )
  // A separately checked graph has two independent producers for Join and
  // another unfinished consumer of the earlier output. Both sources have the
  // same type and value; their own commits still have different coordinates.
  let graph = task_completion_fixture_graph(
    program=task_completion_join_dependency_program(),
    stages=4,
  )
  let original = task_completion_fixture_original(load, graph, 262144L, () => ())
  let admission = @resources.prepare_node_managed_run_admission(original, graph).unwrap()
  let ledger = @resources.start_node_managed_run_admission(admission).unwrap()
  let run = open_source_free_dag(graph, ledger).unwrap()
  let hooks = prepare_captured_task_boundary_hooks(
    run,
    graph,
    captured_dag_strategy_revision(run),
  ).unwrap()
  let account = @authorization.admit_account_configuration({
    account_id: "local",
    entries: [
      {
        entry_id: "debug",
        outcome: Allow,
        scope: {
          principal: All,
          connection: All,
          resource: All,
          operation: AnyOf(["pause", "resume"]),
        },
        exclusions: [],
      },
    ],
    bootstrap: None,
  }).unwrap()
  let subject = "sha256:" + "c".repeat(64)
  let context = "sha256:" + "d".repeat(64)
  let pause : @authorization.AccessTuple = {
    principal: "user",
    connection: "local",
    resource: "runs",
    operation: "pause",
  }
  let permit = tuple => {
    @authorization.bind_dispatch_authorization(
      account,
      tuple,
      Activation,
      subject,
      context,
    ).unwrap()
  }
  prepare_captured_task_control(
    run,
    hooks,
    permit(pause),
    account,
    pause,
    subject,
    context,
  ).unwrap()
  let resume_tuple = { ..pause, operation: "resume", }
  // The three authored imports yield three data and three control edges.
  // Four task slots and the selected coordinate complete this Work quote.
  assert_eq(graph_data_count(graph), 3)
  assert_eq(graph_control_count(graph), 3)
  let breakpoint_work = 1 + 4 + 3 + 3
  let short_original = task_completion_fixture_original(load, graph, 262144L, () => {
    ()
  })
  let short_admission = @resources.prepare_node_managed_run_admission(
    short_original, graph,
  ).unwrap()
  let short_ledger = @resources.start_node_managed_run_admission(
    short_admission,
  ).unwrap()
  let short_run = open_source_free_dag(graph, short_ledger).unwrap()
  let short_hooks = prepare_captured_task_boundary_hooks(
    short_run,
    graph,
    captured_dag_strategy_revision(short_run),
  ).unwrap()
  prepare_captured_task_control(
    short_run,
    short_hooks,
    permit(pause),
    account,
    pause,
    subject,
    context,
  ).unwrap()
  let headroom = @resources.ledger_limits(short_ledger).planning_work -
    @resources.ledger_usage(short_ledger).planning_work
  @resources.charge_planning(short_ledger, headroom - breakpoint_work + 1).unwrap()
  let before_short = @resources.ledger_usage(short_ledger)
  assert_eq(
    command_captured_task_control(
      short_run,
      short_hooks,
      0,
      ResumeBefore(2, 0),
      permit(resume_tuple),
      account,
      resume_tuple,
      subject,
      context,
      acknowledge_breakpoint=() => true,
    ),
    Err(Resource(@resources.PlanningLimit)),
  )
  assert_eq(
    captured_task_control_state(short_run, short_hooks),
    Ok((0, Paused)),
  )
  assert_eq(next_captured_task(short_run), None)
  assert_eq(@resources.ledger_usage(short_ledger), before_short)
  stop_captured_dag(short_run)
  assert_eq(@resources.ledger_usage(short_ledger).live_reservations, 0)

  let step = revision => {
    command_captured_task_control(
      run,
      hooks,
      revision,
      ResumeStep,
      permit(resume_tuple),
      account,
      resume_tuple,
      subject,
      context,
    ).unwrap()
  }
  let commit = (task, output) => {
    let reservation = @resources.reserve_attempt(ledger, 0L, 64L, 32L).unwrap()
    let holding = @resources.retain_allocation(ledger, reservation, 64L).unwrap()
    @resources.consume_reserved_attempt(ledger, reservation).unwrap()
    commit_materialized_task_output(
      run,
      task,
      output,
      holding,
      ForeignCandidate,
      reservation,
      64L,
      0L,
    ).unwrap()
  }
  acknowledge_captured_relation_sample_start(run, hooks, subject, context, 3).unwrap()
  let unused = @resources.reserve_attempt(ledger, 0L, 0L, 0L).unwrap()
  @resources.consume_reserved_attempt(ledger, unused).unwrap()
  @resources.settle_reservation(ledger, unused).unwrap()
  step(0)
  let first = task_completion_fixture_output(load, graph)
  commit(0, first)
  // The fixture has four Units, four Tasks and three edges of each
  // kind. The read visits only future independently stoppable coordinates.
  let read_work = 1 + 4 + 3 * 4 + 3 + 3
  let generation = captured_dag_generation(run)
  let targets : Array[(Int32, Int32)] = []
  let visit = (next, target) => {
    targets.push((next, target))
    true
  }
  let before_read = @resources.ledger_usage(ledger)
  assert_eq(
    visit_captured_task_breakpoint_targets(
      run,
      hooks,
      2,
      generation,
      read_work - 1,
      visit,
    ),
    Err(Resource(@resources.PlanningLimit)),
  )
  assert_eq(
    visit_captured_task_breakpoint_targets(
      run,
      hooks,
      2,
      generation - 1,
      read_work,
      visit,
    ),
    Err(StaleRevision),
  )
  assert_true(targets.is_empty())
  visit_captured_task_breakpoint_targets(
    run, hooks, 2, generation, read_work, visit,
  ).unwrap()
  assert_eq(targets, [(1, 2), (1, 3)])
  let visits_before_refusal = Ref(0)
  assert_eq(
    visit_captured_task_breakpoint_targets(
      run,
      hooks,
      2,
      generation,
      read_work,
      (_, _) => {
        visits_before_refusal.val += 1
        false
      },
    ),
    Err(StaleRevision),
  )
  assert_eq(visits_before_refusal.val, 1)
  assert_eq(@resources.ledger_usage(ledger), before_read)
  assert_eq(captured_task_control_state(run, hooks), Ok((2, Paused)))
  let resume_before = (revision, stage, operation, acknowledge) => {
    command_captured_task_control(
      run,
      hooks,
      revision,
      ResumeBefore(stage, operation),
      permit(resume_tuple),
      account,
      resume_tuple,
      subject,
      context,
      acknowledge_breakpoint=acknowledge,
    )
  }
  let before_refusal = @resources.ledger_usage(ledger)
  assert_eq(resume_before(2, 7, 0, () => true), Err(BoundaryUnavailable(-1)))
  assert_eq(resume_before(1, 2, 0, () => true), Err(StaleRevision))
  assert_eq(resume_before(2, 1, 0, () => true), Err(BoundaryUnavailable(1)))
  assert_eq(
    command_captured_task_control(
      run,
      hooks,
      2,
      ResumeBefore(2, 0),
      permit(resume_tuple),
      account,
      resume_tuple,
      subject,
      context,
    ),
    Err(InvalidTransition),
  )
  assert_eq(@resources.ledger_usage(ledger), before_refusal)
  assert_eq(resume_before(2, 2, 0, () => false), Err(InvalidTransition))
  assert_eq(captured_task_control_state(run, hooks), Ok((2, Paused)))
  assert_eq(next_captured_task(run), None)
  let before_breakpoint = @resources.ledger_usage(ledger)
  assert_eq(before_breakpoint.attempts, before_refusal.attempts)
  assert_eq(
    before_breakpoint.planning_work - before_refusal.planning_work,
    breakpoint_work,
  )
  resume_before(2, 2, 0, () => true).unwrap()
  let armed = @resources.ledger_usage(ledger)
  assert_eq(
    armed.planning_work - before_breakpoint.planning_work,
    breakpoint_work,
  )
  assert_eq(armed.attempts, before_breakpoint.attempts)
  assert_eq(
    captured_task_control_state(run, hooks),
    Ok((3, RunningToBreakpoint(2))),
  )
  assert_eq(next_captured_task(run), Some(1))
  let second = task_completion_fixture_sequence(load, graph, 1, [], [
    @pipeline.Step(0),
  ])
  let second_output = @execution.completed_output(second, @pipeline.Step(0)).unwrap()
  commit(1, second_output)
  assert_eq(captured_task_control_state(run, hooks), Ok((4, Paused)))
  assert_eq(@resources.ledger_usage(ledger).attempts, armed.attempts + 1)
  assert_false(captured_task_completed(run, 2))
  assert_eq(next_captured_task(run), None)
  assert_true(
    authorize_captured_task_activation(run, 2, task_activation_covered())
    is Err(NotReady),
  )
  assert_false(captured_task_activation_granted(run, 2))
  let source = read_captured_task_boundary(run, hooks, Settled)
    .unwrap()
    .unwrap()
  let visits = Ref(0)
  let received = Ref(None)
  let shape = Ref(None)
  let saved : Ref[CapturedPausedMaterializedDependency?] = Ref(None)
  let visit = (_, scope) => {
    visits.val += 1
    shape.val = captured_paused_materialized_dependency_shape(scope)
    received.val = Some(
      read_captured_paused_materialized_dependency_cell(scope, 0, 0),
    )
    saved.val = Some(scope)
  }
  let generation = captured_task_boundary_generation(source)
  assert_eq(
    captured_task_control_paused_task(run, hooks),
    Ok((4, 1, Some(2), generation)),
  )
  let first_edge = graph_data_at(graph, 0).unwrap()
  let next_edge = graph_data_at(graph, 1).unwrap()
  let other_edge = graph_data_at(graph, 2).unwrap()
  assert_eq((first_edge.producer, first_edge.consumer), (0, 2))
  assert_eq((next_edge.producer, next_edge.consumer), (1, 2))
  assert_eq((other_edge.producer, other_edge.consumer), (0, 3))
  assert_true(!captured_task_completed(run, other_edge.consumer))
  let (left, left_start, left_generation, left_attempt) = captured_paused_next_sample_dependency(
    run, hooks, 4, generation, 0,
  ).unwrap()
  let (right, right_start, right_generation, right_attempt) = captured_paused_next_sample_dependency(
    run, hooks, 4, generation, 1,
  ).unwrap()
  assert_eq(
    (left.producer, left_start, left_generation, left_attempt),
    (0, 3, generation - 1, 2),
  )
  assert_eq(
    (right.producer, right_start, right_generation, right_attempt),
    (1, 3, generation, 3),
  )
  // The two checked logical input ordinals resolve distinct Stage inputs.
  for index in 0..<2 {
    let (selected, selected_start, producer_generation, producer_attempt) = captured_paused_next_sample_input(
      run, hooks, 4, generation, index, 256,
    ).unwrap()
    assert_eq((selected.producer, selected.consumer), (index, 2))
    assert_eq(
      (selected_start, producer_generation, producer_attempt),
      (3, generation - 1 + index, 2 + index),
    )
  }
  assert_true(
    captured_paused_next_sample_input(run, hooks, 4, generation, 2, 256)
    is Err(InvalidDependency),
  )
  assert_true(
    captured_paused_next_sample_input(run, hooks, 4, generation, 0, 1)
    is Err(InputWorkLimit),
  )
  let observed : Array[(Int32, Int32, Int32, Int32, Int32, Int32)] = []
  let before_batch = @resources.ledger_usage(ledger)
  let funded = Ref(true)
  let collect_input = (ordinal, edge : @graph.DataEdge, start, made, attempt) => {
    funded.val = funded.val &&
      @resources.ledger_usage(ledger).reserved_execution_bytes >
      before_batch.reserved_execution_bytes
    observed.push((ordinal, edge.consumer, edge.producer, start, made, attempt))
  }
  assert_true(
    visit_captured_paused_next_sample_inputs(
      run,
      hooks,
      4,
      generation - 1,
      256,
      collect_input,
    )
    is Err(Boundary(StaleBoundary)),
  )
  assert_true(
    visit_captured_paused_next_sample_inputs(
      run, hooks, 4, generation, 1, collect_input,
    )
    is Err(InputWorkLimit),
  )
  assert_true(observed.is_empty())
  assert_eq(
    @resources.ledger_usage(ledger).planning_work,
    before_batch.planning_work,
  )
  visit_captured_paused_next_sample_inputs(
    run, hooks, 4, generation, 256, collect_input,
  ).unwrap()
  assert_true(funded.val)
  assert_eq(observed, [
    (0, 2, 0, 3, generation - 1, 2),
    (1, 2, 1, 3, generation, 3),
  ])
  let after_batch = @resources.ledger_usage(ledger)
  assert_eq(
    after_batch.reserved_execution_bytes,
    before_batch.reserved_execution_bytes,
  )
  assert_eq(
    after_batch.reserved_retention_bytes,
    before_batch.reserved_retention_bytes,
  )
  let edges = graph_data_count(graph)
  assert_eq(
    after_batch.planning_work - before_batch.planning_work,
    graph_task_count(graph) * (edges + graph_control_count(graph) + 2) +
    4 * edges +
    6 * 2,
  )
  assert_true(
    captured_paused_next_sample_dependency(run, hooks, 4, generation, 2)
    is Err(InvalidDependency),
  )
  assert_true(
    captured_paused_next_sample_dependency(run, hooks, 4, generation - 1, 0)
    is Err(Boundary(StaleBoundary)),
  )
  assert_true(
    with_captured_paused_materialized_dependency(run, source, 4, 2, 1, visit)
    is Err(InvalidDependency),
  )
  assert_eq(visits.val, 0)
  let before = @resources.ledger_usage(ledger)
  // One full original read fork plus the fixed scoped cell reader.
  let quote = 10L * 16L + 13L * 8L + 19L * 8L + 24L * 16L + 60L * 8L + 32L * 8L
  let blocker = @resources.reserve_capacity(
    ledger,
    @resources.ledger_limits(ledger).retained_bytes -
    before.held_bytes -
    before.reserved_retention_bytes -
    quote +
    1L,
    0L,
  ).unwrap()
  assert_true(
    with_captured_paused_materialized_dependency(run, source, 4, 1, 1, visit)
    is Err(Boundary(Resource(RetentionLimit))),
  )
  @resources.settle_capacity(ledger, blocker).unwrap()
  assert_eq(visits.val, 0)
  assert_true(
    with_captured_paused_materialized_dependency(run, source, 3, 1, 1, visit)
    is Err(Boundary(StaleBoundary)),
  )
  with_captured_paused_materialized_dependency(run, source, 4, 1, 1, visit).unwrap()
  assert_eq(visits.val, 1)
  assert_eq(shape.val, Some((1, 1)))
  assert_true(received.val is Some(Ok(Some(Number(2.0)))))
  assert_eq(
    captured_paused_materialized_dependency_shape(saved.val.unwrap()),
    None,
  )
  assert_true(
    read_captured_paused_materialized_dependency_cell(saved.val.unwrap(), 0, 0)
    is Err(Boundary(StaleBoundary)),
  )
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(after.attempts, before.attempts)
  assert_true(next_captured_task(run) is None)
  return_captured_task_boundary(source).unwrap()
  step(4)
  assert_true(
    captured_paused_next_sample_dependency(run, hooks, 4, generation, 0)
    is Err(Boundary(StaleBoundary)),
  )
  stop_captured_dag(run)
  close_captured_task_output(run, 1)
  close_captured_task_output(run, 0)
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.held_bytes, 0L)

  // The retained cut corresponds to the actual two commits and settled
  // original accounting. A new receiving Run must not debit either again.
  let saved_ledger = @resources.capture_quiescent_ledger_state(ledger).unwrap()
  let reopened = task_completion_fixture_original(load, graph, 262144L, () => ())
  let admission = @resources.prepare_node_managed_run_admission(reopened, graph).unwrap()
  let receiving = @resources.restore_node_managed_run_admission(
    admission, graph, saved_ledger,
  ).unwrap()
  let continued = open_source_free_dag(graph, receiving).unwrap()
  let restored_hooks = prepare_captured_task_boundary_hooks(
    continued,
    graph,
    captured_dag_strategy_revision(continued),
  ).unwrap()
  prepare_captured_task_control(
    continued,
    restored_hooks,
    permit(pause),
    account,
    pause,
    subject,
    context,
  ).unwrap()
  let release_ready = Ref(false)
  let returned = Ref(0)
  let release = () => {
    if !release_ready.val {
      return false
    }
    returned.val += 1
    true
  }
  let completed : ReadOnlyArray[RestoredTaskOccurrence] = [
    {
      task: 0,
      generation: 1,
      attempt: 2,
      output: Some(first),
      retire: Some(release),
    },
    {
      task: 1,
      generation: 2,
      attempt: 3,
      output: Some(second_output),
      retire: Some(release),
    },
  ]
  let cut : RestoredTaskCut = {
    start_revision: 3,
    control_revision: 4,
    generation: 2,
    completed_task: 1,
    next_task: 2,
    completed,
  }
  let bytes = restored_task_cut_backing(graph_task_count(graph))
  let short = @resources.reserve_capacity(receiving, bytes - 1L, bytes).unwrap()
  assert_eq(
    restore_captured_task_cut(continued, restored_hooks, cut, short, () => true),
    Err(OutputCapacity),
  )
  @resources.settle_capacity(receiving, short).unwrap()
  let backing = @resources.reserve_capacity(receiving, bytes, bytes).unwrap()
  assert_eq(
    restore_captured_task_cut(
      continued,
      restored_hooks,
      { ..cut, next_task: 3, },
      backing,
      () => true,
    ),
    Err(InvalidCut),
  )
  let misbound : ReadOnlyArray[RestoredTaskOccurrence] = [
    { ..completed[0], output: Some(second_output), },
    completed[1],
  ]
  assert_eq(
    restore_captured_task_cut(
      continued,
      restored_hooks,
      { ..cut, completed: misbound, },
      backing,
      () => true,
    ),
    Err(MissingOutput(0)),
  )
  let repeated_attempt : ReadOnlyArray[RestoredTaskOccurrence] = [
    completed[0],
    { ..completed[1], attempt: 2, },
  ]
  assert_eq(
    restore_captured_task_cut(
      continued,
      restored_hooks,
      { ..cut, completed: repeated_attempt, },
      backing,
      () => true,
    ),
    Err(InvalidCut),
  )
  let missing : ReadOnlyArray[RestoredTaskOccurrence] = [
    { ..completed[0], output: None, },
    completed[1],
  ]
  assert_eq(
    restore_captured_task_cut(
      continued,
      restored_hooks,
      { ..cut, completed: missing, },
      backing,
      () => true,
    ),
    Err(MissingOutput(0)),
  )
  let calls = Ref(0)
  assert_eq(
    restore_captured_task_cut(continued, restored_hooks, cut, backing, () => {
      calls.val += 1
      calls.val == 1
    }),
    Err(StalePause),
  )
  assert_eq(calls.val, 2)
  assert_eq(captured_dag_generation(continued), 0)
  assert_false(captured_task_completed(continued, 0))
  assert_false(captured_task_completed(continued, 1))
  restore_captured_task_cut(continued, restored_hooks, cut, backing, () => true).unwrap()
  assert_eq(@resources.ledger_usage(receiving).attempts, 3)
  assert_eq(
    captured_task_control_paused_task(continued, restored_hooks),
    Ok((4, 1, Some(2), 2)),
  )
  assert_eq(captured_relation_sample_commit(continued, 0), Some((1, 2, 3)))
  assert_eq(captured_relation_sample_commit(continued, 1), Some((2, 3, 3)))
  assert_eq(next_captured_task(continued), None)
  assert_eq(
    restore_captured_task_cut(continued, restored_hooks, cut, backing, () => {
      true
    }),
    Err(StalePause),
  )
  let reading = read_captured_task_continuation(
    continued, restored_hooks, 4, 2, 128,
  ).unwrap()
  let limits : CapturedContinuationRelationLimits = {
    rows: 1,
    values: {
      max_nodes: 128,
      max_text_bytes: 4096,
      max_work: 512,
      max_depth: 12,
    },
    wire: {
      max_columns: 8,
      max_order_work: 128,
      max_bytes: 4096,
      max_nodes: 128,
      max_depth: 12,
    },
    schema: { max_fields: 8, max_bytes: 4096, max_nodes: 128, max_depth: 12, },
    work: 2048,
    workspace_slots: 2048,
    workspace_bytes: 131072L,
  }
  let saved_attempts : Array[(Int32, Int32, Int32)] = []
  let bodies : Array[String] = []
  let escaped : Ref[(() -> Bool)?] = Ref(None)
  let before_read = @resources.ledger_usage(receiving)
  for task in 0..<2 {
    with_captured_task_continuation_materialized_relation(
      continued,
      reading,
      task,
      () => true,
      limits,
      (relation, current) => {
        if !current() ||
          relation.rows != 1 ||
          relation.start_revision != 3 ||
          relation.pause_revision != 4 {
          return false
        }
        saved_attempts.push(
          (relation.task, relation.committed_generation, relation.attempt),
        )
        bodies.push(relation.relation_cid)
        escaped.val = Some(current)
        true
      },
    ).unwrap()
    assert_false(escaped.val.unwrap()())
  }
  assert_eq(saved_attempts, [(0, 1, 2), (1, 2, 3)])
  assert_eq(bodies[0], bodies[1])
  assert_eq(
    with_captured_task_continuation_materialized_relation(
      continued,
      reading,
      0,
      () => false,
      limits,
      (_, _) => false,
    ),
    Err(StalePause),
  )
  let after_read = @resources.ledger_usage(receiving)
  assert_eq(after_read.attempts, before_read.attempts)
  assert_eq(after_read.live_reservations, before_read.live_reservations)
  assert_eq(
    after_read.reserved_retention_bytes,
    before_read.reserved_retention_bytes,
  )
  assert_eq(
    after_read.reserved_execution_bytes,
    before_read.reserved_execution_bytes,
  )
  return_captured_task_continuation(reading).unwrap()
  command_captured_task_control(
    continued,
    restored_hooks,
    4,
    ResumeStep,
    permit(resume_tuple),
    account,
    resume_tuple,
    subject,
    context,
  ).unwrap()
  assert_eq(next_captured_task(continued), Some(2))
  let left = captured_task_input(continued, 2, 16, 4096).unwrap()
  let right = captured_task_input(continued, 2, 16, 4096, input_index=1).unwrap()
  let joined = task_completion_fixture_sequence(load, graph, 2, [left, right], [
    @pipeline.Step(0),
  ])
  let output = @execution.completed_output(joined, @pipeline.Step(0)).unwrap()
  assert_eq(@execution.completed_row_count(output), 1)
  assert_true(@execution.completed_cell(output, 0, 0) is Some(Number(2.0)))
  let reservation = @resources.reserve_attempt(receiving, 0L, 64L, 32L).unwrap()
  let holding = @resources.retain_allocation(receiving, reservation, 64L).unwrap()
  @resources.consume_reserved_attempt(receiving, reservation).unwrap()
  commit_materialized_task_output(
    continued,
    2,
    output,
    holding,
    ForeignCandidate,
    reservation,
    64L,
    0L,
  ).unwrap()
  assert_eq(
    captured_task_control_paused_task(continued, restored_hooks),
    Ok((6, 2, Some(3), 3)),
  )
  assert_eq(captured_relation_sample_commit(continued, 2), Some((3, 4, 3)))
  assert_eq(@resources.ledger_usage(receiving).attempts, 4)
  let pin = pin_captured_task_output(continued, 0, @pipeline.Step(0), 1).unwrap()
  assert_eq(returned.val, 0)
  assert_false(retire_captured_task_outputs(continued))
  assert_eq(returned.val, 0)
  release_ready.val = true
  assert_false(retire_captured_task_outputs(continued))
  assert_eq(returned.val, 1)
  assert_true(release_captured_output_pin(pin))
  assert_true(retire_captured_task_outputs(continued))
  assert_eq(returned.val, 2)
  assert_true(retire_captured_task_outputs(continued))
  assert_eq(returned.val, 2)
  @resources.settle_capacity(receiving, backing).unwrap()
  let usage = @resources.ledger_usage(receiving)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.held_bytes, 0L)
}
