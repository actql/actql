///|
test "sealed mixed columns compose selections without row materialization" {
  let owner = row_owner("")
  let source : CompletedTable = ColumnTable({
    owner,
    id: "source",
    names: ["a", "b"],
    columns: [[Number(1), Number(2), Number(3)], [Text("x"), Null, Text("z")]],
    count: 3,
    selection: None,
  })
  let first = completed_selection(
    source,
    "first",
    [2, 0],
    { remaining: 2, max_frames: 0, },
    row_workspace(2),
  ).unwrap()
  let second = completed_selection(
    first,
    "second",
    [1],
    { remaining: 1, max_frames: 0, },
    row_workspace(1),
  ).unwrap()
  guard second is ColumnTable(table) else { fail("column table") }
  assert_eq(table.count, 1)
  assert_eq(table.selection, Some([0]))
  assert_true(IndexedRows::read_cell(second, 0, 0) is Number(1))
  assert_true(IndexedRows::read_cell(second, 0, 1) is Text("x"))
}

///|
test "mixed column storage reserves every retained buffer and selection" {
  let owner = row_owner("")
  let table : CompletedTable = ColumnTable({
    owner,
    id: "selected",
    names: ["a", "b"],
    columns: [[Number(1), Number(2), Number(3)], [Text("x"), Null, Text("z")]],
    count: 1,
    selection: Some([2]),
  })
  let exact_work = { remaining: 2, max_frames: 0, }
  let exact_slots = row_workspace(9)
  assert_true(reserve_completed_storage(table, exact_slots, exact_work))
  assert_eq(exact_work.remaining, 0)
  assert_eq(exact_slots.live, 9)
  assert_false(
    reserve_completed_storage(table, row_workspace(8), {
      remaining: 2,
      max_frames: 0,
    }),
  )
}

///|
fn completed_column_projection(
  schema : @schema.Schema,
  select : String,
) -> @lower.PreparedProjection {
  let checked = @relation.check(Select, input_cursor(select), schema, None, {
    max_work: 10000,
    max_nodes: 1000,
    max_text_bytes: 1000,
    max_tokens: 1000,
    max_depth: 10,
  }).unwrap()
  @lower.prepare_projection(checked).unwrap()
}

///|
test "mixed column projection agrees with admitted rows including empty output" {
  let owner = capture_fixture()
  let limits = run_limits().output_values
  for count in [2, 0] {
    let buffer = prepare_admitted_output(owner, Step(1), count, limits).unwrap()
    for row in 0..<count {
      append_admitted_output(buffer, output_fixture_row(owner, row)).unwrap()
    }
    let material = finish_admitted_output(buffer).unwrap()
    let names = Array::makei(@schema.field_count(material.schema), i => {
      @schema.reference_name(@schema.field_at(material.schema, i).unwrap().name)
    })
    assert_eq(names, ["n", "s"])
    let indices = if count == 0 { [] } else { [1, 0] }
    let columns : CompletedTable = ColumnTable({
      owner,
      id: "source",
      names,
      columns: Array::makei(names.length(), col => {
        material.rows.map(row => capture(row[col]))
      }),
      count,
      selection: Some(indices),
    })
    let admitted : CompletedTable = AdmittedTable({
      owner,
      id: "source",
      names,
      rows: indices.map(i => material.rows[i]),
      projection_measure: None,
    })
    let projection = completed_column_projection(
      material.schema,
      "[{\"label\":\"s\"},{\"value\":\"n\"}]",
    )
    let project = fn(input, workspace) {
      evaluate_completed_body(
        Projection(projection),
        input,
        "projected",
        count,
        { remaining: 10000, max_frames: 100, },
        value_budget(limits).unwrap(),
        workspace,
        None,
      )
    }
    let expected = project(admitted, row_workspace(10000)).unwrap()
    guard expected is AdmittedTable(table) else {
      fail("expected admitted rows")
    }
    assert_eq(table.names, ["label", "value"])
    let workspace = row_workspace(10000)
    let result = match project(columns, workspace) {
      Ok(table) => table
      Err(InvalidRows) =>
        fail("mixed ColumnTable projection returned InvalidRows")
      Err(_) => fail("mixed ColumnTable projection failed")
    }
    guard result is RowTable(table) else {
      fail("expected generic output rows")
    }
    assert_eq(table.names, ["label", "value"])
    assert_eq(table.rows.length(), count)
    let schema = @lower.projection_output_schema(projection)
    for (target, source) in [("label", "s"), ("value", "n")] {
      assert_true(
        @contract.type_equal(
          @schema.lookup_reference(schema, target).unwrap().contract,
          @schema.lookup_reference(material.schema, source).unwrap().contract,
          100,
        ),
      )
    }
    for row in 0..<count {
      for col in 0..<names.length() {
        assert_true(
          append_value_equal(
            IndexedRows::read_cell(result, row, col),
            IndexedRows::read_cell(expected, row, col),
          ),
        )
      }
    }
    if count > 0 {
      assert_true(table.rows[0][0] is Text("😀"))
      assert_true(table.rows[0][1] is Number(2))
      assert_true(table.rows[1][0] is Text("é"))
      assert_true(table.rows[1][1] is Number(1))
    }
    assert_true(project(columns, row_workspace(workspace.peak)) is Ok(_))
    assert_true(
      project(columns, row_workspace(workspace.peak - 1)) is Err(RowLimit),
    )
  }
}

///|
test "numeric ColumnTable projection preserves a present NULL within its workspace" {
  let owner = row_owner("")
  let number = @contract.primitive(NumberType, nullable=true)
  let schema = @schema.from_fields(
    [(@schema.Unqualified("n"), number)],
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let input : CompletedTable = ColumnTable({
    owner,
    id: "source",
    names: ["n"],
    columns: [[Number(7), Null]],
    count: 2,
    selection: None,
  })
  let projection = completed_column_projection(schema, "[{\"value\":\"n\"}]")
  let project = fn(workspace) {
    evaluate_completed_body(
      Projection(projection),
      input,
      "projected",
      2,
      { remaining: 10000, max_frames: 100, },
      value_budget(run_limits().output_values).unwrap(),
      workspace,
      None,
    )
  }
  let workspace = row_workspace(10000)
  let result = project(workspace).unwrap()
  assert_eq(IndexedRows::row_count(result), 2)
  assert_true(IndexedRows::read_cell(result, 0, 0) is Number(7))
  assert_true(IndexedRows::read_cell(result, 1, 0) is Null)
  // The numeric sink accepted this workspace before ColumnTable was routed
  // through the generic evaluator.
  assert_true(project(row_workspace(18)) is Ok(_))
  assert_true(project(row_workspace(workspace.peak)) is Ok(_))
  assert_true(project(row_workspace(workspace.peak - 1)) is Err(RowLimit))
}
