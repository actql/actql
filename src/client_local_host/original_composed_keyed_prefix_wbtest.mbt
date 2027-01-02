///|
// Real checked two-Direct/Keyed/Model owners and actual in-memory Row runs.
// The exact authored reference issuer is the existing component fixture;
// this test supplies no installed physical provider or Model send permission.
async test "two original Direct captures execute one keyed prefix and feed the same Model input without replay" {
  original_composed_keyed_consumer()
}

///|
#cfg(target="js")
async test "adopted Effect Model borrows shared Source tokens and its original prefix exactly once" {
  original_composed_keyed_consumer(
    prepare_parent=Some(original_keyed_effect_request_parent),
    foreign_run=Some(() => {
      let (prepared, _, _) = effect_operation_plan_inputs()
      effect_parent_bound_run(prepared)
    }),
  )
}

///|
#cfg(target="js")
fn original_keyed_effect_request_parent(
  wire : String,
  environment : @checked.CheckEnvironment,
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  @publication_host.PreparedClientEffectComputation,
) raise {
  let (parent, child, _, input) = registration_parent_fixture(
    text=wire,
    environment=Some(environment),
    effect_limits=Some(
      @publication_host.client_standard_effect_computation_limits(),
    ),
  )
  finish_effect_program_check_preparation(child) |> ignore
  let prepared = compile_effect_program_check_preparation(
    child,
    EffectProgram(Unsubmitted),
  )
  assert_true(
    physical_equal(
      continue_request_effect_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  (parent, input, prepared)
}

///|
async test "downstream Model retains complete original keyed Source provenance without reusing its live lookup" {
  original_composed_keyed_consumer(following=true)
}

///|
async test "complete keyed Source closure refuses a same-graph non-ancestor Model" {
  original_composed_keyed_consumer(following=true, parallel=true)
}

///|
async fn original_composed_keyed_consumer(
  prepare_parent~ : ((String, @checked.CheckEnvironment) -> (
    ClientRequestPreparation[Array[Int32]],
    Array[Int32],
    @publication_host.PreparedClientEffectComputation,
  ) raise)? = None,
  foreign_run~ : (() -> @publication_host.PreparedClientEffectRun raise)? = None,
  following~ : Bool = false,
  parallel~ : Bool = false,
  whole~ : Bool = false,
  restored~ : Bool = false,
  native_keyed~ : Bool = false,
  keyed_start_observer~ : ((ClientInstalledKeyedSourceRead) -> Unit)? = None,
  retained_input_root~ : Bool = false,
  shared_source_producers~ : Bool = false,
  actual_task_inputs~ : Bool = false,
  joined_input_direct~ : Bool = false,
  joined_input_consume~ : Bool = false,
  supplied_source_inputs~ : Bool = false,
  mixed_plan_only~ : Bool = false,
  initial_identity_policy~ : Bool = false,
  large_lookup_policy~ : Bool = false,
  publication_identity~ : Bool = false,
  publication_early~ : Bool = false,
  source_identity_bodies~ : Bool = false,
  keyed_identity_bodies~ : Bool = false,
  keyed_body_reentry~ : Bool = false,
  keyed_body_stop~ : Bool = false,
  direct_effect_evidence~ : Bool = false,
  pre_dispatch_plan~ : Bool = false,
  request_metadata_policy~ : Int32 = 16384,
  native_transport~ : Bool = false,
  captured_source_metadata~ : Bool = false,
  identity_wire_nodes~ : (Int32, Int32)? = None,
  declared_activation_record~ : Bool = false,
  installed_capture_plan_finish~ : Bool = false,
  declared_raw_page~ : Bool = false,
  canonical_source_request~ : Bool = false,
  source_metadata_wire_bytes~ : Int32 = 16777216,
  installed_page_identity~ : Bool = false,
  declared_dependency_closure~ : Bool = false,
  foreign_lookup_source~ : Bool = false,
  restart~ : Array[(String, Bytes, Bytes, Array[(String, String, String)])]? = None,
  borrowed_source_cleanup~ : Bool = false,
  borrowed_source_failure~ : Bool = false,
  native_activation~ : Bool = false,
  activation_reentry~ : Bool = false,
  left_identity_reentry~ : Bool = false,
  left_plan_reentry~ : Bool = false,
  first_plan~ : ((
    ClientRequestPreparation[Array[Int32]],
    Array[Int32],
    @publication_host.PreparedClientEffectComputation,
    @publication.PublicationContract,
  ) -> Unit raise)? = None,
) -> Unit {
  let activation_source_live : Ref[(() -> Unit)?] = Ref(None)
  let publication_early = publication_early || pre_dispatch_plan
  let (unbound_declaration, keyed_environment) = original_keyed_declaration_environment(
    relation_versions=true,
    file_request_fields=canonical_source_request,
  )
  let declaration = if declared_dependency_closure {
    let physical = @row_source_host.generate_row_declaration(
      "declared-physical-fixture",
      "fixture",
      "fixture/0.1",
      [
        {
          resource: "records",
          resource_kind: "file",
          fields: ["id", "name", "version", "mime", "text"].map(name => @row_source_host.RowField::{
            name,
            value_type: "string",
            nullable: false,
          }),
        },
      ],
      {
        max_bytes: 65536,
        max_nodes: 4096,
        max_depth: 32,
        max_views: 1,
        max_fields: 10,
      },
    ).unwrap()
    let contents = unbound_declaration.views.filter(view => {
        view.resource == "contents"
      })[0]
    @row_source_host.bind_declared_file_read_profile(
      unbound_declaration,
      contents.source_ref,
      physical,
      "records",
      {
        identity: "id",
        name: "name",
        version: "version",
        media_type: "mime",
        content_utf8: "text",
        path: None,
        items_path: ["items"],
        key_path: ["id"],
      },
    ).unwrap()
  } else {
    unbound_declaration
  }
  guard @json.parse(keyed_environment) is Object(fields) &&
    fields["host_policy_profile"] is Object(policy) else {
    fail("the original finite keyed policy is required")
  }
  let native_profile = if native_transport || captured_source_metadata {
    let view = declaration.views.filter(view => view.resource == "contents")[0]
    let (request, response) = @row_source_host.row_declaration_keyed_read_schema_identities(
      declaration,
      view.source_ref,
    ).unwrap()
    if declared_dependency_closure {
      Some(
        (
          view.source_ref,
          @row_source_host.row_declaration_file_read_profile(
            declaration,
            view.source_ref,
          ).unwrap(),
        ),
      )
    } else {
      let body = "{\"physical_source_view_contract_cid\":\"sha256:" +
        "b".repeat(64) +
        "\",\"projection\":{\"content_utf8_field\":\"text\",\"identity_field\":\"id\",\"items_path\":[\"items\"],\"key_path\":[\"id\"],\"media_type_field\":\"mime\",\"name_field\":\"name\",\"path_field\":null,\"version_field\":\"version\"},\"request_schema_cid\":\"" +
        request +
        "\",\"response_schema_cid\":\"" +
        response +
        "\",\"source_view_contract_cid\":\"" +
        view.view_cid +
        "\",\"version\":\"actql-native-file-content-read/0.1\"}"
      let body = if captured_source_metadata {
        body.replace(
          old="actql-native-file-content-read/0.1",
          new="actql-declared-file-content-read/0.1",
        )
      } else {
        body
      }
      Some(
        (
          view.source_ref,
          @publication.seal_publication_contract(
            if captured_source_metadata {
              "declared_file_content_read"
            } else {
              "native_file_content_read"
            },
            body,
            16384,
            1024,
            20,
          ).unwrap(),
        ),
      )
    }
  } else {
    None
  }
  let (environment, _) = effect_model_plan_source(
    declaration=Some(declaration),
    lookup_policy=Some(policy["lookup_execution"]),
    source_implementation=if declared_dependency_closure {
      // The actual bound declaration already publishes this capability.
      None
    } else {
      match native_profile {
        Some((source, profile)) =>
          Some((source, @publication.publication_contract_identity(profile)))
        None => None
      }
    },
  )
  let mut document =
    #|{"version":"actql/0.1","id":"two-direct-keyed-model","stages":[{"id":"left","inputs":{"files":{"connector":"content-fixture","resource":"files"}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["name","resource","version"]}}},{"id":"right","inputs":{"files":{"connector":"content-fixture","resource":"files"}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["name","resource","version"]}}},{"id":"classify","inputs":{"a":{"result":{"stage":"left","result":"rows"}},"b":{"result":{"stage":"right","result":"rows"}},"contents":{"connector":"content-fixture","resource":"contents"}},"steps":[{"from":"a","join":{"with":"b","kind":"inner","on":[{"left":"name","right":"name"}],"select":{"name":"left.name","resource":"left.resource","version":"left.version"}},"as":"joined"},{"from":"joined","join":{"with":"contents","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"name":"left.name","content":"right.content"}},"as":"captured"},{"assert_rows":{"unique_by":["name"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"classified"},{"derive":{"id":{"literal":1}},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}}}],"results":{"rows":{"from":{"stage":"classify","result":"rows"}}}}
  if following {
    let parsed = @json.parse(document)
    guard parsed is Object(fields) && fields["stages"] is Array(stages) else {
      fail("the original keyed document is required")
    }
    guard stages[2] is Object(first) &&
      first["results"] is Object(results) &&
      results["rows"] is Object(rows) &&
      rows["fields"] is Array(output_fields) else {
      fail("the original first Model Result is required")
    }
    output_fields.push(Json::string("name"))
    let independent =
      #|{"id":"following","inputs":{"rows":{"result":{"stage":"right","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["name"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"text":{"field":"name"}}},"as":"assessed"},{"derive":{"id":{"literal":1}},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","name","outcome"]}}}
    let dependent =
      #|{"id":"following","inputs":{"rows":{"result":{"stage":"classify","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"name"}}},"as":"assessed"}],"results":{"rows":{"from":"assessed","fields":["id","outcome"]}}}
    let next = @json.parse(if parallel { independent } else { dependent })
    guard next is Object(next_fields) else {
      fail("the downstream Model stage is required")
    }
    // The original write remains after the selected computation. A Result
    // consumed by the next Model must not also be an unresolved Effect receipt.
    let effects = first["effects"]
    first.remove("effects")
    stages.push(next)
    if parallel {
      // Both independent Model outputs remain selected by the original write;
      // this target has no data edge from the keyed Model into the other Model.
      let combine_wire =
        #|{"id":"combine","inputs":{"a":{"result":{"stage":"classify","result":"rows"}},"b":{"result":{"stage":"following","result":"rows"}}},"steps":[{"from":"a","join":{"with":"b","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}
      let combine = @json.parse(combine_wire)
      guard combine is Object(combined) else {
        fail("the original write join is required")
      }
      combined["effects"] = effects
      stages.push(combine)
      fields["results"] = @json.parse(
        "{\"rows\":{\"from\":{\"stage\":\"combine\",\"result\":\"rows\"}}}",
      )
    } else {
      next_fields["effects"] = effects
      fields["results"] = @json.parse(
        "{\"rows\":{\"from\":{\"stage\":\"following\",\"result\":\"rows\"}}}",
      )
    }
    document = parsed.stringify()
  }
  if shared_source_producers {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) else {
      fail("distinct original Source stages")
    }
    for stage in stages[:2] {
      guard stage is Object(unit) &&
        unit["steps"] is Array(steps) &&
        steps[0] is Object(first) else {
        fail("original Source filter/projection")
      }
      // Keep the actual root calculation outside Query pushdown. The final
      // projection drops this field, so equal rows still are not completion.
      first["from"] = Json::string("normalized")
      steps.insert(
        0,
        @json.parse(
          "{\"derive\":{\"same_name\":{\"field\":\"name\"}},\"as\":\"normalized\"}",
        ),
      )
    }
    document = Json::object(fields).stringify()
  }
  if joined_input_direct {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[2] is Object(model) &&
      model["steps"] is Array(steps) else {
      fail("original joined keyed fixture")
    }
    let producer = @json.parse(
      "{\"id\":\"joined\",\"inputs\":{\"a\":{\"connector\":\"content-fixture\",\"resource\":\"files\"},\"b\":{\"connector\":\"content-fixture\",\"resource\":\"files\"}},\"from\":\"a\",\"steps\":[{\"join\":{\"with\":\"b\",\"kind\":\"inner\",\"on\":[{\"left\":\"name\",\"right\":\"name\"}],\"select\":{\"name\":\"left.name\",\"resource\":\"left.resource\",\"version\":\"right.version\"}},\"as\":\"joined\"}],\"results\":{\"rows\":{\"from\":\"joined\",\"fields\":[\"name\",\"resource\",\"version\"]}}}",
    )
    model["inputs"] = @json.parse(
      "{\"a\":{\"result\":{\"stage\":\"joined\",\"result\":\"rows\"}},\"contents\":{\"connector\":\"content-fixture\",\"resource\":\"contents\"}}",
    )
    model["from"] = Json::string("a")
    model["steps"] = Json::array(steps[1:].to_owned())
    guard model["steps"] is Array(selected) && selected[0] is Object(first) else {
      fail("first Content JOIN")
    }
    first["from"] = Json::string("a")
    program["stages"] = Json::array(
      [producer, stages[2]] + stages[3:].to_owned(),
    )
    document = Json::object(program).stringify()
  }
  if mixed_plan_only {
    assert_true(following && !whole && !shared_source_producers)
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[2] is Object(model) &&
      model["inputs"] is Object(inputs) else {
      fail("mixed original Source and Model stages")
    }
    // Keep the first completed Unit import, but supply the second Direct
    // Source inside this Model Unit, just like the authored Whole scenario.
    inputs["b"] = @json.parse(
      "{\"connector\":\"content-fixture\",\"resource\":\"files\"}",
    )
    guard stages[0] is Object(first_source) else {
      fail("the distinct Whole Source Unit")
    }
    first_source["steps"] = @json.parse(
      "[{\"from\":\"files\",\"select\":[\"name\",\"resource\",\"version\"],\"as\":\"captured\"}]",
    )
    fields["stages"] = Json::array([stages[0], stages[2], stages[3]])
    document = Json::object(fields).stringify()
  }
  if whole && !shared_source_producers && !joined_input_direct {
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[2] is Object(unit) &&
      unit["inputs"] is Object(inputs) else {
      fail("whole fixture")
    }
    inputs["a"] = @json.parse(
      "{\"connector\":\"content-fixture\",\"resource\":\"files\"}",
    )
    inputs["b"] = inputs["a"]
    let retained = [stages[2]]
    for index in 3..<stages.length() {
      retained.push(stages[index])
    }
    fields["stages"] = Json::array(retained)
    document = Json::object(fields).stringify()
  }
  if canonical_source_request {
    guard @json.parse(document) is Object(program) &&
      program["stages"] is Array(stages) &&
      stages[0] is Object(stage) &&
      stage["inputs"] is Object(inputs) else {
      fail("original noncanonical Source Request")
    }
    for name in ["a", "b"] {
      guard inputs[name] is Object(input) else {
        fail("original independent Source")
      }
      input["request"] = @json.parse("{\"paths\":null,\"glob\":null}")
    }
    document = Json::object(program)
      .stringify()
      .replace(
        old="\"request\":{\"glob\":null,\"paths\":null}",
        new="\"request\":{\"paths\":null,\"glob\":null}",
      )
  }
  let shared = prepare_parent is Some(_)
  let request_parent = match prepare_parent {
    None => None
    Some(prepare) => Some(prepare(document, environment))
  }
  let prepared = match request_parent {
    Some((_, _, prepared)) => prepared
    None =>
      match
        @publication_host.prepare_client_effect_computation(
          Unsubmitted,
          document,
          Json,
          environment,
          None,
          [],
          @publication_host.client_standard_effect_computation_limits(),
        ) {
        Ok(value) => value
        Err(@publication_host.Graph(issue)) =>
          fail("two-Direct keyed Model graph: " + @debug.to_string(issue))
        Err(@publication_host.Candidate(_)) =>
          fail("two-Direct keyed Model candidate")
        Err(@publication_host.Stage(_)) => fail("two-Direct keyed Model stage")
        Err(@publication_host.Static(_)) =>
          fail("two-Direct keyed Model static")
        Err(_) => fail("two-Direct keyed Model fixture preparation")
      }
  }
  if mixed_plan_only {
    let occurrences = @publication_host.prepared_client_effect_infer_occurrences(
      prepared,
    ).unwrap()
    assert_eq(occurrences.length(), 2)
    let graphs = occurrences.map(occurrence => {
      @publication_host.issue_installed_client_composed_infer_plan_graph(
        occurrence,
        effect_model_plan_execution(occurrence),
        @publication_host.client_standard_values_sequence_limits(),
        1000000,
        100000,
        100,
      ).unwrap()
    })
    let original_graph = @strategy.checked_effect_computation_graph(
      @publication_host.prepared_client_effect_computation_graph(prepared),
    )
    assert_false(@strategy.graph_ordered_inputs_complete(original_graph))
    let manifests = @publication_host.admit_client_compilation_manifests(
      @environment.compiler_grammar_manifest_wire(),
      @environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ).unwrap()
    match
      @publication_host.issue_prepared_client_effect_compilation(
        prepared,
        manifests,
        @publication_host.client_standard_values_sequence_limits(),
        1000,
        10000,
        1000000,
        100000,
        100,
        infers=graphs,
        source_free_policy=None,
      ) {
      Ok(compilation) =>
        assert_eq(
          @publication_host.client_effect_compilation_infer_originals(
            compilation,
          )
          .unwrap()
          .length(),
          2,
        )
      Err(@publication_host.Graph(@publication_host.UnsupportedGraph)) =>
        fail(
          "same mixed Whole/inline Direct Model compiler: Graph UnsupportedGraph",
        )
      Err(_) => fail("same mixed Whole Model compiler: another original issue")
    }
    // The quote does not install a physical supplied read or mark an input
    // completed. Runtime still needs every original Source and keyed port.
    assert_false(@strategy.graph_ordered_inputs_complete(original_graph))
    for invalid in [[graphs[0]], [graphs[0], graphs[0]], [graphs[1], graphs[0]]] {
      assert_true(
        @publication_host.issue_prepared_client_effect_compilation(
          prepared,
          manifests,
          @publication_host.client_standard_values_sequence_limits(),
          1000,
          10000,
          1000000,
          100000,
          100,
          infers=invalid,
          source_free_policy=None,
        )
        is Err(@publication_host.ForeignInferOwner),
      )
    }
    return
  }
  if first_plan is Some(consume) {
    guard request_parent is Some((parent, input, _)) &&
      native_profile is Some((_, profile)) else {
      fail("original first Plan parent/profile")
    }
    consume(parent, input, prepared, profile)
    return
  }
  if whole && !following && !shared_source_producers {
    let limits = @publication_host.client_standard_effect_computation_limits()
    assert_true(
      @publication_host.prepare_client_effect_computation(
        Unsubmitted,
        document,
        Json,
        environment,
        None,
        [],
        { ..limits, program: { ..limits.program, max_tasks: 0, }, },
      )
      is Err(@publication_host.Graph(@strategy.GraphIssue::TaskLimit)),
    )
    // A later public output consumes the private Effect Step through its
    // own checked edge. The Effect keeps its original producer and target.
    guard @json.parse(document) is Object(fields) &&
      fields["stages"] is Array(stages) &&
      stages[0] is Object(unit) &&
      unit["steps"] is Array(steps) &&
      unit["results"] is Object(results) else {
      fail("private Whole source fixture")
    }
    let public_step = steps.length()
    let mut selected_step = None
    for index, candidate in steps {
      if candidate is Object(step) && step.get("as") is Some(String("selected")) {
        selected_step = Some(index)
        break
      }
    }
    let private_step = selected_step.unwrap()
    steps.push(
      @json.parse(
        "{\"from\":\"selected\",\"select\":[\"id\"],\"as\":\"public_output\"}",
      ),
    )
    results["public_rows"] = @json.parse(
      "{\"from\":\"public_output\",\"fields\":[\"id\"]}",
    )
    fields["results"] = @json.parse(
      "{\"rows\":{\"from\":{\"stage\":\"classify\",\"result\":\"public_rows\"}}}",
    )
    let split = @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      Json::object(fields).stringify(),
      Json,
      environment,
      None,
      [],
      limits,
    ).unwrap()
    let effects = @publication_host.prepared_client_effect_computation_graph(
      split,
    )
    let graph = @graph.checked_effect_computation_graph(effects)
    guard graph.effect_members().get(0)
      is Some({ input: ResultPort(input), .. }) else {
      fail("the private Effect keeps its checked Result port")
    }
    let private_task = @graph.checked_effect_source_task(input)
    let public_task = @graph.graph_result_task(graph, 0).unwrap()
    assert_eq(@graph.graph_result_name(graph, 0), Some("rows"))
    assert_not_eq(private_task, public_task)
    assert_eq(
      @graph.graph_task_target(graph, private_task),
      Some(@pipeline.Step(private_step)),
    )
    assert_eq(
      @graph.graph_task_target(graph, public_task),
      Some(@pipeline.Step(public_step)),
    )
    assert_true(
      graph
      .data_iter()
      .any(edge => {
        edge.producer == private_task &&
        edge.consumer == public_task &&
        edge.target == @pipeline.Step(private_step) &&
        edge.operation_input == Some((public_step, 0))
      }),
    )
  }
  if joined_input_direct && !joined_input_consume {
    let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
      prepared,
    ).unwrap()
    let keyed = @publication_host.select_client_effect_model_keyed_acquisition(
        prepared, occurrence,
      )
      .unwrap()
      .unwrap()
    let original_graph = @strategy.checked_effect_computation_graph(
      @publication_host.prepared_client_effect_computation_graph(prepared),
    )
    let (stage, task, join) = @publication_host.client_keyed_acquisition_coordinates(
      keyed,
    ).unwrap()
    let owner = @publication_host.client_keyed_acquisition_owner(keyed)
    let node = @lower.node_at(@lower.bound_preparation(owner), join).unwrap()
    assert_eq((stage, join), (1, 0))
    assert_eq(
      @strategy.graph_stage_operation_task(original_graph, stage, join),
      Some(task),
    )
    assert_true(@lower.node_input_target(node, 0) is Some(@pipeline.Input(0)))
    return
  }
  // These are three distinct checked response originals even though the two
  // Direct occurrences select the same SourceView. The keyed response is not
  // one of those Direct roots and cannot be dropped from the whole Run policy.
  let checked_program = @strategy.graph_program(
    @strategy.checked_effect_computation_graph(
      @publication_host.prepared_client_effect_computation_graph(prepared),
    ),
  )
  let final_publication = @checked.unit_publication_at(
    checked_program,
    if joined_input_direct {
      1
    } else if whole && !shared_source_producers {
      0
    } else {
      2
    },
    0,
  ).unwrap()
  let policy = @checked.publication_source_policy(final_publication).unwrap()
  assert_eq(@checked.publication_policy_source_count(policy), 3)
  assert_eq(
    @publication_host.prepared_client_effect_publication_data_policy_cid(
      prepared,
    ),
    Some(policy.cid),
  )
  let bodies = @publication_host.prepared_client_effect_publication_policy_bodies(
    prepared, 1000000, 100000, 64,
  ).unwrap()
  assert_eq(bodies[0].1, policy.cid)
  for index in 0..<@checked.publication_policy_source_count(policy) {
    let original = @checked.publication_policy_source_at(policy, index).unwrap()
    assert_true(
      bodies.any(body => {
        body.0 == "data_policy" &&
        body.1 ==
        @checked.source_execution_subject(original).response_policy_cid
      }),
    )
  }
  let graphs = if native_activation || captured_source_metadata {
    let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
      prepared,
    ).unwrap()
    let keyed = @publication_host.select_client_effect_model_keyed_acquisition(
        prepared, occurrence,
      )
      .unwrap()
      .unwrap()
    let profile = native_profile.unwrap().1
    [
      match
        @publication_host.issue_installed_client_composed_infer_plan_graph(
          occurrence,
          effect_model_plan_execution(occurrence),
          @publication_host.client_standard_values_sequence_limits(),
          1000000,
          100000,
          100,
          keyed_native_read=Some((keyed, profile)),
        ) {
        Ok(value) => value
        Err(@publication_host.ForeignExecution) =>
          fail("original physical-profile Graph ForeignExecution")
        Err(@publication_host.UnsupportedProgram) =>
          fail("original physical-profile Graph UnsupportedProgram")
        Err(@publication_host.Encoding) =>
          fail("original physical-profile Graph Encoding")
        Err(@publication_host.Input(_)) =>
          fail("original physical-profile Graph Input")
        Err(_) => fail("original physical-profile Graph other typed issue")
      },
    ]
  } else if following {
    @publication_host.prepared_client_effect_infer_occurrences(prepared)
    .unwrap()
    .map(occurrence => {
      @publication_host.issue_installed_client_composed_infer_plan_graph(
        occurrence,
        effect_model_plan_execution(occurrence),
        @publication_host.client_standard_values_sequence_limits(),
        1000000,
        100000,
        100,
      ).unwrap()
    })
  } else {
    []
  }
  let (_, request, contracts, model) = if native_activation ||
    captured_source_metadata {
    effect_model_plan_for_graph(prepared, graphs[0], acquired=true)
  } else {
    effect_model_plan_for_prepared(prepared, acquired=true, infers=graphs)
  }
  let original_request = request
  let keyed = @publication_host.select_client_effect_composed_model_keyed_acquisition(
      prepared,
      model.graph,
    )
    .unwrap()
    .unwrap()
  let installed_model = if shared_source_producers && graphs.length() > 1 {
    prepare_installed_effect_models_demand(
      graphs.map(graph => {
        if physical_equal(graph, model.graph) {
          model
        } else {
          prepare_installed_effect_model_demand(
            prepared,
            model.compiled,
            model._compilation,
            model.definition,
            graph.occurrence,
            graph,
            model.model_limits,
            model.read_retained_bytes,
            model.read_execution_bytes,
            model.max_reservations,
            model.max_holdings,
            model.max_delegations,
          ).unwrap()
        }
      }),
    ).unwrap()
  } else {
    model
  }
  let deferred_host = shared && actual_task_inputs
  let shared_plan = if shared_source_producers || deferred_host {
    Some(
      original_composed_keyed_installed_plan(
        prepared,
        request,
        contracts,
        installed_model,
        declaration,
        whole_roots=true,
        effect_stage=(if !shared_source_producers {
            0
          } else if joined_input_direct {
            1
          } else {
            2
          }) +
          (if following { 1 } else { 0 }),
      ),
    )
  } else {
    None
  }
  let prefix = if retained_input_root ||
    shared_source_producers ||
    actual_task_inputs {
    let installed = shared_plan.unwrap_or_else(() => {
      original_composed_keyed_installed_plan(
        prepared,
        request,
        contracts,
        model,
        declaration,
        whole_roots=actual_task_inputs,
        effect_stage=if actual_task_inputs { 0 } else { 2 },
      )
    })
    let sequence = prepared_installed_effect_model_sequence(
      installed,
      model.graph,
    ).unwrap()
    let (task, stage, step) = @publication_host.client_infer_occurrence_coordinates(
      model._occurrence,
    )
    let interval = @graph.graph_task_interval(
      installed.configuration.graph,
      task,
    ).unwrap()
    assert_eq(interval.unit, stage)
    assert_true(interval.first <= step && step < interval.end)
    let count = @execution.generated_sequence_step_count(sequence)
    assert_eq(count, interval.end - interval.first)
    for index in 0..<count {
      assert_eq(
        @execution.generated_sequence_step_index_at(sequence, index),
        Some(interval.first + index),
      )
    }
    assert_true(
      physical_equal(
        sequence,
        prepared_installed_effect_model_sequence(installed, model.graph).unwrap(),
      ),
    )
    sequence
  } else {
    select_installed_model_component(
      prepare_client_local_sequences(
        model.graph.owner,
        contracts,
        source_query_original_values,
        Some(source_query_original_fragment),
        None,
      ).unwrap()[@publication_host.client_infer_occurrence_coordinates(
        model._occurrence,
      ).0],
      model._occurrence,
    ).unwrap().0
  }
  let ledger = match request_parent {
    Some((parent, _, _)) => parent.ledger
    None =>
      @resources.create_ledger({
        planning_work: 100000,
        attempts: 16,
        holdings: 16,
        transfer_bytes: 1048576L,
        retained_bytes: 536870912L,
        execution_bytes: 536870912L,
      }).unwrap()
  }
  @resources.configure_quantities(ledger, {
    tokens: 128L,
    cost_units: 0L,
    duration_ms: 1000L,
  }).unwrap()
  let original_quantities = @resources.quantity_usage(ledger)
  let managed = match request_parent {
    None => None
    Some((parent, input, _)) => {
      let construction = borrow_request_effect_plan_input(parent, input).unwrap()
      let installed = shared_plan.unwrap_or_else(() => {
        original_composed_keyed_installed_plan(
          prepared, request, contracts, model, declaration,
        )
      })
      let scope = prepare_request_effect_model_read_scope(
        parent, input, installed,
      ).unwrap()
      complete_request_effect_preparation(parent, input, installed).unwrap()
      @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
      let owner = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
      retain_installed_effect_operation_controls_before_construction(
        owner, prepared, request, installed,
      ).unwrap()
      |> ignore
      Some((owner, scope))
    }
  }
  let scope = match managed {
    Some((_, scope)) => scope
    None => {
      let bootstrap = @resources.reserve_capacity(ledger, 4096L, 4096L).unwrap()
      @publication_host.begin_client_model_read_scope(
        model.compiled,
        model.definition,
        model.graph,
        ledger,
        bootstrap,
        16,
        16,
        0,
      ).unwrap()
    }
  }
  let installed = managed.map(value => {
    installed_effect_managed_operation_plan(value.0, prepared, original_request).unwrap()
  })
  let prior_attempts = @resources.ledger_usage(ledger).attempts
  let body_lookup : Ref[@publication_host.ClientKeyedLookupInput?] = Ref(None)
  let body_armed = Ref(false)
  let body_observed = Ref(false)
  let body_reentry_refused = Ref(false)
  let body_cleanup_deferred = Ref(false)
  let body_backing_preserved = Ref(false)
  let accepted = wire => {
    // The keyset emits Resource references; the one body scan emits the
    // actual Content reference. No callback-count or fabricated current proof.
    if body_armed.val && wire == original_keyed_child_content(0) {
      body_armed.val = false
      body_observed.val = true
      if body_lookup.val is Some(lookup) {
        if keyed_body_stop {
          let before = @resources.ledger_usage(ledger)
          body_cleanup_deferred.val = @publication_host.cleanup_client_keyed_lookup_input(
              lookup, 10000,
            )
            is Ok(false)
          let after = @resources.ledger_usage(ledger)
          body_backing_preserved.val = before.reserved_retention_bytes > 0L &&
            before.reserved_execution_bytes > 0L &&
            before.reserved_retention_bytes == after.reserved_retention_bytes &&
            before.reserved_execution_bytes == after.reserved_execution_bytes &&
            before.held_bytes == after.held_bytes &&
            before.live_reservations == after.live_reservations
        } else if keyed_body_reentry {
          body_reentry_refused.val = @publication_host.finish_client_keyed_lookup_input(
              lookup,
            )
            is Err(_) &&
            @publication_host.finish_client_keyed_lookup_publication_input(
              lookup,
              16384,
              1024,
              20,
              retain_body=true,
            )
            is Err(_)
        }
      }
    }
    wire == original_keyed_child_resource(0) ||
    wire == original_keyed_child_content(0)
  }
  let issuer = @admitted.bind_reference_issuer(
    (_, wire) => accepted(wire),
    accepted,
  )
  let listing_path = if restored && shared_source_producers {
    "original/e\u0301%2F.pdf"
  } else {
    "a.pdf"
  }
  let runs = []
  let captures = []
  let requirements = []
  let acquisitions = []
  let whole_capacities = []
  let closed_inputs = []
  let restorations = []
  let whole_observations = []
  let whole_identities : Array[@query.CapturedSourceRelationIdentity] = []
  let direct_effect_originals : Ref[
    Array[@publication_host.ClientEffectAcquiredEvidence],
  ] = Ref([])
  for task in 0..<2 {
    let run = if whole {
      let capacity = if shared_plan is Some(plan) {
        plan.whole_sources[task].unwrap().1
      } else {
        let selected = @publication_host.prepare_client_effect_source_acquisition(
          prepared, 0, task,
        ).unwrap()
        let policy = installed_row_input_policy(2, 4096, 10000, 32, 2)
        let acquisition = @row_source_host.prepare_row_input_acquisition(
          selected,
          @checked.source_identity(checked_program),
          @execution.generated_prepared_sequence(prefix),
          contracts.original.value.contracts,
          declaration,
          policy,
        ).unwrap()
        installed_whole_source_capture_capacity(selected, acquisition, None).unwrap()
      }
      let acquisition = capacity.acquisition
      whole_capacities.push(capacity)
      @row_source_host.start_accounted_row_input_acquisition(
        acquisition,
        None,
        "whole-original-" + task.to_string(),
        _ => true,
        ledger,
        4096L,
        4096L,
      ).unwrap()
    } else {
      let requirement = match installed {
        Some(plan) =>
          prepared_installed_effect_managed_query_requirement(plan, task).unwrap()
        None =>
          prepare_effect_local_query_requirement(
            prepared,
            task,
            0,
            contracts,
            source_query_original_values,
            Some(source_query_original_fragment),
            None,
          ).unwrap()
      }
      let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
      let view = @row_source_host.row_declaration_view(
        declaration,
        facts.source_ref,
      ).unwrap()
      let source = @row_source_host.prepare_declared_row_source(
        requirement, "content-fixture", view,
      ).unwrap()
      let acquisition = @row_source_host.prepare_declared_row_acquisition(
        source,
        "two-direct-keyed-model",
        original_row_query_contract_fixture,
        original_row_evidence_contract_fixture,
        read_limits=None,
      ).unwrap()
      let run = @row_source_host.start_accounted_row_acquisition(
        acquisition,
        "original-" + task.to_string(),
        _ => true,
        ledger,
        4096L,
        4096L,
      ).unwrap()
      requirements.push(requirement)
      acquisitions.push(acquisition)
      run
    }
    if !restored {
      runs.push(run)
    }
    if whole {
      @row_source_host.begin_row_run_with_page_limits(
        run,
        @row_source_host.row_input_acquisition_limits(
          whole_capacities[task].acquisition,
        ).page,
        1,
        reference_issuer=Some(issuer),
      ).unwrap()
    } else {
      @row_source_host.begin_row_run(
        run,
        4096,
        1,
        1,
        reference_issuer=Some(issuer),
      ).unwrap()
    }
    // Both ancestors contribute the name. The Lookup uses the left Result's
    // version, so only that original listing can locate the selected file.
    let version = if restored && shared_source_producers && task == 1 {
      "v2"
    } else {
      "v1"
    }
    let page = @utf8.encode(
      "[{\"name\":\"a.pdf\",\"resource\":" +
      original_keyed_child_resource(0) +
      ",\"version\":" +
      Json::string(version).stringify() +
      ",\"media_type\":\"application/pdf\",\"path\":" +
      Json::string(listing_path).stringify() +
      ",\"size_bytes\":8,\"modified_at\":null}]",
    )
    assert_eq(@row_source_host.accept_row_run_page(run, page).unwrap(), 1)
    @row_source_host.finish_row_run(run).unwrap()
    @row_source_host.begin_row_capture(run).unwrap()
    let mut complete = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(run, 7).unwrap().0 {
        complete = true
        break
      }
    }
    assert_true(complete)
    let captured = @row_source_host.capture_row_run(run).unwrap()
    captures.push(captured)
    if whole {
      let capacity = whole_capacities[task]
      let source = @row_source_host.row_capture_source(captured).unwrap()
      let limits = original_keyed_content_workspace().export_limits
      let identity = if source_identity_bodies {
        let scan = @query.start_captured_source_cell_identity(
          source,
          1,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          1000000,
          100000,
          16777216,
        ).unwrap()
        @query.drive_captured_source_cell_identity(
          scan,
          _ => Ok(()),
          () => "capacity",
          _ => "identity",
        ).unwrap()
        let identity = @query.finish_captured_source_cell_identity(scan).unwrap()
        let (body, schema) = @query.captured_source_relation_dependency_bodies(
          identity, source,
        ).unwrap()
        assert_true(body.has_prefix("{\"sort\":\"relation\",\"value\":["))
        assert_true(schema.contains("resource"))
        assert_true(
          @query.captured_source_relation_identity_matches_source(
            identity, source,
          ),
        )
        identity
      } else {
        @query.identify_captured_source_relation(
          source,
          1,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        ).unwrap()
      }
      whole_identities.push(identity)
      let logical = @publication_host.issue_captured_whole_source_input_logical(
        @strategy.checked_effect_computation_graph(
          @publication_host.prepared_client_effect_computation_graph(prepared),
        ),
        source,
        identity,
        capacity.original,
        task=if shared_source_producers && !joined_input_direct {
          task
        } else {
          0
        },
      ).unwrap()
      let facts = @planning.source_acquisition_evidence_facts(capacity.original).unwrap()
      let observation = @row_source_host.issue_row_input_source_evidence(
        capacity.acquisition,
        captured,
        identity,
        logical,
        if captured_source_metadata {
          @publication_host.client_request_authority_scope_cid(original_request)
        } else {
          "sha256:" + "2".repeat(64)
        },
        facts.source_data_policy_cid,
        "2026-11-05T00:00:01.000Z",
      ).unwrap()
      whole_observations.push((logical, observation))
      if restored {
        let binding = "same-composed-input/" + task.to_string()
        let wire = capture_client_whole_source_snapshot(
          source,
          capacity,
          binding,
          observation,
          logical,
          "2026-11-05T00:00:00.000Z",
          "2026-11-05T00:00:01.000Z",
          _ => true,
        ).unwrap()
        @row_source_host.close_accounted_row_run(run).unwrap()
        let snapshot = read_client_whole_source_snapshot(
          wire,
          capacity,
          binding,
          (_, _, _) => Ok(()),
        ).unwrap()
        assert_eq(
          snapshot.source_evidence,
          @publication.run_evidence_value_json(observation),
        )
        assert_eq(
          snapshot.input_logical,
          @publication.run_evidence_value_json(logical),
        )
        let saved = snapshot
          .restore(
            capacity,
            binding,
            ledger,
            () => {
              if activation_source_live.val is Some(reenter) {
                reenter()
              }
              true
            },
            reference_issuer=issuer,
          )
          .unwrap()
        closed_inputs.push(
          accounted_client_source_capture_input(saved).unwrap(),
        )
        restorations.push(saved)
      } else {
        closed_inputs.push(
          @row_source_host.row_capture_input(captured).unwrap(),
        )
      }
    }
  }
  assert_eq(@resources.ledger_usage(ledger).attempts, prior_attempts + 2)
  let (execution, measurement, mapping) = original_composed_keyed_test_limits()
  if joined_input_consume {
    let original_plan = shared_plan.unwrap()
    let source_sequence = original_plan.sequences[0]
    let source_owner = @execution.generated_sequence_owner(source_sequence)
    let sources = captures.map(capture => {
      @row_source_host.row_capture_source(capture).unwrap()
    })
    let reads = sources.mapi((index, source) => {
      let bound = @query.bind_captured_source_operation(
        source, source_owner, 0, index,
      ).unwrap()
      @execution.prepare_producer_read(source_owner, bound, 10000, 10000).unwrap()
    })
    let provider = @local.local_bounded_relation_provider(
      execution, measurement, source_sequence,
    ).unwrap()
    let child = @local.start_managed_provider_with_inputs_and_execution(
      provider,
      source_sequence,
      reads.map(@local.managed_provider_relation_input),
      2,
      measurement.max_bytes,
      execution,
    ).unwrap()
    let mut output = None
    for _ in 0..<10000 {
      match @local.advance_managed_provider(child, 7).unwrap() {
        @local.Complete(value, ..) => {
          output = Some(value)
          break
        }
        @local.Continue(..) | @local.Settling(_, ..) => ()
        _ => fail("original joined producer")
      }
    }
    let bindings = [
      (0, 0, @execution.fixed_completed_relation_read(reads[0])),
      (0, 1, @execution.fixed_completed_relation_read(reads[1])),
    ]
    let proof = @execution.retain_completed_fixed_segment_inputs(
      output.unwrap(),
      source_sequence,
      bindings,
      100000,
    ).unwrap()
    let allowed = @publication_host.issue_client_effect_allowed_run(
      model._compilation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2027-01-01T00:00:00.000Z",
    ).unwrap()
    let bound = @publication_host.bind_client_effect_compiled_run(
      prepared,
      allowed,
      model.definition,
    ).unwrap()
    let selected = original_plan.graph
    let (_, _, step) = @publication_host.client_infer_occurrence_coordinates(
      model._occurrence,
    )
    let (lookup_index, receiver, _) = @publication_host.bound_client_keyed_source_port(
      keyed, selected,
    ).unwrap()
    let (_, _, join) = @publication_host.client_keyed_acquisition_coordinates(
      keyed,
    ).unwrap()
    let task = receiver.consumer
    let left_slot = @graph.graph_task_operation_receiving_slot(
      selected,
      task,
      @publication_host.client_keyed_acquisition_owner(keyed),
      join,
      0,
    ).unwrap()
    assert_true(left_slot != receiver.input)
    let host = @strategy.open_source_inputs_effect_run_dag(
      @publication_host.prepared_client_effect_run_graph(bound),
      selected,
      sources,
      ledger,
      source_results=[(0, source_sequence, bindings, proof)],
    ).unwrap()
    let captured_run = @strategy.captured_effect_run_dag(host)
    assert_false(
      @strategy.captured_next_task_has_prepared_input(captured_run, left_slot),
    )
    let before = @resources.ledger_usage(ledger)
    let borrow_left = (inputs, sequence) => {
      @publication_host.prepare_client_original_composed_keyed_host_input_left(
        scope,
        model.compiled,
        model.definition,
        model.graph,
        keyed,
        inputs,
        host,
        sequence,
        10000,
        10000,
        None,
      )
    }
    assert_true(
      borrow_left(_ => None, original_plan.sequences[task])
      is Err(LeftRunInputs(ForeignRun)),
    )
    assert_true(
      borrow_left(index => closed_inputs.get(index), source_sequence)
      is Err(LeftProducer),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_false(
      @strategy.captured_next_task_has_prepared_input(captured_run, left_slot),
    )
    let left = borrow_left(
      index => closed_inputs.get(index),
      original_plan.sequences[task],
    ).unwrap()
    assert_true(
      @strategy.captured_next_task_has_prepared_input(captured_run, left_slot),
    )
    assert_false(
      @strategy.captured_next_task_has_prepared_input(captured_run, -1),
    )
    assert_false(
      @strategy.captured_next_task_has_prepared_input(
        captured_run,
        receiver.input,
      ),
    )
    assert_eq(@publication_host.client_keyed_left_read_rows(left), Some(1))
    assert_eq(@resources.ledger_usage(ledger), before)
    // Seal the actual joined producer through its existing preconsumer Unit,
    // export receipt, semantic Artifact and manifest, before the Model runs.
    let authority = "sha256:" + "2".repeat(64)
    let policy = @publication_host.prepared_client_effect_publication_data_policy_cid(
      prepared,
    ).unwrap()
    let admission = @publication_host.client_effect_allowed_run_admission(
      allowed,
    )
    let source_originals = @publication_host.prepare_client_effect_source_unit_inputs(
      prepared,
      model._compilation,
      admission,
      model.definition,
      original_plan.direct_occurrences.unwrap(),
      sources,
      whole_identities,
      whole_capacities.map(value => {
        @publication_host.WholeSourceOriginal(value.original)
      }),
      whole_observations.map(value => value.1),
      whole_observations.map(value => value.0),
      authority,
      policy,
      100000,
      10000,
      100,
      retained_source_metadata=0L,
    ).unwrap()
    let retention = @publication.issue_result_retention_for_data_policy(
      original_composed_keyed_metadata_retention(),
      policy,
      100000,
      10000,
      100,
    ).unwrap()
    let combined = @publication_host.prepare_client_effect_source_unit(
      source_originals, 0, retention, 100000, 10000, 100,
    ).unwrap()
    let producer_pins = @strategy.pin_captured_completed_unit_results(
      @strategy.captured_effect_run_dag(host),
      0,
      10,
      65536,
    ).unwrap()
    let producer_unit = @strategy.borrow_captured_effect_acquired_unit_results(
      host,
      0,
      producer_pins,
      @strategy.checked_captured_effect_result_units(host, 65536, 64).unwrap(),
      10,
    ).unwrap()
    let wire : @execution.RowWireLimits = {
      max_columns: 3,
      max_order_work: 10000,
      max_bytes: 20000,
      max_nodes: 10000,
      max_depth: 32,
    }
    let exported = @strategy.start_captured_effect_local_unit_result_export(
      producer_unit,
      0,
      {
        max_fields: 3,
        max_mapping_work: 10000,
        max_order_work: 10000,
        max_workspace_entries: 100,
      },
      10,
      execution.rows.input_values,
      wire,
      wire,
      { max_fields: 3, max_bytes: 10000, max_nodes: 1000, max_depth: 32, },
      10000,
    ).unwrap()
    let export_preparation = @strategy.captured_effect_local_result_export_preparation(
      exported,
    )
    let mut export_ready = false
    for _ in 0..<10000 {
      if @execution.advance_completed_result_relation_export(
          export_preparation, 31,
        ).unwrap().0 {
        export_ready = true
        break
      }
    }
    assert_true(export_ready)
    let export_stream = @execution.finish_completed_result_relation_export_preparation(
      export_preparation,
    ).unwrap()
    while @execution.next_completed_output_export_canonical_row(
            export_stream, 20000, 32, 10000,
          ).unwrap()
          is Some(_) {
      ()
    }
    let export_receipt = @execution.finish_completed_relation_export(
        export_stream,
      ).unwrap().0
    let result_definition = @publication_host.issue_client_effect_local_result_definition(
      prepared, 0, "rows", 100000, 10000, 100,
    ).unwrap()
    let result_artifact = @publication_host.issue_preconsumer_client_effect_unit_result_artifact(
      prepared,
      producer_unit,
      exported,
      combined,
      result_definition,
      export_receipt,
      admission,
      model.definition,
      100000,
      10000,
      100,
    ).unwrap()
    let result_manifest = @publication_host.issue_client_effect_local_manifest(
      prepared,
      @publication_host.client_effect_combined_source_unit_invocation(combined),
      [result_artifact],
      100000,
      10000,
      100,
    ).unwrap()
    let lookup = @publication_host.start_client_original_composed_keyed_lookup_input(
      left, 4096, 10000,
    ).unwrap()
    assert_true(
      @publication_host.client_composed_keyed_lookup_matches_model_parent(
        lookup,
        model.compiled,
        model.definition,
        model.graph,
        ledger,
      ),
    )
    assert_true(
      @publication_host.client_composed_keyed_lookup_matches_host(lookup, host),
    )
    // The actual task driver supplies one joined Result and one keyed read.
    // Its two Source ancestors remain a separate complete custody inventory.
    let request_preparation = @publication_host.start_client_keyed_lookup_request(
      lookup, 0,
    ).unwrap()
    let mut request = None
    for _ in 0..<10000 {
      match
        @publication_host.advance_client_keyed_lookup_request(
          lookup, request_preparation,
        ) {
        @publication_host.ClientKeyedRequestContinue(..) => ()
        @publication_host.ClientKeyedRequestComplete(value, ..) => {
          request = Some(value)
          break
        }
        _ => fail("original joined Result request")
      }
    }
    let request = request.unwrap()
    let request_value = @publication_host.client_keyed_request_value(
      request, keyed,
    ).unwrap()
    let acquisition = @row_source_host.prepare_keyed_row_acquisition(
      @publication_host.client_keyed_acquisition_owner(keyed),
      @publication_host.client_keyed_acquisition_facts(keyed),
      request_value,
      declaration,
      original_keyed_child_limits(),
      input_available=Some(() => {
        @publication_host.client_composed_keyed_request_retained_model_parent(
          request,
          model.compiled,
          model.definition,
          model.graph,
          ledger,
        )
      }),
    ).unwrap()
    let keyed_child = @row_source_host.start_accounted_keyed_row_acquisition(
      acquisition,
      "joined-result-keyed-child",
      _ => true,
      ledger,
      8192L,
      4096L,
      _ => true,
    ).unwrap()
    let response = @utf8.encode(
      "[" + original_keyed_child_expected_row(0) + "]",
    )
    @publication_host.observe_client_keyed_request_attempt(
      request,
      @publication_host.client_keyed_request_wire(request, 4096, 2000, 32)
      .unwrap()
      .length()
      .to_int64(),
      0L,
    ).unwrap()
    @row_source_host.begin_keyed_row_run(
      keyed_child,
      reference_issuer=Some(issuer),
    ).unwrap()
    @publication_host.observe_client_keyed_response(
      request,
      response.length().to_int64(),
      response.length().to_int64(),
      0L,
    ).unwrap()
    @row_source_host.begin_row_run_keyed_page(keyed_child, response).unwrap()
    let mut page_complete = false
    for _ in 0..<10000 {
      match
        @row_source_host.advance_row_run_keyed_page(keyed_child, 7).unwrap() {
        @row_source_host.KeyedPageContinue(..) => ()
        @row_source_host.KeyedPageComplete(..) => {
          page_complete = true
          break
        }
      }
    }
    assert_true(page_complete)
    @row_source_host.finish_row_run(keyed_child).unwrap()
    let captured = @row_source_host.retain_keyed_row_run(keyed_child).unwrap()
    @publication_host.finish_client_keyed_request_io(request, 0L).unwrap()
    begin_client_original_keyed_lookup_response(
      keyed, lookup, request, captured,
    ).unwrap()
    let mut assembled = false
    for _ in 0..<10000 {
      if @publication_host.advance_client_keyed_lookup_input(lookup, 7).unwrap() {
        assembled = true
        break
      }
    }
    assert_true(assembled)
    let right = @publication_host.finish_client_keyed_lookup_input(lookup).unwrap()
    assert_eq(
      @publication_host.client_composed_keyed_lookup_sources(
        lookup,
        model._occurrence,
      )
      .unwrap()
      .length(),
      2,
    )
    let configured = original_keyed_fixture_compute_host(
      host,
      original_plan.sequences,
      model,
      execution,
      measurement,
    )
    let task_scope = open_retained_effect_local_tasks_guarded(
      configured,
      host,
      7,
      100000,
      () => true,
      receive_input=fn(index, acquisition, _, _) {
        guard index == task && acquisition == lookup_index else {
          return Err(UnsupportedGraph)
        }
        @strategy.complete_captured_supplied_input(
          captured_run, acquisition, right,
        ).map_err(_ => UnsupportedGraph)
      },
    ).unwrap()
    let slots = @strategy.host_task_steps(task_scope.first, task_scope.count)
    guard advance_original_keyed_fixture(task_scope, slots, NextTask, task)
      is AwaitAuthorization({ await_inputs: Some(receive), .. }) else {
      fail("the joined producer must reach its checked Lookup receiver")
    }
    let keyed_observation = @publication_host.issue_client_keyed_lookup_observation(
      lookup, authority, "2026-11-05T00:00:01.000Z",
    ).unwrap()
    assert_true(receive() is Ok(InputsSupplied))
    assert_true(
      physical_equal(@strategy.captured_dag_graph(captured_run), selected),
    )
    let producers = @strategy.captured_next_managed_producers(captured_run)
    assert_eq(producers.length(), 2)
    assert_eq(producers[left_slot], 0)
    assert_eq(producers[receiver.input], -1)
    let supplied = @strategy.captured_supplied_task_input(
      captured_run,
      task,
      input_index=receiver.input,
    ).unwrap()
    assert_true(@execution.supplied_relation_read_same_binding(supplied, right))
    let read = @strategy.captured_task_input(
      captured_run,
      task,
      10000,
      10000,
      input_index=left_slot,
    ).unwrap()
    let foreign_binding = @execution.bind_completed_input(
      @publication_host.client_keyed_acquisition_owner(keyed),
      0,
      source_owner,
      output.unwrap(),
    ).unwrap()
    let equal_read = @execution.prepare_producer_read(
      @publication_host.client_keyed_acquisition_owner(keyed),
      foreign_binding,
      10000,
      10000,
    ).unwrap()
    assert_false(@execution.producer_read_same_binding(read, equal_read))
    assert_true(
      @execution.producer_read_matches_completed_output(
        equal_read,
        output.unwrap(),
      ),
    )
    assert_true(
      @publication_host.client_composed_keyed_lookup_result_input_matches(
        lookup,
        model._occurrence,
        read,
      ),
    )
    assert_false(
      @publication_host.client_composed_keyed_lookup_result_input_matches(
        lookup,
        model._occurrence,
        equal_read,
      ),
    )
    let replacement_live = Ref(true)
    let rebound = @execution.rebind_producer_representation(
      read,
      @execution.restrict_completed_output(output.unwrap(), () => {
        replacement_live.val
      }),
    ).unwrap()
    assert_true(@execution.producer_read_same_binding(read, rebound))
    assert_true(@execution.producer_read_available(rebound))
    replacement_live.val = false
    assert_true(@execution.producer_read_available(read))
    assert_false(@execution.producer_read_available(rebound))

    // The fixed Artifact proof borrows both exact execution reads while the
    // receiver still owns them. Committing the Task revokes that read cache.
    // Exercise the admitted checked interval once, before the caller retires
    // its input scope. The ordinary Model tests below cover the committed
    // result handoff to the subsequent scheduled Model Task.
    let input = start_client_infer_input_sequence(
      original_plan.sequences[task],
      step,
      [
        @local.managed_provider_relation_input(read),
        @local.managed_provider_supplied_relation_input(supplied),
      ],
      execution,
      measurement,
      mapping,
    ).unwrap()
    let mut mapped = None
    for _ in 0..<10000 {
      match advance_client_infer_input(input, 7).unwrap() {
        Complete(rows, ..) => {
          mapped = Some(rows)
          break
        }
        Continue(..) => ()
        _ => fail("original joined Result Model mapping")
      }
    }
    assert_eq(@execution.prepared_infer_rows_count(mapped.unwrap()), 1)
    let (model_input, model_sequence, model_bindings, mixed_proof) = client_infer_completed_input_provenance(
      input,
    ).unwrap()
    assert_eq(model_bindings.length(), 2)
    assert_true(
      @execution.completed_fixed_segment_inputs_output(
        mixed_proof, model_sequence, model_bindings,
      )
      is Some(_),
    )
    let revoked = [
      (join, 0, @execution.fixed_completed_relation_read(rebound)),
      model_bindings[1],
    ]
    assert_true(
      @execution.retain_completed_fixed_segment_inputs(
        model_input, model_sequence, revoked, 10000,
      )
      is None,
    )
    let shortened = model_bindings[:1].to_owned()
    let swapped = [model_bindings[1], model_bindings[0]]
    for invalid in [shortened, swapped, [model_bindings[0], model_bindings[0]]] {
      assert_true(
        @execution.completed_fixed_segment_inputs_output(
          mixed_proof, model_sequence, invalid,
        )
        is None,
      )
    }
    let same_right = @execution.restrict_supplied_relation_read(right, () => {
      true
    })
    let replaced = model_bindings.copy()
    replaced[1] = (
      model_bindings[1].0,
      model_bindings[1].1,
      @execution.fixed_supplied_relation_read(same_right),
    )
    assert_true(
      @execution.completed_fixed_segment_inputs_output(
        mixed_proof, model_sequence, replaced,
      )
      is None,
    )
    let imported = @publication_host.prepare_client_infer_fixed_result_artifact_input(
      model._occurrence,
      model.graph,
      0,
      model_input,
      model_sequence,
      model_bindings,
      mixed_proof,
      result_artifact,
      result_manifest,
    ).unwrap()
    let source_closure = match
      @publication_host.admit_client_infer_composed_whole_sources(
        model._occurrence,
        selected.bound_source_decisions().unwrap(),
        sources,
        whole_identities,
        whole_capacities.map(value => value.original),
        whole_observations.map(value => value.0),
        whole_observations.map(value => value.1),
        authority,
        "2026-11-05T00:00:00.000Z",
        "2026-11-05T00:00:01.000Z",
        keyed=Some(keyed_observation),
      ) {
      Ok(value) => value
      Err(@publication_host.ForeignInput) =>
        fail("mixed fixture Source closure: ForeignInput")
      Err(@publication_host.Evidence(issue)) =>
        fail("mixed fixture Source observation: " + @debug.to_string(issue))
      Err(_) => fail("mixed fixture Source closure: other")
    }
    if following {
      assert_eq(graphs.length(), 2)
      let second = graphs[1].occurrence
      assert_true(
        @publication_host.client_infer_composed_sources_matches(
          source_closure, second,
        ),
      )
      // This selection carries provenance, never the spent keyed read.
      assert_true(
        @publication_host.client_infer_composed_keyed_lookup(
          source_closure, second,
        )
        is None,
      )
      assert_false(
        @publication_host.client_effect_keyed_model_result_lends_original(
          source_closure, second, 0, result_artifact,
        ),
      )
    }
    let model_wire = {
      ..wire,
      max_columns: @schema.field_count(
        @lower.preparation_schema_at(
          @lower.bound_preparation(
            @publication_host.client_infer_occurrence_preparation(
              model._occurrence,
            ),
          ),
          @pipeline.Step(step - 1),
        ).unwrap(),
      ),
    }
    let identity_workspace = @execution.completed_relation_identity_scan_workspace_slots(
      model_input,
      execution.rows.input_values,
      model_wire,
      model_wire,
    ).unwrap()
    let identity = match
      @execution.start_completed_relation_identity_scan(
        model_input,
        10,
        execution.rows.input_values,
        model_wire,
        model_wire,
        { max_fields: 10, max_bytes: 20000, max_nodes: 10000, max_depth: 32, },
        100000,
        identity_workspace,
      ) {
      Ok(value) => value
      Err(@execution.Unavailable) =>
        fail("mixed fixture identity scan: Unavailable")
      Err(@execution.NotCellRepresentation) =>
        fail("mixed fixture identity scan: NotCellRepresentation")
      Err(@execution.Admission(_)) =>
        fail("mixed fixture identity scan: Admission")
      Err(@execution.Wire(_)) => fail("mixed fixture identity scan: Wire")
      Err(@execution.Schema(_)) => fail("mixed fixture identity scan: Schema")
      Err(_) => fail("mixed fixture identity scan: other")
    }
    let mut identified = false
    for _ in 0..<10000 {
      if @execution.advance_completed_relation_identity_scan(identity, 31).unwrap().0 {
        identified = true
        break
      }
    }
    assert_true(identified)
    let receipt = @execution.finish_completed_relation_identity_scan(identity).unwrap()
    let call_scope = @publication_host.issue_client_infer_occurrence_call_scope(
      model._occurrence,
      model.graph,
      model_input,
      receipt,
      100000,
      10000,
      100,
      sources=Some(source_closure),
      result_inputs=[imported],
    ).unwrap()
    assert_true(
      @publication.run_evidence_value_json(
        @publication_host.client_infer_call_scope_artifact(call_scope),
      ).contains("actql-model-input-artifact/0.1"),
    )
    assert_true(
      @strategy.release_captured_effect_local_unit_inputs(producer_unit),
    )
    assert_true(
      @strategy.release_captured_completed_unit_results(producer_pins),
    )
    assert_false(cancel_client_infer_input(input))
    assert_true(cleanup_client_infer_input(input).unwrap())
    let stop_observed = Ref(false)
    let stopping_right = @execution.restrict_supplied_relation_read(right, () => {
      stop_observed.val = true
      @strategy.stop_captured_dag(captured_run)
      true
    })
    assert_true(
      @strategy.complete_captured_supplied_input(
        captured_run, lookup_index, stopping_right,
      )
      is Err(@strategy.ForeignCapture),
    )
    assert_true(stop_observed.val)
    assert_true(@publication_host.client_keyed_left_read_rows(left) is None)
    assert_true(close_retained_effect_task_scope(task_scope))
    @row_source_host.close_accounted_row_run(keyed_child).unwrap()
    assert_true(
      @publication_host.cleanup_client_keyed_lookup_input(lookup, 10000)
      is Ok(true),
    )
    if following {
      assert_false(
        @publication_host.client_infer_composed_sources_matches(
          source_closure,
          graphs[1].occurrence,
        ),
      )
    }
    @local.cancel_managed_provider(child) |> ignore
    assert_true(@local.cleanup_managed_provider(child) is Ok(true))
    return
  }
  if whole {
    assert_true(
      @row_source_host.borrow_row_captured_input_originals(
        closed_inputs, ledger, 100000,
      )
      is Some(_),
    )
  } else {
    if shared {
      assert_true(
        @row_source_host.retain_row_captured_inputs(captures, ledger, 100000)
        is None,
      )
    } else {
      assert_true(
        @row_source_host.retain_row_captured_inputs(captures, ledger, 100000)
        is Some(_),
      )
    }
    assert_true(
      @row_source_host.borrow_row_captured_inputs(captures, ledger, 100000)
      is Some(_),
    )
  }
  let sources = if whole {
    closed_inputs.filter_map(@row_source_host.row_captured_input_source)
  } else {
    captures.map(capture => {
      @row_source_host.row_capture_source(capture).unwrap()
    })
  }
  assert_eq(sources.length(), 2)
  let children = []
  let source_results = []
  for
    slot, source_capacity in (if shared_source_producers {
      whole_capacities
    } else {
      []
    }) {
    let (task, sequence) = prepared_installed_effect_source_sequence(
      shared_plan.unwrap(),
      slot,
    ).unwrap()
    let owner = @execution.generated_sequence_owner(sequence)
    let step = @execution.generated_sequence_step_index_at(sequence, 0).unwrap()
    let bound = @query.bind_captured_source_operation(
      sources[slot],
      owner,
      step,
      0,
    ).unwrap()
    let read = @execution.prepare_producer_read(
      owner,
      bound,
      10000,
      measurement.max_bytes,
    ).unwrap()
    let bindings = [(step, 0, @execution.fixed_completed_relation_read(read))]
    let provider = @local.local_bounded_relation_provider(
      execution, measurement, sequence,
    ).unwrap()
    let child = @local.start_managed_provider_with_inputs_and_execution(
      provider,
      sequence,
      [@local.managed_provider_relation_input(read)],
      2,
      measurement.max_bytes,
      execution,
    ).unwrap()
    children.push(child)
    let mut output = None
    for _ in 0..<10000 {
      match @local.advance_managed_provider(child, 7).unwrap() {
        @local.Complete(value, ..) => {
          output = Some(value)
          break
        }
        @local.Continue(..) | @local.Settling(_, ..) => ()
        _ => fail("named Source Result did not complete")
      }
    }
    let proof = @execution.retain_completed_fixed_segment_inputs(
      output.unwrap(),
      sequence,
      bindings,
      100000,
    ).unwrap()
    assert_true(
      @query.captured_source_matches_input_acquisition(
        sources[slot],
        source_capacity.original,
      ),
    )
    source_results.push((task, sequence, bindings, proof))
  }
  let selected_plan = if installed is Some(_) { installed } else { shared_plan }
  let selected = match selected_plan {
    Some(plan) => plan.graph
    None => {
      let owner = ClientLocalSequenceOwner::Effect(prepared)
      let direct = installed_direct_occurrences_owned(owner).unwrap()
      let materials = if whole {
        whole_capacities.mapi((index, capacity) => {
          let (stage, _, _) = @publication_host.client_direct_acquisition_occurrence_at(
            direct, index,
          ).unwrap()
          InstalledWholeMaterial(
            stage,
            capacity.original,
            @row_source_host.row_input_acquisition_limits(capacity.acquisition),
            capacity.reader,
          )
        })
      } else {
        requirements.map(requirement => {
          InstalledQueryMaterial(
            installed_pending_query_capture_capacity(requirement, 0L, 0L).unwrap(),
          )
        })
      }
      installed_capture_source_decisions(owner, direct, materials.iter()).unwrap().0
    }
  }
  let sequences = match selected_plan {
    Some(plan) => plan.sequences
    None =>
      prepare_client_effect_local_sequences(
        prepared,
        contracts,
        source_query_original_values,
        Some(source_query_original_fragment),
        None,
      ).unwrap()
  }
  let allowed = @publication_host.issue_client_effect_allowed_run(
    model._compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared,
    allowed,
    model.definition,
  ).unwrap()
  let checked = @publication_host.prepared_client_effect_run_graph(bound)
  let retained_results = if shared_source_producers {
    assert_eq(source_results.length(), 2)
    // Import the two actual proofs in reverse order. Each stays at the
    // checked producer coordinate carried by the proof.
    [source_results[1], source_results[0]]
  } else {
    source_results
  }
  let open_bound = () => {
    @strategy.open_source_inputs_effect_run_dag(
      checked,
      selected,
      sources,
      ledger,
      source_results=retained_results,
    )
  }
  let before_foreign = @resources.ledger_usage(ledger)
  // A missing occurrence is an unopened slot. Repeating a receipt cannot
  // fill a second occurrence, even when both inputs belong to this Run.
  for duplicate in [[sources[0], sources[0]], [sources[1], sources[1]]] {
    assert_true(
      @strategy.open_source_inputs_effect_run_dag(
        checked,
        selected,
        duplicate,
        ledger,
        source_results~,
      )
      is Err(@strategy.ForeignCapture),
    )
  }
  if shared_source_producers {
    assert_true(
      @strategy.open_source_inputs_effect_run_dag(
        checked,
        selected,
        sources,
        ledger,
        source_results=[source_results[0], source_results[0]],
      )
      is Err(@strategy.ForeignCapture),
    )
  }
  assert_eq(@resources.ledger_usage(ledger), before_foreign)
  let (configured, host) = match managed {
    Some((owner, _)) => {
      let (configured, host, _) = open_installed_effect_managed_host(
          owner,
          bound,
          sources,
          source_results=retained_results,
        )
        .unwrap()
        .unwrap()
      (configured, host)
    }
    None => {
      let host = open_bound().unwrap()
      (
        original_keyed_fixture_compute_host(
          host, sequences, model, execution, measurement,
        ),
        host,
      )
    }
  }
  let dag = @strategy.captured_effect_run_dag(host)
  let (lookup_index, lookup_slot, _) = @publication_host.bound_client_keyed_source_port(
    keyed, selected,
  ).unwrap()
  let lookup_task = lookup_slot.consumer
  if initial_identity_policy {
    assert_eq(@strategy.captured_dag_generation(dag), 0)
    assert_true(
      @strategy.configure_captured_managed_identity_policy(
        dag, false, false, false, false,
      ),
    )
    assert_false(
      @strategy.configure_captured_managed_identity_policy(
        dag, false, false, false, false,
      ),
    )
  }
  for slot, (producer, sequence, bindings, proof) in source_results {
    assert_true(@strategy.captured_task_completed(dag, producer))
    let owner = @execution.generated_sequence_owner(sequence)
    let target = @lower.preparation_output_target(
      @lower.bound_preparation(owner),
    ).unwrap()
    let imported = @strategy.captured_task_output(dag, producer, target).unwrap()
    let original = @execution.completed_fixed_segment_inputs_output(
      proof, sequence, bindings,
    ).unwrap()
    assert_true(@execution.completed_output_same_occurrence(original, imported))
    let source_read = @query.captured_source_original_input_read(sources[slot]).unwrap()
    assert_false(
      @strategy.source_input_dag_matches_read_at(dag, source_read, producer),
    )
    if restored {
      assert_true(
        retain_accounted_client_source_capture_input(
          restorations[1 - slot],
          dag,
          producer,
        )
        is Err(BindingMismatch),
      )
      assert_true(
        retain_accounted_client_source_capture_input(
          restorations[slot],
          dag,
          lookup_task,
        )
        is Err(BindingMismatch),
      )
      retain_accounted_client_source_capture_input(
        restorations[slot],
        dag,
        producer,
      ).unwrap()
      assert_true(
        retain_accounted_client_source_capture_input(
          restorations[slot],
          dag,
          producer,
        )
        is Err(BindingMismatch),
      )
    } else {
      assert_true(
        @row_source_host.check_row_input_compute_binding(
          captures[slot],
          dag,
          producer,
        )
        is Ok(_),
      )
      assert_true(
        @row_source_host.check_row_input_compute_binding(
          captures[1 - slot],
          dag,
          producer,
        )
        is Err(_),
      )
      assert_true(
        @row_source_host.check_row_input_compute_binding(
          captures[slot],
          dag,
          lookup_task,
        )
        is Err(_),
      )
    }
  }
  let held_lookup : Ref[@publication_host.ClientKeyedLookupInput?] = Ref(None)
  let task_scope = open_retained_effect_local_tasks_guarded(
    configured,
    host,
    7,
    100000,
    () => {
      sources.all(@query.captured_source_available) &&
      managed
      .map(value => {
        check_installed_effect_managed_run(value.0, prepared, original_request)
        is Ok(_)
      })
      .unwrap_or(true)
    },
    receive_input=fn(task, acquisition, _, _) {
      guard task == lookup_task && acquisition == lookup_index else {
        return Err(UnsupportedGraph)
      }
      guard held_lookup.val is Some(lookup) else { return Err(Fenced) }
      match managed {
        Some((owner, _)) =>
          bind_installed_effect_managed_keyed_host(
            owner,
            host,
            lookup,
            model.graph,
          ).map_err(_ => UnsupportedGraph)
        None =>
          @publication_host.finish_client_keyed_lookup_input(lookup)
          .map_err(_ => UnsupportedGraph)
          .bind(read => {
            @strategy.complete_captured_supplied_input(dag, lookup_index, read).map_err(_ => {
                UnsupportedGraph
              },
            )
          })
      }
    },
  ).unwrap()
  let task_slots = @strategy.host_task_steps(task_scope.first, task_scope.count)
  let receiving = advance_original_keyed_fixture(
    task_scope,
    task_slots,
    NextTask,
    lookup_task,
  )
  guard receiving is AwaitAuthorization(lookup_plan) &&
    lookup_plan.await_inputs is Some(receive_lookup) else {
    fail("the checked Lookup task must request its original input")
  }
  let rows = if whole {
    closed_inputs
  } else {
    captures.map(capture => @row_source_host.row_capture_input(capture).unwrap())
  }
  let borrow = task_scope.borrow_original_predecessors(dag)
  let left = match managed {
    Some((owner, _)) =>
      prepare_installed_original_composed_keyed_host_input_left(
        owner,
        scope,
        model.compiled,
        model.definition,
        model.graph,
        keyed,
        index => rows.get(index),
        host,
        10000,
        4096,
        borrow,
      )
    None =>
      @publication_host.prepare_client_original_composed_keyed_host_input_left(
        scope,
        model.compiled,
        model.definition,
        model.graph,
        keyed,
        index => rows.get(index),
        host,
        sequences[lookup_task],
        10000,
        4096,
        borrow,
      )
  }
  let left = left.unwrap()
  assert_eq(@publication_host.client_keyed_left_read_rows(left), Some(1))
  let retire_task_scope = () => {
    let retired = close_retained_effect_task_scope(task_scope)
    for child in children {
      if !(@local.cleanup_managed_provider(child) is Ok(true)) {
        return false
      }
    }
    retired
  }
  let before_lookup = @resources.ledger_usage(ledger)
  let lookup = match
    @publication_host.start_client_original_composed_keyed_lookup_input(
      left,
      if large_lookup_policy {
        2147483647
      } else {
        4096
      },
      if large_lookup_policy {
        2147483647
      } else {
        10000
      },
    ) {
    Ok(value) => value
    Err(issue) => {
      let reason = match issue {
        @publication_host.ForeignLeft => "ForeignLeft"
        @publication_host.Assembly(reason) => "Assembly:" + reason
        @publication_host.Physical(_) => "Physical"
        _ => "Other"
      }
      fail("original Model Scope lookup: " + reason)
    }
  }

  if captured_source_metadata {
    let original_limits = original_keyed_content_workspace().export_limits
    let limits = match identity_wire_nodes {
      None => original_limits
      Some(nodes) =>
        {
          ..original_limits,
          payload_wire: { ..original_limits.payload_wire, max_nodes: nodes.0, },
          logical_wire: { ..original_limits.logical_wire, max_nodes: nodes.1, },
        }
    }
    let left_identity = if declared_activation_record {
      @publication_host.prepare_client_keyed_captured_left_identity(
        lookup, limits, 1000000,
      )
    } else {
      @publication_host.prepare_client_keyed_native_left_identity(
        lookup,
        1,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        1000000,
        100000,
      )
    }
    match left_identity {
      Ok(_) => ()
      Err(@publication_host.Assembly(reason)) =>
        fail("left metadata: " + reason)
      Err(@publication_host.CompletedIdentity(issue)) => {
        let reason = match issue {
          @execution.Unavailable => "Unavailable"
          @execution.NotCellRepresentation => "NotCellRepresentation"
          @execution.InvalidTarget => "InvalidTarget"
          @execution.NotFinished => "NotFinished"
          @execution.Closed => "Closed"
          @execution.ForeignMaterial => "ForeignMaterial"
          @execution.CanonicalRow => "CanonicalRow"
          @execution.Admission(_) => "Admission"
          @execution.Wire(_) => "Wire"
          @execution.Schema(_) => "Schema"
          @execution.ResultView(_) => "ResultView"
        }
        fail("left metadata: " + reason)
      }
      Err(@publication_host.Physical(_)) => fail("left metadata: Physical")
      Err(_) => fail("left metadata: other typed refusal")
    }
    // Preserve the fixture Run's existing absolute retention selection.
    // Lookup receives the issued original, just like the live Run does.
    let retention = original_composed_keyed_metadata_retention(
      extension=if declared_activation_record {
        "2026-11-06T04:00:00.000Z"
      } else {
        "2026-11-06T03:00:00.000Z"
      },
    )
    let before = @resources.ledger_usage(ledger)
    // Both identities have the same schema and row contents, but only the
    // original captured Source identity may occupy its selected slot.
    assert_true(
      @publication_host.bind_client_keyed_whole_source_metadata(
        lookup,
        0,
        whole_identities[1],
        whole_observations[0].0,
        whole_observations[0].1,
        original_request,
        retention,
        16777216,
        1024,
        20,
      )
      is Err(_),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    if borrowed_source_failure {
      let capacity = whole_capacities[0]
      let facts = @planning.source_acquisition_evidence_facts(capacity.original).unwrap()
      let other_scope = @row_source_host.issue_row_input_source_evidence(
        capacity.acquisition,
        captures[0],
        whole_identities[0],
        whole_observations[0].0,
        "sha256:" + "f".repeat(64),
        facts.source_data_policy_cid,
        "2026-11-05T00:00:01.000Z",
      ).unwrap()
      assert_true(
        @publication_host.bind_client_keyed_whole_source_metadata(
          lookup,
          0,
          whole_identities[0],
          whole_observations[0].0,
          other_scope,
          original_request,
          retention,
          16777216,
          1024,
          20,
        )
        is Err(
          @publication_host.Assembly("foreign_captured_source_observation"),
        ),
      )
      assert_true(
        @publication_host.cleanup_client_keyed_lookup_input(lookup, 10000).unwrap(),
      )
      for index, source in sources {
        assert_true(
          @query.captured_source_relation_dependency_bodies(
            whole_identities[index],
            source,
          )
          is Some(_),
          msg="failed metadata cleanup must return only its borrowed alias",
        )
      }
      assert_true(retire_task_scope())
      for run in runs {
        @row_source_host.close_accounted_row_run(run).unwrap()
      }
      assert_true(
        @publication_host.finish_client_model_read_scope(
          scope,
          model.compiled,
          model.definition,
          model.graph,
          true,
        ).unwrap(),
      )
      assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
      assert_eq(
        @resources.ledger_usage(ledger).attempts,
        before_lookup.attempts,
      )
      return
    }
    for index in 0..<2 {
      let (logical, observation) = whole_observations[index]
      let result = @publication_host.bind_client_keyed_whole_source_metadata(
        lookup,
        index,
        whole_identities[index],
        logical,
        observation,
        original_request,
        retention,
        source_metadata_wire_bytes,
        1024,
        20,
      )
      let bound = match result {
        Ok(value) => value
        Err(@publication_host.Assembly(reason)) =>
          fail("captured metadata: " + reason)
        Err(@publication_host.Physical(issue)) =>
          fail("captured metadata: " + @debug.to_string(issue))
        Err(@publication_host.SourceLogical(@publication_host.Admission(issue))) =>
          fail("captured metadata logical: " + @debug.to_string(issue))
        Err(@publication_host.Identity(@publication.Contract(issue))) =>
          fail("captured metadata contract: " + @debug.to_string(issue))
        Err(@publication_host.Wire(issue)) =>
          fail("captured metadata request: " + @debug.to_string(issue))
        Err(_) => fail("captured metadata: other typed refusal")
      }
      assert_true(physical_equal(bound.identity, whole_identities[index]))
      assert_true(physical_equal(bound.logical, logical))
      assert_true(physical_equal(bound.observation, observation))
      assert_eq(
        @encode.document_text(bound.request),
        if canonical_source_request {
          "{\"glob\":null,\"paths\":null}"
        } else {
          "{}"
        },
      )
      let previous = @resources.ledger_usage(ledger)
      assert_true(
        @publication_host.bind_client_keyed_whole_source_metadata(
          lookup,
          index,
          whole_identities[index],
          logical,
          observation,
          original_request,
          retention,
          16777216,
          1024,
          20,
        )
        is Err(_),
      )
      assert_eq(@resources.ledger_usage(ledger), previous)
    }
    let before_relation = @resources.ledger_usage(ledger)
    let relation = match
      @publication_host.prepare_client_keyed_native_left_relation(
        lookup, original_request, retention, "declared-file-component-issuer", 16777216,
        1024, 20,
      ) {
      Ok(value) => value
      Err(@publication_host.Assembly(reason)) =>
        fail("left Relation: " + reason)
      Err(@publication_host.Physical(issue)) =>
        fail("left Relation: " + @debug.to_string(issue))
      Err(@publication_host.Identity(issue)) =>
        fail("left Relation: " + @debug.to_string(issue))
      Err(@publication_host.Derivation(issue)) =>
        fail("left Relation: " + @debug.to_string(issue))
      Err(_) => fail("left Relation: other typed refusal")
    }
    assert_true(
      physical_equal(
        @publication_host.client_keyed_native_left_relation(lookup).unwrap(),
        relation,
      ),
    )
    assert_true(
      @resources.ledger_usage(ledger).reserved_retention_bytes -
      before_relation.reserved_retention_bytes <
      1048576L,
    )
    assert_true(
      @publication.result_retention_bounds_equal(retention, relation.retention),
    )
    assert_true(
      @publication.result_retention_bounds_equal(
        retention,
        relation.response_retention,
      ),
    )
    let derivation = @publication.publication_contract_json(
      @publication.result_ordering_derivation_contract(relation.ordering),
    )
    guard @json.parse(derivation) is Object(fields) &&
      fields["input_relation_cids"] is Array(inputs) else {
      fail("left derivation input set")
    }
    // The two original captures remain distinct occurrences. Their identical
    // admitted upstream Relation appears once in the derivation CID set.
    assert_eq(inputs.length(), 1)
    let upstream = @publication_host.client_keyed_native_source_evidence(
      lookup, 0,
    ).unwrap()
    assert_eq(
      inputs[0].stringify(),
      "\"" +
      @publication.publication_contract_identity(upstream.relation) +
      "\"",
    )
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.transferred_bytes, before.transferred_bytes)
    assert_true(
      after.reserved_retention_bytes - before.reserved_retention_bytes <
      1048576L,
    )
    assert_true(
      after.reserved_execution_bytes - before.reserved_execution_bytes <
      1048576L,
    )
  }

  if left_plan_reentry {
    let limits = original_keyed_content_workspace().export_limits
    let planned = Ref(false)
    let reentering = Ref(false)
    activation_source_live.val = Some(() => {
      if !reentering.val && !planned.val {
        reentering.val = true
        let result = @publication_host.start_client_keyed_lookup_request_plan(
          lookup,
          native_read_profile=native_profile.map(value => value.1),
        )
        reentering.val = false
        if result is Ok(_) {
          planned.val = true
        }
      }
    })
    let outer = @publication_host.prepare_client_keyed_native_left_identity(
      lookup,
      1,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      1000000,
      100000,
    )
    activation_source_live.val = None
    assert_true(
      planned.val,
      msg="Source.live must preserve its original started plan",
    )
    assert_true(
      outer is Err(@publication_host.Assembly("claimed_native_left_identity")),
      msg="original plan wins before outer identity publication",
    )
    assert_true(
      @publication_host.client_keyed_native_left_identity(lookup) is None,
    )
  }
  if left_identity_reentry {
    let limits = original_keyed_content_workspace().export_limits
    let issue_left = () => {
      @publication_host.prepare_client_keyed_native_left_identity(
        lookup,
        1,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        1000000,
        100000,
      )
    }
    let first : Ref[@publication_host.ClientKeyedNativeLeftIdentity?] = Ref(
      None,
    )
    let reentering = Ref(false)
    let inner_issue = Ref("not-observed")
    activation_source_live.val = Some(() => {
      if !reentering.val && first.val is None {
        reentering.val = true
        let result = issue_left()
        reentering.val = false
        match result {
          Ok(identity) => first.val = Some(identity)
          Err(@publication_host.CompletedIdentity(issue)) =>
            inner_issue.val = match issue {
              @execution.Unavailable => "Unavailable"
              @execution.NotCellRepresentation => "NotCellRepresentation"
              @execution.InvalidTarget => "InvalidTarget"
              @execution.NotFinished => "NotFinished"
              @execution.Closed => "Closed"
              @execution.ForeignMaterial => "ForeignMaterial"
              @execution.CanonicalRow => "CanonicalRow"
              @execution.Admission(_) => "Admission"
              @execution.Wire(_) => "Wire"
              @execution.Schema(_) => "Schema"
              @execution.ResultView(_) => "ResultView"
            }
          Err(@publication_host.Assembly(issue)) =>
            inner_issue.val = "Assembly:" + issue
          Err(_) => inner_issue.val = "other typed refusal"
        }
      }
    })
    let outer = issue_left()
    activation_source_live.val = None
    guard first.val is Some(original_identity) else {
      fail(
        "Source.live must return its original left identity: " + inner_issue.val,
      )
    }
    assert_true(
      outer is Err(@publication_host.Assembly("claimed_native_left_identity")),
      msg="outer current observer must preserve the original returned by Source.live",
    )
    assert_true(
      physical_equal(
        @publication_host.client_keyed_native_left_identity(lookup).unwrap(),
        original_identity,
      ),
    )
    assert_eq(original_identity.rows, 1)
  }
  if large_lookup_policy {
    let after_lookup = @resources.ledger_usage(ledger)
    // The two actual empty assembly buffers fit the existing small fixture
    // allowance even with large logical quotas. The complete expected keyed
    // input/Model mapping below still executes; no row or byte cap is lowered.
    assert_true(
      after_lookup.reserved_execution_bytes -
      before_lookup.reserved_execution_bytes <
      1048576L,
    )
    assert_true(
      after_lookup.reserved_retention_bytes -
      before_lookup.reserved_retention_bytes <
      1048576L,
    )
  }
  assert_true(
    @publication_host.client_composed_keyed_lookup_matches_model_parent(
      lookup,
      model.compiled,
      model.definition,
      model.graph,
      ledger,
    ),
  )
  // The SAME left cannot open another assembly, even with identical bounds.
  assert_true(
    @publication_host.start_client_original_composed_keyed_lookup_input(
      left, 4096, 10000,
    )
    is Err(_),
  )
  if retained_input_root {
    let before = @resources.ledger_usage(ledger)
    // No completed right input exists yet. An omitted duplicate vector never
    // substitutes for the original lookup's completed-input association.
    assert_true(
      start_client_composed_infer_input(
        model._occurrence,
        prefix,
        [],
        execution,
        measurement,
        mapping,
        keyed=Some(lookup),
      )
      is Err(UnsupportedProgram),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
  }
  let activation_at = if declared_activation_record {
    "2026-11-05T00:00:01.000Z"
  } else {
    "2026-10-26T00:00:00.000Z"
  }
  if pre_dispatch_plan && !left_plan_reentry {
    assert_true(
      @publication_host.client_keyed_lookup_native_transport(lookup) is None,
    )
    if native_profile is Some((_, profile)) {
      let wire = @publication.publication_contract_json(profile)
      let body = wire.replace(
        old="\"content_utf8_field\":\"text\"",
        new="\"content_utf8_field\":\"other\"",
      )
      // The body has a valid fresh CID but is absent from the SAME checked Source.
      let parsed = @json.parse(body)
      guard parsed is Object(fields) else { fail("original profile body") }
      fields.remove("transport_cid")
      let undeclared = @publication.seal_publication_contract(
        if captured_source_metadata {
          "declared_file_content_read"
        } else {
          "native_file_content_read"
        },
        parsed.stringify(),
        16384,
        1024,
        20,
      ).unwrap()
      let refusal = @publication_host.start_client_keyed_lookup_request_plan(
        lookup,
        native_read_profile=Some(undeclared),
      )
      if native_activation {
        assert_true(
          refusal
          is Err(@publication_host.Assembly("foreign_native_read_profile")),
        )
      } else {
        assert_true(
          refusal
          is Err(@publication_host.Assembly("undeclared_native_read_profile")),
        )
      }
    }
    if restart is Some([_]) {
      @publication_host.start_client_keyed_lookup_request_plan(
        lookup,
        native_read_profile=@publication_host.client_infer_plan_native_keyed_read_profile(
          model.graph,
        ),
      ).unwrap()
    } else if declared_activation_record {
      @publication_host.start_client_keyed_declared_file_request_plan(
        lookup, activation_at, 0L, "declared-file-component-issuer",
      ).unwrap()
    } else {
      @publication_host.start_client_keyed_lookup_request_plan(
        lookup,
        native_read_profile=match native_profile {
          Some((_, profile)) => Some(profile)
          None => None
        },
      ).unwrap()
    }
  }
  fn dependency_originals() -> Array[(String, String, String)] raise {
    let done = @publication_host.client_keyed_lookup_native_completion(lookup).unwrap()
    let dependencies = match
      @publication_host.client_keyed_lookup_native_dependency_bodies(
        lookup,
        done.retention,
        {
          max_entries: 4096,
          max_total_bytes: 16777216,
          max_depth: 64,
          max_references: 65536,
        },
        10000,
        100,
        physical_source=Some(
          @row_source_host.row_declaration_file_read_physical_source(
            declaration,
            native_profile.unwrap().1,
          ).unwrap(),
        ),
      ) {
      Ok(value) => value
      Err(ForeignInput) => fail("foreign lookup original")
      Err(Static(_)) => fail("lookup static dependency")
      Err(ConstructionRefused) => fail("lookup dependency construction")
      Err(Dependency(InvalidBody)) => fail("lookup invalid dependency body")
      Err(Dependency(_)) => fail("lookup dependency bounds")
      Err(ForeignExport) => fail("lookup foreign export")
    }
    assert_true(!dependencies.is_empty())
    dependencies.map(body => {
      (
        @publication.captured_effect_dependency_body_kind(body),
        @publication.captured_effect_dependency_body_cid(body),
        @publication.captured_effect_dependency_body_json(body),
      )
    })
  }
  let preparation = @publication_host.start_client_keyed_lookup_request(
    lookup, 0,
  ).unwrap()
  let mut request = None
  for _ in 0..<10000 {
    match
      @publication_host.advance_client_keyed_lookup_request(lookup, preparation) {
      @publication_host.ClientKeyedRequestContinue(..) => ()
      @publication_host.ClientKeyedRequestComplete(value, ..) => {
        request = Some(value)
        break
      }
      _ => fail("the original checked keyed request must complete")
    }
  }
  let request = request.unwrap()
  let request = if pre_dispatch_plan {
    @publication_host.retain_client_keyed_lookup_planned_request(
      lookup, request,
    ).unwrap()
    let before_metadata = @resources.ledger_usage(ledger)
    if installed_capture_plan_finish {
      @publication_host.finish_client_keyed_capture_request_plan(
        lookup, request_metadata_policy, 1024, 20,
      ).unwrap()
    } else {
      @publication_host.finish_client_keyed_lookup_request_plan(
        lookup, request_metadata_policy, 1024, 20,
      ).unwrap()
      |> ignore
    }
    if request_metadata_policy > 16384 {
      // This fixture has one actual retained Request. A larger accepted wire
      // policy must not reserve that ceiling for its tiny key-set/static body.
      // Both domains still include the real writer/parser/control overlap.
      let after_metadata = @resources.ledger_usage(ledger)
      assert_true(
        after_metadata.reserved_retention_bytes -
        before_metadata.reserved_retention_bytes <
        1000000L,
      )
      assert_true(
        after_metadata.reserved_execution_bytes -
        before_metadata.reserved_execution_bytes <
        1000000L,
      )
      assert_eq(after_metadata.attempts, before_metadata.attempts)
      assert_eq(
        after_metadata.transferred_bytes,
        before_metadata.transferred_bytes,
      )
    }
    if native_activation && !installed_capture_plan_finish {
      @publication_host.prepare_client_keyed_native_batch_plan(
        lookup, 16384, 1024, 20,
      ).unwrap()
      |> ignore
    }
    if restart is Some([(wire, activation, page, expected)]) {
      let before = @resources.ledger_usage(ledger)
      let limits : @execution.RetainedRowDecodeLimits = {
        max_bytes: 16777216,
        max_nodes: 10000,
        max_depth: 100,
        max_text_bytes: 16777216,
      }
      let current = Ref(true)
      let fund = (_, _, _) => true
      // An identical page and activation cannot be transplanted to another
      // checked occurrence, even when the declaration and Run are unchanged.
      for field in ["stage", "source_input", "step", "task"] {
        let key = "\"" + field + "\":\""
        let foreign = wire.replace(old=key, new=key + "9")
        assert_true(foreign != wire)
        assert_true(
          @publication_host.prepare_client_model_lookup_reconstruction(
            lookup,
            "run/0",
            foreign,
            original_request,
            activation_at,
            activation_at,
            limits,
            () => current.val,
            fund,
          )
          is Err(_),
        )
      }
      let prepared = @publication_host.prepare_client_model_lookup_reconstruction(
        lookup,
        "run/0",
        wire,
        original_request,
        activation_at,
        activation_at,
        limits,
        () => current.val,
        fund,
      ).unwrap()
      let binding = prepared.bindings[0]
      let saved = binding
        .read_page(
          activation,
          page,
          prepared.done.receipt,
          0,
          @publication.publication_contract_identity(model.definition),
          @publication_host.client_request_scope_cid(original_request),
          16777216,
          10000,
          100,
        )
        .unwrap()
      assert_true(
        @publication_host.restore_client_model_lookup_capture(
          prepared,
          [],
          limits,
          issuer,
          () => current.val,
          fund,
        )
        is Err(_),
      )
      current.val = false
      assert_true(
        @publication_host.restore_client_model_lookup_capture(
          prepared,
          [saved],
          limits,
          issuer,
          () => current.val,
          fund,
        )
        is Err(_),
      )
      current.val = true
      match
        @publication_host.restore_client_model_lookup_capture(
          prepared,
          [saved],
          limits,
          issuer,
          () => current.val,
          fund,
        ) {
        Err(@publication_host.Assembly(reason)) => fail(reason)
        Err(_) => fail("original lookup replay")
        Ok(_) => ()
      }
      assert_eq(
        @publication_host.client_model_lookup_replayed_at(lookup),
        Some(activation_at),
      )
      let replay = dependency_originals()
      assert_eq(replay.length(), expected.length())
      for index, original in expected {
        assert_true(replay[index] == original)
      }
      let replayed = @publication_host.finish_client_keyed_lookup_input(lookup).unwrap()
      assert_true(@execution.supplied_relation_read_available(replayed))
      current.val = false
      assert_false(@execution.supplied_relation_read_available(replayed))
      let after = @resources.ledger_usage(ledger)
      assert_eq(before.attempts, after.attempts)
      assert_eq(before.transferred_bytes, after.transferred_bytes)
      assert_true(
        @publication_host.cleanup_client_keyed_lookup_input(lookup, 10000).unwrap(),
      )
      assert_true(retire_task_scope())
      for run in runs {
        @row_source_host.close_accounted_row_run(run).unwrap()
      }
      if managed is Some((owner, _)) {
        quiesce_installed_managed_run(owner).unwrap()
      }
      assert_true(
        @publication_host.finish_client_model_read_scope(
          scope,
          model.compiled,
          model.definition,
          model.graph,
          true,
        ).unwrap(),
      )
      if managed is Some((owner, _)) {
        retire_installed_managed_run(owner).unwrap()
      }
      let usage = @resources.ledger_usage(ledger)
      assert_eq(usage.held_bytes, 0L)
      assert_eq(usage.reserved_retention_bytes, 0L)
      assert_eq(usage.reserved_execution_bytes, 0L)
      return
    }
    if native_profile is Some((_, profile)) {
      let transport = @publication_host.client_keyed_lookup_native_transport(
        lookup,
      ).unwrap()
      let wire = @publication.publication_contract_json(transport)
      assert_true(
        wire.contains(
          "\"adapter_contract_cid\":\"" +
          @publication.publication_contract_identity(profile) +
          "\"",
        ),
      )
      assert_true(
        wire.contains(
          "\"batching\":{\"kind\":\"single\",\"max_keys_per_batch\":1}",
        ),
      )
    }
    let selected = @publication_host.client_keyed_lookup_planned_request(
      lookup, 0,
    ).unwrap()
    assert_true(physical_equal(selected, request))
    selected
  } else {
    request
  }
  assert_eq(
    @publication_host.find_client_keyed_lookup_response(lookup, request).unwrap(),
    -1,
  )
  if restored && shared_source_producers {
    for capture in captures {
      assert_true(@row_source_host.row_capture_original_read(capture) is None)
    }
    let original_inputs = closed_inputs.mapi((rank, _) => {
      let slot = @publication_host.client_keyed_native_source_index(
        lookup, rank,
      ).unwrap()
      closed_inputs[slot]
    })
    let listings = original_inputs.map(input => {
      @row_source_host.row_captured_input_source(input).unwrap()
    })
    let reads = original_inputs.map(
      @row_source_host.row_captured_input_original_read,
    )
    assert_true(reads.all(read => read is Some(_)))
    let before = @resources.ledger_usage(ledger)
    assert_true(
      @publication_host.start_client_keyed_file_locator(
        lookup,
        request,
        [listings[1], listings[0]],
        reads,
      )
      is Err(@publication_host.ForeignLeft),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let locator = @publication_host.start_client_keyed_file_locator(
      lookup, request, listings, reads,
    ).unwrap()
    defer @publication_host.cancel_client_keyed_file_locator(locator)
    let mut found = None
    for _ in 0..<32 {
      if @publication_host.advance_client_keyed_file_locator(locator).unwrap()
        is Some(path) {
        found = Some(@utf8.encode(path))
        break
      }
    }
    assert_eq(found, Some(@utf8.encode(listing_path)))
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.transferred_bytes, before.transferred_bytes)
  }
  assert_true(
    @publication_host.client_composed_keyed_request_matches_model_parent(
      request,
      model.compiled,
      model.definition,
      model.graph,
      ledger,
    ),
  )
  assert_eq(
    @publication_host.client_composed_keyed_request_model_rows(
      request,
      model.compiled,
      model.definition,
      model.graph,
      ledger,
    ),
    Some(1),
  )
  let mut original_activation = b""
  let mut original_page = b""
  let request_value = @publication_host.client_keyed_request_value(
    request, keyed,
  ).unwrap()
  if native_activation {
    let activation_issuer = if declared_activation_record {
      "declared-file-component-issuer"
    } else {
      "native-component-issuer"
    }
    let winner : Ref[@publication_host.ClientKeyedNativeActivation?] = Ref(None)
    let reentering = Ref(false)
    if activation_reentry {
      activation_source_live.val = Some(() => {
        if !reentering.val && winner.val is None {
          reentering.val = true
          let prepared = @publication_host.prepare_client_keyed_native_activation(
            lookup, request, original_request, activation_issuer, activation_at,
            0L, 16384, 1024, 20,
          )
          reentering.val = false
          if prepared is Ok(value) {
            winner.val = Some(value)
          }
        }
      })
    }
    let outer = @publication_host.prepare_client_keyed_native_activation(
      lookup, request, original_request, activation_issuer, activation_at, 0L, 16384,
      1024, 20,
    )
    activation_source_live.val = None
    let activation = if activation_reentry {
      guard winner.val is Some(first) else {
        fail("same Source.live must prepare its inner original")
      }
      assert_true(
        outer is Err(@publication_host.Assembly("claimed_native_activation")),
        msg="outer preparation must not replace the original returned by Source.live",
      )
      first
    } else {
      outer.unwrap()
    }
    if declared_activation_record {
      let before = @resources.ledger_usage(ledger)
      let wire = @publication_host.prepare_client_keyed_declared_file_activation_record(
        activation,
        original_request,
        model.compiled,
        model.definition,
        model.graph,
        16777216,
      ).unwrap()
      let after = @resources.ledger_usage(ledger)
      assert_true(
        after.reserved_retention_bytes - before.reserved_retention_bytes <
        1048576L,
      )
      assert_true(
        after.reserved_execution_bytes - before.reserved_execution_bytes <
        1048576L,
      )
      assert_eq(after.attempts, before.attempts)
      assert_eq(after.transferred_bytes, before.transferred_bytes)
      guard @json.parse(wire) is Object(fields) else {
        fail("original activation record")
      }
      assert_eq(fields.length(), 14)
      assert_eq(
        fields["version"],
        Json::string("actql-declared-file-lookup-activation-original/0.1"),
      )
      assert_eq(
        fields["activation"],
        Json::string(
          @publication.publication_contract_json(activation.activation),
        ),
      )
      assert_eq(
        fields["run_definition_cid"],
        Json::string(
          @publication.publication_contract_identity(model.definition),
        ),
      )
      assert_eq(
        fields["request_scope_cid"],
        Json::string(
          @publication_host.client_request_scope_cid(original_request),
        ),
      )
      assert_false(wire.contains("actql-native-lookup-activation-original"))
    }
    if declared_dependency_closure {
      original_activation = @utf8.encode(
        @publication_host.encode_client_lookup_activation_original(
          activation,
          @publication_host.client_request_scope_cid(original_request),
          @publication.publication_contract_identity(model.definition),
          16777216,
          NativeJournal,
        ),
      )
    }
    assert_eq((activation.batch_index, activation.batch_count), (0, 1))
    assert_true(
      @publication_host.client_keyed_native_activation_matches(
        activation,
        original_request,
        model.compiled,
        model.definition,
        model.graph,
      ),
    )
    let before = @publication_host.client_keyed_lookup_usage(left)
    assert_true(
      @publication_host.prepare_client_keyed_native_activation(
        lookup, request, original_request, activation_issuer, activation_at, 0L,
        16384, 1024, 20,
      )
      is Err(_),
    )
    assert_eq(@publication_host.client_keyed_lookup_usage(left), before)
    let wire = @publication.publication_contract_json(activation.activation)
    assert_true(wire.contains("\"network_attempt\":1"))
    assert_true(wire.contains("\"previous_activation_cid\":null"))
    assert_true(wire.contains("\"previous_attempt_event_cid\":null"))
  }
  let before_lookup_io = @resources.ledger_usage(ledger)
  let (native_read, acquisition, child) = if native_keyed {
    guard managed is Some((owner, _)) else {
      fail("original managed keyed parent")
    }
    let read = begin_installed_managed_model_keyed_source_read(
      owner,
      keyed,
      request,
      declaration,
      original_keyed_child_limits(),
    ).unwrap()
    let acquisition = installed_keyed_source_read_acquisition(read).unwrap()
    assert_true(
      installed_keyed_source_read_acquisition_matches(read, acquisition),
    )
    assert_false(
      installed_keyed_source_read_acquisition_matches({ ..read, }, acquisition),
    )
    @row_source_host.check_row_keyed_acquisition_original(
      acquisition, declaration,
    ).unwrap()
    let (foreign_declaration, _) = original_keyed_declaration_environment(
      relation_versions=true,
    )
    assert_true(
      @row_source_host.check_row_keyed_acquisition_original(
        acquisition, foreign_declaration,
      )
      is Err(@row_source_host.ForeignDeclaration),
    )
    if keyed_start_observer is Some(observe) {
      observe(read)
    }
    let child = start_installed_keyed_source_read_rows(
      read,
      acquisition,
      "same-native-keyed-child",
      _ => true,
      8192L,
      4096L,
      _ => true,
    ).unwrap()
    (Some(read), acquisition, child)
  } else {
    let acquisition = @row_source_host.prepare_keyed_row_acquisition(
      @publication_host.client_keyed_acquisition_owner(keyed),
      @publication_host.client_keyed_acquisition_facts(keyed),
      request_value,
      declaration,
      original_keyed_child_limits(),
      input_available=Some(() => {
        @publication_host.client_composed_keyed_request_retained_model_parent(
          request,
          model.compiled,
          model.definition,
          model.graph,
          ledger,
        )
      }),
    ).unwrap()
    let child = @row_source_host.start_accounted_keyed_row_acquisition(
      acquisition,
      "same-keyed-child",
      _ => true,
      ledger,
      8192L,
      4096L,
      _ => true,
    ).unwrap()
    (None, acquisition, child)
  }
  let response = @utf8.encode("[" + original_keyed_child_expected_row(0) + "]")
  @publication_host.observe_client_keyed_request_attempt(
    request,
    @publication_host.client_keyed_request_wire(request, 4096, 2000, 32)
    .unwrap()
    .length()
    .to_int64(),
    0L,
  ).unwrap()
  let raw = if declared_raw_page {
    let scope = @publication_host.client_request_authority_scope_cid(
      original_request,
    )
    let facts = @publication_host.client_keyed_acquisition_source_evidence_facts(
      keyed,
    ).unwrap()
    let until = @publication.run_definition_lifetime(model.definition).unwrap().1
    let binding = "{\"content_store_id\":\"local\",\"content_store_cid\":\"sha256:" +
      "a".repeat(64) +
      "\",\"workspace_scope_cid\":\"" +
      scope +
      "\",\"storage_scope\":\"workspace\",\"retention_class\":\"local-content\",\"expires_at\":\"" +
      until +
      "\",\"availability_evidence_cid\":\"sha256:" +
      "b".repeat(64) +
      "\",\"effective_data_policy_cid\":\"" +
      facts.source_data_policy_cid +
      "\",\"data_classification\":\"" +
      facts.data_classification +
      "\",\"issuer_contract_cid\":\"sha256:" +
      "c".repeat(64) +
      "\",\"capture_authority_cid\":\"" +
      scope +
      "\"}"
    let response_retention = @publication_host.client_keyed_native_left_relation(
        lookup,
      ).unwrap().response_retention
    let raw = @publication_host.prepare_client_keyed_native_raw_response(
      model.compiled,
      model.definition,
      request,
      response_retention,
      binding,
      "sha256:" + @sha.hex(response),
      response.length(),
      activation_at,
      0L,
      {
        max_bytes: 16777216,
        max_nodes: 1024,
        max_depth: 20,
        max_text_units: 16777216,
      },
    ).unwrap()
    assert_true(physical_equal(raw.retention, response_retention))
    let before = @resources.ledger_usage(ledger)
    @publication_host.prepare_client_keyed_declared_file_raw_store(request, raw).unwrap()
    let after = @resources.ledger_usage(ledger)
    assert_true(
      after.reserved_retention_bytes > before.reserved_retention_bytes,
    )
    assert_true(
      after.reserved_retention_bytes - before.reserved_retention_bytes <
      1048576L,
    )
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.transferred_bytes, before.transferred_bytes)
    assert_true(
      @publication_host.prepare_client_keyed_declared_file_raw_store(
        request, raw,
      )
      is Err(_),
    )
    Some(raw)
  } else {
    None
  }
  @row_source_host.begin_keyed_row_run(child, reference_issuer=Some(issuer)).unwrap()
  if native_keyed {
    let before = @resources.ledger_usage(ledger)
    @row_source_host.begin_keyed_row_run_response_attempt(child, acquisition).unwrap()
    assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
    // The original latch never spends a second attempt on a repeated entrance.
    @row_source_host.begin_keyed_row_run_response_attempt(child, acquisition).unwrap()
    assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
    assert_eq(
      @resources.ledger_usage(ledger).transferred_bytes,
      before.transferred_bytes,
    )
  }
  @publication_host.observe_client_keyed_response(
    request,
    response.length().to_int64(),
    response.length().to_int64(),
    0L,
  ).unwrap()
  @row_source_host.begin_row_run_keyed_page(child, response).unwrap()
  let mut complete = false
  for _ in 0..<10000 {
    match @row_source_host.advance_row_run_keyed_page(child, 7).unwrap() {
      @row_source_host.KeyedPageContinue(..) => ()
      @row_source_host.KeyedPageComplete(rows~, ..) => {
        assert_eq(rows, 1)
        complete = true
        break
      }
    }
  }
  assert_true(complete)
  @row_source_host.finish_row_run(child).unwrap()
  let captured = @row_source_host.retain_keyed_row_run(child).unwrap()
  @publication_host.finish_client_keyed_request_io(request, 0L).unwrap()
  let after_lookup_io = @resources.ledger_usage(ledger)
  assert_eq(before_lookup_io.attempts, before_lookup.attempts)
  assert_eq(after_lookup_io.attempts, before_lookup_io.attempts + 1)
  if raw is Some(raw) {
    let original_limits = original_keyed_content_workspace().export_limits
    let limits = if installed_page_identity {
      {
        ..original_limits,
        payload_wire: { ..original_limits.payload_wire, max_nodes: 1000000, },
        logical_wire: { ..original_limits.logical_wire, max_nodes: 1000003, },
      }
    } else {
      original_limits
    }
    let page = if installed_page_identity {
      @publication_host.prepare_client_keyed_captured_page(
        request, captured, raw, activation_at, limits, 1000000, 16777216, 1024, 20,
      )
    } else {
      @publication_host.prepare_client_keyed_native_captured_page(
        request,
        captured,
        raw,
        activation_at,
        1,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        1000000,
        100000,
        16777216,
        1024,
        20,
      )
    }
    let page = match page {
      Ok(value) => value
      Err(
        @publication_host.CompletedIdentity(
          @execution.Admission(@execution.CaptureLimit),
        ),
      ) =>
        fail(
          "original installed page scan rejects its selected writer geometry as CaptureLimit",
        )
      Err(_) => fail("original installed page must prepare before assembly")
    }
    if declared_dependency_closure {
      original_page = @utf8.encode(
        @publication_host.encode_client_lookup_page_original(
          page,
          @publication_host.client_request_scope_cid(original_request),
          @publication.publication_contract_identity(model.definition),
          16777216,
          NativeJournal,
        ),
      )
    }
    let record = @publication_host.prepare_client_keyed_declared_file_page_record(
      page,
      request,
      original_request,
      model.compiled,
      model.definition,
      model.graph,
      16777216,
    ).unwrap()
    guard @json.parse(record) is Object(fields) else {
      fail("original page record")
    }
    assert_eq(fields.length(), 8)
    assert_eq(
      fields["version"],
      Json::string("actql-declared-file-lookup-page-original/0.1"),
    )
    assert_eq(fields["page_value_wire"], Json::string(page.body))
    assert_true(
      @publication_host.client_keyed_native_captured_page_matches(
        page,
        request,
        original_request,
        model.compiled,
        model.definition,
        model.graph,
      ),
    )
  }
  begin_client_original_keyed_lookup_response(keyed, lookup, request, captured).unwrap()
  for _ in 0..<10000 {
    if @publication_host.advance_client_keyed_lookup_input(lookup, 7).unwrap() {
      break
    }
  }
  body_lookup.val = Some(lookup)
  body_armed.val = keyed_body_reentry || keyed_body_stop
  let right_result = if declared_dependency_closure {
    let profile = @publication_host.client_infer_plan_native_keyed_read_profile(
      model.graph,
    ).unwrap()
    let physical = @row_source_host.row_declaration_file_read_physical_source(
      declaration, profile,
    ).unwrap()
    let physical_source = if foreign_lookup_source {
      ("sha256:" + "f".repeat(64), physical.1)
    } else {
      physical
    }
    @publication_host.finish_client_keyed_lookup_publication_input(
      lookup,
      16777216,
      1024,
      20,
      retain_body=true,
      native_completion=Some({
        recorded_at: activation_at,
        now_ms: 0L,
        physical_source: Some(physical_source),
      }),
    )
  } else if publication_early {
    @publication_host.finish_client_keyed_lookup_publication_input(
      lookup,
      16384,
      1024,
      20,
      retain_body=keyed_identity_bodies,
    )
  } else {
    @publication_host.finish_client_keyed_lookup_input(lookup)
  }
  if keyed_body_reentry {
    assert_true(body_observed.val && body_reentry_refused.val)
  }
  if keyed_body_stop {
    assert_true(body_observed.val && body_cleanup_deferred.val)
    assert_true(body_backing_preserved.val)
    assert_true(right_result is Err(_))
  }
  if foreign_lookup_source {
    assert_true(
      right_result
      is Err(@publication_host.Assembly("foreign_declared_file_source_body")),
    )
    assert_true(
      @publication_host.client_keyed_lookup_native_completion(lookup) is None,
    )
  }
  if keyed_body_stop || foreign_lookup_source {
    assert_true(
      @publication_host.client_keyed_lookup_input_identity(lookup) is None,
    )
    @row_source_host.close_accounted_row_run(child).unwrap()
    assert_true(
      @publication_host.cleanup_client_keyed_lookup_input(lookup, 10000).unwrap(),
    )
    assert_true(retire_task_scope())
    for run in runs {
      @row_source_host.close_accounted_row_run(run).unwrap()
    }
    assert_true(restorations.is_empty() && managed is None)
    assert_true(
      @publication_host.finish_client_model_read_scope(
        scope,
        model.compiled,
        model.definition,
        model.graph,
        true,
      ).unwrap(),
    )
    let retired = @resources.ledger_usage(ledger)
    assert_eq(retired.held_bytes, 0L)
    assert_eq(retired.reserved_retention_bytes, 0L)
    assert_eq(retired.reserved_execution_bytes, 0L)
    assert_eq(retired.attempts, after_lookup_io.attempts)
    return
  }
  let right = match right_result {
    Ok(value) => value
    Err(@publication_host.Assembly(reason)) =>
      fail("right completion Assembly: " + reason)
    Err(@publication_host.Identity(_)) => fail("right completion Identity")
    Err(@publication_host.Physical(_)) => fail("right completion Physical")
    Err(@publication_host.Derivation(_)) => fail("right completion Derivation")
    Err(@publication_host.CompletedIdentity(_)) =>
      fail("right completion CompletedIdentity")
    Err(@publication_host.InputCapture(_)) =>
      fail("right completion InputCapture")
    Err(@publication_host.Dependency(@publication_host.Static(issue))) =>
      fail("right completion dependency Static: " + @debug.to_string(issue))
    Err(@publication_host.Dependency(@publication_host.Dependency(issue))) =>
      fail("right completion dependency body: " + @debug.to_string(issue))
    Err(@publication_host.Dependency(@publication_host.ConstructionRefused)) =>
      fail("right completion dependency ConstructionRefused")
    Err(@publication_host.Dependency(_)) =>
      fail("right completion dependency ForeignInput")
    Err(@publication_host.LookupLimit(reason)) =>
      fail("right completion LookupLimit: " + reason)
    Err(_) => fail("right completion other typed issue")
  }
  // The completed response still belongs to this Run while the Lookup is
  // waiting. The same Sources on another Run do not authorize delivery.
  assert_true(
    @publication_host.client_composed_keyed_lookup_matches_host(lookup, host),
  )
  if declared_dependency_closure {
    assert_true(
      @publication_host.client_keyed_lookup_native_completion(lookup) is Some(_),
    )
    let limit = @publication.SourceCapture.limit()
    let writer = @encode.writer(limit, 128, 3)
    assert_true(
      @publication_host.emit_client_model_lookup_capture(
        lookup, "run/0", activation_at, writer,
      ),
    )
    let wire = @encode.finish(writer)
    if restart is Some(saved) {
      saved.push(
        (wire, original_activation, original_page, dependency_originals()),
      )
    }
    let restore = (text, binding, at, now) => {
      @publication_host.admit_client_model_lookup_capture(
        lookup, binding, text, original_request, at, now, limit, 10000, 100,
      )
    }
    let (clock, read, _, _, pages) = restore(
      wire, "run/0", activation_at, activation_at,
    ).unwrap()
    assert_eq(clock, activation_at)
    assert_true(!pages.is_empty())
    let run_cid = @publication.publication_contract_identity(model.definition)
    let same = (before, after, ordinal, run) => {
      pages[0].read_page(
        before,
        after,
        read.receipt,
        ordinal,
        run,
        @publication_host.client_request_scope_cid(original_request),
        limit,
        10000,
        100,
      )
    }
    assert_true(same(original_activation, original_page, 0, run_cid) is Some(_))
    assert_true(same(b"", original_page, 0, run_cid) is None)
    assert_true(same(original_activation, b"", 0, run_cid) is None)
    assert_true(same(original_activation, original_page, 1, run_cid) is None)
    assert_true(same(original_activation, original_page, 0, "another") is None)
    let done = @publication_host.client_keyed_lookup_native_completion(lookup).unwrap()
    let response_retention = @publication_host.client_keyed_native_left_relation(
        lookup,
      ).unwrap().response_retention
    assert_true(
      @publication.result_retention_bounds_equal(
        response_retention,
        done.retention,
      ),
    )
    assert_eq(
      @publication.publication_contract_identity(read.retention),
      @publication.publication_contract_identity(done.retention),
    )
    let available = @publication.result_retention_available_until(
      response_retention,
    ).unwrap()
    assert_eq(available, "2026-11-06T01:00:00.000Z")
    assert_eq(
      @publication.result_retention_interval_state(done.retention, available),
      Ok("available"),
    )
    let deletion = @publication.result_retention_delete_by(response_retention).unwrap()
    assert_eq(
      @publication.result_retention_interval_state(done.retention, deletion),
      Ok("delete_due"),
    )
    assert_eq(
      @publication.publication_contract_identity(read.evidence),
      @publication.publication_contract_identity(done.evidence),
    )
    assert_eq(
      @publication.publication_contract_identity(read.receipt),
      @publication.publication_contract_identity(done.receipt),
    )
    assert_true(restore(wire, "run/1", activation_at, activation_at) is None)
    assert_true(
      restore(wire, "run/0", activation_at, "9999-12-31T23:59:59.999Z") is None,
    )
    assert_true(
      restore(wire, "run/0", "2026-11-06T00:00:00.000Z", activation_at) is None,
    )
    let changed = wire.replace_all(
      old="raw_response_artifact_cid",
      new="missing_response_artifact_cid",
    )
    assert_true(
      changed != wire &&
      restore(changed, "run/0", activation_at, activation_at) is None,
    )
  }

  let original_request_metadata = if publication_identity {
    let keys = match
      @publication_host.client_keyed_lookup_request_identity(
        lookup, 16384, 1024, 20,
      ) {
      Ok(value) => value
      Err(@publication_host.Identity(issue)) =>
        fail("actual key-set contract: " + @debug.to_string(issue))
      Err(@publication_host.Assembly(reason)) =>
        fail("actual key-set assembly: " + reason)
      Err(_) => fail("actual key-set refused outside contract/assembly")
    }
    if publication_early {
      assert_true(
        physical_equal(
          keys,
          @publication_host.client_keyed_lookup_request_identity(
            lookup, 16384, 1024, 20,
          ).unwrap(),
        ),
      )
    }
    assert_true(
      @publication_host.client_keyed_lookup_request_identity_matches(
        keys, lookup,
      ),
    )
    let parts = @publication_host.client_keyed_lookup_request_identity_parts(
      keys,
    )
    assert_eq(parts.1, "{}")
    assert_eq(
      parts.2,
      "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a",
    )
    let scope_wire = @publication.publication_contract_json(parts.3)
    assert_true(
      scope_wire.contains(
        "\"request_key_set_cid\":\"" +
        @publication.publication_contract_identity(parts.0) +
        "\"",
      ),
    )
    assert_true(
      scope_wire.contains("\"request_values_cid\":\"" + parts.2 + "\""),
    )
    let wire = @publication.publication_contract_json(parts.0)
    assert_false(wire.contains("$actql_ref"))
    assert_false(wire.contains("issuer_evidence"))
    guard @json.parse(wire) is Object(fields) &&
      fields["tuples"] is Array(tuples) &&
      tuples.length() == 1 &&
      tuples[0] is Array(cells) &&
      cells.length() == 2 else {
      fail("actual Resource/version request tuple")
    }
    assert_true(
      @publication.admit_publication_effect_dependency_body(
        "request_key_set", wire, 16384, 1024, 20,
      )
      is Ok(_),
    )
    Some(keys)
  } else {
    None
  }
  if whole {
    assert_true(
      @strategy.open_source_inputs_effect_run_dag(
        checked,
        @strategy.checked_effect_computation_graph(
          @publication_host.prepared_client_effect_computation_graph(prepared),
        ),
        sources,
        ledger,
      )
      is Err(@strategy.ForeignCapture),
    )
  }
  let authority = if captured_source_metadata {
    @publication_host.client_request_authority_scope_cid(original_request)
  } else {
    "sha256:" + "2".repeat(64)
  }
  let started = "2026-11-05T00:00:00.000Z"
  let completed = "2026-11-05T00:00:01.000Z"
  let limits = original_keyed_content_workspace().export_limits
  let identities = []
  let logicals = []
  let observations = []
  for task, source in sources {
    let identity = if source_identity_bodies && whole {
      let identity = whole_identities[task]
      assert_true(
        @query.captured_source_relation_dependency_bodies(identity, source)
        is Some(_),
      )
      identity
    } else {
      @query.identify_captured_source_relation(
        source,
        1,
        limits.values,
        limits.payload_wire,
        limits.logical_wire,
        limits.schema,
        limits.max_batch_bytes,
      ).unwrap()
    }
    let (logical, observation) = if whole {
      whole_observations[task]
    } else {
      let logical = @publication_host.issue_captured_source_input_logical(
        @strategy.checked_effect_computation_graph(
          @publication_host.prepared_client_effect_computation_graph(prepared),
        ),
        source,
        identity,
        requirements[task],
        task~,
      ).unwrap()
      let facts = @planning.query_requirement_source_evidence_facts(
        requirements[task],
      ).unwrap()
      let observation = @row_source_host.issue_row_source_evidence(
        acquisitions[task],
        captures[task],
        identity,
        logical,
        authority,
        facts.source_data_policy_cid,
        completed,
      ).unwrap()
      (logical, observation)
    }
    identities.push(identity)
    logicals.push(logical)
    observations.push(observation)
  }
  let keyed_observation = @publication_host.issue_client_keyed_lookup_observation(
    lookup, authority, completed,
  ).unwrap()
  if keyed_identity_bodies {
    let bodies = @publication_host.client_keyed_lookup_observation_dependency_bodies(
      keyed_observation,
    ).unwrap()
    let row = original_keyed_child_expected_row(0)
    let expected = "{\"sort\":\"relation\",\"value\":[" + row + "]}"
    assert_eq(bodies.0, expected)
    let (_, _, logical) = @publication_host.client_keyed_lookup_observation_originals(
      keyed_observation,
    ).unwrap()
    assert_eq(logical, "sha256:" + @sha.text_hex(expected).unwrap())
    assert_eq(
      @publication_host.client_keyed_lookup_input_identity(lookup),
      Some("sha256:" + @sha.text_hex("[" + row + "]").unwrap()),
    )
    // The second original-observation projection consumes the SAME receipt;
    // it opens no new reservation, allocation, response or identity scan.
    let usage = @resources.ledger_usage(ledger)
    let again = @publication_host.issue_client_keyed_lookup_observation(
      lookup, authority, completed,
    ).unwrap()
    assert_eq(
      @publication_host.client_keyed_lookup_observation_dependency_bodies(again),
      Some(bodies),
    )
    assert_eq(@resources.ledger_usage(ledger), usage)
  }
  let source_decisions = selected.bound_source_decisions().unwrap()
  let admit_sources = (
    selected,
    selected_identities,
    selected_logicals,
    selected_evidence,
    lookup,
  ) => {
    if whole {
      @publication_host.admit_client_infer_composed_whole_sources(
        model._occurrence,
        source_decisions,
        selected,
        selected_identities,
        whole_capacities.map(capacity => capacity.original),
        selected_logicals,
        selected_evidence,
        authority,
        started,
        completed,
        keyed=lookup,
      )
    } else {
      @publication_host.admit_client_infer_composed_sources(
        model._occurrence,
        source_decisions,
        selected,
        selected_identities,
        requirements,
        selected_logicals,
        selected_evidence,
        authority,
        started,
        completed,
        keyed=lookup,
      )
    }
  }
  assert_true(
    admit_sources(sources, identities, logicals, observations, None) is Err(_),
  )
  assert_true(
    admit_sources(
      [sources[1], sources[0]],
      identities,
      logicals,
      observations,
      Some(keyed_observation),
    )
    is Err(_),
  )
  let source_closure = admit_sources(
    sources,
    identities,
    logicals,
    observations,
    Some(keyed_observation),
  ).unwrap()
  assert_true(
    @publication_host.client_infer_composed_sources_matches(
      source_closure,
      model._occurrence,
    ),
  )
  if following {
    assert_eq(graphs.length(), 2)
    let second = graphs[1].occurrence
    let receipts : Map[Int32, @publication_host.ClientInferSourceReceipt] = Map([],
    )
    for index, source in sources {
      let original : @publication_host.ClientInferSourceOriginal = if whole {
        Whole(whole_capacities[index].original)
      } else {
        Query(requirements[index])
      }
      receipts[index] = {
        source,
        identity: identities[index],
        original,
        logical: logicals[index],
        evidence: observations[index],
      }
    }
    if parallel {
      let independent = @publication_host.admit_client_infer_source_receipts(
        second, source_decisions, receipts, authority, started, completed,
      ).unwrap()
      assert_true(
        @publication_host.client_infer_composed_sources_matches(
          independent, second,
        ),
      )
      assert_eq(independent.ports, [(1, "rows")])
      guard @publication_host.client_infer_composed_source_observations(
          independent,
        )
        is [observed] else {
        fail("expected only the independent Model's original Source")
      }
      let (evidence, logical, _, _) = @publication.model_source_observation_originals(
        observed,
      )
      assert_true(physical_equal(evidence, observations[1]))
      assert_true(physical_equal(logical, logicals[1]))
      assert_true(independent.keyed is None)
      assert_true(
        @publication_host.admit_client_infer_source_receipts(
          second,
          source_decisions,
          receipts,
          authority,
          started,
          completed,
          keyed=Some(keyed_observation),
        )
        is Err(@publication_host.ForeignInput),
      )
      let from_file = @publication_host.bind_client_infer_composed_sibling(
        source_closure, second,
      ).unwrap()
      assert_true(from_file.keyed is None)
      assert_eq(from_file.ports, independent.ports)
      assert_true(
        @publication_host.client_infer_composed_sources_matches(
          from_file, second,
        ),
      )
      guard @publication_host.client_infer_composed_source_observations(
          from_file,
        )
        is [file_observation] else {
        fail("the File sibling must retain only its original Source")
      }
      let (file_evidence, file_logical, _, _) = @publication.model_source_observation_originals(
        file_observation,
      )
      assert_true(physical_equal(file_evidence, observations[1]))
      assert_true(physical_equal(file_logical, logicals[1]))
      assert_true(
        @publication_host.bind_client_infer_composed_sibling(
          from_file,
          model._occurrence,
        )
        is Err(@publication_host.UnsupportedBindings),
      )
    } else {
      let selected = @publication_host.borrow_client_infer_inherited_source_scope(
        source_closure, second, source_decisions, receipts,
      ).unwrap()
      assert_true(physical_equal(selected, source_closure))
      assert_true(
        @publication_host.client_infer_composed_sources_matches(
          selected, second,
        ),
      )
      let inherited = @publication_host.bind_client_infer_composed_sibling(
        source_closure, second,
      ).unwrap()
      assert_true(physical_equal(inherited, source_closure))
    }
    assert_true(
      @publication_host.select_client_effect_composed_model_keyed_acquisition(
        prepared,
        graphs[1],
      )
      is Ok(None),
    )
    assert_true(
      @publication_host.admit_client_infer_composed_sources(
        model._occurrence,
        source_decisions,
        [sources[0]],
        identities,
        requirements,
        logicals,
        observations,
        authority,
        started,
        completed,
        keyed=Some(keyed_observation),
      )
      is Err(_),
    )
    assert_eq(
      @publication_host.client_infer_composed_sources_matches(
        source_closure, second,
      ),
      !parallel,
    )
    assert_true(
      @publication_host.client_infer_composed_keyed_lookup(
        source_closure, second,
      )
      is None,
    )
    assert_eq(
      @publication_host.client_infer_composed_source_observations(
        source_closure,
      ).length(),
      3,
    )
    let foreign = @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      environment,
      None,
      [],
      @publication_host.client_standard_effect_computation_limits(),
    ).unwrap()
    let foreign_second = @publication_host.prepared_client_effect_infer_occurrences(
        foreign,
      ).unwrap()[1]
    assert_false(
      @publication_host.client_infer_composed_sources_matches(
        source_closure, foreign_second,
      ),
    )
  }
  let before_delivery = @resources.ledger_usage(ledger)
  let keyed_originals = @publication_host.client_keyed_lookup_observation_originals(
    keyed_observation,
  )
  assert_eq(before_delivery.attempts, after_lookup_io.attempts)
  assert_true(
    @publication_host.client_infer_composed_keyed_lookup(
      source_closure,
      model._occurrence,
    )
    is Some(original) &&
    physical_equal(original, lookup),
  )
  assert_false(
    @strategy.captured_task_has_prepared_supplied_input(
      dag,
      lookup_task,
      lookup_slot.input,
    ),
  )
  assert_true(
    @strategy.complete_captured_supplied_input(
      dag,
      lookup_index,
      @execution.restrict_supplied_relation_read(right, () => false),
    )
    is Err(@strategy.ForeignCapture),
  )
  assert_eq(@resources.ledger_usage(ledger), before_delivery)
  if supplied_source_inputs {
    assert_true(whole && !shared_source_producers)
    for slot, source in sources {
      let original = @query.captured_source_original_input_read(source).unwrap()
      assert_true(
        @publication_host.client_composed_keyed_lookup_source_supplied_read_matches(
          lookup,
          model._occurrence,
          slot,
          original,
        ),
      )
      for
        invalid in [
          @execution.restrict_supplied_relation_read(original, () => false),
          @query.captured_source_original_input_read(sources[1 - slot]).unwrap(),
          right,
        ] {
        assert_false(
          @publication_host.client_composed_keyed_lookup_source_supplied_read_matches(
            lookup,
            model._occurrence,
            slot,
            invalid,
          ),
        )
      }
    }
    assert_eq(@resources.ledger_usage(ledger), before_delivery)
  }
  // Use a different live DAG with the same plan and Ledger; merely changing
  // a Reader binding derived from our own captured response is not foreign.
  let other = open_bound().unwrap()
  let other_dag = @strategy.captured_effect_run_dag(other)
  assert_false(physical_equal(dag, other_dag))
  assert_true(physical_equal(@strategy.captured_dag_ledger(other_dag), ledger))
  assert_true(
    @publication_host.complete_client_keyed_lookup_dag_input(
      lookup, other_dag, lookup_index,
    )
    is Err(@publication_host.ForeignLeft),
  )
  assert_false(
    @strategy.captured_task_has_prepared_supplied_input(
      other_dag,
      lookup_task,
      lookup_slot.input,
    ),
  )
  if managed is Some((owner, _)) {
    assert_false(
      @publication_host.client_composed_keyed_lookup_matches_host(lookup, other),
    )
    assert_true(
      bind_installed_effect_managed_keyed_host(
        owner,
        other,
        lookup,
        model.graph,
      )
      is Err(ForeignOriginal),
    )
  }
  @strategy.stop_captured_dag(other_dag)
  assert_true(@strategy.retire_captured_task_outputs(other_dag))
  assert_eq(@resources.ledger_usage(ledger), before_delivery)
  held_lookup.val = Some(lookup)
  assert_true(receive_lookup() is Ok(InputsSupplied))
  held_lookup.val = None
  assert_true(
    @strategy.captured_task_has_prepared_supplied_input(
      dag,
      lookup_task,
      lookup_slot.input,
    ),
  )
  let supplied_lookup = @strategy.captured_supplied_task_input(
    dag,
    lookup_task,
    input_index=lookup_slot.input,
  ).unwrap()
  assert_true(
    @execution.supplied_relation_read_same_binding(supplied_lookup, right),
  )
  assert_true(
    @strategy.complete_captured_supplied_input(dag, lookup_index, right)
    is Err(@strategy.ForeignCapture),
  )
  assert_eq(@resources.ledger_usage(ledger), before_delivery)
  let (model_task, _, infer_step) = @publication_host.client_infer_occurrence_coordinates(
    model._occurrence,
  )
  guard advance_original_keyed_fixture(
      task_scope,
      task_slots,
      StartAfterInputs(lookup_plan),
      model_task,
    )
    is AwaitAuthorization(_) else {
    fail("the original Lookup result must reach the separate Model receiver")
  }
  assert_true(@strategy.captured_task_completed(dag, lookup_task))
  assert_false(@strategy.captured_task_completed(dag, model_task))
  let after_model_receiver = @resources.ledger_usage(ledger)
  if original_request_metadata is Some(before) {
    // The JOIN is complete and the original Model receiver is still waiting.
    // Its delivered Content and metadata must use the same retained response.
    assert_true(
      @publication_host.client_keyed_lookup_input_identity(lookup) is None,
    )
    assert_false(
      @publication_host.client_composed_keyed_request_retained_model_parent(
        request,
        model.compiled,
        model.definition,
        model.graph,
        ledger,
      ),
    )
    assert_true(
      @publication_host.client_composed_keyed_content_matches_model_parent(
        request,
        model.compiled,
        model.definition,
        model.graph,
        ledger,
      ),
    )
    let other = @resources.create_ledger(@resources.ledger_limits(ledger)).unwrap()
    assert_false(
      @publication_host.client_composed_keyed_content_matches_model_parent(
        request,
        model.compiled,
        model.definition,
        model.graph,
        other,
      ),
    )
    let after = @publication_host.client_keyed_lookup_request_identity(
      lookup, 16384, 1024, 20,
    ).unwrap()
    let (keys_before, static_before, cid_before, scope_before) = @publication_host.client_keyed_lookup_request_identity_parts(
      before,
    )
    let (keys_after, static_after, cid_after, scope_after) = @publication_host.client_keyed_lookup_request_identity_parts(
      after,
    )
    assert_eq(
      @publication.publication_contract_json(keys_before),
      @publication.publication_contract_json(keys_after),
    )
    assert_eq(static_before, static_after)
    assert_eq(cid_before, cid_after)
    assert_eq(
      @publication.publication_contract_json(scope_before),
      @publication.publication_contract_json(scope_after),
    )
  }
  let model_owner = @publication_host.client_infer_occurrence_preparation(
    model._occurrence,
  )
  let model_slot = @graph.graph_task_operation_receiving_slot(
    selected, model_task, model_owner, infer_step, 0,
  ).unwrap()
  let read = @strategy.captured_task_input(
    dag,
    model_task,
    10000,
    4096,
    input_index=model_slot,
    borrow_managed=task_scope.borrow_original_predecessors(dag),
  ).unwrap()
  assert_true(
    @execution.producer_read_matches_operation_input(
      read, model_owner, infer_step, 0,
    ),
  )
  let output = @execution.producer_read_original_output(read).unwrap()
  let edge = selected
    .data_iter()
    .find_first(edge => edge.consumer == model_task && edge.input == model_slot)
    .unwrap()
  assert_eq(
    @graph.graph_task_input_origin_at(selected, model_task, model_slot),
    Some(@graph.data_edge_input_origin(edge)),
  )
  assert_true(@graph.graph_data_producer_target_matches(selected, edge))
  assert_true(@strategy.captured_task_completed(dag, edge.producer))
  let producer = @graph.graph_task_interval(selected, edge.producer).unwrap()
  let (lookup_unit, _, lookup_step) = @publication_host.client_keyed_acquisition_coordinates(
    keyed,
  ).unwrap()
  assert_true(
    selected
    .checked_source_lineage(producer.unit, edge.target, 10000)
    .unwrap()
    .reaches_step(lookup_unit, lookup_step),
  )
  let model_input_sequence = sequences[model_task]
  let before_mapping = @resources.ledger_usage(ledger)
  assert_true(
    start_client_composed_infer_input(
      model._occurrence,
      model_input_sequence,
      [@local.managed_provider_supplied_relation_input(right)],
      execution,
      measurement,
      mapping,
    )
    is Err(UnsupportedProgram),
  )
  assert_eq(@resources.ledger_usage(ledger), before_mapping)
  let input = start_client_composed_infer_input(
    model._occurrence,
    model_input_sequence,
    [@local.managed_provider_relation_input(read)],
    execution,
    measurement,
    mapping,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), before_mapping)
  assert_true(
    @execution.completed_output_same_occurrence(
      client_infer_completed_input(input).unwrap(),
      output,
    ),
  )
  let mut rows = None
  for _ in 0..<10000 {
    match advance_client_infer_input(input, 7).unwrap() {
      Complete(value, ..) => {
        rows = Some(value)
        break
      }
      Continue(..) => ()
      _ => fail("the original keyed input must reach Model mapping")
    }
  }
  assert_eq(@execution.prepared_infer_rows_count(rows.unwrap()), 1)
  if direct_effect_evidence {
    let completed_input = client_infer_completed_input(input).unwrap()
    let scan = @execution.start_completed_relation_identity_scan(
      completed_input,
      20,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      10000,
      10000,
    ).unwrap()
    while !@execution.advance_completed_relation_identity_scan(scan, 7).unwrap().0 {
      ()
    }
    let receipt = @execution.finish_completed_relation_identity_scan(scan).unwrap()
    let call_scope = @publication_host.issue_client_infer_occurrence_call_scope(
      model._occurrence,
      model.graph,
      completed_input,
      receipt,
      1000000,
      100000,
      100,
      sources=Some(source_closure),
    ).unwrap()
    let artifact = @publication_host.client_infer_call_scope_artifact(
      call_scope,
    )
    guard @json.parse(@publication.run_evidence_value_json(artifact))
      is Object(fields) &&
      fields["unit_definition_cid"] is String(unit) else {
      fail("actual original Model input")
    }
    let (logical, schema) = @publication.model_input_artifact_relation_identities(
      artifact,
    ).unwrap()
    let ordinal = @publication_host.client_infer_occurrence_coordinates(
        model._occurrence,
      ).2
    // Only semantic projection is exercised here. These authored outcome CIDs
    // do NOT attest an accepted Model/provider/OutputUse or physical completion.
    let preimage = "{\"input_logical_relation_cid\":\"" +
      logical +
      "\",\"input_relation_schema_cid\":\"" +
      schema +
      "\",\"outcome_logical_relation_cid\":\"sha256:" +
      "e".repeat(64) +
      "\",\"outcome_relation_schema_cid\":\"sha256:" +
      "f".repeat(64) +
      "\",\"source_ordinal\":" +
      ordinal.to_string() +
      ",\"unit_definition_cid\":\"" +
      unit +
      "\",\"version\":\"actql-local-model-observation/0.1\"}"
    let body = @publication.admit_local_effect_dependency_body(
      "local_model_observation",
      preimage.replace(
        old=",\"source_ordinal\":",
        new=",\"self_cid\":\"sha256:" +
          @sha.text_hex(preimage).unwrap() +
          "\",\"source_ordinal\":",
      ),
      10000,
      1000,
      32,
    ).unwrap()
    let completed_lookup = @publication_host.client_keyed_lookup_native_completion(
      lookup,
    ).unwrap()
    let original = @publication_host.prepare_client_effect_model_unit_observations(
      model.compiled,
      call_scope,
      [(call_scope, body)],
      1024,
    ).unwrap()
    let group = @publication_host.issue_effect_model_unit_acquisition(
      original,
      [
        @publication_host.ClientEffectModelUnitMemberInput::{
          scope: call_scope,
          sources: Some(source_closure),
          inputs: Captured(None),
        },
      ],
      completed_lookup.retention,
      16384,
      1024,
      20,
      None,
    ).unwrap()
    let acquired = group.for_scope(call_scope).unwrap()
    let invocation = @publication_host.client_effect_model_acquired_invocation(
      acquired,
    )
    let direct = @publication_host.client_effect_model_acquired_direct_sources(
      acquired,
    )
    guard @json.parse(
        @publication_host.client_effect_local_invocation_json(invocation),
      )
      is Object(invocation_body) &&
      invocation_body["observation_cids"] is Array(observations) else {
      fail("original Model Unit invocation")
    }
    assert_true(
      observations.contains(
        Json::string(
          @publication.publication_contract_identity(completed_lookup.evidence),
        ),
      ),
    )
    assert_eq(direct.length(), 2)
    direct_effect_originals.val = direct
    for index, evidence in direct {
      if source_identity_bodies {
        let raw = @publication_host.client_effect_acquired_relation_dependency_bodies(
          evidence,
        ).unwrap()
        let source_raw = @query.captured_source_relation_dependency_bodies(
          whole_identities[index],
          sources[index],
        ).unwrap()
        assert_eq(raw, [
          ("relation_value", source_raw.0),
          ("relation_schema", source_raw.1),
        ])
      }
      assert_true(
        physical_equal(
          @publication_host.client_effect_acquired_invocation(evidence),
          invocation,
        ),
      )
      let bodies = @publication_host.client_effect_acquired_dependency_bodies(
        evidence,
      )
      assert_eq(
        bodies.iter().find_first(pair => pair.0 == "request_values").unwrap().1,
        "{}",
      )
      assert_true(bodies.iter().any(pair => pair.0 == "acquisition_relation"))
      assert_true(bodies.iter().any(pair => pair.0 == "source_evidence"))
    }
    assert_eq(
      @publication_host.client_infer_composed_source_observations(
        source_closure,
      ).length(),
      3,
    )
    // The completed Lookup retains its third Source proof. Only the
    // checked producer Result is available to the Model receiver now.
    assert_true(
      @publication_host.client_infer_composed_keyed_lookup(
        source_closure,
        model._occurrence,
      )
      is None,
    )
    let (keyed_input, keyed_source, _) = keyed_originals.unwrap()
    assert_true(
      @publication_host.client_infer_composed_source_observations(
        source_closure,
      ).any(observation => {
        let (source, input, _, _) = @publication.model_source_observation_originals(
          observation,
        )
        physical_equal(source, keyed_source) &&
        physical_equal(input, keyed_input)
      }),
    )
  }

  if following {
    let completed_input = client_infer_completed_input(input).unwrap()
    let scan = @execution.start_completed_relation_identity_scan(
      completed_input,
      20,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      10000,
      10000,
    ).unwrap()
    while !@execution.advance_completed_relation_identity_scan(scan, 7).unwrap().0 {
      ()
    }
    let receipt = @execution.finish_completed_relation_identity_scan(scan).unwrap()
    let call_scope = @publication_host.issue_client_infer_occurrence_call_scope(
      model._occurrence,
      model.graph,
      completed_input,
      receipt,
      1000000,
      100000,
      100,
      sources=Some(source_closure),
    ).unwrap()
    let snapshot = @publication_host.client_infer_call_scope_snapshot(
      call_scope,
    ).unwrap()
    let saved = @publication_host.read_client_infer_saved_call_scope(
      model.compiled,
      model.definition,
      model._occurrence,
      model.graph,
      snapshot,
      authority,
      () => true,
    ).unwrap()
    assert_eq(
      @publication_host.client_infer_saved_source_originals(
        saved,
        model.compiled,
        model.definition,
        model._occurrence,
        model.graph,
      )
      .unwrap()
      .length(),
      3,
    )
    assert_true(
      @publication_host.read_client_infer_saved_call_scope(
        model.compiled,
        model.definition,
        model._occurrence,
        model.graph,
        snapshot,
        authority,
        () => false,
      )
      is Err(_),
    )
  }

  // Mapping, evidence construction and refusal checks cannot spend another
  // Source, Task or Model attempt after the checked receiver is reached.
  assert_eq(
    @resources.ledger_usage(ledger).attempts,
    after_model_receiver.attempts,
  )
  assert_eq(
    @resources.ledger_usage(ledger).reserved_attempts,
    before_delivery.reserved_attempts,
  )
  assert_eq(@resources.quantity_usage(ledger), original_quantities)
  if managed is Some((owner, _)) {
    let original = installed.unwrap()
    assert_true(physical_equal(owner.source_free_captured.unwrap(), dag))
    assert_true(
      @strategy.captured_effect_run_matches_preparation(
        host,
        dag,
        original.configuration.graph,
      ),
    )
    if foreign_run is Some(make_foreign) {
      let foreign = make_foreign()
      let foreign_graph = @strategy.checked_effect_run_graph(
        @publication_host.prepared_client_effect_run_graph(foreign),
      )
      assert_false(
        @strategy.captured_effect_run_matches_preparation(
          host, dag, foreign_graph,
        ),
      )
      let foreign_host = @strategy.open_source_free_effect_run_dag(
        @publication_host.prepared_client_effect_run_graph(foreign),
        ledger,
      ).unwrap()
      let foreign_dag = @strategy.captured_effect_run_dag(foreign_host)
      assert_false(
        @strategy.captured_effect_run_matches_preparation(
          host,
          foreign_dag,
          original.configuration.graph,
        ),
      )
      assert_true(
        @local_driver.bind_local_effect_dispatch_plan(
          @host_driver.open_dispatch_driver(dag),
          original.configuration.dispatch,
          foreign_host,
        )
        is Err(_),
      )
      @strategy.stop_captured_dag(foreign_dag)
      assert_true(@strategy.retire_captured_task_outputs(foreign_dag))
    }
  }
  if !shared {
    assert_false(
      @publication_host.finish_client_model_read_scope(
        scope,
        model.compiled,
        model.definition,
        model.graph,
        false,
      ).unwrap(),
    )
    assert_false(
      @publication_host.client_composed_keyed_request_retained_model_parent(
        request,
        model.compiled,
        model.definition,
        model.graph,
        ledger,
      ),
    )
    assert_false(
      @publication_host.client_infer_composed_sources_matches(
        source_closure,
        model._occurrence,
      ),
    )
  }
  assert_true(cleanup_client_infer_input(input).unwrap())
  if source_identity_bodies && !borrowed_source_cleanup {
    for identity in whole_identities {
      @query.clear_captured_source_relation_dependency_bodies(identity)
    }
    for evidence in direct_effect_originals.val {
      assert_true(
        @publication_host.client_effect_acquired_relation_dependency_bodies(
          evidence,
        )
        is None,
      )
    }
    for index, source in sources {
      assert_true(
        @query.captured_source_relation_dependency_bodies(
          whole_identities[index],
          source,
        )
        is None,
      )
    }
  }
  @row_source_host.close_accounted_row_run(child).unwrap()
  if native_read is Some(read) {
    assert_true(
      @row_source_host.begin_keyed_row_run_response_attempt(child, acquisition)
      is Err(_),
    )
    retire_installed_keyed_source_read(read).unwrap()
    assert_true(
      check_installed_keyed_source_read_ledger(
        read,
        ledger,
        content_request=Some(request),
      )
      is Err(Retired),
    )
    assert_false(
      installed_keyed_source_read_acquisition_matches(read, acquisition),
    )
  }
  assert_true(
    @publication_host.cleanup_client_keyed_lookup_input(lookup, 10000).unwrap(),
  )
  if borrowed_source_cleanup {
    for index, source in sources {
      assert_true(
        @query.captured_source_relation_dependency_bodies(
          whole_identities[index],
          source,
        )
        is Some(_),
        msg="lookup cleanup must not clear a live captured Source original",
      )
    }
  }
  if shared_source_producers {
    assert_true(
      @publication_host.client_composed_keyed_lookup_sources(
        lookup,
        model._occurrence,
      )
      is None,
    )
    for slot, source in sources {
      assert_false(
        @publication_host.client_composed_keyed_lookup_source_supplied_read_matches(
          lookup,
          model._occurrence,
          slot,
          @query.captured_source_original_input_read(source).unwrap(),
        ),
      )
    }
  }
  if native_transport {
    assert_true(
      @publication_host.client_keyed_lookup_native_transport(lookup) is None,
    )
  }
  if keyed_identity_bodies {
    assert_true(
      @publication_host.client_keyed_lookup_observation_dependency_bodies(
        keyed_observation,
      )
      is None,
    )
  }
  if publication_identity {
    assert_false(
      @publication_host.client_composed_keyed_content_matches_model_parent(
        request,
        model.compiled,
        model.definition,
        model.graph,
        ledger,
      ),
    )
    assert_true(
      @publication_host.client_keyed_lookup_request_identity(
        lookup, 16384, 1024, 20,
      )
      is Err(_),
    )
  }
  assert_true(retire_task_scope())
  for run in runs {
    @row_source_host.close_accounted_row_run(run).unwrap()
  }
  for saved in restorations {
    let mut closed = false
    for _ in 0..<10000 {
      if close_accounted_client_source_capture(saved, quantum=7) {
        closed = true
        break
      }
    }
    assert_true(closed)
  }
  if managed is Some((owner, _)) {
    quiesce_installed_managed_run(owner).unwrap()
  }
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      model.compiled,
      model.definition,
      model.graph,
      true,
    ).unwrap(),
  )
  if managed is Some((owner, _)) {
    retire_installed_managed_run(owner).unwrap()
  }
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  if declared_dependency_closure {
    assert_eq(usage.reserved_execution_bytes, 0L)
  }
  assert_eq(usage.attempts, after_model_receiver.attempts)
}

