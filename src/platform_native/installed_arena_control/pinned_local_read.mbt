///|
/// One shared-capacity attempt and one provisioning attempt per original
/// child, in addition to each child's own budget.
pub fn installed_local_host_read_attempts() -> (Int32, Int32, Int32) {
  let read = 64
  let journal = 32
  (1 + 1 + read + 1 + journal, read, journal)
}

///|
/// Derive the ordinary installed Read's ledger from the actual startup
/// facilities and the retained preparation policy. The caller supplies only
/// the physical Read extent selected by its environment.
pub fn installed_local_read_budget(
  preparation : @resources.LedgerLimits,
  read_execution : Int64,
) -> (InstalledArenaOriginalReadBudget, @resources.LedgerLimits) {
  let mib = 1048576L
  let budget : InstalledArenaOriginalReadBudget = {
    bootstrap_retained: mib,
    bootstrap_execution: mib,
    workspace_execution: 8L * mib,
    read_retained: 7L * mib,
    read_execution,
  }
  let (_, attempts, _) = installed_local_host_read_attempts()
  let retained = budget.bootstrap_retained + budget.read_retained
  let execution = budget.bootstrap_execution +
    budget.workspace_execution +
    budget.read_execution
  (
    budget,
    {
      planning_work: 512,
      attempts,
      holdings: 32,
      transfer_bytes: 8L * mib,
      retained_bytes: Int64::max(retained, preparation.retained_bytes),
      execution_bytes: Int64::max(execution, preparation.execution_bytes),
    },
  )
}

///|
/// The configured Site and the adopted Read grow within the same Host backing.
/// Keep the original Read ceiling, starting with its already-known entry debit.
pub fn installed_local_site_initial_capacity(
  budget : InstalledArenaOriginalReadBudget,
  reserved : @resources.LedgerLimits,
) -> (Int64, @resources.LedgerLimits) {
  let retained = budget.bootstrap_retained + budget.read_retained
  let execution = budget.bootstrap_execution +
    budget.workspace_execution +
    budget.read_execution
  let site = {
    ..reserved,
    retained_bytes: reserved.retained_bytes - retained,
    execution_bytes: reserved.execution_bytes - execution,
  }
  (retained + execution, site)
}

///|
/// Both Local installations provision the same combined Journal ceiling.
/// Native can reserve part of it for its physical WAL mapping first.
pub fn installed_local_journal_capacity() -> Int64 {
  48L * 1048576L
}

///|
/// The in-process SDK provisions its Request preparation on this Host.
/// Native acquires that execution separately and supplies its backing size.
pub fn installed_local_host_journal_limits(
  host_execution : Int64,
  journal_execution : Int64,
  request_preparation~ : @resources.LedgerLimits? = None,
) -> (@resources.LedgerLimits, @resources.LedgerLimits) {
  let mib = 1048576L
  let (host_attempts, _, journal_attempts) = installed_local_host_read_attempts()
  let host : @resources.LedgerLimits = {
    planning_work: 1024,
    attempts: host_attempts,
    holdings: 64,
    transfer_bytes: 16L * mib,
    retained_bytes: 0L,
    execution_bytes: host_execution,
  }
  let host = match request_preparation {
    None => host
    Some(request) =>
      installed_local_request_host_limits(host, request, host_execution)
  }
  (
    host,
    {
      planning_work: 256,
      attempts: journal_attempts,
      holdings: 16,
      transfer_bytes: 8L * mib,
      retained_bytes: 0L,
      execution_bytes: journal_execution,
    },
  )
}

///|
/// Fund sequential requests on the installed SDK Host using the same number
/// of allowances as the installed Read. Only the cumulative counters grow.
/// Each request still borrows the same single execution extent and limits.
pub fn installed_local_request_host_limits(
  host : @resources.LedgerLimits,
  request : @resources.LedgerLimits,
  host_execution : Int64,
) -> @resources.LedgerLimits {
  let (_, request_scopes, _) = installed_local_host_read_attempts()
  {
    ..host,
    planning_work: host.planning_work + request_scopes * request.planning_work,
    attempts: host.attempts + request_scopes * (1 + request.attempts),
    holdings: host.holdings + request.holdings,
    transfer_bytes: host.transfer_bytes +
    request_scopes.to_int64() * request.transfer_bytes,
    execution_bytes: host_execution,
  }
}

