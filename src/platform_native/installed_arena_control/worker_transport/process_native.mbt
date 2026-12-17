///|
/// Physical lifetime projection in the same installed Host/domain. The
/// original process Owner retains the slot, endpoints, child and stop; the
/// backing Owner retains its region. This wrapper issues no funding or launch
/// permission and cannot supply the missing ordinary worker profile.
struct InstalledArenaProcess {
  domain : @arena.InstalledArenaDomain
  mut slot : @executor.NativeExecutorSlot?
  mut holder : @executor.NativeScopedExecutorHolder?
  mut transport : @executor.NativeScopedDuplexBorrow?
  mut channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ]?
  mut frame : @resources.ImportedChildLedger?
  mut region : @bootstrap_worker.NativeBackedProcessRegion[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ]?
  mut envelope_retired : Bool
  mut channel_retired : Bool
  mut holder_closed : Bool
  mut stop : @executor.NativeScopedExecutorStop?
  mut slot_close_unknown : Bool
  mut closing : Bool
  mut closed : Bool
}

///|
pub(all) enum InstalledArenaProcessAcquisition {
  PreparedProcess(InstalledArenaProcess)
  PendingProcess(
    InstalledArenaProcess,
    @bootstrap_worker.NativeBackedProcessRegionIssue,
  )
}

///|
fn process_frame_issue(
  issue : @bootstrap.NativeBackedOriginalReadIssue,
) -> @bootstrap_worker.NativeBackedProcessRegionIssue {
  match issue {
    @bootstrap.Domain(issue) => @bootstrap_worker.Domain(issue)
    @bootstrap.Child(issue) => @bootstrap_worker.OriginalChild(issue)
  }
}

///|
/// Trusted physical assembly only, after its separate original process/FD/
/// control envelope is funded. The same domain's Common capacity covers only
/// that domain, not these independent costs. Registration precedes open/pipe/
/// capture operations; every partial original remains in the same carrier.
pub fn prepare_process(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  slot_path : String,
  descriptor : Int32,
  nonce : Int64,
  retained : Int64,
  execution : Int64,
) -> Result[
  InstalledArenaProcessAcquisition,
  @bootstrap_worker.NativeBackedProcessRegionIssue,
] {
  let process : InstalledArenaProcess = {
    domain,
    slot: None,
    holder: None,
    transport: None,
    channel: None,
    frame: None,
    region: None,
    envelope_retired: false,
    channel_retired: false,
    holder_closed: false,
    stop: None,
    slot_close_unknown: false,
    closing: false,
    closed: false,
  }
  let (backing, native_domain) = match
    host.reserve_worker_process(domain, nonce, retained, execution, () => {
      process.closed
    }) {
    Err(issue) => return Err(@bootstrap_worker.Domain(issue))
    Ok(original) => original
  }
  match
    process.prepare_original(
      host, backing, native_domain, slot_path, descriptor, nonce, retained, execution,
    ) {
    Err(issue) => Ok(PendingProcess(process, issue))
    Ok(_) => Ok(PreparedProcess(process))
  }
}

