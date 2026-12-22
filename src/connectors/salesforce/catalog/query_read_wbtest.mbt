///|
fn query_read_test() -> QueryRead {
  begin_query_read(query_test_plan(), "v62.0", query_test_limits(), 3, 4L).unwrap()
}

///|
test "query read follows only the locator chain of its initial query" {
  let read = query_read_test()
  let first = query_read_next_path(read).unwrap().unwrap()
  assert_eq(first, "/services/data/v62.0/query?q=SELECT%20Id%20FROM%20Account")
  let first_body =
    #|{"totalSize":2,"done":false,"nextRecordsUrl":"/services/data/v62.0/query/01gABC-2000","records":[{"Id":"001A"}]}
  let first_page = query_read_accept_page(read, first, @utf8.encode(first_body)).unwrap()
  assert_eq(query_page_row_count(first_page), 1)
  assert_eq(query_read_next_path(read), Ok(None))
  assert_eq(query_read_page_count(read), 0)
  acknowledge_query_page(read, first_page).unwrap()
  assert_eq(query_read_page_count(read), 1)
  assert_eq(query_read_row_count(read), 1L)
  assert_false(query_read_complete(read))
  let second = query_read_next_path(read).unwrap().unwrap()
  assert_eq(second, "/services/data/v62.0/query/01gABC-2000")
  let last_body =
    #|{"totalSize":2,"done":true,"records":[{"Id":"001B"}]}
  let last_page = query_read_accept_page(read, second, @utf8.encode(last_body)).unwrap()
  assert_false(query_read_complete(read))
  acknowledge_query_page(read, last_page).unwrap()
  assert_true(query_read_complete(read))
  assert_eq(query_read_page_count(read), 2)
  assert_eq(query_read_row_count(read), 2L)
  assert_eq(query_read_next_path(read), Ok(None))
  assert_true(
    query_read_accept_page(read, first, @utf8.encode(first_body))
    is Err(AlreadyFinished),
  )
}

///|
test "query read cannot replace a failed locator request with a new query" {
  let read = query_read_test()
  let initial = query_read_next_path(read).unwrap().unwrap()
  let body =
    #|{"totalSize":2,"done":false,"nextRecordsUrl":"/services/data/v62.0/query/01gABC-2000","records":[{"Id":"001A"}]}
  let page = query_read_accept_page(read, initial, @utf8.encode(body)).unwrap()
  assert_true(
    query_read_accept_page(read, initial, @utf8.encode(body))
    is Err(PageAwaitingConsumption),
  )
  acknowledge_query_page(read, page).unwrap()
  assert_true(
    query_read_accept_page(read, initial, @utf8.encode(body))
    is Err(WrongRequest),
  )
  assert_true(query_read_next_path(read) is Err(Interrupted))
  assert_false(query_read_complete(read))
  assert_true(
    query_read_accept_page(
      read,
      "/services/data/v62.0/query/01gABC-2000",
      @utf8.encode(body),
    )
    is Err(Interrupted),
  )
}

///|
test "query read enforces page and total row budgets before completion" {
  let read = begin_query_read(
    query_test_plan(),
    "v62.0",
    query_test_limits(),
    1,
    1L,
  ).unwrap()
  let initial = query_read_next_path(read).unwrap().unwrap()
  let first_body =
    #|{"totalSize":2,"done":false,"nextRecordsUrl":"/services/data/v62.0/query/01gABC-2000","records":[{"Id":"001A"}]}
  let first_page = query_read_accept_page(
    read,
    initial,
    @utf8.encode(first_body),
  ).unwrap()
  acknowledge_query_page(read, first_page).unwrap()
  assert_true(query_read_next_path(read) is Err(PageLimit))
  assert_true(query_read_next_path(read) is Err(Interrupted))
  let last_body =
    #|{"totalSize":2,"done":true,"records":[{"Id":"001B"}]}
  assert_false(query_read_complete(read))
  let row_limited = begin_query_read(
    query_test_plan(),
    "v62.0",
    query_test_limits(),
    2,
    0L,
  ).unwrap()
  assert_true(
    query_read_accept_page(
      row_limited,
      query_read_next_path(row_limited).unwrap().unwrap(),
      @utf8.encode(last_body),
    )
    is Err(RowLimit),
  )
  assert_eq(query_read_row_count(row_limited), 0L)
  assert_false(query_read_complete(row_limited))
  let plan = query_test_plan()
  let bytes = @utf8.encode(last_body)
  let byte_limited = begin_query_read(
    plan,
    "v62.0",
    { ..query_test_limits(), max_bytes: bytes.length() - 1, },
    2,
    4L,
  ).unwrap()
  let path = query_read_next_path(byte_limited).unwrap().unwrap()
  let refused = query_read_accept_page(byte_limited, path, bytes).unwrap_err()
  guard refused is Page(issue) else { abort("expected page budget refusal") }
  assert_eq(issue, BudgetExceeded)
  assert_true(query_page_value_violation(issue, plan) is None)
  assert_eq(query_read_page_count(byte_limited), 0)
  assert_eq(query_read_row_count(byte_limited), 0L)
  assert_false(query_read_complete(byte_limited))
  assert_true(query_read_next_path(byte_limited) is Err(Interrupted))
}

