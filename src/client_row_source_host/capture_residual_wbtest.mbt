///|
test "measured query key workspace follows the original rows and key width" {
  assert_eq(row_query_key_workspace_entries(5000, 1, 10000), Some(10001))
  assert_eq(row_query_key_workspace_entries(101, 1, 10000), Some(10000))
  assert_eq(row_query_key_workspace_entries(10000, 1, 10000), Some(20001))
  assert_eq(row_query_key_workspace_entries(10001, 2, 10000), Some(30005))
  assert_eq(row_query_key_workspace_entries(10001, 0, 10000), Some(10000))
  assert_true(row_query_key_workspace_entries(2147483647, 2, 10000) is None)
}

///|
test "query scan and residual share cumulative row wire bounds, not a page quota" {
  assert_eq(query_row_wire_bounds(0, 10000), (2, 4))
  assert_eq(query_row_wire_bounds(18000, 10000), (180018002, 360036004))
  assert_eq(
    query_row_wire_bounds(2147483647, 2147483647),
    (2147483647, 2147483647),
  )
}

///|
// Keep the installed logical fragment's separate live-value limit out of this
// Ledger test. Measure both actual CSV wires across the same page boundary.
fn measured_csv_wire(keys : Array[String]) -> Int32 raise {
  let body = @utf8.encode("key\n" + keys.join("\n"))
  let pages = []
  let count = visit_local_csv_records(
    body,
    ["key"],
    [false],
    ["key"],
    body.length(),
    body.length(),
    keys.length(),
    1048576,
    1000,
    (_, rows, bytes, _) => {
      pages.push((rows, bytes))
      Ok(())
    },
    issue => issue,
    measure_keys=_ => Ok(()),
  ).unwrap()
  assert_eq(count, keys.length())
  let mut offset = 0
  let mut size = 1
  for pair in pages {
    let (page, bytes) = pair
    let end = Int32::min(keys.length(), offset + 1000)
    let rows = keys[offset:end]
      .to_owned()
      .map(key => "{\"key\":\"" + key + "\"}")
    assert_eq(page, keys[offset:end].to_owned().map(key => [key]))
    assert_eq(bytes, @utf8.encode("[" + rows.join(",") + "]").length())
    // Adjacent pages share one array separator in the complete wire.
    size += bytes - 1
    offset = end
  }
  assert_eq(offset, count)
  size
}

///|
test "CSV measured Query keeps wire growth through parser retirement and returns every byte" {
  for count in [4000, 5000] {
    // The first 250 records and the last (filtered) record cost 499 bytes
    // including the separator. The others cost 500 bytes.
    let keys = Array::makei(count + 1, i => {
      let suffix = i.to_string()
      let size = if i < 250 || i == count { 499 } else { 500 }
      "x".repeat(size - "{\"key\":\"\"},".length() - suffix.length()) + suffix
    })
    let scan = measured_csv_wire(keys)
    let result = measured_csv_wire(keys[:count].to_owned())
    let measured = scan + result
    let (received, retained) = query_row_wire_bounds(keys.length(), 10000)
    let limits : @planning.QueryRetentionLimits = {
      received_wire_bytes: received,
      retained_wire_bytes: retained,
      measurement: { ..original_capture_wire_limits(), max_bytes: retained, },
    }
    let credit = row_initial_wire_credit(limits)
    let extra = measured.to_int64() - credit
    assert_eq(extra, if count == 4000 { 1L } else { 1000001L })
    let (original, _) = row_original_input_capacity()
    let rows = scan.to_int64()
    let backing = 2L * rows
    let progress = new_row_input_progress()
    progress.projected_backing_bytes = backing
    progress.projected_peak = rows + backing + 1024L
    let provider = @execution.execution_capacity(rows, backing).unwrap()
    let fields = 64L
    let base = original + credit + fields + progress.projected_peak
    let ledger = listing_capacity_ledger(
      base + rows + extra,
      base + backing + extra,
    )
    let reservation = @resources.reserve_attempt(
      ledger,
      0L,
      base + rows,
      base + backing,
    ).unwrap()
    let physical : RowPhysical = {
      ledger,
      reservation,
      provider_capacity: Some(provider),
      execution_scratch: 0L,
      allocation: Unallocated,
      cleanup_confirmed: None,
      retained_companion: None,
    }
    fund_measured_query_wire(
      physical,
      limits,
      retained_bytes=measured,
      received_bytes=scan,
    ).unwrap()
    let held = original + measured.to_int64()
    let holding = @resources.retain_allocation(ledger, reservation, held).unwrap()
    physical.allocation = RowOwned(holding)
    settle_row_capture_capacity(true, physical).unwrap()
    let (r, e) = projected_query_remainder(physical, provider, progress, rows).unwrap()
    assert_eq(r, fields + rows + backing)
    @resources.reduce_execution_reservation_capacity(ledger, reservation, r, e).unwrap()
    let usage = @resources.ledger_usage(ledger)
    assert_eq(usage.reserved_retention_bytes, r)
    assert_eq(usage.held_bytes, held)
    @resources.release_allocation(ledger, holding).unwrap()
    @resources.settle_reservation(ledger, reservation).unwrap()
    let closed = @resources.ledger_usage(ledger)
    assert_eq(closed.held_bytes, 0L)
    assert_eq(closed.live_reservations, 0)
    assert_eq(closed.reserved_retention_bytes, 0L)
    assert_eq(closed.reserved_execution_bytes, 0L)
  }
}
