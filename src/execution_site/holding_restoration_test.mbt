///|
test "historical holding restoration retains cleanup until bounded acquisition after revocation" {
  let site = @execution_site.create_site(
    "original", 7, "runtime-original", 1, 1, 100L, 100L,
  ).unwrap()
  let restoration = @execution_site.prepare_site_holding_restoration(site, 10L).unwrap()
  let occupied = @execution_site.retain_site_holding(site, 95L).unwrap()
  assert_eq(@execution_site.site_status(site)[5], 1L)
  assert_true(restoration.acquire() is None)
  assert_eq(@execution_site.site_status(site)[6], 95L)
  @execution_site.revoke_site(site)
  assert_true(@execution_site.retain_site_holding(site, 0L) is None)
  assert_true(
    @execution_site.prepare_site_holding_restoration(site, 10L) is None,
  )
  assert_true(@execution_site.start_site_operation(site, 0L, 0L) is None)
  assert_true(@execution_site.release_site_holding(occupied))
  assert_eq(@execution_site.site_status(site)[10], 0L)
  let holding = restoration.acquire().unwrap()
  assert_eq(@execution_site.site_status(site)[5], 0L)
  assert_eq(@execution_site.site_status(site)[4], 1L)
  assert_eq(@execution_site.site_status(site)[6], 10L)
  assert_eq(@execution_site.site_status(site)[10], 0L)
  assert_true(restoration.acquire() is None)
  assert_true(@execution_site.release_site_holding(holding))
  assert_false(@execution_site.release_site_holding(holding))
  assert_true(restoration.acquire() is None)
  assert_eq(@execution_site.site_status(site)[6], 0L)
  assert_eq(@execution_site.site_status(site)[10], 1L)
}

///|
test "historical holding restoration validates original capacity and cannot reserve through teardown" {
  let site = @execution_site.create_site(
    "original", 7, "runtime-original", 1, 1, 100L, 100L,
  ).unwrap()
  assert_true(
    @execution_site.prepare_site_holding_restoration(site, -1L) is None,
  )
  assert_true(
    @execution_site.prepare_site_holding_restoration(site, 101L) is None,
  )
  assert_eq(@execution_site.site_status(site)[5], 0L)
  let restoration = @execution_site.prepare_site_holding_restoration(site, 10L).unwrap()
  let operation = @execution_site.start_site_operation(site, 95L, 1L).unwrap()
  @execution_site.begin_site_teardown(site)
  assert_true(
    @execution_site.prepare_site_holding_restoration(site, 1L) is None,
  )
  assert_true(restoration.acquire() is None)
  assert_eq(@execution_site.site_status(site)[5], 1L)
  assert_true(@execution_site.settle_site_operation(operation))
  let holding = restoration.acquire().unwrap()
  assert_eq(@execution_site.site_status(site)[7], 0L)
  assert_eq(@execution_site.site_status(site)[6], 10L)
  assert_eq(@execution_site.site_status(site)[5], 0L)
  assert_true(@execution_site.release_site_holding(holding))
  assert_eq(@execution_site.site_status(site)[10], 1L)
}
