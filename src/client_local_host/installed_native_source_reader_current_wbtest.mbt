///|
fn current_native_reader_limits() -> InstalledJsonSourceReaderLimits {
  {
    response_bytes: 4000000,
    total_response_bytes: 48000000L,
    response_nodes: 400000,
    response_depth: 32,
    page_rows: 2000,
    max_rows: 100,
    quoted_responses: 12,
    page_size: 2000,
    cursor_bytes: 2048L,
    identity_bytes: 4000000,
    target_bytes: 24002944,
    value_nodes: 400000,
    value_text_bytes: 4000000,
    wire_bytes: 4000000,
    wire_nodes: 400000,
    wire_depth: 32,
  }
}

///|
test "native reader funds received raw prefix and only one next response" {
  let limits = current_native_reader_limits()
  let native = @execution.execution_capacity(7L, 9L)
  let initial = limits
    .native_capacity(100, 65536, native, received=Some((0L, 0)))
    .unwrap()
  let next = limits
    .native_capacity(100, 65536, native, received=Some((557L, 1)))
    .unwrap()
  let maximum = limits.native_capacity(100, 65536, native).unwrap()
  let before = @execution.execution_capacity_retained_bytes(initial)
  let after = @execution.execution_capacity_retained_bytes(next)
  assert_true(after - before >= 557L)
  assert_true(after - before < 2048L)
  // Original 48MB future-total bound remains rejection DATA; it is not part
  // of this zero-received prefix's retained response allocation.
  assert_true(
    @execution.execution_capacity_retained_bytes(maximum) - before > 48000000L,
  )
  assert_true(
    @execution.execution_capacity_execution_bytes(initial) < 100000000L,
  )
}

///|
test "native reader current raw counters retain finite original bounds" {
  let limits = current_native_reader_limits()
  let native = @execution.execution_capacity(0L, 0L)
  for current in [(-1L, 0), (0L, -1), (0L, 13), (52000001L, 12)] {
    assert_true(
      limits.native_capacity(100, 65536, native, received=Some(current)) is None,
    )
  }
}
