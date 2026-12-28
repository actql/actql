///|
// Keep the exact lower refusal until the harness renders this terminal error.
// The original partial domain remains registered with its Host. This adds no
// cleanup, retry or acknowledgement and constructs no diagnostic String here.
suberror EligibleEntryDomainFailure {
  EligibleEntryDomainFailure(String, @bootstrap.NativeBackedExecutionIssue)
}

///|
impl Show for EligibleEntryDomainFailure with fn output(self, logger) {
  let EligibleEntryDomainFailure(stage, issue) = self
  logger.write_string("eligible entry: ")
  logger.write_string(stage)
  logger.write_string(" domain pending: ")
  logger.write_string(@debug.to_string(issue))
}

///|
// Keep the Read-created entry/copy in this lexical owner. Returning from this
// helper drops both before the parent Read pair can physically retire.
fn nonmodel_eligible_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  control_bytes : Int64,
) -> Bool raise {
  host
  .enter_local_host_phase(pair, HostRead)
  .retained_execution_value("eligible entry: original Read enter")
  let entry = match
    host.prepare_domain_nonmodel_work_entry(
      pair, read, execution, control_bytes, control_bytes,
    ) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    Some(Ok(PendingNonModelWorkEntry(_))) =>
      fail("eligible entry: original preparation pending")
    Some(Err(_)) => fail("eligible entry: original preparation refused")
    None => fail("eligible entry: wrong preparation scope")
  }
  let copied = { ..entry, }
  assert_true(entry.is_original())
  assert_false(copied.is_original())
  // The original could cancel in this exact Read cut. A copied projection
  // must not settle its token, even before either projection has been claimed.
  assert_false(copied.cancel_unclaimed_in_original_read())
  assert_true(entry.owns_only_control())
  assert_false(entry.claimed || entry.finished || entry.settled || entry.closed)
  host
  .leave_local_host_phase(pair)
  .retained_execution_value("eligible entry: original Read leave")
  host
  .enter_domain_retained_execution(execution)
  .retained_execution_value("eligible entry: actual business enter")
  // Only primitive observations and the preowned Option are used in business.
  // Assertion messages are deferred until after actual retirement; an
  // unexpected failed transition remains a failed diagnostic, not a cleanup
  // ACK or a claim that its error rendering fits the success-only 240B cut.
  let eligible = host.nonmodel_entry_scopes_match(
      pair, read, execution, true, false,
    ) &&
    entry.owns_only_control() &&
    entry.capacity_original_matches() &&
    !entry.claimed &&
    !entry.finished &&
    !entry.settled &&
    !entry.closed
  let copy_refused = copied.take_entered_ledger(
      execution, control_bytes, control_bytes,
    )
    is None
  let original_unchanged = !entry.claimed &&
    !entry.finished &&
    !entry.settled &&
    !entry.closed &&
    entry.owns_only_control()
  let original_taken = match
    entry.take_entered_ledger(execution, control_bytes, control_bytes) {
    Some(ledger) => physical_equal(ledger, execution.ledger.unwrap())
    None => false
  }
  let original_reuse_refused = entry.take_entered_ledger(
      execution, control_bytes, control_bytes,
    )
    is None
  let copied_reuse_refused = copied.take_entered_ledger(
      execution, control_bytes, control_bytes,
    )
    is None
  let same_control = entry.owns_only_control() &&
    entry.usage().attempts == 0 &&
    entry.usage().reserved_attempts == 0 &&
    entry.usage().transferred_bytes == 0L
  let finished = entry.finish_business_cleanup()
  host
  .leave_domain_retained_execution(execution)
  .retained_execution_value("eligible entry: actual business leave")
  // This is the existing original C retirement and exact-token settlement,
  // not a field assignment or caller acknowledgement. Failure stops here.
  assert_true(entry.close_after_original_return())
  assert_true(
    execution.physical_retired && execution.reported && execution.closed,
  )
  assert_true(entry.settled && entry.closed && entry.original.val is None)
  assert_eq(entry.usage().live_reservations, 0)
  assert_eq(entry.usage().reserved_retention_bytes, 0L)
  assert_eq(entry.usage().reserved_execution_bytes, 0L)
  assert_eq(entry.usage().attempts, 0)
  assert_eq(entry.usage().reserved_attempts, 0)
  assert_eq(entry.usage().transferred_bytes, 0L)
  assert_true(entry.close_after_original_return())
  eligible &&
  copy_refused &&
  original_unchanged &&
  original_taken &&
  original_reuse_refused &&
  copied_reuse_refused &&
  same_control &&
  finished
}