///|
pub(all) struct InstalledArenaPinnedLocalReadProfile {
  host_bytes : Int64
  host_limits : @resources.LedgerLimits
  host_control_bytes : Int64
  journal_wal_bytes : Int64
  read_bytes : Int64
  read_limits : @resources.LedgerLimits
  read_budget : InstalledArenaOriginalReadBudget
  journal_bytes : Int64
  journal_limits : @resources.LedgerLimits
  consumer_retained : Int64
  consumer_execution : Int64
}

///|
pub(all) struct InstalledArenaLocalReadDomainProfile {
  bytes : Int64
  limits : @resources.LedgerLimits
  execution_ceiling : Int64?
}

///|
pub(all) struct InstalledArenaLocalReadResources {
  read : InstalledArenaOriginalRead
  read_domain : InstalledArenaDomain
  journal_domain : InstalledArenaDomain?
}

///|
pub(all) enum InstalledArenaPinnedLocalReadIssue {
  Bootstrap(@bootstrap.NativeBootstrapIssue)
  Domain(@bootstrap.NativeBackedExecutionIssue)
  Read(InstalledArenaOriginalReadIssue)
  Resources(InstalledArenaLocalHostResourcesIssue)
}

///|
/// Retains partial acquisition on behalf of the installed adapter. The
/// registered Host, domains, Read and pair remain their existing owners.
struct InstalledArenaPinnedLocalRead {
  host : InstalledArenaHost
  mut backing : InstalledArenaBackingBorrow?
  mut backing_entered : Bool
  mut read_domain : InstalledArenaDomain?
  mut journal_domain : InstalledArenaDomain?
  mut read : InstalledArenaOriginalRead?
  mut pair : InstalledArenaLocalHostResources?
  mut ready : Bool
}

///|
pub(all) enum InstalledArenaPinnedLocalReadFailure {
  Refused(InstalledArenaPinnedLocalReadIssue)
  CleanupPending(
    InstalledArenaPinnedLocalRead,
    InstalledArenaPinnedLocalReadIssue,
    InstalledArenaPinnedLocalReadIssue,
  )
}

///|
priv suberror PinnedLocalReadStop {
  PinnedLocalReadStop(InstalledArenaPinnedLocalReadIssue)
}

///|
fn[T] pinned_local_read_require(
  result : Result[T, InstalledArenaPinnedLocalReadIssue],
) -> T raise PinnedLocalReadStop {
  match result {
    Ok(value) => value
    Err(issue) => raise PinnedLocalReadStop(issue)
  }
}

///|
/// A failed startup returns an original only if it still needs to be closed.
pub fn open_installed_arena_pinned_local_read(
  source : String,
  recipe : Bytes,
  profile : InstalledArenaPinnedLocalReadProfile,
  grow_in_process_read~ : Bool = false,
) -> Result[InstalledArenaPinnedLocalRead, InstalledArenaPinnedLocalReadFailure] {
  let host = match
    prepare_installed_arena_host(
      source,
      recipe,
      1L,
      profile.host_bytes,
      profile.host_limits,
      profile.host_control_bytes,
      journal_shared_wal_bytes=profile.journal_wal_bytes,
    ) {
    Ok(host) => host
    Err(issue) => return Err(Refused(Bootstrap(issue)))
  }
  let original = InstalledArenaPinnedLocalRead::new(host)
  let read = {
    bytes: profile.read_bytes,
    limits: profile.read_limits,
    execution_ceiling: None,
  }
  let journal = {
    bytes: profile.journal_bytes,
    limits: profile.journal_limits,
    execution_ceiling: None,
  }
  let opened = original
    .acquire_read(
      profile.read_budget,
      read,
      Some(journal),
      grow_in_process_read~,
    )
    .bind(resources => original.bind_pinned_journal(resources, profile))
  match opened {
    Ok(_) => Ok(original)
    Err(primary) =>
      match original.close() {
        Ok(_) => Err(Refused(primary))
        Err(cleanup) => Err(CleanupPending(original, primary, cleanup))
      }
  }
}

