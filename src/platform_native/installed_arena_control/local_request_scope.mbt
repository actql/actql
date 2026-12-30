///|
pub(all) enum InstalledLocalRequestScopeIssue {
  Host(@bootstrap.NativeBootstrapIssue)
  Domain(@bootstrap.NativeBackedExecutionIssue)
  Execution(InstalledArenaRetainedExecutionIssue)
}

///|
/// Retain the actual execution domain on this request during every partial
/// acquisition. The arena and existing execution object own their resources.
struct InstalledLocalRequestScope[I] {
  host : InstalledArenaHost
  input : I
  mut backing : InstalledArenaBackingBorrow?
  mut backing_entered : Bool
  mut domain : InstalledArenaDomain?
  mut execution : InstalledArenaRetainedExecution?
  mut attempted : Bool
}

///|
pub fn[I] InstalledLocalRequestScope::retained_execution(
  self : Self[I],
) -> InstalledArenaRetainedExecution? {
  self.execution
}

///|
/// Borrow the arena only with the retained execution owned by this Request.
pub fn[I] InstalledLocalRequestScope::original_execution(
  self : Self[I],
) -> (InstalledArenaHost, InstalledArenaRetainedExecution)? {
  self.execution.map(execution => (self.host, execution))
}

///|
pub fn[I] InstalledLocalRequestScope::enter(
  self : Self[I],
) -> Result[Unit, InstalledLocalRequestScopeIssue] {
  guard self.execution is Some(execution) else {
    return Err(Host(@bootstrap.Unavailable))
  }
  self.host
  .enter_domain_retained_execution(execution)
  .map_err(issue => Execution(issue))
}

///|
pub fn[I] InstalledLocalRequestScope::resume_cleanup(
  self : Self[I],
) -> (Bool, Result[Unit, InstalledLocalRequestScopeIssue]) {
  guard self.execution is Some(execution) else {
    return (false, Err(Host(@bootstrap.Unavailable)))
  }
  let (active, result) = self.host.resume_domain_retained_execution_cleanup(
    execution,
  )
  (active, result.map_err(issue => Execution(issue)))
}

///|
pub fn[I] InstalledLocalRequestScope::leave(
  self : Self[I],
) -> Result[Unit, InstalledLocalRequestScopeIssue] {
  guard self.execution is Some(execution) else {
    return Err(Host(@bootstrap.Unavailable))
  }
  self.host
  .leave_domain_retained_execution(execution)
  .map_err(issue => Execution(issue))
}

///|
pub fn[I] InstalledLocalRequestScope::return_unused_capacity_after_cleanup(
  self : Self[I],
) -> Result[Unit, InstalledLocalRequestScopeIssue] {
  guard self.execution is Some(execution) &&
    execution.ready &&
    !execution.active &&
    execution.frame is Some(frame) &&
    self.domain is Some(domain) &&
    domain.domain is Some(original) else {
    return Err(Host(@bootstrap.Unavailable))
  }
  domain.backing
  .reconcile_backed_in_process_window_after_cleanup(
    self.host,
    original,
    domain,
    frame,
  )
  .map_err(issue => Domain(issue))
}

///|
pub fn[I] InstalledArenaPinnedLocalRead::prepare_local_request_scope(
  self : Self,
  input : I,
) -> InstalledLocalRequestScope[I]? {
  if !self.ready {
    return None
  }
  Some(self.host.prepare_local_request_scope(input))
}

///|
/// Retain a Request on the arena already owned by the caller's Host.
pub fn[I] InstalledArenaHost::prepare_local_request_scope(
  self : Self,
  input : I,
) -> InstalledLocalRequestScope[I] {
  {
    host: self,
    input,
    backing: None,
    backing_entered: false,
    domain: None,
    execution: None,
    attempted: false,
  }
}

///|
priv suberror InstalledLocalRequestScopeStop {
  InstalledLocalRequestScopeStop(InstalledLocalRequestScopeIssue)
}

///|
fn[T] require_local_request_scope(
  value : Result[T, InstalledLocalRequestScopeIssue],
) -> T raise InstalledLocalRequestScopeStop {
  match value {
    Ok(value) => value
    Err(issue) => raise InstalledLocalRequestScopeStop(issue)
  }
}

///|
fn[I] InstalledLocalRequestScope::release_backing(
  self : Self[I],
) -> Result[Unit, InstalledLocalRequestScopeIssue] {
  guard self.backing is Some(scope) else { return Ok(()) }
  if self.backing_entered {
    match self.host.leave_backing_borrow_scope(scope) {
      Err(issue) => return Err(Host(issue))
      Ok(_) => self.backing_entered = false
    }
  }
  self.host
  .return_backing_borrow(scope)
  .map_err(issue => Host(issue))
  .map(_ => self.backing = None)
}

