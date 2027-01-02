///|
// Independent three-seed, two-consumer checked programs. These exercise the
// actual configured capacity Plan, not a caller-supplied budget or Carrier value.
let closed_graph_demand_program : String =
  #|{"version":"actql/0.1","id":"closed-graph","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"src":{"type":"number","nullable":false},"dst":{"type":"number","nullable":false}},"rows":[{"id":3,"src":3,"dst":3},{"id":1,"src":1,"dst":1},{"id":2,"src":2,"dst":2}]},"as":"seed"},{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"seed","key":["id"],"labels":[{"name":"Node","properties":{"mode":"columns","columns":[{"from":"id","to":"id"}]}}]}],"edges":[{"name":"E","from":"seed","key":["id"],"source":{"definition":"N","key":["src"]},"target":{"definition":"N","key":["dst"]},"labels":[{"name":"Link","properties":{"mode":"no_properties"}}]}]},"as":"carrier"},{"from":"carrier","match_nodes":{"definition":"N","where":"true","fields":["id"]},"as":"rows"},{"from":"rows","filter":"id >= 1","as":"kept"},{"from":"kept","sort":[{"id":"desc"}],"as":"ordered"},{"from":"ordered","select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}},{"id":"consumer_a","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}},{"id":"consumer_b","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"published":{"from":{"stage":"source","result":"out"}},"consumed_a":{"from":{"stage":"consumer_a","result":"out"}},"consumed_b":{"from":{"stage":"consumer_b","result":"out"}}}}

///|
let closed_events_demand_program : String =
  #|{"version":"actql/0.1","id":"closed-events","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":3},{"id":1},{"id":2}]},"as":"seed"},{"from":"seed","to_events":{"id":"id","time":"id"},"as":"carrier"},{"from":"carrier","watermark_events":{"watermark_ms":2,"policy":"mark"},"as":"computed"},{"from":"computed","events":true,"as":"rows"},{"from":"rows","filter":"id >= 1","as":"kept"},{"from":"kept","sort":[{"id":"desc"}],"as":"ordered"},{"from":"ordered","select":["id","late"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","late"]}}},{"id":"consumer_a","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id","late"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","late"]}}},{"id":"consumer_b","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id","late"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","late"]}}}],"results":{"published":{"from":{"stage":"source","result":"out"}},"consumed_a":{"from":{"stage":"consumer_a","result":"out"}},"consumed_b":{"from":{"stage":"consumer_b","result":"out"}}}}

///|
let closed_vectors_demand_program : String =
  #|{"version":"actql/0.1","id":"closed-vectors","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"embedding":{"type":"vector","dimensions":2,"nullable":false}},"rows":[{"id":3,"embedding":[0,2]},{"id":1,"embedding":[0,2]},{"id":2,"embedding":[0,2]}]},"as":"seed"},{"from":"seed","to_vectors":{"id":"id","vector":"embedding"},"as":"carrier"},{"from":"carrier","normalize_vectors":true,"as":"computed"},{"from":"computed","vectors":true,"as":"rows"},{"from":"rows","filter":"id >= 1","as":"kept"},{"from":"kept","sort":[{"id":"desc"}],"as":"ordered"},{"from":"ordered","select":["id","embedding"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","embedding"]}}},{"id":"consumer_a","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id","embedding"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","embedding"]}}},{"id":"consumer_b","inputs":{"r":{"result":{"stage":"source","result":"out"}}},"steps":[{"from":"r","select":["id","embedding"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id","embedding"]}}}],"results":{"published":{"from":{"stage":"source","result":"out"}},"consumed_a":{"from":{"stage":"consumer_a","result":"out"}},"consumed_b":{"from":{"stage":"consumer_b","result":"out"}}}}

