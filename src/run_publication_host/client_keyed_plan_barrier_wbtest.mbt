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
  inline_listing~ : Bool = false,
  independent~ : (Bool, Bool)? = None,
  lookup_dependency_fixture~ : Bool = false,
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
  let document = if inline_listing {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array([Object(first), Object(main)]) &&
      first["inputs"] is Object(original) &&
      main["inputs"] is Object(inputs) &&
      original.get("files") is Some(files) else {
      fail("original listing input")
    }
    inputs["left_rows"] = files
    fields["stages"] = Json::array([Json::object(main)])
    Json::object(fields).stringify()
  } else {
    document
  }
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
  let document = if independent is Some((left, right)) {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) else {
      fail("original stages")
    }
    let keyed = stages[1].stringify()
    let direct =
      #|{"id":"main","inputs":{"left_rows":{"result":{"stage":"capture","result":"rows"}}},"from":"left_rows","steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}
    stages[1] = @json.parse(if left { keyed } else { direct })
    stages.push(
      @json.parse(
        (if right { keyed } else { direct }).replace(old="main", new="confirm"),
      ),
    )
    fields["results"] = @json.parse(
      (
        #|{"answer":{"from":{"stage":"main","result":"rows"}},"other":{"from":{"stage":"confirm","result":"rows"}}}
      ),
    )
    Json::object(fields).stringify()
  } else if plural {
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
  let document = if lookup_dependency_fixture {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[1] is Object(main) &&
      main["inputs"] is Object(inputs) &&
      main["steps"] is Array(steps) &&
      steps[0] is Object(keyed) &&
      fields["results"] is Object(results) else {
      fail("original keyed document")
    }
    // Two separate input ports borrow the same Result of the same producer.
    inputs["left_again"] = inputs["left_rows"]
    keyed["from"] = Json::string("left_twice")
    steps.insert(
      0,
      @json.parse(
        (
          #|{"from":"left_rows","join":{"with":"left_again","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"left.text","mime":"left.mime","version":"left.version"}},"as":"left_twice"}
        ),
      ),
    )
    stages.push(
      @json.parse(
        (
          #|{"id":"late","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}}
        ),
      ),
    )
    results["late_rows"] = @json.parse(
      "{\"from\":{\"stage\":\"late\",\"result\":\"rows\"}}",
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
  let occurrence = if plural || independent is Some(_) {
    let occurrences = prepared_client_composed_infer_occurrences(prepared).unwrap()
    assert_eq(occurrences.length(), 2)
    if independent is Some((false, true)) {
      occurrences[1]
    } else {
      occurrences[0]
    }
  } else {
    prepared_client_composed_infer_occurrence(prepared).unwrap()
  }
  let (stage, input, step) = checked_keyed_source_coordinates(
      prepared,
      Some(occurrence),
    )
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
fn shared_lookup_model_program(
  declared~ : Bool = false,
) -> (PreparedClientProgram, @publication.PublicationContract) raise {
  let (environment, profile) = client_keyed_plan_test_environment(
    plural=true,
    declared~,
  )
  let document =
    #|{"version":"actql/0.1","id":"shared-lookup-models","stages":[{"id":"listing","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}},{"id":"main","inputs":{"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}},"listed":{"result":{"stage":"listing","result":"rows"}}},"steps":[{"from":"listed","filter":"id <> ''","as":"left"},{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"joined"},{"from":"joined","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"second"}],"results":{"first":{"from":"first","fields":["id","outcome"]},"second":{"from":"second","fields":["id","outcome"]}}}],"results":{"first":{"from":{"stage":"main","result":"first"}},"second":{"from":{"stage":"main","result":"second"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  (prepared, profile)
}

///|
test "independent Model tasks share the same checked Lookup occurrence" {
  let (prepared, profile) = shared_lookup_model_program()
  guard prepared_client_composed_infer_occurrences(prepared)
    is Some([first, second]) else {
    fail("both independent Model tasks must belong to the checked Program")
  }
  assert_eq((first.stage, first.step, second.stage, second.step), (1, 3, 1, 4))
  assert_true(first.task < second.task)
  let path = prepared.graph
    .checked_source_lineage(second.stage, @pipeline.Step(second.step), 1000000)
    .unwrap()
  assert_false(path.reaches_step(first.stage, first.step))
  let (check, binding) = checked_keyed_source_original(
      prepared,
      Some(first),
      1000000,
    )
    .unwrap()
    .unwrap()
  let shared = bind_client_keyed_acquisition_original(
    KeyedPure(prepared),
    prepared,
    check,
    binding,
  ).unwrap()
  assert_true(client_infer_occurrence_matches_keyed_source(first, shared))
  assert_true(client_infer_occurrence_matches_keyed_source(second, shared))
  assert_false(model_effect_keyed_sibling_import_matches(first, second, shared))
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let first_ports = client_infer_direct_source_ports(first, direct).unwrap()
  let second_ports = client_infer_direct_source_ports(second, direct).unwrap()
  assert_eq(
    client_infer_keyed_receiving_inputs(first, shared, first_ports).map(receivers => {
      receivers.map(receiver => receiver.name())
    }),
    Some(["remote"]),
  )
  assert_eq(
    client_infer_keyed_receiving_inputs(second, shared, second_ports).map(receivers => {
      receivers.map(receiver => receiver.name())
    }),
    Some(["remote"]),
  )
  let (elsewhere, first_lookup, _) = client_keyed_plan_test_inputs(
    plural=true,
    independent=Some((true, true)),
  )
  let other = prepared_client_composed_infer_occurrences(elsewhere.owner).unwrap()[1]
  assert_false(
    client_infer_occurrence_matches_keyed_source(other, first_lookup),
  )
  assert_false(
    client_infer_occurrence_matches_keyed_source(second, first_lookup),
  )
  let graphs = [first, second].map(occurrence => {
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    let construction = measure_installed_client_composed_infer_graph_construction(
      occurrence,
      execution,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
      keyed_native_read=Some((shared, profile)),
    ).unwrap()
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
      construction=Some(construction),
      keyed_native_read=Some((shared, profile)),
    ).unwrap()
  })
  let complete = issue_prepared_client_multi_infer_task_plan_graph(
    prepared,
    graphs,
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let combined = parse_plan_identity_value(
    client_task_plan_graph_wire(complete),
    1000000,
    100000,
    100,
  ).unwrap()
  guard @canonical.object_field(combined, "nodes")
    is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(combined, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("same-Unit original Lookup consumers must have one compiled Plan")
  }
  let lookup = graphs[0].keyed.unwrap().component
  assert_true(
    client_compiled_lookup_original_matches(prepared, combined, lookup),
  )
  assert_false(
    client_compiled_lookup_original_matches(prepared, combined, {
      ..lookup,
      barrier: { ..lookup.barrier, logical_cid: graphs[0].barrier_cid, },
    }),
  )
  assert_false(
    client_compiled_lookup_original_matches(elsewhere.owner, combined, lookup),
  )
  let original = lookup.original
  for
    changed in [
      { ..original, request_schema_cid: original.output_contract_cid, },
      { ..original, output_contract_cid: original.request_schema_cid, },
      {
        ..original,
        lookup_execution_cid: @environment.model_execution_cid(
          graphs[0].execution,
        ),
      },
    ] {
    assert_false(
      client_compiled_lookup_original_matches(prepared, combined, {
        ..lookup,
        original: changed,
      }),
    )
  }
  assert_eq(
    @canonical.array_values(nodes)
    .filter(node => {
      client_keyed_plan_test_text(node, "profile_id") ==
      Some("actql-lookup/0.1")
    })
    .length(),
    1,
  )
  for graph in graphs {
    let held = graph.keyed.unwrap()
    assert_eq(held.component.left.logical_cid, lookup.left.logical_cid)
    let pipeline = @canonical.object_field(held.left_node, "pipeline").unwrap()
    assert_eq(
      @canonical.cid_value(pipeline, 1000000, 100000, 100),
      lookup.left.logical_cid,
    )
    assert_eq(
      @canonical.array_values(edges)
      .filter(edge => {
        @canonical.object_field(edge, "from").bind(port => {
          client_keyed_plan_test_text(port, "node_id")
        }) ==
        Some(lookup.joined.node_id) &&
        @canonical.object_field(edge, "to").bind(port => {
          client_keyed_plan_test_text(port, "node_id")
        }) ==
        Some(graph.input.node_id)
      })
      .length(),
      1,
    )
  }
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
    original.data,
    left,
    1000000,
    100000,
    100,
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
  assert_true(
    original.data.response_policy_cid != original.data.response_data_policy_cid,
  )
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
  assert_eq(graph.graph_nodes.length(), 2)
  assert_eq(graph.graph_edges.length(), 1)
  let complete = issue_prepared_client_multi_infer_task_plan_graph(
    occurrence.owner,
    [graph],
    client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let combined = parse_plan_identity_value(
    client_task_plan_graph_wire(complete),
    1000000,
    100000,
    100,
  ).unwrap()
  guard @canonical.object_field(combined, "nodes")
    is Some(@canonical.Array(nodes)) &&
    @canonical.object_field(combined, "data_edges")
    is Some(@canonical.Array(edges)) else {
    fail("the composed Plan must use the original nodes and edges")
  }
  for original in [left, barrier, joined, graph.input] {
    assert_eq(
      @canonical.array_values(nodes)
      .filter(node => {
        client_keyed_plan_test_text(node, "node_id") == Some(original.node_id)
      })
      .length(),
      1,
    )
  }
  let model_edges = @canonical.array_values(edges).filter(edge => {
    @canonical.object_field(edge, "to").bind(port => {
      client_keyed_plan_test_text(port, "node_id")
    }) ==
    Some(graph.input.node_id)
  })
  assert_eq(model_edges.length(), 1)
  assert_eq(
    @canonical.object_field(model_edges[0], "from").bind(port => {
      client_keyed_plan_test_text(port, "node_id")
    }),
    Some(joined.node_id),
  )
  assert_true(
    client_infer_required_profiles(graph).contains(
      ("actql-lookup/0.1", @environment.compiler_lookup_barrier_contract_cid()),
    ),
  )
  assert_true(graph.input.logical_cid != joined.logical_cid)
  assert_eq(graph.input_fragment_cid, graph.input.logical_cid)
  assert_eq(graph.input.output_contract_cid, joined.output_contract_cid)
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
    issue_client_keyed_plan_barrier(original.data, left, 1, 100000, 100)
    is Err(Encoding),
  )
  assert_true(physical_equal(original.data.policies.original, keyed.check))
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
// The original imported Result is already the left input. No dummy filter or
// replacement Source is introduced to manufacture a preceding Step.
test "keyed Model construction retains original imported Result as its direct left input" {
  let (occurrence, keyed, profile) = client_keyed_plan_test_inputs(
    imported_left=true,
  )
  assert_true(
    @acquisition.keyed_join_left(keyed.binding.join) is @pipeline.Input(_),
  )
  // The imported Result occupies the first pipeline port. Rechecking
  // completion with the Source request ordinal would pick that Result.
  let pipeline = @lower.pipeline(@lower.bound_preparation(keyed.owner))
  assert_eq(@acquisition.keyed_join_input(keyed.binding.join), 0)
  let slot = @strategy_view.graph_checked_source_lookup_port(
    occurrence.owner.graph,
    keyed.check,
  ).unwrap()
  assert_eq(slot.source_input, 1)
  assert_true(@pipeline.input_at(pipeline, 0) is Some(("left_rows", _)))
  assert_true(@pipeline.input_at(pipeline, 1) is Some(("remote", _)))
  assert_true(
    prepared_client_infer_graph_measurement_storage(
      occurrence,
      native_keyed=true,
    )
    is Some(_),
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
      assert_true(client_task_pipeline_forwards_input(input.left))
      let (left, joined) = issue_client_keyed_plan_fragments(
        input, 1000000, 100000, 100,
      ).unwrap()
      assert_eq(left.output_port, input.left.output)
      assert_true(input.left_input != input.right.input)
      guard parse_plan_identity_value(left.wire, 1000000, 100000, 100)
        is Some(left_node) &&
        @canonical.object_field(left_node, "input_contracts") is Some(contracts) else {
        fail("the left fragment must forward the single original input")
      }
      assert_eq(@canonical.object_field_count(contracts), Some(1))
      let barrier = prepare_client_keyed_plan_barrier_input(
        input, profile, 1000000, 1000000, 100000, 100,
      ).unwrap()
      assert_true(physical_equal(barrier.data.fragments, input))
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
      infer=Some(graph),
    ) {
    Ok(_) => ()
    Err(InvalidLimits) => fail("joined graph:invalid_limits")
    Err(UnsupportedGraph) => fail("joined graph:unsupported_graph")
    Err(Fragment(_)) => fail("joined graph:fragment")
    Err(Serialization(_)) => fail("joined graph:serialization")
    Err(Root(_)) => fail("joined graph:root")
    Err(InvalidEdge) => fail("joined graph:invalid_edge")
    Err(ContractMismatch) => fail("joined graph:contract_mismatch")
    Err(Encoding) => fail("joined graph:encoding")
  }
  let limits = client_standard_pure_compilation_limits()
  let sequence = client_standard_values_sequence_limits()
  let components = [graph]
  let geometry = measure_prepared_client_model_compilation_construction(
    occurrence.owner,
    components,
    run_materials_manifests(),
    sequence,
    limits,
  ).unwrap()
  let charged = Ref(0L)
  let compiled = issue_measured_client_multi_infer_compilation(
    occurrence.owner,
    components,
    run_materials_manifests(),
    sequence,
    geometry,
    source_free_policy=None,
    nodes_out=Some(charged),
  ).unwrap()
  let plan = @source.parse_json_bytes_measured(
    @utf8.encode(compiled.plan.plan.wire),
    {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
  ).unwrap()
  assert_true(plan.usage.input_bytes <= geometry.executable_plan.0)
  assert_true(plan.usage.nodes <= geometry.executable_plan.1)
  assert_true(plan.usage.depth <= geometry.executable_plan.2)
  assert_eq(charged.val, 2L * plan.usage.nodes.to_int64() - 1L)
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
      infer=Some(component),
    )
    is Err(UnsupportedGraph),
  )
}

///|
test "direct waiting inventory refuses keyed inputs before any physical read" {
  for imported in [false, true] {
    let (keyed, _, _) = client_keyed_plan_test_inputs(imported_left=imported)
    let program = @strategy.graph_program(keyed.owner.graph)
    let selectors = Ref(0)
    let available = _ => {
      selectors.val += 1
      true
    }
    assert_false(
      client_program_model_tasks_available(
        program,
        available,
        direct_sources_only=true,
      ),
    )
    assert_eq(selectors.val, 0)
    assert_true(client_program_model_tasks_available(program, available))
    assert_eq(selectors.val, 1)
    assert_false(client_model_sources_fit_direct_capture([keyed][:]))
  }
}

///|
test "Check and waiting Plan match listing and LOOKUP originals across result imports" {
  for imported in [false, true] {
    let (keyed, _, _) = client_keyed_plan_test_inputs(inline_listing=!imported)
    let program = @strategy.graph_program(keyed.owner.graph)
    let pair = Ref(None)
    let check : ClientModelLookupSelection = (a, b, c, d) => {
      pair.val = Some((a, b, c, d))
      true
    }
    assert_eq(
      client_program_model_tasks_available(
        program,
        _ => true,
        direct_sources_only=true,
        lookup=Some(check),
      ),
      true,
    )
    let selected : ClientModelLookupSelection = (a, b, c, d) => {
      pair.val == Some((a, b, c, d))
    }
    assert_eq(
      client_model_sources_fit_direct_capture([keyed][:], lookup=Some(selected)),
      true,
    )
    let (listing, l, content, r) = pair.val.unwrap()
    assert_true(listing != content && l != r)
    pair.val = Some((listing, l, content, l))
    assert_false(
      client_model_sources_fit_direct_capture([keyed][:], lookup=Some(selected)),
    )
    assert_false(
      client_program_model_tasks_available(
        program,
        _ => true,
        direct_sources_only=true,
        lookup=Some(selected),
      ),
    )
  }
}

///|
test "an imported Lookup Result supplies a single INFER through its declared Task slot" {
  let (environment, profile) = client_keyed_plan_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"keyed-model-result","stages":[{"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},"steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}},{"id":"joined","inputs":{"left":{"result":{"stage":"capture","result":"rows"}},"remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},"steps":[{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"matched"},{"from":"matched","assert_rows":{"unique_by":["id"]},"as":"unique"}],"results":{"rows":{"from":"unique","fields":["id","text"]}}},{"id":"main","inputs":{"received":{"result":{"stage":"joined","result":"rows"}}},"steps":[{"from":"received","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrence = prepared_client_composed_infer_occurrence(prepared).unwrap()
  let (check, binding) = checked_keyed_source_original(
      prepared,
      Some(occurrence),
      1000000,
    )
    .unwrap()
    .unwrap()
  let keyed = bind_client_keyed_acquisition_original(
    KeyedPure(prepared),
    prepared,
    check,
    binding,
  ).unwrap()
  let (source_stage, source_task, join_step) = client_keyed_acquisition_coordinates(
    keyed,
  ).unwrap()
  assert_true(source_stage < occurrence.stage && source_task < occurrence.task)
  assert_eq(occurrence.step, 0)
  let slot = @strategy_view.graph_task_operation_receiving_slot(
    prepared.graph,
    occurrence.task,
    occurrence.preparation,
    0,
    0,
  ).unwrap()
  assert_eq(
    @strategy.graph_task_input_origin_at(prepared.graph, occurrence.task, slot),
    Some(@execution.DeclaredInput(0)),
  )
  assert_true(
    @strategy_view.graph_task_operation_receiving_slot(
      prepared.graph,
      occurrence.task,
      keyed.owner,
      0,
      0,
    )
    is None,
  )
  let edges = prepared.graph
    .data_iter()
    .filter(edge => edge.consumer == occurrence.task && edge.input == slot)
    .to_array()
  guard edges is [original] else { fail("one authored Result input") }
  assert_eq(
    @strategy.graph_task_unit_index(prepared.graph, original.producer),
    Some(source_stage),
  )
  assert_eq(original.target, @pipeline.Step(join_step + 1))
  assert_true(client_infer_occurrence_matches_keyed_source(occurrence, keyed))
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  let ports = client_infer_direct_source_ports(occurrence, direct).unwrap()
  assert_eq(ports, [(0, "received")])
  assert_eq(
    client_infer_keyed_receiving_inputs(occurrence, keyed, ports).map(receivers => {
      receivers.map(receiver => receiver.name())
    }),
    Some(["received"]),
  )
  let (_, foreign, _) = client_keyed_plan_test_inputs()
  assert_false(
    client_infer_occurrence_matches_keyed_source(occurrence, foreign),
  )
  assert_true(
    client_infer_keyed_receiving_inputs(occurrence, foreign, ports) is None,
  )
  assert_true(
    prepared_client_infer_graph_measurement_storage(
      occurrence,
      native_keyed=true,
    )
    is Some(_),
  )
  let limits = client_standard_values_sequence_limits()
  let execution = client_infer_graph_test_execution(
    prepared,
    occurrence=Some(occurrence),
  )
  let construction = measure_installed_client_composed_infer_graph_construction(
    occurrence,
    execution,
    limits,
    1000000,
    100000,
    100,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  let model = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    limits,
    1000000,
    100000,
    100,
    construction=Some(construction),
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  assert_eq(client_infer_plan_lookup_task(model).unwrap(), source_task)
  assert_eq(model.input.output_port, "received")
  let issued = issue_installed_client_composed_infer_plan_graph(
    occurrence,
    execution,
    limits,
    1000000,
    100000,
    100,
    keyed_native_read=Some((keyed, profile)),
  ).unwrap()
  assert_eq(issued.input.wire, model.input.wire)
  assert_eq(issued.graph.wire, model.graph.wire)
  let plan = issue_prepared_client_multi_infer_task_plan_graph(
    prepared,
    [model],
    limits,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  guard @json.parse(plan.wire) is Object(fields) &&
    fields["data_edges"] is Array(edges) else {
    fail("issued Plan data edges")
  }
  assert_true(
    edges
    .iter()
    .any(edge => {
      edge is Object(fields) &&
      fields.get("to") is Some(Object(destination)) &&
      destination.get("node_id") == Some(Json::string(model.input.node_id)) &&
      destination.get("port") == Some(Json::string("received"))
    }),
  )
}

///|
test "Lookup evidence follows the reached Result alias through direct and projected Model input" {
  let (environment, profile) = client_keyed_plan_test_environment(plural=true)
  let document =
    #|{"version":"actql/0.1","id":"keyed-model-result-aliases","stages":[
    #|  {"id":"capture","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},
    #|   "steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],
    #|   "results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}},
    #|  {"id":"joined","inputs":{"left":{"result":{"stage":"capture","result":"rows"}},
    #|       "discarded":{"result":{"stage":"capture","result":"rows"}},
    #|       "remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}}},
    #|   "steps":[{"from":"left","join":{"with":"remote","kind":"inner","on":[{"left":"id","right":"id"}],
    #|       "select":{"id":"left.id","text":"right.text"}},"as":"matched"},
    #|       {"from":"matched","assert_rows":{"unique_by":["id"]},"as":"unique"}],
    #|   "results":{"rows":{"from":"unique","fields":["id","text"]}}},
    #|  {"id":"main","inputs":{"first_rows":{"result":{"stage":"joined","result":"rows"}},
    #|                        "second_rows":{"result":{"stage":"joined","result":"rows"}}},
    #|   "steps":[{"from":"first_rows","infer":{"contract":"model-task:risk-score.v1","key":"id",
    #|       "input":{"text":{"field":"text"}}},"as":"first"},
    #|       {"from":"second_rows","select":["id","text"],"as":"projected"},
    #|       {"from":"projected","infer":{"contract":"model-task:risk-score.v1","key":"id",
    #|       "input":{"text":{"field":"text"}}},"as":"second"}],
    #|   "results":{"first":{"from":"first","fields":["id","outcome"]},
    #|               "second":{"from":"second","fields":["id","outcome"]}}}],
    #| "results":{"first":{"from":{"stage":"main","result":"first"}},
    #|            "second":{"from":{"stage":"main","result":"second"}}}}
  let prepared = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = prepared.graph
  let port = @strategy_view.checked_unit_result_port(graph, 1, "rows").unwrap()
  let task = @strategy_view.graph_stage_target_task(
    graph,
    1,
    @results.port_target(port),
  ).unwrap()
  let owner = @strategy.graph_task_owner(graph, task).unwrap()
  let result = @execution.bind_managed_result_occurrence(owner, "rows", port).unwrap()
  let foreign = @strategy_view.checked_unit_result_port(graph, 0, "rows").unwrap()
  let foreign_task = @strategy_view.graph_stage_target_task(
    graph,
    0,
    @results.port_target(foreign),
  ).unwrap()
  let foreign_owner = @strategy.graph_task_owner(graph, foreign_task).unwrap()
  let unrelated = @execution.bind_managed_result_occurrence(
    foreign_owner, "rows", foreign,
  ).unwrap()
  assert_true(
    @strategy_view.checked_result_provenance(graph, task, unrelated) is Err(_),
  )
  let producer = @strategy_view.checked_result_provenance(graph, task, result).unwrap()
  guard producer.result_imports() is [imported] else {
    fail("the output must depend on one original import")
  }
  let program = @strategy.graph_program(graph)
  assert_eq(@checked.unit_result_import_count(program, 1), Some(2))
  assert_eq(imported.interface.input_name, "left")
  assert_eq(
    @checked.unit_result_import_at(program, 1, imported.ordinal).map(value => {
      value.input_name
    }),
    Some("left"),
  )
  let pipeline = @checked.unit_pipeline(program, 1).unwrap()
  for input in 0..<@pipeline.input_count(pipeline) {
    let name = @pipeline.input_at(pipeline, input).unwrap().0
    assert_eq(producer.receives_input(1, input), name != "discarded")
  }
  guard prepared_client_composed_infer_occurrences(prepared)
    is Some([first, second]) else {
    fail("both Model receivers must belong to the checked graph")
  }
  let (stage, input, step) = checked_keyed_source_coordinates(
      prepared,
      Some(first),
    )
    .unwrap()
    .unwrap()
  let keyed = prepare_client_keyed_acquisition(
    prepared,
    stage,
    input,
    1000000,
    join_step=Some(step),
  ).unwrap()
  let direct = select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap()
  for (occurrence, name) in [(first, "first_rows"), (second, "second_rows")] {
    let ports = client_infer_direct_source_ports(occurrence, direct).unwrap()
    assert_eq(ports, [(0, name)])
    assert_eq(
      client_infer_keyed_receiving_inputs(occurrence, keyed, ports).map(receivers => {
        receivers.map(receiver => receiver.name())
      }),
      Some([name]),
    )
    guard occurrence.input.provenance.result_imports() is [observed] &&
      client_infer_checked_source_receivers(occurrence, keyed.check)
      is Some([ImportedResult(selected)]) else {
      fail("expected the actual checked Result edge for this Model")
    }
    assert_true(physical_equal(selected, observed.interface))
    assert_eq(selected.input_name, name)
  }
  assert_eq((first.stage, first.step, second.stage, second.step), (2, 0, 2, 2))
  assert_eq((stage, step), (1, 0))
  let limits = run_materials_limits()
  let graphs = [first, second].map(occurrence => {
    let execution = client_infer_graph_test_execution(
      prepared,
      occurrence=Some(occurrence),
    )
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      limits.sequence,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
      keyed_native_read=Some((keyed, profile)),
    ).unwrap()
  })
  let wire = issued_plural_keyed_inventory(prepared, graphs)
  let restored = read_plural_client_infer_run_graphs(
    KeyedPure(prepared),
    wire,
    limits,
  ).unwrap()
  assert_eq(restored.length(), 2)
  let profile_wire = @publication.publication_contract_json(profile)
  for index, original in graphs {
    let actual = restored[index]
    assert_eq(actual.graph.wire, original.graph.wire)
    assert_eq(actual.input.output_port, original.input.output_port)
    let restored_profile = client_infer_plan_native_keyed_read_profile(actual).unwrap()
    assert_eq(
      @publication.publication_contract_json(restored_profile),
      profile_wire,
    )
  }
  guard @json.parse(profile_wire) is Object(fields) else {
    fail("the issued native profile must name its original Source")
  }
  assert_true(
    fields["physical_source_view_contract_cid"] !=
    fields["source_view_contract_cid"],
  )
  fields["source_view_contract_cid"] = fields["physical_source_view_contract_cid"]
  let substituted = Json::string(Json::object(fields).stringify())
  assert_true(
    read_plural_client_infer_run_graphs(
      KeyedPure(prepared),
      plural_keyed_inventory_profile(wire, 1, Some(substituted)),
      limits,
    )
    is Err(Input(MaterialsEvidence("infer_execution_contracts"))),
  )
}

///|
test "a later INFER importing the result borrows no second lookup" {
  let (consumer, lookup, _) = client_keyed_plan_test_inputs(plural=true)
  let occurrences = prepared_client_composed_infer_occurrences(consumer.owner).unwrap()
  let (stage, task, step) = client_keyed_acquisition_coordinates(lookup).unwrap()
  assert_eq(consumer.stage, stage)
  assert_true(task < consumer.task)
  assert_true(step < consumer.step)
  assert_true(
    consumer.owner.graph
    .data_iter()
    .any(edge => {
      edge.producer == task &&
      edge.consumer == consumer.task &&
      edge.operation_input == Some((consumer.step, 0))
    }),
  )
  assert_true(
    client_infer_occurrence_keyed_source_identity(occurrences[0]) is Some(_),
  )
  assert_true(
    client_infer_occurrence_keyed_source_identity(occurrences[1]) is None,
  )
  assert_true(
    client_model_sources_fit_direct_capture(
      occurrences[:],
      lookup=Some((_, _, _, _) => true),
    ),
  )
}

///|
test "independent Model stages retain just their own checked lookup ports in either order" {
  for shape in [(false, true), (true, false), (true, true)] {
    let (model, _, _) = client_keyed_plan_test_inputs(
      plural=true,
      independent=Some(shape),
    )
    let occurrences = prepared_client_composed_infer_occurrences(model.owner).unwrap()
    let coordinates : Array[(Int32, Int32, Int32)] = []
    for index, current in occurrences {
      let expected = if index == 0 { shape.0 } else { shape.1 }
      let selected = checked_keyed_source_coordinates(
        model.owner,
        Some(current),
      ).unwrap()
      assert_eq(selected is Some(_), expected)
      if selected is Some((stage, _, step)) {
        assert_true(stage == current.stage && step < current.step)
        assert_true(
          @strategy.graph_keyed_model_plan_inputs_complete(
            model.owner.graph,
            current.task,
            current.step,
          ),
        )
        let at = (stage, current.task, step)
        assert_false(coordinates.contains(at))
        coordinates.push(at)
      }
    }
    assert_eq(coordinates.length(), if shape == (true, true) { 2 } else { 1 })
    assert_true(
      client_model_sources_fit_direct_capture(
        occurrences[:],
        lookup=Some((_, _, _, _) => true),
      ),
    )
  }
}

///|
test "Effect Model requires only its own Lookup receipt behind a stage barrier" {
  let (first, _, profile) = client_keyed_plan_test_inputs(
    plural=true,
    independent=Some((true, true)),
  )
  let prepared = keyed_effect_original_prepared_fixture(first, 3)
  let occurrences = prepared_client_effect_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 2)
  let bounds = run_materials_limits()
  let graphs = []
  for occurrence in occurrences {
    let keyed = select_client_effect_model_keyed_acquisition(
        prepared, occurrence,
      )
      .unwrap()
      .unwrap()
    let execution = client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    )
    graphs.push(
      issue_installed_client_composed_infer_plan_graph(
        occurrence,
        execution,
        bounds.sequence,
        bounds.max_evidence_bytes,
        bounds.max_evidence_nodes,
        bounds.max_evidence_depth,
        keyed_native_read=Some((keyed, profile)),
      ).unwrap(),
    )
  }
  let graph = occurrences[0].owner.graph
  let later = client_infer_plan_lookup_task(graphs[1]).unwrap()
  assert_true(
    client_infer_plan_lookup_task(graphs[0]).unwrap() < occurrences[0].task,
  )
  assert_true(occurrences[0].task < later && later < occurrences[1].task)
  assert_true(
    graph
    .control_iter()
    .any(edge => {
      edge.predecessor == occurrences[0].task && edge.consumer <= later
    }),
  )
  let address = @strategy_view.checked_source_occurrence_address(
    client_keyed_acquisition_check(
      client_infer_plan_native_keyed_acquisition(graphs[1]).unwrap(),
    ),
  ).unwrap()
  assert_late_lookup_receipt_progress(
    graph,
    occurrences[0],
    occurrences[1],
    address,
  )
}

///|
test "independent same-Unit Lookup is still pending at the earlier Model approval" {
  let (environment, profile) = client_keyed_plan_test_environment(plural=true)
  let document =
    #|{"version":"actql/0.1","id":"lookup-after-independent-model","stages":[
    #|  {"id":"listing","inputs":{"files":{"connector":"lookup-fixture","resource":"files"}},
    #|   "steps":[{"from":"files","filter":"id <> ''"},{"select":["id","text","mime","version"],"as":"captured"}],
    #|   "results":{"rows":{"from":"captured","fields":["id","text","mime","version"]}}},
    #|  {"id":"main","inputs":{"listed":{"result":{"stage":"listing","result":"rows"}},
    #|     "first_remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"original"}},
    #|     "second_remote":{"connector":"lookup-fixture","resource":"contents","request":{"tenant":"second"}}},
    #|   "steps":[
    #|     {"from":"listed","filter":"id <> ''","as":"left"},
    #|     {"from":"left","join":{"with":"first_remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"first_join"},
    #|     {"from":"first_join","assert_rows":{"unique_by":["id"]},"as":"first_unique"},
    #|     {"from":"first_unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"first"},
    #|     {"from":"left","join":{"with":"second_remote","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id","text":"right.text"}},"as":"second_join"},
    #|     {"from":"second_join","assert_rows":{"unique_by":["id"]},"as":"second_unique"},
    #|     {"from":"second_unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"second"}],
    #|   "results":{"first":{"from":"first","fields":["id","outcome"]},"second":{"from":"second","fields":["id","outcome"]}}}],
    #| "results":{"first":{"from":{"stage":"main","result":"first"}},"second":{"from":{"stage":"main","result":"second"}}}}
  let pure = prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    client_standard_program_preparation_limits(),
  ).unwrap()
  let first = prepared_client_composed_infer_occurrences(pure).unwrap()[0]
  let prepared = keyed_effect_original_prepared_fixture(first, 2)
  guard prepared_client_effect_infer_occurrences(prepared)
    is Some([first, second]) else {
    fail("both Model occurrences belong to the checked Effect")
  }
  assert_eq((first.stage, first.step, second.stage, second.step), (1, 3, 1, 6))
  let bounds = run_materials_limits()
  let models = [first, second].map(occurrence => {
    let keyed = select_client_effect_model_keyed_acquisition(
        prepared, occurrence,
      )
      .unwrap()
      .unwrap()
    let execution = client_infer_graph_test_execution(
      occurrence.owner,
      occurrence=Some(occurrence),
    )
    issue_installed_client_composed_infer_plan_graph(
      occurrence,
      execution,
      bounds.sequence,
      bounds.max_evidence_bytes,
      bounds.max_evidence_nodes,
      bounds.max_evidence_depth,
      keyed_native_read=Some((keyed, profile)),
    ).unwrap()
  })
  let first_lookup = client_infer_plan_lookup_task(models[0]).unwrap()
  let later_lookup = client_infer_plan_lookup_task(models[1]).unwrap()
  assert_true(first_lookup < first.task && first.task < later_lookup)
  assert_true(later_lookup < second.task)
  let coordinates = models.map(model => {
    let acquisition = client_infer_plan_native_keyed_acquisition(model).unwrap()
    client_keyed_acquisition_coordinates(acquisition).unwrap()
  })
  assert_eq(coordinates, [
    (first.stage, first_lookup, 1),
    (second.stage, later_lookup, 4),
  ])
  let graph = first.owner.graph
  assert_eq(
    @strategy.graph_task_unit_index(graph, later_lookup),
    Some(first.stage),
  )
  let completed = FixedArray::make(@strategy.graph_task_count(graph), false)
  for _ in 0..<first.task {
    let do_next = @strategy.next_dependency_ready_task(graph, task => {
      completed[task]
    }).unwrap()
    assert_true(do_next < first.task)
    completed[do_next] = true
  }
  assert_eq(
    @strategy.next_dependency_ready_task(graph, task => completed[task]),
    Some(first.task),
  )
  assert_eq(
    @strategy.next_dependency_ready_task(
      graph,
      task => completed[task],
      first_task=later_lookup,
    ),
    Some(later_lookup),
  )
  assert_true(completed[first_lookup])
  assert_false(completed[later_lookup])
  let address = @strategy_view.checked_source_occurrence_address(
    client_keyed_acquisition_check(
      client_infer_plan_native_keyed_acquisition(models[1]).unwrap(),
    ),
  ).unwrap()
  assert_late_lookup_receipt_progress(graph, first, second, address)
}

///|
fn assert_late_lookup_receipt_progress(
  graph : @strategy_view.CheckedDAG,
  first : ClientInferOccurrence,
  second : ClientInferOccurrence,
  late : @strategy_view.SourceOccurrenceAddress,
) -> Unit raise {
  let cid = "sha256:" + "a".repeat(64)
  let late_cid = "sha256:" + "b".repeat(64)
  let fund = (_, _, _) => true
  let wire = client_run_source_progress_wire(
    () => {
      graph
      .source_occurrence_addresses()
      .map(address => {
        let position = if address == late {
          UnopenedSource
        } else {
          CommittedSource(Some(cid), 5L)
        }
        (address, position)
      })
    },
    65536,
    8192,
    fund,
  ).unwrap()
  let progress = read_client_run_source_progress_from_graph(
    wire, graph, 65536, 8192, fund,
  ).unwrap()
  let earlier = client_infer_occurrence_source_receipts(first).unwrap()
  let later = client_infer_occurrence_source_receipts(second).unwrap()
  assert_false(earlier.contains(late))
  assert_true(later.contains(late))
  assert_true(progress.verify_receipts(earlier) is Ok(_))
  assert_true(progress.verify_receipts(later) is Err(RequiredSourceUnavailable))
  let checkpoint = progress.checkpoint_source_captures(6L, 6L).unwrap()
  let entering = progress.start(late, 7L).unwrap()
  assert_true(
    entering.checkpoint_source_captures(6L, 7L)
    is Err(RequiredSourceUnavailable),
  )
  assert_true(entering.start(late, 8L) is Err(ForeignStart))
  assert_true(entering.verify_receipts(later) is Err(RequiredSourceUnavailable))
  assert_true(entering.receive(late, 8L, Some(cid), 9L) is Err(ForeignStart))
  assert_true(
    entering.receive(late, 7L, Some(late_cid), 7L) is Err(ForeignStart),
  )
  let saved = entering.receive(late, 7L, Some(late_cid), 9L).unwrap()
  let original_wire = saved.journal_wire(65536, 8192, fund).unwrap()
  let restored = read_client_run_source_progress_from_graph(
    original_wire, graph, 65536, 8192, fund,
  ).unwrap()
  assert_true(restored.verify_receipts(later) is Ok(_))
  assert_true(restored.start(late, 10L) is Err(ForeignStart))
  assert_eq(restored.checkpoint_source_captures(6L, 9L).unwrap(), checkpoint)
  assert_eq(restored.checkpoint_source_captures(8L, 9L).unwrap(), checkpoint)
  assert_true(
    restored.checkpoint_source_captures(6L, 8L) is Err(InvalidOriginal),
  )
  assert_eq(
    restored.checkpoint_source_captures(9L, 9L).unwrap().length(),
    checkpoint.length() + 1,
  )
  let originals = saved
    .occurrences()
    .filter_map(entry => {
      match entry.1 {
        Received(original) => Some((entry.0, original))
        _ => None
      }
    })
    .collect()
  assert_true(restored.verify_receipt_bodies(originals.iter()) is Ok(_))
  assert_true(
    restored.verify_receipt_bodies(
      originals.iter().filter(entry => entry.0 != late),
    )
    is Err(MissingReceipt),
  )
  assert_true(
    restored.verify_receipt_bodies(
      originals
      .iter()
      .map(entry => if entry.0 == late { (late, cid) } else { entry }),
    )
    is Err(UnexpectedReceipt),
  )
}
