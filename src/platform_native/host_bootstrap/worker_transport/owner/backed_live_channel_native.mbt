///|
/// The original physical caller retains its process/descriptor/frame custody.
/// This record binds it to the existing domain/access; it is not another Owner.
struct NativeBackedLiveChannel[T, C] {
  owner : NativeHostBootstrap[T]
  domain : NativeBackedExecutionDomain[T, C]
  child : C
  scope : BackedWorkerDomain[T, C]
  nonce : Int64
  loan_identity : Ref[Unit]
  mut process_region : NativeBackedProcessRegion[T, C]?
  mut physical : @worker_transport.PhysicalLiveChannel?
  mut live : NativeBackedLiveChild[T, C, NativeBackedLiveChannel[T, C]]?
  mut child_binding_attempted : Bool
  mut binding_attempted : Bool
  mut bound : Bool
  // Resource projection and actual VM admission are separate original steps.
  mut admitted : Bool
  mut ledger_attempted : Bool
  mut ledger_frame : @resources.ImportedChildLedger?
  mut original_ledger : @resources.Ledger?
  mut envelope_attempted : Bool
  mut envelope : @resources.CapacityReservation?
  mut envelope_retired : Bool
  // Ending parent transport use is distinct from child/process or metadata
  // retirement. Keep the original frame and all cleanup responsibility.
  mut transport_stopped : Bool
  mut retired : Bool
}

///|
pub(all) enum NativeBackedLiveChannelAcquisition[T, C] {
  PreparedLiveChannel(NativeBackedLiveChannel[T, C])
  PendingLiveChannel(NativeBackedLiveChannel[T, C], NativeBackedExecutionIssue)
}

///|
/// Trusted installed caller AFTER complete original process/FD/control funding.
/// The caller supplies its actual already-spawned child and borrowed pipe pair;
/// PID/FD/nonce DATA alone cannot construct the original Host/domain/ticket.
/// Capture creates no descriptors and supplies neither launch nor VM permission.
pub fn[T, C] prepare_backed_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
  child_pid : Int32,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  NativeBackedLiveChannelAcquisition[T, C],
  NativeBackedExecutionIssue,
] {
  capture_backed_live_channel(
    host,
    original,
    domain,
    child,
    Some(child_pid),
    read_fd,
    write_fd,
    nonce,
  )
}

///|
/// Retain the same original domain/ticket and actual borrowed pipes BEFORE
/// spawn. Complete process/FD/control funding remains a separate requirement.
/// Preparation issues no child/VM/launch/Source/Model authority. Missing pipes
/// refuse with the same pending carrier; no descriptor is opened or duplicated.
pub fn[T, C] prepare_backed_live_channel_before_spawn(
  host : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  NativeBackedLiveChannelAcquisition[T, C],
  NativeBackedExecutionIssue,
] {
  capture_backed_live_channel(
    host,
    original,
    domain,
    child,
    None,
    read_fd,
    write_fd,
    nonce,
  )
}