///|
pub fn InstalledArenaPinnedLocalRead::new(
  host : InstalledArenaHost,
) -> InstalledArenaPinnedLocalRead {
  {
    host,
    backing: None,
    backing_entered: false,
    read_domain: None,
    journal_domain: None,
    read: None,
    pair: None,
    ready: false,
  }
}

///|
/// Open the original Read and its domains before a storage backend binds the
/// Journal. Callers hold this owner through any partially completed open.
pub fn InstalledArenaPinnedLocalRead::acquire_read(
  self : Self,
  budget : InstalledArenaOriginalReadBudget,
  read_profile : InstalledArenaLocalReadDomainProfile,
  journal_profile : InstalledArenaLocalReadDomainProfile?,
  grow_in_process_read~ : Bool = false,
  observe_domains? : (InstalledArenaHost, InstalledArenaBackingBorrow) -> () -> Unit,
) -> Result[
  InstalledArenaLocalReadResources,
  InstalledArenaPinnedLocalReadIssue,
] {
  let host = self.host
  try {
    pinned_local_read_require(host.acquire().map_err(issue => Bootstrap(issue)))
    let scope = pinned_local_read_require(
      host.borrow_backing().map_err(issue => Bootstrap(issue)),
    )
    self.backing = Some(scope)
    pinned_local_read_require(
      host.enter_backing_borrow_scope(scope).map_err(issue => Bootstrap(issue)),
    )
    self.backing_entered = true
    let observe_end = observe_domains.map(observe => observe(host, scope))
    let read_domain = self.acquire_domain(
      scope,
      read_profile.bytes,
      read_profile.limits,
      is_journal=false,
      grow_in_process_window=grow_in_process_read,
    )
    let journal = match journal_profile {
      Some(profile) =>
        Some(
          (
            self.acquire_domain(
              scope,
              profile.bytes,
              profile.limits,
              is_journal=true,
            ),
            profile.execution_ceiling,
          ),
        )
      None => None
    }
    if observe_end is Some(observe) {
      observe()
    }
    pinned_local_read_require(self.release_backing())
    pinned_local_read_require(
      host
      .prepare_domain_read(
        read_domain,
        execution_ceiling?=read_profile.execution_ceiling,
      )
      .map_err(issue => Domain(issue)),
    )
    if journal is Some((domain, ceiling)) {
      pinned_local_read_require(
        host
        .prepare_domain_read(domain, execution_ceiling?=ceiling)
        .map_err(issue => Domain(issue)),
      )
    }
    let read = match
      pinned_local_read_require(
        host
        .prepare_domain_original_read(read_domain, budget)
        .map_err(issue => Read(issue)),
      ) {
      ReadyOriginalRead(read) => read
      PendingOriginalRead(read, issue) => {
        self.read = Some(read)
        raise PinnedLocalReadStop(Read(issue))
      }
    }
    self.read = Some(read)
    Ok({ read, read_domain, journal_domain: journal.map(item => item.0), })
  } catch {
    PinnedLocalReadStop(issue) => Err(issue)
  }
}

///|
fn InstalledArenaPinnedLocalRead::bind_pinned_journal(
  self : Self,
  resources : InstalledArenaLocalReadResources,
  profile : InstalledArenaPinnedLocalReadProfile,
) -> Result[Unit, InstalledArenaPinnedLocalReadIssue] {
  let host = self.host
  let read = resources.read
  let journal_domain = resources.journal_domain.unwrap()
  try {
    let pair = pinned_local_read_require(
      host
      .bind_local_host_pinned_resources(read, journal_domain)
      .map_err(issue => Resources(issue)),
    )
    self.pair = Some(pair)
    let _ = pinned_local_read_require(
      host
      .prepare_local_host_read_consumer(
        pair,
        profile.consumer_retained,
        Int64::min(
          profile.consumer_execution,
          profile.read_budget.read_execution,
        ),
      )
      .map_err(issue => Resources(issue)),
    )
    self.ready = true
    Ok(())
  } catch {
    PinnedLocalReadStop(issue) => Err(issue)
  }
}

