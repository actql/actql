///|
/// Same Host/domain/child, bound to the original process holder before spawn.
/// This is cleanup custody, not process/VM funding or permission to launch.
struct NativeBackedProcessRegion[T, C] {
  owner : NativeHostBootstrap[T]
  domain : NativeBackedExecutionDomain[T, C]
  child : C
  scope : BackedWorkerDomain[T, C]
  holder : @executor.NativeScopedExecutorHolder
  loan_identity : Ref[Unit]
  mut channel : NativeBackedLiveChannel[T, C]?
  mut transport : @executor.NativeScopedDuplexBorrow?
  mut physical : @worker_transport.PhysicalProcessRegion?
  mut stop : @executor.NativeScopedExecutorStop?
  mut physical_retired : Bool
  mut pin_closed : Bool
  mut retired : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum NativeBackedProcessRegionIssue {
  Domain(NativeBackedExecutionIssue)
  Process(@executor.NativeExecutorSlotIssue)
  OriginalChild(@resources.ImportedChildLedgerIssue)
}

///|
pub(all) enum NativeBackedProcessRegionAcquisition[T, C] {
  ProcessRegionReady(NativeBackedProcessRegion[T, C])
  ProcessRegionPending(
    NativeBackedProcessRegion[T, C],
    NativeBackedProcessRegionIssue,
  )
}

///|
fn[T, C] capture_original_process_region(
  host : NativeHostBootstrap[T],
  domain : NativeBackedExecutionDomain[T, C],
  child : C,
  scope : BackedWorkerDomain[T, C],
  holder : @executor.NativeScopedExecutorHolder,
  descriptor : Int32,
  channel : NativeBackedLiveChannel[T, C]?,
  transport : @executor.NativeScopedDuplexBorrow?,
) -> Result[
  NativeBackedProcessRegionAcquisition[T, C],
  NativeBackedProcessRegionIssue,
] {
  let record : NativeBackedProcessRegion[T, C] = {
    owner: host,
    domain,
    child,
    scope,
    holder,
    loan_identity: Ref(()),
    channel,
    transport,
    physical: None,
    stop: None,
    physical_retired: false,
    pin_closed: false,
    retired: false,
  }
  match scope.retain_process(() => record.loan_identity) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  if channel is Some(original_channel) {
    original_channel.process_region = Some(record)
  }
  guard scope.physical_backing() is Some((view, domain)) else {
    return Ok(ProcessRegionPending(record, Domain(Bootstrap(Unavailable))))
  }
  let physical = @worker_transport.capture_process_region_ffi(
    view, domain, descriptor,
  )
  record.physical = Some(physical)
  let status = @worker_transport.process_region_status_ffi(physical)
  if status == 0 {
    Ok(ProcessRegionReady(record))
  } else {
    Ok(ProcessRegionPending(record, Domain(Bootstrap(Physical(status)))))
  }
}

///|
/// Same original channel/frame and the same process Owner's endpoint borrow.
/// This couples existing custody before spawn; it issues no launch, VM, Core
/// funding or Account permission. A parent Root/Reader context is excluded.
pub fn[T, C] bind_prepared_process_channel_region(
  host : NativeHostBootstrap[T],
  original : T,
  channel : NativeBackedLiveChannel[T, C],
  holder : @executor.NativeScopedExecutorHolder,
  transport : @executor.NativeScopedDuplexBorrow,
  descriptor : Int32,
) -> Result[
  NativeBackedProcessRegionAcquisition[T, C],
  NativeBackedProcessRegionIssue,
] {
  match require_live_channel_open(host, original, channel) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  let domain = channel.domain
  guard channel.live is Some(live) && channel.ledger_frame is Some(frame) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  match host.original_backed_live_projection(original, live, channel) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  match original_channel_ledger(host, original, channel, frame) {
    Err(Domain(issue)) => return Err(Domain(issue))
    Err(Child(issue)) => return Err(OriginalChild(issue))
    Ok(_) => ()
  }
  match channel.scope.require_coupled_process() {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  if channel.child_binding_attempted ||
    channel.binding_attempted ||
    channel.admitted {
    return Err(Domain(Bootstrap(ReadersPending)))
  }
  match holder.require_prepared() {
    Err(issue) => return Err(Process(issue))
    Ok(_) => ()
  }
  let (writer, reader) = match transport.parent_descriptors(holder) {
    Err(issue) => return Err(Process(issue))
    Ok(value) => value
  }
  guard channel.physical is Some(physical) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  let status = @worker_transport.match_live_channel_descriptors_ffi(
    physical, reader, writer,
  )
  if status != 0 {
    return Err(Domain(Bootstrap(Physical(status))))
  }
  capture_original_process_region(
    host,
    domain,
    channel.child,
    channel.scope,
    holder,
    descriptor,
    Some(channel),
    Some(transport),
  )
}

///|
// Only this exact process/channel association may observe its live domain.
// Generic domain access remains refused while a process region is registered.
fn[T, C] require_process_channel_current(
  host : NativeHostBootstrap[T],
  original : T,
  channel : NativeBackedLiveChannel[T, C],
  process : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedExecutionIssue] {
  match channel.scope.require_region() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match original_process_region(host, original, process) {
    Err(Domain(issue)) => return Err(issue)
    Err(Process(_)) => return Err(Bootstrap(ReadersPending))
    Err(OriginalChild(_)) => return Err(Bootstrap(ReadersPending))
    Ok(_) => ()
  }
  if !(process.channel is Some(selected) && physical_equal(selected, channel)) ||
    !physical_equal(process.domain, channel.domain) ||
    !physical_equal(process.child, channel.child) {
    return Err(Bootstrap(ForeignOriginal))
  }
  if process.retired || process.physical_retired || process.pin_closed {
    return Err(Bootstrap(Closing))
  }
  guard process.transport is Some(transport) &&
    process.physical is Some(physical) else {
    return Err(Bootstrap(Unavailable))
  }
  if transport.require_current(process.holder) is Err(_) {
    // This refuses a new observation. The original process Owner retains its
    // actual current/close Unknown; this is not a physical cleanup result.
    return Err(Bootstrap(ReadersPending))
  }
  let status = @worker_transport.process_region_status_ffi(physical)
  if status != 0 {
    return Err(Bootstrap(Physical(status)))
  }
  process.scope.require_backing_current()
}

///|
/// Use the original process Owner's child, never a caller-supplied PID.
pub fn[T, C] bind_process_channel_child(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  match original_process_region(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.channel is Some(channel) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  let child = match record.holder.child() {
    Err(issue) => return Err(Process(issue))
    Ok(value) => value
  }
  bind_backed_live_channel_child(host, original, channel, child.pid()).map_err(issue => {
    Domain(issue)
  })
}

///|
/// The serialized caller has ended actual in-flight use after its logical
/// restriction. Return only this same endpoint view, not FD/stop/loan ACKs.
pub fn[T, C] return_process_channel_transport(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  match original_process_region(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.channel is Some(channel) && record.transport is Some(transport) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  if !channel.transport_stopped {
    return Err(Domain(Bootstrap(ReadersPending)))
  }
  transport.return_transport(record.holder).map_err(issue => Process(issue))
}

///|
// Same physical process/FD/pin ACK already confirmed. Keep logical reporting,
// reservation and alias failures in the original carrier; never re-unmap or
// re-close a completed physical phase to retry this distinct cleanup.
fn[T, C] retire_process_channel_metadata(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  if record.channel is Some(channel) {
    if !channel.transport_stopped {
      return Err(Domain(Bootstrap(ReadersPending)))
    }
    if channel.ledger_frame is Some(frame) && !channel.envelope_retired {
      match
        retire_backed_channel_bootstrap_after_owner_ack(
          host, original, channel, frame,
        ) {
        Err(Domain(issue)) => return Err(Domain(issue))
        Err(Child(issue)) => return Err(OriginalChild(issue))
        Ok(_) => ()
      }
    }
    if channel.ledger_frame is Some(frame) && !channel.retired {
      match report_backed_channel_ledger(host, original, channel, frame) {
        Err(Domain(issue)) => return Err(Domain(issue))
        Err(Child(issue)) => return Err(OriginalChild(issue))
        Ok(_) => ()
      }
    }
    if !channel.retired {
      match
        retire_backed_live_channel_after_owner_ack(host, original, channel) {
        Err(issue) => return Err(Domain(issue))
        Ok(_) => ()
      }
    }
    // The worker entry excluded parent C read-context acquisition before
    // capture. Return the original Common borrow after actual stop only.
    match record.scope.close_child_read() {
      Err(issue) => return Err(Domain(issue))
      Ok(_) => ()
    }
    channel.process_region = None
    record.channel = None
    record.transport = None
  }
  Ok(())
}

///|
fn[T, C] original_process_region(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  if !physical_equal(record.owner, host) ||
    host.original_worker_domain(original, record.domain, record.child) is Err(_) {
    return Err(Domain(Bootstrap(ForeignOriginal)))
  }
  if record.retired {
    return Ok(())
  }
  if !record.scope.owns_process(record.loan_identity) {
    return Err(Domain(Bootstrap(ForeignOriginal)))
  }
  Ok(())
}

///|
/// Borrow the same captured backing descriptor before spawn. The typed
/// original and physical identity checks do not issue a launch or close grant.
pub fn[T, C] prepared_process_region_descriptor(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Int32, NativeBackedProcessRegionIssue] {
  match original_process_region(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.retired ||
    record.physical_retired ||
    record.pin_closed ||
    record.stop is Some(_) {
    return Err(Domain(Bootstrap(Closing)))
  }
  match record.scope.require_region() {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  if record.channel is Some(channel) {
    match require_process_channel_current(host, original, channel, record) {
      Err(issue) => return Err(Domain(issue))
      Ok(_) => ()
    }
  }
  match record.holder.require_prepared() {
    Err(issue) => return Err(Process(issue))
    Ok(_) => ()
  }
  guard record.physical is Some(physical) else {
    return Err(Domain(Bootstrap(Unavailable)))
  }
  let descriptor = @worker_transport.prepared_process_region_descriptor_ffi(
    physical,
  )
  if descriptor < 0 {
    Err(Domain(Bootstrap(Physical(descriptor))))
  } else {
    Ok(descriptor)
  }
}

///|
/// Only the same never-started holder can abandon preparation. Partial capture
/// or close uncertainty stays in the registered original carrier.
pub fn[T, C] abandon_prepared_process_region(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  match original_process_region(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.retired {
    return if record.stop is None {
      Ok(())
    } else {
      Err(Domain(Bootstrap(AlreadyConsumed)))
    }
  }
  if record.stop is Some(_) {
    return Err(Domain(Bootstrap(AlreadyConsumed)))
  }
  if !record.pin_closed {
    match record.holder.prepare_unstarted_cleanup() {
      Err(issue) => return Err(Process(issue))
      Ok(_) => ()
    }
    guard record.physical is Some(physical) else {
      return Err(Domain(Bootstrap(ReadersPending)))
    }
    let status = @worker_transport.abandon_process_region_ffi(physical)
    if status != 0 {
      return Err(Domain(Bootstrap(Physical(status))))
    }
    if !record.holder.cleanup() {
      return Err(Domain(Bootstrap(ReadersPending)))
    }
    record.pin_closed = true
  }
  match retire_process_channel_metadata(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match record.scope.return_process(record.loan_identity) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  record.retired = true
  Ok(())
}

///|
/// The original process Owner confirms execution and IPC stop. Only then may
/// the same provider unmap its exclusively lent region and close its own FD.
/// This does not free each allocation, clear borrower PID or settle quota.
pub fn[T, C] retire_stopped_process_region(
  host : NativeHostBootstrap[T],
  original : T,
  record : NativeBackedProcessRegion[T, C],
  stop : @executor.NativeScopedExecutorStop,
) -> Result[Unit, NativeBackedProcessRegionIssue] {
  match original_process_region(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.stop is Some(selected) && !physical_equal(selected, stop) {
    return Err(Domain(Bootstrap(ForeignOriginal)))
  }
  if record.retired {
    return if record.stop is Some(_) {
      Ok(())
    } else {
      Err(Domain(Bootstrap(AlreadyConsumed)))
    }
  }
  if record.pin_closed && record.stop is None {
    return Err(Domain(Bootstrap(AlreadyConsumed)))
  }
  if record.channel is Some(channel) && !channel.transport_stopped {
    return Err(Domain(Bootstrap(ReadersPending)))
  }
  if !record.pin_closed {
    match stop.require_current(record.holder) {
      Err(issue) => return Err(Process(issue))
      Ok(_) => ()
    }
    let process = match record.holder.child() {
      Err(issue) => return Err(Process(issue))
      Ok(value) => value
    }
    record.stop = Some(stop)
    guard record.physical is Some(physical) else {
      return Err(Domain(Bootstrap(ReadersPending)))
    }
    if !record.physical_retired {
      let status = @worker_transport.retire_process_region_ffi(
        physical,
        process.pid(),
      )
      if status != 0 {
        return Err(Domain(Bootstrap(Physical(status))))
      }
      record.physical_retired = true
    }
    // Keep the same process pin through actual view and descriptor cleanup.
    // A failed/unknown pin close still blocks outer domain/view/loan retirement.
    if !stop.close() {
      return Err(Domain(Bootstrap(ReadersPending)))
    }
    record.pin_closed = true
  }
  match retire_process_channel_metadata(host, original, record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard record.physical is Some(physical) else {
    return Err(Domain(Bootstrap(ReadersPending)))
  }
  match record.scope.return_stopped_process(record.loan_identity, physical) {
    Err(issue) => return Err(Domain(issue))
    Ok(_) => ()
  }
  record.retired = true
  Ok(())
}
