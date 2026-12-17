///|
struct InstalledArenaChannelLedgerReply {
  host : @arena.InstalledArenaHost
  domain : @arena.InstalledArenaDomain
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ]
  frame : @resources.ImportedChildLedger?
  operation : Int32
  issue : @bootstrap.NativeBackedOriginalReadIssue?
  limits : @resources.LedgerLimits?
}

///|
fn original_channel_ledger_frame(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> Result[
  (
    @bootstrap.NativeHostBootstrap[@arena.InstalledArenaHost],
    @resources.ImportedChildLedger?,
  ),
  @bootstrap.NativeBackedOriginalReadIssue,
] {
  let backing = match original_live_channel(host, domain, channel) {
    Err(issue) => return Err(@bootstrap.Domain(issue))
    Ok(backing) => backing
  }
  @bootstrap_worker.original_backed_channel_ledger_frame(backing, host, channel).map(frame => {
      (backing, frame)
    },
  )
}

///|
pub fn prepare_installed_arena_channel_ledger_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
) -> InstalledArenaChannelLedgerReply {
  let result = prepare_live_channel_original_ledger(host, domain, channel)
  let (frame, issue) = match result {
    Ok(frame) => (Some(frame), None)
    Err(issue) =>
      (
        original_channel_ledger_frame(host, domain, channel)
        .map(original => original.1)
        .unwrap_or(None),
        Some(issue),
      )
  }
  {
    host: domain.worker_original_host(),
    domain,
    channel,
    frame,
    operation: 1,
    issue,
    limits: None,
  }
}

///|
pub fn operate_installed_arena_channel_ledger_reply(
  host : @arena.InstalledArenaHost,
  domain : @arena.InstalledArenaDomain,
  channel : @bootstrap_worker.NativeBackedLiveChannel[
    @arena.InstalledArenaHost,
    @arena.InstalledArenaDomain,
  ],
  frame : @resources.ImportedChildLedger,
  operation : Int32,
  retained : Int64,
  execution : Int64,
) -> InstalledArenaChannelLedgerReply {
  let mut limits = None
  let result : Result[Unit, @bootstrap.NativeBackedOriginalReadIssue] = if operation !=
    3 &&
    (retained != 0L || execution != 0L) {
    Err(@bootstrap.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)))
  } else {
    match original_channel_ledger_frame(host, domain, channel) {
      Err(issue) => Err(issue)
      Ok((backing, Some(original))) if physical_equal(original, frame) =>
        match operation {
          2 =>
            @bootstrap_worker.start_backed_channel_ledger(
              backing, host, channel, frame,
            )
          3 =>
            @bootstrap_worker.reserve_backed_channel_bootstrap(
              backing, host, channel, frame, retained, execution,
            )
          4 =>
            @bootstrap_worker.require_backed_channel_ledger_current(
              backing, host, channel, frame,
            )
          5 =>
            match
              @bootstrap_worker.backed_channel_ledger_limits(
                backing, host, channel, frame,
              ) {
              Ok(value) => {
                limits = Some(value)
                Ok(())
              }
              Err(issue) => Err(issue)
            }
          6 =>
            @bootstrap_worker.report_backed_channel_ledger(
              backing, host, channel, frame,
            )
          7 =>
            @bootstrap_worker.stop_backed_channel_ledger(
              backing, host, channel, frame,
            )
          9 =>
            @bootstrap_worker.require_backed_channel_bootstrap_current(
              backing, host, channel, frame,
            )
          10 =>
            @bootstrap_worker.stop_backed_live_channel_transport_use(
              backing, host, channel,
            )
          8 =>
            @bootstrap_worker.retire_backed_channel_bootstrap_after_owner_ack(
              backing, host, channel, frame,
            )
          _ =>
            Err(@bootstrap.Domain(@bootstrap.Bootstrap(@bootstrap.Unavailable)))
        }
      Ok(_) =>
        Err(@bootstrap.Domain(@bootstrap.Bootstrap(@bootstrap.ForeignOriginal)))
    }
  }
  {
    host: domain.worker_original_host(),
    domain,
    channel,
    frame: Some(frame),
    operation,
    issue: match result {
      Ok(_) => None
      Err(issue) => Some(issue)
    },
    limits,
  }
}

///|
pub fn InstalledArenaChannelLedgerReply::original_host(
  self : InstalledArenaChannelLedgerReply,
) -> @arena.InstalledArenaHost {
  self.host
}

///|
pub fn InstalledArenaChannelLedgerReply::original_domain(
  self : InstalledArenaChannelLedgerReply,
) -> @arena.InstalledArenaDomain {
  self.domain
}

///|
pub fn InstalledArenaChannelLedgerReply::original_channel(
  self : InstalledArenaChannelLedgerReply,
) -> @bootstrap_worker.NativeBackedLiveChannel[
  @arena.InstalledArenaHost,
  @arena.InstalledArenaDomain,
] {
  self.channel
}

///|
pub fn InstalledArenaChannelLedgerReply::original_frame(
  self : InstalledArenaChannelLedgerReply,
) -> @resources.ImportedChildLedger? {
  self.frame
}

///|
pub fn InstalledArenaChannelLedgerReply::operation_tag(
  self : InstalledArenaChannelLedgerReply,
) -> Int32 {
  self.operation
}

///|
pub fn InstalledArenaChannelLedgerReply::issue_family(
  self : InstalledArenaChannelLedgerReply,
) -> Int32 {
  match self.issue {
    None => 0
    Some(@bootstrap.Domain(@bootstrap.Accounting(_))) => 8
    Some(@bootstrap.Domain(@bootstrap.Bootstrap(issue))) =>
      @arena.installed_arena_issue_family(Some(issue))
    Some(@bootstrap.Child(@resources.Unknown)) => 10
    Some(@bootstrap.Child(_)) => 9
  }
}

///|
pub fn InstalledArenaChannelLedgerReply::limit(
  self : InstalledArenaChannelLedgerReply,
  ordinal : Int32,
) -> Int64 {
  guard self.limits is Some(limits) else { return -1L }
  match ordinal {
    0 => limits.planning_work.to_int64()
    1 => limits.attempts.to_int64()
    2 => limits.holdings.to_int64()
    3 => limits.transfer_bytes
    4 => limits.retained_bytes
    5 => limits.execution_bytes
    _ => -1L
  }
}

///|
pub fn InstalledArenaChannelLedgerReply::issue_description(
  self : InstalledArenaChannelLedgerReply,
) -> String {
  match self.issue {
    None => ""
    Some(@bootstrap.Domain(issue)) => "Domain(" + @debug.to_string(issue) + ")"
    Some(@bootstrap.Child(issue)) => "Child(" + @debug.to_string(issue) + ")"
  }
}
