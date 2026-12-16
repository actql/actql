///|
fn client_keyed_plan_test_environment(
  plural~ : Bool = false,
  declared~ : Bool = false,
) -> (@checked.CheckEnvironment, @publication.PublicationContract) raise {
  let schema = "{\"id\":{\"nullable\":false,\"type\":\"string\"},\"mime\":{\"nullable\":false,\"type\":\"string\"},\"text\":{\"nullable\":false,\"type\":\"string\"},\"version\":{\"nullable\":false,\"type\":\"string\"}}"
  let declaration = @row_host.generate_relation_row_declaration(
    "lookup-fixture",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "contents",
        resource_kind: "file",
        schema_wire: schema,
        schema_cid: "sha256:" + @sha.text_hex(schema).unwrap(),
        request_schema_wire: Some(
          "{\"additional_properties\":false,\"fields\":{\"id\":{\"nullable\":false,\"type\":\"string\"},\"tenant\":{\"nullable\":true,\"type\":\"string\"}},\"nullable\":false,\"type\":\"object\"}",
        ),
        facts_wire: Some(
          "{\"lookup_capacity\":{\"completeness\":\"complete_per_requested_key\",\"max_pages_per_request\":2,\"max_response_bytes_per_page\":4096,\"max_rows_per_key\":1,\"version\":\"actql-lookup-capacity/0.1\"}}",
        ),
        acquisition_wire: Some(
          "{\"authority\":\"read_content\",\"correlation\":{\"cardinality\":\"one\",\"identity\":[\"id\"],\"request_fields\":[\"id\"],\"response_fields\":[\"id\"]},\"kind\":\"fetch\"}",
        ),
      },
      {
        resource: "files",
        resource_kind: "file",
        schema_wire: schema,
        schema_cid: "sha256:" + @sha.text_hex(schema).unwrap(),
        request_schema_wire: None,
        facts_wire: None,
        acquisition_wire: None,
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 2,
      max_fields: 10,
    },
    classifications=Some([@environment.Internal, @environment.Internal]),
  ).unwrap()
  let view = declaration.views.filter(view => view.resource == "contents")[0]
  let (request, response) = @row_host.row_declaration_keyed_read_schema_identities(
    declaration,
    view.source_ref,
  ).unwrap()
  let profile = if declared {
    let bound = @row_host.bind_declared_file_read_profile(
      declaration,
      view.source_ref,
      declaration,
      "files",
      {
        identity: "id",
        name: "id",
        version: "version",
        media_type: "mime",
        content_utf8: "text",
        path: None,
        items_path: ["items"],
        key_path: ["id"],
      },
    ).unwrap()
    @row_host.row_declaration_file_read_profile(bound, view.source_ref).unwrap()
  } else {
    @publication.seal_publication_contract(
      "native_file_content_read",
      "{\"physical_source_view_contract_cid\":\"" +
      (if plural {
        declaration.views.filter(view => view.resource == "files")[0].view_cid
      } else {
        "sha256:" + "b".repeat(64)
      }) +
      "\",\"projection\":{\"content_utf8_field\":\"text\",\"identity_field\":\"id\",\"items_path\":[\"items\"],\"key_path\":[\"id\"],\"media_type_field\":\"mime\",\"name_field\":\"id\",\"path_field\":null,\"version_field\":\"version\"},\"request_schema_cid\":\"" +
      request +
      "\",\"response_schema_cid\":\"" +
      response +
      "\",\"source_view_contract_cid\":\"" +
      view.view_cid +
      "\",\"version\":\"actql-native-file-content-read/0.1\"}",
      16384,
      1024,
      20,
    ).unwrap()
  }
  let (base, _) = client_infer_prefix_test_environment()
  guard @json.parse(base) is Object(fields) else { fail("Model environment") }
  fields.remove("evidence_bundle_cid")
  fields["connector_catalogs"] = @json.parse("[" + declaration.catalog + "]")
  fields["connector_manifest"] = @json.parse(
    "{\"connectors\":[" +
    declaration.manifest_entry +
    "],\"version\":\"actql-connectors/0.1\"}",
  )
  let members = (bodies : Array[Json]) => {
    let entries = bodies.map(body => {
      let value = @canonical.from_json(body, 100000, 100, 1000000)
      (@canonical.cid_value(value, 1000000, 100000, 100), value)
    })
    entries.sort_by((a, b) => a.0.compare(b.0))
    @json.parse(
      "[" +
      entries
      .map(entry => @canonical.stringify_value(entry.1, 1000000, 100000, 100))
      .join(",") +
      "]",
    )
  }
  fields["contract_registry"] = members(
    declaration.contracts.map(body => @json.parse(body)),
  )
  fields["source_views"] = members(
    declaration.view_bodies.map(body => @json.parse(body)),
  )
  let (schemas, capabilities) = @row_host.row_declaration_evidence_members(
    declaration,
  )
  fields["schema_snapshots"] = members(schemas.map(body => @json.parse(body)))
  let caps = capabilities.map(body => @json.parse(body))
  for item in caps {
    guard item is Object(cap) && cap["capability_contract_cids"] is Array(ids) else {
      fail("capability")
    }
    ids.push(Json::string(@publication.publication_contract_identity(profile)))
    ids.sort_by((a, b) => a.stringify().compare(b.stringify()))
  }
  // The final body owns each member CID, including the installed read profile.
  fields["connector_capabilities"] = members(caps)
  guard fields["host_policy_profile"] is Object(policy) else {
    fail("Host policy")
  }
  policy["lookup_execution"] = @json.parse(
    "{\"max_network_attempts_per_request\":3,\"max_request_bytes_per_attempt\":4096,\"max_total_decoded_response_bytes\":32768,\"max_total_duration_ms\":30000,\"max_total_request_bytes\":32768,\"max_total_response_bytes\":32768,\"version\":\"actql-lookup-execution-policy/0.1\"}",
  )
  let unsigned = @canonical.from_json(
    Json::object(fields),
    100000,
    100,
    1000000,
  )
  let cid = @canonical.cid_value(unsigned, 1000000, 100000, 100)
  let wire = @canonical.stringify_value(
    @canonical.object_with_string_field(unsigned, "evidence_bundle_cid", cid).unwrap(),
    1000000,
    100000,
    100,
  )
  let environment = admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  (environment, profile)
}

