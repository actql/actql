///|
test "managed original domain retains and returns the same worker loan without physical handles" {
  let original = { identity: 304, }
  let child = { identity: 305, }
  let foreign_child = { identity: 305, }
  let host = test_host(original)
  let allocation = host.allocate(original, 24576L).unwrap()
  let region = host.issue_backed_region(original, allocation).unwrap()
  let parent = host.borrow_backing(original).unwrap()
  host.enter_borrow_scope(original, parent).unwrap()
  guard host.lend_backed_region_in_process(
      original,
      region,
      parent,
      child,
      {
        offset: 0L,
        length: 24576L,
        payload_offset: 1024L,
        payload_length: 16384L,
      },
      @resources.ExclusiveWrite,
      backed_test_limits(16384L),
      0L,
      0L,
    )
    is Ok(Lent(loan)) else {
    fail("managed backing loan unavailable")
  }
  assert_true(host.project_backed_extent(original, loan, child) is Err(_))
  assert_true(
    host.view_backed_region_in_process(original, loan, foreign_child) is Err(_),
  )
  guard host.view_backed_region_in_process(original, loan, child)
    is Ok(Mapped(view)) else {
    fail("managed backing view unavailable")
  }
  assert_true(
    host.view_backed_region_in_process(original, loan, child) is Err(_),
  )
  guard host.acquire_backed_domain(original, view, child)
    is Ok(DomainReady(domain)) else {
    fail("managed backing domain unavailable")
  }
  assert_true(host.close_backed_view(original, view, child) is Err(_))
  assert_true(
    host.settle_backed_region_after_owner_ack(original, loan, child, None)
    is Err(_),
  )
  assert_false(loan.physical_returned)
  host.transfer_backed_domain(original, domain, child).unwrap()
  assert_true(host.project_prepared_domain(original, domain, child) is Err(_))
  host.leave_borrow_scope(original, parent).unwrap()
  let worker = host.original_worker_domain(original, domain, child).unwrap()
  let carrier_retired = Ref(false)
  assert_true(
    worker.retain_channel(() => !carrier_retired.val).unwrap() is None,
  )
  assert_true(
    host.close_backed_domain(original, domain, child)
    is Err(Accounting(@resources.CleanupPending)),
  )
  assert_true(domain.has_worker_channel())
  assert_true(
    worker.retain_channel(() => false) is Err(Bootstrap(AlreadyConsumed)),
  )
  carrier_retired.val = true
  assert_false(domain.has_worker_channel())
  assert_true(
    worker.retain_channel(() => true) is Err(Bootstrap(AlreadyConsumed)),
  )
  host.close_backed_domain(original, domain, child).unwrap()
  host.close_backed_view(original, view, child).unwrap()
  host
  .settle_backed_region_after_owner_ack(original, loan, child, None)
  .unwrap()
  assert_true(host.close_backed_region(original, region).unwrap())
  host.return_borrow(original, parent).unwrap()
  host.retire(original, allocation).unwrap()
  host.try_close(original).unwrap()
}
