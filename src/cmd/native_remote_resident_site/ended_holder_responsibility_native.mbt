///|
/// Local facts, never Run release, capacity settlement or execution authority.
priv enum EndedHolderChannelEvidence {
  ChannelDescriptorsRetired
  ChannelCloseUnconfirmed
}

///|
priv enum EndedHolderReportEvidence {
  OriginalStatusPending
  OriginalStatusAcknowledged
}

///|
/// Only the existing scoped process/anchor Owner can advance these stages.
/// None of them is a Run outcome, capacity release or publication ACK.
priv enum EndedHolderProcessRetirement {
  HolderStopPending
  HolderStopPinned(@slot.NativeScopedExecutorStop)
  HolderStopAnchorRetired
  HolderProcessRetired
}

///|
/// Only this existing recovery Owner's terminal handle progression. It is not
/// a Run outcome or a source of physical stop/cleanup/authorization evidence.
priv enum StoppedRecoveryTerminalClose {
  RecoveryTerminalOpen
  RecoveryTerminalJournal
  RecoveryTerminalSlot
  RecoveryTerminalSlotUnknown
  RecoveryTerminalClosed
}

///|
fn retry_stopped_recovery_terminal_close(
  original : StoppedReleaseRecovery,
  retained : Ref[StoppedReleaseRecovery?],
) -> Bool {
  guard retained.val is Some(owner) && physical_equal(owner, original) else {
    return false
  }
  guard retry_stopped_recovery_terminal_handles(original) else { return false }
  retained.val = None
  true
}

///|
/// Observe only the existing Core-selected terminal handle steps. Local
/// failure cleanup never selects this state or turns it into Run release.
fn retry_stopped_recovery_terminal_handles(
  original : StoppedReleaseRecovery,
) -> Bool {
  if original.terminal_close is RecoveryTerminalJournal {
    guard original.journal.close_checked() is Ok(_) else { return false }
    original.terminal_close = RecoveryTerminalSlot
  }
  if original.terminal_close is RecoveryTerminalSlot {
    if !original.slot.close() {
      original.terminal_close = RecoveryTerminalSlotUnknown
      return false
    }
    original.terminal_close = RecoveryTerminalClosed
  }
  original.terminal_close is RecoveryTerminalClosed
}

///|
/// The existing controller's one executor responsibility. A durable report
/// ACK cannot replace physical retirement or discard its original objects.
priv struct EndedHolderResponsibility {
  original : RunningHolder
  channel : EndedHolderChannelEvidence
  mut report_evidence : EndedHolderReportEvidence
  mut startability : Bool?
  journal : Ref[ControlReplayJournalCustody?]
  mut process_retirement : EndedHolderProcessRetirement
}

///|
fn retain_ended_holder(current : RunningHolder) -> EndedHolderResponsibility {
  {
    original: current,
    channel: if current.channel.close() {
      ChannelDescriptorsRetired
    } else {
      ChannelCloseUnconfirmed
    },
    report_evidence: OriginalStatusPending,
    startability: None,
    journal: Ref(None),
    process_retirement: HolderStopPending,
  }
}

///|
/// Same original child/channel and anchor; no PID or path DATA substitutes
/// for the existing scoped stop. Keep a lost close observation pending.
fn retire_ended_holder_process(original : EndedHolderResponsibility) -> Bool {
  guard original.channel is ChannelDescriptorsRetired &&
    original.journal.val is None else {
    return false
  }
  if original.process_retirement is HolderStopPending {
    match original.original.spawn_custody.poll_stop() {
      Ok(Some(stop)) => original.process_retirement = HolderStopPinned(stop)
      _ => return false
    }
  }
  if original.process_retirement is HolderStopPinned(stop) {
    guard stop.require_current(original.original.spawn_custody) is Ok(_) else {
      return false
    }
    guard stop.close() else { return false }
    original.process_retirement = HolderStopAnchorRetired
  }
  if original.process_retirement is HolderStopAnchorRetired {
    guard original.original.spawn_custody.cleanup() else { return false }
    original.process_retirement = HolderProcessRetired
  }
  original.process_retirement is HolderProcessRetired
}