///|
// The fixture lends the admitted Model dimensions up to its checked input
// boundary. Any attempt to execute the Model still fails without a send.
fn original_keyed_fixture_model_provider(
  model : ClientInstalledEffectModelDemand,
  capacity : @execution.ExecutionCapacity,
) -> @local.ManagedProvider {
  let graphs = @publication_host.client_compiled_run_infers(model.compiled)
  @local.managed_provider_with_inputs(
    sequence => {
      graphs.any(graph => {
        @publication_host.client_infer_boundary_sequence_matches(
          graph.occurrence,
          sequence,
        )
      })
    },
    _ => Some(capacity),
    (_, _, _, _, _) => Err(@connector.ComputeUnsupported),
  )
}

///|
fn original_keyed_fixture_compute_host(
  captured : @strategy.CapturedEffectRunDAG,
  sequences : Array[@execution.GeneratedSequence],
  model : ClientInstalledEffectModelDemand,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  let dag = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(dag)
  let first = @strategy.graph_captured_prefix(graph)
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: execution.rows.max_rows,
    max_value_bytes: measurement.max_bytes,
    common_fragment: None,
  }
  let input = @local.local_default_import_limits(execution, measurement)
  let output : @local.LocalExportLimits = {
    max_rows: input.max_rows,
    values: input.values,
    wire: {
      max_columns: 10,
      max_order_work: measurement.max_work,
      max_bytes: measurement.max_bytes,
      max_nodes: measurement.max_nodes,
      max_depth: measurement.max_depth,
    },
    max_batch_bytes: input.max_batch_bytes,
  }
  let model_capacity = @execution.execution_capacity(
    model.model_limits.retained_bytes,
    model.model_limits.execution_bytes,
  ).unwrap()
  let (registry, dispatch) = prepare_local_compute_dispatch(
    graph,
    sequences[first:].to_owned(),
    execution,
    measurement,
    capacity,
    10000,
    managed_providers=[
      original_keyed_fixture_model_provider(model, model_capacity),
    ],
    inputs=Some((input, Some(0L))),
    output=Some((output, Some(0L))),
  ).unwrap()
  bind_local_compute_host(
    dag,
    dispatch,
    registry,
    capacity,
    10000,
    10000,
    local_compute_rates(1L, 100, 1000000),
    Some(@strategy.SearchLimits::from_planning_work(1000000)),
    client_local_dispatch_run_issue,
    client_local_estimate_run_issue,
    captured_effect=Some(captured),
  ).unwrap()
}

