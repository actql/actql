///|
/// Only a newly acknowledged resume claim can back the acquisition that was
/// held at preflight. It never fills the first physical start field.
priv struct NativePendingSourceReadHandoff {
  store : @publication_store.Store
  namespace_id : String
  decisions : @strategy_view.BoundSourceDecisions
  update : @host.ClientSourceReviewProgressUpdate
}

///|
priv enum NativeSourceReadHandoff {
  WaitingSourceHandoff
  ReadySourceHandoff(NativePendingSourceReadHandoff)
  SourceHandoffRecorded
}

///|
priv struct NativeLocalTargetReadClaim {
  lease : NativeClientEffectResumeClaim
  review : @host.ClientEffectReadReview
  permit : @host.ClientEffectReadPermit
  answer_origin : NativeLocalCheckpointAnswerOrigin
  current : () -> Bool
  clock : () -> Int64
  mut entered : Bool
  mut source_handoff : NativeSourceReadHandoff
  mut ledger_revision : Int64?
  // The predecessor's authenticated locator revision and its acknowledged
  // successor's CID. A staged or ambiguous Write conveys neither.
  mut replaced_wait : (Int64, String)?
}

///|
/// Identify the target for which this Work still owns the control Read.
/// Only the signed answer and its original ledger can establish a duplicate.
pub fn NativeLocalFileEffectWork::active_target_checkpoint(
  self : Self,
) -> String? {
  guard self.source_start is Some(start) &&
    start.target_claim() is Some(claim) &&
    claim.ledger_revision is None &&
    claim.replaced_wait is None else {
    return None
  }
  Some(claim.lease.checkpoint_cid)
}

///|
/// Retain the acknowledged ReadAccess claim's last original revision for
/// the caller observing a returned continuation.
pub fn NativeLocalFileEffectWork::target_read_observation_window(
  self : Self,
) -> (Int64, Int64)? {
  guard self.source_start is Some(start) &&
    start.target_claim() is Some(claim) &&
    claim.ledger_revision is None &&
    claim.replaced_wait is None else {
    return None
  }
  Some((start.observed_revision, claim.lease.acknowledged_expiry_ms))
}

///|
/// An authenticated predecessor can be staged only while the very same
/// acknowledged lease, signed approval and registration remain current.
fn NativeLocalTargetReadClaim::current_before_commit(self : Self) -> Bool {
  guard self.ledger_revision is None && (self.current)() else { return false }
  let now = (self.clock)()
  now < self.lease.acknowledged_expiry_ms &&
  @values.epoch_milliseconds_timestamp(now) is Some(at) &&
  @checkpoint.resumed_approval_current(self.lease.approval, at)
}

///|
fn NativeLocalTargetReadClaim::replacement_expired(
  self : Self,
  now : Int64,
) -> Bool {
  now >= self.lease.acknowledged_expiry_ms ||
  (
    @values.epoch_milliseconds_timestamp(now) is Some(at) &&
    self.lease.approval.expires_at is Some(expires) &&
    at >= expires
  )
}

///|
fn NativeLocalTargetReadClaim::require_current_replacement(
  self : Self,
  now : Int64,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if self.replacement_expired(now) {
    return Err(Checkpoint(Expired))
  }
  guard self.ledger_revision is None &&
    (self.current)() &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) &&
    @checkpoint.resumed_approval_current(self.lease.approval, at) else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}

///|
fn NativeLocalTargetReadClaim::owns_wait(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  let now = (self.clock)()
  let lease = self.lease
  self.ledger_revision is None &&
  record.request == lease.request &&
  !record.cancellation_requested() &&
  record.checkpoint is Some(checkpoint) &&
  checkpoint.artifact.checkpoint_cid == lease.checkpoint_cid &&
  checkpoint.artifact.checkpoint.checkpoint_id == self.review.checkpoint_id &&
  checkpoint.binding == self.review.resume_binding() &&
  checkpoint.source_read_entered_generation ==
  (if self.entered { Some(lease.claim.generation) } else { None }) &&
  checkpoint.resolution_cid == Some(lease.resolution_cid) &&
  checkpoint.resume_intent_id == Some(lease.intent_id) &&
  checkpoint.state.status == @publication.Resuming &&
  !checkpoint.settlement_only &&
  checkpoint.resume_intent is Some(intent) &&
  @checkpoint.decide_resume_fence(intent, lease.claim, now) ==
  @checkpoint.FenceCurrent &&
  @values.epoch_milliseconds_timestamp(now) is Some(at) &&
  @checkpoint.resumed_approval_current(lease.approval, at)
}

