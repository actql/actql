///|
type PhysicalExtentDomain = @physical_handles.PhysicalExtentDomain

///|
// Only selected platform-owned extent operations belong here. The region
// and its reservation still belong to the same MoonBit loan.
priv trait NativeDomainOperations {
  fn acquire(Self, PhysicalRegionView) -> PhysicalExtentDomain
  fn status(Self, PhysicalExtentDomain) -> Int32
  fn transfer(Self, PhysicalExtentDomain) -> Int32
  fn enter(Self, PhysicalExtentDomain) -> Int32
  fn leave(Self, PhysicalExtentDomain) -> Int32
  fn close(Self, PhysicalRegionView, PhysicalExtentDomain) -> Int32
  fn inventory(Self, PhysicalExtentDomain, FixedArray[Int64], Int32) -> Int32
  fn cleanup_thread(Self, PhysicalExtentDomain) -> Int32
  fn cleanup_snapshot(Self, PhysicalExtentDomain, FixedArray[Int64], Int32) -> Int32
}

///|
/// Same original view/loan holding. No new Ledger, Root or physical reserve.
/// The control table consumes the original payload before runtime allocations.
struct NativeBackedExecutionDomain[T, C] {
  view : NativeBackedExecutionView[T, C]
  physical : PhysicalExtentDomain?
  mut managed_read_entered : Bool
  mut transfer_attempted : Bool
  mut transferred : Bool
  mut closed : Bool
  // Same domain/loan carrier even when read initialization or cleanup fails.
  // Additional controls require their own reviewed physical holding inventory.
  mut read_use : @resources.BackedExecutionReadUse[NativeHostBootstrap[T], C]?
  mut read_attempted : Bool
  mut read_retired : Bool
  mut live_child_attempted : Bool
  // These read-only identity ports retain the original physical owner.
  process_loan : Ref[(() -> Ref[Unit])?]
  // None is unused, Some(None) is retired, and Some(Some(owner)) is held.
  channel_loan : Ref[(() -> Ref[Unit])??]
}

///|
pub(all) enum NativeBackedDomainAcquisition[T, C] {
  DomainReady(NativeBackedExecutionDomain[T, C])
  DomainPending(NativeBackedExecutionDomain[T, C], NativeBackedExecutionIssue)
}

///|
/// Checked original transport DATA, not a launch/funding/Account grant. The
/// same trusted worker bootstrap must retain its nominal and durable originals.
#derive(Eq, Debug)
pub(all) struct NativePreparedDomainTransport {
  extent : NativeBackedExtentTransport
  limits : @resources.LedgerLimits
}

