///|
test "ordinary Python source-free configuration uses the packaged assets and original root" {
  let original = plan(
    prepared(@input.Aql("SELECT 1 AS n")),
    "ordinary-python-root",
  )
  let assets = @host.client_local_product_assets()
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(
    @local.prepare_client_local_sequences(
      original.prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    )
    is Some(_),
  )
  let original_requirements = @local.prepare_source_free_local_requirements(
    original.prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let quote = original_requirements.maximum_limits()
  assert_eq(quote.retained_bytes, 200000000L)
  assert_eq(quote.execution_bytes, 536870912L)
  let root = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 4096,
    holdings: 4096,
    transfer_bytes: 67108864L,
    retained_bytes: 536870912L,
    execution_bytes: 603979776L,
  }).unwrap()
  let wasm = @resources.reserve_shared_capacity(root, 16777216L).unwrap()
  let transfers = @resources.reserve_shared_capacity(root, 12582912L).unwrap()
  let setup = @resources.reserve_shared_capacity(root, 8388608L).unwrap()
  let host = match
    open_packaged_fixture(
      original,
      root,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ) {
    Ok(host) => host
    Err(Configuration) => fail("ordinary original-root configuration refused")
    Err(_) => fail("ordinary original-root compute binding refused")
  }
  let run = fixture_dag(host)
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), root))
  assert_true(@strategy.captured_task_activation_required(run))
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
  @resources.close_shared_capacity(setup).unwrap()
  @resources.settle_shared_capacity(setup).unwrap()
  @resources.close_shared_capacity(transfers).unwrap()
  @resources.settle_shared_capacity(transfers).unwrap()
  @resources.close_shared_capacity(wasm).unwrap()
  @resources.settle_shared_capacity(wasm).unwrap()
  assert_eq(@resources.ledger_usage(root).reserved_execution_bytes, 0L)
}

///|
test "ordinary Python insufficient original root refuses without a replacement or retained task" {
  let original = plan(
    prepared(@input.Aql("SELECT 1 AS n")),
    "ordinary-short-root",
  )
  let assets = @host.client_local_product_assets()
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let root = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 4096,
    holdings: 4096,
    transfer_bytes: 67108864L,
    // The existing Wasm holding exhausts this explicit fixture root.
    // Keep a real insufficient original, independent of quote reductions.
    retained_bytes: 16777216L,
    execution_bytes: 16777216L,
  }).unwrap()
  let wasm = @resources.reserve_shared_capacity(root, 16777216L).unwrap()
  let before = @resources.ledger_usage(root)
  let host = open_packaged_fixture(
    original,
    root,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let run = fixture_dag(host)
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), root))
  let configured = source_free_setup_usage(root, run, before)
  // Binding the packaged module starts no attempt and reserves no future
  // task. The actual authorized start must refuse the exhausted original.
  let current = account(Allow)
  assert_true(
    start_packaged_memory_task(
      host,
      @strategy.next_captured_task(fixture_dag(host)).unwrap(),
      [],
      permit(original.input, current),
      Ref(None),
      current,
    )
    is Err(
      Managed(@managed.Execution(@strategy.Physical(@resources.ExecutionLimit))),
    ),
  )
  assert_eq(@resources.ledger_usage(root), configured)
  assert_false(@strategy.captured_task_completed(run, 0))
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
  assert_eq(@resources.ledger_usage(root).reserved_execution_bytes, 16777216L)
  assert_eq(@resources.ledger_usage(root).held_bytes, 0L)
  @resources.close_shared_capacity(wasm).unwrap()
  @resources.settle_shared_capacity(wasm).unwrap()
  assert_eq(@resources.ledger_usage(root).reserved_execution_bytes, 0L)
}