///|
// Same explicit Graph-construction Host policy used by the original retained
// family fixture. These are checker inputs, never a replacement Resource budget.
let closed_carrier_demand_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:65b8e4316a5fdf0a0e8d67a38d8d676e915653929bfe1ecdc64d823d177c9261","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_construction_edges":1000,"max_graph_construction_input_rows":1000,"max_graph_construction_nodes":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"},"text_time_evaluation":{"max_input_codepoints":4096,"max_input_utf8_bytes":16384,"max_output_bytes":1048576,"max_pattern_bytes":4096,"max_replacements":4096,"version":"actql-text-time-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}

///|
test "closed Carrier facts configure every original task without replacing provider storage" {
  let assets = @publication_host.client_local_product_assets()
  let environment = @publication_host.admit_client_check_environment(
    closed_carrier_demand_environment,
    "sha256:65b8e4316a5fdf0a0e8d67a38d8d676e915653929bfe1ecdc64d823d177c9261",
    { text_time: true, veca: true, },
    { rela: true, sga: true, tea: true, calendar: false, text_rank: false, },
    graph=true,
  ).unwrap()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  for
    (family, text, bound) in [
      ("graph", closed_graph_demand_program, 6),
      ("events", closed_events_demand_program, 3),
      ("vectors", closed_vectors_demand_program, 3),
    ] {
    let prepared = @publication_host.prepare_effect_free_client_program(
      text,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    let graph = @publication_host.prepared_client_graph(prepared)
    let sequences = prepare_client_local_sequences(
      prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let tasks = @strategy.graph_task_count(graph)
    let results : Map[String, Int32] = Map([])
    for index in 0..<@strategy.graph_result_count(graph) {
      results[@strategy.graph_result_name(graph, index).unwrap()] = @strategy.graph_result_task(
        graph, index,
      ).unwrap()
    }
    assert_eq(results.length(), 3)
    let published = results.get("published").unwrap()
    let receivers : Set[Int32] = Set([])
    for index in 0..<@strategy.graph_data_count(graph) {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      if edge.producer == published {
        assert_true(@graph.graph_data_producer_target_matches(graph, edge))
        receivers.insert(edge.consumer)
      }
    }
    let first = results.get("consumed_a").unwrap()
    let second = results.get("consumed_b").unwrap()
    assert_true(first != second)
    assert_eq(receivers.length(), 2)
    assert_true(receivers.contains(first))
    assert_true(receivers.contains(second))
    let plan = client_local_capacity_plan(
      sequences,
      100,
      scalar_values=true,
      graph=Some(graph),
    )
    let demand = plan.demand_inventory.unwrap()
    assert_true(demand.carrier_values)
    assert_eq(demand.closed_rows, Some(bound))
    assert_eq(plan.admitted_rows, 100)
    assert_eq(plan.execution.rows.max_rows, bound)
    assert_true(plan.values.max_nodes < 20000)
    assert_true(plan.quoted_imports.wire.max_nodes < 100000)
    assert_true(plan.quoted_exports.wire.max_nodes < 100000)
    assert_true(client_local_capacity_plan_matches(plan, sequences, 100))
    // Both independent consumers and all split Carrier task occurrences stay.
    assert_eq(plan.sequences.length(), tasks)
    let work = Ref(client_local_schema_proof_work())
    assert_eq(
      client_local_closed_carrier_bound(sequences, graph, work),
      Some(bound),
    )
    assert_true(
      client_local_closed_carrier_bound(sequences, graph, Ref(0)) is None,
    )
    let foreign = @publication_host.prepare_effect_free_client_program(
      text,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    assert_true(
      client_local_closed_carrier_bound(
        sequences,
        @publication_host.prepared_client_graph(foreign),
        Ref(client_local_schema_proof_work()),
      )
      is None,
    )
    let original = prepare_installed_zero_acquisition_plan(
      Pure(prepared),
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      BuiltModels([]),
      NoEffectContent,
    ).unwrap()
    assert_eq(original.sequences.length(), tasks)
    assert_true(original.limits.retained_bytes <= 536870912L)
    assert_true(original.limits.execution_bytes <= 536870912L)
    println(
      "CLOSED_CARRIER \{family} tasks=\{tasks} bound=\{bound} retained=\{original.limits.retained_bytes} execution=\{original.limits.execution_bytes}",
    )
  }
}

///|
// An open acquired Source keeps its original row/text/Carrier limits. The
// Compute suffix borrows checked Event record schemas, not a closed-item count.
let captured_events_schema_budget_program : String =
  #|{"id":"captured-events-schema-budget","results":{"windowed":{"from":{"stage":"events","result":"r"}},"consumed":{"from":{"stage":"consumer","result":"r"}}},"stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"r":{"fields":["id"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id > 0"},{"as":"captured","select":["id"]}]},{"id":"events","inputs":{"rows":{"result":{"stage":"acquire","result":"r"}}},"steps":[{"from":"rows","derive":{"clock_ms":{"field":"id"},"label":{"literal":"event"}},"as":"clocked"},{"from":"clocked","to_events":{"id":"id","time":"clock_ms"},"as":"source"},{"from":"source","window_events":{"kind":"fixed","size":2},"as":"windowed"},{"from":"windowed","events":true,"as":"bridged"},{"from":"bridged","select":["id","label","window_start_ms","window_end_ms"],"as":"out"}],"results":{"r":{"from":"out","fields":["id","label","window_start_ms","window_end_ms"]}}},{"id":"consumer","inputs":{"x":{"result":{"stage":"events","result":"r"}}},"steps":[{"select":["id","window_start_ms"],"as":"out"}],"results":{"r":{"from":"out","fields":["id","window_start_ms"]}}}],"version":"actql/0.1"}

///|
// Each bound Query owns one decision. The receiving Task index borrows that
// same decision, even when later Tasks consume the completed rows again.
fn check_captured_event_query_decisions(
  graph : @strategy.CheckedDAG,
  sources : Array[ClientInstalledCaptureCapacity],
) -> Unit raise {
  let decisions = graph.bound_source_decisions().unwrap()
  assert_eq(decisions.occurrences().count(), sources.length())
  assert_true(decisions.at(sources.length()) is None)
  for index, source in sources {
    let original = @query.query_sequence_requirement(
      @planning.query_material_owner(
        @planning.query_requirement_material(source.requirement),
      ),
    )
    let decision = graph.direct_source_decision(index).unwrap()
    assert_true(decision.matches_query_read(original))
    assert_eq(decision.direct_read_index(), Some(index))
    guard decision.delivery is @graph.Completed(port, _) else {
      fail("the original Query must deliver a completed output")
    }
    assert_eq(port.task, index)
    let receivers = graph.task_source_decisions(port.task).unwrap()
    assert_eq(receivers.length(), 1)
    assert_eq(receivers[0], decisions.direct_entry(index).unwrap().0)
    assert_true(physical_equal(decisions.at(receivers[0]).unwrap(), decision))
    let steps = decision.pushdown_steps()
    assert_eq(steps.length(), 2)
    assert_true(steps[0].step == 0 && steps[0].operation is @environment.Filter)
    assert_true(
      steps[1].step == 1 && steps[1].operation is @environment.Projection,
    )
  }
}

///|
test "captured Event suffix uses original record schemas without a closed Source cardinality" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: true, veca: false, },
    { rela: true, sga: false, tea: true, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = @publication_host.prepare_effect_free_client_program(
    captured_events_schema_budget_program,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequences = prepare_client_local_sequences(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  let tail = sequences[1:].to_owned()
  let plan = client_local_capacity_plan(
    tail,
    100,
    scalar_values=true,
    graph=Some(graph),
    graph_offset=1,
  )
  let demand = plan.value_node_demand.unwrap()
  assert_true(plan.demand_inventory.unwrap().carrier_values)
  assert_eq(plan.demand_inventory.unwrap().closed_rows, None)
  assert_eq(plan.admitted_rows, 100)
  assert_eq(plan.execution.rows.max_rows, 100)
  assert_eq(plan.values.max_text_bytes, 20000000)
  assert_true(demand.nodes < client_local_general_value_nodes())
  assert_eq(plan.measurement.max_nodes, 2 * demand.nodes)
  // One row's complete JSON leaves can spend the original finite value work
  // on Text/name bytes. Escape expansion and every leaf's syntax coexist.
  assert_eq(
    plan.measurement.max_bytes,
    30 + 6 * 20000000 + 3 + 29 * demand.nodes,
  )
  assert_eq(plan.measurement.max_depth, 100)
  assert_true(client_local_capacity_plan_matches(plan, tail, 100))
  // The actual configured per-task reservations still coexist. No max-only
  // fold, retired input discount, sampled row count or smaller policy is used.
  let requirement = original_row_requirement(prepared)
  let acquisition = original_row_acquisition_fixture(requirement)
  let capacity = installed_row_capture_capacity(acquisition).unwrap()
  let request = @publication_host.prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "captured-event-budget",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let capture = prepare_installed_managed_capture_plan(
    prepared,
    request,
    [capacity],
    [4096L],
    [2048L],
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=@installed_families.providers,
  ).unwrap()
  check_captured_event_query_decisions(capture.graph, [capacity])
  // Each configured future Task contributes its envelope. The Source
  // capture and occurrence selector remain separate from the bound decision.
  let (selector, _) = installed_direct_occurrences_layout(1).unwrap()
  let (source_retained, source_execution) = plan_installed_pure_source_inventory(
      prepared,
      capture.direct_occurrences.unwrap(),
      [capacity],
      [],
      None,
      serialization=None,
    )
    .unwrap()
    .extent()
  let mut task_retained = 0L
  let mut task_execution = 0L
  for task in 1..<@strategy.graph_task_count(capture.graph) {
    let envelope = @local_driver.local_dispatch_preparation_managed_task_capacity(
      capture.configuration.unwrap().dispatch,
      task,
    ).unwrap()
    task_retained += envelope.retained_bytes
    task_execution += envelope.execution_bytes
  }
  assert_eq(
    capture.limits.execution_bytes,
    task_execution + selector + source_execution,
  )
  assert_eq(
    capture.limits.retained_bytes,
    task_retained + capacity.retained_bytes + selector + source_retained,
  )
  assert_eq(capture.captures.length(), 1)
  assert_eq(@strategy.graph_result_count(graph), 2)
}

///|
test "Event record proof borrows only complete original fields and leaves closed-carrier selection unchanged" {
  let id = @schema.Unqualified("id")
  let clock = @schema.Unqualified("time")
  let fields = [
    (id, Some(@contract.primitive(StringType, nullable=false))),
    (clock, Some(@contract.primitive(TimestampType, nullable=false))),
  ]
  let complete = @carrier.rows(
    fields,
    field_set=Closed,
    max_fields=3,
    max_name_bytes=100,
  ).unwrap()
  let original = @carrier.complete_schema(complete).unwrap()
  let events = @carrier.events(complete, id~, time=clock).unwrap()
  assert_true(
    physical_equal(
      client_local_record_value_schema(events, true).unwrap(),
      original,
    ),
  )
  assert_true(client_local_record_value_schema(events, false) is None)
  let open = @carrier.rows(
    fields,
    field_set=Open,
    max_fields=3,
    max_name_bytes=100,
  ).unwrap()
  assert_true(
    client_local_record_value_schema(
      @carrier.events(open, id~, time=clock).unwrap(),
      true,
    )
    is None,
  )
  let unknown = @carrier.rows(
    [fields[0], fields[1], (@schema.Unqualified("payload"), None)],
    field_set=Closed,
    max_fields=3,
    max_name_bytes=100,
  ).unwrap()
  assert_true(
    client_local_record_value_schema(
      @carrier.events(unknown, id~, time=clock).unwrap(),
      true,
    )
    is None,
  )
  assert_true(
    physical_equal(
      client_local_record_value_schema(@carrier.relation(complete), false).unwrap(),
      original,
    ),
  )
}

///|
test "Signed64 record cells retain one value node without a numeric wire proof" {
  let signed = @contract.primitive(Signed64Type, nullable=false)
  assert_eq(
    @admitted.contract_value_node_bound(
      signed,
      @admitted.ContractValueNodeWork::new(1),
      1,
    ),
    Some(1L),
  )
  let schema = @schema.from_fields(
    [(@schema.Unqualified("id"), signed)],
    max_fields=1,
    max_name_bytes=2,
  ).unwrap()
  assert_true(client_local_scalar_schema_width(schema) is None)
  assert_eq(client_local_json_schema_nodes(schema, 1, 1), Some((2L, 0, false)))
}

///|
let captured_multi_events_schema_budget_program : String =
  #|{"id":"captured-two-source-events-schema-budget","results":{"windowed":{"from":{"stage":"events","result":"r"}},"consumed":{"from":{"stage":"consumer","result":"r"}}},"stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"r":{"fields":["id"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id > 0"},{"as":"captured","select":["id"]}]},{"id":"right","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"r":{"fields":["id"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id > 0"},{"as":"captured","select":["id"]}]},{"id":"join","inputs":{"l":{"result":{"stage":"left","result":"r"}},"r":{"result":{"stage":"right","result":"r"}}},"steps":[{"from":"l","join":{"with":"r","kind":"inner","on":[{"left":"id","right":"id"}],"max_output_rows":100,"select":{"id":"left.id","right_id":"right.id"}},"as":"joined"},{"from":"joined","sort":[{"id":"asc"}],"as":"out"}],"results":{"r":{"from":"out","fields":["id","right_id"]}}},{"id":"events","inputs":{"rows":{"result":{"stage":"join","result":"r"}}},"steps":[{"from":"rows","derive":{"clock_ms":{"cast":{"value":{"substring":{"value":{"literal":"event 1"},"start":{"literal":7}}},"target":{"type":"number"}}},"label":{"literal":"event"},"other_label":{"literal":"second"}},"as":"clocked"},{"from":"clocked","to_events":{"id":"id","time":"clock_ms"},"as":"source"},{"from":"source","window_events":{"kind":"fixed","size":2},"as":"windowed"},{"from":"windowed","events":true,"as":"bridged"},{"from":"bridged","filter":"id > 0","as":"kept"},{"from":"kept","select":["id","label","other_label","window_start_ms","window_end_ms"],"as":"out"}],"results":{"r":{"from":"out","fields":["id","label","other_label","window_start_ms","window_end_ms"]}}},{"id":"consumer","inputs":{"x":{"result":{"stage":"events","result":"r"}}},"steps":[{"select":["id","window_start_ms"],"as":"out"}],"results":{"r":{"from":"out","fields":["id","window_start_ms"]}}}],"version":"actql/0.1"}

///|
test "two captured Sources retain every Event task under the original execution policy" {
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    "sha256:0d8a77f3d00696039c14c01f226ab2af668c447a01f08d6ef7bf329e6d6b154d",
    { text_time: true, veca: false, },
    { rela: true, sga: false, tea: true, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = @publication_host.prepare_effect_free_client_program(
    captured_multi_events_schema_budget_program,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let capacities = []
  for index in 0..<2 {
    let requirement = prepare_local_query_requirement(
      prepared,
      index,
      0,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    capacities.push(
      installed_row_capture_capacity(
        original_row_acquisition_fixture(requirement),
      ).unwrap(),
    )
  }
  let request = @publication_host.prepare_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "captured-multi-event-budget",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let providers : Ref[Array[@local.ManagedProvider]] = Ref([])
  let capture = prepare_installed_managed_capture_plan(
    prepared,
    request,
    capacities,
    [4096L, 4096L],
    [2048L, 2048L],
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=capacity => {
      let installed = @installed_families.providers(capacity)
      providers.val = installed
      installed
    },
  ).unwrap()
  let plan = capture.capacity_plan
  println(
    "MULTI_EVENT tasks=\{@strategy.graph_task_count(capture.graph)} nodes=\{plan.values.max_nodes} retained=\{capture.limits.retained_bytes} execution=\{capture.limits.execution_bytes} proof=\{plan.value_node_demand is Some(_)}",
  )
  // Runtime admission grows transfer on each measured import. Compare
  // the same graph's prepaid quote to expose missing or extra row ports.
  let configured = capture.configuration.unwrap()
  assert_eq(plan.imports.values.max_work, plan.exports.values.max_work)
  let (_, prepaid) = prepare_local_compute_dispatch(
    capture.graph,
    plan.sequences,
    plan.execution,
    plan.measurement,
    configured.capacity,
    100,
    managed_providers=providers.val,
    inputs=Some((plan.imports, Some(0L))),
    metadata=Some(plan.metadata),
    output=Some((plan.exports, Some(0L))),
    meter_input_transfers=false,
  ).unwrap()
  // Derive transfer debt from authored Relation edges. Carrier edges stay
  // borrowed on their original operation ports.
  let first = @strategy.graph_captured_prefix(capture.graph)
  let task_count = @strategy.graph_task_count(capture.graph)
  assert_eq(first, capacities.length())
  let row_ports = Array::make(task_count, 0L)
  let mut row_edges = 0L
  let mut carrier_edges = 0
  let mut received_sources = 0
  for index in 0..<@strategy.graph_data_count(capture.graph) {
    let edge = @strategy.graph_data_at(capture.graph, index).unwrap()
    assert_true(edge.consumer >= first)
    let owner = @strategy.graph_task_owner(capture.graph, edge.producer).unwrap()
    let carrier = @lower.preparation_carrier_at(
      @lower.bound_preparation(owner),
      edge.target,
    ).unwrap()
    if @carrier.kind(carrier) is RelationKind {
      row_ports[edge.consumer] += 1L
      row_edges += 1L
      if edge.producer < first {
        received_sources += 1
      }
    } else {
      carrier_edges += 1
    }
  }
  assert_eq(received_sources, capacities.length())
  assert_true(carrier_edges > 0)
  let wire = plan.imports.wire.max_bytes.to_int64()
  let mut all_tasks = 0L
  let mut all_retained = 0L
  let mut largest_task = 0L
  for task in first..<task_count {
    let envelope = @local_driver.local_dispatch_preparation_managed_task_capacity(
      configured.dispatch,
      task,
    ).unwrap()
    let fixed = @local_driver.local_dispatch_preparation_managed_task_capacity(
      prepaid, task,
    ).unwrap()
    assert_eq(envelope.transfer_bytes, 0L)
    assert_eq(fixed.transfer_bytes, row_ports[task] * wire)
    assert_eq(envelope.retained_bytes, fixed.retained_bytes)
    assert_eq(envelope.execution_bytes, fixed.execution_bytes)
    all_tasks += envelope.execution_bytes
    all_retained += envelope.retained_bytes
    largest_task = Int64::max(largest_task, envelope.execution_bytes)
  }
  // Preserve each configured future envelope without max-only folding.
  // This quote is not the operational Run's actual resource reservation.
  assert_eq(@strategy.graph_result_count(capture.graph), 2)
  let (selector, _) = installed_direct_occurrences_layout(capacities.length()).unwrap()
  check_captured_event_query_decisions(capture.graph, capacities)
  let (source_retained, source_execution) = plan_installed_pure_source_inventory(
      prepared,
      capture.direct_occurrences.unwrap(),
      capacities,
      [],
      None,
      serialization=None,
    )
    .unwrap()
    .extent()
  // Two Filter/Select Sources, with no Whole ports or Lookup. Charge the
  // original selector and binder in header/reference/word units.
  assert_eq(
    (selector, source_retained, source_execution),
    (
      16L * 9L + 8L * (32L + 12L),
      16L * 64L + 8L * (217L + 98L),
      16L * 181L + 8L * (492L + 425L),
    ),
  )
  // The quote includes the shared inventory once across all future envelopes.
  assert_eq(
    capture.limits.execution_bytes,
    all_tasks + selector + source_execution,
  )
  assert_true(all_tasks > largest_task)
  assert_eq(
    plan.measurement.max_nodes,
    2 * plan.value_node_demand.unwrap().nodes,
  )
  // Price the same checked suffix without a metered handoff. Its static
  // text quote is independent of the intermediate relation's actual growth.
  let quote = client_local_capacity_plan(
    plan.sequences,
    plan.admitted_rows,
    scalar_values=true,
    graph=Some(capture.graph),
    graph_offset=plan.graph_offset,
  )
  assert_eq(
    quote.value_node_demand.unwrap().nodes,
    plan.value_node_demand.unwrap().nodes,
  )
  assert_eq(
    quote.measurement.max_bytes,
    30 + 6 * 20000000 + 3 + 29 * plan.value_node_demand.unwrap().nodes,
  )
  assert_eq(quote.values.max_text_bytes, 20000000)
  let (base, _, guard_limits) = client_local_execution_limits(
    max_rows=plan.admitted_rows,
  )
  assert_eq(plan.measurement.max_bytes, guard_limits.max_bytes)
  assert_eq(plan.values.max_text_bytes, base.max_text_bytes)
  assert_true(plan.imports.values.max_text_bytes > quote.values.max_text_bytes)
  assert_eq(
    plan.exports.values.max_text_bytes,
    plan.imports.values.max_text_bytes,
  )
  assert_eq(
    configured.capacity.max_rows,
    client_local_materialized_row_ceiling(plan.resource_policy).unwrap(),
  )
  assert_eq(plan.execution.rows.max_rows, 100)
  assert_eq(
    @local_driver.local_dispatch_preparation_transfer_bytes(configured.dispatch),
    Some(0L),
  )
  assert_eq(
    @local_driver.local_dispatch_preparation_transfer_bytes(prepaid),
    Some(row_edges * wire),
  )
  assert_eq(capture.captures.length(), 2)
  assert_eq(
    capture.limits.retained_bytes,
    all_retained +
    capacities[0].retained_bytes +
    capacities[1].retained_bytes +
    selector +
    source_retained,
  )
}