///|
fn InstalledArenaProcess::prepare_original(
  self : InstalledArenaProcess,
  host : @arena.InstalledArenaHost,
  backing : @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
  native_domain : @bootstrap.NativeBackedExecutionDomain[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  slot_path : String,
  descriptor : Int32,
  nonce : Int64,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let domain = self.domain
  let slot = match @executor.open_native_executor_slot(slot_path) {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(slot) => slot
  }
  self.slot = Some(slot)
  match slot.try_acquire() {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(false) => return Err(@bootstrap_worker.Process(@executor.Busy))
    Ok(true) => ()
  }
  let holder = match slot.prepare_scoped_holder() {
    @executor.Ready(holder) => holder
    @executor.Refused(holder, issue) => {
      self.holder = Some(holder)
      return Err(@bootstrap_worker.Process(issue))
    }
  }
  self.holder = Some(holder)
  let transport = match holder.prepare_duplex() {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(transport) => transport
  }
  let borrowed = match transport.borrow_transport(holder) {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(borrowed) => borrowed
  }
  self.transport = Some(borrowed)
  let (writer, reader) = match borrowed.parent_descriptors(holder) {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(value) => value
  }
  let channel = match
    @bootstrap_worker.prepare_backed_live_channel_before_spawn(
      backing, host, native_domain, domain, reader, writer, nonce,
    ) {
    Err(issue) => return Err(@bootstrap_worker.Domain(issue))
    Ok(@bootstrap_worker.PendingLiveChannel(channel, issue)) => {
      self.channel = Some(channel)
      return Err(@bootstrap_worker.Domain(issue))
    }
    Ok(@bootstrap_worker.PreparedLiveChannel(channel)) => channel
  }
  self.channel = Some(channel)
  let frame = match
    @bootstrap_worker.prepare_backed_original_channel_ledger(
      backing, host, channel,
    ) {
    Err(issue) => {
      self.frame = @bootstrap_worker.original_backed_channel_ledger_frame(
        backing, host, channel,
      ).unwrap_or(None)
      return Err(process_frame_issue(issue))
    }
    Ok(frame) => frame
  }
  self.frame = Some(frame)
  match
    @bootstrap_worker.start_backed_channel_ledger(backing, host, channel, frame) {
    Err(issue) => return Err(process_frame_issue(issue))
    Ok(_) => ()
  }
  match
    @bootstrap_worker.reserve_backed_channel_bootstrap(
      backing, host, channel, frame, retained, execution,
    ) {
    Err(issue) => return Err(process_frame_issue(issue))
    Ok(_) => ()
  }
  match
    @bootstrap_worker.require_backed_channel_bootstrap_current(
      backing, host, channel, frame,
    ) {
    Err(issue) => return Err(process_frame_issue(issue))
    Ok(_) => ()
  }
  match
    @bootstrap_worker.bind_prepared_process_channel_region(
      backing, host, channel, holder, borrowed, descriptor,
    ) {
    Err(issue) => Err(issue)
    Ok(@bootstrap_worker.ProcessRegionPending(region, issue)) => {
      self.region = Some(region)
      Err(issue)
    }
    Ok(@bootstrap_worker.ProcessRegionReady(region)) => {
      self.region = Some(region)
      Ok(())
    }
  }
}

///|
fn original_process(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[
  @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
  @bootstrap_worker.NativeBackedProcessRegionIssue,
] {
  // A caller can supply another live Arena Domain along with this process.
  if !physical_equal(process.domain, domain) {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)),
    )
  }
  host
  .original_worker_backing(domain)
  .map(original => original.0)
  .map_err(issue => @bootstrap_worker.Domain(issue))
}

///|
pub fn require_process_current(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[
  @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
  @bootstrap_worker.NativeBackedProcessRegionIssue,
] {
  let backing = match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  if host.worker_host_closing() || process.closing || process.region is None {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Closing)),
    )
  }
  guard process.channel is Some(channel) && process.frame is Some(frame) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  @bootstrap_worker.require_backed_channel_bootstrap_current(
    backing, host, channel, frame,
  )
  .map(_ => backing)
  .map_err(issue => process_frame_issue(issue))
}

///|
/// Borrowed endpoint facts, never a descriptor close/child/launch/Run grant.
pub fn process_descriptors(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[(Int32, Int32), @bootstrap_worker.NativeBackedProcessRegionIssue] {
  match require_process_current(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard process.holder is Some(holder) && process.transport is Some(transport) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  transport
  .parent_descriptors(holder)
  .map_err(issue => @bootstrap_worker.Process(issue))
}

///|
/// Borrowed original backing, before the same process Owner prepares spawn.
/// The recipient must retain its own duplicate; this is not a close or grant.
pub fn process_backing_descriptor(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Int32, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match require_process_current(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  guard process.region is Some(region) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  @bootstrap_worker.prepared_process_region_descriptor(backing, host, region)
}

///|
/// Logical restriction precedes return of the exact original endpoint borrow.
/// An imported-child Unknown stays distinct from physical stop/cleanup.
pub fn restrict_process_transport(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  guard process.channel is Some(channel) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  @bootstrap_worker.stop_backed_live_channel_transport_use(
    backing, host, channel,
  ).map_err(issue => process_frame_issue(issue))
}

///|
/// Trusted serialized physical caller only, after actual in-flight I/O ends.
/// The original channel Owner checks its restriction; no Boolean replaces it.
pub fn return_process_transport(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  return_original_process_transport(backing, host, process)
}

///|
fn return_original_process_transport(
  backing : @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
  host : @arena.InstalledArenaHost,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  if process.region is Some(region) {
    return @bootstrap_worker.return_process_channel_transport(
      backing, host, region,
    )
  }
  // No process was admitted by an incomplete preparation. Its retained
  // endpoint view can be withdrawn for the same never-started Holder only.
  if process.closed {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed)),
    )
  }
  guard process.holder is Some(holder) && process.transport is Some(transport) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  match holder.require_prepared() {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(_) => ()
  }
  if process.channel is Some(channel) {
    match
      @bootstrap_worker.stop_backed_live_channel_transport_use(
        backing, host, channel,
      ) {
      Err(issue) => return Err(process_frame_issue(issue))
      Ok(_) => ()
    }
  }
  transport
  .return_transport(holder)
  .map_err(issue => @bootstrap_worker.Process(issue))
}

