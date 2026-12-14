///|
fn pushdown_fixture(
  body : Json,
  carrier : String,
  operations : Json,
  views~ : Int32 = 1,
  unused~ : Json? = None,
) -> Result[
  @check_environment.SourceViewShapes,
  @check_environment.SourceViewShapeIssue,
] raise {
  let bodies = value_bodies(
    "{\"type\":\"object\",\"nullable\":false,\"additional_properties\":false,\"fields\":{}}",
  )
  bodies["pushdown"] = body
  let contents = reference_fixture(
    bodies~,
    complete_view=true,
    carrier~,
    view_count=views,
    policy_body=Some(policy_body_fixture("unknown")),
    path=["view", "pushdown", "operations"],
    replacement=Some(operations),
    unused_pushdown=unused,
  )
  let references = @check_environment.check_catalog_references(
    contents,
    reference_caps(),
  ).unwrap()
  let policies = @check_environment.check_source_data_policies(
    references,
    policy_limits(),
  ).unwrap()
  let values = @check_environment.check_protocol_value_contracts(
    policies,
    protocol_value_limits(),
  ).unwrap()
  @check_environment.check_source_view_shapes(values, {
    max_views: 10,
    max_work: 100000,
  })
}

///|
fn pushdown_candidate_fixture(
  operations : Json,
) -> @check_environment.SourcePushdown? raise {
  let body = Json::object({
    "version": Json::string("actql-source-view-pushdown/0.1"),
    "carrier": Json::string("relation"),
    "operations": operations,
  })
  let shapes = pushdown_fixture(body, "relation", operations).unwrap()
  let checked = @check_environment.check_pushdown_contracts(shapes, {
    max_work: 100000,
    max_contracts: 100,
    max_operations: 100,
  }).unwrap()
  let references = @check_environment.data_policy_references(
    @check_environment.value_contract_policies(
      @check_environment.source_view_shape_values(shapes),
    ),
  )
  let catalog = @check_environment.catalog_at(
    @check_environment.reference_contents(references),
    0,
  ).unwrap()
  let source = @check_environment.catalog_view_at(catalog, 0).unwrap()
  @check_environment.source_pushdown(checked, source)
}

///|
test "ordering and limit claims require their own admitted declarations" {
  let order = pushdown_candidate_fixture(@json.parse("[\"order_by\"]"))
  let limit = pushdown_candidate_fixture(@json.parse("[\"limit\"]"))
  assert_eq(
    @check_environment.assess_pushdown_candidate(order, OrderBy, ["Id"], _ => {
      Some(true)
    }),
    IncludeCandidate,
  )
  assert_eq(
    @check_environment.assess_pushdown_candidate(order, Limit, [], _ => None),
    KeepResidual(OperationUndeclared),
  )
  assert_eq(
    @check_environment.assess_pushdown_candidate(limit, Limit, [], _ => None),
    IncludeCandidate,
  )
  assert_eq(
    @check_environment.assess_pushdown_candidate(limit, OrderBy, ["Id"], _ => {
      Some(true)
    }),
    KeepResidual(OperationUndeclared),
  )
}

///|
test "a residual ordered operation stops limit assessment before another provider call" {
  let declaration = pushdown_candidate_fixture(
    @json.parse("[\"order_by\",\"limit\"]"),
  )
  let wire =
    #|[{"time_series":{"start":"2000-01-01T00:00:00.000Z","end":"2000-01-01T00:00:00.010Z","step":1},"as":"grid"},{"sort":[{"time":"desc"}]},{"take":1}]
  let input = @source.parse_json(
    wire,
    { max_input_bytes: 1024, max_nodes: 128, max_depth: 16, },
    source_path="sort-take.aql",
  ).unwrap()
  let cursor = @decode.admit(input, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 128,
    max_total_string_bytes: 1024,
  }).unwrap()
  let pipeline = match
    @pipeline.check_carriers(cursor, [], None, None, {
      max_steps: 10,
      max_work: 10000,
      max_text_bytes: 1024,
      max_nodes: 128,
      max_tokens: 128,
      max_depth: 16,
    }) {
    Ok(pipeline) => pipeline
    Err(issue) => {
      debug_inspect(issue.kind, content="checked ordered prefix")
      fail("ordered prefix fixture could not be checked")
    }
  }
  let operations : Array[@planning.PushdownRequirement] = [
    OrderKeys(@pipeline.sort_order(pipeline, 1).unwrap()),
    LimitRows(
      count=1L,
      offset=0L,
      order=@pipeline.take_order(pipeline, 2).unwrap(),
    ),
  ]
  let mut calls = 0
  let capability : @planning.SourcePushdownCapability = {
    declaration,
    assess: operation => {
      calls += 1
      match operation {
        OrderKeys(_) => Residual(SemanticMismatch)
        _ => Exact
      }
    },
  }
  assert_eq(@planning.assess_source_pushdown(Some(capability), operations[:]), [
    @check_environment.Residual(SemanticMismatch),
    @check_environment.Residual(EarlierResidual),
  ])
  assert_eq(calls, 1)
  let exact : @planning.SourcePushdownCapability = {
    ..capability,
    assess: _ => {
      calls += 1
      Exact
    },
  }
  assert_eq(@planning.assess_source_pushdown(Some(exact), operations[:]), [
    @check_environment.Exact,
    @check_environment.Exact,
  ])
  assert_eq(calls, 3)
}

