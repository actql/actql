///|
/// Same Arena process registration through partial capture and acknowledged
/// cleanup. It records no Native handles and can outlive a returned holder.
struct InstalledArenaWorkerLoan {
  domain : InstalledArenaDomain
  mut owner : (() -> InstalledArenaWorkerLoan)?
  mut returned : Bool
}

///|
/// The backing domain already retains the exact original channel.
pub fn InstalledArenaDomain::has_worker_channel(
  self : InstalledArenaDomain,
) -> Bool {
  self.domain is Some(domain) && domain.has_worker_channel()
}

///|
pub fn InstalledArenaDomain::has_worker_process(
  self : InstalledArenaDomain,
) -> Bool {
  self.worker_process is Some(_)
}

///|
fn InstalledArenaDomain::has_unreturned_worker_process(
  self : InstalledArenaDomain,
) -> Bool {
  self.worker_process is Some(loan) && !loan.returned
}

///|
/// Obtain the same registered backing. Cleanup is allowed while the Host is
/// closing, but this access does not prove the operation or its ACK.
pub fn InstalledArenaHost::original_worker_backing(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
) -> Result[
  (
    @bootstrap.NativeHostBootstrap[InstalledArenaHost],
    @bootstrap.NativeBackedExecutionDomain[
      InstalledArenaHost,
      InstalledArenaDomain,
    ],
  ),
  @bootstrap.NativeBackedExecutionIssue,
] {
  self.original_read_domain(record).map(domain => (record.backing, domain))
}

///|
pub fn InstalledArenaHost::require_worker_channel_domain(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
) -> Result[
  (
    @bootstrap.NativeHostBootstrap[InstalledArenaHost],
    @bootstrap.NativeBackedExecutionDomain[
      InstalledArenaHost,
      InstalledArenaDomain,
    ],
  ),
  @bootstrap.NativeBackedExecutionIssue,
] {
  match self.require_domain_current(record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.retained_execution is Some(_) {
    return Err(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed))
  }
  Ok((record.backing, record.domain.unwrap()))
}

///|
/// Keep the original Arena reservation before the first fallible Native call.
pub fn InstalledArenaHost::reserve_worker_process(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
  nonce : Int64,
  retained : Int64,
  execution : Int64,
) -> Result[
  (
    InstalledArenaWorkerLoan,
    @bootstrap.NativeHostBootstrap[InstalledArenaHost],
    @bootstrap.NativeBackedExecutionDomain[
      InstalledArenaHost,
      InstalledArenaDomain,
    ],
  ),
  @bootstrap.NativeBackedExecutionIssue,
] {
  match self.require_domain_current(record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.has_worker_channel() ||
    record.sqlite_library is Some(_) ||
    record.original_read is Some(_) ||
    record.retained_execution is Some(_) ||
    retained < 0L ||
    execution <= 0L ||
    nonce <= 0L {
    return Err(@bootstrap.Bootstrap(@bootstrap.Unavailable))
  }
  let loan : InstalledArenaWorkerLoan = {
    domain: record,
    owner: None,
    returned: false,
  }
  record.worker_process = Some(loan)
  Ok((loan, record.backing, record.domain.unwrap()))
}

///|
pub fn InstalledArenaDomain::owns_worker_process(
  self : InstalledArenaDomain,
  loan : InstalledArenaWorkerLoan,
) -> Bool {
  physical_equal(loan.domain, self) &&
  self.worker_process is Some(original) &&
  physical_equal(original, loan) &&
  loan.owner is Some(owner) &&
  physical_equal(owner(), loan)
}

///|
/// The existing Native carrier remains reachable from the original Arena
/// until the domain's full retirement. Partial capture never drops it.
pub fn InstalledArenaWorkerLoan::retain_owner(
  self : InstalledArenaWorkerLoan,
  owner : () -> InstalledArenaWorkerLoan,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  if self.owner is Some(_) {
    return Err(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed))
  }
  if !physical_equal(owner(), self) {
    return Err(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal))
  }
  self.owner = Some(owner)
  Ok(())
}

///|
pub fn InstalledArenaWorkerLoan::is_returned(
  self : InstalledArenaWorkerLoan,
) -> Bool {
  self.returned
}

///|
/// Only the installed physical owner can report successful retirement here.
/// Keep the registration until the original Arena domain itself retires.
pub fn InstalledArenaWorkerLoan::return_after_owner_ack(
  self : InstalledArenaWorkerLoan,
) -> Unit {
  self.returned = true
}

///|
pub fn InstalledArenaHost::worker_host_closing(
  self : InstalledArenaHost,
) -> Bool {
  self.closing
}

///|
pub fn InstalledArenaDomain::worker_original_host(
  self : InstalledArenaDomain,
) -> InstalledArenaHost {
  self.host
}

///|
/// The Arena releases this backing only after the entire domain has retired.
pub fn InstalledArenaDomain::has_worker_backing_loan(
  self : InstalledArenaDomain,
) -> Bool {
  self.loan is Some(_)
}