///|
fn NativeClientWorkFirstStart::owns_execution(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  match self.origin {
    ModelEffectContinuation(owner) =>
      owner.ledger_revision == Some(record.revision) &&
      record.checkpoint is None &&
      owner.claim.matches_run(record)
    FirstPhysicalStart(_, _) | ObservedModelTerminal =>
      record.checkpoint is None && record.revision >= self.observed_revision
    TargetReadContinuation({ source_handoff: SourceHandoffRecorded, .. }) =>
      record.checkpoint is None && record.revision >= self.observed_revision
    TargetReadContinuation(claim) if claim.ledger_revision is Some(revision) =>
      record.checkpoint is None &&
      record.revision == revision &&
      claim.lease.request == record.request &&
      physical_equal(self.journal, claim.lease.journal)
    TargetReadContinuation(claim) =>
      record.revision == self.observed_revision &&
      physical_equal(self.journal, claim.lease.journal) &&
      claim.owns_wait(record)
  }
}

///|
fn NativeClientWorkFirstStart::direct_dispatch_revision(self : Self) -> Int64? {
  match self.origin {
    FirstPhysicalStart(_, _)
    | TargetReadContinuation({ source_handoff: SourceHandoffRecorded, .. }) =>
      Some(self.observed_revision)
    ObservedModelTerminal => None
    TargetReadContinuation(claim) => claim.ledger_revision
    ModelEffectContinuation(owner) => owner.ledger_revision
  }
}

///|
/// Reuse the journal's checked locator reader for active and archived
/// targets. An absent locator is distinct from a present, invalid one.
fn NativeLocalJournalCapture::preflight_read_row(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  binding : String,
  request : @host.ClientRequestIdentity,
  checkpoint_id : String,
) -> Result[
  (@host.ClientJournalPhysicalRow, @host.ClientEffectClosedOriginal)?,
  NativeClientRunJournalIssue,
] {
  let scope = @host.client_request_authority_scope_cid(request)
  let locator = match
    client_journal_read(
      host.database,
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, checkpoint_id),
      reads=Some(queries.access()),
    ) {
    Ok(None) => return Ok(None)
    Ok(Some(row)) => row
    Err(issue) => return Err(issue)
  }
  match
    self.read_checkpoint_at_locator(
      host,
      queries,
      namespace_id,
      scope,
      binding,
      locator,
      retain_output=true,
    ) {
    Ok(
      Some(
        TargetReadReview(ClosedEffect(original))
        | SourceReadReview(ClosedEffect(original)),
      ),
    ) if original.request == request &&
      original.checkpoint.artifact.checkpoint.checkpoint_id == checkpoint_id =>
      Ok(Some((locator, original)))
    Ok(_) => Err(CustodyLost)
    Err(issue) => Err(issue)
  }
}

