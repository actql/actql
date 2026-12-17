///|
/// Trusted selected-runtime assembly after independent process/control funding.
/// Only this original region's captured descriptor reaches the existing Holder;
/// the Holder owns its duplicate and immutable argv/env snapshot. Paths, numbers
/// and successful preparation are not installation, funding or launch grants.
pub fn prepare_process_child(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
  executable : String,
  arguments : Array[String],
  environment : Array[(String, String)],
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let descriptor = match process_backing_descriptor(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard process.holder is Some(holder) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  holder
  .prepare_duplex_child(executable, arguments, descriptor, environment)
  .map_err(issue => @bootstrap_worker.Process(issue))
}

///|
/// One attempt by the same original process Owner, never a replacement child.
/// Any refused spawn/close or post-spawn binding leaves the original Holder,
/// child, region and frame in this carrier. No error proves non-execution or
/// acknowledges cleanup; the caller uses the existing typed stop/cleanup path.
pub fn spawn_prepared_process_child(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Unit, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  let backing = match require_process_current(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  guard process.holder is Some(holder) && process.region is Some(region) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  match holder.spawn_prepared_duplex() {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(_) => ()
  }
  @bootstrap_worker.bind_process_channel_child(backing, host, region)
}

///|
/// Relay a termination request to this original Holder's already captured
/// child. A true result observes only the existing signal request, not child
/// stop, transport return, region/FD retirement or an external outcome. The
/// caller must still return its endpoint borrow and obtain the original typed
/// stop and physical cleanup acknowledgements separately. Logical closing may
/// not discard this registered cleanup responsibility.
pub fn request_process_child_stop(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  process : InstalledArenaProcess,
) -> Result[Bool, @bootstrap_worker.NativeBackedProcessRegionIssue] {
  match original_process(host, domain, process) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if process.loan.is_returned() {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Closing)),
    )
  }
  guard process.holder is Some(holder) else {
    return Err(
      @bootstrap_worker.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)),
    )
  }
  let child = match holder.child() {
    Err(issue) => return Err(@bootstrap_worker.Process(issue))
    Ok(value) => value
  }
  Ok(child.terminate())
}
