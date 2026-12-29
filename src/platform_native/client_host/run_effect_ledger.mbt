///|
fn native_client_effect_ledger_limits() -> @checkpoint.WireLimits {
  native_client_effect_storage_profile.ledger
}

///|
fn effect_ledger_head(
  entries : Array[@effect.EffectLedgerEntry],
  locator_cid : String,
) -> @effect.EffectLedgerEntry? {
  let mut head = None
  for entry in entries {
    if @effect.effect_ledger_entry_locator_cid(entry) == locator_cid {
      head = Some(entry)
    }
  }
  head
}

///|
/// Bounded independent physical custody, not another Ledger state machine.
/// Only formal identity strings are framed; authored values are never altered.
fn native_effect_witness_checkpoint(
  record : NativeClientRunRecord,
) -> @host.ClientCheckpointJournalRecord? {
  guard record.checkpoint is Some(checkpoint) &&
    @host.client_effect_history_work_fits(
      checkpoint.effect_ledger.length().to_int64(),
    ) else {
    return None
  }
  Some(checkpoint)
}

///|
fn effect_ledger_custody_body(record : NativeClientRunRecord) -> Bytes? {
  native_effect_witness_checkpoint(record).bind(checkpoint => {
    @host.client_effect_ledger_base_witness(
      record.request,
      record.definition,
      checkpoint,
    )
  })
}

///|
// Model and preflight waiting have their own admitted continuations.
// A target read can precede the first Effect witness for this Run.
fn NativeClientRunRecord::effect_witness_checkpoint(
  self : Self,
) -> NativeClientCheckpointRecord? {
  self.checkpoint.filter(checkpoint => {
    checkpoint.artifact.checkpoint.kind != @checkpoint.ModelInvocation &&
    !(checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    checkpoint.effect_authorization is Some(_))
  })
}