///|
fn original_keyed_fixture_pending_predecessors(
  dag : @strategy.CapturedDAG,
  boundary : Int32,
) -> Array[Int32] {
  let graph = @strategy.captured_dag_graph(dag)
  let visit = [boundary]
  let seen = [boundary]
  let pending = []
  let visit_predecessor = (task : Int32) => {
    if !seen.contains(task) {
      seen.push(task)
      if !@strategy.captured_task_completed(dag, task) {
        pending.push(task)
        visit.push(task)
      }
    }
  }
  while visit.pop() is Some(receiver) {
    graph
    .data_iter()
    .each(edge => {
      if edge.consumer == receiver {
        visit_predecessor(edge.producer)
      }
    })
    graph
    .control_iter()
    .each(edge => {
      if edge.consumer == receiver {
        visit_predecessor(edge.predecessor)
      }
    })
  }
  pending
}

///|
// Stop the actual scheduler at the requested physical boundary. The test
// provides the Lookup response or inspects the Model read across that turn.
fn advance_original_keyed_fixture(
  scope : LocalValuesTaskExecutionScope[LocalValuesExecution],
  slots : Iter[Int32],
  initial : LocalValuesTaskContinuation,
  boundary : Int32,
) -> LocalValuesTaskTurn[LocalValuesExecution] raise {
  let dag = scope.run
  let graph = @strategy.captured_dag_graph(dag)
  let ledger = @strategy.captured_dag_ledger(dag)
  let before = @resources.ledger_usage(ledger)
  let pending = original_keyed_fixture_pending_predecessors(dag, boundary)
  let started = []
  let completed = []
  for step = initial {
    match
      scope.drive_until_wait(slots, 7, step, index => started.push(index), index => {
        completed.push(index)
      }) {
      Ok(AwaitAuthorization(plan) as turn) => {
        if plan.index != boundary || plan.await_inputs is Some(_) {
          assert_true(plan.prepare_authorized() is Ok(_))
        }
        if plan.index == boundary {
          assert_eq(started, completed)
          assert_eq(started.length(), pending.length())
          assert_true(pending.all(task => started.contains(task)))
          for task in started {
            let interval = @graph.graph_task_interval(graph, task).unwrap()
            assert_true(interval.first < interval.end)
            assert_true(@strategy.captured_task_completed(dag, task))
          }
          assert_eq(
            @resources.ledger_usage(ledger).attempts,
            before.attempts + started.length(),
          )
          return turn
        }
        assert_true(plan.await_inputs is None)
        continue StartAfterInputs(plan)
      }
      Ok(AwaitSchedule(index, task)) => continue ComputeTask(index, task)
      Ok(AfterTaskCommit(_)) => continue NextTask
      Err(failure) =>
        fail(
          "original keyed task boundary " +
          @debug.to_string(local_values_execution_failure_task(failure)),
        )
      _ => fail("the original keyed task must reach its checked receiver")
    }
  }
}