///|
// Fresh authored compiler input; no Source IO, rows, physical authority or
// expected output is supplied by declaration generation.
fn client_keyed_plan_test_inputs(
  plural~ : Bool = false,
  declared~ : Bool = false,
  imported_left~ : Bool = false,
  joined_producer~ : Bool = false,
) -> (
  ClientInferOccurrence,
  ClientKeyedAcquisition,
  @publication.PublicationContract,
) raise {
  let (environment, profile) = client_keyed_plan_test_environment(
    plural~,
    declared~,
  )
  let document =
    #|{"version":"actql/0.1","id":"keyed-first-plan","stages":[{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}},{"id":"main","inputs":{"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}},"left_rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"from":"left_rows","filter":"id <> ''","as":"left"},{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let document = if joined_producer {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[0] is Object(producer) &&
      producer["inputs"] is Object(inputs) else {
      fail("joined original producer fixture")
    }
    inputs["right_files"] = @json.parse(
      "{\"connector\":\"lookup-fixture\",\"resource\":\"files\"}",
    )
    producer["from"] = Json::string("files")
    producer["steps"] = @json.parse(
      (
        #|[{"join":{"with":"right_files","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text","mime":"right.mime","version":"right.version"}},"as":"captured"}]
      ),
    )
    Json::object(fields).stringify()
  } else {
    document
  }
  let document = if imported_left {
    document.replace(
      old="{\"from\":\"left_rows\",\"filter\":\"id <> ''\",\"as\":\"left\"},{\"from\":\"left\",\"join\":",
      new="{\"from\":\"left_rows\",\"join\":",
    )
  } else {
    document
  }
  let document = if plural {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) else {
      fail("original keyed authored stages")
    }
    stages.push(
      @json.parse(
        (
          #|{"id":"confirm","inputs":{"reviewed":{"result":{"stage":"main","result":"rows"}}},"from":"reviewed","steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"confirm original"}}},"as":"confirmed"}],"results":{"rows":{"from":"confirmed","fields":["id","outcome","value"]}}}
        ),
      ),
    )
    fields["results"] = @json.parse(
      (
        #|{"answer":{"from":{"stage":"confirm","result":"rows"}}}
      ),
    )
    Json::object(fields).stringify()
  } else {
    document
  }
  let prepared = match
    prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(Syntax(_)) => fail("original keyed syntax")
    Err(Graph(_)) => fail("original keyed task graph")
    Err(Lowering(_)) => fail("original keyed lowering")
    Err(Binding(_)) => fail("original keyed binding")
    Err(ValuesProfileUnsupported) => fail("original keyed Values profile")
    Err(NeedsInputs(_)) => fail("original keyed missing input")
    Err(_) => fail("original keyed compiler preparation")
  }
  let occurrence = if plural {
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    assert_eq(occurrences.length(), 2)
    occurrences[0]
  } else {
    prepared_client_composed_infer_occurrence(prepared).unwrap()
  }
  let (stage, input, step) = client_composed_keyed_source_coordinates(prepared)
    .unwrap()
    .unwrap()
  let keyed = prepare_client_keyed_acquisition(
    prepared,
    stage,
    input,
    1000000,
    join_step=Some(step),
  ).unwrap()
  (occurrence, keyed, profile)
}

