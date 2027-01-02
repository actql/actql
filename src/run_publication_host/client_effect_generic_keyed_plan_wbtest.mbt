///|
// Real checked file-content Source declaration with content_ref Carrier DATA.
// No Native read profile or provider/Store success is manufactured here.
fn generic_file_keyed_fixture_source(
  whole~ : Bool = false,
  lookup_bytes~ : Int32 = 32768,
  lookup_decoded_bytes~ : Int32?,
  nullable_path~ : Bool = false,
  installed_rows~ : Bool = false,
  whole_request~ : Bool = false,
  split~ : Bool = false,
  split_whole~ : Bool = false,
  named_result~ : Bool = false,
  writer_slice~ : Bool = false,
) -> (String, @checked.CheckEnvironment, @row_host.RowDeclaration) raise {
  let files = "{\"path\":{\"nullable\":false,\"type\":\"string\"},\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"version\":{\"nullable\":false,\"type\":\"string\"}}"
  let files = if nullable_path {
    files.replace(
      old="\"path\":{\"nullable\":false",
      new="\"path\":{\"nullable\":true",
    )
  } else {
    files
  }
  let contents = "{\"content\":{\"nullable\":false,\"type\":\"content_ref\"},\"media_type\":{\"nullable\":false,\"type\":\"string\"},\"path\":{\"nullable\":false,\"type\":\"string\"},\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"version\":{\"nullable\":false,\"type\":\"string\"}}"
  let specs : Array[@row_host.RowRelationViewSpec] = [
    {
      resource: "files",
      resource_kind: "file",
      schema_wire: files,
      schema_cid: "sha256:" + @sha.text_hex(files).unwrap(),
      request_schema_wire: if whole_request {
        Some(
          "{\"additional_properties\":false,\"fields\":{\"prefix\":{\"nullable\":false,\"type\":\"string\"}},\"nullable\":false,\"type\":\"object\"}",
        )
      } else {
        None
      },
      facts_wire: None,
      acquisition_wire: None,
    },
    {
      resource: "contents",
      resource_kind: "file",
      schema_wire: contents,
      schema_cid: "sha256:" + @sha.text_hex(contents).unwrap(),
      request_schema_wire: Some(
        "{\"additional_properties\":false,\"fields\":{\"resource\":{\"nullable\":false,\"resource_kind\":\"file\",\"type\":\"resource_ref\"},\"version\":{\"nullable\":false,\"type\":\"string\"}},\"nullable\":false,\"type\":\"object\"}",
      ),
      facts_wire: None,
      acquisition_wire: Some(
        "{\"authority\":\"read_content\",\"correlation\":{\"cardinality\":\"one\",\"identity\":[\"resource\",\"version\"],\"request_fields\":[\"resource\",\"version\"],\"response_fields\":[\"resource\",\"version\"]},\"kind\":\"fetch\"}",
      ),
    },
  ]
  let limits : @row_host.RowDeclarationLimits = {
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
    max_views: 2,
    max_fields: 10,
  }
  let initial = @row_host.generate_relation_row_declaration(
    "local-files",
    "local",
    "local/0.1",
    specs,
    limits,
    classifications=Some([@environment.Internal, @environment.Internal]),
  ).unwrap()
  let content_view = initial.views
    .iter()
    .find_first(view => view.resource == "contents")
    .unwrap()
  let facts : Json = {
    "file_content": {
      "version": "actql-file-content/0.1",
      "kind": "file_content",
      "admitted_scope_contract_cid": "sha256:" + "a".repeat(64),
      "content_schema_contract_cid": content_view.carrier_schema_cid,
      "version_capability": {
        "contract_cid": "sha256:" + "b".repeat(64),
        "required_nonnull": true,
      },
      "representation": "exact_stored_bytes",
    },
    "lookup_capacity": {
      "version": "actql-lookup-capacity/0.1",
      "completeness": "complete_per_requested_key",
      "max_rows_per_key": 1,
      "max_pages_per_request": 2,
      "max_response_bytes_per_page": 4096,
    },
  }
  let declaration = @row_host.generate_relation_row_declaration(
    "local-files",
    "local",
    "local/0.1",
    [specs[0], { ..specs[1], facts_wire: Some(facts.stringify()), }],
    limits,
    classifications=Some([@environment.Internal, @environment.Internal]),
  ).unwrap()
  let declaration = if installed_rows {
    @row_host.bind_installed_row_read_profile(
      declaration,
      declaration.views
      .iter()
      .find_first(view => view.resource == "contents")
      .unwrap().source_ref,
    ).unwrap()
  } else {
    declaration
  }
  let document =
    #|{"version":"actql/0.1","id":"generic-file-effect","stages":[{"id":"capture","inputs":{"files":{"connector":"local-files","resource":"files"},"remote":{"connector":"local-files","resource":"contents"}},"steps":[{"from":"files","filter":"path <> ''"},{"select":["resource","version","path"],"as":"left"},{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"path":"left.path","content":"right.content"}},"as":"joined"},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"capture","result":"out"}}}}
  let document = if whole {
    document.replace(
      old="\"steps\":[{\"from\":\"files\",\"filter\":\"path <> ''\"},{\"select\":[\"resource\",\"version\",\"path\"],\"as\":\"left\"},{\"from\":\"left\",\"join\":",
      new="\"steps\":[{\"from\":\"files\",\"join\":",
    )
  } else {
    document
  }
  let document = if whole_request {
    document.replace(
      old="\"resource\":\"files\"}",
      new="\"resource\":\"files\",\"request\":{\"prefix\":\"original\"}}",
    )
  } else {
    document
  }
  let document = if split {
    let split_document =
      #|{"version":"actql/0.1","id":"generic-file-effect-split","stages":[{"id":"first","inputs":{"files":{"connector":"local-files","resource":"files"}},"steps":[{"from":"files","filter":"path <> ''"},{"select":["path","resource","version"],"as":"listed"}],"results":{"listed":{"from":"listed","fields":["path","resource","version"]}}},{"id":"second","inputs":{"files":{"connector":"local-files","resource":"files"}},"steps":[{"from":"files","filter":"path <> ''"},{"select":["path","resource","version"],"as":"listed"}],"results":{"listed":{"from":"listed","fields":["path","resource","version"]}}},{"id":"capture","inputs":{"a":{"result":{"stage":"first","result":"listed"}},"b":{"result":{"stage":"second","result":"listed"}},"remote":{"connector":"local-files","resource":"contents"}},"steps":[{"from":"a","append":{"with":"b"},"as":"left"},{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"path":"left.path","content":"right.content"}},"as":"joined"},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"capture","result":"out"}}}}
    if split_whole {
      split_document
      .split("\"from\":\"files\",\"filter\":\"path <> ''\"},{\"select\"")
      .to_array()
      .map(part => part.to_owned())
      .join("\"from\":\"files\",\"select\"")
    } else {
      split_document
    }
  } else {
    document
  }
  let document = if named_result {
    document
    .replace(
      old="\"content\":\"right.content\"",
      new="\"content\":\"right.content\",\"version\":\"left.version\"",
    )
    .replace(
      old="\"value\":{\"literal\":1}",
      new="\"value\":\"CASE WHEN version = 'first' THEN 1 ELSE 2 END\"",
    )
    .replace(
      old="\"results\":{\"out\":{\"from\":\"selected\",\"fields\":[\"value\"]}}",
      new="\"results\":{\"answer\":{\"from\":\"joined\",\"fields\":[\"path\"]},\"out\":{\"from\":\"selected\",\"fields\":[\"value\"]}}",
    )
    .replace(
      old="\"published\":{\"from\":{\"stage\":\"capture\",\"result\":\"out\"}}",
      new="\"published\":{\"from\":{\"stage\":\"capture\",\"result\":\"answer\"}}",
    )
  } else {
    document
  }
  let document = if writer_slice {
    document
    .replace(
      old="\"as\":\"joined\"},{\"derive\"",
      new="\"as\":\"joined\"},{\"assert_rows\":{\"unique_by\":[\"path\"]},\"as\":\"ordered_input\"},{\"filter\":\"path <> ''\"},{\"sort\":[{\"path\":\"desc\"}]},{\"take\":1},{\"derive\"",
    )
    .replace(
      old="\"from\":\"joined\",\"fields\":[\"path\"]",
      new="\"from\":\"ordered_input\",\"fields\":[\"path\"]",
    )
  } else {
    document
  }
  let base = whole_row_environment(declaration)
  let emitted = @encode.writer(1000000, 100000, 100)
  @environment.emit(@checked.checking_environment_wire(base), emitted)
  guard @json.parse(@encode.finish(emitted)) is Object(fields) &&
    fields["host_policy_profile"] is Object(policy) else {
    fail("generic Host policy")
  }
  fields.remove("evidence_bundle_cid") |> ignore
  let (_, effect, _) = client_composed_effect_base_fixture()
  let effect_writer = @encode.writer(1000000, 100000, 100)
  @environment.emit(@checked.checking_environment_wire(effect), effect_writer)
  guard @json.parse(@encode.finish(effect_writer)) is Object(effect_fields) &&
    fields["connector_catalogs"] is Array(catalogs) &&
    effect_fields["connector_catalogs"] is Array(effect_catalogs) &&
    fields["connector_manifest"] is Object(manifest) &&
    manifest["connectors"] is Array(connectors) else {
    fail("generic Effect mapping")
  }
  fields["mapping_contracts"] = effect_fields["mapping_contracts"]
  for catalog in effect_catalogs {
    catalogs.push(catalog)
  }
  // Evidence members are ordered by their complete canonical body hashes,
  // independently of either connector's declaration or insertion position.
  let catalog_keys : Array[(String, Json)] = []
  for catalog in catalogs {
    let key = @canonical.cid_value(
      @canonical.from_json(catalog, 100000, 100, 1000000),
      1000000,
      100000,
      100,
    )
    catalog_keys.push((key, catalog))
  }
  catalog_keys.sort_by((a, b) => a.0.compare(b.0))
  fields["connector_catalogs"] = Json::array(catalog_keys.map(entry => entry.1))
  connectors.push(
    @json.parse(
      "{\"connector\":\"crm\",\"connector_id\":\"crm\",\"connector_version\":\"fixture\"}",
    ),
  )
  policy["lookup_execution"] = @json.parse(
    "{\"max_network_attempts_per_request\":3,\"max_request_bytes_per_attempt\":4096,\"max_total_decoded_response_bytes\":" +
    lookup_decoded_bytes.unwrap_or(lookup_bytes).to_string() +
    ",\"max_total_duration_ms\":30000,\"max_total_request_bytes\":" +
    lookup_bytes.to_string() +
    ",\"max_total_response_bytes\":" +
    lookup_bytes.to_string() +
    ",\"version\":\"actql-lookup-execution-policy/0.1\"}",
  )
  let unsigned = @canonical.from_json(
    Json::object(fields),
    100000,
    100,
    1000000,
  )
  let cid = @canonical.cid_value(unsigned, 1000000, 100000, 100)
  let environment = admit_client_check_environment(
    @canonical.stringify_value(
      @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
      1000000,
      100000,
      100,
    ),
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  (document, environment, declaration)
}

///|
fn generic_file_effect_fixture(
  whole~ : Bool = false,
  lookup_bytes~ : Int32 = 32768,
  lookup_decoded_bytes? : Int32,
  nullable_path~ : Bool = false,
  installed_rows~ : Bool = false,
  whole_request~ : Bool = false,
  split~ : Bool = false,
  split_whole~ : Bool = false,
  named_result~ : Bool = false,
  writer_slice~ : Bool = false,
) -> (
  PreparedClientEffectComputation,
  ClientKeyedAcquisition,
  @row_host.RowDeclaration,
) raise {
  let (document, environment, declaration) = generic_file_keyed_fixture_source(
    whole~,
    lookup_bytes~,
    lookup_decoded_bytes~,
    nullable_path~,
    installed_rows~,
    whole_request~,
    split~,
    split_whole~,
    named_result~,
    writer_slice~,
  )
  let owner = match
    prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      client_standard_effect_computation_limits(),
    ) {
    Ok(value) => value
    Err(Candidate(@checked.Computation(issue))) => raise issue
    Err(Graph(issue)) => fail("generic graph " + @debug.to_string(issue))
    Err(Candidate(_)) => fail("generic candidate")
    Err(Syntax(_)) => fail("generic syntax")
    Err(Static(issue)) =>
      match issue {
        @stage_results.InvalidLimits => fail("generic static limits")
        @stage_results.MemberLimit => fail("generic static member limit")
        @stage_results.ForeignEnvironment => fail("generic static environment")
        @stage_results.WorkLimit => fail("generic static work")
        @stage_results.Results(_) => fail("generic static results")
        @stage_results.MappingShapes(_) => fail("generic static mapping shape")
        @stage_results.MappingRules(_) => fail("generic static mapping rules")
        @stage_results.MappingLiterals(_) =>
          fail("generic static mapping literals")
        @stage_results.CommandTargets(_) =>
          fail("generic static command target")
        @stage_results.CommandInputs(_) => fail("generic static command input")
        @stage_results.IncompleteInventory => fail("generic static inventory")
      }
    Err(Stage(_)) => fail("generic stage")
    Err(_) => fail("generic preparation")
  }
  let keyed = select_client_effect_single_keyed_acquisition(owner)
    .unwrap()
    .unwrap()
  (owner, keyed, declaration)
}