///|
test "invalid provider pages leave no completed Query receipt or retained rows" {
  let plan = query_test_typed_plan(["Id", "Active__c"]).unwrap()
  let cases = [
    (
      #|{"totalSize":1,"done":true,"records":[{"Id":"001A","foreign":"001A"}]}
    ),
    (
      #|{"totalSize":1,"done":true,"records":[{"Id":"001A","Active__c":"true"}]}
    ),
    (
      #|{"totalSize":1,"done":true,"records":[{}]}
    ),
    (
      #|{"totalSize":1,"done":true,"records":[{"Id":null}]}
    ),
  ]
  for body in cases {
    let read = begin_query_read(plan, "v62.0", query_test_limits(), 3, 4L).unwrap()
    let path = query_read_next_path(read).unwrap().unwrap()
    let bytes = @utf8.encode(body)
    assert_true(query_read_accept_page(read, path, bytes) is Err(Page(_)))
    assert_true(read.pending_page is None)
    assert_eq(query_read_page_count(read), 0)
    assert_eq(query_read_row_count(read), 0L)
    assert_false(query_read_complete(read))
    assert_true(query_read_next_path(read) is Err(Interrupted))
    assert_true(query_read_accept_page(read, path, bytes) is Err(Interrupted))
  }
}

///|
test "query read interruption is terminal for this observation" {
  let read = query_read_test()
  assert_true(interrupt_query_read(read))
  assert_false(interrupt_query_read(read))
  assert_true(query_read_next_path(read) is Err(Interrupted))
  assert_false(query_read_complete(read))
}

///|
test "terminal page is not complete until the consumer acknowledges it" {
  let read = query_read_test()
  let initial = query_read_next_path(read).unwrap().unwrap()
  let body =
    #|{"totalSize":1,"done":true,"records":[{"Id":"001A"}]}
  let page = query_read_accept_page(read, initial, @utf8.encode(body)).unwrap()
  assert_false(query_read_complete(read))
  assert_eq(query_read_row_count(read), 0L)
  assert_true(
    query_read_accept_page(read, initial, @utf8.encode(body))
    is Err(PageAwaitingConsumption),
  )
  assert_true(interrupt_query_read(read))
  assert_false(query_read_complete(read))
  assert_true(acknowledge_query_page(read, page) is Err(Interrupted))
}

///|
test "query read rejects a page from another observation" {
  let first = query_read_test()
  let second = query_read_test()
  let body =
    #|{"totalSize":1,"done":true,"records":[{"Id":"001A"}]}
  let first_page = query_read_accept_page(
    first,
    query_read_next_path(first).unwrap().unwrap(),
    @utf8.encode(body),
  ).unwrap()
  let second_page = query_read_accept_page(
    second,
    query_read_next_path(second).unwrap().unwrap(),
    @utf8.encode(body),
  ).unwrap()
  assert_true(acknowledge_query_page(first, second_page) is Err(WrongPage))
  assert_false(query_read_complete(first))
  acknowledge_query_page(first, first_page).unwrap()
  assert_true(query_read_complete(first))
}