///|
/// Reuse the same physical reader or failed constructor before considering
/// a new journal view. A report ACK is not constructor cleanup evidence.
fn open_ended_holder_observation_journal(
  original : EndedHolderResponsibility,
  environment : ControlEnvironment,
) -> @journal.Journal? {
  match original.journal.val {
    Some(ReplayJournalHandle(value)) => Some(value)
    Some(ReplayJournalOpenFailure(_)) => None
    None =>
      if original.report_evidence is OriginalStatusAcknowledged {
        None
      } else {
        open_control_replay_journal(environment, original.journal)
      }
  }
}

///|
/// One original status/checked-close pass. A failed close keeps the same
/// journal; no new journal is opened and no HTTP report is repeated after ACK.
fn observe_ended_holder(
  original : EndedHolderResponsibility,
  environment : ControlEnvironment,
  client : @http.Client,
  observation_url : String,
) -> Unit {
  if original.journal.val is None &&
    original.report_evidence is OriginalStatusAcknowledged {
    return
  }
  let journal = match
    open_ended_holder_observation_journal(original, environment) {
    Some(value) => value
    None => {
      // A failed constructor still belongs to this ended holder. One checked
      // cleanup pass may retire it, but never issues a status report or opens
      // a replacement reader in this same pass.
      ignore(retry_control_replay_journal_cleanup(original.journal))
      report("observation-pending", [
        ("attempt", original.original.attempt),
        ("reason", "journal-open"),
      ])
      return
    }
  }
  if original.report_evidence is OriginalStatusPending {
    match journal.require(original.original.request) {
      Ok(record) =>
        original.startability = Some(
          @remote.remote_runtime_record_startable(record),
        )
      Err(_) => () // Unreadable is not proof that starting is safe.
    }
    match
      @client.acknowledge_status(
        journal,
        client,
        observation_url,
        original.original.request,
      ) {
      Ok(Some(record)) => {
        original.report_evidence = OriginalStatusAcknowledged
        original.startability = Some(
          @remote.remote_runtime_record_startable(record),
        )
      }
      Ok(None) => original.report_evidence = OriginalStatusAcknowledged
      Err(issue) =>
        report("observation-pending", [
          ("attempt", original.original.attempt),
          ("reason", client_code(issue)),
        ])
    }
  }
  if !retry_control_replay_journal_cleanup(original.journal) {
    report("observation-cleanup-pending", [
      ("attempt", original.original.attempt),
      ("reason", "original-journal-close"),
    ])
  }
}

///|
/// A status ACK is only one fact. The same executor slot separately confirms
/// descendant stop, and its current named hold must still be valid. Returning
/// true releases controller admission only, never a task/Store reservation.
fn ended_holder_can_leave_window(
  original : EndedHolderResponsibility,
  slot : @slot.NativeExecutorSlot,
  slot_progress : Ref[ControlTerminalClose],
) -> Bool {
  guard original.original.releases.is_empty() &&
    original.channel is ChannelDescriptorsRetired &&
    original.report_evidence is OriginalStatusAcknowledged &&
    original.startability is Some(_) &&
    original.journal.val is None else {
    return false
  }
  guard retire_ended_holder_process(original) else { return false }
  guard slot.try_acquire() == Ok(true) && slot.verify_current_hold() == Ok(()) else {
    return false
  }
  // Return this exact controller descriptor after its current stop fence.
  // Stopped recovery owns a separate descriptor for the same named Slot;
  // retaining this lock would prevent it from discharging saved cancellation.
  // A failed close preserves both the ended responsibility and its progress.
  retry_control_slot_close(slot, slot_progress)
}

