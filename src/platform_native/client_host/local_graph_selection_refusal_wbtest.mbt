///|
test "Graph row selector failures retain typed invalid input diagnostics" {
  let wire = runtime_operator_fixture(
    @host.client_local_product_assets().environment.replace(
      old="\"capacity\":{",
      new="\"capacity\":{\"max_graph_construction_edges\":1000,\"max_graph_construction_input_rows\":1000,\"max_graph_construction_nodes\":1000,",
    ),
  )
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("expected the Graph Check Environment evidence")
  }
  let environment = @host.admit_local_relation_check_environment(
    wire,
    evidence,
    graph=true,
  ).unwrap()
  let program =
    #|{"version":"actql/0.1","id":"graph-selector-refusal","stages":[{"id":"source","inputs":{},"steps":[
    #|{"values":{"schema":{"key":{"type":"number","nullable":false},"p":{"type":"number","nullable":false}},"rows":[{"key":1,"p":7}]},"as":"seeds"},
    #|{"graph":{"version":"actql-graph-constructor/0.1","nodes":[{"name":"N","from":"seeds","key":["key"],"labels":[{"name":"Person","properties":{"mode":"columns","columns":[{"from":"p","to":"PROPERTY"}]}}]}],"edges":[]},"as":"g"},
    #|{"from":"g","node_rows":SELECTOR,"as":"rows"}],"results":{"out":{"from":"rows","fields":["id"]}}}],
    #|"results":{"answer":{"from":{"stage":"source","result":"out"}}}}
  let cases : Array[(String, String, @pipeline_typing.IssueKind)] = [
    (
      "{\"definition\":\"Unknown\"}",
      "p",
      Projection(UnknownDefinition("Unknown")),
    ),
    ("{\"label\":\"Unknown\"}", "p", Projection(UnknownLabel("Unknown"))),
    ("{\"definition\":\"E\"}", "p", Projection(UnknownDefinition("E"))),
    (
      "{\"definition\":\"N\",\"label\":\"Person\"}",
      "p",
      Projection(InvalidBody),
    ),
    ("{\"label\":\"Person\",\"extra\":true}", "p", Projection(InvalidBody)),
    ("{}", "p", Projection(InvalidBody)),
    ("{\"label\":7}", "p", Projection(InvalidBody)),
    (
      "{\"definition\":\"N\"}",
      "id",
      Projection(OutputCollision(Unqualified("id"))),
    ),
    (
      "{\"definition\":\"N\"}",
      "key",
      Projection(OutputCollision(Unqualified("key"))),
    ),
  ]
  let limits = @host.client_standard_program_preparation_limits().checking
  for (selector, property, expected) in cases {
    let authored = program
      .replace(old="SELECTOR", new=selector)
      .replace(old="PROPERTY", new=property)
    guard @checked.check_document(
        authored,
        environment,
        None,
        limits,
        format=Json,
      )
      is Rejected(diagnostic) else {
      fail("expected a rejected Graph projection for " + selector)
    }
    guard @checked.diagnostic_cause(diagnostic)
      is Source(SourceView(Program(Program(Pipeline(_, { kind, .. }))))) else {
      fail("expected an exact Pipeline diagnostic for " + selector)
    }
    assert_eq(kind, expected)
    assert_true(@checked.diagnostic_category(diagnostic) is InvalidInput)
  }
}

///|
test "File declaration preserves the original Graph profile selection" {
  let wire = runtime_operator_fixture(
    @host.client_local_product_assets().environment.replace(
      old="\"capacity\":{",
      new="\"capacity\":{\"max_graph_construction_edges\":1000,\"max_graph_construction_input_rows\":1000,\"max_graph_construction_nodes\":1000,",
    ),
  )
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("expected the Graph Check Environment evidence")
  }
  let entry =
    #|{"data":[{"items_path":["files/people/fixture","records","rows"],"key_path":["files/people/fixture","records","key"],"primary_identity":"key","resource":"records"}],"query_aliases":[{"name":"records","resource":"records"}],"views":[{"data_classification":"internal","facts":{"relation_keys":{"candidate_keys":[["key"]]}},"resource":"records","resource_kind":"record","schema":{"key":{"nullable":false,"type":"string"}}}]}
  let connection = "files/people/fixture"
  let catalog = "{\"connections\":{\"" + connection + "\":" + entry + "}}"
  let source = prepare_local_project_file_declaration(
    connection, connection, catalog, entry, "/project/rows.json",
  ).unwrap()
  for graph in [false, true] {
    let original = @host.admit_local_relation_check_environment(
      wire,
      evidence,
      graph~,
      tea=true,
    ).unwrap()
    let selected = native_local_file_check_environment(original, [source], None).unwrap()
    let profile = @checked.checking_environment_profile_selection(selected)
    let previous = @checked.checking_environment_profile_selection(original)
    assert_eq(profile.operations, previous.operations)
    assert_eq(profile.expressions, previous.expressions)
    assert_eq(profile.graph, graph)
    let (published, _) = native_local_request_source_publication(
      selected,
      Some(native_local_project_file_sources([source], None)),
    ).unwrap()
    let (lowered, source_catalog) = @source_publication.lower_prepared_published_query(
      published,
      selected,
      "WITH n AS (SELECT key FROM records), g AS (GRAPH (NODE TABLES (n AS N KEY (key) LABEL Person NO PROPERTIES))) FROM GRAPH g |> MATCH (a:Person) |> SELECT 1 AS found |> RESULT people",
      @frontend.Sql,
      None,
      public_primary=true,
    ).unwrap()
    let checked = @host.prepare_parsed_effect_free_client_program(
      lowered.program.unwrap(),
      selected,
      None,
      @host.client_standard_program_preparation_limits(),
      source_catalog=Some(source_catalog),
    )
    assert_eq(checked is Ok(_), graph)
  }
}
