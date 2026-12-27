///|
test "Site teardown fences its binding and waits for both original owners" {
  let site = create_site("site", 4, "test-runtime/1", 1, 1, 10L, 5L).unwrap()
  assert_true(site_binding_current(site, 4, "test-runtime/1"))
  let operation = start_site_operation(site, 0L, 0L).unwrap()
  let holding = retain_site_holding(site, 0L).unwrap()

  begin_site_teardown(site)
  assert_false(site_binding_current(site, 4, "test-runtime/1"))
  assert_eq(site_status(site)[10], 0L)
  assert_true(start_site_operation(site, 0L, 0L) is None)
  assert_true(settle_site_operation(operation))
  assert_eq(site_status(site)[10], 0L)
  assert_true(release_site_holding(holding))
  assert_eq(site_status(site)[10], 1L)
}

///|
test "each Site keeps its Transfer slot until its own side stops" {
  let source = create_site("source", 1, "test-runtime/1", 1, 1, 10L, 5L).unwrap()
  let destination = create_site(
    "destination", 1, "test-runtime/1", 1, 1, 10L, 5L,
  ).unwrap()
  let other = create_site("other", 1, "test-runtime/1", 1, 1, 10L, 5L).unwrap()
  let initial = site_status(other)
  let transfer = start_site_transfer(source, destination, 8L, 4L).unwrap()
  assert_true(start_site_transfer(source, other, 8L, 4L) is None)
  assert_eq(site_status(other), initial)
  assert_true(settle_site_transfer_source(transfer))
  assert_true(start_site_transfer(other, destination, 8L, 4L) is None)
  assert_eq(site_status(other), initial)
  assert_true(settle_site_transfer_destination(transfer))
  let next = start_site_transfer(source, destination, 8L, 4L).unwrap()
  assert_true(settle_site_transfer_source(next))
  assert_true(settle_site_transfer_destination(next))
}

///|
test "stopped Site Transfer keeps destination teardown pending through cleanup" {
  let source = create_site("source", 1, "test-runtime/1", 1, 1, 10L, 5L).unwrap()
  let destination = create_site(
    "destination", 1, "test-runtime/1", 1, 1, 10L, 5L,
  ).unwrap()
  let transfer = start_site_transfer(source, destination, 8L, 4L).unwrap()
  let cleanup = retain_site_cleanup(destination)
  begin_site_teardown(source)
  begin_site_teardown(destination)
  assert_eq((source.active_transfers, destination.active_transfers), (1, 1))
  assert_true(settle_site_transfer_source(transfer))
  assert_eq(site_status(source)[10], 1L)
  assert_eq(site_status(destination)[10], 0L)
  assert_true(settle_site_transfer_destination(transfer))
  assert_eq(destination.active_transfers, 0)
  assert_eq(destination.cleanup_responsibilities, 1)
  assert_eq(site_status(destination)[10], 0L)
  assert_true(release_site_cleanup(cleanup))
  assert_eq(destination.cleanup_responsibilities, 0)
  assert_eq(site_status(destination)[10], 1L)
}

///|
test "same-Site preservation keeps one Transfer slot and a separate holding" {
  let site = create_site("same", 1, "test-runtime/1", 1, 1, 10L, 5L).unwrap()
  let transfer = start_site_transfer(site, site, 8L, 4L).unwrap()
  assert_eq(site.active_transfers, 1)
  assert_true(settle_site_transfer_source(transfer))
  assert_eq(site.active_transfers, 1)
  let holding = retain_site_transfer_holding(transfer, 6L).unwrap()
  assert_true(settle_site_transfer_destination(transfer))
  assert_eq(site.active_transfers, 0)
  assert_eq(
    (
      site.held_bytes,
      site.reserved_retention_bytes,
      site.reserved_execution_bytes,
    ),
    (6L, 0L, 0L),
  )
  assert_true(release_site_holding(holding))
  assert_eq(site.held_bytes, 0L)
}

///|
test "Site byte refusal leaves the original reservation and holding unchanged" {
  let site = create_site("bounded", 1, "test-runtime/1", 2, 1, 10L, 5L).unwrap()
  let operation = start_site_operation(site, 8L, 4L).unwrap()
  assert_eq(
    (
      site.held_bytes,
      site.reserved_retention_bytes,
      site.reserved_execution_bytes,
      site.peak_retained_bytes,
    ),
    (0L, 8L, 4L, 8L),
  )
  let admitted = site_status(site)
  assert_true(start_site_operation(site, 3L, 1L) is None)
  assert_eq(site_status(site), admitted)
  let holding = retain_site_operation_holding(operation, 7L).unwrap()
  assert_true(settle_site_operation(operation))
  assert_eq(
    (
      site.held_bytes,
      site.reserved_retention_bytes,
      site.reserved_execution_bytes,
    ),
    (7L, 0L, 0L),
  )
  revoke_site(site)
  assert_eq(site.held_bytes, 7L)
  assert_true(release_site_holding(holding))
  assert_eq(site.held_bytes, 0L)
}