///|
test "pushdown shortlisting requires the checked operation declaration" {
  let source = pushdown_candidate_fixture(@json.parse("[\"filter\"]"))
  assert_true(source is Some(_))
  assert_eq(
    @check_environment.assess_pushdown_candidate(source, Projection, [], _ => {
      None
    }),
    KeepResidual(OperationUndeclared),
  )
  assert_eq(
    @check_environment.assess_pushdown_candidate(None, Filter, ["Name"], _ => {
      None
    }),
    KeepResidual(OperationUndeclared),
  )
  assert_eq(
    @check_environment.assess_pushdown_candidate(source, Filter, ["Name"], _ => {
      None
    }),
    KeepResidual(ColumnCapabilityUnknown("Name")),
  )
}

///|
test "pushdown shortlisting checks each referenced column for the operation" {
  let source = pushdown_candidate_fixture(
    @json.parse("[\"filter\",\"projection\"]"),
  )
  let capabilities : Map[
    String,
    @check_environment.ResourceCatalogColumnCapabilities,
  ] = {
    "Both": { filterable: Some(true), sortable: Some(true), },
    "FilterOnly": { filterable: Some(true), sortable: Some(false), },
    "SortOnly": { filterable: Some(false), sortable: Some(true), },
    "Unknown": { filterable: None, sortable: None, },
  }
  let cases : Array[
    (
      @check_environment.PushdownOperation,
      Array[String],
      @check_environment.PushdownCandidateDecision,
    ),
  ] = [
    (Filter, ["Both", "FilterOnly"], IncludeCandidate),
    (
      Filter,
      ["Both", "SortOnly"],
      KeepResidual(ColumnCapabilityUnsupported("SortOnly")),
    ),
    (Filter, ["Unknown"], KeepResidual(ColumnCapabilityUnknown("Unknown"))),
    (Filter, ["Missing"], KeepResidual(ColumnCapabilityUnknown("Missing"))),
    (Projection, [], IncludeCandidate),
  ]
  for (operation, columns, expected) in cases {
    assert_eq(
      @check_environment.assess_pushdown_candidate(
        source,
        operation,
        columns[:],
        name => capabilities.get(name).bind(column => column.filterable),
      ),
      expected,
    )
  }
}

///|
test "pushdown validation covers unused contracts and charges repeated SourceViews" {
  let body = @json.parse(
    "{\"version\":\"actql-source-view-pushdown/0.1\",\"carrier\":\"relation\",\"operations\":[\"projection\",\"filter\"]}",
  )
  let operations = @json.parse("[\"filter\",\"projection\"]")
  let caps : @check_environment.PushdownLimits = {
    max_work: 100000,
    max_contracts: 100,
    max_operations: 100,
  }
  let shapes = pushdown_fixture(body, "relation", operations, views=3).unwrap()
  let checked = @check_environment.check_pushdown_contracts(shapes, caps).unwrap()
  assert_eq(@check_environment.pushdown_usage(checked).1, 1)
  assert_eq(@check_environment.pushdown_usage(checked).2, 8) // one body plus three source occurrences
  let refs = @check_environment.data_policy_references(
    @check_environment.value_contract_policies(
      @check_environment.source_view_shape_values(shapes),
    ),
  )
  let catalog = @check_environment.catalog_at(
    @check_environment.reference_contents(refs),
    0,
  ).unwrap()
  for i in 0..<3 {
    let item = @check_environment.catalog_view_at(catalog, i).unwrap()
    assert_true(
      physical_equal(
        @check_environment.source_pushdown(checked, item).unwrap().contract,
        @check_environment.pushdown_contract_at(checked, 0).unwrap(),
      ),
    )
  }
  assert_true(
    @check_environment.check_pushdown_contracts(shapes, {
      ..caps,
      max_operations: 7,
    })
    is Err({ kind: BudgetExceeded, .. }),
  )
  for
    invalid in [
      Json::null(),
      @json.parse("{\"extra\":true}"),
      @json.parse(
        "{\"version\":\"other\",\"carrier\":\"relation\",\"operations\":[]}",
      ),
    ] {
    let shapes = pushdown_fixture(
      body,
      "relation",
      operations,
      unused=Some(invalid),
    ).unwrap()
    guard @check_environment.check_pushdown_contracts(shapes, caps)
      is Err(issue) else {
      fail("unreferenced invalid contract admitted")
    }
    assert_true(issue.kind == InvalidBody || issue.kind == UnsupportedBody)
    assert_true(issue.source is Some(_))
  }
}

