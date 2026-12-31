///|
test "ordered validation shares the exact row and cell allowance with the Take and fallback" {
  let limits : @duckdb_input.PhysicalResultLimits = {
    max_rows: 30,
    max_cells: 438,
    max_nodes: 1000,
    max_text_bytes: 4096,
  }
  assert_true(ordered_validation_remainder(limits, 30L, 15) is None)
  assert_true(ordered_validation_remainder(limits, 31L, 15) is None)
  let left = ordered_validation_remainder(limits, 29L, 15).unwrap()
  assert_eq(left.max_rows, 29)
  assert_eq(left.max_cells, 435)
  assert_true(
    ordered_validation_remainder({ ..limits, max_cells: 437, }, 29L, 15) is None,
  )
  assert_true(
    ordered_validation_remainder(limits, 9223372036854775807L, 15) is None,
  )
}

///|
test "ordered input refusal requires a current Read and a confirmed physical return" {
  let settlement : @physical.CooperativeSourceSettlement[
    @driver.CooperativeSourceFailure,
  ] = { outcome: Declined, closed: () => true, }
  let refusal = Some(@source.CooperativeAcquisition(OrderedInputRejected))
  assert_true(
    finish_installed_duckdb_read(settlement, refusal, () => true, true)
    is Some(CooperativeAcquisition(OrderedInputRejected)),
  )
  for limit in [@resources.ExecutionLimit, @resources.TransferLimit] {
    let refused : @source.ResidentSourceComputeIssue? = Some(Capacity(limit))
    assert_true(
      finish_installed_duckdb_read(settlement, refused, () => true, true)
      is Some(Capacity(original)) &&
      original == limit,
    )
    assert_true(
      finish_installed_duckdb_read(settlement, refused, () => true, false)
      is Some(CooperativeAcquisition(Transport)),
    )
  }
  assert_true(
    finish_installed_duckdb_read(settlement, None, () => true, true)
    is Some(CooperativeAcquisition(Transport)),
  )
  assert_true(
    finish_installed_duckdb_read(settlement, refusal, () => false, true)
    is Some(CooperativeAcquisition(Transport)),
  )
  assert_true(
    finish_installed_duckdb_read(settlement, refusal, () => true, false)
    is Some(CooperativeAcquisition(Transport)),
  )
  assert_true(
    finish_installed_duckdb_read(
      { ..settlement, outcome: Failed(TransportFailure(ReplyUnavailable)), },
      refusal,
      () => true,
      true,
    )
    is Some(CooperativeAcquisition(TransportFailure(ReplyUnavailable))),
  )
  assert_true(
    finish_installed_duckdb_read(
      { ..settlement, outcome: Failed(Rollback(Closed)), },
      refusal,
      () => true,
      true,
    )
    is Some(CooperativeAcquisition(Rollback(Closed))),
  )
}
