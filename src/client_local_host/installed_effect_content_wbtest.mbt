///|
fn installed_effect_content_fixture(
  rows~ : String = "[{\"id\":1}]",
  keep_content~ : Bool = false,
  suffix~ : String = "",
  max_content_bytes~ : Int32 = 32,
) -> ClientInstalledEffectContentPreparation {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"managed-content-effect","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1}]},"as":"selected"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":32}},"as":"attachment"},{"derive":{"id":"row_count"}},{"select":["id"],"as":"statistics"}],"results":{"out":{"from":"statistics","fields":["id"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"},"id":"id","set":{"Name":{"field":"id"}}}}}}],"results":{"published":{"from":{"stage":"source","result":"out"}}}}
  let document = document.replace(
    old="\"rows\":[{\"id\":1}]",
    new="\"rows\":" + rows,
  )
  let document = if keep_content {
    document
    .replace(
      old=",{\"derive\":{\"id\":\"row_count\"}},{\"select\":[\"id\"],\"as\":\"statistics\"}",
      new="",
    )
    .replace(
      old="\"from\":\"statistics\",\"fields\":[\"id\"]",
      new="\"from\":\"attachment\",\"fields\":[\"name\",\"content\",\"media_type\",\"size_bytes\",\"row_count\"]",
    )
    .replace(
      old="\"id\":\"id\",\"set\":{\"Name\":{\"field\":\"id\"}}",
      new="\"id\":\"row_count\",\"set\":{\"Name\":{\"field\":\"row_count\"}}",
    )
  } else {
    document
  }
  let document = document.replace(
    old="\"as\":\"attachment\"}",
    new="\"as\":\"attachment\"}" + suffix,
  )
  let document = if suffix == "" {
    document
  } else {
    document.replace(old="\"from\":\"attachment\"", new="\"from\":\"altered\"")
  }
  let document = document.replace(
    old="\"max_bytes\":32",
    new="\"max_bytes\":" + max_content_bytes.to_string(),
  )
  let prepared = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    @publication_host.client_standard_effect_computation_limits(),
  ).unwrap()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let policy = @publication_host.admit_source_free_result_policy_body(
    "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563", "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
    10000, 1000, 20,
  ).unwrap()
  let compilation = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=Some(policy),
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "content-plan", "same-original", "2026-10-26T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let compiled = @publication_host.client_effect_allowed_serialization_run(
    allowed,
  ).unwrap()
  let component = @publication_host.client_compiled_run_serialization(compiled).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let execution : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: 3,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: source_capture_values(),
      output_values: source_capture_values(),
    },
    max_work: 100000,
    max_frames: 100,
  }
  prepare_installed_effect_content(
    prepared,
    compiled,
    compilation,
    definition,
    component,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    execution,
    { max_work: 100000, max_bytes: 10000, max_nodes: 10000, max_depth: 100, },
    original_keyed_content_workspace(),
    {
      cancel: () => abort("no physical work while preparing"),
      stopped: () => abort("no physical work while preparing"),
      cleanup: () => abort("no physical work while preparing"),
    },
    _ => abort("no Content child while preparing"),
  ).unwrap()
}