///|
// Same selected provider and original components as the existing pair and
// retained-execution diagnostics. This is not a normal installed profile.
fn nonmodel_physical_entry_case(
  claimed : Bool,
  retained_frame~ : Bool = false,
  constructing~ : Bool = false,
  whole_read_frame~ : Bool = false,
  in_process~ : Bool = false,
  prepared_body~ : Bool = false,
  prepared_refusal~ : Bool = false,
  prepared_backing~ : Bool = false,
  publication~ : Bool = false,
  publication_window~ : Int32 = 0,
) -> Unit raise {
  let root = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap()
  let sqlite_path = @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").unwrap()
  let page = domain_page_bytes()
  // Direct arena preparation adds the two constructor/grow state words;
  // its actual shallow copy retains those same two words as DATA.
  // H36/R44/S81 includes both original and shallow copy's new private
  // dedicated-capacity variants. The distinct prepared case adds a finite
  // test-owned 4096-byte call frame; it is not an ordinary caller quote.
  let read_entry_bytes = 36L * 16L +
    44L * 8L +
    81L * 8L +
    (if prepared_body { 4096L } else { 0L })
  assert_eq(read_entry_bytes, 1576L + (if prepared_body { 4096L } else { 0L }))
  // Successful direct enter-after-C plus leave-before-C: H8/R4/S10.
  // This reservation remains open until actual business C retirement.
  let control_bytes = 8L * 16L + 4L * 8L + 10L * 8L
  assert_eq(control_bytes, 240L)
  // Compose the existing pair and retained-execution outer control baselines,
  // plus the complete claimed-entry close frontier H33/R14/S79. These are
  // distinct owners, not unexplained spare business capacity. The subset used
  // here has no Client operation projection; the full frontier is conservative.
  let outer_entry_bytes = 33L * 16L + 14L * 8L + 79L * 8L
  assert_eq(outer_entry_bytes, 1272L)
  let outer_control_bytes = 65536L + 65536L + outer_entry_bytes
  let read_extent = 7168L * page
  let sqlite_extent = 64L * page
  let business_extent = 64L * page
  let read_limits : @resources.LedgerLimits = {
    planning_work: 2,
    attempts: 2,
    holdings: 2,
    transfer_bytes: 3L,
    // This distinct case adds exactly one 32B simultaneous frame to its
    // declared child allowance. Root limits, backing extents, attempts and
    // both existing case declarations remain unchanged.
    retained_bytes: 32L * page +
    read_entry_bytes +
    (if retained_frame { 32L } else { 0L }),
    execution_bytes: 6144L * page,
  }
  let sqlite_limits : @resources.LedgerLimits = {
    planning_work: 2,
    attempts: 2,
    holdings: 1,
    transfer_bytes: 3L,
    retained_bytes: 0L,
    execution_bytes: 48L * page,
  }
  let business_limits : @resources.LedgerLimits = {
    planning_work: 8,
    // This case exercises only byte control, nominal take and original
    // retirement. Imported admission/current, reserve_capacity and settlement
    // consume no child attempt. No dispatch/send capability is exercised.
    attempts: 0,
    holdings: 2,
    transfer_bytes: 4096L,
    // This distinct constructor case admits its real current/backing/resize
    // frame plus the retained String; original take-only cases stay unchanged.
    retained_bytes: if constructing || prepared_body {
      16L * page
    } else {
      page
    },
    execution_bytes: 32L * page,
  }
  // The SAME root pays one reserved backing attempt plus one provisioning
  // attempt per domain, in addition to each child's delegated allowance.
  // Three domains with the former business allowance of four required twelve,
  // not eight. Keep the root fixed and delegate only what this case uses.
  let root_attempts = 8
  let backing_attempts = 1
  let domain_provisioning_attempts = 3
  assert_eq(
    backing_attempts +
    domain_provisioning_attempts +
    read_limits.attempts +
    sqlite_limits.attempts +
    business_limits.attempts,
    root_attempts,
  )
  let read_necessary = @bootstrap.execution_domain_necessary_bytes(
    read_extent,
    read_limits.retained_bytes + read_limits.execution_bytes,
  )
  let sqlite_necessary = @bootstrap.execution_domain_necessary_bytes(
    sqlite_extent,
    sqlite_limits.retained_bytes + sqlite_limits.execution_bytes,
  )
  let business_necessary = @bootstrap.execution_domain_necessary_bytes(
    business_extent,
    business_limits.retained_bytes + business_limits.execution_bytes,
  )
  let backing_control = @bootstrap.command_backing_control_necessary_bytes(
    8192L * page,
  ).unwrap()
  assert_true(read_necessary > 0L && read_necessary <= read_extent)
  assert_true(sqlite_necessary > 0L && sqlite_necessary <= sqlite_extent)
  assert_true(business_necessary > 0L && business_necessary <= business_extent)
  assert_true(
    backing_control + read_extent + sqlite_extent + business_extent <=
    8192L * page,
  )
  let descriptor = process_test_open(@utf8.encode(root + "/backing\u{0}"), 2)
  assert_true(descriptor >= 0)
  let host = prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    8192L * page,
    {
      planning_work: 20,
      attempts: root_attempts,
      holdings: 8,
      transfer_bytes: 65536L,
      retained_bytes: 0L,
      execution_bytes: 8192L * page,
    },
    outer_control_bytes,
  ).retained_execution_value("eligible entry: Host")
  if in_process {
    host
    .acquire()
    .retained_execution_value("eligible entry: in-process backing")
  } else {
    host.acquire_fd(descriptor).retained_execution_value("eligible entry: FD")
  }
  let backing = host.borrow_backing().unwrap()
  host.enter_backing_borrow_scope(backing).unwrap()
  let read_acquired = if in_process {
    host.prepare_domain_in_process(backing, read_extent, read_limits)
  } else {
    host.prepare_domain(backing, descriptor, read_extent, read_limits)
  }
  let read_domain = match read_acquired.unwrap() {
    PreparedDomain(value) => value
    PendingDomain(_, issue) => raise EligibleEntryDomainFailure("Read", issue)
  }
  host.transfer_domain(read_domain).unwrap()
  let sqlite_acquired = if in_process {
    host.prepare_domain_in_process(backing, sqlite_extent, sqlite_limits)
  } else {
    host.prepare_domain(backing, descriptor, sqlite_extent, sqlite_limits)
  }
  let sqlite_domain = match sqlite_acquired.unwrap() {
    PreparedDomain(value) => value
    PendingDomain(_, issue) => raise EligibleEntryDomainFailure("SQLite", issue)
  }
  host.transfer_domain(sqlite_domain).unwrap()
  let business_acquired = if in_process {
    host.prepare_domain_in_process(backing, business_extent, business_limits)
  } else {
    host.prepare_domain(backing, descriptor, business_extent, business_limits)
  }
  let business_domain = match business_acquired.unwrap() {
    PreparedDomain(value) => value
    PendingDomain(_, issue) =>
      raise EligibleEntryDomainFailure("business", issue)
  }
  host.transfer_domain(business_domain).unwrap()
  host.leave_backing_borrow_scope(backing).unwrap()
  host.return_backing_borrow(backing).unwrap()
  host.prepare_domain_read(read_domain).unwrap()
  host.prepare_domain_read(sqlite_domain).unwrap()
  if publication_window > 0 || prepared_backing {
    host
    .prepare_domain_read(
      business_domain,
      execution_ceiling=business_limits.retained_bytes +
        business_limits.execution_bytes,
    )
    .retained_execution_value("publication window: prepare business Read")
  } else {
    host.prepare_domain_read(business_domain).unwrap()
  }
  let input = Ref(71)
  let mut initial : @resources.BackedPreparationAdmission[Ref[Int32]]? = None
  let execution = if prepared_body {
    match
      host
      .prepare_domain_retained_request_execution(business_domain, input, {
        bootstrap_retained: 4096L,
        bootstrap_execution: 4096L,
      })
      .retained_execution_value("prepared entry: original Request execution") {
      ReadyRequestExecution(value, original) => {
        initial = Some(original)
        value
      }
      PendingRequestExecution(_, _) => fail("prepared entry: Request pending")
    }
  } else {
    match host.prepare_domain_retained_execution(business_domain).unwrap() {
      ReadyRetainedExecution(value) => value
      PendingRetainedExecution(_, _) =>
        fail("eligible entry: original execution pending")
    }
  }
  let read = match
    host
    .prepare_domain_original_read(read_domain, {
      bootstrap_retained: 16L * page,
      bootstrap_execution: 16L * page,
      workspace_execution: 4096L * page,
      read_retained: 16L * page + read_entry_bytes,
      read_execution: 1024L * page + read_entry_bytes,
    })
    .unwrap() {
    ReadyOriginalRead(value) => value
    PendingOriginalRead(_, _) => fail("eligible entry: original Read pending")
  }
  let sqlite = match
    host
    .prepare_sqlite_library(sqlite_domain, sqlite_path, 32L * page, 128)
    .unwrap() {
    ReadySqlite(value) => value
    PendingSqlite(_, _) => fail("eligible entry: original SQLite pending")
  }
  let pair = host.bind_local_host_resources(read, sqlite).unwrap()
  let consumer = host
    .prepare_domain_original_read_consumer(
      read,
      (if whole_read_frame { page } else { 16L * page }) + read_entry_bytes,
      1024L * page + read_entry_bytes,
    )
    .unwrap()
  let proved = if publication_window > 0 && initial is Some(original) {
    nonmodel_publication_window_original_work(
      host, pair, read, execution, original, input, publication_window,
    )
  } else if initial is Some(original) {
    nonmodel_prepared_original_work(
      host,
      pair,
      read,
      execution,
      original,
      input,
      refuse=prepared_refusal,
      check_backing=prepared_backing,
    )
  } else if in_process {
    nonmodel_fixed_original_work(host, pair, read, execution)
  } else if constructing {
    nonmodel_constructor_original_work(host, pair, read, execution)
  } else if publication {
    nonmodel_publication_original_work(
      host, pair, read, execution, control_bytes,
    )
  } else if claimed {
    nonmodel_eligible_original_work(host, pair, read, execution, control_bytes)
  } else {
    nonmodel_unclaimed_original_work(
      host,
      pair,
      read,
      execution,
      control_bytes,
      retained_frame~,
      whole_read_frame~,
    )
  }
  assert_true(consumer.scope == ConsumerScopeLeft)
  // The distinct business owner must retire its real loan before the Read
  // pair. This helper has already dropped its Read-created entry and copy.
  host.close_domain_after_owner_ack(business_domain).unwrap()
  host.close_local_host_resources(pair).unwrap()
  assert_true(pair.closed && read.closed && sqlite.closed)
  host.close_domain_after_owner_ack(read_domain).unwrap()
  host.close_domain_after_owner_ack(sqlite_domain).unwrap()
  host.try_close().unwrap()
  assert_eq(process_test_close(descriptor), 0)
  assert_true(proved)
}

