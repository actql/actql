///|
test "Content Effect Plan retains an original pre-generation branch and its captured input" {
  let (_, _, limits) = client_composed_effect_base_fixture()
  let base = admit_client_check_environment(
    local_normalization_environment_wire,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  // The destination branch is a real checked Step, not another Stage import.
  // The post-generation JOIN needs both that branch and the Content barrier.
  let document =
    #|{"version":"actql/0.1","id":"content-branch","stages":[{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"save","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"derive":{"filename":{"literal":"out.jsonl"}},"as":"destinations"},{"select":["id","amount"],"as":"payload"},{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id","amount"],"order_by":[{"id":"asc"}],"name":"out.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"},{"from":"attachment","join":{"with":"destinations","kind":"inner","on":[{"left":"name","right":"filename"}],"max_output_rows":2,"select":{"name":"left.name","id":"right.id"}},"as":"joined"},{"select":["name"]},{"derive":{"value":{"literal":1}},"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"save","result":"out"}}}}
  let (ordinary_wire, ordinary_cid) = client_local_product_default_environment(
    local_normalization_environment_wire,
    ordinary=true,
  ).unwrap()
  let ordinary = admit_client_check_environment(
    ordinary_wire,
    ordinary_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let ordinary_effect = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    client_composed_effect_test_environment(ordinary),
    None,
    [],
    { ..limits, program: client_standard_program_preparation_limits(), },
  ).unwrap()
  let ordinary_owner = client_effect_program_view(ordinary_effect)
  let policy = @checked.checked_host_capacity_policy(
    @strategy.graph_program(ordinary_owner.graph),
  )
  assert_true(@capacity_policy.ceiling(policy, "max_artifact_rows") is None)
  guard select_client_serialization_effect_output(ordinary_owner, None)
    is Ok(CompilerContent(ordinary_output)) else {
    fail(
      "the ordinary host byte ceiling must bound this checked Content output",
    )
  }
  let byte_limit = @capacity_policy.ceiling_value(
    @capacity_policy.ceiling(policy, "max_artifact_bytes").unwrap(),
  )
  assert_eq(ordinary_output.bytes.to_int64(), byte_limit)
  assert_eq(ordinary_output.rows.to_int64(), byte_limit)
  let effect = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    client_composed_effect_test_environment(base),
    None,
    [],
    { ..limits, program: client_standard_program_preparation_limits(), },
  ).unwrap()
  let owner = client_effect_program_view(effect)
  assert_eq(@strategy.graph_captured_prefix(owner.graph), 1)
  assert_eq(@checked.unit_count(@strategy.graph_program(owner.graph)), 2)
  prepare_client_query_acquisition(owner, 0, 0).unwrap() |> ignore
  let selection = select_client_effect_compiler(effect, None, [], None).unwrap()
  guard selection.content is CompilerContent(selected) else {
    fail("Missing checked Content output")
  }
  let component = issue_client_serialization_effect_component(
    owner,
    selected,
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_false(component.graph.wire.contains("REL.values"))
  let interval = @strategy.graph_task_interval(owner.graph, selected.task).unwrap()
  let join_step = 4
  let join_task = @strategy.graph_stage_operation_task(
    owner.graph,
    interval.unit,
    join_step,
  ).unwrap()
  let branch_step = 0
  let branch_task = @strategy.graph_stage_operation_task(
    owner.graph,
    interval.unit,
    branch_step,
  ).unwrap()
  assert_true(branch_task < selected.task && selected.task < join_task)
  let branch_input = @strategy_view.checked_operand_provenance(
    owner.graph,
    branch_task,
    branch_step,
    0,
  ).unwrap()
  let branch_sources = @strategy_view.checked_operand_source_receipts(
    branch_input,
  ).unwrap()
  assert_eq(branch_sources.length(), 1)
  assert_true(
    branch_sources.contains(@strategy_view.DirectInput(stage=0, input=0)),
  )
  let codec = client_standard_pure_compilation_limits()
  let manifests = run_materials_manifests()
  let construction : ClientEffectCompilationConstructionInput = {
    selection,
    normalization: None,
    sequence: run_materials_limits().sequence,
  }
  assert_true(
    prepared_client_effect_measurement_storage(construction, codec) is Ok(_),
  )
  let measured = measure_prepared_client_effect_compilation_construction(
    construction, manifests, codec,
  ).unwrap()
  let plan = issue_selected_client_effect_compilation(
    selection,
    manifests,
    construction.sequence,
    codec.max_facts,
    codec.max_witnesses,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
    None,
    measured.geometry.executable_plan,
  )
  let plan = match plan {
    Ok(value) => value
    Err(Graph(ContractMismatch)) => fail("Plan graph contract mismatch")
    Err(Graph(InvalidEdge)) => fail("Plan graph invalid edge")
    Err(Graph(_)) => fail("Plan graph failure")
    Err(Plan(_)) => fail("Executable Plan failure")
    Err(Compilation(_)) => fail("Task compilation failure")
    Err(Material(_)) => fail("Execution material failure")
    Err(Template(_)) => fail("Bound template failure")
    Err(UnsupportedProgram) => fail("Unsupported original Effect shape")
    Err(Serialization(_)) => fail("Content component failure")
    Err(EffectPlan(_)) => fail("Effect terminal plan failure")
    Err(Encoding) => fail("Effect compiler encoding failure")
    Err(_) => fail("Effect compilation failure")
  }
  let wire = client_task_executable_plan_wire(
    client_effect_compilation_plan(plan),
  )
  let graph_geometry = client_effect_compilation_construction_geometry(measured)
  let actual_plan = parse_plan_identity_value(
    wire,
    codec.max_wire_bytes,
    codec.max_nodes,
    codec.max_depth,
  ).unwrap()
  for
    (field, bound) in [
      ("nodes", graph_geometry.nodes),
      ("data_edges", graph_geometry.edges),
      ("root_refs", graph_geometry.roots),
    ] {
    assert_compilation_geometry_covers(
      bound,
      @canonical.object_field(actual_plan, field).unwrap(),
    )
  }
  // The final Plan gives the later JOIN one exact edge from the existing
  // Content node and one from its original pre-generation producer.
  guard @canonical.object_field(actual_plan, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("Missing completed Plan edges")
  }
  let join_node = client_compilation_task_node_id(join_task)
  for
    (operand, step, task, node) in [
      (0, selected.step, selected.task, component.output.node_id),
      (
        1,
        branch_step,
        branch_task,
        client_compilation_task_node_id(branch_task),
      ),
    ] {
    let checked = @strategy_view.checked_operand_provenance(
      owner.graph,
      join_task,
      join_step,
      operand,
    ).unwrap()
    let index = checked.operand_edge(owner.graph, join_task).unwrap()
    let edge = @strategy.graph_data_at(owner.graph, index).unwrap()
    assert_eq(@strategy.data_edge_producer(edge), task)
    assert_true(@strategy.data_edge_target(edge) == @pipeline.Step(step))
    let (port, _) = client_task_edge_input(owner.graph, edge).unwrap()
    let incoming = @canonical.array_values(edges).filter(edge => {
      let to = @canonical.object_field(edge, "to").unwrap()
      @canonical.object_field(to, "node_id")
      is Some(@canonical.String(receiving_node)) &&
      receiving_node == join_node &&
      @canonical.object_field(to, "port")
      is Some(@canonical.String(receiving_port)) &&
      receiving_port == port
    })
    assert_eq(incoming.length(), 1)
    let from = @canonical.object_field(incoming[0], "from").unwrap()
    assert_true(
      @canonical.object_field(from, "node_id")
      is Some(@canonical.String(published_node)) &&
      published_node == node,
    )
  }
}

///|
test "STORE Content distinguishes a later independent Direct receipt from its own operand coverage" {
  let (_, base, _) = generic_file_keyed_fixture_source(
    installed_rows=true,
    lookup_decoded_bytes=None,
  )
  let configuration =
    #|{"version":"actql-connectors/0.1","connections":{"destination":{"connector":"local","root":"../destination"}}}
  let limits : @row_host.LocalFileSourceDeclarationLimits = {
    max_files: 3,
    max_entries: 8,
    max_pages: 2,
    max_attempts: 2,
    max_listing_bytes: 65536,
    max_duration_ms: 1000,
    max_path_bytes: 100,
    max_page_bytes: 256,
  }
  let destination = admit_client_project_connections(configuration)
    .unwrap()
    .funded_local_files(0, limits.max_path_bytes, 32, _ => Ok(()), issue =>
      issue)
    .unwrap()
    .prepare_catalog_specification("/project/destination", limits)
    .unwrap()
    .issue()
    .unwrap()
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local","entries":[{"entry_id":"write-files","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["destination"]},"resource":{"any_of":["files"]},"operation":{"any_of":["files.write"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let target = destination
    .select_store_target(
      account,
      "operator",
      "sha256:" + "7".repeat(64),
      "sha256:" + "8".repeat(64),
    )
    .unwrap()
  let check = prepare_funded_client_project_local_file_check(
    base,
    [destination],
    account,
    "operator",
    _ => Ok(()),
    issue => issue,
    store_targets=[target],
  ).unwrap()
  let stores = @source_publication.published_store_targets(
    check.environment,
    check.publication,
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"serialize-before-later-direct","stages":[
    #|{"id":"serialize_first","inputs":{"files":{"connector":"local-files","resource":"files"}},
    #|"steps":[{"from":"files","select":["path"],"as":"rows"},
    #|{"from":"rows","assert_rows":{"unique_by":["path"]}},
    #|{"serialize":{"format":"jsonl","fields":["path"],"order_by":[{"path":"asc"}],"name":"out.jsonl","bounds":{"max_rows":3,"max_bytes":256}},"as":"file"}],
    #|"results":{"file":{"from":"file","fields":["name","content"]}}},
    #|{"id":"write","inputs":{"file":{"result":{"stage":"serialize_first","result":"file"}},
    #|"later":{"connector":"local-files","resource":"files"}},
    #|"steps":[{"from":"file","join":{"kind":"inner","with":"later","max_output_rows":3,"on":[{"left":"name","right":"path"}],"select":{"name":"left.name","content":"left.content"}},"as":"selected"}],
    #|"results":{"out":{"from":"selected","fields":["name","content"]}},
    #|"effects":{"save00":{"command":{"from":{"result":"out"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}}}],
    #|"results":{"answer":{"from":{"stage":"write","result":"out"}}}}
  let prepared = prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    check.environment,
    None,
    [],
    client_standard_effect_computation_limits(),
    store_targets=stores,
  ).unwrap()
  let owner = client_effect_program_view(prepared)
  let selected = select_client_serialization_effect_output(owner, None).unwrap()
  guard selected is CompilerContent(content) else {
    fail("expected the checked STORE input Content barrier")
  }
  let receiving = @strategy_view.checked_operand_provenance(
    owner.graph,
    content.task,
    content.step,
    0,
  ).unwrap()
  let first = @strategy_view.DirectInput(stage=0, input=0)
  // The imported Result is a pipeline input, but is not a Source request.
  let later = @strategy_view.DirectInput(stage=1, input=0)
  let required = @strategy_view.checked_operand_source_receipts(receiving).unwrap()
  assert_true(required.contains(first))
  assert_eq(required.length(), 1)
  assert_true(
    owner.graph.source_occurrence_addresses().to_array().contains(later),
  )
  assert_false(required.contains(later))
  assert_true(
    issue_selected_client_compiler_content_graph(
      owner,
      content,
      run_materials_limits().sequence,
      1000000,
      100000,
      100,
    )
    is Err(UnsupportedGraph),
  )
  // A checked Lookup has a different coverage path. Verify it reaches the
  // same Content operand without treating the later Direct read as its input.
  let keyed_document = document
    .replace(
      old="\"files\":{\"connector\":\"local-files\",\"resource\":\"files\"}}",
      new="\"files\":{\"connector\":\"local-files\",\"resource\":\"files\"},\"remote\":{\"connector\":\"local-files\",\"resource\":\"contents\"}}",
    )
    .replace(
      old="\"from\":\"files\",\"select\":[\"path\"],\"as\":\"rows\"",
      new="\"from\":\"files\",\"join\":{\"kind\":\"inner\",\"with\":\"remote\",\"on\":[{\"left\":\"resource\",\"right\":\"resource\"},{\"left\":\"version\",\"right\":\"version\"}],\"select\":{\"path\":\"left.path\"}},\"as\":\"rows\"",
    )
  let keyed = prepare_client_effect_computation(
    Unsubmitted,
    keyed_document,
    Json,
    check.environment,
    None,
    [],
    client_standard_effect_computation_limits(),
    store_targets=stores,
  ).unwrap()
  let keyed_owner = client_effect_program_view(keyed)
  guard select_client_serialization_effect_output(keyed_owner, None)
    is Ok(CompilerContent(keyed_content)) else {
    fail("expected the checked Lookup Content operand")
  }
  let acquisition = select_client_serialization_keyed_source(
      keyed_owner,
      keyed_content.task,
      keyed_content.step,
      1000000,
    )
    .unwrap()
    .unwrap()
  let lookup = @strategy_view.checked_source_occurrence_address(
    acquisition.check,
  ).unwrap()
  let keyed_receiving = @strategy_view.checked_operand_provenance(
    keyed_owner.graph,
    keyed_content.task,
    keyed_content.step,
    0,
  ).unwrap()
  let keyed_required = @strategy_view.checked_operand_source_receipts(
    keyed_receiving,
  ).unwrap()
  assert_true(keyed_required.contains(first))
  assert_true(keyed_required.contains(lookup))
  assert_eq(keyed_required.length(), 2)
  assert_false(keyed_required.contains(later))
  let direct = select_client_effect_direct_acquisition_occurrences(
    keyed, 1000000,
  ).unwrap()
  assert_eq(client_direct_acquisition_occurrence_count(direct), 2)
  let (_, _, later_task) = client_direct_acquisition_occurrence_at(direct, 1).unwrap()
  assert_true(keyed_content.task < later_task)
  assert_eq(
    client_direct_acquisition_occurrence_at(direct, 1).map(entry => {
      (entry.0, entry.1)
    }),
    Some((1, 0)),
  )
  let native_keyed = select_client_effect_single_keyed_acquisition(keyed)
    .unwrap()
    .unwrap()
  assert_true(physical_equal(native_keyed.check, acquisition.check))
  let construction = measure_client_effect_generic_keyed_plan_construction(
    keyed,
    native_keyed,
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  let graph = issue_client_effect_keyed_plan_graph(
    construction, 1000000, 100000, 100,
  ).unwrap()
  let (_, lookup_task, _) = client_effect_keyed_plan_graph_coordinates(graph)
  assert_true(lookup_task <= keyed_content.task)
  let component = issue_client_serialization_effect_component(
    keyed_owner,
    keyed_content,
    run_materials_limits().sequence,
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(component.serialization.task, keyed_content.task)
}
