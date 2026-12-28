///|
test "Transfer capture capacity covers decoded retention without acquisition capacity" {
  let limits = retained_source_limits()
  let capacity = native_remote_standard_transfer_source_capacity(limits).unwrap()
  assert_true(capacity.retained_bytes > 0L)
  assert_true(capacity.execution_bytes > 0L)
  assert_true(capacity.retained_bytes + capacity.execution_bytes < 536870912L)
  let larger = native_remote_standard_transfer_source_capacity({
    ..limits,
    max_rows: limits.max_rows + 1,
  }).unwrap()
  assert_true(larger.retained_bytes > capacity.retained_bytes)
}

///|
test "Transfer capture capacity refuses invalid limits before reservation" {
  let limits = retained_source_limits()
  assert_true(
    native_remote_standard_transfer_source_capacity({
      ..limits,
      max_read_bytes: 0,
    })
    is None,
  )
  assert_true(
    native_remote_standard_transfer_source_capacity({
      ..limits,
      values: { ..limits.values, max_nodes: -1, },
    })
    is None,
  )
  assert_true(
    native_remote_standard_transfer_source_capacity({
      ..limits,
      wire: { ..limits.wire, max_bytes: -1, },
    })
    is None,
  )
}

///|
test "placed File checks the same captured rows and bytes against Plan and Dispatch memory" {
  let rows = 101
  let bytes = 1201
  let decoder = native_remote_standard_transfer_source_capacity(
    native_remote_placed_file_decoder_limits(rows, bytes),
  ).unwrap()
  let budget = @remote.prepare_remote_dispatch_budget(
    decoder.retained_bytes,
    decoder.execution_bytes,
  ).unwrap()
  let selected = native_remote_retained_compute_limits(None, rows, budget).unwrap()
  assert_eq(selected.compute.capacity.max_rows, rows)
  assert_eq(selected.decoder.max_rows, rows)
  assert_eq(selected.decoder.max_wire_bytes, bytes)
  assert_eq(selected.decoder.wire.max_bytes, bytes)
  assert_true(selected.cell_entries > 40)
  assert_true(selected.join_validation.max_entries > 0)
  assert_true(selected.join_validation.max_work > 1000)
  let larger = @remote.prepare_remote_dispatch_budget(
    decoder.retained_bytes + 65536L,
    decoder.execution_bytes + 65536L,
  ).unwrap()
  let expanded = native_remote_retained_compute_limits(None, rows, larger).unwrap()
  assert_true(expanded.cell_entries > selected.cell_entries)
  assert_true(
    expanded.join_validation.max_entries > selected.join_validation.max_entries,
  )
  assert_true(
    expanded.join_validation.max_work > selected.join_validation.max_work,
  )
  assert_true(selected.accepts_input(1201L, 1201L))
  assert_false(selected.accepts_input(1202L, 1500L))
  assert_false(selected.accepts_input(1201L, 1200L))
  assert_false(selected.accepts_input(-1L, 1500L))
  assert_true(
    native_remote_retained_compute_limits(Some(100), rows, budget) is None,
  )
  assert_eq(
    native_remote_retained_compute_limits(Some(110), rows, budget).unwrap().compute.capacity.max_rows,
    110,
  )
  let retained_short = @remote.prepare_remote_dispatch_budget(
    decoder.retained_bytes - 1L,
    decoder.execution_bytes,
  ).unwrap()
  let execution_short = @remote.prepare_remote_dispatch_budget(
    decoder.retained_bytes,
    decoder.execution_bytes - 1L,
  ).unwrap()
  for byte_short in [retained_short, execution_short] {
    let limits = native_remote_retained_compute_limits(None, rows, byte_short).unwrap()
    assert_true(limits.accepts_input(1200L, 1500L))
    assert_false(limits.accepts_input(1201L, 1500L))
  }
  assert_true(native_remote_retained_compute_limits(None, -1, budget) is None)
  let empty = @remote.prepare_remote_dispatch_budget(0L, 0L).unwrap()
  assert_true(native_remote_retained_compute_limits(None, 0, empty) is None)
}