///|
fn nonmodel_unclaimed_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  control_bytes : Int64,
  retained_frame~ : Bool = false,
  whole_read_frame~ : Bool = false,
) -> Bool raise {
  host.enter_local_host_phase(pair, HostRead).unwrap()
  if whole_read_frame {
    let before_retained = read.funded_retained_bytes
    let before_execution = read.funded_execution_bytes
    let consumer = read.consumer.unwrap()
    // A previously acquired temporary peak already reaches the fixed child
    // ceiling. The actual coheld frame belongs beside the original baseline,
    // not beside another copy of that retired peak. Preserve the same token.
    assert_true(consumer.initial_retained_bytes + 32L < before_retained)
    host.prepare_domain_original_read_construction(read, 32L, 32L, 32L).unwrap()
    assert_eq(read.funded_retained_bytes, before_retained)
    // This fixture has no earlier execution peak, so its real new 32B call
    // frame still grows execution. Retention alone must not copy the old peak.
    assert_eq(read.funded_execution_bytes, before_execution + 32L)
  }
  if retained_frame {
    let before_retained = read.funded_retained_bytes
    let before_execution = read.funded_execution_bytes
    // One additional fixed H1/S2 frame, alongside existing paid backing.
    host
    .prepare_domain_original_read_retained_construction(read, 32L, 32L, 32L)
    .unwrap()
    assert_eq(read.funded_retained_bytes, before_retained + 32L)
    assert_eq(read.funded_execution_bytes, before_execution + 32L)
  }
  let entry = match
    host.prepare_domain_nonmodel_work_entry(
      pair, read, execution, control_bytes, control_bytes,
    ) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    _ => fail("Expected original unclaimed entry")
  }
  let copied = { ..entry, }
  assert_false(entry.claimed || entry.finished)
  assert_true(entry.owns_only_control())
  // Neither a copied carrier nor an active C scope may acknowledge retirement.
  assert_false(copied.close_after_original_return())
  assert_false(entry.close_after_original_return())
  host.leave_local_host_phase(pair).unwrap()
  assert_false(copied.close_after_original_return())
  // No business borrower was entered. The actual original C retirement and
  // exact reservation settlement remain required; no claimed flag is forged.
  assert_true(entry.close_after_original_return())
  assert_true(
    execution.physical_retired && execution.closed && execution.reported,
  )
  assert_true(entry.settled && entry.closed && entry.original.val is None)
  assert_eq(entry.usage().live_reservations, 0)
  assert_eq(entry.usage().attempts, 0)
  assert_eq(entry.usage().transferred_bytes, 0L)
  assert_true(entry.close_after_original_return())
  true
}