///|
/// Reuse the existing region/child/ticket Owner before projecting any material.
/// Transfer is the original physical preparation, not child startup success.
pub fn[T, C] NativeHostBootstrap::project_prepared_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[NativePreparedDomainTransport, NativeBackedExecutionIssue] {
  match self.require_domain_current(original, domain, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !domain.transferred {
    return Err(Bootstrap(Unavailable))
  }
  let (_, _, limits) = match
    @resources.backed_execution_delegation_description(
      domain.view.loan.region.accounting,
      self,
      child,
      domain.view.loan.accounting,
    ) {
    Err(issue) => return Err(Accounting(issue))
    Ok(value) => value
  }
  let extent = match
    self.project_backed_extent(original, domain.view.loan, child) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  Ok({ extent, limits, })
}

///|
pub fn[T, C] NativeHostBootstrap::acquire_backed_domain(
  self : NativeHostBootstrap[T],
  original : T,
  view : NativeBackedExecutionView[T, C],
  child : C,
) -> Result[NativeBackedDomainAcquisition[T, C], NativeBackedExecutionIssue] {
  match self.require_region_child(original, view.loan, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if view.closed ||
    view.domain_attempted ||
    !(view.loan.view is Some(selected) && physical_equal(selected, view)) {
    return Err(Bootstrap(AlreadyConsumed))
  }
  view.domain_attempted = true
  let physical = match (native_domain_operations, view.physical) {
    (Some(operations), Some(view)) => Some(operations.acquire(view))
    _ => None
  }
  let domain : NativeBackedExecutionDomain[T, C] = {
    view,
    physical,
    managed_read_entered: false,
    transfer_attempted: false,
    transferred: false,
    closed: false,
    read_use: None,
    read_attempted: false,
    read_retired: false,
    live_child_attempted: false,
    process_loan: Ref(None),
    channel_loan: Ref(None),
  }
  view.domain = Some(domain)
  if (native_domain_operations, physical) is (Some(operations), Some(value)) {
    let status = operations.status(value)
    if status != 0 {
      return Ok(DomainPending(domain, Bootstrap(Physical(status))))
    }
  }
  Ok(DomainReady(domain))
}

///|
fn[T, C] NativeHostBootstrap::require_domain_current(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match self.require_region_child(original, domain.view.loan, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if domain.closed ||
    domain.process_loan.val is Some(_) ||
    domain.view.closed ||
    !(domain.view.domain is Some(selected) && physical_equal(selected, domain)) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if (native_domain_operations, domain.physical)
    is (Some(operations), Some(physical)) {
    let status = operations.status(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  Ok(())
}

///|
// The original association survives closing so only its owner can complete
// or re-observe cleanup. Current access is checked separately.
fn[T, C] NativeHostBootstrap::owns_original_domain_child(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Bool {
  physical_equal(self.supplier.original, original) &&
  physical_equal(domain.view.loan.region.owner, self) &&
  physical_equal(domain.view.loan.child, child)
}

///|
/// Identity-only original carrier, also valid during its existing cleanup.
/// This observes no physical retirement, fresh permission or returned loan.
fn[T, C] NativeHostBootstrap::original_domain_carrier(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.owns_original_domain_child(original, domain, child) ||
    domain.closed ||
    domain.view.closed ||
    !(domain.view.domain is Some(selected) && physical_equal(selected, domain)) {
    Err(Bootstrap(ForeignOriginal))
  } else {
    Ok(())
  }
}

///|
/// Transfer the same physical domain once. This is not Core/Run permission.
pub fn[T, C] NativeHostBootstrap::transfer_backed_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match self.require_domain_current(original, domain, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if domain.transfer_attempted {
    return Err(Bootstrap(AlreadyConsumed))
  }
  domain.transfer_attempted = true
  if (native_domain_operations, domain.physical)
    is (Some(operations), Some(physical)) {
    let status = operations.transfer(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  domain.transferred = true
  Ok(())
}

///|
pub fn[T, C] NativeHostBootstrap::enter_backed_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match self.require_domain_current(original, domain, child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !domain.transferred {
    return Err(Bootstrap(Unavailable))
  }
  if (native_domain_operations, domain.physical)
    is (Some(operations), Some(physical)) {
    let status = operations.enter(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  Ok(())
}

///|
/// Cleanup leaves remain available after original Host/region closing.
pub fn[T, C] NativeHostBootstrap::leave_backed_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !physical_equal(self.supplier.original, original) ||
    !physical_equal(domain.view.loan.region.owner, self) ||
    !physical_equal(domain.view.loan.child, child) ||
    domain.closed ||
    !(domain.view.domain is Some(selected) && physical_equal(selected, domain)) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if (native_domain_operations, domain.physical)
    is (Some(operations), Some(physical)) {
    let status = operations.leave(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  Ok(())
}

///|
/// Close only this original domain. A failed close keeps the same C slot/loan;
/// success is not outer-view cleanup, FD close, worker-stop or parent return.
pub fn[T, C] NativeHostBootstrap::close_backed_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.owns_original_domain_child(original, domain, child) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if domain.process_loan.val is Some(_) {
    return Err(Bootstrap(ReadersPending))
  }
  if domain.closed {
    return Ok(())
  }
  if !(domain.view.domain is Some(selected) && physical_equal(selected, domain)) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if domain.channel_loan.val is Some(Some(_)) {
    return Err(Accounting(@resources.CleanupPending))
  }
  match self.finish_failed_backed_read_bookkeeping(original) {
    Err(issue) => return Err(Bootstrap(issue))
    Ok(_) => ()
  }
  if domain.read_use is Some(_) {
    match self.close_backed_read_context(original, domain, child) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  if (native_domain_operations, domain.physical)
    is (Some(operations), Some(physical)) {
    let status = operations.close(domain.view.physical.unwrap(), physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
  }
  domain.closed = true
  domain.view.domain = None
  Ok(())
}

///|
/// Preserve the original domain's physical/current checks at foreign callers.
/// Presence of a pending handle is never successful current observation.
pub fn[T, C] NativeHostBootstrap::require_backed_domain_current(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[Unit, NativeBackedExecutionIssue] {
  self.require_domain_current(original, domain, child)
}
