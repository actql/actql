///|
test "cooperative DuckDB completion retains the original pending return" {
  let returned = Ref(false)
  let settlement : @duckdb_host.CooperativeSourceSettlement[
    CooperativeSourceFailure,
  ] = { outcome: Completed, closed: () => returned.val, }
  let observation = (settlement.closed)()
  guard finish_cooperative_source_read(
      settlement,
      None,
      () => true,
      returned=observation,
    )
    is Err((ReturnPending, close)) else {
    fail("Expected the completed read to retain its pending return")
  }
  assert_false(close())
  returned.val = true
  assert_true(close())
  assert_true(
    finish_cooperative_source_read(settlement, None, () => true) is Ok(_),
  )
  assert_true(
    finish_cooperative_source_read(settlement, None, () => false)
    is Err((SourceNotCurrent, _)),
  )
}

///|
test "cooperative DuckDB retains a reported transport failure while returning its read" {
  let returned = Ref(false)
  let settlement : @duckdb_host.CooperativeSourceSettlement[
    CooperativeSourceFailure,
  ] = {
    outcome: Failed(TransportFailure(Observed(Some("Rows")))),
    closed: () => returned.val,
  }
  guard finish_cooperative_source_read(settlement, None, () => true)
    is Err((TransportFailure(Observed(Some("Rows"))), close)) else {
    fail("Expected the reported row limit and its original return observation")
  }
  assert_false(close())
  returned.val = true
  assert_true(close())
}

///|
test "cooperative DuckDB keeps the original failure and rollback observation" {
  let returned = Ref(false)
  let settlement : @duckdb_host.CooperativeSourceSettlement[
    CooperativeSourceFailure,
  ] = { outcome: Failed(Rollback(Closed)), closed: () => returned.val, }
  assert_true(
    finish_cooperative_source_read(settlement, None, () => true)
    is Err((Rollback(Closed), _)),
  )
  let primary = CooperativeSourceFailure::Read({
    primary: MetadataShape,
    rollback: None,
  })
  guard finish_cooperative_source_read(settlement, Some(primary), () => true)
    is Err((Read({ primary: MetadataShape, rollback: Some(Closed), }), close)) else {
    fail("Expected the receiver issue and the physical rollback issue")
  }
  assert_false(close())
  returned.val = true
  assert_true(close())
  assert_true(
    finish_cooperative_source_read({ ..settlement, outcome: Declined, }, None, () => {
      true
    })
    is Err((Transport, _)),
  )
}