///|
test "eligible copied entry refuses while the same original takes once and physically retires" {
  nonmodel_physical_entry_case(true)
}

///|
test "unclaimed original entry retires only after actual parent scope return" {
  nonmodel_physical_entry_case(false)
}

///|
// Exercise real original scope transitions, not a Bool standing in for Read
// custody. Only scalar observations leave the funded business scope.
fn nonmodel_publication_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  control_bytes : Int64,
) -> Bool raise {
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let entry = match
    host.prepare_domain_nonmodel_work_entry(
      pair, read, execution, control_bytes, control_bytes,
    ) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    _ => fail("publication entry preparation refused")
  }
  let copy = { ..entry, }
  let unclaimed_refused = !entry.matches_publication_scope()
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  let claimed = entry.take_entered_ledger(
      execution, control_bytes, control_bytes,
    )
    is Some(_)
  let business_current = entry.matches_publication_scope() &&
    entry.matches_business_scope(false)
  let copy_business_refused = !copy.matches_publication_scope()
  host.leave_domain_retained_execution(execution).unwrap()
  let unentered_refused = !entry.matches_publication_scope()
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let original_read_current = entry.matches_publication_scope()
  let execution_still_refused = !entry.matches_business_scope(false)
  let copy_read_refused = !copy.matches_publication_scope()
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  let reentered_current = entry.matches_publication_scope()
  let finished = entry.finish_business_cleanup()
  host.leave_domain_retained_execution(execution).unwrap()
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let finished_read_refused = !entry.matches_publication_scope()
  host.leave_local_host_phase(pair).unwrap()
  assert_true(entry.close_after_original_return())
  assert_true(execution.physical_retired && execution.closed && entry.closed)
  assert_false(entry.matches_publication_scope())
  assert_eq(entry.usage().live_reservations, 0)
  assert_true(unclaimed_refused && claimed && business_current)
  assert_true(copy_business_refused && unentered_refused)
  // This is the former service authorization refusal after the caller return.
  assert_true(original_read_current)
  assert_true(execution_still_refused && copy_read_refused)
  assert_true(reentered_current && finished && finished_read_refused)
  true
}

///|
test "publication current follows SAME claimed original Read without enabling business work" {
  nonmodel_physical_entry_case(true, publication=true)
}

///|
test "simultaneous Read frame preserves prior backing through original retirement" {
  nonmodel_physical_entry_case(false, retained_frame=true)
}