///|
fn original_composed_keyed_installed_plan(
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  contracts : ClientInstalledSequenceContracts,
  model : ClientInstalledEffectModelDemand,
  declaration : @row_source_host.RowDeclaration,
  whole_roots~ : Bool = false,
  effect_stage~ : Int32 = 2,
) -> ClientInstalledEffectManagedPlan {
  // This component never starts its future UPDATE or physical Model provider.
  // Its actual selected construction member fails closed if invoked.
  let extent = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(3L, 5L).unwrap(),
    7L,
    true,
  ).unwrap()
  let operation = prepare_installed_effect_operation_demand(
    prepared,
    effect_stage,
    "save",
    [extent],
    [extent],
  ).unwrap()
  let input = prepare_installed_effect_row_source_input(
    declaration,
    NoRowCapacity,
    input_limits=if whole_roots {
      Some(installed_row_input_policy(2, 4096, 10000, 32, 2))
    } else {
      None
    },
  ).unwrap()
  prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [input, input],
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    [4096L, 4096L],
    [4096L, 4096L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [operation],
    model=Some(model),
    provider_factory=capacity => {
      [original_keyed_fixture_model_provider(model, capacity)]
    },
  ).unwrap()
}

///|
fn original_composed_keyed_test_limits() -> (
  @execution.SequenceExecutionLimits,
  @execution.FixedInputGuardMeasureLimits,
  @execution.InferPreparationLimits,
) {
  let values = source_capture_values()
  (
    {
      rows: {
        max_rows: 3,
        metadata_entries: 10000,
        retained_entries: 10000,
        operation_entries: 10000,
        input_values: values,
        output_values: values,
      },
      max_work: 100000,
      max_frames: 100,
    },
    { max_work: 100000, max_bytes: 10000, max_nodes: 10000, max_depth: 100, },
    {
      max_items: 3,
      max_work: 100000,
      max_frames: 100,
      max_workspace_slots: 10000,
      values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 10000, },
      logical: {
        max_input_rows: 3L,
        max_value_bytes: 10000L,
        max_live_value_bytes: 100000L,
        max_work: 100000L,
      },
    },
  )
}

