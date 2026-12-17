///|
struct WorkerTestOriginal {
  identity : Int32
}

///|
extern "C" fn test_page_bytes_ffi() -> Int64 = "actql_bootstrap_page_bytes"

///|
#borrow(path)
extern "C" fn process_fixture_open(path : Bytes, flags : Int32) -> Int32 = "open"

///|
extern "C" fn process_fixture_close(descriptor : Int32) -> Int32 = "close"

///|
struct ProcessRegionTestFixture {
  original : WorkerTestOriginal
  child : WorkerTestOriginal
  host : NativeHostBootstrap[WorkerTestOriginal]
  allocation : @bootstrap.NativeBootstrapAllocation[WorkerTestOriginal]
  region : @bootstrap.NativeBackedExecutionRegion[
    WorkerTestOriginal,
    WorkerTestOriginal,
  ]
  loan : @bootstrap.NativeBackedExecutionLoan[
    WorkerTestOriginal,
    WorkerTestOriginal,
  ]
  domain : NativeBackedExecutionDomain[WorkerTestOriginal, WorkerTestOriginal]
  view : @bootstrap.NativeBackedExecutionView[
    WorkerTestOriginal,
    WorkerTestOriginal,
  ]
  scope : BackedWorkerDomain[WorkerTestOriginal, WorkerTestOriginal]
  descriptor : Int32
}

///|
fn process_fixture_root() -> String {
  @env.get_env_var("ACTQL_TEST_NATIVE_PROCESS_REGION_ROOT").unwrap()
}

///|
/// Fresh, precreated 0600 64-page FD per case. No old Run/database is opened.
/// Test control/FD/process overhead is outside this arena fixture, not funded
/// by an ordinary numerical profile or another execution-byte reservation.
fn process_fixture(label : String) -> ProcessRegionTestFixture raise {
  let original = { identity: 71, }
  let child = { identity: 72, }
  let page = test_page_bytes_ffi()
  let path = process_fixture_root() + "/" + label + ".backing\u{0}"
  let descriptor = process_fixture_open(@utf8.encode(path), 2)
  assert_true(descriptor >= 0)
  let source = "0123456789012345678901234567890123456789"
  let recipe = Bytes::make(32, 17)
  let supplier = @bootstrap.prepare_installed_arena_supplier(
    original,
    source,
    recipe,
    1L,
    64L * page,
    {
      planning_work: 20,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 30L,
      retained_bytes: 0L,
      execution_bytes: 64L * page,
    },
    65536L,
  ).unwrap()
  let host = match supplier.acquire_fd(original, descriptor).unwrap() {
    Acquired(host) => host
    Pending(_, _) => fail("fresh original FD acquisition failed")
  }
  host.claim(original, source, recipe, 1L).unwrap()
  let allocation = host.allocate(original, 48L * page).unwrap()
  let region = host.issue_backed_region(original, allocation).unwrap()
  let scope = host.borrow_backing(original).unwrap()
  host.enter_borrow_scope(original, scope).unwrap()
  let loan = match
    host
    .lend_backed_region(
      original,
      region,
      scope,
      child,
      {
        offset: 0L,
        length: 48L * page,
        payload_offset: page,
        payload_length: 32L * page,
      },
      @resources.ExclusiveWrite,
      {
        planning_work: 2,
        attempts: 1,
        holdings: 1,
        transfer_bytes: 3L,
        retained_bytes: 0L,
        execution_bytes: 32L * page,
      },
      0L,
      0L,
    )
    .unwrap() {
    Lent(loan) => loan
    Pending(_, _) => fail("fresh original exclusive loan failed")
  }
  let view = match
    host.map_backed_view(original, loan, child, descriptor).unwrap() {
    Mapped(view) => view
    PendingView(_, _) => fail("fresh original view failed")
  }
  let domain = match
    host.acquire_backed_domain(original, view, child).unwrap() {
    DomainReady(domain) => domain
    DomainPending(_, _) => fail("fresh original domain failed")
  }
  host.transfer_backed_domain(original, domain, child).unwrap()
  host.leave_borrow_scope(original, scope).unwrap()
  host.return_borrow(original, scope).unwrap()
  let scope = host.original_worker_domain(original, domain, child).unwrap()
  {
    original,
    child,
    host,
    allocation,
    region,
    loan,
    domain,
    view,
    scope,
    descriptor,
  }
}

///|
fn process_fixture_holder(
  label : String,
) -> @executor.NativeScopedExecutorHolder raise {
  let slot = @executor.open_native_executor_slot(
    process_fixture_root() + "/" + label + ".slot",
  ).unwrap()
  assert_true(slot.try_acquire().unwrap())
  match slot.prepare_scoped_holder() {
    @executor.Ready(holder) => holder
    @executor.Refused(_, _) => fail("fresh original scoped holder failed")
  }
}