///|
test "packaged Local task activation retains the completed producer through a quantum-one join" {
  let program =
    #|{"version":"actql/0.1","id":"ordinary-packaged-join","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"n":{"type":"number","nullable":false}},"rows":[{"n":1}]},"as":"data"}],"results":{"rows":{"from":"data","fields":["n"]}}},{"id":"joined","inputs":{"l":{"result":{"stage":"seed","result":"rows"}},"r":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"l","join":{"with":"r","kind":"inner","on":[{"left":"n","right":"n"}],"max_output_rows":1,"select":{"lhs":"left.n","rhs":"right.n"}},"as":"pair"},{"from":"pair","derive":{"n":"lhs + rhs"},"as":"summed"},{"from":"summed","select":["n"],"as":"out"}],"results":{"rows":{"from":"out","fields":["n"]}}}],"results":{"answer":{"from":{"stage":"joined","result":"rows"}}}}
  let original = plan(
    prepared(@input.Program(program)),
    "ordinary-packaged-join",
  )
  let assets = @host.client_local_product_assets()
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let root = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 4096,
    holdings: 4096,
    transfer_bytes: 67108864L,
    retained_bytes: 536870912L,
    execution_bytes: 603979776L,
  }).unwrap()
  let wasm = @resources.reserve_shared_capacity(root, 16777216L).unwrap()
  let transfers = @resources.reserve_shared_capacity(root, 12582912L).unwrap()
  let setup = @resources.reserve_shared_capacity(root, 8388608L).unwrap()
  let host = open_packaged_fixture(
    original,
    root,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let graph = @strategy.captured_dag_graph(fixture_dag(host))
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  let mut inputs = 0
  let mut producer = None
  let slots : Set[Int32] = Set([])
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if edge.consumer == result_task {
      assert_eq(producer.unwrap_or(edge.producer), edge.producer)
      assert_eq(
        @strategy.graph_task_input_origin_at(graph, result_task, edge.input),
        Some(@strategy.data_edge_input_origin(edge)),
      )
      producer = Some(edge.producer)
      slots.insert(edge.input)
      inputs += 1
    }
  }
  assert_eq(inputs, 2)
  assert_eq(slots.length(), 2)
  exercise_packaged_compute(
    host,
    original,
    ["{\"n\":2}"],
    @strategy.graph_task_count(graph),
  )
  for capacity in [setup, transfers, wasm] {
    @resources.close_shared_capacity(capacity).unwrap()
    @resources.settle_shared_capacity(capacity).unwrap()
  }
  let usage = @resources.ledger_usage(root)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
}

///|
fn start_packaged_memory_task(
  host : PackagedFixture,
  task : Int32,
  inputs : Array[@managed.LocalManagedAvailableOutput[Int32]],
  allowed : @authorization.DispatchAuthorization,
  start_capacity : Ref[(Int64, Int64)?],
  current : @authorization.AdmittedAccountConfiguration,
) -> Result[@managed.LocalManagedDispatchOperations[Int32], FixtureStartIssue] {
  guard @authorization.dispatch_authorization_matches(
    allowed,
    current,
    tuple(),
    Activation,
    @host.prepared_client_identity(host.plan.prepared).program_definition_cid,
    context_cid(),
  ) else {
    return Err(UnsupportedCapability)
  }
  let run = fixture_dag(host)
  let obligations = @strategy.captured_next_managed_obligations(
    run,
    @driver.compute_host_max_entries(
      @builtin.configured_host_runtime(host.setup),
    ),
  ).unwrap()
  let configuration = match
    @builtin.dispatch_managed_local_outputs(
      @builtin.configured_host_modules(host.setup),
      inputs,
      obligations,
      0L,
    ) {
    Ok(Some(configuration)) => configuration
    Ok(None) => return Err(UnsupportedCapability)
    Err(issue) => return Err(Dispatch(issue))
  }
  start_capacity.val = @managed.local_managed_dispatch_site_capacity(
    configuration,
  )
  let grant = @strategy.task_activation_authorized(
    @authorization.dispatch_authorization_action(allowed),
  ).unwrap()
  @strategy.authorize_captured_task_activation(run, task, grant).unwrap()
  @managed.start_local_managed_dispatch_node(
    configuration,
    canonical_managed_rows=true,
  ).map_err(issue => Managed(issue))
}

