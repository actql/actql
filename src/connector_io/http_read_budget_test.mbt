///|
test "HTTP read budget advances only after consumption and rejects repeated cursors and IDs" {
  let budget = @connector_io.HttpReadBudget::new(4, 3, 4, 2)
  assert_true(budget.take_request() is Ok(0))
  assert_true(budget.page_request() is Ok((2, None)))
  assert_true(budget.observe_record("kept") is Ok(_))
  assert_true(budget.observe_record("kept") is Err(DuplicateRecord))
  assert_true(budget.check_page(2) is Ok(_))
  assert_true(budget.advance(2, Some("opaque")) is Ok(true))
  assert_true(budget.page_request() is Ok((2, Some("opaque"))))
  assert_true(budget.advance(1, Some("opaque")) is Err(CursorCycle))
}

///|
test "HTTP read budget accounts for metadata and refuses another page at the row limit" {
  let budget = @connector_io.HttpReadBudget::new(2, 2, 1, 3)
  assert_true(budget.take_request() is Ok(0))
  assert_true(budget.take_request() is Ok(1))
  assert_true(budget.take_request() is Err(RequestLimit))
  assert_true(budget.page_request() is Ok((1, None)))
  assert_true(budget.check_page(2) is Err(RowLimit))
  assert_true(budget.advance(1, Some("next")) is Err(RowLimit))
}
