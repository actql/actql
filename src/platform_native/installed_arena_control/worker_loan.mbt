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
/// Retain the actual process before the first fallible Native call. An ACK
/// can fail after physical acquisition, so the Domain keeps the carrier
/// and observes its close result until the Domain itself retires.
pub fn InstalledArenaHost::reserve_worker_process(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
  nonce : Int64,
  retained : Int64,
  execution : Int64,
  process_closed : () -> Bool,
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
  if record.has_worker_channel() ||
    record.sqlite_library is Some(_) ||
    record.original_read is Some(_) ||
    record.retained_execution is Some(_) ||
    retained < 0L ||
    execution <= 0L ||
    nonce <= 0L {
    return Err(@bootstrap.Bootstrap(@bootstrap.Unavailable))
  }
  record.worker_process = Some(process_closed)
  Ok((record.backing, record.domain.unwrap()))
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