///|
fn round_trip_packaged_carrier_in_memory(
  operations : @managed.LocalManagedDispatchOperations[Int32],
) -> Unit raise {
  let body : Ref[String?] = Ref(None)
  // Some installed carriers are resident-only. The same driver declares
  // this before any material is released or snapshot storage allocated.
  guard (operations.prepare_carrier_snapshot)(() => body.val is None).unwrap()
    is Some(snapshot) else {
    return
  }
  round_trip_packaged_snapshot_in_memory(snapshot, body, () => true)
}

///|
fn round_trip_packaged_snapshot_in_memory(
  snapshot : @managed.LocalManagedSnapshot,
  body : Ref[String?],
  current : () -> Bool,
  fail_reload~ : Bool = false,
) -> Unit raise {
  let buffer = StringBuilder()
  let mut saved = false
  let mut byte_count = 0
  for _ in 0..<10000 {
    assert_true(current())
    let advance = (snapshot.advance_save)(32).unwrap()
    let piece = (snapshot.take_output)().unwrap()
    let bytes = @utf8.encode(piece).length()
    assert_true(bytes <= snapshot.maximum_frame_bytes)
    assert_true(bytes <= snapshot.maximum_bytes - byte_count)
    byte_count += bytes
    buffer.write_string(piece)
    if advance.complete {
      saved = true
      break
    }
  }
  assert_true(saved)
  let content = (snapshot.content)().unwrap()
  let serialized = buffer.to_string()
  assert_eq(content.bytes, byte_count)
  assert_eq(content.cid, "sha256:" + @sha.hex(@utf8.encode(serialized)))
  body.val = Some(serialized)
  (snapshot.release_source)(content.cid).unwrap()
  if fail_reload {
    fail("the snapshot backing could not return bytes")
  }
  (snapshot.begin_reload)(body.val.unwrap(), () => body.val is Some(_)).unwrap()
  let mut reloaded = false
  for _ in 0..<10000 {
    assert_true(current())
    if (snapshot.advance_reload)(32).unwrap().complete {
      reloaded = true
      break
    }
  }
  assert_true(reloaded)
  body.val = None
  (snapshot.finish)().unwrap()
}

///|
fn round_trip_packaged_relation_snapshot_in_memory(
  snapshot : @managed.LocalManagedRelationSnapshot,
  body : Ref[String?],
  current : () -> Bool,
) -> Unit raise {
  let parts = []
  let serialized = StringBuilder()
  let mut saved = false
  for _ in 0..<10000 {
    assert_true(current())
    let observation = (snapshot.advance_save)(32).unwrap()
    let part = (snapshot.take_output)().unwrap()
    parts.push(@utf8.encode(part))
    serialized.write_string(part)
    if observation.complete {
      saved = true
      break
    }
  }
  assert_true(saved)
  body.val = Some(serialized.to_string())
  let content = (snapshot.content)().unwrap()
  assert_eq(content.cid, "sha256:" + @sha.hex(@utf8.encode(body.val.unwrap())))
  (snapshot.release_source)(content.cid, () => body.val is Some(_)).unwrap()
  assert_false((snapshot.source_available)())
  (snapshot.begin_reload)().unwrap()
  let limits = snapshot.frames
  let frames = @publication.prepare_durable_result_row_frames(
    content.bytes.to_int64(),
    limits.maxRows.to_int64(),
    limits.maxRowBytes,
    limits.maxDepth,
    limits.maxFrameBytes,
  ).unwrap()
  defer @publication.cancel_durable_result_row_frames(frames)
  for part in parts {
    for
      row in @publication.feed_durable_result_row_frames(frames, part).unwrap() {
      (snapshot.append_reload)(row).unwrap()
    }
  }
  @publication.finish_durable_result_row_frames(frames).unwrap() |> ignore
  (snapshot.finish_reload)().unwrap()
  body.val = None
  let mut reclaimed = false
  for _ in 0..<10000 {
    if (snapshot.cleanup_references)(32) {
      reclaimed = true
      break
    }
  }
  assert_true(reclaimed)
  (snapshot.finish)().unwrap()
}

///|
test "shared Local driver holds and restores an original Graph carrier" {
  exercise_packaged_graph_scope(false)
}

///|
test "shared Local driver waits for failed Graph snapshot custody to return" {
  exercise_packaged_graph_scope(true)
}