///|
async test "same-stage two Whole Inputs feed actual keyed and Model mapping on one Ledger" {
  original_composed_keyed_consumer(whole=true)
}

///|
async test "same-stage installed Model maps the actual task inputs after the deferred keyed receipt" {
  original_composed_keyed_consumer(whole=true, actual_task_inputs=true)
}

///|
#cfg(target="js")
async test "installed keyed prefix reads both direct Whole Sources from the original pending task" {
  original_composed_keyed_consumer(
    whole=true,
    actual_task_inputs=true,
    prepare_parent=Some(original_keyed_effect_request_parent),
  )
}

///|
#cfg(target="js")
async test "installed Model maps two named Source Results and a deferred keyed receipt from its actual task" {
  original_composed_keyed_consumer(
    whole=true,
    shared_source_producers=true,
    actual_task_inputs=true,
    prepare_parent=Some(original_keyed_effect_request_parent),
  )
}

///|
#cfg(target="js")
async test "restored same-stage two Whole Inputs retain actual custody through keyed and Model mapping" {
  original_composed_keyed_consumer(whole=true, restored=true)
}

///|
async test "two dependent Models retain the exact Whole keyed Source closure" {
  original_composed_keyed_consumer(whole=true, following=true)
}

///|
#cfg(target="js")
async test "restored Whole inputs preserve two dependent Model Source snapshots" {
  original_composed_keyed_consumer(whole=true, restored=true, following=true)
}

