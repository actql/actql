///|
test "Mock seed selects only the bound connection and resource" {
  let snapshot = @utf8.encode(
    (
      #|{"team-a":{"Opportunity":[{"id":7,"payload":{},"é":null}],"Account":[{"id":8}]},"team-b":{"Opportunity":[{"id":9}]}}
    ),
  )
  let limits : RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_rows: 1,
  }
  let selected = project_mock_seed_rows(
    snapshot, "team-a", "Opportunity", limits,
  ).unwrap()
  assert_false(row_source_typed_json_page_has_next_cursor(selected))
  let read = physical_row_json_read()
  assert_eq(accept_row_source_projected_page(read, selected).unwrap(), 1)
  let captured = @execution.finish_admitted_input(read.input).unwrap()
  guard @execution.captured_presence_cell(captured, 0, 0)
    is Ok(@execution.Present(@admitted.Number(id))) else {
    abort("original row id")
  }
  assert_eq(id, 7.0)
  assert_true(
    project_mock_seed_rows(snapshot, "missing", "Opportunity", limits)
    is Err(InvalidItems),
  )
  assert_true(
    project_mock_seed_rows(snapshot, "team-b", "Account", limits)
    is Err(InvalidItems),
  )
}

///|
test "Mock seed preserves bounded page and declared row refusals" {
  let limits : RowPageLimits = {
    max_bytes: 4096,
    max_nodes: 256,
    max_depth: 16,
    max_rows: 1,
  }
  assert_true(
    project_mock_seed_rows(
      b"{\"crm\":{\"Account\":[{},{}]}}", "crm", "Account", limits,
    )
    is Err(InvalidItems),
  )
  assert_true(
    project_mock_seed_rows(
      b"{\"crm\":{},\"crm\":{\"Account\":[]}}", "crm", "Account", limits,
    )
    is Err(InvalidPage),
  )
  let wrong_type = @utf8.encode(
    (
      #|{"crm":{"Account":[{"id":"7","payload":{},"é":null}]}}
    ),
  )
  let selected = project_mock_seed_rows(wrong_type, "crm", "Account", limits).unwrap()
  let read = physical_row_json_read()
  assert_true(accept_row_source_projected_page(read, selected) is Err(_))
  assert_false(read.open)
}
