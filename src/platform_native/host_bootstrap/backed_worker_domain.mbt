///|
/// An installed worker uses the same original Host, domain and child as
/// the logical backing. This scope does not start, stop or fund a process.
struct BackedWorkerDomain[T, C] {
  host : NativeHostBootstrap[T]
  original : T
  domain : NativeBackedExecutionDomain[T, C]
  child : C
}

///|
pub fn[T, C] NativeHostBootstrap::original_worker_domain(
  self : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
) -> Result[BackedWorkerDomain[T, C], NativeBackedExecutionIssue] {
  if !self.owns_original_domain_child(original, domain, child) {
    return Err(Bootstrap(ForeignOriginal))
  }
  Ok({ host: self, original, domain, child, })
}

///|
pub fn[T, C] BackedWorkerDomain::require_original(
  self : BackedWorkerDomain[T, C],
  original : T,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.matches_original(original) || !self.domain.has_original_view() {
    Err(Bootstrap(ForeignOriginal))
  } else {
    Ok(())
  }
}

///|
/// Only the caller can supply another original. The stored host, domain, and
/// child were bound when the scope was created.
pub fn[T, C] BackedWorkerDomain::matches_original(
  self : BackedWorkerDomain[T, C],
  original : T,
) -> Bool {
  physical_equal(self.original, original)
}

///|
pub fn[T, C] BackedWorkerDomain::require_region(
  self : BackedWorkerDomain[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  self.host.require_region_child(
    self.original,
    self.domain.view.loan,
    self.child,
  )
}

///|
/// A managed domain does not carry physical handles. Only the installed
/// physical provider may use the paired view and domain of this original.
fn[T, C] BackedWorkerDomain::physical_backing(
  self : BackedWorkerDomain[T, C],
) -> (
  @physical_handles.PhysicalRegionView,
  @physical_handles.PhysicalExtentDomain,
)? {
  match (self.domain.view.physical, self.domain.physical) {
    (Some(view), Some(domain)) => Some((view, domain))
    _ => None
  }
}

///|
pub fn[T, C] BackedWorkerDomain::require_backing_current(
  self : BackedWorkerDomain[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match (native_domain_operations, self.domain.physical) {
    (Some(operations), Some(domain)) => {
      let status = operations.status(domain)
      if status != 0 {
        return Err(Bootstrap(Physical(status)))
      }
    }
    _ => ()
  }
  Ok(())
}

///|
pub fn[T, C] BackedWorkerDomain::retain_channel(
  self : BackedWorkerDomain[T, C],
  active : () -> Bool,
) -> Result[
  (@physical_handles.PhysicalRegionView, @physical_handles.PhysicalExtentDomain)?,
  NativeBackedExecutionIssue,
] {
  match
    self.host.require_domain_current(self.original, self.domain, self.child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !self.domain.transferred {
    return Err(Bootstrap(Unavailable))
  }
  if self.domain.worker_custody.channel is Some(_) ||
    self.domain.read_use is Some(_) {
    return Err(Bootstrap(AlreadyConsumed))
  }
  self.domain.worker_custody.channel = Some(active)
  Ok(self.physical_backing())
}

///|
pub fn[T, C] BackedWorkerDomain::has_process(
  self : BackedWorkerDomain[T, C],
) -> Bool {
  self.domain.worker_custody.has_process()
}

///|
pub fn[T, C] BackedWorkerDomain::require_coupled_process(
  self : BackedWorkerDomain[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.domain.transferred ||
    self.domain.read_attempted ||
    self.domain.read_retired ||
    self.domain.read_use is None ||
    self.has_process() {
    Err(Bootstrap(ReadersPending))
  } else {
    Ok(())
  }
}

///|
pub fn[T, C] BackedWorkerDomain::retain_process(
  self : BackedWorkerDomain[T, C],
  active : () -> Bool,
) -> Result[
  (@physical_handles.PhysicalRegionView, @physical_handles.PhysicalExtentDomain)?,
  NativeBackedExecutionIssue,
] {
  if !self.domain.has_original_view() {
    return Err(Bootstrap(ForeignOriginal))
  }
  if self.has_process() {
    return Err(Bootstrap(ReadersPending))
  }
  self.domain.worker_custody.process_active = Some(active)
  Ok(self.physical_backing())
}

///|
/// The installed carrier calls this after its original process stop,
/// successful unmap/descriptor return, pin close, and metadata retirement.
pub fn[T, C] BackedWorkerDomain::detach_stopped_process_view(
  self : BackedWorkerDomain[T, C],
) -> Unit {
  self.domain.closed = true
  self.domain.view.closed = true
  self.domain.view.domain = None
  self.domain.worker_custody.clear()
}

///|
pub fn[T, C] BackedWorkerDomain::close_child_read(
  self : BackedWorkerDomain[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  if self.domain.read_use is Some(_) {
    self.host.close_backed_read_context(self.original, self.domain, self.child)
  } else {
    Ok(())
  }
}

///|
pub fn[T, C] BackedWorkerDomain::backed_capacity(
  self : BackedWorkerDomain[T, C],
) -> Result[(Int64, Int64), NativeBackedExecutionIssue] {
  self.host.original_domain_capacity(self.domain, self.child)
}

///|
/// Whether the original worker channel still has its backing loan.
pub fn[T, C] NativeBackedExecutionDomain::has_worker_channel(
  self : NativeBackedExecutionDomain[T, C],
) -> Bool {
  self.worker_custody.has_channel()
}