///|
fn assert_pushdown_case(
  body : Json,
  carrier : String,
  operations : Json,
  accepted : Bool,
) -> Unit raise {
  let shapes = match pushdown_fixture(body, carrier, operations) {
    Ok(v) => v
    Err(_) => {
      assert_false(accepted)
      return
    }
  }
  let caps : @check_environment.PushdownLimits = {
    max_work: 100000,
    max_contracts: 100,
    max_operations: 100,
  }
  let result = @check_environment.check_pushdown_contracts(shapes, caps)
  assert_eq(result is Ok(_), accepted)
  guard result is Ok(checked) else { return }
  assert_true(
    physical_equal(@check_environment.pushdown_shapes(checked), shapes),
  )
  let (work, count, ops) = @check_environment.pushdown_usage(checked)
  assert_eq(count, 1)
  let contract = @check_environment.pushdown_contract_at(checked, 0).unwrap()
  let dependencies = @check_environment.check_pushdown_body_dependencies(
    checked,
    @check_environment.pushdown_envelope(contract),
  ).unwrap()
  guard @check_environment.catalog_body_admission(dependencies)
    is PushdownBody(retained) else {
    fail("pushdown owner")
  }
  assert_true(physical_equal(retained, contract))
  let expected = match body {
    Object(fields) =>
      match fields.get("operations") {
        Some(Array(xs)) => xs
        _ => []
      }
    _ => []
  }
  assert_eq(
    @check_environment.pushdown_operation_count(contract),
    expected.length(),
  )
  for i in 0..<expected.length() {
    guard expected[i] is String(name) else { fail("string operation") }
    assert_eq(@check_environment.pushdown_operation_at(contract, i), Some(name))
  }
  let dependency_count = 1 +
    (if expected.length() > 0 { 1 } else { 0 }) +
    (if expected.contains(Json::string("filter")) { 1 } else { 0 })
  assert_eq(
    @check_environment.catalog_body_dependency_count(dependencies),
    dependency_count,
  )
  assert_eq(
    @check_environment.catalog_body_dependency_at(dependencies, 0).unwrap().role,
    GoverningGrammar,
  )
  if dependency_count > 1 {
    assert_eq(
      @check_environment.catalog_body_dependency_at(dependencies, 1).unwrap().role,
      RelationLaws,
    )
  }
  if dependency_count > 2 {
    assert_eq(
      @check_environment.catalog_body_dependency_at(dependencies, 2).unwrap().role,
      ExpressionContract,
    )
  }
  let references = @check_environment.data_policy_references(
    @check_environment.value_contract_policies(
      @check_environment.source_view_shape_values(shapes),
    ),
  )
  let item = @check_environment.catalog_view_at(
    @check_environment.catalog_at(
      @check_environment.reference_contents(references),
      0,
    ).unwrap(),
    0,
  ).unwrap()
  let selected = @check_environment.source_pushdown(checked, item).unwrap()
  assert_true(
    physical_equal(
      @check_environment.reference_member(selected.reference),
      item,
    ),
  )
  assert_true(physical_equal(selected.contract, contract))
  for invalid in [-2147483648, -1, 1, 2147483647] {
    assert_true(
      @check_environment.pushdown_contract_at(checked, invalid) is None,
    )
  }
  assert_true(@check_environment.pushdown_operation_at(contract, -1) is None)
  assert_true(
    @check_environment.pushdown_operation_at(contract, expected.length())
    is None,
  )
  let exact : @check_environment.PushdownLimits = {
    max_work: work,
    max_contracts: count,
    max_operations: ops,
  }
  assert_true(
    @check_environment.check_pushdown_contracts(shapes, exact) is Ok(_),
  )
  for
    short in [{ ..exact, max_work: work - 1, }, { ..exact, max_contracts: 0, }] {
    assert_true(
      @check_environment.check_pushdown_contracts(shapes, short)
      is Err({ kind: BudgetExceeded, .. }),
    )
  }
  if ops > 0 {
    assert_true(
      @check_environment.check_pushdown_contracts(shapes, {
        ..exact,
        max_operations: ops - 1,
      })
      is Err({ kind: BudgetExceeded, .. }),
    )
  }
  for
    invalid in [
      { ..exact, max_work: -1, },
      { ..exact, max_contracts: -1, },
      { ..exact, max_operations: -1, },
    ] {
    assert_true(
      @check_environment.check_pushdown_contracts(shapes, invalid)
      is Err({ kind: InvalidLimits, .. }),
    )
  }
  let foreign = pushdown_fixture(body, carrier, operations).unwrap()
  let other = @check_environment.check_pushdown_contracts(foreign, caps).unwrap()
  assert_true(
    @check_environment.check_pushdown_body_dependencies(
      other,
      @check_environment.pushdown_envelope(contract),
    )
    is Err(ForeignEnvironment),
  )
  assert_true(@check_environment.source_pushdown(other, item) is None)
}