///|
test "actual checked left lookup and joined Fragments retain genuine ports and runtime policy without fake completed input" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs()
  let input = prepare_client_keyed_plan_fragment_inputs(
    occurrence,
    keyed,
    client_standard_values_sequence_limits(),
    100000,
  ).unwrap()
  let (left_geometry, joined_geometry) = measure_client_keyed_plan_fragments(
    input, 1000000, 100000, 100,
  ).unwrap()
  let (left, joined) = issue_client_keyed_plan_fragments(
    input, 1000000, 100000, 100,
  ).unwrap()
  for (fragment, geometry) in [(left, left_geometry), (joined, joined_geometry)] {
    let actual = content_construction_geometry(fragment.wire)
    assert_true(
      actual.0 <= geometry.fragment.0 &&
      actual.1 <= geometry.fragment.1 &&
      actual.2 <= geometry.fragment.2,
    )
  }
  let left_node = parse_plan_identity_value(left.wire, 1000000, 100000, 100).unwrap()
  assert_eq(
    @canonical.object_field_count(
      @canonical.object_field(left_node, "input_contracts").unwrap(),
    ),
    Some(1),
  )
  let original = prepare_client_keyed_plan_barrier_input(
    input, profile, 1000000, 1000000, 100000, 100,
  ).unwrap()
  let (barrier, original_body) = issue_client_keyed_plan_barrier(
    original, left, 1000000, 100000, 100,
  ).unwrap()
  let node = parse_plan_identity_value(barrier.wire, 1000000, 100000, 100).unwrap()
  let body = @canonical.object_field(node, "barrier").unwrap()
  assert_eq(
    client_keyed_plan_test_text(node, "profile_id"),
    Some("actql-lookup/0.1"),
  )
  let wire = @canonical.stringify_value(body, 1000000, 100000, 100)
  let admitted = @publication.admit_publication_contract(
    "lookup_barrier", wire, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(@encode.document_text(original_body), wire)
  let retained = issue_client_keyed_plan_component(
    original, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(@encode.document_text(retained.barrier_body), wire)
  assert_eq(
    @publication.publication_contract_identity(admitted),
    barrier.logical_cid,
  )
  assert_true(@canonical.object_field(body, "bounds") is None)
  assert_true(@canonical.object_field(body, "proof") is None)
  assert_eq(
    client_keyed_plan_test_text(body, "effective_request_classification"),
    Some("unknown"),
  )
  assert_eq(
    client_keyed_plan_test_text(body, "effective_response_data_policy_cid"),
    Some(@checked.source_execution_subject(keyed.check).response_policy_cid),
  )
  assert_true(original.response_policy_cid != original.response_data_policy_cid)
  let mapping = @canonical.object_field(body, "request_mapping").unwrap()
  assert_eq(
    client_keyed_plan_test_text(
      @canonical.object_field(mapping, "id").unwrap(),
      "field",
    ),
    Some("id"),
  )
  assert_eq(
    client_keyed_plan_test_text(
      @canonical.object_field(mapping, "tenant").unwrap(),
      "literal",
    ),
    Some("original"),
  )
  let joined_node = parse_plan_identity_value(joined.wire, 1000000, 100000, 100).unwrap()
  let ports = @canonical.object_field(joined_node, "input_contracts").unwrap()
  assert_eq(
    client_keyed_plan_test_text(ports, "input_0"),
    Some(left.output_contract_cid),
  )
  assert_eq(
    client_keyed_plan_test_text(ports, "input_1"),
    Some(barrier.output_contract_cid),
  )
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    construction=Some(construction),
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  assert_eq(graph.graph_nodes.length(), 4)
  assert_eq(graph.graph_edges.length(), 4)
  assert_true(
    client_infer_required_profiles(graph).contains(
      ("actql-lookup/0.1", @environment.compiler_lookup_barrier_contract_cid()),
    ),
  )
  assert_eq(graph.input.logical_cid, joined.logical_cid)
  assert_eq(graph.input_fragment_cid, joined.logical_cid)
  assert_true(
    physical_equal(
      client_infer_plan_native_keyed_read_profile(graph).unwrap(),
      profile,
    ),
  )
  let actual = content_construction_geometry(graph.graph.wire)
  assert_true(
    actual.0 <= construction.graph.0 &&
    actual.1 <= construction.graph.1 &&
    actual.2 <= construction.graph.2,
  )
}

///|
test "keyed first Plan refuses foreign original occurrence profile and codec exhaustion" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs()
  let (foreign, _, _) = client_keyed_plan_test_inputs()
  assert_true(
    prepare_client_keyed_plan_fragment_inputs(
      foreign,
      keyed,
      client_standard_values_sequence_limits(),
      100000,
    )
    is Err(_),
  )
  let input = prepare_client_keyed_plan_fragment_inputs(
    occurrence,
    keyed,
    client_standard_values_sequence_limits(),
    100000,
  ).unwrap()
  assert_true(
    prepare_client_keyed_plan_barrier_input(
      input, profile, 0, 1000000, 100000, 100,
    )
    is Err(_),
  )
  let wrong = @publication.seal_publication_contract(
    "lookup_barrier", "{}", 1000, 100, 20,
  )
  assert_true(wrong is Err(_))
  let original = prepare_client_keyed_plan_barrier_input(
    input, profile, 1000000, 1000000, 100000, 100,
  ).unwrap()
  let (left, _) = issue_client_keyed_plan_fragments(input, 1000000, 100000, 100).unwrap()
  assert_true(
    issue_client_keyed_plan_barrier(original, left, 1, 100000, 100)
    is Err(Encoding),
  )
  assert_true(physical_equal(original.policies.original, keyed.check))
}