///|
fn process_fixture_finish(value : ProcessRegionTestFixture) -> Unit raise {
  value.host
  .close_backed_domain(value.original, value.domain, value.child)
  .unwrap()
  value.host.close_backed_view(value.original, value.view, value.child).unwrap()
  // Unknown final usage remains conservative; physical cleanup is no zero-use
  // or never-sent report. It does not acknowledge any external business action.
  value.host
  .settle_backed_region_after_owner_ack(
    value.original,
    value.loan,
    value.child,
    None,
  )
  .unwrap()
  assert_true(
    value.host.close_backed_region(value.original, value.region).unwrap(),
  )
  value.host.retire(value.original, value.allocation).unwrap()
  value.host.try_close(value.original).unwrap()
  assert_eq(process_fixture_close(value.descriptor), 0)
  assert_true(value.host.require_current(value.original) is Err(Closing))
  assert_eq(value.host.usage().reserved_execution_bytes, 0L)
  assert_true(value.host.usage().uncertain_transfer_bytes > 0L)
}

///|
/// Trusted physical assembly after separate process/control/FD funding. The
/// duplicated descriptor belongs to that original finite control envelope.
/// The same prepared holder is retained before fallible physical capture; no
/// arbitrary PID, scalar capacity or caller Boolean can construct a stop proof.
fn[T, C] bind_prepared_process_region(
  host : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
  holder : @executor.NativeScopedExecutorHolder,
  descriptor : Int32,
) -> Result[
  NativeBackedProcessRegionAcquisition[T, C],
  NativeBackedProcessRegionIssue,
] {
  match host.require_backed_domain_current(original, domain, child) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  match holder.require_prepared() {
    Err(issue) => return Err(Process(issue))
    Ok(_) => ()
  }
  let scope = match host.original_worker_domain(original, domain, child) {
    Err(issue) => return Err(Domain(issue))
    Ok(scope) => scope
  }
  capture_original_process_region(
    host,
    domain,
    child,
    scope,
    holder,
    descriptor,
    None,
    None,
  )
}

///|
test "prepared process binding blocks ordinary retirement until same original abandonment" {
  let value = process_fixture("prepared")
  // Equal-looking identities cannot retire the actual successfully mapped FD.
  let foreign_original = { identity: 71, }
  let foreign_child = { identity: 72, }
  assert_eq(foreign_original.identity, value.original.identity)
  assert_eq(foreign_child.identity, value.child.identity)
  let reserved = value.host.usage().reserved_execution_bytes
  assert_true(value.host.try_close(foreign_original) is Err(ForeignOriginal))
  assert_true(
    value.host.close_backed_domain(value.original, value.domain, foreign_child)
    is Err(_),
  )
  assert_true(
    value.host.close_backed_view(value.original, value.view, foreign_child)
    is Err(_),
  )
  assert_true(
    value.host.settle_backed_region_after_owner_ack(
      value.original,
      value.loan,
      foreign_child,
      None,
    )
    is Err(_),
  )
  value.scope.require_region().unwrap()
  value.host.require_current(value.original).unwrap()
  assert_eq(value.host.usage().reserved_execution_bytes, reserved)
  let holder = process_fixture_holder("prepared")
  let record = match
    bind_prepared_process_region(
      value.host,
      value.original,
      value.domain,
      value.child,
      holder,
      value.descriptor,
    ).unwrap() {
    ProcessRegionReady(record) => record
    _ => fail("fresh pre-spawn capture failed")
  }
  assert_true(
    value.host.close_backed_domain(value.original, value.domain, value.child)
    is Err(Bootstrap(ReadersPending)),
  )
  assert_true(
    bind_prepared_process_region(
      value.host,
      value.original,
      value.domain,
      value.child,
      holder,
      value.descriptor,
    )
    is Err(_),
  )
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  assert_true(!value.scope.has_process())
  assert_true(record.retired)
  process_fixture_finish(value)
}

///|
test "known descriptor capture refusal retains same preparation for cleanup" {
  let value = process_fixture("capture-refusal")
  let holder = process_fixture_holder("capture-refusal")
  let record = match
    bind_prepared_process_region(
      value.host,
      value.original,
      value.domain,
      value.child,
      holder,
      -1,
    ).unwrap() {
    ProcessRegionPending(record, Domain(Bootstrap(Physical(-1)))) => record
    _ => fail("invalid descriptor must return original pending carrier")
  }
  assert_true(value.scope.owns_process(record.loan_identity))
  assert_false(record.retired)
  abandon_prepared_process_region(value.host, value.original, record).unwrap()
  process_fixture_finish(value)
}

///|
fn process_fixture_stop(
  holder : @executor.NativeScopedExecutorHolder,
) -> @executor.NativeScopedExecutorStop raise {
  for _attempt in 0..<100 {
    match holder.poll_stop().unwrap() {
      Some(stop) => return stop
      None => @executor.native_wait_milliseconds(20)
    }
  }
  fail("original scoped stop not confirmed within fixture deadline")
}