///|
fn NativeLocalJournalCapture::target_resume_in_write(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  binding : String,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  replacing~ : Bool = false,
) -> Result[
  (@host.ClientJournalPhysicalRow, @host.ClientEffectTargetResume),
  NativeClientRunJournalIssue,
] {
  guard host.journal.transaction_active &&
    physical_equal(claim.lease.journal, host.journal) &&
    physical_equal(start.journal, host.journal) &&
    start.request == claim.lease.request else {
    return Err(ForeignRun)
  }
  if replacing {
    if claim.require_current_replacement((claim.clock)()) is Err(issue) {
      return Err(issue)
    }
  } else if !claim.current_before_commit() {
    return Err(ForeignRun)
  }
  let (locator, closed) = match
    self.preflight_read_row(
      host,
      queries,
      namespace_id,
      binding,
      start.request,
      claim.review.checkpoint_id,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard closed.current is Some((row, _)) &&
    row.revision == start.observed_revision &&
    closed.checkpoint.artifact.checkpoint_cid == claim.lease.checkpoint_cid &&
    closed.checkpoint.resolution_cid == Some(claim.lease.resolution_cid) else {
    return Err(Checkpoint(StaleRevision))
  }
  let now = (claim.clock)()
  if replacing && claim.replacement_expired(now) {
    return Err(Checkpoint(Expired))
  }
  closed
  .admit_target_resume(
    start.request,
    claim.permit,
    claim.lease.intent_id,
    claim.lease.claim,
    binding,
    now,
  )
  .map(value => (locator, value))
  .map_err(_ => Checkpoint(NeedsOriginalContinuation))
}

///|
/// The encrypted review, old signed locator, new waiting indexes and Run
/// share the original journal Write and its single acknowledgement.
fn NativeLocalJournalCapture::wait_after_target_read(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  binding : String,
  first : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  persisted : @checkpoint.PersistedCheckpoint,
  next_binding : @checkpoint.ResumeBinding,
  target : @host.ClientEffectReadWaiting?,
  current : () -> Bool,
  stage : () -> Result[Unit, NativeClientRunJournalIssue],
  source_update : @host.ClientSourceReviewProgressUpdate?,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  let reads = Some(queries.access())
  host.journal
  .transaction_with_reads(
    () => {
      if !current() {
        return Err(AuthorizationDenied)
      }
      let (locator, prior) = match
        self.target_resume_in_write(
          host,
          queries,
          namespace_id,
          binding,
          first,
          claim,
          replacing=true,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let now = (claim.clock)()
      if claim.replacement_expired(now) {
        return Err(Checkpoint(Expired))
      }
      guard @values.epoch_milliseconds_timestamp(now) is Some(at) else {
        return Err(AuthorizationDenied)
      }
      let construction_unavailable = Ref(false)
      let replacement = match
        prior.prepare_waiting(
          locator,
          persisted.artifact,
          next_binding,
          target,
          at,
          (bytes, nodes, depth) => {
            self.fund_checkpoint_replacement(
              bytes, nodes, depth, construction_unavailable,
            )
          },
          construction => queries.prepare_run_decode(construction),
          source_update~,
        ) {
        Ok(value) => value
        Err(ReplacementCapacityExceeded) if construction_unavailable.val =>
          return Err(CustodyLost)
        Err(ReplacementCapacityExceeded) => return Err(CapacityExceeded)
        Err(ReplacementLeaseEnded) => return Err(Checkpoint(Expired))
        Err(_) => return Err(Checkpoint(NeedsOriginalContinuation))
      }
      host.journal.stage_original_waiting_replacement(
        queries,
        first.request,
        first.observed_revision,
        replacement,
        () => Some((claim.clock)()),
        now => {
          if !current() {
            return Err(AuthorizationDenied)
          }
          claim.require_current_replacement(now)
        },
        stage,
      )
    },
    reads~,
  )
  .map(pair => {
    claim.replaced_wait = Some((pair.1, persisted.artifact.checkpoint_cid))
    pair.0
  })
}

///|
/// Stage the approval handoff inside the original Source or Model entry
/// Write. The physical entry owner applies the acknowledgement after COMMIT.
fn NativeLocalJournalCapture::stage_source_read_handoff(
  self : Self,
  host : NativeLocalHostConnection,
  operations : NativeClientJournalOperationAccess,
  first : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  original : NativePendingSourceReadHandoff,
  entry : @host.ClientSourceApprovalHandoff,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Int64, NativeClientRunJournalIssue] {
  guard host.journal.transaction_active && operations.queries is Some(queries) else {
    return Err(CustodyLost)
  }
  if current() is Err(issue) {
    return Err(issue)
  }
  let binding = match
    run_observation_store_binding(original.store, original.namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (locator, predecessor) = match
    self.target_resume_in_write(
      host,
      queries,
      original.namespace_id,
      binding,
      first,
      claim,
      replacing=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let now = (claim.clock)()
  guard @values.epoch_milliseconds_timestamp(now) is Some(at) else {
    return Err(AuthorizationDenied)
  }
  let construction_unavailable = Ref(false)
  let plan = match
    predecessor.prepare_source_handoff(locator, original.update, entry, at, (
      bytes,
      nodes,
      depth,
    ) => {
      self.fund_checkpoint_replacement(
        bytes, nodes, depth, construction_unavailable,
      )
    }) {
    Ok(value) => value
    Err(ReplacementCapacityExceeded) if construction_unavailable.val =>
      return Err(CustodyLost)
    Err(ReplacementCapacityExceeded) => return Err(CapacityExceeded)
    Err(ReplacementLeaseEnded) => return Err(Checkpoint(Expired))
    Err(_) => return Err(Checkpoint(NeedsOriginalContinuation))
  }
  if queries.stage_journal_write_plan(plan)
    is Err(JournalStageConflict(issue) | JournalStageFailed(issue)) {
    return Err(issue)
  }
  current().bind(_ => {
    claim
    .require_current_replacement((claim.clock)())
    .map(_ => first.observed_revision + 1L)
  })
}

///|
/// Reopen the three retained originals under the same Store read. The CID
/// supplied by a caller only selects a locator. It cannot supply any body.
fn NativeLocalJournalCapture::read_preflight_answer(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientRequestIdentity,
  checkpoint_id : String,
  review_for : (@host.ClientEffectClosedOriginal, String, String) -> @host.ClientEffectReadReview?,
) -> Result[
  (@host.ClientEffectClosedOriginal, @host.ClientEffectReadReview, String)?,
  NativeLocalAdoptionIssue,
] {
  self.with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    let reads = operations.reads
    queries.with_original_journal_snapshot(reads, () => {
      let binding = match run_observation_store_binding(store, namespace_id) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let closed = match
        self.preflight_read_row(
          host, queries, namespace_id, binding, request, checkpoint_id,
        ) {
        Ok(Some((_, closed))) => closed
        Ok(None) => return Ok(None)
        Err(issue) => return Err(Journal(issue))
      }
      let record = closed.checkpoint
      guard record.effect_authorization is Some({ authorities: [reviewer], .. }) else {
        return Err(Journal(CustodyLost))
      }
      let artifact = record.artifact
      let key = match native_content_evidence_key(host, reads) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let checked = operations.publication_read.with_read(store, read => {
        let fund = layout => {
          self.prepare_private_store_layouts_construction(
            1,
            _ => Some(layout),
            additional_retained=queries.original.metadata_retained(),
          )
          is Ok(_)
        }
        let limits = native_checkpoint_limits()
        match
          read.read_effect_review_checkpoint_wire(
            artifact.checkpoint_cid,
            limits.max_wire_bytes,
            self.crypto,
            key,
            fund,
          ) {
          Ok(Some(wire)) if wire == artifact.wire => ()
          Ok(_) => return Err(@publication_store.DigestMismatch)
          Err(issue) => return Err(issue)
        }
        let continuation = match
          read.read_effect_review_continuation_wire(
            artifact,
            self.crypto,
            key,
            fund,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let text = match self.read_target_review_body(read, artifact, key) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard review_for(closed, continuation, text) is Some(review) &&
          review.signing_subject(record, reviewer, continuation, text)
          is Ok(ReadAccessSigningSubject(read_scope_cid~, ..)) else {
          return Err(@publication_store.DigestMismatch)
        }
        Ok(Some((closed, review, read_scope_cid)))
      })
      checked.map_err(issue => Journal(PublicationObservation(issue)))
    })
  })
}

///|
/// Require the previously checked inventory and actor again before a
/// borrowed approval can supply a read permit or an active resume claim.
fn NativeLocalJournalCapture::authenticate_target_answer(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientRequestIdentity,
  review : @host.ClientEffectReadReview,
  connection : String,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
  current : () -> Bool,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[
  (
    @host.ClientEffectClosedOriginal,
    NativeLocalPreflightVerification,
    @host.ClientEffectReadPermit,
  )?,
  NativeLocalAdoptionIssue,
] {
  guard current() && account.configuration_cid() == review.configuration_cid else {
    return Err(Journal(AuthorizationDenied))
  }
  let (closed, _, read_scope_cid) = match
    self.read_preflight_answer(
      store,
      namespace_id,
      request,
      review.checkpoint_id,
      (_, _, _) => Some(review),
    ) {
    Ok(None) => return Ok(None)
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
  }
  self
  .authenticate_read_approval(
    request,
    review,
    connection,
    account,
    closed.checkpoint,
    read_scope_cid,
    at,
    current,
    answer_origin~,
  )
  .map(pair => Some((closed, pair.0, pair.1)))
}

///|
/// A missing locator may denote an immediate decision. Once present, an
/// archived gate must authenticate as a completed approval for this tuple.
fn NativeLocalJournalCapture::archived_target_permit(
  self : Self,
  store : @publication_store.Store,
  namespace_id : String,
  request : @host.ClientRequestIdentity,
  inventory : @host.ClientEffectReadInventory,
  review : @host.ClientEffectReadReview,
  connection : String,
  account : @authorization.AdmittedAccountConfiguration,
  clock : () -> String,
  current : () -> Bool,
  answer_origin~ : NativeLocalCheckpointAnswerOrigin,
) -> Result[NativeTargetReadPermit?, NativeLocalAdoptionIssue] {
  let (closed, verified, permit) = match
    self.authenticate_target_answer(
      store,
      namespace_id,
      request,
      review,
      connection,
      account,
      clock(),
      current,
      answer_origin~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  guard closed.current is None &&
    verified.verify_approval(closed.checkpoint.resume_intent_id) is Ok(_) &&
    permit.current(inventory, account, review.tuple, clock()) else {
    return Err(Journal(AuthorizationDenied))
  }
  Ok(Some((permit, verified.current)))
}

///|
fn NativeLocalJournalCapture::claim_preflight_start(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selected : NativeLocalCheckpointSelection,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  namespace_id : String,
  review_for : (
    @host.ClientEffectClosedOriginal,
    String,
    String,
    @authorization.AdmittedAccountConfiguration,
  ) -> @host.ClientEffectReadReview?,
  owner_current : () -> Bool,
  retain : (NativeClientWorkFirstStart) -> Unit,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
) -> Result[
  Result[NativeClientWorkFirstStart, NativeClientSourceWorkIssue],
  NativeLocalAdoptionIssue,
] {
  let (principal, connection) = policy.subjects()
  let clock = () => @env.now().reinterpret_as_int64()
  guard selected.kind == @checkpoint.ReadAccess &&
    selected.request == request &&
    owner_current() &&
    policy.effect_commit_account_in_original_read(self, request)
    is Some(account) &&
    @values.epoch_milliseconds_timestamp(clock()) is Some(at) else {
    return Err(Journal(ForeignRun))
  }
  let (closed, review, read_scope_cid) = match
    self.read_preflight_answer(
      store,
      namespace_id,
      request,
      selected.checkpoint_id,
      (closed, continuation, wire) => {
        review_for(closed, continuation, wire, account)
      },
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(issue)
  }
  guard closed.checkpoint.effect_authorization
    is Some({ authorities: [reviewer], .. }) else {
    return Err(Journal(CustodyLost))
  }
  let current = () => {
    owner_current() &&
    policy.effect_commit_account_in_original_read(self, request) is Some(actual) &&
    actual.configuration_cid() == review.configuration_cid &&
    self.read_review_answerer_current(connection, review, reviewer) &&
    review.decision(actual, reviewer.reviewer_id) is Ok(_)
  }
  let (verified, permit) = match
    self.authenticate_read_approval(
      request,
      review,
      connection,
      account,
      closed.checkpoint,
      read_scope_cid,
      at,
      current,
      answer_origin~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard closed.current is Some((before, (run, _, _))) &&
    before.revision >= 0L &&
    before.revision < 9223372036854775805L &&
    @publication.publication_contract_identity(run.definition) ==
    selected.run_definition_cid &&
    closed.pending_approved_read_run() ==
    Some(
      (
        selected.checkpoint_id,
        selected.checkpoint_cid,
        selected.run_definition_cid,
      ),
    ) else {
    return Err(Journal(Checkpoint(NeedsOriginalContinuation)))
  }
  self.with_local_effect_start_authority(
    request,
    principal,
    connection,
    current,
    None,
    (journal, queries, authorized) => {
      let operations = queries.operation_access()
      let action = journal.claim_effect_resume_with_operations(
        request,
        verified.crypto,
        verified.authentication,
        [verified.reviewer],
        [verified.host],
        verified.host.key_id,
        30000L,
        review.resume_binding(),
        () => authorized() && (verified.current)(),
        () => {
          let now = clock()
          (@values.epoch_milliseconds_timestamp(now).unwrap_or(""), now)
        },
        operations,
        expected_revision=Some(before.revision),
        preflight_scope=Some(verified.approval_scope_cid),
      )
      guard action is Ok(Claimed(lease)) else {
        return match action {
          Ok(_) => Ok(Err(NeedsOriginalReconciliation))
          Err(issue) => Err(Journal(issue))
        }
      }
      let start : NativeClientWorkFirstStart = {
        journal,
        request,
        definition_cid: selected.run_definition_cid,
        observed_revision: before.revision + 1L,
        target_reads: None,
        origin: TargetReadContinuation({
          lease,
          current: verified.current,
          review,
          permit,
          answer_origin,
          clock,
          entered: false,
          source_handoff: WaitingSourceHandoff,
          ledger_revision: None,
          replaced_wait: None,
        }),
      }
      retain(start)
      Ok(
        start
        .require_current(
          journal,
          request,
          () => authorized() && (verified.current)(),
          reads=Some(operations.reads),
          observe_fresh_run=true,
        )
        .map(_ => start),
      )
    },
    https_write=policy.configured_https_write().map(pair => pair.1),
  )
}

///|
/// After the last target has been approved, persist the existing acquisition
/// entry generation before any Source, Model or target IO. A lost commit reply
/// grants no live owner. A later process cannot acquire this generation again.
fn NativeLocalJournalCapture::enter_approved_read_acquisition(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  start : NativeClientWorkFirstStart,
  claim : NativeLocalTargetReadClaim,
  current : () -> Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let (principal, connection) = policy.subjects()
  self.with_local_effect_start_authority(
    start.request,
    principal,
    connection,
    current,
    None,
    (journal, queries, authorized) => {
      let operations = queries.operation_access()
      guard physical_equal(start.journal, journal) &&
        !claim.entered &&
        physical_equal(claim.lease.journal, journal) else {
        return Err(Journal(ForeignRun))
      }
      let reads = Some(operations.reads)
      let saved = journal.transaction_with_reads(
        () => {
          guard authorized() && claim.current_before_commit() else {
            return Err(AuthorizationDenied)
          }
          let original = match
            journal.require_current_effect_resume_record_locked(
              claim.lease,
              (claim.clock)(),
              reads~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard start.owns_execution(original) &&
            original.checkpoint is Some(checkpoint) &&
            checkpoint.enter_approved_read(
              claim.lease.intent_id,
              claim.lease.claim,
              claim.review.resume_binding(),
              claim.lease.approval,
              (claim.clock)(),
            )
            is Some(entered) else {
            return Err(Checkpoint(StaleRevision))
          }
          journal
          .save_with_operations(
            { ..original, checkpoint: Some(entered), },
            operations~,
          )
          .bind(_ => {
            if authorized() && claim.current_before_commit() {
              Ok(())
            } else {
              Err(AuthorizationDenied)
            }
          })
        },
        reads~,
      )
      if saved is Err(issue) {
        return Err(Journal(issue))
      }
      claim.entered = true
      start.observed_revision += 1L
      guard authorized() && claim.current_before_commit() else {
        return Err(Journal(AuthorizationDenied))
      }
      Ok(())
    },
    https_write=policy.configured_https_write().map(pair => pair.1),
  )
}

///|
/// A Model in an Effect starts under the entered target or the exact Source
/// claim staged for the same Entry Write. Its own Model decision still applies.
fn NativeClientMockModelWork::owns_initial_model_run(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  guard self.first_start is Some(start) && start.target_claim() is Some(_) else {
    return record.checkpoint is None
  }
  start.request == self.request &&
  start.owns_target_model_run(record) &&
  start.target_model_current()
}

///|
fn NativeClientWorkFirstStart::owns_target_model_run(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  self.target_claim() is Some(claim) &&
  (claim.entered || claim.source_handoff is ReadySourceHandoff(_)) &&
  claim.ledger_revision is None &&
  claim.replaced_wait is None &&
  record.request == self.request &&
  @publication.publication_contract_identity(record.definition) ==
  self.definition_cid &&
  record.effect_material_originals is Some(_) &&
  self.owns_execution(record)
}

///|
fn NativeClientWorkFirstStart::target_model_current(self : Self) -> Bool {
  guard self.target_claim() is Some(claim) && claim.current_before_commit() else {
    return false
  }
  match self.target_reads {
    Some(bound) =>
      bound.request == self.request && bound.permits.all(item => (item.1)())
    None => claim.review.source_reference() is Some(_)
  }
}