///|
async test "original composed keyed root maps its retained input originals without a duplicate producer vector" {
  original_composed_keyed_consumer(retained_input_root=true)
}

///|
async test "large keyed logical quotas preserve actual input without an all-key upfront reservation" {
  original_composed_keyed_consumer(whole=true, large_lookup_policy=true)
}

///|
async test "actual two Whole Sources retain the original keyed request identity through Model input and retire it" {
  original_composed_keyed_consumer(whole=true, publication_identity=true)
}

///|
async test "actual two Whole Sources prepare one canonical keyed publication input before original Model input" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    publication_early=true,
  )
}

///|
async test "canonical predispatch metadata funds retained Request bytes instead of the wire policy ceiling" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    pre_dispatch_plan=true,
    request_metadata_policy=16777216,
  )
}

///|
async test "actual Whole Sources retain one scanned body through same keyed Model input and retire it" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    publication_early=true,
    source_identity_bodies=true,
  )
}

///|
async test "actual keyed Source retains one receipt and raw bodies before Model Read and retires them" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    publication_early=true,
    keyed_identity_bodies=true,
  )
}

///|
async test "keyed body original Content callback cannot reenter identity or supplied read finalization" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    publication_early=true,
    keyed_identity_bodies=true,
    keyed_body_reentry=true,
  )
}

