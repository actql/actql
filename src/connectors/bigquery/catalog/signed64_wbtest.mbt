///|
test "INT64 metadata uses the existing exact Common contract for both REST aliases" {
  for kind in ["INTEGER", "INT64"] {
    let original = describe([field("n", kind)])
    let column = description_column(original, 0).unwrap()
    assert_true(
      column_contract(column) is Some(contract) &&
      contract.shape is @contract.Signed64 &&
      contract.nullable,
    )
    let projection = prepare_read_projection(original, ["n"], limits()).unwrap()
    let (wire, _) = read_projection_schema(projection)
    assert_eq(wire, "{\"n\":{\"nullable\":true,\"type\":\"int64\"}}")
    assert_eq(column_type(column), kind)
  }
}

///|
test "INT64 page preserves full range and adjacent binary64 boundary integers" {
  let fields = [field("n", "INTEGER", mode=Some("REQUIRED"))]
  let projection = qprojection(fields)
  for
    (text, expected) in [
      ("-9223372036854775808", -9223372036854775808L),
      ("-9007199254740993", -9007199254740993L),
      ("-1", -1L),
      ("0", 0L),
      ("9007199254740991", 9007199254740991L),
      ("9007199254740992", 9007199254740992L),
      ("9007199254740993", 9007199254740993L),
      ("9223372036854775807", 9223372036854775807L),
    ] {
    let page = project_query_page(
      projection,
      qjob(),
      qbody([field("n", "INT64")], [qrow([Json(text)])]),
      qlimits(),
    ).unwrap()
    let checked = query_page_cell(page, 0, 0).unwrap()
    assert_true(checked.value is @admitted.Signed64(value) && value == expected)
    assert_true(
      physical_equal(
        checked.contract,
        projection.original.columns[0].contract.unwrap(),
      ),
    )
  }
}

///|
test "INT64 cells delegate canonical spelling overflow and node kind to Common" {
  let fields = [field("n", "INT64")]
  let projection = qprojection(fields)
  for
    text in [
      "9223372036854775808", "-9223372036854775809", "-0", "+1", "01", "1.0", "1e0",
      " 1", "1\n", "true", "null", "", "١",
    ] {
    assert_true(
      project_query_page(
        projection,
        qjob(),
        qbody(fields, [qrow([Json(text)])]),
        qlimits(),
      )
      is Err(QueryValueAdmission("n", _)),
    )
  }
  for cell in [Json(1.0), Json(true), Json::array([]), Json::object(Map([]))] {
    assert_true(
      project_query_page(
        projection,
        qjob(),
        qbody(fields, [qrow([cell])]),
        qlimits(),
      )
      is Err(InvalidQueryCell("n")),
    )
  }
}

///|
test "INT64 NULL remains distinct from absent cells and required fields" {
  let fields = [field("n", "INT64")]
  let page = project_query_page(
    qprojection(fields),
    qjob(),
    qbody(fields, [qrow([Json::null()])]),
    qlimits(),
  ).unwrap()
  assert_true(query_page_cell(page, 0, 0).unwrap().value is @admitted.Null)
  let required = [field("n", "INT64", mode=Some("REQUIRED"))]
  assert_true(
    project_query_page(
      qprojection(required),
      qjob(),
      qbody(required, [qrow([Json::null()])]),
      qlimits(),
    )
    is Err(InvalidQueryCell("n")),
  )
  let missing = Json::object(Map([("f", Json([Json::object(Map([]))]))]))
  assert_true(
    project_query_page(
      qprojection(fields),
      qjob(),
      qbody(fields, [missing]),
      qlimits(),
    )
    is Err(InvalidQueryCell("n")),
  )
}

///|
test "INT64 recursive records and repeated fields retain exact element contracts" {
  let fields = [
    field(
      "r",
      "RECORD",
      children=Some([
        field("n", "INTEGER", mode=Some("REQUIRED")),
        field("ns", "INT64", mode=Some("REPEATED")),
      ]),
    ),
  ]
  let repeated = Json([Json::object(Map([("v", Json("9223372036854775807"))]))])
  let record = qrow([Json("-9223372036854775808"), repeated])
  let page = project_query_page(
    qprojection(fields),
    qjob(),
    qbody(fields, [qrow([record])]),
    qlimits(),
  ).unwrap()
  guard! query_page_cell(page, 0, 0).unwrap().value is @admitted.Object(values)
  let entries = @admitted.elements(values)
  assert_eq(entries[0].0, "n")
  assert_true(entries[0].1 is @admitted.Signed64(-9223372036854775808L))
  assert_true(
    entries[1].1 is @admitted.Array(items) &&
    @admitted.element_count(items) == 1 &&
    @admitted.element_at(items, 0)
    is Some(@admitted.Signed64(9223372036854775807L)),
  )
  let invalid = Json([Json::object(Map([("v", Json::null())]))])
  assert_true(
    project_query_page(
      qprojection(fields),
      qjob(),
      qbody(fields, [qrow([qrow([Json("1"), invalid])])]),
      qlimits(),
    )
    is Err(InvalidQueryCell("ns")),
  )
}