///|
fn confirm_effect_ledger_custody(
  database : @sqlite.Database,
  record : NativeClientRunRecord,
  reads~ : NativeClientJournalReadAccess? = None,
  ledger_write~ : NativeEffectLedgerWrite? = None,
  observed_progress~ : @host.ClientEffectLedgerProgress? = None,
) -> Result[Array[@effect.EffectLedgerEntry]?, NativeClientRunJournalIssue] {
  let key = @host.client_request_scope_cid(record.request)
  let read_original = match reads {
    None =>
      (table, key, bound) => database.read_with_body_limit(table, key, bound)
    Some(access) if physical_equal(database, access.database) =>
      access.read_bounded
    Some(_) => return Err(Physical(@sqlite.Collision))
  }
  let stored = read_original(
    "client_effect_custody",
    key,
    @host.CLIENT_EFFECT_LEDGER_WITNESS_BYTES,
  )
  guard record.effect_witness_checkpoint() is Some(checkpoint) else {
    guard record.checkpoint is None ||
      record.checkpoint.unwrap().effect_ledger.is_empty() else {
      return Err(CustodyLost)
    }
    return match stored {
      Err(@sqlite.NotFound) => Ok(None)
      Err(issue) => Err(Physical(issue))
      Ok(saved) if record.checkpoint is None && !record.checkpoint_companion =>
        @host.confirm_client_direct_effect_ledger_custody(
          record.journal_encoding(None),
          { key, body: saved.body, revision: saved.revision, },
          (table, key, bound) => {
            match read_original(table, key, bound) {
              Ok(row) =>
                Ok(Some({ key, body: row.body, revision: row.revision, }))
              Err(@sqlite.NotFound) => Ok(None)
              Err(issue) => Err(NativeClientRunJournalIssue::Physical(issue))
            }
          },
          (bytes, nodes, depth) => {
            guard run_metadata_construction(database, reads) is Some(fund) else {
              return Ok(())
            }
            guard native_metadata_string_writer_working(
                bytes,
                bytes.to_int64(),
                nodes,
                depth,
              )
              is Some((retained, execution, raw)) &&
              fund(retained, execution, raw) is Ok(_) else {
              return Err(@host.CapacityExceeded)
            }
            Ok(())
          },
          observation=record.observation_original.map(value => value.observation),
        )
        .map(value => Some(value))
        .map_err(issue => {
          match issue {
            DispatchRead(issue) => issue
            _ => CustodyLost
          }
        })
      Ok(_) => Err(CustodyLost)
    }
  }
  // Do not reserve an index for a claim before the first row exists.
  let ledger_write = ledger_write.filter(write => {
    write.locator is Some(_) || !checkpoint.effect_ledger.is_empty()
  })
  let progress = match ledger_write {
    Some(write) => write.progress
    None => observed_progress
  }
  let (body, revision) = if progress is Some(progress) {
    guard progress.witness(record.request, record.definition, checkpoint)
      is Some(expected) else {
      return Err(CustodyLost)
    }
    (expected.body, expected.revision)
  } else {
    if ledger_write is Some(_) {
      let mut dispatches = 0
      for entry in checkpoint.effect_ledger {
        if entry.state is @effect.Dispatching {
          dispatches += 1
        }
      }
      match
        prepare_native_effect_ledger_progress(
          run_metadata_construction(database, reads),
          0,
          checkpoint.effect_ledger.length(),
          dispatches,
          opening=true,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    let retain = ledger_write.map(write => {
      progress => write.progress = Some(progress)
    })
    match
      effect_ledger_custody_with_responses(database, record, reads~, retain~) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  match stored {
    Ok(saved) if saved.body == body && saved.revision == revision => {
      if ledger_write is Some(write) && write.custody is None {
        write.custody = Some(saved)
        write.count = checkpoint.effect_ledger.length()
      }
      Ok(Some(checkpoint.effect_ledger))
    }
    Err(@sqlite.NotFound) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
    _ => Err(CustodyLost)
  }
}

///|
fn NativeClientRunJournal::save_effect_ledger(
  self : NativeClientRunJournal,
  original : NativeClientRunRecord,
  checkpoint : @host.ClientCheckpointJournalRecord,
  operations~ : NativeClientJournalOperationAccess,
  ledger_write~ : NativeEffectLedgerWrite? = None,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)

  let next = { ..original, checkpoint: Some(checkpoint), }
  let key = @host.client_request_scope_cid(original.request)
  let (body, witness) = match ledger_write {
    Some(write) => {
      guard write.custody is Some(prior) &&
        write.progress is Some(progress) &&
        progress.witness(original.request, original.definition, checkpoint)
        is Some(current) &&
        current.revision == prior.revision + 1L else {
        return Err(CustodyLost)
      }
      (current.body, prior)
    }
    None => {
      match confirm_effect_ledger_custody(self.database, original, reads~) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      let (body, _) = match
        effect_ledger_custody_with_responses(self.database, next, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let witness = match
        read_client_journal_value(
          self.database,
          "client_effect_custody",
          key,
          reads,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Physical(issue))
      }
      (body, witness)
    }
  }
  let before = match self.read_run_before_save(original, reads, ledger_write~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.invalidate_operation_record()
  match
    compare_exchange_client_journal_value(
      self.database,
      "client_effect_custody",
      key,
      witness.revision,
      body,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  self.save_observed_run(next, before, operations, ledger_write~)
}

///|
/// Original dispatch custody, not Provider authorization. The checked Native
/// write owner must independently validate the actual request, Preview,
/// current target/credential authority and cancellation immediately before
/// physical sending. This handle may retain a sent row's unknown observation
/// after cancellation or lease expiry; it cannot issue another dispatch.
struct NativeClientEffectDispatchClaim {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  checkpoint_cid : String
  resolution_cid : String
  dispatching : @effect.EffectLedgerEntry
  ledger_tip : Ref[NativeEffectLedgerTip?]
}

///|
pub enum NativeClientEffectRowDispatchAction {
  DispatchRecorded(NativeClientEffectDispatchClaim)
  OriginalRowRetained(@effect.EffectLedgerEntry)
  NoSend
}

///|
/// The existing common Ledger decides whether this original row is unsent.
/// Its exact prepared/dispatching chain is committed with the original Run
/// revision under the current resume fence. Commit uncertainty returns no
/// dispatch handle. No outcome, terminality or cleanup is inferred here.
fn NativeClientRunJournal::record_effect_row_dispatch_with_operations(
  self : NativeClientRunJournal,
  claim : NativeClientEffectResumeClaim,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  current : () -> Bool,
  clock : () -> Int64,
  operations : NativeClientJournalOperationAccess,
  retain_resume_grant? : NativeResumeEffectGrantRetention,
) -> Result[NativeClientEffectRowDispatchAction, NativeClientRunJournalIssue] {
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)

  if !current() {
    return Err(AuthorizationDenied)
  }
  self.with_effect_ledger_write(claim.ledger_tip, locator.cid, operations, write => {
    let ledger_write = Some(write)
    let at = clock()
    if !current() {
      return Err(AuthorizationDenied)
    }
    let record = match
      self.observe_effect_resume_locked(claim, at, reads~, ledger_write~) {
      Ok(ResumeCurrent(record)) => record
      Ok(ResumeSettlementOnly) => return Ok(NoSend)
      Ok(ResumeStale) => return Err(Checkpoint(StaleRevision))
      Err(issue) => return Err(issue)
    }
    guard record.checkpoint is Some(checkpoint) &&
      write.progress is Some(progress) else {
      return Err(CustodyLost)
    }
    let (entries, dispatching) = match
      @host.client_plan_effect_row_dispatch(
        claim.request,
        checkpoint,
        locator,
        key,
        basis,
        () => {
          @values.epoch_milliseconds_timestamp(at) is Some(timestamp) &&
          @checkpoint.resumed_approval_current(claim.approval, timestamp)
        },
        progress=Some(progress),
        before_append=count => {
          prepare_native_effect_ledger_progress(
            run_metadata_construction(self.database, reads),
            write.count,
            count,
            0,
          )
          is Ok(_)
        },
      ) {
      Ok(AppendEffectDispatch(entries, dispatching)) => (entries, dispatching)
      Ok(RetainEffectDispatch(original)) =>
        return Ok(OriginalRowRetained(original))
      Ok(NoEffectDispatch) => return Ok(NoSend)
      Err(EffectDispatchLedger(issue)) => return Err(Checkpoint(Ledger(issue)))
      Err(EffectDispatchCapacity) => return Err(CapacityExceeded)
      Err(InvalidEffectDispatch | EffectDispatchNeedsReconciliation) =>
        return Err(Checkpoint(InvalidMaterial))
    }
    // The verified prefix says nothing about this newly derived dispatch.
    // Neither a response nor an orphan File body can predate its first send.
    match
      read_client_effect_response_record(
        self.database,
        claim.request,
        dispatching.cid,
        reads~,
      ) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    // Only the proposed new dispatch can stage a grant. Both writes
    // roll back together if either custody update is refused.
    if retain_resume_grant is Some(retain) {
      match retain(operations, { record, entry: dispatching, }) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    match
      self.save_effect_ledger(
        record,
        { ..checkpoint, effect_ledger: entries, },
        operations~,
        ledger_write~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    Ok(
      DispatchRecorded({
        journal: self,
        request: claim.request,
        checkpoint_cid: claim.checkpoint_cid,
        resolution_cid: claim.resolution_cid,
        dispatching,
        ledger_tip: claim.ledger_tip,
      }),
    )
  })
}

///|
/// Preserve the original possibly-sent row's observation after authorization,
/// cancellation or lease changes. Only an opaque original dispatch handle can
/// do this. It cannot inspect another row, mark success or send/retry a call.
pub fn NativeClientRunJournal::record_effect_row_unknown(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
) -> Result[@effect.EffectLedgerEntry, NativeClientRunJournalIssue] {
  self.record_effect_row_unknown_with_operations(
    dispatch,
    standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::record_effect_row_unknown_with_operations(
  self : NativeClientRunJournal,
  dispatch : NativeClientEffectDispatchClaim,
  operations : NativeClientJournalOperationAccess,
  complete_only_if_cancelled~ : Bool = false,
  recovered? : (NativeClientEffectResumeClaim, () -> Int64),
  abandoned? : (
    String,
    @checkpoint.ResumeClaim,
    @effect.LogicalItemLocator,
    String,
  ),
) -> Result[@effect.EffectLedgerEntry, NativeClientRunJournalIssue] {
  if !physical_equal(self, dispatch.journal) {
    return Err(Checkpoint(InvalidMaterial))
  }
  if !physical_equal(self.database, operations.reads.database) {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  let locator = dispatch.dispatching.logical_item_locator_cid
  self.with_effect_ledger_write(dispatch.ledger_tip, locator, operations, write => {
    let ledger_write = Some(write)
    let record = match self.retained(dispatch.request, reads~, ledger_write~) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    guard record.checkpoint is Some(checkpoint) &&
      checkpoint.artifact.checkpoint_cid == dispatch.checkpoint_cid &&
      checkpoint.resolution_cid == Some(dispatch.resolution_cid) else {
      return Err(Checkpoint(InvalidMaterial))
    }
    guard write.progress is Some(progress) &&
      progress.contains_dispatch(dispatch.dispatching) &&
      progress.head(locator) is Some(head) else {
      return Err(CustodyLost)
    }
    if recovered is Some((claim, clock)) {
      // A previous generation can still deliver its saved response. Choose
      // Unknown only while this claim is current and the response is absent
      // in the same Journal transaction.
      let now = clock()
      guard claim.request == dispatch.request &&
        physical_equal(claim.journal, self) &&
        now >= 0L &&
        now <= 9007199254740991L &&
        observe_current_effect_resume(record, claim, now) is ResumeCurrent(_) else {
        return Err(AuthorizationDenied)
      }
      match
        read_client_effect_response_record(
          self.database,
          dispatch.request,
          dispatch.dispatching.cid,
          reads~,
        ) {
        Ok(None) if progress.response_pending(dispatch.dispatching) => ()
        Ok(None) => return Err(CustodyLost)
        Ok(Some(_)) => return Err(Checkpoint(NeedsOriginalContinuation))
        Err(issue) => return Err(issue)
      }
    }
    let unknown = match @host.client_effect_unknown_successor(head) {
      Ok(value) => value
      Err(issue) => return Err(Checkpoint(Ledger(issue)))
    }
    let mut next = checkpoint
    if abandoned is Some((intent_id, claim, locator, at)) &&
      (!complete_only_if_cancelled || record.cancellation_requested()) {
      guard unknown.attempt_sequence == dispatch.dispatching.attempt_sequence else {
        return Err(Checkpoint(InvalidMaterial))
      }
      // Record the unknown row even if the lease has expired. Only the
      // original generation may conclude its continuation.
      if checkpoint.state.status == @publication.Resuming &&
        checkpoint.resume_intent_id == Some(intent_id) &&
        checkpoint.resume_intent is Some(intent) &&
        intent.state == @checkpoint.ResumeClaimed &&
        intent.generation == claim.generation &&
        intent.claimant == claim.claimant {
        let effects = checkpoint.unknown_effects.copy()
        if !effects.contains(locator.effect_id) {
          effects.push(locator.effect_id)
        }
        next = match
          @host.complete_unpublished_effect_checkpoint(
            {
              ..checkpoint,
              resume_intent: Some({
                ..intent,
                state: @checkpoint.ResumeCompleted,
              }),
            },
            at,
            effects,
          ) {
          Ok(value) => value
          Err(_) => return Err(Checkpoint(InvalidMaterial))
        }
      }
    }
    if unknown.cid != head.cid {
      if !@host.client_effect_history_work_fits(
          checkpoint.effect_ledger.length().to_int64() + 1L,
        ) {
        return Err(CapacityExceeded)
      }
      match
        prepare_native_effect_ledger_progress(
          run_metadata_construction(self.database, reads),
          write.count,
          1,
          0,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      guard progress.append_unknown(dispatch.dispatching, unknown)
        is Some(retained) else {
        return Err(CustodyLost)
      }
      next = { ..next, effect_ledger: retained, }
    } else {
      if next.state.status == checkpoint.state.status {
        return Ok(head)
      }
      // Cancellation can conclude a previously observed Unknown. Its
      // lifecycle CAS must not advance a byte-identical Ledger witness.
      let before = match
        self.read_run_before_save(record, reads, ledger_write~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      return self
        .save_observed_run(
          { ..record, checkpoint: Some(next), },
          before,
          operations,
          ledger_write~,
        )
        .map(_ => head)
    }
    self
    .save_effect_ledger(record, next, operations~, ledger_write~)
    .map(_ => unknown)
  })
}

///|
/// Lookup never opens a Provider or emits a replacement dispatch. The caller
/// supplies current Run disclosure authority, not a saved cursor/claim grant.
pub fn NativeClientRunJournal::lookup_effect_row(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  locator : @effect.LogicalItemLocator,
  current : () -> Bool,
) -> Result[@effect.EffectLedgerEntry?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.transaction(() => {
    let record = match self.retained(request) {
      Ok(Some(value)) => value
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    if locator.logical_request_scope_cid !=
      @host.client_request_scope_cid(request) {
      return Err(Checkpoint(InvalidMaterial))
    }
    guard record.checkpoint is Some(checkpoint) else { return Err(CustodyLost) }
    Ok(
      effect_ledger_head(
        checkpoint.effect_ledger,
        @effect.logical_item_locator_cid(locator),
      ),
    )
  })
}

///|
/// Restore observation custody for the exact original possibly-sent attempt.
/// A retained row is not a fresh dispatch claim. Current Run disclosure is
/// required; current write approval and lease ownership confer no additional
/// rights here. The restored handle can retain unknown observations, not send.
pub fn NativeClientRunJournal::restore_effect_row_observation(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  locator : @effect.LogicalItemLocator,
  current : () -> Bool,
) -> Result[NativeClientEffectDispatchClaim?, NativeClientRunJournalIssue] {
  let authorized = current()
  if !authorized {
    return Err(AuthorizationDenied)
  }
  let reads = standalone_journal_access(self.database).reads
  self.transaction_with_reads(
    () => {
      self.restore_effect_row_observation_in_original_snapshot(
        request,
        locator,
        () => authorized,
        reads,
      )
    },
    reads=Some(reads),
  )
}

///|
/// Restore the original dispatch from the caller's active Journal snapshot.
/// Only the snapshot owner can return its Read or confirm that return.
fn NativeClientRunJournal::restore_effect_row_observation_in_original_snapshot(
  self : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  locator : @effect.LogicalItemLocator,
  current : () -> Bool,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientEffectDispatchClaim?, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, reads.database) {
    return Err(CustodyLost)
  }
  // A newly entered snapshot selects its own original Run revision.
  self.invalidate_operation_run()
  let record = match self.retained(request, reads=Some(reads)) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  if locator.logical_request_scope_cid !=
    @host.client_request_scope_cid(request) {
    return Err(Checkpoint(InvalidMaterial))
  }
  self.effect_row_observation_from_retained(
    record,
    @effect.logical_item_locator_cid(locator),
  )
}

///|
fn NativeClientRunJournal::effect_row_observation_from_retained(
  self : Self,
  record : NativeClientRunRecord,
  locator_cid : String,
  progress? : @host.ClientEffectLedgerProgress,
) -> Result[NativeClientEffectDispatchClaim?, NativeClientRunJournalIssue] {
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.resolution_cid is Some(resolution_cid) else {
    return Err(CustodyLost)
  }
  let entries = match progress {
    Some(index) => index.history(locator_cid)
    None => checkpoint.effect_ledger
  }
  guard effect_ledger_head(entries, locator_cid) is Some(head) else {
    // Missing head grants neither sending nor evidence of non-execution.
    return Ok(None)
  }
  let state = @effect.effect_ledger_entry_state_code(head)
  if state < 1 || state > 5 {
    return Err(Checkpoint(InvalidMaterial))
  }
  let original = entries.filter(entry => {
    @effect.effect_ledger_entry_locator_cid(entry) == locator_cid &&
    entry.attempt_sequence == head.attempt_sequence &&
    @effect.effect_ledger_entry_state_code(entry) == 1
  })
  if original.length() != 1 {
    return Err(CustodyLost)
  }
  Ok(
    Some({
      journal: self,
      request: record.request,
      checkpoint_cid: checkpoint.artifact.checkpoint_cid,
      resolution_cid,
      dispatching: original[0],
      ledger_tip: Ref(None),
    }),
  )
}
