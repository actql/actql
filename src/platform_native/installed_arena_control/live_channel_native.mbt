///|
/// Trusted installed physical caller after original funding/provisioning and
/// spawn. PID/FD DATA never replaces this original Host/domain/ticket. The same
/// domain retains partial capture before any reply can leave the component.
pub fn InstalledArenaHost::prepare_live_channel(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
  child_pid : Int32,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  @bootstrap_worker.NativeBackedLiveChannelAcquisition[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
  @bootstrap.NativeBackedExecutionIssue,
] {
  match self.require_domain_current(record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.retained_execution is Some(_) {
    return Err(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed))
  }
  let result = @bootstrap_worker.prepare_backed_live_channel(
    record.backing,
    self,
    record.domain.unwrap(),
    record,
    child_pid,
    read_fd,
    write_fd,
    nonce,
  )
  match result {
    Ok(@bootstrap_worker.PreparedLiveChannel(channel)) =>
      record.worker_transport.live_channel = Some(channel)
    Ok(@bootstrap_worker.PendingLiveChannel(channel, _)) =>
      record.worker_transport.live_channel = Some(channel)
    Err(_) => ()
  }
  result
}

///|
/// Same original domain/ticket with actual prepared pipes, before spawn. This
/// retains one access; it is not complete bootstrap funding or VM admission.
pub fn InstalledArenaHost::prepare_live_channel_before_spawn(
  self : InstalledArenaHost,
  record : InstalledArenaDomain,
  read_fd : Int32,
  write_fd : Int32,
  nonce : Int64,
) -> Result[
  @bootstrap_worker.NativeBackedLiveChannelAcquisition[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
  @bootstrap.NativeBackedExecutionIssue,
] {
  match self.require_domain_current(record) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if record.retained_execution is Some(_) {
    return Err(@bootstrap.Bootstrap(@bootstrap.AlreadyConsumed))
  }
  let result = @bootstrap_worker.prepare_backed_live_channel_before_spawn(
    record.backing,
    self,
    record.domain.unwrap(),
    record,
    read_fd,
    write_fd,
    nonce,
  )
  match result {
    Ok(@bootstrap_worker.PreparedLiveChannel(channel)) =>
      record.worker_transport.live_channel = Some(channel)
    Ok(@bootstrap_worker.PendingLiveChannel(channel, _)) =>
      record.worker_transport.live_channel = Some(channel)
    Err(_) => ()
  }
  result
}

///|
/// Same original private resource frame only. VM/launch and independent
/// process/FD/control funding remain separate; no scalar root is constructed.
pub fn InstalledArenaHost::prepare_live_channel_original_ledger(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[
  @resources.ImportedChildLedger,
  @bootstrap.NativeBackedOriginalReadIssue,
] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(@bootstrap.Domain(issue))
    Ok(_) => ()
  }
  @bootstrap_worker.prepare_backed_original_channel_ledger(
    domain.backing,
    self,
    channel,
  )
}

///|
pub fn InstalledArenaHost::bind_live_channel_child(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
  child_pid : Int32,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.bind_backed_live_channel_child(
    domain.backing,
    self,
    channel,
    child_pid,
  )
}

///|
/// Original references only. Closing preserves cleanup/report, not new work.
fn InstalledArenaHost::original_live_channel(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_read_domain(domain) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if domain.worker_transport.live_channel is Some(selected) &&
    physical_equal(selected, channel) {
    Ok(())
  } else {
    Err(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal))
  }
}

///|
pub fn InstalledArenaHost::bind_live_channel_vm(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
  nonce : Int64,
  offset : Int64,
  bytes : Int64,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.bind_backed_live_channel_vm(
    domain.backing,
    self,
    channel,
    nonce,
    offset,
    bytes,
  )
}

///|
pub fn InstalledArenaHost::admit_live_channel(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.admit_backed_live_channel(domain.backing, self, channel)
}

///|
pub fn InstalledArenaHost::live_channel_state(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[
  @resources.BackedExecutionLiveState,
  @bootstrap.NativeBackedExecutionIssue,
] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.backed_live_channel_state(domain.backing, self, channel)
}

///|
pub fn InstalledArenaHost::live_channel_limits(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[@resources.LedgerLimits, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.backed_live_channel_limits(domain.backing, self, channel)
}

///|
/// Same admitted channel's fixed VM/Native baseline. This issues no new
/// reservation and funds no external copy or other independent domain.
pub fn InstalledArenaHost::live_channel_capacities(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[(Int64, Int64), @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.backed_live_channel_capacities(
    domain.backing,
    self,
    channel,
  )
}

///|
pub fn InstalledArenaHost::report_live_channel(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
  usage : @resources.LedgerUsage,
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.report_backed_live_channel(
    domain.backing,
    self,
    channel,
    usage,
  )
}

///|
pub fn InstalledArenaHost::stop_live_channel(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  @bootstrap_worker.stop_backed_live_channel(domain.backing, self, channel)
}

///|
/// Existing physical caller's separate original ACKs, never EOF/PID inference.
/// This drops only channel references; domain/loan/FD responsibility remains.
pub fn InstalledArenaHost::retire_live_channel_after_owner_ack(
  self : InstalledArenaHost,
  domain : InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ],
) -> Result[Unit, @bootstrap.NativeBackedExecutionIssue] {
  match self.original_live_channel(domain, channel) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match
    @bootstrap_worker.retire_backed_live_channel_after_owner_ack(
      domain.backing,
      self,
      channel,
    ) {
    Err(issue) => Err(issue)
    Ok(_) => {
      domain.worker_transport.live_channel = None
      Ok(())
    }
  }
}