///|
test "INT64 text and node budgets account for exact digits before admission" {
  let fields = [field("n", "INT64")]
  let projection = qprojection(fields)
  let raw = qbody(fields, [qrow([Json("-9223372036854775808")])])
  let exact = { ..qlimits(), max_value_text_bytes: 20, max_value_nodes: 1, }
  assert_true(project_query_page(projection, qjob(), raw, exact) is Ok(_))
  assert_true(
    project_query_page(projection, qjob(), raw, {
      ..exact,
      max_value_text_bytes: 19,
    })
    is Err(QueryLimit),
  )
  let two = qbody(fields, [qrow([Json("1")]), qrow([Json("2")])], total="2")
  assert_true(
    project_query_page(projection, qjob(), two, exact) is Err(QueryLimit),
  )
}

///|
test "INT64 result metadata cannot replace the original contract with number decimal or text" {
  let original = qprojection([field("n", "INT64")])
  for kind in ["FLOAT64", "NUMERIC", "STRING", "BOOL"] {
    assert_true(
      project_query_page(
        original,
        qjob(),
        qbody([field("n", kind)], [qrow([Json("1")])]),
        qlimits(),
      )
      is Err(QuerySchemaMismatch("n")),
    )
  }
}

///|
test "BigQuery typed pages bind cells to the adopted destination contract" {
  let fields = [field("n", "INT64", mode=Some("REQUIRED"))]
  let original = qprojection(fields)
  let admitted = @contract.primitive(@contract.Signed64Type, nullable=false)
  let body = qbody(fields, [qrow([Json("9223372036854775807")])])
  let page = project_query_page(original, qjob(), body, qlimits(), column_contracts=[
    admitted,
  ]).unwrap()
  let checked = query_page_cell(page, 0, 0).unwrap()
  assert_true(physical_equal(checked.contract, admitted))
  assert_true(checked.value is @admitted.Signed64(9223372036854775807L))
  assert_true(
    project_query_page(original, qjob(), body, qlimits(), column_contracts=[])
    is Err(InvalidQueryResponse),
  )
}

///|
test "ordered BigQuery page keeps the selected Job and admits only the known report fields" {
  let source_fields = [field("n", "INT64", mode=Some("REQUIRED"))]
  let original = qprojection(source_fields)
  let contracts = [
    @contract.primitive(Signed64Type, nullable=true),
    @contract.primitive(BooleanType, nullable=false),
    @contract.primitive(Signed64Type, nullable=false),
  ]
  let statement = "SELECT checked FROM the_original_read"
  let projection = prepare_bigquery_ordered_response(original, statement, [
    ("__actql_order_probe", contracts[1]),
    ("__actql_order_full", contracts[2]),
  ]).unwrap()
  let columns = [
    field("n", "INT64"),
    field("__actql_order_probe", "BOOLEAN"),
    field("__actql_order_full", "INTEGER"),
  ]
  let job = qjob()
  let rows = [qrow([Json::null(), Json("true"), Json("1")])]
  let page = project_query_page(
    projection,
    job,
    qbody(columns, rows),
    qlimits(),
    column_contracts=contracts,
  ).unwrap()
  assert_true(query_page_matches_original(page, projection, job))
  assert_eq(read_projection_statement(projection), statement)
  assert_eq(query_page_row_count(page), 1)
  assert_true(query_page_cell(page, 0, 0).unwrap().value is @admitted.Null)
  assert_true(
    query_page_cell(page, 0, 1).unwrap().value is @admitted.Boolean(true),
  )
  assert_true(
    query_page_cell(page, 0, 2).unwrap().value is @admitted.Signed64(1L),
  )
  assert_true(
    project_query_page(
      projection,
      job,
      qbody(columns, rows, job="other"),
      qlimits(),
      column_contracts=contracts,
    )
    is Err(ForeignQueryJob),
  )
  assert_true(
    project_query_page(
      projection,
      job,
      qbody(source_fields, rows),
      qlimits(),
      column_contracts=contracts,
    )
    is Err(QuerySchemaMismatch(_)),
  )
}
