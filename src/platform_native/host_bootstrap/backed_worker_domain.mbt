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
  self.host.original_domain_carrier(original, self.domain, self.child)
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
pub fn[T, C] BackedWorkerDomain::physical_backing(
  self : BackedWorkerDomain[T, C],
) -> (
  @physical_handles.PhysicalRegionView,
  @physical_handles.PhysicalExtentDomain,
)? {
  if self.require_original(self.original) is Err(_) {
    return None
  }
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
  original : () -> Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match
    self.host.require_domain_current(self.original, self.domain, self.child) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !self.domain.transferred {
    return Err(Bootstrap(Unavailable))
  }
  if self.domain.worker_custody.channel_attempted() ||
    self.domain.read_use is Some(_) {
    return Err(Bootstrap(AlreadyConsumed))
  }
  self.domain.worker_custody.retain_channel(original)
  Ok(())
}

///|
pub fn[T, C] BackedWorkerDomain::owns_channel(
  self : BackedWorkerDomain[T, C],
  identity : Ref[Unit],
) -> Bool {
  self.domain.worker_custody.owns_channel(identity)
}

///|
/// The same worker returns its logical channel loan after the physical owner
/// has acknowledged retirement upstream.
pub fn[T, C] BackedWorkerDomain::return_channel(
  self : BackedWorkerDomain[T, C],
  identity : Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  self.domain.worker_custody.return_channel(identity)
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
  original : () -> Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match self.require_original(self.original) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if self.has_process() {
    return Err(Bootstrap(ReadersPending))
  }
  self.domain.worker_custody.retain_process(original)
  Ok(())
}

///|
pub fn[T, C] BackedWorkerDomain::owns_process(
  self : BackedWorkerDomain[T, C],
  identity : Ref[Unit],
) -> Bool {
  self.domain.worker_custody.owns_process(identity)
}

///|
pub fn[T, C] BackedWorkerDomain::return_process(
  self : BackedWorkerDomain[T, C],
  identity : Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  self.domain.worker_custody.return_process(identity)
}

///|
/// Detach the original logical view after the installed process owner has
/// confirmed stop, unmapped that view and returned the physical holder.
pub fn[T, C] BackedWorkerDomain::return_stopped_process(
  self : BackedWorkerDomain[T, C],
  identity : Ref[Unit],
  process : @physical_handles.PhysicalProcessRegion,
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.owns_process(identity) {
    return Err(Bootstrap(ForeignOriginal))
  }
  guard (native_domain_operations, self.domain.physical)
    is (Some(operations), Some(domain)) else {
    return Err(Bootstrap(Unavailable))
  }
  let status = operations.process_returned(process, domain)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  match self.return_process(identity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.domain.closed = true
  self.domain.view.closed = true
  self.domain.view.domain = None
  Ok(())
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
  process_identity? : Ref[Unit],
) -> Result[(Int64, Int64), NativeBackedExecutionIssue] {
  match process_identity {
    Some(identity) => {
      if !self.owns_process(identity) {
        return Err(Bootstrap(ForeignOriginal))
      }
      self.host.original_domain_capacity(self.domain, self.child)
    }
    None =>
      self.host.backed_domain_capacity(self.original, self.domain, self.child)
  }
}

///|
/// Whether the original worker channel still has its backing loan.
pub fn[T, C] NativeBackedExecutionDomain::has_worker_channel(
  self : NativeBackedExecutionDomain[T, C],
) -> Bool {
  self.worker_custody.has_channel()
}