///|
fn[I] InstalledLocalRequestScope::acquire_domain(
  self : Self[I],
  bytes : Int64,
  limits : @resources.LedgerLimits,
  grow_in_process_window : Bool,
  execution_ceiling? : Int64,
) -> Result[InstalledArenaDomain, InstalledLocalRequestScopeIssue] {
  if self.attempted {
    return Err(Host(@bootstrap.AlreadyConsumed))
  }
  self.attempted = true
  let host = self.host
  try {
    let backing = require_local_request_scope(
      host.borrow_backing().map_err(issue => Host(issue)),
    )
    self.backing = Some(backing)
    require_local_request_scope(
      host.enter_backing_borrow_scope(backing).map_err(issue => Host(issue)),
    )
    self.backing_entered = true
    let selected = require_local_request_scope(
      host
      .original_backing()
      .bind(backing => backing.limit_request_delegation(host, limits))
      .map_err(issue => Host(issue)),
    )
    let domain = match
      require_local_request_scope(
        host
        .prepare_domain_in_process(
          backing,
          bytes,
          selected,
          grow_in_process_window~,
        )
        .map_err(issue => Domain(issue)),
      ) {
      PreparedDomain(domain) => domain
      PendingDomain(domain, issue) => {
        self.domain = Some(domain)
        return Err(Domain(issue))
      }
    }
    self.domain = Some(domain)
    require_local_request_scope(
      host.transfer_domain(domain).map_err(issue => Domain(issue)),
    )
    require_local_request_scope(self.release_backing())
    require_local_request_scope(
      host
      .prepare_domain_read(domain, execution_ceiling?)
      .map_err(issue => Domain(issue)),
    )
    Ok(domain)
  } catch {
    InstalledLocalRequestScopeStop(issue) => Err(issue)
  }
}

///|
pub fn[I] InstalledLocalRequestScope::acquire(
  self : Self[I],
  bytes : Int64,
  limits : @resources.LedgerLimits,
  budget : @bootstrap.NativeBackedInitializationBudget,
  grow_in_process_window~ : Bool = false,
) -> Result[
  (InstalledArenaRetainedExecution, @resources.BackedPreparationAdmission[I]),
  InstalledLocalRequestScopeIssue,
] {
  let domain = match
    self.acquire_domain(bytes, limits, grow_in_process_window) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    self.host.prepare_domain_retained_request_execution(
      domain,
      self.input,
      budget,
    ) {
    Ok(ReadyRequestExecution(execution, admission)) => {
      self.execution = Some(execution)
      Ok((execution, admission))
    }
    Ok(PendingRequestExecution(execution, issue)) => {
      self.execution = Some(execution)
      Err(Execution(issue))
    }
    Err(issue) => Err(Execution(issue))
  }
}

///|
/// Reopen a saved Effect in the same local business scope with a pristine Ledger.
pub fn[I] InstalledLocalRequestScope::acquire_nonmodel(
  self : Self[I],
  bytes : Int64,
  limits : @resources.LedgerLimits,
  execution_ceiling? : Int64,
  grow_in_process_window~ : Bool,
) -> Result[InstalledArenaRetainedExecution, InstalledLocalRequestScopeIssue] {
  let domain = match
    self.acquire_domain(
      bytes,
      limits,
      grow_in_process_window,
      execution_ceiling?,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.host.prepare_domain_retained_execution(domain) {
    Ok(ReadyRetainedExecution(execution)) => {
      self.execution = Some(execution)
      Ok(execution)
    }
    Ok(PendingRetainedExecution(execution, issue)) => {
      self.execution = Some(execution)
      Err(Execution(issue))
    }
    Err(issue) => Err(Execution(issue))
  }
}

///|
/// The request, work and Store return their actual borrows before this call.
pub fn[I] InstalledLocalRequestScope::close(
  self : Self[I],
  after_execution? : () -> Bool,
) -> Result[Unit, InstalledLocalRequestScopeIssue] {
  try {
    require_local_request_scope(self.release_backing())
    if self.execution is Some(execution) {
      require_local_request_scope(
        self.host
        .close_domain_retained_execution(execution)
        .map_err(issue => Execution(issue)),
      )
      self.execution = None
    }
    if after_execution is Some(finish) && !finish() {
      return Err(Host(@bootstrap.Unavailable))
    }
    if self.domain is Some(domain) {
      require_local_request_scope(
        self.host
        .close_domain_after_owner_ack(domain)
        .map_err(issue => Domain(issue)),
      )
      self.domain = None
    }
    Ok(())
  } catch {
    InstalledLocalRequestScopeStop(issue) => Err(issue)
  }
}