///|
// Business payload is scoped inside this helper, so its original String has
// dropped before the outer owner attempts actual context retirement.
fn nonmodel_constructor_phases(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  entry : InstalledArenaNonModelWorkEntry,
) -> Bool raise {
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  entry.prepare_constructor_in_entered_scope(8192L, 32768L, 256L).unwrap()
  // Actual fixed UTF16 payload:64 units+terminator/header fits the independent
  // 256B placement, unrelated to either logical byte reservation dimension.
  let held = String::make(64, 'x')
  let first = entry.constructor_scope_for(host, pair, read)
  host.leave_domain_retained_execution(execution).unwrap()
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let cancel_refused = !entry.cancel_unclaimed_in_original_read()
  entry.grow_in_original_read(12288L, 49152L).unwrap()
  let token_same = entry.owns_only_control() &&
    entry.usage().live_reservations == 1
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  entry.prepare_constructor_in_entered_scope(16384L, 65536L, 256L).unwrap()
  let second = entry.constructor_scope_for(host, pair, read) &&
    held.length() == 64 &&
    held[0] == 'x'
  let ledger = entry.take_entered_ledger(execution, 16384L, 65536L).unwrap()
  let same = physical_equal(ledger, execution.ledger.unwrap()) &&
    entry.usage().attempts == 0 &&
    entry.usage().holdings == 0 &&
    entry.usage().transferred_bytes == 0L
  let child = @resources.reserve_capacity(ledger, 1024L, 1024L).unwrap()
  let before_growth = entry.usage()
  let copied = { ..entry, }
  assert_true(
    copied.prepare_constructor_in_entered_scope(
      20480L,
      73728L,
      512L,
      entered_ledger=Some(ledger),
    )
    is Err(Unavailable),
  )
  let foreign = @resources.create_ledger({
    planning_work: 0,
    attempts: 0,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: 32768L,
    execution_bytes: 131072L,
  }).unwrap()
  assert_true(
    entry.prepare_constructor_in_entered_scope(
      20480L,
      73728L,
      512L,
      entered_ledger=Some(foreign),
    )
    is Err(Unavailable),
  )
  assert_true(
    entry.prepare_constructor_in_entered_scope(20480L, 73728L, 512L)
    is Err(Unavailable),
  )
  assert_eq(entry.usage(), before_growth)
  entry
  .prepare_constructor_in_entered_scope(
    20480L,
    73728L,
    512L,
    entered_ledger=Some(ledger),
  )
  .unwrap()
  assert_eq(entry.usage().live_reservations, before_growth.live_reservations)
  assert_eq(entry.usage().attempts, before_growth.attempts)
  assert_eq(entry.usage().transferred_bytes, before_growth.transferred_bytes)
  assert_eq(entry.retained_bytes, 20480L)
  assert_eq(entry.execution_bytes, 73728L)
  @resources.settle_capacity(ledger, child).unwrap()
  let finished = entry.finish_business_cleanup()
  host.leave_domain_retained_execution(execution).unwrap()
  first && second && token_same && cancel_refused && same && finished
}

///|
fn nonmodel_constructor_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
) -> Bool raise {
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let entry = match
    host.prepare_domain_nonmodel_work_entry(pair, read, execution, 4096L, 8192L) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    _ => fail("constructor original entry")
  }
  entry.grow_in_original_read(8192L, 32768L).unwrap()
  let proved = nonmodel_constructor_phases(host, pair, read, execution, entry)
  // Actual context retirement/settlement after all returned payload aliases
  // dropped, not a manually changed field or a synthetic cleanup receipt.
  assert_true(entry.close_after_original_return())
  assert_true(
    execution.physical_retired && execution.reported && execution.closed,
  )
  let usage = entry.usage()
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.attempts, 0)
  assert_eq(usage.transferred_bytes, 0L)
  proved
}

///|
test "same original constructor backing grows across Read and business before one IO borrow" {
  nonmodel_physical_entry_case(true, constructing=true)
}

///|
test "whole Read frame preserves an already funded high water without duplicate retention" {
  nonmodel_physical_entry_case(false, whole_read_frame=true)
}

///|
// Hold the original payload across a parked business scope. Admission must
// refuse a constructor in either the wrong Read or above its fixed limit.
fn nonmodel_fixed_constructor_phases(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  entry : InstalledArenaNonModelWorkEntry,
) -> Bool raise {
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  entry.prepare_constructor_in_entered_scope(8192L, 32768L, 256L).unwrap()
  let held = String::make(64, 'x')
  let physical_before = host.observe_domain_inventory(execution.domain).unwrap()
  host.leave_domain_retained_execution(execution).unwrap()
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let before = entry.usage()
  assert_true(
    entry.prepare_constructor_in_entered_scope(131072L, 262144L, 256L)
    is Err(Unavailable),
  )
  assert_eq(entry.usage(), before)
  assert_eq(entry.retained_bytes, 8192L)
  assert_eq(entry.execution_bytes, 32768L)
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  let invalid_retention = 16L * domain_page_bytes() + 1L
  assert_true(
    entry.prepare_constructor_in_entered_scope(invalid_retention, 262144L, 256L)
    is Err(
      Domain(
        @bootstrap.Accounting(@resources.Resource(@resources.RetentionLimit)),
      ),
    ),
  )
  assert_eq(entry.usage(), before)
  match entry.prepare_constructor_in_entered_scope(131072L, 262144L, 256L) {
    Ok(_) => ()
    Err(Unavailable) => fail("fixed original constructor unavailable")
    Err(Resource(issue)) =>
      fail("fixed original constructor resource: " + @debug.to_string(issue))
    Err(Domain(issue)) =>
      raise EligibleEntryDomainFailure("fixed constructor", issue)
  }
  let same_scope = entry.constructor_scope_for(host, pair, read)
  assert_eq(
    host.observe_domain_inventory(execution.domain).unwrap().capacity_bytes,
    physical_before.capacity_bytes,
  )
  let ledger = entry.take_entered_ledger(execution, 131072L, 262144L).unwrap()
  let proved = same_scope &&
    physical_equal(ledger, execution.ledger.unwrap()) &&
    held.length() == 64 &&
    held[0] == 'x' &&
    entry.usage().live_reservations == before.live_reservations &&
    entry.usage().attempts == before.attempts &&
    entry.usage().transferred_bytes == before.transferred_bytes
  let finished = entry.finish_business_cleanup()
  host.leave_domain_retained_execution(execution).unwrap()
  proved && finished
}