///|
fn[T, C] capture_backed_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
  child_pid : Int32?,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  NativeBackedLiveChannelAcquisition[T, C],
  NativeBackedExecutionIssue,
] {
  let scope = match host.original_worker_domain(original, domain, child) {
    Err(issue) => return Err(issue)
    Ok(scope) => scope
  }
  let record : NativeBackedLiveChannel[T, C] = {
    owner: host,
    domain,
    child,
    scope,
    nonce,
    loan_identity: Ref(()),
    process_region: None,
    physical: None,
    live: None,
    child_binding_attempted: child_pid is Some(_),
    binding_attempted: false,
    bound: false,
    admitted: false,
    ledger_attempted: false,
    ledger_frame: None,
    original_ledger: None,
    envelope_attempted: false,
    envelope: None,
    envelope_retired: false,
    transport_stopped: false,
    retired: false,
  }
  // Existing domain custody precedes any fallible physical or access capture.
  match scope.retain_channel(() => record.loan_identity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard scope.physical_backing() is Some((_, physical_domain)) else {
    return Ok(PendingLiveChannel(record, Bootstrap(Unavailable)))
  }
  let physical = match child_pid {
    Some(pid) =>
      @worker_transport.capture_live_channel_ffi(
        physical_domain, pid, read_fd, write_fd, nonce,
      )
    None =>
      @worker_transport.prepare_live_channel_ffi(
        physical_domain, read_fd, write_fd, nonce,
      )
  }
  record.physical = Some(physical)
  let status = @worker_transport.live_channel_status_ffi(physical)
  if status != 0 {
    return Ok(PendingLiveChannel(record, Bootstrap(Physical(status))))
  }
  match host.prepare_backed_live_child(original, domain, child, record) {
    Err(issue) => Ok(PendingLiveChannel(record, issue))
    Ok(LiveChildPending(live, issue)) => {
      record.live = Some(live)
      Ok(PendingLiveChannel(record, issue))
    }
    Ok(LiveChildReady(live)) => {
      record.live = Some(live)
      Ok(PreparedLiveChannel(record))
    }
  }
}

///|
fn[T, C] original_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !physical_equal(record.owner, host) ||
    record.retired ||
    !record.scope.owns_channel(record.loan_identity) {
    return Err(Bootstrap(ForeignOriginal))
  }
  match host.original_worker_domain(original, record.domain, record.child) {
    Err(issue) => Err(issue)
    Ok(_) => record.scope.require_original()
  }
}

///|
fn[T, C] require_live_channel_open(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.transport_stopped {
    return Err(Bootstrap(Closing))
  }
  match record.process_region {
    Some(process) =>
      require_process_channel_current(host, original, record, process)
    None =>
      host.require_backed_domain_current(original, record.domain, record.child)
  }
}

