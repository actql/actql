///|
// Shared authored Program bytes, not a second lowering or generated oracle.
extern "js" fn native_file_task_boundary_document() -> String =
  #|() => process.getBuiltinModule('node:fs').readFileSync(process.cwd() + '/scripts/fixtures/native-file-task-boundary.json', 'utf8')

///|
// Real checked task coordinates for the exact normal CLI Program. The common
// declaration uses the template's three fields; this is not Native File I/O,
// the complete installed catalogue/keys, a Run, or physical cleanup evidence.
test "normal File boundary fixture retains thirty checked Task intervals" {
  let declaration_result = @row_source_host.generate_row_declaration(
    "snowflake",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "usage_30d",
        resource_kind: "table",
        fields: [
          { name: "account_id", value_type: "string", nullable: false, },
          { name: "active_users", value_type: "number", nullable: false, },
          { name: "trend", value_type: "string", nullable: false, },
        ],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 3,
    },
  )
  let declaration = match declaration_result {
    Ok(value) => value
    Err(issue) => fail(@debug.to_string(issue))
  }
  let environment = pure_provider_environment(declaration)
  let view = declaration.views[0]
  assert_eq(view.source_ref, "connector://snowflake/usage_30d#records")
  let publication_wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[{\"name\":\"snowflake.usage_30d\",\"sourceRef\":\"" +
    view.source_ref +
    "\",\"sourceViewContractCid\":\"" +
    view.view_cid +
    "\",\"schemaContractCid\":\"" +
    view.carrier_schema_cid +
    "\"}]}"
  let publication = @source_publication.prepare_published_query_environment(
    environment, publication_wire,
  ).unwrap()
  let document = native_file_task_boundary_document()
  let (owner, input) = native_driver_parent(document)
  prepare_request_native_document_check(
    owner,
    input,
    document,
    @frontend.Json,
    None,
    None,
    environment,
    publication,
  )
  let report = project_request_completed_check_outcome(
      owner,
      input,
      publication_wire,
      "ctx:" + "a".repeat(64),
      "program",
      "rev:" + "b".repeat(64),
      document.length(),
      Some("rev:" + "b".repeat(64)),
      0,
      None,
      0,
      "corr:" + "c".repeat(32),
      None,
      original_document=Some(document),
      installed_keyed_sources=_ => true,
    )
    .unwrap()
    .unwrap()
  assert_true(report.contains("\"verdict\":\"verified\""), msg=report)
  assert_true(
    report.contains("\"runnable\":{\"reasons\":[],\"verdict\":\"yes\"}"),
    msg=report,
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  let preparation = @publication_host.prepare_effect_free_client_program(
    native_file_task_boundary_document(),
    Json,
    pure_provider_environment(declaration),
    None,
    @publication_host.client_standard_program_preparation_limits(),
  )
  let prepared = match preparation {
    Ok(value) => value
    Err(Syntax(issue)) => fail("Syntax " + @debug.to_string(issue))
    Err(Check(issue)) =>
      fail("Check " + @debug.to_string(@checked.diagnostic_category(issue)))
    Err(Graph(issue)) => fail("Graph " + @debug.to_string(issue))
    Err(_) => fail("Other preparation refusal")
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(prepared),
    1,
  )
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  assert_eq(@strategy.graph_task_count(graph), 30)
  assert_eq(@strategy.graph_result_count(graph), 1)
  assert_eq(@strategy.graph_result_task(graph, 0), Some(29))
  assert_false(@strategy.graph_program_has_effects(graph))
  assert_true(
    @publication_host.prepared_client_composed_infer_occurrences(prepared)
    .unwrap()
    .is_empty(),
  )
  assert_true(
    @publication_host.prepared_client_serialization_occurrences(prepared).is_empty(),
  )
  let coordinates = []
  for task in 0..<30 {
    let unit = task
    let expected_end = if unit == 0 { 1 } else if unit == 1 { 4 } else { 2 }
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    assert_eq(
      (interval.unit, interval.first, interval.end),
      (unit, 0, expected_end),
    )
    assert_eq(@strategy.graph_task_original_index(graph, task), Some(task))
    assert_eq(@strategy.graph_task_unit_index(graph, task), Some(unit))
    assert_true(@strategy.graph_task_owner(graph, task) is Some(_))
    coordinates.push((task, unit, interval.first, interval.end))
  }
  // Retain actual original Task/Unit/half-open interval coordinates in
  // component output; do not infer task count from source spelling or rows.
  println("Native File checked coordinates: " + @debug.to_string(coordinates))
}

///|
test "a late direct Source differs from the same acquisition staged before the JOIN" {
  let declaration = @row_source_host.generate_row_declaration(
    "fixture",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "usage",
        resource_kind: "table",
        fields: [{ name: "id", value_type: "string", nullable: false, }],
      },
      {
        resource: "accounts",
        resource_kind: "table",
        fields: [{ name: "id", value_type: "string", nullable: false, }],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 2,
      max_fields: 2,
    },
  ).unwrap()
  let environment = pure_provider_environment(declaration)
  let aliases : Array[Json] = declaration.views.map(view => {
    "name": "fixture." + view.resource,
    "sourceRef": view.source_ref,
    "sourceViewContractCid": view.view_cid,
    "schemaContractCid": view.carrier_schema_cid,
  })
  let visibility = (
    {
      "environmentCid": @checked.checking_environment_cid(environment),
      "aliases": aliases,
    } : Json).stringify()
  let publication = @source_publication.prepare_published_query_environment(
    environment, visibility,
  ).unwrap()
  let staged_acquisition =
    #|{"id":"file","inputs":{"a":{"connector":"fixture","resource":"accounts","view":"records"}},"steps":[{"from":"a","select":["id"],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}},
  let direct_account =
    #|{"connector":"fixture","resource":"accounts","view":"records"}
  let imported_account =
    #|{"result":{"stage":"file","result":"rows"}}
  for direct in [true, false] {
    let acquisition = if direct { "" } else { staged_acquisition }
    let account = if direct { direct_account } else { imported_account }
    let beginning =
      #|{"version":"actql/0.1","id":"late-direct-source","params":{"excluded":{"type":"string","default":"hidden"}},"stages":[{"id":"read","inputs":{"r":{"connector":"fixture","resource":"usage","view":"records"}},"steps":[{"from":"r","filter":"id = $excluded","as":"visible"},{"select":["id"],"as":"out"}],"results":{"rows":{"from":"out","fields":["id"]}}},
    let report_start =
      #|{"id":"report","inputs":{"usage":{"result":{"stage":"read","result":"rows"}},"account":
    let report_end =
      #|},"steps":[{"from":"usage","join":{"with":"account","kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id"]}}}],"results":{"records":{"from":{"stage":"report","result":"rows"}}}}
    let document = beginning + acquisition + report_start + account + report_end
    let (owner, input) = native_driver_parent(document)
    prepare_request_native_document_check(
      owner,
      input,
      document,
      @frontend.Json,
      None,
      None,
      environment,
      publication,
    )
    let report = project_request_completed_check_outcome(
        owner,
        input,
        visibility,
        "ctx:" + "a".repeat(64),
        "program",
        "rev:" + "b".repeat(64),
        document.length(),
        None,
        0,
        None,
        0,
        "corr:" + "c".repeat(32),
        None,
        original_document=Some(document),
        installed_keyed_sources=_ => true,
      )
      .unwrap()
      .unwrap()
    guard @json.parse(report) is Object(reply) &&
      reply.get("report") is Some(Object(report)) else {
      fail(report)
    }
    assert_eq(report["verdict"], "verified")
    assert_eq(report["requirements"], ([] : Json))
    let expected : Json = if direct {
      { "reasons": [{ "code": "implementation_limit" }], "verdict": "no" }
    } else {
      { "reasons": [], "verdict": "yes" }
    }
    assert_eq(report["runnable"], expected)
    abort_request_preparation_after_cleanup(owner).unwrap()
    if direct {
      let (template_owner, template_input) = native_driver_parent(document)
      let template = project_local_template_check(
        template_owner,
        template_input,
        document,
        @frontend.Json,
        None,
        environment,
        {
          publication_wire: visibility,
          reference: "ctx:" + "a".repeat(64),
          revision: "rev:" + "b".repeat(64),
          declarations_revision: None,
          parameters_revision: None,
          correlation: "corr:" + "c".repeat(32),
          source_namespace: None,
          selector_namespace: None,
          registered_mappings: @local_preparation.RegisteredEffectCheckMappings::empty(),
        },
      ).unwrap()
      guard @json.parse(template) is Object(reply) &&
        reply.get("report") is Some(Object(report)) else {
        fail(template)
      }
      assert_eq(report["verdict"], "undetermined")
      assert_eq(report["requirements"], ([] : Json))
      assert_eq(report["runnable"], expected)
      assert_true(
        template_owner.submitted_intent is None &&
        template_owner.compiled_program is None &&
        !template_owner.program_body_attempted,
      )
      abort_request_preparation_after_cleanup(template_owner).unwrap()
      assert_eq(
        @resources.ledger_usage(template_owner.ledger).live_reservations,
        0,
      )
    }
    let prepared = match
      @publication_host.prepare_effect_free_client_program(
        document,
        Json,
        environment,
        None,
        @publication_host.client_standard_program_preparation_limits(),
      ) {
      Ok(value) => value
      Err(Syntax(issue)) => fail("Syntax " + @debug.to_string(issue))
      Err(Check(issue)) =>
        fail("Check " + @debug.to_string(@checked.diagnostic_category(issue)))
      Err(Graph(issue)) => fail("Graph " + @debug.to_string(issue))
      Err(_) => fail("Other preparation refusal")
    }
    let graph = @publication_host.prepared_client_graph(prepared)
    assert_eq(
      @strategy.graph_captured_prefix(graph),
      if direct {
        1
      } else {
        2
      },
    )
    assert_eq(@strategy.graph_ordered_inputs_complete(graph), !direct)
  }
}
