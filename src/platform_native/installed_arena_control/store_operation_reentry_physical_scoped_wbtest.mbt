///|
struct StoreReentryReceiver {
  host : InstalledArenaHost
  domain : InstalledArenaDomain
  library : @sqlite.Library
  original : Ref[@sqlite.NativeStoreOperationOriginal?]
  mut active : Bool
  mut probe : Int32
  mut nested_refused : Bool
  mut normal_calls : Int32
}

///|
#borrow(library, receiver)
extern "C" fn raw_reentry_prepare_store_operation(
  library : @sqlite.Library,
  receiver : StoreReentryReceiver,
  route : FuncRef[(StoreReentryReceiver, @sqlite.Library, Int32) -> Int32],
) -> @operation_ports.ScopedStoreOperation = "actql_native_sqlite_prepare_store_operation"

///|
fn reentry_prepare_store_operation(
  library : @sqlite.Library,
  receiver : StoreReentryReceiver,
  route : FuncRef[(StoreReentryReceiver, @sqlite.Library, Int32) -> Int32],
) -> @sqlite.NativeStoreOperationOriginal {
  @sqlite.scoped_store_operation(
    raw_reentry_prepare_store_operation(library, receiver, route),
    @scoped_operation.ports,
  )
}

///|
fn store_reentry_route(
  receiver : StoreReentryReceiver,
  library : @sqlite.Library,
  tag : Int32,
) -> Int32 {
  if !physical_equal(library, receiver.library) {
    return 10
  }
  let host = receiver.host
  let domain = receiver.domain
  match tag {
    -1 => if host.require_domain_read_current(domain) is Ok(_) { 0 } else { 11 }
    0 => {
      receiver.normal_calls += 1
      if receiver.active || host.enter_domain_read(domain) is Err(_) {
        return 12
      }
      receiver.active = true
      if receiver.probe == 0 {
        receiver.nested_refused = receiver.original.val.unwrap().enter_store()
          is Err(_)
      }
      0
    }
    3 => {
      if !receiver.active || host.leave_domain_read(domain) is Err(_) {
        return 13
      }
      receiver.active = false
      if receiver.probe == 3 {
        receiver.nested_refused = receiver.original.val.unwrap().leave_store()
          is Err(_)
      }
      0
    }
    4 => {
      if receiver.active {
        if host.leave_domain_read(domain) is Err(_) {
          return 14
        }
        receiver.active = false
      }
      if host.enter_domain_read_cleanup(domain) is Err(_) {
        return 15
      }
      receiver.active = true
      0
    }
    _ => 16
  }
}

///|
fn store_reentry_original_call(
  host : InstalledArenaHost,
  sqlite : InstalledArenaSqliteLibrary,
  probe : Int32,
) -> Bool raise {
  let library = sqlite.library.unwrap()
  let receiver : StoreReentryReceiver = {
    host,
    domain: sqlite.domain,
    library,
    original: Ref(None),
    active: false,
    probe,
    nested_refused: false,
    normal_calls: 0,
  }
  let original = reentry_prepare_store_operation(library, receiver, fn(
    receiver,
    library,
    tag,
  ) {
    store_reentry_route(receiver, library, tag)
  })
  // Only this finite counter holds a temporary backlink for the nested call.
  // Release it explicitly; it is not an issuer, registry or retirement proof.
  receiver.original.val = Some(original)
  original.activate().retained_execution_value("Store reentry original stage 1")
  assert_false(original.pending_scope().unwrap())
  if probe == 4 {
    // Successful cleanup spends normal use without inventing a primary error.
    original
    .enter_cleanup()
    .retained_execution_value("cleanup selection first entry")
    original
    .leave_store()
    .retained_execution_value("cleanup selection first return")
    assert_eq(original.primary_code(), 0)
    assert_eq(original.cleanup_code(), 0)
    assert_false(original.pending_scope().unwrap())
    let second = original.enter_cleanup_work()
    let cleanup_selected = second is Ok(_)
    if second is Err(_) {
      // The old C path dispatches normal entry here. Retain its actual refusal
      // and recover through the existing same-original explicit cleanup route.
      original
      .enter_cleanup()
      .retained_execution_value("cleanup selection retained recovery")
    }
    original
    .leave_store()
    .retained_execution_value("cleanup selection second return")
    let no_error = original.primary_code() == 0 && original.cleanup_code() == 0
    let no_normal_route = receiver.normal_calls == 0
    let normal_refused = original.enter_store() is Err(_)
    receiver.original.val = None
    original
    .close_checked()
    .retained_execution_value("cleanup selection metadata close")
    return cleanup_selected && no_error && no_normal_route && normal_refused
  }
  let outer = if probe == 0 {
    original.enter_store()
  } else {
    original
    .enter_store()
    .retained_execution_value("Store reentry original stage 2")
    original.leave_store()
  }
  let refused = outer is Err(_)
  assert_true(receiver.nested_refused)
  assert_true(original.pending_scope().unwrap())
  assert_eq(original.primary_code(), -2)
  assert_true(original.enter_store() is Err(_))
  receiver.probe = -1
  receiver.original.val = None
  // Old failed=true must not forbid real same-original cleanup recovery.
  original
  .enter_cleanup()
  .retained_execution_value("Store reentry original stage 3")
  assert_true(receiver.active)
  assert_true(original.pending_scope().unwrap())
  original
  .leave_store()
  .retained_execution_value("Store reentry original stage 4")
  assert_false(receiver.active)
  assert_false(original.pending_scope().unwrap())
  assert_eq(original.primary_code(), -2)
  original
  .close_checked()
  .retained_execution_value("Store reentry original stage 5")
  assert_true(original.pending_scope() is Err(_))
  refused
}