///|
// Reuse the same Common projection under the exact associated process check.
// Independent live-child/domain callers keep their original generic refusal.
fn[T, C] live_channel_accounting_state(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[@resources.BackedExecutionLiveState, NativeBackedExecutionIssue] {
  guard record.live is Some(live) else { return Err(Bootstrap(Unavailable)) }
  if !record.scope.has_process() {
    return host.backed_live_child_state(original, live, record)
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let projection = match
    host.original_backed_live_projection(original, live, record) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  @resources.backed_execution_live_state(projection, record).map_err(issue => {
    Accounting(issue)
  })
}

///|
/// Restrict fresh transport work before the existing FD Owner takes back its
/// borrowed endpoints. The serialized caller must separately finish actual
/// in-flight I/O and return its original endpoint borrow. This does not close
/// any FD, prove child stop, retire metadata, return backing or settle quota.
/// Failed logical stop keeps this same restriction and original frame outcome.
pub fn[T, C] stop_backed_live_channel_transport_use(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedOriginalReadIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  record.transport_stopped = true
  match record.ledger_frame {
    Some(frame) =>
      @resources.stop_imported_child_ledger(frame).map_err(issue => Child(issue))
    None =>
      match record.live {
        None => Ok(())
        Some(_) =>
          stop_backed_live_channel(host, original, record).map_err(issue => {
            Domain(issue)
          })
      }
  }
}

///|
/// The same process Owner binds its actual spawned child once. PID DATA does
/// not prove inherited memory, VM admission, stop or descriptor retirement.
/// Retain the original channel on response loss; never retry with another PID.
pub fn[T, C] bind_backed_live_channel_child(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
  child_pid : Int32,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.child_binding_attempted {
    return Err(Bootstrap(AlreadyConsumed))
  }
  record.child_binding_attempted = true
  guard record.physical is Some(physical) else {
    return Err(Bootstrap(Unavailable))
  }
  let status = @worker_transport.bind_live_child_ffi(physical, child_pid)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  require_live_channel_open(host, original, record)
}

///|
/// Trusted same-parent resource assembly before bootstrap, with the original
/// transferred domain/ticket and actual prepared pipes. No scalar limits,
/// callbacks, VM/Host baseline or launch permission enter this issuer. The
/// same channel retains a partial frame on lost reply/current postcheck.
pub fn[T, C] prepare_backed_original_channel_ledger(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[@resources.ImportedChildLedger, NativeBackedOriginalReadIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  if record.ledger_attempted || record.admitted {
    return Err(Domain(Bootstrap(AlreadyConsumed)))
  }
  guard record.physical is Some(physical) && record.live is Some(live) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  let status = @worker_transport.live_channel_status_ffi(physical)
  if status != 0 {
    return Err(Domain(Bootstrap(Physical(status))))
  }
  record.ledger_attempted = true
  let frame = match
    host.prepare_backed_original_live_ledger(original, live, record) {
    Err(issue) => return Err(issue)
    Ok(frame) => frame
  }
  // Original custody precedes postchecks and the foreign reply boundary.
  record.ledger_frame = Some(frame)
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  let status = @worker_transport.live_channel_status_ffi(physical)
  if status != 0 {
    Err(Domain(Bootstrap(Physical(status))))
  } else {
    Ok(frame)
  }
}

///|
/// Same private channel only, after validating the original child's Memory
/// observation. Relative DATA is not a public VM/admission constructor. The
/// same caller must check its original channel and physical custody again.
pub fn[T, C] bind_backed_live_channel_vm(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
  nonce : Int64,
  offset : Int64,
  bytes : Int64,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.binding_attempted {
    return Err(Bootstrap(AlreadyConsumed))
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  record.binding_attempted = true
  guard record.physical is Some(physical) else {
    return Err(Bootstrap(Unavailable))
  }
  if nonce != record.nonce || bytes != 16777216L {
    return Err(Bootstrap(Unavailable))
  }
  let status = @worker_transport.bind_live_span_ffi(
    physical, nonce, offset, bytes,
  )
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  record.bound = true
  require_live_channel_open(host, original, record)
}

///|
pub fn[T, C] admit_backed_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.bound &&
    record.physical is Some(physical) &&
    record.live is Some(live) else {
    return Err(Bootstrap(Unavailable))
  }
  let status = @worker_transport.live_vm_current_ffi(physical)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  if record.admitted {
    return Err(Accounting(@resources.LiveChildAlreadyAdmitted))
  }
  if record.ledger_frame is Some(_) {
    // Its resource projection already exists; this step still requires the
    // actual original child/VM observation above and cannot readmit Common.
    match live_channel_accounting_state(host, original, record) {
      Err(issue) => return Err(issue)
      Ok(@resources.LiveClosing) => return Err(Bootstrap(Closing))
      Ok(@resources.LiveOpen) => ()
    }
  } else {
    match host.admit_backed_live_child(original, live, record) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  record.admitted = true
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let status = @worker_transport.live_vm_current_ffi(physical)
  if status != 0 {
    Err(Bootstrap(Physical(status)))
  } else {
    Ok(())
  }
}

///|
pub fn[T, C] backed_live_channel_state(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[@resources.BackedExecutionLiveState, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.physical is Some(physical) && record.live is Some(_) else {
    return Err(Bootstrap(Unavailable))
  }
  let status = @worker_transport.live_vm_current_ffi(physical)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  if !record.admitted {
    return Err(Bootstrap(Unavailable))
  }
  let state = match live_channel_accounting_state(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  match require_live_channel_open(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let status = @worker_transport.live_vm_current_ffi(physical)
  if status != 0 {
    Err(Bootstrap(Physical(status)))
  } else {
    Ok(state)
  }
}

///|
pub fn[T, C] backed_live_channel_limits(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[@resources.LedgerLimits, NativeBackedExecutionIssue] {
  match backed_live_channel_state(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(@resources.LiveClosing) => return Err(Bootstrap(Closing))
    Ok(@resources.LiveOpen) => ()
  }
  if !record.scope.has_process() {
    return host.backed_live_child_limits(original, record.live.unwrap(), record)
  }
  guard record.live is Some(live) else { return Err(Bootstrap(Unavailable)) }
  let projection = match
    host.original_backed_live_projection(original, live, record) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  @resources.backed_execution_live_limits(projection, record).map_err(issue => {
    Accounting(issue)
  })
}

///|
/// Coverage of the same already funded holding, after admission. Host is the
/// existing Native baseline (including its control prefix), not unused arena
/// space or an allowance for unrelated Python/process/FD/Store domains. These
/// fixed capacities stay retained until the original parent physical ACKs.
pub fn[T, C] backed_live_channel_capacities(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[(Int64, Int64), NativeBackedExecutionIssue] {
  let limits = match backed_live_channel_limits(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard record.physical is Some(physical) else {
    return Err(Bootstrap(Unavailable))
  }
  let vm = @worker_transport.live_baseline_bytes_ffi(physical, 0)
  let host_bytes = @worker_transport.live_baseline_bytes_ffi(physical, 1)
  if vm != 16777216L ||
    host_bytes <= 0L ||
    vm > limits.execution_bytes ||
    host_bytes > limits.execution_bytes - vm {
    return Err(Bootstrap(Unavailable))
  }
  match backed_live_channel_limits(host, original, record) {
    Err(issue) => Err(issue)
    Ok(current) =>
      if current == limits {
        Ok((vm, host_bytes))
      } else {
        Err(Bootstrap(Unavailable))
      }
  }
}

///|
/// Original cleanup reporting checks the retained channel lifetime, not new
/// VM admission. Unknown snapshots and all cumulative laws stay in Common.
pub fn[T, C] report_backed_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
  usage : @resources.LedgerUsage,
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.physical is Some(physical) && record.live is Some(live) else {
    return Err(Bootstrap(Unavailable))
  }
  let status = @worker_transport.live_channel_status_ffi(physical)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  match host.report_backed_live_child(original, live, record, usage) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let status = @worker_transport.live_channel_status_ffi(physical)
  if status != 0 {
    Err(Bootstrap(Physical(status)))
  } else {
    Ok(())
  }
}

///|
pub fn[T, C] stop_backed_live_channel(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.live is Some(live) else { return Err(Bootstrap(Unavailable)) }
  host.stop_backed_live_child(original, live, record)
}

///|
/// Existing trusted physical Owner only after same runtime/channel/Store/FD
/// custody retires. This retires references, never returns the original loan.
pub fn[T, C] retire_backed_live_channel_after_owner_ack(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedLiveChannel[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match original_live_channel(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.envelope is Some(_) {
    return Err(Accounting(@resources.CleanupPending))
  }
  if record.live is Some(live) {
    match
      host.retire_backed_live_child_after_owner_ack(original, live, record) {
      Err(issue) => return Err(issue)
      Ok(_) => record.live = None
    }
  }
  if record.physical is Some(physical) {
    let status = @worker_transport.retire_live_channel_metadata_ffi(physical)
    if status != 0 {
      return Err(Bootstrap(Physical(status)))
    }
    record.physical = None
  }
  // Common's same-owner ACK retirement invalidates escaped original frames
  // and breaks their callbacks. Dropping this reference alone is never an ACK.
  record.ledger_frame = None
  record.original_ledger = None
  match record.scope.return_channel(record.loan_identity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  record.retired = true
  Ok(())
}

///|
/// Match the original child and the loan still retained by its domain.
pub fn[T, C] NativeBackedLiveChannel::owns_child(
  self : NativeBackedLiveChannel[T, C],
  child : C,
) -> Bool {
  physical_equal(self.child, child) &&
  self.scope.owns_channel(self.loan_identity)
}
