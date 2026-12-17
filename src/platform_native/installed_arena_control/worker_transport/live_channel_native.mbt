///|
/// Trusted installed physical caller after original funding/provisioning and
/// spawn. PID/FD DATA never replaces this original Host/domain/ticket. The same
/// domain retains partial capture before any reply can leave the component.
pub fn prepare_live_channel(
  host : @arena.InstalledArenaHost,
  record : @arena.InstalledArenaDomain,
  child_pid : Int32,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  @bootstrap_worker.NativeBackedLiveChannelAcquisition[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  @bootstrap.NativeBackedExecutionIssue,
] {
  let (backing, native_domain) = match
    host.require_worker_channel_domain(record) {
    Err(issue) => return Err(issue)
    Ok(original) => original
  }
  @bootstrap_worker.prepare_backed_live_channel(
    backing, host, native_domain, record, child_pid, read_fd, write_fd, nonce,
  )
}

///|
/// Same original domain/ticket with actual prepared pipes, before spawn. This
/// retains one access; it is not complete bootstrap funding or VM admission.
pub fn prepare_live_channel_before_spawn(
  host : @arena.InstalledArenaHost,
  record : @arena.InstalledArenaDomain,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  @bootstrap_worker.NativeBackedLiveChannelAcquisition[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  @bootstrap.NativeBackedExecutionIssue,
] {
  let (backing, native_domain) = match
    host.require_worker_channel_domain(record) {
    Err(issue) => return Err(issue)
    Ok(original) => original
  }
  @bootstrap_worker.prepare_backed_live_channel_before_spawn(
    backing, host, native_domain, record, read_fd, write_fd, nonce,
  )
}

///|
/// Same original private resource frame only. VM/launch and independent
/// process/FD/control funding remain separate; no scalar root is constructed.
pub fn prepare_live_channel_original_ledger(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[
  @resources.ImportedChildLedger,
  @bootstrap.NativeBackedOriginalReadIssue,
] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(@bootstrap.Domain(issue))
    Ok(backing) => backing
  }
  @bootstrap_worker.prepare_backed_original_channel_ledger(
    backing, host, channel,
  )
}

///|
pub fn bind_live_channel_child(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  child_pid : Int32,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.bind_backed_live_channel_child(
    backing, host, channel, child_pid,
  )
}

///|
/// Original references only. Closing preserves cleanup/report, not new work.
fn original_live_channel(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[
  @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
  @bootstrap.NativeBackedExecutionIssue,
] {
  let (backing, _) = match host.original_worker_backing(domain) {
    Err(issue) => return Err(issue)
    Ok(original) => original
  }
  if !channel.owns_child(domain) {
    return Err(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal))
  }
  Ok(backing)
}

///|
pub fn bind_live_channel_vm(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  nonce : Int64,
  offset : Int64,
  bytes : Int64,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.bind_backed_live_channel_vm(
    backing, host, channel, nonce, offset, bytes,
  )
}

///|
pub fn admit_live_channel(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.admit_backed_live_channel(backing, host, channel)
}

///|
pub fn live_channel_state(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[
  @resources.BackedExecutionLiveState,
  @bootstrap.NativeBackedExecutionIssue,
] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.backed_live_channel_state(backing, host, channel)
}

///|
pub fn live_channel_limits(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[@resources.LedgerLimits, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.backed_live_channel_limits(backing, host, channel)
}

///|
/// Same admitted channel's fixed VM/Native baseline. This issues no new
/// reservation and funds no external copy or other independent domain.
pub fn live_channel_capacities(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[(Int64, Int64), @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.backed_live_channel_capacities(backing, host, channel)
}

///|
pub fn report_live_channel(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  usage : @resources.LedgerUsage,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.report_backed_live_channel(backing, host, channel, usage)
}

///|
pub fn stop_live_channel(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.stop_backed_live_channel(backing, host, channel)
}

///|
/// Existing physical caller's separate original ACKs, never EOF/PID inference.
/// This drops only channel references; domain/loan/FD responsibility remains.
pub fn retire_live_channel_after_owner_ack(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(issue)
    Ok(backing) => backing
  }
  @bootstrap_worker.retire_backed_live_channel_after_owner_ack(
    backing, host, channel,
  )
}