///|
test "a Model-free Effect rejects two checked Lookup occurrences before selecting any transport" {
  let (document, environment, _) = generic_file_keyed_fixture_source(
    whole=true,
    lookup_decoded_bytes=None,
  )
  guard @json.parse(document) is Object(program) &&
    program["stages"] is Array([Object(original)]) else {
    fail("the installed fixture must have one Source and Effect unit")
  }
  let first = Map::from_iter(original.iter())
  first["id"] = "earlier"
  first.remove("effects")
  program["stages"] = Json::array([Json::object(first), Json::object(original)])
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    Json::object(program).stringify(),
    Json,
    environment,
    None,
    [],
    client_standard_effect_computation_limits(),
  ).unwrap()
  assert_true(prepared_client_effect_infer_occurrences(prepared) is Some([]))
  let graph = @strategy.checked_effect_computation_graph(prepared.graph)
  let checked = @strategy.graph_program(graph)
  let keyed = []
  for ordinal in 0..<@checked.source_execution_count(checked) {
    let original = @checked.source_execution_at(checked, ordinal).unwrap()
    if @checked.source_execution_kind(original) is @checked.KeyedRequest(_) {
      keyed.push(@checked.source_execution_subject(original).stage)
    }
  }
  assert_eq(keyed, [0, 1])
  assert_true(
    select_client_effect_single_keyed_acquisition(prepared)
    is Err(AmbiguousKeyedJoin),
  )
}