///|
/// Never-started preparation only. Successful physical phases remain with the
/// same Owner; a failed/unknown descriptor close is not repeated or ignored.
pub fn close_prepared_process(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  if process.closed {
    return Ok(())
  }
  process.closing = true
  if process.stop is Some(_) {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed)),
    )
  }
  if process.slot_close_unknown {
    return Err(@bootstrap_worker.Process(@executor.LockFailed))
  }
  if process.region is Some(region) {
    match
      @bootstrap_worker.abandon_prepared_process_region(backing, host, region) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    process.envelope_retired = true
    process.channel_retired = true
  } else {
    if !process.holder_closed {
      if process.transport is Some(_) {
        match return_original_process_transport(backing, host, process) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
      if process.holder is Some(holder) && !holder.cleanup() {
        return Err(
          @bootstrap_worker.Domain(
            @bootstrap.Bootstrap(@bootstrap.ReadersPending),
          ),
        )
      }
      process.holder_closed = true
    }
    if process.channel is Some(channel) && !process.channel_retired {
      if process.frame is Some(frame) {
        if !process.envelope_retired {
          match
            @bootstrap_worker.retire_backed_channel_bootstrap_after_owner_ack(
              backing, host, channel, frame,
            ) {
            Err(issue) => return Err(process_frame_issue(issue))
            Ok(_) => process.envelope_retired = true
          }
        }
        match
          @bootstrap_worker.report_backed_channel_ledger(
            backing, host, channel, frame,
          ) {
          Err(issue) => return Err(process_frame_issue(issue))
          Ok(_) => ()
        }
      }
      match retire_live_channel_after_owner_ack(host, domain, channel) {
        Err(issue) => return Err(@bootstrap_worker.Domain(issue))
        Ok(_) => process.channel_retired = true
      }
    }
  }
  if process.slot is Some(slot) && slot.is_open() {
    process.slot_close_unknown = true
    if !slot.close() {
      return Err(@bootstrap_worker.Process(@executor.LockFailed))
    }
    process.slot_close_unknown = false
  }
  process.closed = true
  Ok(())
}

///|
/// Observe only the same Holder's typed stop. A pending observation, an error,
/// EOF or an absent PID never creates a stop or releases the region.
pub fn poll_process_stop(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Bool, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if process.closed || process.region is None {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed)),
    )
  }
  guard process.holder is Some(holder) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  match holder.poll_stop() {
    Err(issue) => Err(@bootstrap_worker.Process(issue))
    Ok(None) => Ok(false)
    Ok(Some(stop)) => {
      process.stop = Some(stop)
      Ok(true)
    }
  }
}

///|
/// Separate original process/IPC stop and real region/FD retirement. This is
/// not final quota reconciliation, a never-sent proof or a Run/Store outcome.
pub fn retire_stopped_process(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  if process.closed {
    return if process.stop is Some(_) {
      Ok(())
    } else {
      Err(
        @bootstrap_worker.Domain(
          @bootstrap.Bootstrap(@bootstrap.AlreadyConsumed),
        ),
      )
    }
  }
  process.closing = true
  guard process.region is Some(region) && process.stop is Some(stop) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.ReadersPending)),
    )
  }
  match
    @bootstrap_worker.retire_stopped_process_region(backing, host, region, stop) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  process.envelope_retired = true
  process.channel_retired = true
  process.holder_closed = true
  process.closed = true
  Ok(())
}