///|
test "the installed Graph profile refuses tuple constructors at check time" {
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  let prepare = definition => {
    let document =
      $|{"version":"actql/0.1","id":"graph-profile","stages":[{"id":"main","inputs":{},"steps":[
      $|{"values":{"schema":{"person_key":{"type":"number","nullable":false}},"rows":[{"person_key":1},{"person_key":2}]},"as":"nodes"},
      $|{"values":{"schema":{"edge_key":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"edge_key":3,"src":1,"dst":2}]},"as":"edges"},
      $|{"graph":\{definition},"as":"g"},{"from":"g","node_rows":true,"as":"rows"}],
      $|"results":{"out":{"from":"rows","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"main","result":"out"}}}}
    @host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @host.client_standard_program_preparation_limits(),
    )
  }
  let current =
    #|{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"nodes","key":["person_key"],"labels":[{"name":"Node","properties":{"mode":"no_properties"}}]}],"edges":[{"name":"E","from":"edges","key":["edge_key"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"Edge","properties":{"mode":"no_properties"}}]}]}
  let retired =
    #|{"nodes":{"from":"nodes","id":"person_key","fields":[]},"edges":{"from":"edges","source":"src","target":"dst","fields":[]}}
  assert_true(prepare(current) is Ok(_))
  guard prepare(retired) is Err(Check(diagnostic)) else {
    fail("object-shaped Graph definitions must be rejected by the checker")
  }
  assert_true(@checked.diagnostic_category(diagnostic) is InvalidInput)
}

///|
fn open_packaged_graph_scope(
  source : @input.LocalInput,
  body : Ref[String?],
  snapshots : Ref[Int32],
  fail_reload~ : Bool = false,
  drive~ : ((
    @strategy.CapturedDAG,
    Int32,
    @managed.LocalManagedDispatchOperations[Int32],
  ) -> Result[Unit, @local.LocalValuesExecutionIssue])? = None,
) -> (
  @strategy.CapturedDAG,
  @local.LocalValuesTaskExecutionScope[@local.LocalValuesExecution],
) raise {
  let assets = @host.client_local_product_assets()
  let selected = s7_local_memory_environment
  guard @json.parse(selected) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("installed environment evidence missing")
  }
  let environment = @host.admit_local_relation_check_environment(
    selected,
    evidence,
    graph=true,
  ).unwrap()
  let input = @input.prepare_local_input_material(
    source,
    environment,
    None,
    Some(
      @input.bind_local_input_context(environment, [], "python.local").unwrap(),
    ),
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let plan = plan(input, "original-policy-run")
  let prepared = plan.prepared
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(@host.prepared_client_has_graph_task_output(prepared))
  assert_false(@host.prepared_client_uses_graph_carrier(prepared))
  assert_true(
    @local.prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      graph_storage=true,
    )
    is Ok(_),
  )
  assert_true(
    @local.prepare_installed_managed_source_free_with_contracts(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      retained_output=false,
      provider_factory=@installed_families.graph_only_providers,
    )
    is Ok(_),
  )
  let setup = @local.open_source_free_local_retained_host(
    prepared,
    contracts,
    assets.values,
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(assets.fragment),
    ordered_body=assets.ordered,
    provider_factory=@installed_families.providers,
  ).unwrap()
  let run = @driver.dispatch_driver_run(@builtin.configured_host_driver(setup))
  let scope = @local.open_source_free_local_tasks_guarded(
    setup,
    32,
    10000,
    () => true,
    drive_task=drive.map(hook => {
      (task, operations) => hook(run, task, operations)
    }),
    cleanup_ready=Some(() => body.val is None),
    carrier_storage=Some(_ => {
      Some({
        required_relation: false,
        released: () => body.val is None,
        round_trip: (snapshot, current) => {
          try
            round_trip_packaged_snapshot_in_memory(
              snapshot,
              body,
              current,
              fail_reload~,
            )
          catch {
            _ => Err(@local.UnsupportedGraph)
          } noraise {
            _ => {
              snapshots.val += 1
              Ok(())
            }
          }
        },
        round_trip_relation: (snapshot, current) => {
          try
            round_trip_packaged_relation_snapshot_in_memory(
              snapshot, body, current,
            )
          catch {
            _ => Err(@local.UnsupportedGraph)
          } noraise {
            _ => Ok(())
          }
        },
      })
    }),
  ).unwrap()
  (run, scope)
}

///|
fn exercise_packaged_graph_scope(fail_reload : Bool) -> Unit raise {
  let text =
    #|WITH n AS (SELECT 1 AS node_key, 7 AS p), g AS (GRAPH (NODE TABLES (n AS N KEY (node_key) LABEL Node PROPERTIES (p)))) FROM GRAPH g |> MATCH WALK (a:Node) |> SELECT a.p AS value |> RESULT answer
  let snapshots = Ref(0)
  let body : Ref[String?] = Ref(None)
  let (run, scope) = open_packaged_graph_scope(
    Aql(text),
    body,
    snapshots,
    fail_reload~,
  )
  match @local.drive_local_task_execution_scope(scope) {
    Ok(result) if !fail_reload => {
      assert_true(snapshots.val > 0)
      assert_eq(result.rows().unwrap(), ["{\"value\":7}"])
      assert_true(result.close())
    }
    Err(failure) if fail_reload => {
      assert_true(body.val is Some(_))
      assert_true(
        @local.local_values_execution_failure_issue(failure) is UnsupportedGraph,
      )
      assert_true(
        @local.local_values_execution_failure_cleanup_pending(failure),
      )
      assert_false(@local.retry_local_values_execution_failure_cleanup(failure))
      let result = @strategy.graph_result_task(
        @strategy.captured_dag_graph(run),
        0,
      ).unwrap()
      assert_false(@strategy.captured_task_completed(run, result))
      body.val = None
      assert_true(@local.retry_local_values_execution_failure_cleanup(failure))
    }
    _ => fail("unexpected outcome for the Graph snapshot")
  }
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_transfer_bytes, 0L)
}

///|
fn assert_packaged_memory_rows(
  observed : Array[Json],
  expected : Array[Json],
  unordered : Bool,
) -> Unit raise {
  assert_eq(observed.length(), expected.length())
  if !unordered {
    assert_eq(observed, expected)
    return
  }
  let remainder = expected.copy()
  for row in observed {
    let mut matched = None
    for index, original in remainder {
      if row == original {
        matched = Some(index)
        break
      }
    }
    guard matched is Some(index) else {
      fail("unexpected row in the authored multiset")
    }
    remainder.remove(index) |> ignore
  }
  assert_true(remainder.is_empty())
}

///|
fn exercise_packaged_compute(
  host : PackagedFixture,
  original : TaskFixture,
  expected_rows : Array[String],
  max_tasks : Int32,
  minimum_tasks~ : Int32 = 2,
  unordered~ : Bool = false,
  // Expected cause and original checked (Unit, step), before Task partition.
  expected_failure~ : (String, Int32, Int32)? = None,
  expected_start_refusal~ : (String, Int32)? = None,
  current~ : @authorization.AdmittedAccountConfiguration = account(Allow),
  finalization_quantum~ : Int32 = 1,
  on_result~ : (
    @execution.ManagedCompletedOutput[Int32],
    @managed.LocalManagedDispatchOperations[Int32],
  ) -> Unit raise = (_, _) => (),
) -> Unit raise {
  let run = fixture_dag(host)
  let allowed = permit(original.input, current)
  let outputs : Map[Int32, @managed.LocalManagedAvailableOutput[Int32]] = Map([])
  let retained : Map[Int32, @managed.LocalManagedDispatchOperations[Int32]] = Map([],
  )
  let available = Ref(true)
  let tasks : Array[Int32] = []
  let mut refused = false
  while @strategy.next_captured_task(run) is Some(task) {
    assert_true(tasks.length() < max_tasks)
    let producers = @strategy.captured_next_managed_producers(run)
    let inputs = producers.map(index => outputs.get(index).unwrap())
    let ledger = @strategy.captured_dag_ledger(run)
    let usage_before = @resources.ledger_usage(ledger)
    let start_capacity = Ref(None)
    let operations = match
      start_packaged_memory_task(
        host, task, inputs, allowed, start_capacity, current,
      ) {
      Ok(operations) => operations
      Err(Managed(issue)) if expected_start_refusal
        is Some((cause, expected_task)) => {
        assert_eq(task, expected_task)
        assert_eq(@managed.local_managed_failure_cause(issue), Some(cause))
        assert_true(
          @managed.local_managed_failure_resource_dimension(issue) is Some(_),
        )
        if cause == "resource.execution_limit" {
          // A measured output may fit retention while the original input
          // and its measurement workspace still exceed the execution budget.
          let (held, working) = start_capacity.val.unwrap()
          let limits = @resources.ledger_admission_limits(ledger)
          assert_true(
            held <=
            limits.retained_bytes -
            usage_before.held_bytes -
            usage_before.reserved_retention_bytes,
          )
          assert_true(
            working >
            limits.execution_bytes - usage_before.reserved_execution_bytes,
          )
        }
        assert_true(tasks.is_empty())
        let usage_after = @resources.ledger_usage(ledger)
        assert_eq(usage_after.held_bytes, usage_before.held_bytes)
        assert_eq(
          usage_after.reserved_retention_bytes,
          usage_before.reserved_retention_bytes,
        )
        assert_eq(
          usage_after.reserved_execution_bytes,
          usage_before.reserved_execution_bytes,
        )
        assert_eq(
          usage_after.reserved_transfer_bytes,
          usage_before.reserved_transfer_bytes,
        )
        refused = true
        break
      }
      Err(Dispatch(Implementation(Implementation(error)))) =>
        fail("packaged task dispatch: " + error.to_string())
      Err(Dispatch(Implementation(MissingOutput))) =>
        fail("packaged task dispatch: MissingOutput")
      Err(Dispatch(Implementation(ForeignCandidate))) =>
        fail("packaged task dispatch: ForeignCandidate")
      Err(Managed(Execution(Physical(issue)))) =>
        fail(
          "packaged task " +
          task.to_string() +
          " physical " +
          @debug.to_string(issue),
        )
      Err(Managed(ExecutionCapacityRefusal(_, retained, execution, other))) =>
        fail(
          "packaged task " +
          task.to_string() +
          " refused capacity " +
          retained.to_string() +
          "/" +
          execution.to_string() +
          "/" +
          other.to_string(),
        )
      Err(Managed(_)) =>
        fail("packaged task " + task.to_string() + " failed managed start")
      Err(UnsupportedCapability) =>
        fail(
          "packaged task " +
          task.to_string() +
          " lacks a supported managed output route",
        )
      _ =>
        fail(
          "packaged task " +
          task.to_string() +
          " refused before its input transfer",
        )
    }
    let row_producers = producers.filter(index => {
      outputs.get(index).unwrap() is RelationOutput(_)
    })
    assert_eq(row_producers.length(), operations.inputs.length())
    assert_true(operations.retained_inputs.is_empty())
    for index, transfer in operations.inputs {
      let source = retained.get(row_producers[index]).unwrap()
      for row in 0..<(source.output_rows)() {
        (transfer.append)((source.output_row)(row).unwrap()).unwrap()
      }
      (transfer.finish)().unwrap()
    }
    let mut executed = false
    for _ in 0..<1000 {
      // Use the installed driver's own work quantum for the finite test.
      let advance = match (operations.advance)(256) {
        Ok(advance) => advance
        Err(issue) => {
          let observed = @managed.local_managed_failure_cause(issue)
          guard expected_failure is Some((cause, failed_unit, failed_step)) else {
            fail(
              "unexpected managed advance refusal: " +
              observed.unwrap_or("unclassified"),
            )
          }
          assert_eq(observed, Some(cause))
          let graph = @strategy.captured_dag_graph(run)
          assert_eq(
            @strategy.graph_stage_operation_task(
              graph, failed_unit, failed_step,
            ),
            Some(task),
          )
          assert_eq(@managed.local_managed_failure_row_step(issue), failed_step)
          refused = true
          break
        }
      }
      assert_true(advance.work <= 256L)
      assert_true(
        !advance.waiting && !advance.await_io && advance.settlement is None,
      )
      if advance.complete {
        executed = true
        break
      }
    }
    if refused {
      let selected = @strategy.graph_result_task(
        @strategy.captured_dag_graph(run),
        0,
      ).unwrap()
      assert_true(outputs.get(selected) is None)
      (operations.close)()
      // The memory provider has no external stop owner. Settle this same
      // attempt before asking its cleanup handle for the final observation.
      assert_true((operations.settle)().unwrap() is InputsRetained)
      assert_true((operations.cleanup_refresh)())
      break
    }
    assert_true(executed)
    outputs[task] = if (operations.carrier_material)() is Some(_) {
      round_trip_packaged_carrier_in_memory(operations)
      assert_true((operations.settle)().unwrap() is InputsReturned)
      assert_true((operations.completed_carrier_input)() is None)
      (operations.complete_carrier)().unwrap() |> ignore
      (operations.completed_carrier_input)().unwrap()
    } else {
      (operations.prepare_finalization)(task, operations.storage_bytes, () => {
        available.val
      }).unwrap()
      let mut finalized = false
      for _ in 0..<1000 {
        if (operations.advance_finalization)(finalization_quantum).unwrap().complete {
          finalized = true
          break
        }
      }
      assert_true(finalized)
      assert_true((operations.settle)().unwrap() is InputsReturned)
      let output = (operations.complete)(task, operations.storage_bytes, () => {
        available.val
      }).unwrap()
      @managed.local_managed_relation_output(output)
    }
    retained[task] = operations
    tasks.push(task)
  }
  assert_eq(
    refused,
    expected_failure is Some(_) || expected_start_refusal is Some(_),
  )
  if !refused {
    assert_true(tasks.length() >= minimum_tasks)
    let result_task = @strategy.graph_result_task(
      @strategy.captured_dag_graph(run),
      0,
    ).unwrap()
    let result = retained.get(result_task).unwrap()
    let observed = Array::makei((result.output_rows)(), index => {
      @json.parse((result.output_row)(index).unwrap())
    })
    assert_packaged_memory_rows(
      observed,
      expected_rows.map(row => @json.parse(row)),
      unordered,
    )
    guard outputs.get(result_task) is Some(RelationOutput(output)) else {
      fail("the authored named Result must select its original Relation output")
    }
    on_result(output, result)
  }
  available.val = false
  for offset in 0..<tasks.length() {
    let task = tasks[tasks.length() - offset - 1]
    (retained.get(task).unwrap().close)()
    @strategy.close_captured_task_output(run, task)
    assert_true((retained.get(task).unwrap().cleanup_refresh)())
  }
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
}

///|
fn ordinary_product_test_environment(
  environment_wire : String,
  local_profiles : Bool,
) -> @checked.CheckEnvironment raise {
  guard @json.parse(environment_wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("packaged Environment evidence missing")
  }
  let text_time = local_profiles &&
    fields.get("host_policy_profile") is Some(Object(policy)) &&
    policy.get("text_time_evaluation") is Some(_)
  @host.admit_client_check_environment(
    environment_wire,
    cid,
    { text_time, veca: local_profiles, },
    {
      rela: true,
      sga: local_profiles,
      tea: local_profiles,
      calendar: false,
      text_rank: false,
    },
    numeric_profile_cid=Some(
      "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
    ),
    graph=local_profiles,
  ).unwrap()
}

///|
fn prepare_ordinary_product_test_input(
  source_text : String,
  environment_wire : String,
  local_profiles~ : Bool = false,
  values_max_rows~ : Int32? = None,
) -> Result[@input.LocalPreparedInput, @input.LocalPreparationIssue] raise {
  let environment = ordinary_product_test_environment(
    environment_wire, local_profiles,
  )
  @input.prepare_local_input_material(
    Aql(source_text),
    environment,
    None,
    Some(
      @input.bind_local_input_context(environment, [], "python.local").unwrap(),
    ),
    { ..@host.client_standard_program_preparation_limits(), values_max_rows, },
  )
}

///|
test "Local analytics require each admitted ceiling without losing ordinary queries" {
  let installed = @host.client_local_product_assets().environment
  let query = expression => {
    "WITH t AS (SELECT 1 AS id, 3 AS v UNION ALL SELECT 2 AS id, 5 AS v) " +
    "SELECT id, " +
    expression +
    " AS total FROM t"
  }
  let rank = query("ROW_NUMBER() OVER (ORDER BY id)")
  let running = query(
    "SUM(v) OVER (ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)",
  )
  for text in [rank, running] {
    assert_true(
      prepare_ordinary_product_test_input(text, installed, local_profiles=true)
      is Ok(_),
    )
  }
  for
    field in [
      "max_analytic_input_wire_bytes", "max_analytic_output_wire_bytes", "max_analytic_partition_wire_bytes",
      "max_analytic_frame_memberships",
    ] {
    let source = @json.parse(installed)
    guard source is Object(fields) &&
      fields.get("host_policy_profile") is Some(Object(policy)) &&
      policy.get("capacity") is Some(Object(capacity)) &&
      capacity.contains(field) else {
      fail("missing installed analytic ceiling " + field)
    }
    capacity.remove(field)
    fields.remove("evidence_bundle_cid")
    let body = @identity.from_json(source, 100000, 100, 1000000)
    fields["evidence_bundle_cid"] = Json::string(
      @identity.cid_value(body, 1000000, 100000, 100),
    )
    let environment = @identity.stringify_value(
      @identity.from_json(source, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    guard prepare_ordinary_product_test_input(
        rank,
        environment,
        local_profiles=true,
      )
      is Err(Preparation(Check(diagnostic))) else {
      fail("expected a checker refusal for " + field)
    }
    assert_true(
      @checked.diagnostic_category(diagnostic) is InvalidConfiguration,
    )
    guard @checked.diagnostic_cause(diagnostic)
      is Closure(Operations(Index(MissingAnalyticCeiling(_, actual)))) else {
      fail("expected a missing analytic ceiling for " + field)
    }
    assert_eq(actual, field)
    assert_true(
      prepare_ordinary_product_test_input(
        "SELECT 9 AS healthy",
        environment,
        local_profiles=true,
      )
      is Ok(_),
    )
  }
}

///|
test "ordinary Python numeric PIVOT completes on the finite original root" {
  let assets = @host.client_local_product_assets()
  let document =
    #|WITH r AS (
    #|  SELECT 'east' AS side, 1 AS v UNION ALL
    #|  SELECT 'west', 2 UNION ALL SELECT 'west', 3
    #|)
    #|FROM r |> PIVOT(SUM(v) FOR side IN ('east','west'))
  let input = prepare_ordinary_product_test_input(document, assets.environment).unwrap()
  let original = plan(input, "ordinary-python-numeric-pivot")
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = @local.prepare_source_free_local_requirements(
    original.prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(
    requirements.matches(
      original.prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  let root = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 4096,
    holdings: 4096,
    transfer_bytes: 67108864L,
    retained_bytes: 536870912L,
    execution_bytes: 603979776L,
  }).unwrap()
  let wasm = @resources.reserve_shared_capacity(root, 16777216L).unwrap()
  let before = @resources.ledger_usage(root)
  let host = open_packaged_fixture(
    original,
    root,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let run = fixture_dag(host)
  assert_true(physical_equal(@strategy.captured_dag_ledger(run), root))
  assert_true(@strategy.captured_task_activation_required(run))
  let setup = @resources.ledger_usage(root)
  assert_eq(setup.attempts, before.attempts)
  exercise_packaged_compute(
    host,
    original,
    ["{\"east\":1,\"west\":5}"],
    @strategy.graph_task_count(@strategy.captured_dag_graph(run)),
    minimum_tasks=1,
  )
  @resources.close_shared_capacity(wasm).unwrap()
  @resources.settle_shared_capacity(wasm).unwrap()
  let closed = @resources.ledger_usage(root)
  assert_eq(closed.held_bytes, 0L)
  assert_eq(closed.reserved_transfer_bytes, 0L)
  assert_eq(closed.reserved_retention_bytes, 0L)
  assert_eq(closed.reserved_execution_bytes, 0L)
}