///|
test "a Pure Result with two checked Lookups refuses installed acquisition before starting" {
  let (document, environment, _) = generic_file_keyed_fixture_source(
    whole=true,
    lookup_decoded_bytes=None,
  )
  guard @json.parse(document) is Object(program) &&
    program["stages"] is Array([Object(original)]) &&
    program["results"] is Object(published) else {
    fail("expected the installed file fixture with a named Result")
  }
  original.remove("effects")
  let prepare = () => {
    prepare_effect_free_client_program(
      Json::object(program).stringify(),
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ).unwrap()
  }
  let single = prepare()
  assert_true(select_client_installed_keyed_source(single) is Ok(Some(_)))
  assert_false(prepared_client_pure_plan_inputs_unsupported(single))
  let earlier = Map::from_iter(original.iter())
  earlier["id"] = "earlier"
  published["previous"] = { "from": { "stage": "earlier", "result": "out" } }
  program["stages"] = Json::array([
    Json::object(earlier),
    Json::object(original),
  ])
  let prepared = prepare()
  let graph = prepared_client_graph(prepared)
  assert_eq(@strategy.graph_result_count(graph), 2)
  assert_true(prepared_client_pure_plan_inputs_unsupported(prepared))
  assert_true(
    measure_prepared_client_pure_compilation_construction(
      prepared,
      run_materials_manifests(),
      prepared_client_values_sequence_limits(prepared),
      client_standard_pure_compilation_limits(),
    )
    is Err(TaskGraph(UnsupportedGraph)),
  )
  assert_true(
    select_client_installed_keyed_source(prepared) is Err(AmbiguousKeyedJoin),
  )
}

