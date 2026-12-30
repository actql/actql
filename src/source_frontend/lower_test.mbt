///|
fn test_context() -> @query.Context {
  let parsed = @source.parse_json(
    "{\"connector\":\"crm/main\",\"resource\":\"records\"}",
    { max_input_bytes: 1024, max_nodes: 64, max_depth: 8, },
  ).unwrap()
  let declaration = @wire.admit(parsed, {
    max_nodes: 64,
    max_depth: 8,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  {
    program_id: "frontend.route",
    stage_id: "main",
    stage_result: "rows",
    input_schemas: [],
    source_catalog: None,
    query_only_source: _ => false,
    model_tasks: None,
    calendar_profile: None,
    result_name: "answer",
    captured_stage: Some("capture"),
    parameter_declarations: None,
    inputs: [
      {
        relation: [{ value: "records", quoted: false, }],
        name: "source",
        source: @query.Captured(declaration),
        visible_fields: ["id"],
        graph_bindings: [],
      },
    ],
  }
}

///|
fn test_declarations() -> @parameters.Declarations {
  let parsed = @source.parse_json("{\"p\":{\"type\":\"number\"}}", {
    max_input_bytes: 1024,
    max_nodes: 64,
    max_depth: 8,
  }).unwrap()
  let cursor = @wire.admit(parsed, {
    max_nodes: 64,
    max_depth: 8,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  @parameters.read_declarations(Some(cursor), {
    max_parameters: 10,
    max_nodes: 64,
    max_depth: 8,
    max_text_bytes: 1024,
  }).unwrap()
}

///|
fn alias_limits() -> @syntax.LexicalLimits {
  {
    max_source_bytes: 256,
    max_tokens: 32,
    max_literal_bytes: 256,
    max_work: 512,
  }
}

///|
test "explicit format aliases retain the structured route" {
  assert_true(@source_frontend.select_format("json") is Ok(Json))
  assert_true(@source_frontend.select_format("aql-json") is Ok(Json))
  assert_true(@source_frontend.select_format("yaml") is Ok(Yaml))
  assert_true(@source_frontend.select_format("aql-yaml") is Ok(Yaml))
  assert_true(@source_frontend.select_format("auto") is Err(InvalidFormat))
}

///|
test "retired structural envelopes reject without context or a fallback" {
  for
    document in [
      "AQL '0.1'; PROGRAM 'old' { STAGE s { STEP {}; } }", "-- retired\n /* prefix */ aQl '0.1'; PROGRAM 'old' {}",
      "PROGRAM 'old' {}", "STAGE main { STEP {}; }", "STEP {\"values\":{}};", "OP values {};",
    ] {
    let formats : Array[@source_frontend.Format] = [Text, Sql]
    for format in formats {
      assert_true(
        @source_frontend.lower(document, format, None) is Err(WrongQueryForm),
      )
      assert_true(
        @source_frontend.lower(document, format, Some(test_context()))
        is Err(WrongQueryForm),
      )
    }
  }
}

///|
test "query and machine input routes retain explicit formats and declarations" {
  let context = test_context()
  let sql = @source_frontend.lower(
    "SELECT id FROM records WHERE id > 1",
    Sql,
    Some(context),
  ).unwrap()
  let pipe = @source_frontend.lower(
    "FROM records |> WHERE id > 1 |> SELECT id",
    Text,
    Some(context),
  ).unwrap()
  assert_eq(sql.document, pipe.document)
  assert_true(
    @source_frontend.lower("SELECT id FROM", Sql, Some(context))
    is Err(QuerySyntax(_)),
  )
  assert_true(
    @source_frontend.lower("SELECT id FROM records", Sql, None)
    is Err(MissingQueryContext),
  )
  assert_true(
    @source_frontend.lower("FROM records |> SELECT id", Sql, Some(context))
    is Err(WrongQueryForm),
  )
  let declared = {
    ..context,
    parameter_declarations: Some(test_declarations()),
  }
  let program = @source_frontend.lower(
    "SELECT id FROM records WHERE id = @p",
    Sql,
    Some(declared),
  ).unwrap()
  assert_true(
    program.document.contains("\"params\":{\"p\":{\"type\":\"number\"}}"),
  )
  let machine = "{\"version\":\"actql/0.1\",\"id\":\"retained\"}"
  assert_eq(
    @source_frontend.lower(machine, Json, None).unwrap().document,
    machine,
  )
  assert_true(
    @source_frontend.lower(machine, Json, None).unwrap().program is None,
  )
  let yaml = "version: actql/0.1\nid: retained\n"
  assert_eq(@source_frontend.lower(yaml, Yaml, None).unwrap().document, yaml)
  assert_true(@source_frontend.lower(yaml, Yaml, None).unwrap().program is None)
}

///|
fn lookup(cursor : @wire.Cursor, key : String) -> @wire.Cursor {
  @wire.lookup(@wire.open_object(cursor).unwrap(), key).unwrap()
}

///|
test "unresolved column projection exposes only retained authored identifier origins" {
  // Independent byte expectations preserve the original four-byte scalar and
  // CRLF. The existing lowerer owns name resolution and its typed conclusion.
  for
    (text, start, end) in [
      ("SELECT missing AS n", 7, 14),
      ("/*😀*/\r\nSELECT missing AS n", 17, 24),
    ] {
    for format in [@source_frontend.Format::Sql, @source_frontend.Format::Text] {
      let issue = match
        @source_frontend.lower(
          text,
          format,
          Some(test_context()),
          source_path="submitted.sql",
        ) {
        Err(issue) => issue
        Ok(_) => fail("the existing lowerer must reject an unknown column")
      }
      assert_true(
        issue is QueryLowering(Expression({ issue: UnknownReference, .. })),
      )
      let origin = @source_frontend.unknown_column_origin(issue).unwrap()
      assert_eq(@origin.kind(origin), @origin.Authored)
      let span = @origin.span(origin)
      assert_eq(span.source_path, "submitted.sql")
      assert_eq(span.start_byte, start)
      assert_eq(span.end_byte, end)
    }
  }
  for format in [@source_frontend.Format::Sql, @source_frontend.Format::Text] {
    let issue = match
      @source_frontend.lower(
        "SELECT missing AS n FROM protected",
        format,
        Some(test_context()),
      ) {
      Err(issue) => issue
      Ok(_) => fail("an unpublished Source must remain unresolved")
    }
    assert_true(issue is QueryLowering(UnresolvedRelation(_)))
    assert_true(@source_frontend.unknown_column_origin(issue) is None)
  }
  // The fast column-projection path retains its actual authored occurrence.
  let unaliased = match
    @source_frontend.lower("SELECT missing", Sql, Some(test_context())) {
    Err(issue) => issue
    Ok(_) => fail("the existing lowerer must reject an unknown column")
  }
  assert_true(
    unaliased is QueryLowering(Expression({ issue: UnknownReference, .. })),
  )
  let span = @origin.span(
    @source_frontend.unknown_column_origin(unaliased).unwrap(),
  )
  assert_eq(span.start_byte, 7)
  assert_eq(span.end_byte, 14)
  assert_true(
    @source_frontend.unknown_column_origin(QueryLowering(UnknownColumn)) is None,
  )
  assert_true(
    @source_frontend.unknown_column_origin(
      QueryLowering(Expression({ issue: UnknownReference, origin: None, })),
    )
    is None,
  )
  let document = @origin.document("missing", 64).unwrap()
  let generated = @origin.range(document, 0, 7, kind=Generated).unwrap()
  assert_true(
    @source_frontend.unknown_column_origin(
      QueryLowering(
        Expression({ issue: UnknownReference, origin: Some(generated), }),
      ),
    )
    is None,
  )
}

///|
test "retained query Program keeps authored unknown-Parameter spans through the existing checker" {
  // Fixed byte expectations include four-byte Unicode and an unmodified CRLF.
  // They are authored independently of lowerer output and token positions.
  for
    (text, start, end) in [
      ("SELECT @missing AS n", 7, 15),
      ("/*😀*/\r\nSELECT @missing AS n", 17, 25),
    ] {
    for format in [@source_frontend.Format::Sql, @source_frontend.Format::Text] {
      let lowered = @source_frontend.lower(
        text,
        format,
        Some(test_context()),
        source_path="submitted.sql",
      ).unwrap()
      let program = lowered.program.unwrap()
      let stage = @program.stages(program)[0]
      let steps = @wire.elements(lookup(@program.stage_body(stage), "steps")).unwrap()
      let expression = lookup(lookup(steps[1], "derive"), "aql_query_expr_0")
      let admitted = @expression.admit(expression, {
        max_nodes: 64,
        max_depth: 16,
        max_text_bytes: 1024,
        max_tokens: 64,
        tree: {
          max_nodes: 64,
          max_depth: 16,
          max_string_bytes: 1024,
          max_total_string_bytes: 1024,
        },
      }).unwrap()
      match
        @typing.check(
          admitted,
          { fields: None, left: None, right: None, parameters: None, },
          {
            max_nodes: 64,
            max_depth: 16,
            max_work: 1024,
            max_text_bytes: 1024,
          },
        ) {
        Err(issue) => {
          assert_eq(issue.kind, @typing.UnknownParameter("missing"))
          let span = @wire.cursor_span(issue.location.source)
          assert_eq(span.source_path, "submitted.sql")
          assert_eq(span.start_byte, start)
          assert_eq(span.end_byte, end)
          assert_true(issue.location.range is None)
        }
        Ok(_) => fail("the common checker must reject the undeclared Parameter")
      }
    }
  }
}

///|
test "published query names bind one environment generation" {
  let input = test_context().inputs[0]
  let parsed = @syntax.parse_relation_path("crm.`Records`", alias_limits()).unwrap()
  assert_eq(parsed.length(), 2)
  assert_eq(parsed[0].value, "crm")
  assert_eq(parsed[1].value, "Records")
  assert_true(parsed[1].quoted)
  assert_true(
    @syntax.parse_relation_path("records.extra more", alias_limits()) is Err(_),
  )
  assert_true(@syntax.parse_relation_path("records.", alias_limits()) is Err(_))
  let entry : @source_frontend.PublishedAlias = {
    name: input.relation,
    source_ref: "connector://crm/main/records#snapshot",
    environment_cid: "sha256:1111111111111111111111111111111111111111111111111111111111111111",
    input: Relation(input),
  }
  let accepted = @source_frontend.bind_query_context(
    [entry],
    entry.environment_cid,
  ).unwrap()
  assert_eq(accepted.program_id, "adhoc.query")
  assert_eq(accepted.inputs.length(), 1)
  assert_true(
    @source_frontend.bind_query_context([entry], "sha256:other")
    is Err(EnvironmentMismatch),
  )
  let conflicting = {
    ..entry,
    name: [{ value: "RECORDS", quoted: false, }],
    input: Relation({ ..input, name: "second", }),
  }
  let other_name : Array[@syntax.NamePart] = [
    { value: "other", quoted: false, },
  ]
  let other = {
    ..entry,
    name: other_name,
    input: Relation({ ..input, name: "third", relation: other_name, }),
  }
  let combined = @source_frontend.bind_query_context(
    [entry, conflicting, other],
    entry.environment_cid,
  ).unwrap()
  assert_true(
    @source_frontend.lower("SELECT id FROM other", Sql, Some(combined)) is Ok(_),
  )
  for
    (document, format) in [
      ("SELECT id FROM records", @source_frontend.Sql),
      (
        "SELECT a.id FROM other a JOIN records b ON a.id = b.id",
        @source_frontend.Sql,
      ),
      (
        "FROM other |> NEAREST records USING id K 1 AS hit",
        @source_frontend.Text,
      ),
    ] {
    assert_true(
      @source_frontend.lower(document, format, Some(combined))
      is Err(QueryLowering(@query.AmbiguousRelation)),
    )
  }
  let wrong_input = { ..entry, name: [{ value: "other", quoted: false, }], }
  assert_true(
    @source_frontend.bind_query_context([wrong_input], entry.environment_cid)
    is Err(InputNameMismatch),
  )
  let quoted = {
    ..entry,
    name: [{ value: "RECORDS", quoted: true, }],
    input: Relation({
      ..input,
      relation: [{ value: "RECORDS", quoted: true, }],
    }),
  }
  assert_true(
    @source_frontend.bind_query_context([entry, quoted], entry.environment_cid)
    is Ok(_),
  )
}

///|
test "public Graph input distinguishes missing producer from retired annotation" {
  let context = test_context()
  for
    document in [
      "FROM GRAPH g |> MATCH WALK (a)-[]->(b) |> SELECT *", "FROM GRAPH g |> MATCH WALK (a) |> SELECT a.id",
    ] {
    guard @source_frontend.lower(document, Text, Some(context))
      is Err(QueryLowering(issue)) &&
      issue is @query.UnresolvedRelation(_) else {
      fail("missing Graph producer must retain its unresolved-input witness")
    }
    assert_eq(
      @query.unresolved_relation_reference(issue),
      Some([{ value: "g", quoted: false, }]),
    )
  }
  let retired = "FROM GRAPH g LABELS {\"node\":{\"field\":\"name\"}} |> MATCH WALK (a:Person) |> SELECT a.id"
  match
    @source_frontend.lower(
      retired,
      Text,
      Some(context),
      source_path="graph.sql",
    ) {
    Err(QuerySyntax({ issue: Syntax(message), span: Some(span), })) => {
      assert_eq(message, "Graph LABELS annotation is retired")
      assert_eq(span.start_byte, 13)
      assert_eq(span.source_path, "graph.sql")
    }
    _ => fail("retired property-to-label annotation must not reach lowering")
  }
}

///|
test "query syntax admission is bounded and independent of semantic context" {
  for format in [@source_frontend.Format::Sql, @source_frontend.Format::Text] {
    assert_true(@source_frontend.parse_query("SELECT @p AS n", format) is Ok(_))
    assert_true(
      @source_frontend.parse_query("SELECT missing FROM protected", format)
      is Ok(_),
    )
    assert_true(
      @source_frontend.parse_query("SELECT FROM WHERE", format)
      is Err(QuerySyntax(_)),
    )
    let many = "SELECT " + Array::make(4200, "1").join(",")
    assert_true(
      @source_frontend.parse_query(many, format)
      is Err(QuerySyntax({ issue: Limit(_), .. })),
    )
  }
  assert_true(
    @source_frontend.parse_query("FROM records |> SELECT id", Sql)
    is Err(WrongQueryForm),
  )
  assert_true(
    @source_frontend.parse_query("FROM records |> SELECT id", Text) is Ok(_),
  )
  assert_true(@source_frontend.parse_query("{}", Json) is Err(InvalidFormat))
}

///|
test "public SQL lowers the original bare GENERATE_ARRAY value table" {
  let source = "FROM UNNEST(GENERATE_ARRAY(1, 3)) AS x"
  assert_true(
    @source_frontend.lower(
      source,
      Sql,
      Some(test_context()),
      public_primary=true,
    )
    is Ok(_),
  )
  assert_true(
    @source_frontend.parse_query(source + " |> SELECT x", Sql)
    is Err(WrongQueryForm),
  )
  assert_true(
    @source_frontend.parse_query(source + " |> SELECT x", Text) is Ok(_),
  )
  assert_true(
    @source_frontend.parse_query("FROM UNNEST(GENERATE_ARRAY(1, 3))", Sql)
    is Err(QuerySyntax(_)),
  )
}

///|
test "published receiver schemas retain generation binding and input ownership" {
  let input = test_context().inputs[0]
  let entry : @source_frontend.PublishedAlias = {
    name: input.relation,
    source_ref: "connector://crm/main/records#snapshot",
    environment_cid: "sha256:1111111111111111111111111111111111111111111111111111111111111111",
    input: Relation(input),
  }
  let schema = @schema.from_object(
    @contract.object_contract(
      [("id", @contract.string_contract(nullable=false).unwrap())],
      nullable=false,
      max_fields=1,
      max_name_bytes=2,
    ).unwrap(),
  ).unwrap()
  let context = @source_frontend.bind_query_context(
    [entry],
    entry.environment_cid,
    input_schemas=[(input.name, schema)],
  ).unwrap()
  assert_eq(context.input_schemas.length(), 1)
  for
    supplied in [
      [("other", schema)],
      [(input.name, schema), (input.name, schema)],
    ] {
    assert_true(
      @source_frontend.bind_query_context(
        [entry],
        entry.environment_cid,
        input_schemas=supplied,
      )
      is Err(InvalidInputSchema),
    )
  }
  assert_true(
    @source_frontend.bind_query_context([entry], "sha256:other", input_schemas=[
      (input.name, schema),
    ])
    is Err(EnvironmentMismatch),
  )
  let wrong = @schema.from_object(
    @contract.object_contract(
      [("payload", @contract.string_contract(nullable=false).unwrap())],
      nullable=false,
      max_fields=1,
      max_name_bytes=7,
    ).unwrap(),
  ).unwrap()
  assert_true(
    @source_frontend.bind_query_context([entry], entry.environment_cid, input_schemas=[
      (input.name, wrong),
    ])
    is Err(InvalidInputSchema),
  )
}

///|
test "public aql spelling uses the same explicit text compiler" {
  let selected = @source_frontend.select_format("aql").unwrap()
  assert_true(selected is Text)
  let text = "FROM records |> SELECT id"
  let context = Some(test_context())
  let actual = @source_frontend.lower(text, selected, context).unwrap()
  let previous = @source_frontend.lower(text, Text, context).unwrap()
  assert_eq(actual.document, previous.document)
  assert_true(@source_frontend.select_format("aql2") is Err(InvalidFormat))
  assert_true(@source_frontend.select_format("aql-text") is Ok(Text))
}
