///|
fn read_salesforce_declared_test_page(
  plan : ReadProjection,
  reply : String,
) -> Result[@list.Page, @list.ListIssue] {
  let list = salesforce_declared_query_page(plan, "v62.0").unwrap()
  @list.read_response(list, (), @utf8.encode(reply), {
    max_bytes: 4096,
    max_nodes: 128,
    max_depth: 8,
    max_rows: 4,
    max_cursor_bytes: 128,
    max_value_nodes: 128,
    max_value_text_bytes: 4096,
  })
}

///|
test "the declared query page retains raw Id keys and its cursor without publishing Id" {
  let plan = query_test_typed_plan(["Name", "Active__c", "Id"]).unwrap()
  assert_eq(
    query_read_initial_path(plan, "v62.0"),
    Ok(
      "/services/data/v62.0/query?q=SELECT%20Name%2CActive__c%2CId%20FROM%20Account",
    ),
  )
  let body =
    #|{"totalSize":3,"done":false,"nextRecordsUrl":"/services/data/v62.0/query/01gABC-2000","records":[{"Id":"a00000000000001","Active__c":true},{"Id":"a00000000000002","Name":null,"Active__c":false}]}
  let declared = read_salesforce_declared_test_page(plan, body).unwrap()
  assert_eq(@list.page_keys(declared).to_owned(), [
    "a00000000000001", "a00000000000002",
  ])
  assert_eq(
    declared.next_cursor,
    Some("/services/data/v62.0/query/01gABC-2000"),
  )
  assert_eq(
    @list.rows_wire(declared, ["Name", "Active__c"], 4096, 128, 8),
    Ok(
      "[{\"Name\":null,\"Active__c\":true},{\"Name\":null,\"Active__c\":false}]",
    ),
  )
}

///|
test "a declared query needs an admitted Id column and an Id on every row" {
  for describe_id in [true, false] {
    let plan = query_test_typed_plan(["Name"], describe_id~).unwrap()
    assert_eq(
      query_read_initial_path(plan, "v62.0"),
      Ok("/services/data/v62.0/query?q=SELECT%20Name%20FROM%20Account"),
    )
    assert_true(salesforce_declared_query_page(plan, "v62.0") is None)
  }
  let body =
    #|{"totalSize":1,"done":true,"records":[{"Name":"a00000000000001"}]}
  let plan = query_test_typed_plan(["Name", "Id"]).unwrap()
  assert_true(
    read_salesforce_declared_test_page(plan, body) is Err(InvalidCell("Id")),
  )
}

///|
test "the declared query page refuses duplicate and empty Id keys" {
  let plan = query_test_plan()
  let duplicates =
    #|{"totalSize":2,"done":true,"records":[{"Id":"a00000000000001"},{"Id":"a00000000000001"}]}
  assert_true(
    read_salesforce_declared_test_page(plan, duplicates)
    is Err(DuplicateKey("a00000000000001")),
  )
  let empty =
    #|{"totalSize":1,"done":true,"records":[{"Id":""}]}
  assert_true(
    read_salesforce_declared_test_page(plan, empty) is Err(InvalidCell("Id")),
  )
}