///|
fn keyed_listing_read_fixture() -> (
  Map[String, Json],
  Map[String, Json],
  Array[Json],
  @checked.CheckEnvironment,
) raise {
  let (document, environment, _) = generic_file_keyed_fixture_source(
    lookup_decoded_bytes=None,
    split=true,
    split_whole=true,
    named_result=true,
  )
  guard @json.parse(document) is Object(fields) &&
    fields["stages"] is Array([_, _, Object(join)]) &&
    join["steps"] is Array(steps) &&
    steps.length() == 3 &&
    join["results"] is Object(results) &&
    join.get("effects") is Some(_) else {
    fail("expected one effect on the original keyed consumer")
  }
  join.remove("effects")
  // The external read publishes the JOIN directly. Do not keep the Writer's
  // derive suffix: it exercises the separate intermediate-Result splitter.
  steps.pop() |> ignore
  results.remove("out")
  (fields, results, steps, environment)
}

///|
fn open_pending_keyed_listing_union(
  prepared : PreparedClientProgram,
) -> @strategy.CapturedDAG raise {
  let graph = prepared_client_graph(prepared)
  let identity = @checked.source_identity(@strategy.graph_program(graph))
  let originals = []
  for stage in 0..<2 {
    let requests = @context.program_identity_stage_requests(identity, stage).unwrap()
    guard @acquisition.select_source_acquisition_route(requests, 0, 1000000)
      is Ok(WholeInputRoute(value)) else {
      fail("each checked listing uses its Whole source input")
    }
    originals.push(value)
  }
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let sequence = client_standard_values_sequence_limits()
  let reads = Array::makei(client_direct_acquisition_occurrence_count(direct), index => {
    let (stage, _, task) = client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    let original = originals[stage]
    let assessment = @planning.assess_checked_source_pushdown(
      WholeInputRoute(original),
      @strategy.graph_task_owner(graph, task).unwrap(),
      None,
      {
        work: 1000000,
        bindings: sequence.max_bindings,
        name_bytes: sequence.max_name_bytes,
        expression: sequence.expressions,
      },
    ).unwrap()
    @strategy_view.OriginalRead(original, assessment)
  })
  let physical = plan_client_source_decisions(direct, reads[:], 1000000)
    .unwrap()
    .bind()
    .unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 128,
    holdings: 128,
    transfer_bytes: 4000000L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  @strategy.open_pending_source_inputs_dag(physical, ledger).unwrap()
}