///|
/// Private lifetime handoff inside the existing controller, not another
/// recovery Owner/queue. Original reports, physical objects and slot scope
/// remain alive when the terminal control boundary cannot confirm retirement.
priv struct ControlEndedHolderLifetime {
  ended : Array[EndedHolderResponsibility]
  live : Ref[RunningHolder?]
  environment : ControlEnvironment
  client : @http.Client
  observation_url : String
  slot_path : String
  mut slot : @slot.NativeExecutorSlot
  mut slot_progress : Ref[ControlTerminalClose]
  mut orphan_store : @publication_store.Store?
  recovery : Ref[StoppedReleaseRecovery?]
  recovery_cursor : Ref[String]
  matches : @argparse.Matches
  recovery_close_failures : Ref[Int32]
  mut pending_custody : PendingBundleCustody?
  replay_journal : Ref[ControlReplayJournalCustody?]
  pending_spawn : Ref[@slot.NativeScopedExecutorHolder?]
  failed_orphan_store : Ref[
    @publication_store.NativePublicationStoreOpenFailure?,
  ]
}

///|
// The shutdown grace period has ended and the controller cannot relay
// another frame. A holder serving completed output may still await EOF.
// Channel close remembers a lost ACK. Only an observed child exit can
// transfer this same owner to the existing stop and report checks.
fn poll_terminal_holder(holder : RunningHolder) -> EndedHolderResponsibility? {
  ignore(holder.channel.close())
  match holder.child.wait(false) {
    Ok(Some(_)) => Some(retain_ended_holder(holder))
    Ok(None) | Err(_) => None
  }
}

///|
fn retry_control_ended_holder_lifetime(
  original : ControlEndedHolderLifetime,
) -> Bool {
  if original.pending_spawn.val is Some(same) {
    guard same.cleanup() else { return false }
    original.pending_spawn.val = None
  }
  guard retry_control_orphan_store_cleanup(
    original.failed_orphan_store,
    original.replay_journal,
    original.slot,
    original.slot_progress,
  ) else {
    return false
  }
  guard retry_control_replay_journal_cleanup(original.replay_journal) else {
    return false
  }
  if original.live.val is Some(holder) {
    guard poll_terminal_holder(holder) is Some(ended) else { return false }
    original.ended.push(ended)
    original.live.val = None
  }
  if original.orphan_store is Some(store) {
    // Retires this original handle only. Output intents and reservations are
    // still durable; no physical payload deletion is inferred from close ACK.
    guard store.close() is Ok(_) else { return false }
    original.orphan_store = None
  }
  if original.recovery.val is Some(owner) {
    if !(owner.terminal_close is RecoveryTerminalOpen) {
      guard retry_stopped_recovery_terminal_close(owner, original.recovery) else {
        return false
      }
    } else {
      // Select only from this existing Owner's original durable journal. Never
      // reconstruct a request from a candidate wire/current Program or a hash.
      let record = match
        owner.journal.recover_after(original.recovery_cursor.val) {
        Ok(Some((key, record))) => {
          original.recovery_cursor.val = key
          record
        }
        Ok(None) => {
          original.recovery_cursor.val = ""
          return false
        }
        Err(_) => return false
      }
      let request = @remote.dispatch_record_request(record)
      if @remote.dispatch_request_identity(request) != owner.request_identity {
        return false
      }
      let completed = recover_stopped_release(
        original.matches,
        original.environment,
        request,
        original.recovery,
        original.recovery_close_failures,
      ) catch {
        CommandStop(_) => false // The same original Owner remains in recovery.
      }
      guard completed else { return false }
    }
  }
  match original.pending_custody {
    Some(Retiring(same)) => {
      original.pending_custody = advance_control_bundle_custody_cleanup(same)
      // Reporting is a separate later pass; cleanup ACK is not report ACK.
      return false
    }
    Some(Unconfirmed(_)) => return false
    Some(Responding(report)) => {
      let (remaining, _) = @agent.advance_native_bundle_custody_report(
        Some(report),
        (delivery, response) => {
          @client.report_bundle_custody(
            original.client,
            original.observation_url,
            delivery,
            response,
          )
        },
      )
      original.pending_custody = remaining.map(value => Responding(value))
      guard original.pending_custody is None else { return false }
    }
    Some(Waiting(_)) =>
      // No completed response/ACK exists. Keep the original delivery duty;
      // shutdown never turns a not-yet-performed operation into success.
      return false
    None => ()
  }
  for ended in original.ended {
    observe_ended_holder(
      ended,
      original.environment,
      original.client,
      original.observation_url,
    )
    guard retire_ended_holder_process(ended) else { return false }
  }
  if !original.slot.is_open() {
    // Same configured slot path, as in the ordinary controller. A failed
    // opener never discards the original ended/live responsibility.
    match @slot.open_native_executor_slot(original.slot_path) {
      Ok(value) => {
        original.slot = value
        original.slot_progress = Ref(ControlSlotPending)
      }
      Err(_) => return false
    }
  }
  let current_delegation = delegation(
    original.matches,
    budget(original.matches),
  ) catch {
    CommandStop(_) => return false
  }
  for ended in original.ended {
    guard begin_ended_holder_releases(
      ended,
      original.environment,
      original.slot,
      current_delegation,
    ) else {
      return false
    }
  }
  if original.ended.any(ended => !ended.original.releases.is_empty()) {
    // The existing stopped recovery acquires its own Slot. Return this exact
    // control Slot first; its checked close is not a Run/resource ACK.
    retain_control_reclaim_slot_close(original.slot, original.slot_progress)
    for ended in original.ended {
      let released = finish_ended_holder_releases(
        ended,
        original.matches,
        original.environment,
        current_delegation,
        original.recovery,
        original.recovery_close_failures,
        original.client,
        original.observation_url,
      ) catch {
        CommandStop(_) => false
      }
      guard released else { return false }
    }
    return false // Reopen the control Slot through the existing next pass.
  }
  let remaining = original.ended.filter(ended => {
    observe_ended_holder(
      ended,
      original.environment,
      original.client,
      original.observation_url,
    )
    !ended_holder_can_leave_window(ended, original.slot, original.slot_progress)
  })
  original.ended.clear()
  original.ended.append(remaining)
  original.ended.is_empty()
}