///|
fn store_reentry_physical_case(probe : Int32) -> Unit raise {
  let root = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  let component = @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").unwrap()
  let page = domain_page_bytes()
  let descriptor = process_test_open(
    @utf8.encode(root + "/backing-" + probe.to_string() + "\u{0}"),
    2,
  )
  assert_true(descriptor >= 0)
  let host = prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    256L * page,
    {
      planning_work: 20,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 65536L,
      retained_bytes: 0L,
      execution_bytes: 256L * page,
    },
    65536L,
  ).retained_execution_value("Store reentry original stage 6")
  host
  .acquire_fd(descriptor)
  .retained_execution_value("Store reentry original stage 7")
  let backing = host
    .borrow_backing()
    .retained_execution_value("Store reentry original stage 8")
  host
  .enter_backing_borrow_scope(backing)
  .retained_execution_value("Store reentry original stage 9")
  let domain = match
    host
    .prepare_domain(backing, descriptor, 128L * page, {
      planning_work: 8,
      attempts: 4,
      holdings: 2,
      transfer_bytes: 4096L,
      retained_bytes: 0L,
      execution_bytes: 128L * page,
    })
    .retained_execution_value("Store reentry original stage 10") {
    PreparedDomain(value) => value
    PendingDomain(_, _) => fail("original SQLite domain pending")
  }
  host
  .transfer_domain(domain)
  .retained_execution_value("Store reentry original stage 11")
  host
  .leave_backing_borrow_scope(backing)
  .retained_execution_value("Store reentry original stage 12")
  host
  .return_backing_borrow(backing)
  .retained_execution_value("Store reentry original stage 13")
  host
  .prepare_domain_read(domain)
  .retained_execution_value("Store reentry original stage 14")
  let sqlite = match
    host
    .prepare_sqlite_library(domain, component, 32L * page, 128)
    .retained_execution_value("Store reentry original stage 15") {
    ReadySqlite(value) => value
    PendingSqlite(_, _) => fail("original selected SQLite Library pending")
  }
  let refused = store_reentry_original_call(host, sqlite, probe)
  host
  .close_sqlite_library(sqlite)
  .retained_execution_value("Store reentry original stage 16")
  host
  .close_domain_after_owner_ack(domain)
  .retained_execution_value("Store reentry original stage 17")
  host.try_close().retained_execution_value("Store reentry original stage 18")
  assert_eq(process_test_close(descriptor), 0)
  if probe == 4 {
    println("original cleanup selection physical ACKs confirmed")
  }
  // Assert the transition result only AFTER the actual original cleanup ACKs.
  assert_true(refused)
}

///|
test "same original receiver cannot ACK enter after nested refusal" {
  store_reentry_physical_case(0)
}

///|
test "same original receiver cannot ACK leave after nested refusal" {
  store_reentry_physical_case(3)
}

///|
test "successful original cleanup remains cleanup-only without a fabricated error" {
  store_reentry_physical_case(4)
}
