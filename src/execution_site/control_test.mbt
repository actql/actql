///|
fn test_site(key : String) -> @execution_site.ExecutionSite {
  @execution_site.create_site(key, 1, "test-runtime/1", 1, 1, 100L, 100L).unwrap()
}

///|
test "new work requires the current Site key, generation and runtime" {
  let site = test_site("site")
  let original = @execution_site.site_status(site)
  let current = (key, generation, revision) => {
    @execution_site.site_binding_current(
      site,
      generation,
      revision,
      key=Some(key),
    )
  }
  assert_true(current("site", 1, "test-runtime/1"))
  assert_false(current("other", 1, "test-runtime/1"))
  assert_false(current("site", 2, "test-runtime/1"))
  assert_false(current("site", 1, "test-runtime/2"))
  assert_eq(@execution_site.site_status(site), original)
  @execution_site.begin_site_teardown(site)
  assert_false(current("site", 1, "test-runtime/1"))
  let revoked = test_site("site")
  @execution_site.revoke_site(revoked)
  assert_false(
    @execution_site.site_binding_current(
      revoked,
      1,
      "test-runtime/1",
      key=Some("site"),
    ),
  )
}

///|
test "operation capacity, holding, and teardown have one portable authority" {
  let site = test_site("site")
  let operation = @execution_site.start_site_operation(site, 8L, 3L).unwrap()
  assert_eq(@execution_site.site_status(site), [
    1L, 0L, 1L, 0L, 0L, 0L, 0L, 8L, 3L, 8L, 0L,
  ])
  assert_true(@execution_site.start_site_operation(site, 1L, 1L) is None)
  let holding = @execution_site.retain_site_operation_holding(operation, 7L).unwrap()
  assert_eq(@execution_site.settle_site_operation(operation), true)
  assert_eq(@execution_site.site_status(site), [
    1L, 0L, 0L, 0L, 1L, 0L, 7L, 0L, 0L, 8L, 0L,
  ])
  @execution_site.begin_site_teardown(site)
  assert_eq(@execution_site.site_status(site)[10], 0L)
  assert_eq(@execution_site.release_site_holding(holding), true)
  assert_eq(@execution_site.site_status(site)[10], 1L)
}

///|
test "Transfer stops source and destination independently" {
  let source = test_site("source")
  let destination = test_site("destination")
  let transfer = @execution_site.start_site_transfer(
    source, destination, 9L, 4L,
  ).unwrap()
  assert_eq(@execution_site.site_status(source)[3], 1L)
  assert_eq(@execution_site.site_status(destination)[3], 1L)
  assert_eq(@execution_site.settle_site_transfer_source(transfer), true)
  assert_eq(@execution_site.site_status(source)[3], 0L)
  assert_eq(@execution_site.site_status(destination)[3], 1L)
  let holding = @execution_site.retain_site_transfer_holding(transfer, 6L).unwrap()
  assert_eq(@execution_site.settle_site_transfer_destination(transfer), true)
  assert_eq(@execution_site.site_status(destination)[3], 0L)
  assert_eq(@execution_site.site_status(destination)[6], 6L)
  assert_eq(@execution_site.release_site_holding(holding), true)
}

///|
test "forced loss invalidates unfinished work without refunding holdings" {
  let source = test_site("source")
  let destination = test_site("destination")
  let transfer = @execution_site.start_site_transfer(
    source, destination, 9L, 4L,
  ).unwrap()
  @execution_site.revoke_site(source)
  assert_eq(@execution_site.site_transfer_available(transfer), false)
  assert_true(
    @execution_site.retain_site_transfer_holding(transfer, 6L) is None,
  )
  assert_eq(@execution_site.site_status(destination)[7], 9L)
  @execution_site.settle_site_transfer_source(transfer) |> ignore
  @execution_site.settle_site_transfer_destination(transfer) |> ignore
  assert_eq(@execution_site.site_status(destination)[7], 0L)
}

///|
test "cleanup responsibility is independent from operation stop" {
  let site = test_site("site")
  let cleanup = @execution_site.retain_site_cleanup(site)
  @execution_site.begin_site_teardown(site)
  assert_eq(@execution_site.site_status(site)[10], 0L)
  assert_eq(@execution_site.release_site_cleanup(cleanup), true)
  assert_eq(@execution_site.site_status(site)[10], 1L)
}