///|
async test "keyed body reentrant cleanup defers backing retirement and preserves spent attempts" {
  original_composed_keyed_consumer(
    whole=true,
    publication_identity=true,
    publication_early=true,
    keyed_identity_bodies=true,
    keyed_body_stop=true,
  )
}

///|
async test "Whole Source originals supply the Model Unit alongside its completed Keyed lookup" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    source_identity_bodies=true,
    declared_raw_page=true,
    declared_dependency_closure=true,
    direct_effect_evidence=true,
  )
}

///|
async test "original supplied Whole Source reads feed the same keyed Model without conversion" {
  original_composed_keyed_consumer(whole=true, supplied_source_inputs=true)
}

///|
async test "mixed completed Unit and inline Direct Source keep both Model compiler inputs" {
  original_composed_keyed_consumer(following=true, mixed_plan_only=true)
}

///|
fn original_composed_keyed_metadata_retention(
  extension~ : String = "2026-11-06T03:00:00.000Z",
) -> @publication.PublicationContract {
  @publication.issue_initial_result_retention(
    "sha256:" + "1".repeat(64),
    "sha256:" + "2".repeat(64),
    "2026-11-06T01:00:00.000Z",
    "2026-11-06T02:00:00.000Z",
    extension,
    "sha256:" + "3".repeat(64),
    "2026-11-06T04:00:00.000Z",
    "sha256:" + "4".repeat(64),
    16384,
    1024,
    20,
  ).unwrap()
}