///|
test "read-only listing UNION with a content key retains the original deferred compiler input" {
  let (fields, _, _, environment) = keyed_listing_read_fixture()
  let prepared = prepare_effect_free_client_program(
    Json::object(fields).stringify(),
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = prepared_client_graph(prepared)
  assert_false(@strategy.graph_program_has_effects(graph))
  assert_false(@strategy.graph_ordered_inputs_complete(graph))
  assert_eq(prepared_client_captured_prefix_count(prepared), 2)
  guard checked_keyed_source_coordinates(prepared, None).unwrap()
    is Some((stage, input, join)) else {
    fail("expected one original checked content request")
  }
  let acquisition = prepare_client_keyed_acquisition(
    prepared,
    stage,
    input,
    1000000,
    join_step=Some(join),
  ).unwrap()
  assert_true(client_keyed_acquisition_matches_program(acquisition, prepared))
  guard client_keyed_acquisition_coordinates(acquisition)
    is Some((2, consumer, 1)) &&
    @strategy_view.graph_keyed_source_plan_input(graph) is Some(slot) else {
    fail("the original content input must remain deferred")
  }
  assert_eq(slot.consumer, consumer)
  let selected = select_client_installed_keyed_source(prepared)
    .unwrap()
    .unwrap()
  assert_true(physical_equal(selected.check, acquisition.check))
  assert_true(
    @strategy_view.graph_checked_source_lookup_port(graph, selected.check)
    is Some(original) &&
    original.consumer == slot.consumer &&
    original.input == slot.input &&
    original.source_input == slot.source_input &&
    original.operation_input == slot.operation_input,
  )
  assert_true(
    checked_keyed_source_original(
      prepared,
      None,
      @checked.source_execution_count(@strategy.graph_program(graph)) - 1,
    )
    is Err(WorkLimit),
  )

  let limits = client_standard_pure_compilation_limits()
  assert_true(
    prepared_client_pure_measurement_storage(prepared, limits) is Ok(_),
  )
  assert_true(
    measure_prepared_client_pure_compilation_construction(
      prepared,
      run_materials_manifests(),
      prepared_client_values_sequence_limits(prepared),
      limits,
    )
    is Ok(_),
  )
  assert_true(
    issue_prepared_client_task_plan_graph(
      prepared,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Ok(_),
  )
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    prepared_client_values_sequence_limits(prepared),
    limits.max_facts,
    limits.max_witnesses,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let run = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    run, "local", "split-listing", "2026-12-30T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_true(
    bind_client_task_run(prepared, compilation, run.admission, definition)
    is Ok(_),
  )
  let pending = open_pending_keyed_listing_union(prepared)
  assert_eq(@strategy.next_captured_task(pending), Some(0))
  assert_false(@strategy.captured_task_completed(pending, consumer))
  @strategy.stop_captured_dag(pending)
  assert_true(@strategy.retire_captured_task_consumers(pending))
}

///|
test "terminal SERIALIZE cannot receive or complete with an undelivered listing UNION input" {
  let (fields, results, steps, environment) = keyed_listing_read_fixture()
  steps.push(
    @json.parse(
      (
        #|{"from":"joined","assert_rows":{"unique_by":["path"]},"as":"ordered"}
      ),
    ),
  )
  steps.push(
    @json.parse(
      (
        #|{"from":"ordered","serialize":{"format":"jsonl","fields":["path"],"order_by":[{"path":"asc"}],"name":"listing.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"}
      ),
    ),
  )
  results["answer"] = @json.parse(
    (
      #|{"from":"attachment","fields":["name","content"]}
    ),
  )
  let prepared = match
    prepare_effect_free_client_program(
      Json::object(fields).stringify(),
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(Graph(issue)) => fail("checked graph: " + @debug.to_string(issue))
    Err(_) => fail("terminal SERIALIZE must check")
  }
  assert_eq(prepared_client_captured_prefix_count(prepared), 2)
  guard prepared_client_serialization_occurrences(prepared) is [(task, step)] else {
    fail("the original terminal Content occurrence")
  }
  let limits = client_standard_pure_compilation_limits()
  // A checked Plan describes the required inputs. The runtime still needs
  // the original receipt at the Lookup port and the completed producer at
  // the terminal Serialize port.
  let plan = issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    task,
    step,
    2,
    128,
    10000,
    prepared_client_values_sequence_limits(prepared),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  assert_eq(client_serialization_plan_graph_coordinates(plan), (task, step))

  let pending = open_pending_keyed_listing_union(prepared)
  let ledger = @strategy.captured_dag_ledger(pending)
  let before = @resources.ledger_usage(ledger)
  let graph = @strategy.captured_dag_graph(pending)
  let lookup = @strategy_view.graph_keyed_source_plan_input(graph).unwrap()
  let decisions = graph.bound_source_decisions().unwrap()
  guard @strategy_view.graph_bound_source_lookup_ports(graph, lookup.consumer).collect()
    is [(acquisition, slot)] &&
    slot.input == lookup.input else {
    fail("expected the original bound Lookup input")
  }
  assert_eq(
    decisions.lookup_left_acquisitions(acquisition).unwrap().length(),
    2,
  )
  assert_true(
    @strategy.borrow_bound_keyed_left_input(
      pending,
      acquisition,
      _ => None,
      1000,
      1000,
      borrow_managed=None,
    )
    is Err(NotReady),
  )
  assert_true(
    @strategy.captured_supplied_task_input(
      pending,
      lookup.consumer,
      input_index=lookup.input,
    )
    is Err(NotReady),
  )
  let owner = @strategy.graph_task_owner(graph, task).unwrap()
  let input = @strategy_view.graph_task_operation_receiving_slot(
    graph, task, owner, step, 0,
  ).unwrap()
  assert_true(
    @strategy.captured_task_input(pending, task, 1000, 1000, input_index=input)
    is Err(NotReady),
  )
  assert_false(@strategy.captured_task_completed(pending, task))
  let target = @strategy.captured_task_target(pending, task).unwrap()
  assert_true(@strategy.captured_task_output(pending, task, target) is None)
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_eq(before.attempts, 0)
  @strategy.stop_captured_dag(pending)
  assert_true(@strategy.retire_captured_task_consumers(pending))
  assert_false(
    @resources.ledger_usage_has_pending_resources(
      @resources.ledger_usage(ledger),
    ),
  )
}

///|
test "INFER over a listing UNION still needs the checked keyed input after Plan issuance" {
  let (fields, results, steps, environment) = keyed_listing_read_fixture()
  steps.push(
    @json.parse(
      (
        #|{"from":"joined","assert_rows":{"unique_by":["path"]},"as":"unique"}
      ),
    ),
  )
  steps.push(
    @json.parse(
      (
        #|{"from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"path","input":{"text":{"field":"path"}}},"as":"scored"}
      ),
    ),
  )
  results["answer"] = @json.parse(
    (
      #|{"from":"scored","fields":["path","outcome","value"]}
    ),
  )
  let prepared = match
    prepare_effect_free_client_program(
      Json::object(fields).stringify(),
      Json,
      client_composed_effect_test_environment(environment),
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(Graph(issue)) => fail("checked graph: " + @debug.to_string(issue))
    Err(_) => fail("INFER must check")
  }
  assert_eq(prepared_client_captured_prefix_count(prepared), 2)
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let limits = client_standard_pure_compilation_limits()
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    client_infer_graph_test_execution(prepared, occurrence=Some(occurrence)),
    prepared_client_values_sequence_limits(prepared),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  assert_true(client_infer_plan_native_keyed_read_profile(component) is None)
  assert_true(
    issue_prepared_client_multi_infer_compilation(
      prepared,
      [component],
      run_materials_manifests(),
      prepared_client_values_sequence_limits(prepared),
      limits.max_facts,
      limits.max_witnesses,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      source_free_policy=None,
    )
    is Ok(_),
  )
  let keyed = select_client_installed_keyed_source(prepared).unwrap().unwrap()
  assert_true(client_keyed_acquisition_matches_program(keyed, prepared))
  assert_true(
    client_keyed_acquisition_coordinates(keyed) is Some((_, task, step)) &&
    @strategy_view.graph_checked_source_lookup_port(prepared.graph, keyed.check)
    is Some(port) &&
    port.consumer == task &&
    @strategy_view.graph_task_operation_receiving_slot(
      prepared.graph,
      task,
      keyed.owner,
      step,
      1,
    ) ==
    Some(port.input),
  )
}

///|
test "generic Source-only keyed compiler retains real file-content inputs without a Native profile" {
  let (owner, keyed, declaration) = generic_file_effect_fixture()
  assert_true(
    @row_host.row_declaration_file_read_profile(
      declaration,
      declaration.views
      .iter()
      .find_first(view => view.resource == "contents")
      .unwrap().source_ref,
    )
    is None,
  )
  let measured = measure_client_effect_generic_keyed_plan_construction(
    owner,
    keyed,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_true(
    issue_client_effect_keyed_plan_graph(measured, 1, 100000, 100) is Err(_),
  )
  let graph = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  assert_true(client_effect_keyed_plan_graph_matches(graph, owner, keyed))
  let component = graph.component
  assert_true(physical_equal(component.original.fragments.acquisition, keyed))
  assert_true(component.barrier.wire.contains("actql-lookup/0.1"))
  assert_true(
    @encode.document_text(component.barrier_body).contains("resource"),
  )
  assert_false(
    component.barrier.wire.contains("actql-native-file-content-read"),
  )
  let (stage, task, step) = client_effect_keyed_plan_graph_coordinates(graph)
  let computation = @strategy.checked_effect_computation_graph(owner.graph)
  let interval = @strategy.graph_task_interval(computation, task).unwrap()
  assert_eq((interval.unit, interval.first), (stage, step))
  assert_eq(component.original.fragments.final_step, interval.end - 1)
  assert_eq(
    @strategy.graph_task_target(computation, task),
    Some(@pipeline.Step(component.original.fragments.final_step)),
  )
  let node_ids = Set([])
  for
    (fragment, bound) in [
      (component.left, measured.fragments[0].fragment),
      (component.barrier, measured.node),
      (component.joined, measured.fragments[1].fragment),
    ] {
    let node = parse_plan_identity_value(fragment.wire, 1000000, 100000, 100).unwrap()
    assert_true(
      @canonical.object_field(node, "node_id") is Some(@canonical.String(id)) &&
      id == fragment.node_id,
    )
    assert_false(node_ids.contains(fragment.node_id))
    node_ids.insert(fragment.node_id)
    let actual = content_construction_geometry(fragment.wire)
    assert_true(
      actual.0 <= bound.0 && actual.1 <= bound.1 && actual.2 <= bound.2,
    )
  }
  assert_eq(node_ids.length(), 3)
  let (foreign, foreign_keyed, _) = generic_file_effect_fixture()
  assert_false(client_effect_keyed_plan_graph_matches(graph, foreign, keyed))
  assert_false(
    client_effect_keyed_plan_graph_matches(graph, owner, foreign_keyed),
  )
  assert_true(
    measure_client_effect_generic_keyed_plan_construction(
      foreign,
      keyed,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedProgram),
  )
  assert_true(
    prepared_client_effect_keyed_plan_measurement_storage(owner, foreign_keyed)
    is None,
  )
  let geometry = prepared_client_effect_keyed_plan_measurement_storage(
    owner, keyed,
  ).unwrap()
  let (installed, installed_keyed, _) = generic_file_effect_fixture(
    installed_rows=true,
  )
  let installed_geometry = prepared_client_effect_keyed_plan_measurement_storage(
    installed, installed_keyed,
  ).unwrap()
  assert_true(
    @execution.preparation_representation_cost(geometry).unwrap() > 0L,
  )
  assert_eq(
    (
      geometry.record_headers,
      geometry.reference_slots,
      geometry.scalar_words,
      geometry.owned_utf16_units,
      geometry.owned_wire_bytes,
    ),
    (
      installed_geometry.record_headers,
      installed_geometry.reference_slots,
      installed_geometry.scalar_words,
      installed_geometry.owned_utf16_units,
      installed_geometry.owned_wire_bytes,
    ),
  )
}

///|
test "generic Source-only compiler refuses an unrelated non-file read contract" {
  let (owner, keyed) = source_effect_keyed_fixture()
  assert_true(
    measure_client_effect_generic_keyed_plan_construction(
      owner,
      keyed,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    )
    is Err(ForeignExecution),
  )
}

///|
test "split Source-only Effect defers only its original keyed port" {
  let (owner, keyed, _) = generic_file_effect_fixture(split=true)
  let graph = client_effect_program_view(owner).graph
  let (stage, task, step) = client_keyed_acquisition_coordinates(keyed).unwrap()
  guard @strategy_view.graph_keyed_source_plan_input(graph) is Some(slot) else {
    fail("checked split keyed port")
  }
  assert_eq(slot.consumer, task)
  let original = @strategy_view.graph_checked_source_lookup_port(
    graph,
    keyed.check,
  ).unwrap()
  assert_eq(
    (original.consumer, original.input, original.source_input),
    (slot.consumer, slot.input, slot.source_input),
  )
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, task, slot.input),
    Some(@execution.OperationOperand(step, 1)),
  )
  assert_false(@strategy.graph_ordered_inputs_complete(graph))
  let program = @strategy.graph_program(graph)
  assert_eq(@checked.unit_result_import_count(program, stage), Some(2))
  assert_true(
    prepared_client_effect_keyed_plan_measurement_storage(owner, keyed)
    is Some(_),
  )
  let capacity = run_materials_limits()
  issue_prepared_client_effect_compilation(
    owner,
    run_materials_manifests(),
    capacity.sequence,
    capacity.max_sequence_steps,
    capacity.max_sequence_work,
    capacity.max_evidence_bytes,
    capacity.max_evidence_nodes,
    capacity.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  |> ignore
  let measured = measure_client_effect_generic_keyed_plan_construction(
    owner,
    keyed,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  let keyed_plan = issue_client_effect_keyed_plan_graph(
    measured, 1000000, 100000, 100,
  ).unwrap()
  assert_true(client_effect_keyed_plan_graph_matches(keyed_plan, owner, keyed))
}

///|
test "split keyed Effect gives its Named Result and Writer their original producer ports" {
  let (owner, keyed, _) = generic_file_effect_fixture(
    split=true,
    named_result=true,
  )
  let graph = client_effect_program_view(owner).graph
  let (_, task, join) = client_keyed_acquisition_coordinates(keyed).unwrap()
  assert_eq(@strategy.graph_captured_prefix(graph), 2)
  let interval = @strategy.graph_task_interval(graph, task).unwrap()
  assert_eq((interval.first, interval.end), (join, join + 1))
  assert_eq(@strategy.graph_result_task(graph, 0), Some(task))
  guard owner.graph.graph_value().effect_members().get(0)
    is Some({ input: ResultPort(writer), .. }) else {
    fail("missing original Effect Result port")
  }
  let writer_task = @strategy.checked_effect_source_task(writer)
  let writer_step = join + 1
  assert_eq(owner.graph.graph_value().effect_members().length(), 1)
  assert_eq(
    @strategy.graph_stage_operation_task(graph, interval.unit, writer_step),
    Some(writer_task),
  )
  assert_eq(
    @results.port_target(
      @execution.managed_result_occurrence_port(
        @strategy.checked_effect_source_occurrence(writer),
      ),
    ),
    @pipeline.Step(writer_step),
  )
  let input_edges = graph
    .data_iter()
    .filter(edge => {
      edge.consumer == writer_task &&
      @strategy.data_edge_input_origin(edge) ==
      @execution.OperationOperand(writer_step, 0)
    })
    .to_array()
  guard input_edges is [original] else { fail("original Writer input") }
  assert_eq(original.producer, task)
  assert_eq(original.target, @pipeline.Step(join))
  let capacity = run_materials_limits()
  let compilation = issue_prepared_client_effect_compilation(
    owner,
    run_materials_manifests(),
    capacity.sequence,
    capacity.max_sequence_steps,
    capacity.max_sequence_work,
    capacity.max_evidence_bytes,
    capacity.max_evidence_nodes,
    capacity.max_evidence_depth,
    source_free_policy=None,
  ).unwrap()
  let transformed = client_effect_compilation_result_transformation(
      compilation, owner, 0,
    )
    .unwrap()
    .unwrap()
  assert_eq(client_result_transformation_task(transformed), task)
  assert_eq(client_result_transformation_name(transformed), "published")
  assert_eq(
    @results.port_target(
      @execution.managed_result_occurrence_port(transformed.occurrence),
    ),
    @pipeline.Step(join),
  )
}