///|
fn InstalledArenaPinnedLocalRead::acquire_domain(
  self : Self,
  scope : InstalledArenaBackingBorrow,
  bytes : Int64,
  limits : @resources.LedgerLimits,
  is_journal~ : Bool,
  grow_in_process_window~ : Bool = false,
) -> InstalledArenaDomain raise PinnedLocalReadStop {
  let (domain, failure) = match
    pinned_local_read_require(
      self.host
      .prepare_domain_in_process(scope, bytes, limits, grow_in_process_window~)
      .map_err(issue => Domain(issue)),
    ) {
    PreparedDomain(domain) => (domain, None)
    PendingDomain(domain, issue) => (domain, Some(issue))
  }
  if is_journal {
    self.journal_domain = Some(domain)
  } else {
    self.read_domain = Some(domain)
  }
  if failure is Some(issue) {
    raise PinnedLocalReadStop(Domain(issue))
  }
  pinned_local_read_require(
    self.host.transfer_domain(domain).map_err(issue => Domain(issue)),
  )
  domain
}

///|
fn InstalledArenaPinnedLocalRead::release_backing(
  self : Self,
) -> Result[Unit, InstalledArenaPinnedLocalReadIssue] {
  guard self.backing is Some(scope) else { return Ok(()) }
  if self.backing_entered {
    match self.host.leave_backing_borrow_scope(scope) {
      Err(issue) => return Err(Bootstrap(issue))
      Ok(_) => self.backing_entered = false
    }
  }
  match self.host.return_backing_borrow(scope) {
    Err(issue) => Err(Bootstrap(issue))
    Ok(_) => {
      self.backing = None
      Ok(())
    }
  }
}

///|
pub fn InstalledArenaPinnedLocalRead::bind_native_sqlite(
  self : Self,
  sqlite : InstalledArenaSqliteLibrary,
) -> Result[
  InstalledArenaLocalHostResources,
  InstalledArenaLocalHostResourcesIssue,
] {
  guard self.read is Some(read) else {
    return Err(Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)))
  }
  self.host
  .bind_local_host_resources(read, sqlite)
  .map(pair => {
    self.pair = Some(pair)
    pair
  })
}

///|
pub fn InstalledArenaPinnedLocalRead::originals(
  self : Self,
) -> (
  InstalledArenaHost,
  InstalledArenaOriginalRead,
  InstalledArenaLocalHostResources,
)? {
  if self.ready && self.read is Some(read) && self.pair is Some(pair) {
    Some((self.host, read, pair))
  } else {
    None
  }
}

///|
/// Return the Read after its Runtime and Journal have acknowledged close.
pub fn InstalledArenaPinnedLocalRead::return_read(
  self : Self,
) -> Result[Unit, InstalledArenaPinnedLocalReadIssue] {
  self.ready = false
  let host = self.host
  try {
    pinned_local_read_require(self.release_backing())
    if self.pair is Some(pair) {
      pinned_local_read_require(
        host.close_local_host_resources(pair).map_err(issue => Resources(issue)),
      )
      self.pair = None
      self.read = None
    } else if self.read is Some(read) {
      pinned_local_read_require(
        host.close_domain_original_read(read).map_err(issue => Read(issue)),
      )
      self.read = None
    }
    Ok(())
  } catch {
    PinnedLocalReadStop(issue) => Err(issue)
  }
}

///|
pub fn InstalledArenaPinnedLocalRead::close(
  self : Self,
) -> Result[Unit, InstalledArenaPinnedLocalReadIssue] {
  self.return_read().bind(_ => self.close_domains())
}

///|
/// Close the domains after the caller retires its returned Read aliases.
pub fn InstalledArenaPinnedLocalRead::close_domains(
  self : Self,
) -> Result[Unit, InstalledArenaPinnedLocalReadIssue] {
  let host = self.host
  try {
    if self.read_domain is Some(domain) {
      pinned_local_read_require(
        host
        .close_domain_after_owner_ack(domain)
        .map_err(issue => Domain(issue)),
      )
      self.read_domain = None
    }
    if self.journal_domain is Some(domain) {
      pinned_local_read_require(
        host
        .close_domain_after_owner_ack(domain)
        .map_err(issue => Domain(issue)),
      )
      self.journal_domain = None
    }
    host.try_close().map_err(issue => Bootstrap(issue))
  } catch {
    PinnedLocalReadStop(issue) => Err(issue)
  }
}