///|
async test "captured Source protocol borrows the original Whole metadata once before keyed Model input" {
  original_composed_keyed_consumer(whole=true, captured_source_metadata=true)
}

///|
async test "declared-file original activation record binds the same Request and Model Plan before dispatch" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
  )
}

///|
async test "borrowed captured Source bodies survive completed lookup cleanup with their original consumer live" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    source_identity_bodies=true,
    borrowed_source_cleanup=true,
  )
}

///|
async test "borrowed captured Source bodies survive failed metadata cleanup with their original consumer live" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    source_identity_bodies=true,
    borrowed_source_cleanup=true,
    borrowed_source_failure=true,
  )
}

///|
async test "declared-file raw Store backing and original page record precede assembly without a new attempt" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    declared_raw_page=true,
  )
}

///|
async test "declared-file completed lookup retains its full original dependency closure before Model" {
  let restart = []
  for _ in 0..<2 {
    original_composed_keyed_consumer(
      restart=Some(restart),
      whole=true,
      captured_source_metadata=true,
      pre_dispatch_plan=true,
      native_transport=true,
      native_activation=true,
      declared_activation_record=true,
      source_identity_bodies=true,
      declared_raw_page=true,
      declared_dependency_closure=true,
    )
    assert_eq(restart.length(), 1)
  }
}

///|
async test "declared-file completion refuses a foreign physical SourceView and returns its original reservation" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    source_identity_bodies=true,
    declared_raw_page=true,
    declared_dependency_closure=true,
    foreign_lookup_source=true,
  )
}

///|
async test "declared-file completion returns the original reservation after stop during assembly" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    source_identity_bodies=true,
    declared_raw_page=true,
    declared_dependency_closure=true,
    keyed_body_stop=true,
  )
}

///|
async test "original captured keyed left identity selects the existing scan workspace from its exact wire limits" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    declared_activation_record=true,
    identity_wire_nodes=Some((1000000, 1000003)),
  )
}

///|
async test "installed declared-file capture closes its original batch plan before activation" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    installed_capture_plan_finish=true,
  )
}

///|
async test "installed ordinary Source-only plan finish retains its original non-native path" {
  original_composed_keyed_consumer(
    pre_dispatch_plan=true,
    installed_capture_plan_finish=true,
  )
}

///|
async test "installed captured batch metadata backs actual keys rather than a larger wire ceiling" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    installed_capture_plan_finish=true,
    request_metadata_policy=16777216,
  )
}

///|
async test "installed declared page identity retains its original selected wire geometry before assembly" {
  original_composed_keyed_consumer(
    whole=true,
    captured_source_metadata=true,
    pre_dispatch_plan=true,
    native_transport=true,
    native_activation=true,
    declared_activation_record=true,
    installed_capture_plan_finish=true,
    declared_raw_page=true,
    source_identity_bodies=true,
    installed_page_identity=true,
    declared_dependency_closure=true,
  )
}

///|
async test "installed noncanonical Source Request completes the owned keyed dependency closure before Model" {
  let restart = []
  for _ in 0..<2 {
    original_composed_keyed_consumer(
      restart=Some(restart),
      whole=true,
      captured_source_metadata=true,
      pre_dispatch_plan=true,
      native_transport=true,
      native_activation=true,
      declared_activation_record=true,
      installed_capture_plan_finish=true,
      declared_raw_page=true,
      source_identity_bodies=true,
      installed_page_identity=true,
      identity_wire_nodes=Some((1000000, 1000003)),
      declared_dependency_closure=true,
      canonical_source_request=true,
      source_metadata_wire_bytes=1000000,
    )
    assert_eq(restart.length(), 1)
  }
}

///|
async test "joined producer Result is the direct Input left of the first keyed Content JOIN" {
  original_composed_keyed_consumer(joined_input_direct=true)
}

///|
async test "first keyed JOIN borrows the same completed two-Source Result without a prefix attempt" {
  original_composed_keyed_consumer(
    joined_input_direct=true,
    joined_input_consume=true,
    whole=true,
    shared_source_producers=true,
  )
}

///|
async test "inherited Whole keyed Source observation retains original custody without granting its read" {
  original_composed_keyed_consumer(
    following=true,
    joined_input_direct=true,
    joined_input_consume=true,
    whole=true,
    shared_source_producers=true,
  )
}

///|
fn original_keyed_content_workspace() -> ClientSerializationWorkspaceLimits {
  // This three-row Content fixture supplies its own finite export bounds.
  // The independent tiny capacity fixture (schema bytes17, value bytes7) is
  // unchanged and is not a valid generation envelope for these reference rows.
  {
    generation_bytes: 4470,
    generation_nodes: 1000,
    generation_depth: 32,
    generation_frames: 100,
    identity_slots: 10000,
    reference_bytes: 16384,
    reference_nodes: 256,
    reference_depth: 32,
    contract_bytes: 100000,
    contract_nodes: 10000,
    contract_depth: 100,
    export_limits: {
      max_rows: 3,
      values: source_capture_values(),
      payload_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 20,
        max_order_work: 10000,
      },
      logical_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 20,
        max_order_work: 10000,
      },
      schema: {
        max_fields: 20,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
      },
      max_batch_bytes: 16384,
      max_result_fields: 20,
      max_result_mapping_work: 10000,
      max_result_order_work: 10000,
      max_result_workspace_entries: 1000,
    },
  }
}