///|
test "Effect Content plan retains and quotes the same original family without physical entry" {
  let content = installed_effect_content_fixture()
  assert_false(
    installed_managed_owner_shape_supported(
      Effect(content.prepared),
      BuiltModels([]),
      NoEffectContent,
    ),
  )
  assert_true(
    installed_managed_owner_shape_supported(
      Effect(content.prepared),
      BuiltModels([]),
      BoundEffectContent(content),
    ),
  )
  let foreign = installed_effect_content_fixture()
  assert_false(
    installed_managed_owner_shape_supported(
      Effect(content.prepared),
      BuiltModels([]),
      BoundEffectContent(foreign),
    ),
  )
  assert_true(
    physical_equal(installed_effect_content_provider(content), content.provider),
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let buffered = prepare_installed_effect_buffered_content(
    content.prepared,
    content.compiled,
    content.compilation,
    content.definition,
    contracts,
    installed_sequence_bodies(contracts),
    {
      cancel: () => abort("no physical work while preparing"),
      stopped: () => abort("no physical work while preparing"),
      cleanup: () => abort("no physical work while preparing"),
    },
    (_, _) => abort("no encoder started while preparing"),
  ).unwrap()
  assert_true(
    installed_effect_content_preparation_matches(buffered, content.prepared),
  )
  assert_false(
    installed_effect_content_preparation_matches(buffered, foreign.prepared),
  )
  let request = @publication_host.prepare_client_effect_request_identity(
    content.prepared,
    "sha256:" + "a".repeat(64),
    "content-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let demand = prepare_installed_effect_operation_demand(
    content.prepared,
    0,
    "save",
    [
      prepare_installed_effect_operation_extent(
        "fixture",
        @execution.execution_capacity(1L, 1L).unwrap(),
        0L,
        false,
      ).unwrap(),
    ],
    [],
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    content.prepared,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [demand],
    content=Some(content),
    provider_factory=_ => [],
  ).unwrap()
  assert_true(installed_effect_managed_plan_has_content(plan))
  assert_true(physical_equal(plan.content.unwrap(), content))
  assert_true(plan.limits.retained_bytes > 0L)
  assert_true(plan.limits.execution_bytes > 0L)
  // The Effect extent above does not start a physical attempt. The plan's
  // attempt allowance must therefore come solely from its checked Compute.
  assert_true(plan._observed_compute_limits.attempts > 0)
  assert_eq(plan.limits.attempts, plan._observed_compute_limits.attempts)
}

///|
test "serialization output bound preserves empty and larger original input demand" {
  let hundred = "[" +
    Array::makei(100, index => "{\"id\":" + index.to_string() + "}").join(",") +
    "]"
  for
    (input, count) in [
      ("[]", 0),
      ("[{\"id\":1}]", 1),
      ("[{\"id\":1},{\"id\":2},{\"id\":3}]", 3),
      (hundred, 100),
    ] {
    let original = installed_effect_content_fixture(rows=input)
    assert_eq(serialization_fixture_input_rows(original.component), Some(count))
    let graph = installed_managed_owner_graph(Effect(original.prepared))
    let owner = @strategy.graph_task_owner(graph, 0).unwrap()
    let prepared = @lower.bound_preparation(owner)
    let node = @lower.node_at(prepared, 1).unwrap()
    assert_eq(
      @lower.prepared_closed_row_bound(prepared, 10000, target_step=Some(0)).unwrap().0,
      count,
    )
    assert_eq(
      @lower.prepared_closed_row_bound(prepared, 0, target_step=Some(0)),
      None,
    )
    assert_eq(
      @lower.prepared_closed_row_bound(prepared, 10000, target_step=Some(-1)),
      None,
    )
    assert_eq(
      @lower.prepared_closed_row_bound(
        prepared,
        10000,
        target_step=Some(@lower.node_count(prepared)),
      ),
      None,
    )
    assert_eq(@lower.node_row_count_bound(node, [count]), Some(1))
    assert_eq(@lower.node_input_independent_row_count_bound(node), Some(1))
    assert_eq(@lower.node_row_count_bound(node, [-1]), None)
    assert_eq(@lower.node_row_count_bound(node, []), None)
    assert_eq(
      @lower.prepared_closed_row_bound(prepared, 10000).unwrap().0,
      Int32::max(1, count),
    )
  }
}

///|
test "one checked serialized row quotes Local STORE without bypassing the parent ceiling" {
  let content = installed_effect_content_fixture(keep_content=true)
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let request = @publication_host.prepare_client_effect_request_identity(
    content.prepared,
    "sha256:" + "a".repeat(64),
    "local-store-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  // Existing Common/Local/SQLite limits and the native-profile test envelope.
  // File transfer remains separate from this retained-memory requirement.
  let recipe = local_file_store_recipe_fixture().unwrap()
  // The Local builder forwards the six capture roles. Its trailing owned
  // grant/history constructor quotes are separate, not more capture roles.
  let capture = prepare_installed_effect_capture_recipe_extent(
    "files.write.capture",
    [
      recipe.capture_fixed,
      recipe.capture_row,
      recipe.request,
      recipe.physical,
      recipe.application_controls,
      recipe.effect_id,
    ],
  ).unwrap()
  let request_extent = prepare_installed_effect_operation_extent(
    "files.write.request",
    recipe.request,
    0L,
    false,
  ).unwrap()
  let physical = prepare_installed_effect_operation_extent(
    "files.write",
    recipe.physical,
    16777216L,
    true,
  ).unwrap()
  let demand = prepare_installed_effect_operation_demand_with_controls(
    content.prepared,
    0,
    "save",
    [capture],
    [request_extent, physical],
    recipe.application_controls,
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    content.prepared,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [demand],
    content=Some(content),
    provider_factory=_ => [],
  ).unwrap()
  assert_eq(plan.rows, Some(1))
  assert_true(plan.limits.retained_bytes <= 536870912L)
  assert_true(plan.limits.execution_bytes <= 536870912L)
  assert_true(
    installed_effect_limits_fit(plan.limits, {
      ..plan.limits,
      retained_bytes: 536870912L,
      execution_bytes: 536870912L,
    }),
  )
  assert_eq(
    plan.limits.transfer_bytes,
    plan._observed_compute_limits.transfer_bytes + 16777216L,
  )
}

///|
test "installed Content node bound is original-contextual and never a global reference bound" {
  let content = installed_effect_content_fixture(keep_content=true)
  let owner = @lower.serialization_owner(content.component.barrier)
  let (contract, nodes, _) = installed_content_schema_node_bound(
    installed_effect_content_schema_bounds(content),
    owner,
    10000,
  ).unwrap()
  assert_eq(nodes, content.reference_nodes)
  assert_true(
    @admitted.contract_value_node_bound(
      contract,
      @admitted.ContractValueNodeWork::new(10000),
      100,
    )
    is None,
  )
  let schema = @lower.preparation_schema_at(
    @lower.bound_preparation(owner),
    @pipeline.Step(content.component.step),
  ).unwrap()
  assert_true(client_local_json_schema_nodes(schema, 10000, 100) is None)
  assert_eq(
    client_local_json_schema_nodes(
      schema,
      10000,
      100,
      content=Some((contract, nodes)),
    ).unwrap().0,
    nodes.to_int64() + 5L,
  )
  let foreign = installed_effect_content_fixture(keep_content=true)
  assert_true(
    installed_content_schema_node_bound(
      installed_effect_content_schema_bounds(foreign),
      owner,
      10000,
    )
    is None,
  )
  assert_true(
    installed_content_schema_node_bound(
      installed_effect_content_schema_bounds(content),
      owner,
      0,
    )
    is None,
  )
}

///|
fn serialization_fixture_input_rows(
  component : @publication_host.ClientSerializationPlanGraph,
) -> Int32? {
  let prepared = @lower.bound_preparation(
    @lower.serialization_owner(component.barrier),
  )
  guard @lower.node_at(prepared, component.step) is Some(node) &&
    @lower.node_input_target(node, 0) is Some(@pipeline.Step(input)) else {
    return None
  }
  @lower.prepared_closed_row_bound(
    prepared,
    client_local_schema_proof_work(),
    target_step=Some(input),
  ).map(bound => bound.0)
}

///|
fn finish_serialization_prefix_for_test(
  prefix : ClientSerializationPrefix,
) -> @execution.CompletedOutput raise {
  let mut completed = None
  for _ in 0..<1000 {
    match advance_client_serialization_prefix(prefix, 256).unwrap() {
      @local.Complete(output, ..) => {
        completed = Some(output)
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("the Serialization producer did not complete")
    }
  }
  completed.unwrap()
}

///|
fn start_buffered_effect_content_fixture(
  content : ClientInstalledEffectContentPreparation,
  max_input_rows : Int32,
) -> (
  ClientSerializationPrefix,
  ClientSerializationPrefix,
  Ref[ClientLocalContentStep?],
  @resources.Ledger,
) raise {
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let bodies = installed_sequence_bodies(contracts)
  let active = Ref(None)
  let buffered = prepare_installed_effect_buffered_content(
    content.prepared,
    content.compiled,
    content.compilation,
    content.definition,
    contracts,
    bodies,
    { cancel: () => true, stopped: () => true, cleanup: () => Ok(true), },
    (step, _) => {
      active.val = Some(step)
      true
    },
  ).unwrap()
  let sequences = prepare_client_effect_local_sequences(
    content.prepared,
    contracts,
    bodies.0,
    bodies.1,
    bodies.2,
  ).unwrap()
  let sequence = sequences[content.component.task]
  let (_, execution, measurement) = client_local_execution_limits(
    max_rows=max_input_rows,
  )
  let provider = @local.local_bounded_relation_provider(
    execution,
    measurement,
    sequence,
    family=[buffered.provider],
  ).unwrap()
  let capacity = @local.managed_provider_capacity(provider, sequence).unwrap()
  let graph = @strategy.checked_effect_computation_graph(
    @publication_host.prepared_client_effect_computation_graph(content.prepared),
  )
  let incoming = []
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if edge.consumer == content.component.task {
      incoming.push(edge)
    }
  }
  guard incoming is [edge] &&
    @graph.graph_data_producer_target_matches(graph, edge) &&
    @strategy.graph_task_input_count(graph, edge.producer) == Some(0) else {
    fail("the buffered Content requires its original VALUES producer")
  }
  let upstream = sequences[edge.producer]
  let upstream_provider = @local.local_bounded_relation_provider(
    execution, measurement, upstream,
  ).unwrap()
  let upstream_capacity = @local.managed_provider_capacity(
    upstream_provider, upstream,
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 2,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let producer = start_serialization_prefix_provider(
    upstream,
    upstream_provider,
    upstream_capacity,
    [],
    execution,
    measurement,
    ledger,
    None,
  ).unwrap()
  let output = finish_serialization_prefix_for_test(producer)
  let owner = @execution.generated_sequence_owner(sequence)
  let issuer = @execution.generated_sequence_owner(upstream)
  assert_true(
    @execution.completed_output_matches_port(output, issuer, edge.target),
  )
  let binding = match edge.operation_input {
    Some((step, operand)) =>
      @execution.bind_completed_operation_input(
        owner, step, operand, issuer, output,
      )
    None => @execution.bind_completed_input(owner, edge.input, issuer, output)
  }
  let read = @execution.prepare_producer_read(
    owner,
    binding.unwrap(),
    execution.rows.operation_entries,
    measurement.max_bytes,
  ).unwrap()
  let prefix = start_serialization_prefix_provider(
    sequence,
    provider,
    capacity,
    [@local.managed_provider_relation_input(read)],
    execution,
    measurement,
    ledger,
    None,
  ).unwrap()
  (prefix, producer, active, ledger)
}

///|
test "buffered Effect measures the completed input inside the original task before holding its Content" {
  let content = installed_effect_content_fixture(keep_content=true)
  let (prefix, producer, active, ledger) = start_buffered_effect_content_fixture(
    content,
    content.component.max_rows,
  )
  let before = @resources.ledger_usage(ledger)
  let completed = for _ in 0..<1000 {
    match advance_client_serialization_prefix(prefix, 16).unwrap() {
      @local.Continue(..) | @local.Waiting(..) => ()
      @local.Settling(1, ..) => break true
      _ => break false
    }
  } nobreak {
    false
  }
  assert_true(completed)
  let step = active.val.unwrap()
  let (input, receipt, _) = client_local_content_generation_input(step).unwrap()
  assert_eq(@publication_host.client_serialization_input_rows(input), 1)
  assert_eq(@execution.completed_relation_export_scalar_geometry(receipt).0, 1)
  assert_true(client_local_content_generated_backing(step) is Some(_))
  assert_eq(client_local_content_byte_completion(step).unwrap().row_count, 1)
  let after = @resources.ledger_usage(ledger)
  assert_true(after.reserved_execution_bytes > before.reserved_execution_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_true(cancel_client_serialization_prefix(prefix))
  let stopped = for _ in 0..<1000 {
    match advance_client_serialization_prefix(prefix, 16).unwrap() {
      @local.Continue(..) | @local.Waiting(..) => ()
      @local.Stopped(..) => break true
      _ => break false
    }
  } nobreak {
    false
  }
  assert_true(stopped)
  assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
  assert_true(cleanup_client_serialization_prefix(producer).unwrap())
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "buffered Effect preserves explicit serialization row and byte refusals and returns the original reservation" {
  for byte_limit in [false, true] {
    let content = installed_effect_content_fixture(
      rows=if byte_limit { "[{\"id\":1}]" } else { "[{\"id\":1},{\"id\":2}]" },
      keep_content=true,
      max_content_bytes=if byte_limit { 1 } else { 32 },
    )
    let (prefix, producer, active, ledger) = start_buffered_effect_content_fixture(
      content, 3,
    )
    let failure = for _ in 0..<1000 {
      match advance_client_serialization_prefix(prefix, 16).unwrap() {
        @local.Continue(..) | @local.Waiting(..) => ()
        @local.Failed(issue, ..) => break issue
        _ => fail("Serialization must stop before yielding a generated holding")
      }
    } nobreak {
      fail("Serialization did not settle its refusal")
    }
    if byte_limit {
      assert_true(failure is @connector.SerializationByteLimit)
    } else {
      assert_true(failure is @connector.SerializationRowLimit)
    }
    assert_true(
      client_local_content_step_generation(active.val.unwrap()) is None,
    )
    assert_true(cleanup_client_serialization_prefix(prefix).unwrap())
    assert_true(cleanup_client_serialization_prefix(producer).unwrap())
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
test "Content provider retains the original input and encoder refusal types" {
  let foreign = client_content_input_failure(ForeignInput)
  let encoder = client_content_input_failure(Encoding(ContentForeignValue(7)))
  guard foreign is @connector.Execution(original_input) &&
    encoder is @connector.Execution(original_encoder) else {
    fail("expected typed execution refusals")
  }
  assert_true(original_input is @execution.SerializationInput(ForeignInput))
  assert_true(
    original_encoder
    is @execution.SerializationInput(Encoding(ContentForeignValue(7))),
  )
  for original in [original_input, original_encoder] {
    assert_true(original.is_unclassified_provider_refusal())
    assert_true(@execution.sequence_failure_kind(original) is InputSet)
  }
  guard original_input is @execution.SerializationInput(input) &&
    original_encoder is @execution.SerializationInput(encoder) else {
    fail("expected the original Content reasons")
  }
  assert_eq(input.diagnostic_name(), "serialization.input.foreign")
  assert_eq(encoder.diagnostic_name(), "serialization.encoding.foreign_value")
  assert_true(
    client_content_input_failure(Encoding(ContentRowLimit))
    is @connector.SerializationRowLimit,
  )
  assert_true(
    client_content_input_failure(Encoding(ContentByteLimit))
    is @connector.SerializationByteLimit,
  )
}