///|
fn nonmodel_fixed_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
) -> Bool raise {
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let entry = match
    host.prepare_domain_nonmodel_work_entry(pair, read, execution, 4096L, 8192L) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    _ => fail("fixed original entry")
  }
  let proved = nonmodel_fixed_constructor_phases(
    host, pair, read, execution, entry,
  )
  assert_true(entry.close_after_original_return())
  assert_true(
    execution.physical_retired && execution.reported && execution.closed,
  )
  assert_eq(entry.usage().live_reservations, 0)
  assert_eq(entry.usage().reserved_retention_bytes, 0L)
  assert_eq(entry.usage().reserved_execution_bytes, 0L)
  proved
}

///|
test "fixed application checks the original constructor scope and limit before updating its debit" {
  nonmodel_physical_entry_case(true, constructing=true, in_process=true)
}

///|
// Real Native backing/Request/body/entry handoff. This Ref body and fixed
// 240-byte Work DATA are component-only; no Source IO, Account, Journal,
// business Run, publication or ordinary execution is asserted by this case.
fn nonmodel_prepared_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  initial : @resources.BackedPreparationAdmission[Ref[Int32]],
  input : Ref[Int32],
  refuse~ : Bool = false,
  check_backing~ : Bool = false,
) -> Bool raise {
  let ledger = @resources.start_backed_preparation_admission(initial, input).unwrap()
  let page = domain_page_bytes()
  let preparation_bytes = if check_backing { page } else { 16384L }
  let body_bytes = if check_backing { page } else { 4096L }
  let capacity : @resources.PreparationCapacity[Ref[Int32], Ref[Int32]] = @resources.reserve_preparation_capacity_inventory(
    ledger,
    input,
    preparation_bytes,
    preparation_bytes,
    max_borrowers=4,
  ).unwrap()
  let body = Ref(73)
  @resources.complete_preparation_capacity(
    capacity, input, body, body_bytes, body_bytes,
  ).unwrap()
  let (original, same, retirement, holder) = @resources.adopt_backed_preparation_admission(
    initial, input, capacity, body,
  ).unwrap()
  assert_true(physical_equal(ledger, same))
  let admission = @resources.backed_prepared_run_admission(original)
  let before = @resources.ledger_usage(ledger)
  let work_bytes = if refuse {
    1048576L
  } else if check_backing {
    4L * page
  } else {
    240L
  }
  if check_backing {
    host.enter_local_host_phase(pair, HostRead).unwrap()
    assert_true(
      host.prepare_domain_nonmodel_prepared_work_backing(
        execution, admission, body, work_bytes, work_bytes,
      )
      is Err(Domain(@bootstrap.Bootstrap(@bootstrap.ReadersPending))),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    host.leave_local_host_phase(pair).unwrap()
    host.enter_domain_retained_execution(execution).unwrap()
    let physical_before = host
      .observe_domain_inventory(execution.domain)
      .unwrap().capacity_bytes
    host
    .prepare_domain_nonmodel_prepared_work_backing(
      execution, admission, body, work_bytes, work_bytes,
    )
    .unwrap()
    // Preflight verifies the fixed scope without changing the original body,
    // reservation, or selection before the Journal's canonical debit.
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_eq(
      @resources.prepared_run_native_capacity(admission, body, ledger).unwrap(),
      (body_bytes, body_bytes),
    )
    assert_false(execution.nonmodel_prepared_work_selected)
    assert_eq(
      host.observe_domain_inventory(execution.domain).unwrap().capacity_bytes,
      physical_before,
    )
    host.leave_domain_retained_execution(execution).unwrap()
  }
  host.enter_local_host_phase(pair, HostRead).unwrap()
  let entry = match
    host.prepare_domain_nonmodel_prepared_work_entry(
      pair, read, execution, admission, body, work_bytes, work_bytes,
    ) {
    Some(Ok(ReadyNonModelWorkEntry(value))) if !refuse => value
    Some(Ok(PendingNonModelWorkEntry(value))) if refuse => value
    _ => fail("prepared entry: unexpected original acquisition")
  }
  let copy = { ..entry, }
  assert_false(copy.is_original())
  assert_false(entry.owns_only_control())
  assert_false(entry.settled)
  assert_true(
    host.prepare_domain_nonmodel_prepared_work_entry(
      pair, read, execution, admission, body, 240L, 240L,
    )
    is Some(Err(Unavailable)),
  )
  if refuse {
    let primary = entry.prepared_capacity_failure().unwrap()
    assert_true(primary is @resources.Resource(@resources.RetentionLimit))
    assert_true(
      entry.control is FailedPreparedNonModelWorkCapacity(original) &&
      original == primary,
    )
    assert_true(copy.prepared_capacity_failure() is None)
    assert_true(entry.finished && !entry.claimed && !entry.settled)
    let failed = @resources.ledger_usage(ledger)
    assert_eq(failed.live_reservations, before.live_reservations)
    assert_eq(failed.reserved_retention_bytes, before.reserved_retention_bytes)
    assert_eq(failed.reserved_execution_bytes, before.reserved_execution_bytes)
    assert_false(copy.cancel_unclaimed_in_original_read())
    assert_true(entry.cancel_unclaimed_in_original_read())
    assert_true(entry.prepared_capacity_failure() is None)
    // Clearing the entry after its original cleanup cannot erase the retained
    // typed primary. No extra debit, attempt or retry was created.
    assert_true(primary is @resources.Resource(@resources.RetentionLimit))
    assert_eq(@resources.ledger_usage(ledger), failed)
    assert_true(
      host.prepare_domain_nonmodel_prepared_work_entry(
        pair, read, execution, admission, body, 240L, 240L,
      )
      is Some(Err(Unavailable)),
    )
    host.leave_local_host_phase(pair).unwrap()
    assert_false(@resources.retire_transferred_preparation(retirement).unwrap())
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    assert_true(@resources.release_backed_preparation_holder(original).unwrap())
    assert_true(@resources.retire_transferred_preparation(retirement).unwrap())
    host.close_domain_retained_execution(execution).unwrap()
    @resources.cleanup_backed_prepared_run_admission(original).unwrap()
    return true
  }
  assert_true(entry.prepared_capacity_failure() is None)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(
    after.reserved_retention_bytes,
    before.reserved_retention_bytes + work_bytes,
  )
  assert_eq(
    after.reserved_execution_bytes,
    before.reserved_execution_bytes + work_bytes,
  )
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.planning_work, before.planning_work)
  host.leave_local_host_phase(pair).unwrap()
  host.enter_domain_retained_execution(execution).unwrap()
  assert_true(
    copy.take_entered_ledger(execution, work_bytes, work_bytes) is None,
  )
  assert_true(
    entry.take_entered_ledger(execution, work_bytes, work_bytes) is Some(actual) &&
    physical_equal(actual, ledger),
  )
  assert_true(
    entry.take_entered_ledger(execution, work_bytes, work_bytes) is None,
  )
  assert_true(entry.matches_business_scope(false))
  assert_true(entry.finish_business_cleanup())
  // Logical completion cuts its heavy original binding, never settles the
  // parent's debit or claims that a live Native context has physically closed.
  assert_true(entry.control is RetiredPreparedNonModelWorkCapacity)
  assert_false(entry.close_after_original_return())
  assert_eq(
    @resources.ledger_usage(ledger).live_reservations,
    before.live_reservations,
  )
  host.leave_domain_retained_execution(execution).unwrap()
  assert_false(@resources.retire_transferred_preparation(retirement).unwrap())
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  assert_true(@resources.release_backed_preparation_holder(original).unwrap())
  assert_true(@resources.retire_transferred_preparation(retirement).unwrap())
  host.close_domain_retained_execution(execution).unwrap()
  @resources.cleanup_backed_prepared_run_admission(original).unwrap()
  assert_true(entry.close_after_original_return())
  assert_true(entry.close_after_original_return())
  assert_false(entry.settled)
  assert_false(copy.close_after_original_return())
  true
}