///|
fn retain_control_ended_holder_lifetime(
  ended : Array[EndedHolderResponsibility],
  live : RunningHolder?,
  environment : ControlEnvironment,
  client : @http.Client,
  observation_url : String,
  slot : @slot.NativeExecutorSlot,
  slot_path : String,
  orphan_store : @publication_store.Store?,
  recovery : Ref[StoppedReleaseRecovery?],
  matches : @argparse.Matches,
  recovery_close_failures : Ref[Int32],
  pending_custody : PendingBundleCustody?,
  replay_journal : Ref[ControlReplayJournalCustody?],
  pending_spawn : Ref[@slot.NativeScopedExecutorHolder?],
  failed_orphan_store : Ref[
    @publication_store.NativePublicationStoreOpenFailure?,
  ],
  slot_progress : Ref[ControlTerminalClose],
  cleanup_wait_ms : Int32,
) -> (@slot.NativeExecutorSlot, Ref[ControlTerminalClose]) {
  let original : ControlEndedHolderLifetime = {
    ended,
    live: Ref(live),
    environment,
    client,
    observation_url,
    slot,
    slot_progress,
    slot_path,
    orphan_store,
    recovery,
    recovery_cursor: Ref(""),
    matches,
    recovery_close_failures,
    pending_custody,
    replay_journal,
    pending_spawn,
    failed_orphan_store,
  }
  install_partial_holder_cleanup_signal()
  ignore(
    retain_holder_cleanup_lifetime(
      original,
      retry_control_ended_holder_lifetime,
      () => CleanupInputEnded,
      // A peer Slot/Store release or an ACKed internal phase does not send a
      // second SIGTERM. Drive only this SAME controller custody at the existing
      // positive shutdown pace; false/unknown close remains pending. Generic
      // holder cleanup retains its original channel/signal-driven policy.
      () => @slot.native_wait_milliseconds(cleanup_wait_ms),
      (custody, _) => {
        report("control-cleanup-pending", [
          ("ended", custody.ended.length().to_string()),
          ("live", (custody.live.val is Some(_)).to_string()),
        ])
      },
    ),
  )
  (original.slot, original.slot_progress)
}