///|
fn client_keyed_plan_test_text(
  value : @canonical.CanonicalValue,
  key : String,
) -> String? {
  match @canonical.object_field(value, key) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
test "read-only keyed Source is planned before its keys or response exist" {
  let (environment, _) = client_keyed_plan_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"keyed-read-plan","stages":[{"id":"first","inputs":{"remote":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"filter":"id <> ''"},{"select":["id","mime","text","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","mime","text","version"]}}},{"id":"second","inputs":{"remote":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"filter":"id <> ''"},{"select":["id","mime","text","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","mime","text","version"]}}},{"id":"main","inputs":{"first":{"result":{"stage":"first","result":"rows"}},"second":{"result":{"stage":"second","result":"rows"}},"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},"steps":[{"from":"first","join":{"with":"second","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"} },"as":"left_joined"},{"from":"left_joined","join":{"with":"remote","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","text"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = match
    prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(issue)) => raise @checked.diagnostic_cause(issue)
    Err(Syntax(issue)) => fail(@debug.to_string(issue))
    Err(Graph(issue)) => fail(@debug.to_string(issue))
    Err(Lowering(_)) => fail("read-only keyed Source lowering")
    Err(Binding(_)) => fail("read-only keyed Source binding")
    Err(NeedsInputs(_)) => fail("read-only keyed Source needs supplied input")
    Err(_) => fail("read-only keyed Source preparation")
  }
  let graph = prepared_client_graph(prepared)
  let live_slots = graph.supplied_slots_count()
  assert_eq(prepared_client_acquisition_count(prepared), 2)
  assert_false(@strategy.graph_ordered_inputs_complete(graph))
  assert_true(@strategy.graph_plan_inputs_complete(graph))
  let plan = issue_prepared_client_task_plan_graph(
    prepared,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(plan.result_plans.length(), 1)
  assert_eq(client_result_plan_name(plan.result_plans[0]), "answer")
  assert_eq(graph.supplied_slots_count(), live_slots)
  assert_false(@strategy.graph_ordered_inputs_complete(graph))
}

///|
// The original imported Result is already the left input. No dummy filter or
// replacement Source is introduced to manufacture a preceding Step.
test "keyed Model construction retains original imported Result as its direct left input" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs(
    imported_left=true,
  )
  assert_true(
    @acquisition.keyed_join_left(keyed.binding.join) is @pipeline.Input(_),
  )
  assert_true(
    client_keyed_plan_metadata_storage(occurrence) is Some(_),
    msg="original imported Result left metadata must remain measurable",
  )
  match
    prepare_client_keyed_plan_fragment_inputs(
      occurrence,
      keyed,
      client_standard_values_sequence_limits(),
      100000,
    ) {
    Ok(input) => {
      assert_eq(@lower.sequence_count(input.left.sequence), 0)
      let (left, joined) = issue_client_keyed_plan_fragments(
        input, 1000000, 100000, 100,
      ).unwrap()
      assert_eq(left.output_port, input.left.output)
      assert_eq(input.left_sources.length(), 1)
      let barrier = prepare_client_keyed_plan_barrier_input(
        input, profile, 1000000, 1000000, 100000, 100,
      ).unwrap()
      assert_true(physical_equal(barrier.fragments, input))
      assert_eq(joined.output_port, input.joined.output)
    }
    Err(_) => fail("original imported Result left fragment is unsupported")
  }
}