///|
test "prepared Native Work borrows SAME body and leaves physical retirement to original Request" {
  nonmodel_physical_entry_case(true, prepared_body=true)
}

///|
test "refused prepared Native Work keeps original debit and cannot reissue its entry" {
  nonmodel_physical_entry_case(true, prepared_body=true, prepared_refusal=true)
}

///|
test "prepared Native Work checks fixed backing in business before its original Journal reservation" {
  nonmodel_physical_entry_case(
    true,
    in_process=true,
    prepared_body=true,
    prepared_backing=true,
  )
}

///|
// Actual prepared-body publication reserve under the same claimed entry.
// Mode 1 stays inside the fixed bound, mode 2 exceeds that bound after
// return to Journal Read, and mode 3 checks the same demand before the return.
fn nonmodel_publication_window_original_work(
  host : InstalledArenaHost,
  pair : InstalledArenaLocalHostResources,
  read : InstalledArenaOriginalRead,
  execution : InstalledArenaRetainedExecution,
  initial : @resources.BackedPreparationAdmission[Ref[Int32]],
  input : Ref[Int32],
  mode : Int32,
) -> Bool raise {
  let page = domain_page_bytes()
  let ledger = @resources.start_backed_preparation_admission(initial, input).retained_execution_value(
    "publication window stage 1",
  )
  // All Request/body/census controls are constructed in the original outer
  // control lifetime. Only the fixed Work below is constructed in Journal Read.
  let capacity : @resources.PreparationCapacity[Ref[Int32], Ref[Int32]] = @resources.reserve_preparation_capacity_inventory(
    ledger,
    input,
    page,
    page,
    max_borrowers=4,
  ).retained_execution_value("publication window stage 2")
  let body = Ref(79)
  @resources.complete_preparation_capacity(capacity, input, body, page, page).retained_execution_value(
    "publication window stage 3",
  )
  let (original, same, retirement, holder) = @resources.adopt_backed_preparation_admission(
    initial, input, capacity, body,
  ).retained_execution_value("publication window stage 4")
  assert_true(physical_equal(same, ledger))
  let admission = @resources.backed_prepared_run_admission(original)
  let work_bytes = 4096L
  let retained = match mode {
    1 => page + work_bytes
    2 => 16L * page + 1L
    _ => 4L * page + work_bytes
  }
  let working = (if mode == 1 { page } else { 8L * page }) + work_bytes
  if mode == 3 {
    let usage = @resources.ledger_usage(ledger)
    host.enter_domain_retained_execution(execution).unwrap()
    let (body_retained, body_working) = @resources.prepared_run_native_capacity(
      admission, body, ledger,
    ).unwrap()
    assert_eq((body_retained, body_working), (page, page))
    // Preflight takes additional bytes. Publication takes the full totals,
    // including these same already-held body bytes.
    host
    .prepare_domain_nonmodel_prepared_work_backing(
      execution,
      admission,
      body,
      retained - body_retained,
      working - body_working,
    )
    .retained_execution_value("publication window: preflight")
    assert_eq(@resources.ledger_usage(ledger), usage)
    host.leave_domain_retained_execution(execution).unwrap()
  }
  host
  .enter_local_host_phase(pair, HostRead)
  .retained_execution_value("publication window stage 5")
  let entry = match
    host.prepare_domain_nonmodel_prepared_work_entry(
      pair, read, execution, admission, body, work_bytes, work_bytes,
    ) {
    Some(Ok(ReadyNonModelWorkEntry(value))) => value
    _ => fail("publication window: original prepared entry refused")
  }
  host
  .leave_local_host_phase(pair)
  .retained_execution_value("publication window stage 6")
  host
  .enter_domain_retained_execution(execution)
  .retained_execution_value("publication window stage 7")
  assert_true(
    entry.take_entered_ledger(execution, work_bytes, work_bytes) is Some(actual) &&
    physical_equal(actual, ledger),
  )
  let physical_before = host
    .observe_domain_inventory(execution.domain)
    .retained_execution_value(
      "publication window: entered inventory before handoff",
    ).capacity_bytes
  host
  .leave_domain_retained_execution(execution)
  .retained_execution_value("publication window stage 11")
  host
  .enter_local_host_phase(pair, HostRead)
  .retained_execution_value("publication window stage 12")
  assert_true(entry.matches_publication_scope())
  assert_false(entry.matches_business_scope(false))
  // The actual current context belongs to Journal Read. The business Read
  // remains a genuine current original, but is physically unentered here.
  let domain = execution.domain
  assert_true(host.require_domain_read_current(domain) is Ok(_))
  assert_true(
    domain.backing.require_backed_read_context_entered(
      host,
      domain.domain.unwrap(),
      domain,
    )
    is Err(@bootstrap.Bootstrap(@bootstrap.Physical(_))),
  )
  let before = @resources.ledger_usage(ledger)
  let selected = @resources.reserve_preparation_publication_phase(
    holder, body, retained, working,
  )
  if mode == 2 {
    assert_true(selected is Err(Resource(@resources.RetentionLimit)))
    assert_eq(@resources.ledger_usage(ledger), before)
  } else {
    assert_true(selected is Ok(_))
    assert_eq(
      @resources.ledger_usage(ledger).reserved_retention_bytes,
      retained,
    )
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, working)
  }
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(ledger).transferred_bytes,
    before.transferred_bytes,
  )
  assert_true(entry.matches_publication_scope())
  // The original Native window_issue is private to its physical owner. This
  // fixture does not synthesize it or add an inspection API. Its public exact
  // entered/current observations above remain separate from Resource17.
  host
  .leave_local_host_phase(pair)
  .retained_execution_value("publication window stage 15")
  host
  .enter_domain_retained_execution(execution)
  .retained_execution_value("publication window stage 16")
  assert_eq(
    host
    .observe_domain_inventory(domain)
    .retained_execution_value(
      "publication window: entered inventory after handoff",
    ).capacity_bytes,
    physical_before,
  )
  assert_true(entry.finish_business_cleanup())
  host
  .leave_domain_retained_execution(execution)
  .retained_execution_value("publication window stage 17")
  assert_false(entry.close_after_original_return())
  assert_false(
    @resources.retire_transferred_preparation(retirement).retained_execution_value(
      "publication window stage 18",
    ),
  )
  assert_false(
    @resources.return_preparation_body_borrow(holder).retained_execution_value(
      "publication window stage 19",
    ),
  )
  assert_true(
    @resources.release_backed_preparation_holder(original).retained_execution_value(
      "publication window stage 20",
    ),
  )
  assert_true(
    @resources.retire_transferred_preparation(retirement).retained_execution_value(
      "publication window stage 21",
    ),
  )
  // Only the actual physical owner can close the same execution and admit
  // final Resource cleanup. Logical holder return is never that ACK.
  host
  .close_domain_retained_execution(execution)
  .retained_execution_value("publication window stage 22")
  @resources.cleanup_backed_prepared_run_admission(original).retained_execution_value(
    "publication window stage 23",
  )
  assert_true(entry.close_after_original_return())
  assert_true(
    execution.physical_retired && execution.reported && execution.closed,
  )
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  true
}

///|
test "publication uses the same fixed bound while business is parked in Journal Read" {
  nonmodel_physical_entry_case(
    true,
    in_process=true,
    prepared_body=true,
    publication_window=1,
  )
}

///|
test "publication refuses one byte above the fixed bound while business is parked in Journal Read" {
  nonmodel_physical_entry_case(
    true,
    in_process=true,
    prepared_body=true,
    publication_window=2,
  )
}

///|
test "publication preflight in business preserves the later Journal Read reservation" {
  nonmodel_physical_entry_case(
    true,
    in_process=true,
    prepared_body=true,
    publication_window=3,
  )
}