///|
test "keyed Model whole graph preserves one imported Result from two original Source ports" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs(
    imported_left=true,
    joined_producer=true,
  )
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let graph = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  match
    issue_client_task_plan_graph(
      occurrence.owner,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
      false,
      [],
      infer=Some(graph),
    ) {
    Ok(_) => ()
    Err(InvalidLimits) => fail("joined graph:invalid_limits")
    Err(UnsupportedGraph) => fail("joined graph:unsupported_graph")
    Err(Fragment(_)) => fail("joined graph:fragment")
    Err(Root(_)) => fail("joined graph:root")
    Err(InvalidEdge) => fail("joined graph:invalid_edge")
    Err(ContractMismatch) => fail("joined graph:contract_mismatch")
    Err(Encoding) => fail("joined graph:encoding")
  }
}

///|
test "joined keyed Result graph refuses foreign owner and invalid original Model coordinates" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs(
    imported_left=true,
    joined_producer=true,
  )
  let execution = client_infer_graph_test_execution(
    occurrence.owner,
    occurrence=Some(occurrence),
  )
  let component = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  assert_true(
    @strategy.graph_keyed_model_plan_inputs_complete(
      occurrence.owner.graph,
      component.task,
      component.source_ordinal,
    ),
  )
  for
    (task, step) in [
      (-1, component.source_ordinal),
      (100000, component.source_ordinal),
      (component.task, -1),
    ] {
    assert_false(
      @strategy.graph_keyed_model_plan_inputs_complete(
        occurrence.owner.graph,
        task,
        step,
      ),
    )
  }
  let (foreign, _, _) = client_keyed_plan_test_inputs(
    imported_left=true,
    joined_producer=true,
  )
  assert_true(
    issue_client_task_plan_graph(
      foreign.owner,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
      false,
      [],
      infer=Some(component),
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "pure keyed Source waits for the selected producer from both original captures" {
  pure_keyed_selected_source(whole=false)
}

///|
test "pure keyed Source uses the same DAG with whole inputs" {
  pure_keyed_selected_source(whole=true)
}

///|
fn pure_keyed_selected_source(whole~ : Bool) -> Unit raise {
  let (environment, _) = client_keyed_plan_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"pure-keyed-source","stages":[{"id":"first","inputs":{"remote":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"filter":"id <> ''"},{"select":["id","mime","text","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","mime","text","version"]}}},{"id":"second","inputs":{"remote":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"filter":"id <> ''"},{"select":["id","mime","text","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","mime","text","version"]}}},{"id":"main","inputs":{"first":{"result":{"stage":"first","result":"rows"}},"second":{"result":{"stage":"second","result":"rows"}},"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},"steps":[{"from":"first","join":{"with":"second","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"} },"as":"left_joined"},{"from":"left_joined","join":{"with":"remote","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","text"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = prepared.graph
  assert_eq(@strategy.graph_captured_prefix(graph), 2)
  let first = @strategy.graph_stage_operation_task(graph, 2, 0).unwrap()
  let keyed = prepare_client_keyed_acquisition(
    prepared,
    2,
    0,
    1000000,
    join_step=Some(1),
  ).unwrap()
  let (_, consumer, _) = client_keyed_acquisition_coordinates(keyed).unwrap()
  assert_true(first < consumer)
  let fragment = Some(product_test_fragment_wire())
  let ordered = Some(compiler_registered_ordered_wire())
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    compiler_registered_body_wire(),
    compiler_registered_values_wire(),
    fragment,
    ordered,
  ).unwrap()
  let execution = string_try_number_execution_limits()
  let row_wire = "{\"id\":\"shared\",\"mime\":\"text/plain\",\"text\":\"source\",\"version\":\"v1\"}"
  let ledger = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 32,
    holdings: 32,
    transfer_bytes: 2000000L,
    retained_bytes: 200000000L,
    execution_bytes: 268435456L,
  }).unwrap()
  let (open, captures, originals) = if whole {
    let acquisitions = Array::makei(2, stage => {
      prepare_client_source_acquisition(prepared, stage, 0).unwrap()
    })
    let physical = @strategy.prepare_source_inputs_dag(graph, acquisitions).unwrap()
    let sources = acquisitions.mapi((task, acquisition) => {
      let owner = @strategy.graph_task_owner(graph, task).unwrap()
      let sequence = @lower.prepare_sequence_prefix(
        owner,
        0,
        run_materials_limits().sequence,
      ).unwrap()
      guard @acquisition.source_acquisition_input(acquisition)
        is @pipeline.Input(input) else {
        abort("whole Source input")
      }
      let rows = @execution.capture_input(
        owner,
        input,
        [scalar_profile_cursor(row_wire)],
        max_rows=1,
        execution.rows.input_values,
      ).unwrap()
      let read = @execution.prepare_supplied_relation_read(owner, input, rows, () => {
        true
      }).unwrap()
      let port = @query.prepare_trusted_source_input_capture_port(
        whole_source_capture_contracts(),
        sequence,
        acquisition,
        @checked.source_identity(@strategy.graph_program(graph)),
        4,
        256,
        fn(proof) {
          if physical_equal(proof, read) {
            Some((read, 64))
          } else {
            None
          }
        },
      ).unwrap()
      @query.capture_verified_source_input(port, read).unwrap()
    })
    (
      defer_keyed => {
        @strategy.open_source_inputs_dag(
          physical,
          sources,
          ledger,
          defer_selected_keyed=defer_keyed,
        )
      },
      sources,
      acquisitions.map(value => WholeSourceOriginal(value)),
    )
  } else {
    let sources = Array::makei(2, stage => {
      let requirement = @local_query_time.prepare_local_query_requirement(
        prepared,
        stage,
        0,
        contracts,
        compiler_registered_values_wire(),
        fragment,
        ordered,
      ).unwrap()
      let sequence = @planning.query_material_owner(
        @planning.query_requirement_material(requirement),
      )
      let receipt = @query.admit_query_receipt(
        sequence,
        [scalar_profile_cursor(row_wire)],
        1,
        execution.rows.input_values,
      ).unwrap()
      let completed = @query.execute_query_receipt(sequence, receipt, execution).unwrap()
      let target = @acquisition.query_acquisition_capture(
        @query.query_sequence_requirement(sequence),
      )
      let output = @execution.completed_output(completed, target).unwrap()
      let port = @query.prepare_trusted_capture_port(
        sequence,
        @planning.query_requirement_program(requirement),
        fn(_ : Unit) { Some((output, 64)) },
      ).unwrap()
      (@query.capture_verified_source(port, ()).unwrap(), requirement)
    })
    (
      defer_keyed => {
        @strategy.open_multi_captured_dag(
          graph,
          sources.mapi((stage, value) => (stage, value.0)),
          ledger,
          defer_selected_keyed=defer_keyed,
        )
      },
      sources.map(value => value.0),
      sources.map(value => QuerySourceOriginal(value.1)),
    )
  }
  assert_true(open(false) is Err(_))
  let run = open(true).unwrap()
  assert_eq(
    @strategy.next_captured_task(run),
    Some(if whole { 0 } else { first }),
  )
  assert_true(
    prepare_client_keyed_selected_left_read(keyed, run, 100, 1000)
    is Err(ForeignLeft),
  )
  let sequences = @local_query_time.prepare_client_local_sequences(
    prepared,
    contracts,
    compiler_registered_values_wire(),
    fragment,
    ordered,
  ).unwrap()
  let compute = []
  for task in @strategy.captured_compute_first_task(run)..<sequences.length() {
    compute.push(sequences[task])
  }
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let installed = @local_driver.configure_local_compute(
    @host_driver.open_dispatch_driver(run),
    registry,
    registration,
    {
      sequences: compute,
      managed_providers: [],
      managed_capacity: {
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: 100,
        max_value_bytes: 10000,
        common_fragment: None,
      },
      execution,
      measurement: {
        max_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
      max_work: 100000,
    },
  ).unwrap()
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: execution.rows.input_values,
      wire: {
        max_columns: 10,
        max_order_work: 10000,
        max_bytes: 20000,
        max_nodes: 10000,
        max_depth: 20,
      },
      row: {
        max_bytes: 1024,
        max_nodes: 32,
        max_depth: 6,
        max_text_bytes: 1024,
      },
      max_batch_bytes: 256,
    },
    None,
  ).unwrap()
  let completed_tasks : Array[
    (
      @local_driver.LocalManagedDispatchOperations[Int32],
      @execution.ManagedCompletedOutput[Int32],
    )?,
  ] = Array::make(sequences.length(), None)
  let execute = (task, outputs) => {
    let producers = @strategy.captured_next_managed_producers(run)
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        outputs,
        @execution.process_managed_obligations(owner),
        0L,
      )
      .unwrap()
      .unwrap()
    @strategy.select_captured_managed_registration(run, task, registration).unwrap()
    let operations = @local_driver.start_local_managed_dispatch_node(dispatch).unwrap()
    for transfer in operations.inputs {
      let port = @execution.managed_producer_read_input_index(transfer.input)
      let (sender, completed) = completed_tasks[producers[port]].unwrap()
      for row in 0..<@execution.managed_completed_output_row_count(completed) {
        (transfer.append)((sender.output_row)(row).unwrap()).unwrap()
      }
      (transfer.finish)().unwrap()
    }
    let mut complete = false
    for _ in 0..<1000 {
      match (operations.advance)(64) {
        Ok(progress) => {
          assert_false(progress.await_io, msg="task \{task} awaits input")
          assert_false(progress.waiting, msg="task \{task} is waiting")
          assert_true(
            progress.settlement is None,
            msg="task \{task} needs settlement",
          )
          if progress.complete {
            complete = true
            break
          }
        }
        Err(@local_driver.Configuration(@connector.InputUnavailable)) =>
          fail("task \{task}: input unavailable")
        Err(@local_driver.Configuration(@connector.InvalidLimits)) =>
          fail("task \{task}: invalid limits")
        Err(@local_driver.Configuration(@connector.Execution(_))) =>
          fail("task \{task}: sequence execution")
        Err(@local_driver.Configuration(@connector.ComputeUnsupported)) =>
          fail("task \{task}: compute unsupported")
        Err(@local_driver.Configuration(_)) =>
          fail("task \{task}: other configuration")
        Err(_) => fail("task \{task}: execution failed")
      }
    }
    assert_true(complete)
    (operations.prepare_finalization)(0, operations.storage_bytes, () => true).unwrap()
    for _ in 0..<100 {
      if (operations.advance_finalization)(64).unwrap().complete {
        break
      }
    }
    (operations.settle)().unwrap()
    let completed = (operations.complete)(0, operations.storage_bytes, () => {
      true
    }).unwrap()
    completed_tasks[task] = Some((operations, completed))
    (operations, completed)
  }
  if whole {
    for task in 0..<2 {
      execute(task, [@local_driver.local_managed_supplied_relation_input()])
      |> ignore
    }
  }
  let left_inputs = if whole {
    [0, 1].map(task => {
      let (_, completed) = completed_tasks[task].unwrap()
      @local_driver.local_managed_relation_output(completed)
    })
  } else {
    [
      @local_driver.local_managed_captured_relation_input(),
      @local_driver.local_managed_captured_relation_input(),
    ]
  }
  let (operations, completed) = execute(first, left_inputs)
  let original = (operations.publication_output)(completed).unwrap()
  assert_eq((operations.output_rows)(), 1)
  assert_eq(@strategy.next_captured_task(run), Some(consumer))
  @strategy.retain_captured_selected_keyed_producer(
    run, consumer, 1, completed, original, 100, 1000,
  ).unwrap()
  |> ignore
  let left = prepare_client_keyed_selected_left_read(keyed, run, 100, 1000).unwrap()
  assert_eq(client_keyed_left_read_rows(left), Some(1))
  let foreign = @resources.create_ledger(
    @resources.ledger_admission_limits(ledger),
  ).unwrap()
  assert_true(
    start_client_keyed_lookup_input(left, foreign, 4096, 10000) is Err(_),
  )
  let lookup = start_client_keyed_lookup_input(left, ledger, 4096, 10000).unwrap()
  let other = open(true).unwrap()
  assert_true(
    bind_client_keyed_selected_lookup_input(other, lookup) is Err(ForeignLeft),
  )
  assert_true(bind_client_keyed_selected_lookup_input(run, lookup) is Err(_))
  let preparation = start_client_keyed_lookup_request(lookup, 0).unwrap()
  let request = for _ in 0..<100 {
    match advance_client_keyed_lookup_request(lookup, preparation) {
      ClientKeyedRequestComplete(value, ..) => break value
      ClientKeyedRequestContinue(..) => ()
      ClientKeyedRequestFailed(_, ..) => fail("original lookup request failed")
    }
  } nobreak {
    fail("original lookup request did not complete")
  }
  assert_true(
    client_keyed_request_wire(request, 4096, 1000, 32)
    .unwrap()
    .contains("shared"),
  )
  assert_eq(find_client_keyed_lookup_response(lookup, request).unwrap(), -1)
  observe_client_keyed_request_attempt(request, 0L, 0L).unwrap()
  observe_client_keyed_response(request, 64L, 64L, 1L).unwrap()
  finish_client_keyed_request_io(request, 1L).unwrap()
  let right = @query.keyed_response_input_index(keyed.owner, keyed.binding.join).unwrap()
  let response = @execution.capture_input(
    keyed.owner,
    right,
    [
      scalar_profile_cursor(
        "{\"id\":\"shared\",\"mime\":\"text/plain\",\"text\":\"right original\",\"version\":\"v1\"}",
      ),
    ],
    max_rows=1,
    execution.rows.input_values,
  ).unwrap()
  let right_read = @execution.prepare_supplied_relation_read(
    keyed.owner,
    right,
    response,
    () => true,
  ).unwrap()
  begin_client_keyed_lookup_response(lookup, request, right_read).unwrap()
  for _ in 0..<100 {
    if advance_client_keyed_lookup_input(lookup, 64).unwrap() {
      break
    }
  }
  let authority = "sha256:" + "a".repeat(64)
  let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
  let started = "2026-11-11T00:00:00.000Z"
  let ended = "2026-11-11T00:00:01.000Z"
  let observation = issue_client_keyed_lookup_observation(
    lookup, authority, ended,
  ).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 1000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 100,
  }
  let recorded = captures.mapi((task, capture) => {
    let identity = @query.identify_captured_source_relation(
      capture,
      1,
      execution.rows.input_values,
      wire,
      wire,
      { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 100, },
      1000,
    ).unwrap()
    let (logical, facts) = match originals[task] {
      WholeSourceOriginal(acquisition) =>
        (
          issue_captured_whole_source_input_logical(
            graph,
            capture,
            identity,
            acquisition,
            task~,
          ).unwrap(),
          @planning.source_acquisition_evidence_facts(acquisition).unwrap(),
        )
      QuerySourceOriginal(requirement) =>
        (
          issue_captured_source_input_logical(
            graph,
            capture,
            identity,
            requirement,
            task~,
          ).unwrap(),
          @planning.query_requirement_source_evidence_facts(requirement).unwrap(),
        )
    }
    let source = @publication.seal_completed_source_observation({
      input: logical,
      source_ref: facts.source_ref,
      source_contract_cid: facts.source_contract_cid,
      schema_evidence_cid: facts.carrier_schema_contract_cid,
      capability_evidence_cid: "sha256:" + "b".repeat(64),
      authority_scope_cid: authority,
      source_data_policy_cid: facts.source_data_policy_cid,
      data_classification: facts.data_classification,
      source_view_contract_cid: facts.source_view_contract_cid,
      observed_at: ended,
      snapshot_ref: "direct-" + task.to_string(),
    }).unwrap()
    (identity, logical, source)
  })
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    authority,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "pure-keyed", "original-run", started, "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let issue = verified_run => {
    issue_client_compiled_selected_keyed_invocation(
      compiled,
      definition,
      verified_run,
      captures,
      recorded.map(value => value.0),
      originals,
      recorded.map(value => value.2),
      recorded.map(value => value.1),
      observation,
      authority,
      policy,
      started,
      ended,
      1000000,
      100000,
      100,
    )
  }
  assert_true(issue(run) is Err(_))
  bind_client_keyed_selected_lookup_input(run, lookup).unwrap()
  assert_true(bind_client_keyed_selected_lookup_input(run, lookup) is Err(_))
  assert_true(issue(other) is Err(_))
  let (original_observation, _) = issue(run).unwrap()
  let body = parse_plan_identity_value(
    @publication.run_evidence_value_json(original_observation),
    1000000,
    100000,
    100,
  ).unwrap()
  guard @canonical.object_field(body, "source_evidence_cids")
    is Some(@canonical.Array(values)) else {
    fail("missing Source observations")
  }
  let expected = recorded.map(value => {
    @publication.run_evidence_value_identity(value.2)
  })
  expected.push(@publication.run_evidence_value_identity(observation.source))
  let listed = @canonical.array_values(values)
  assert_eq(listed.length(), expected.length())
  for index, cid in expected {
    assert_true(listed[index] is @canonical.String(actual) && actual == cid)
  }
  let read = @strategy.captured_supplied_task_input(
    run,
    consumer,
    input_index=1,
  ).unwrap()
  assert_eq(@execution.supplied_relation_read_row_count(read), 1)
  let (join, joined) = execute(consumer, [
    @local_driver.local_managed_captured_relation_input(),
    @local_driver.local_managed_supplied_relation_input(),
  ])
  let output = (join.publication_output)(joined).unwrap()
  assert_eq(@execution.completed_row_count(output), 1)
  assert_true(
    @execution.completed_cell(output, 0, 1)
    is Some(@execution.Text("right original")),
  )
  @strategy.stop_captured_dag(other)
  stop_client_keyed_lookup_input(lookup)
  assert_true(cleanup_client_keyed_lookup_input(lookup, 64).unwrap())
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
}
