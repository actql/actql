///|
/// Original metadata from this Host's authenticated journal. This is neither
/// a review/Preview disclosure nor a resolution, resume claim or send permit.
struct NativeClientOriginalCheckpointMetadata {
  checkpoint_cid : String
  run_definition_cid : String
  revision : Int64
  cancellation_requested : Bool
  state : @checkpoint.RunStateView
}

///|
pub fn native_client_original_checkpoint_cid(
  original : NativeClientOriginalCheckpointMetadata,
) -> String {
  original.checkpoint_cid
}

///|
pub fn native_client_original_checkpoint_run_cid(
  original : NativeClientOriginalCheckpointMetadata,
) -> String {
  original.run_definition_cid
}

///|
pub fn native_client_original_checkpoint_revision(
  original : NativeClientOriginalCheckpointMetadata,
) -> Int64 {
  original.revision
}

///|
pub fn native_client_original_checkpoint_state(
  original : NativeClientOriginalCheckpointMetadata,
) -> @checkpoint.RunStateView {
  original.state
}

///|
/// The original Run's accepted cancellation request, not physical stop,
/// cancellation settlement or resource cleanup completion.
pub fn native_client_original_checkpoint_cancellation_requested(
  original : NativeClientOriginalCheckpointMetadata,
) -> Bool {
  original.cancellation_requested
}

///|
pub(all) enum NativeClientOriginalCheckpointLookupIssue {
  UnresolvedHistory
  MissingRunAdmission
  Journal(NativeClientRunJournalIssue)
}

///|
/// Read the accepted original Submission and its original Run's Checkpoint.
/// The real adopted Host supplies current Run read authority. A missing Run
/// or unresolved Submission is not an empty Checkpoint page or retry permit.
/// No current compilation, live Work, Store open or credential is consulted.
pub fn NativeLocalHostConnection::lookup_submitted_checkpoint_metadata(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  self.lookup_submitted_checkpoint_metadata_with_operations(
    crypto,
    principal,
    connection,
    reference,
    request,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
/// Read the same checkpoint metadata through the entered command's original
/// Journal route and Account. Transport return and authorization retain their
/// existing typed outcomes; no Preview, Store or callback is acquired here.
pub fn NativeLocalJournalCapture::lookup_submitted_checkpoint_metadata_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  match
    self.with_current_adoption_material_in_original_read((host, _, operations) => {
      Ok(
        host.lookup_submitted_checkpoint_metadata_with_operations(
          self.crypto,
          principal,
          connection,
          reference,
          request,
          now,
          operations~,
          capture=Some(self),
        ),
      )
    }) {
    Ok(observation) => observation
    Err(NativeLocalAdoptionIssue::Journal(issue)) => Err(Journal(issue))
    Err(_) => Err(Journal(CustodyLost))
  }
}

///|
fn NativeLocalHostConnection::lookup_submitted_checkpoint_metadata_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  resume_locator~ : @host.ClientCheckpointLocator? = None,
  approval_history~ : NativeEffectApprovalHistory? = None,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      ReadRunMaterials,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  self.journal.lookup_checkpoint_metadata(
    self.epoch,
    reference,
    authority.scope,
    request,
    now,
    () => authority.current_for(self.journal, request),
    operations,
    resume_locator~,
    approval_history~,
  )
}

///|
fn NativeClientRunJournal::lookup_checkpoint_metadata(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  scope : String,
  request : @host.ClientRequestIdentity,
  now : Double,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  resume_locator~ : @host.ClientCheckpointLocator? = None,
  approval_history~ : NativeEffectApprovalHistory? = None,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  fn project(
    submission : NativeClientSubmittedIntentRecord,
    run : NativeClientRunRecord?,
  ) -> Result[
    NativeClientOriginalCheckpointMetadata?,
    NativeClientOriginalCheckpointLookupIssue,
  ] {
    guard submission.run_admission is Some(admission) else {
      return Err(MissingRunAdmission)
    }
    guard @host.client_request_identity_relation(admission.request, request)
      is SameRequest else {
      return Err(Journal(ChangedIntent))
    }
    guard run is Some(record) else { return Err(Journal(CustodyLost)) }
    let run_definition_cid = @publication.publication_contract_identity(
      record.definition,
    )
    if run_definition_cid != admission.run_definition_cid {
      return Err(Journal(ForeignRun))
    }
    // Terminal metadata ends resumption but remains inspectable and available
    // to a duplicate answer.
    match record.checkpoint {
      None => Ok(None)
      Some(checkpoint) if resume_locator is Some(locator) &&
        checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
        submission.run_state_original is Some(_) &&
        !ready_model_resume_after_producer_stop(
          submission,
          record,
          checkpoint,
          locator,
          now.to_int64(),
        ) => Ok(None)
      Some(checkpoint) =>
        Ok(
          Some({
            checkpoint_cid: checkpoint.artifact.checkpoint_cid,
            run_definition_cid,
            revision: record.revision,
            cancellation_requested: record.cancellation_requested(),
            state: checkpoint.state,
          }),
        )
    }
  }
  fn read(
    reads : NativeClientJournalReadAccess?,
  ) -> Result[
    Result[
      NativeClientOriginalCheckpointMetadata?,
      NativeClientOriginalCheckpointLookupIssue,
    ],
    NativeClientRunJournalIssue,
  ] {
    if !current() {
      return Err(AuthorizationDenied)
    }
    let projection = match
      self.retained_submission_with_run(
        reference,
        reads~,
        unreadable_admission_is_unresolved=true,
        approval_history~,
      ) {
      Ok(Some((submission, Some(record)))) =>
        confirm_task_material_original_custody(self.database, record, reads~)
        .map_err(issue => {
          NativeClientOriginalCheckpointLookupIssue::Journal(issue)
        })
        .bind(_ => project(submission, Some(record)))
      Ok(Some((submission, None))) => project(submission, None)
      Ok(None) => Err(UnresolvedHistory)
      Err(issue) => Err(Journal(issue))
    }
    if !current() {
      return Err(AuthorizationDenied)
    }
    match projection {
      Err(Journal(issue)) => Err(issue)
      _ => Ok(projection)
    }
  }
  let allowed = current()
  if !allowed {
    self.invalidate_operation_record()
  }
  self
  .with_submitted_intent_lookup(
    authority,
    reference,
    scope,
    allowed,
    now,
    (reads, _) => {
      if !self.operation_active {
        // The ordinary Submission lookup already holds the original transaction.
        return read(reads)
      }
      if !current() {
        self.invalidate_operation_record()
        return Err(AuthorizationDenied)
      }
      // Sample after current authority. Both handles must belong to the same
      // admitted SQLite snapshot. A foreign commit changes its data version
      // even when this connection has not touched either cached object.
      if self.operation_active &&
        self.operation_checkpoint_version is Some(version) &&
        self.operation_submission is Some((submission, submitted_run)) &&
        submission.reference.wire == reference.wire &&
        operations.reads.effect_version() is Ok(Some(actual)) &&
        actual == version &&
        !self.fenced &&
        !self.transaction_active &&
        !self.publication_read_locked &&
        !client_journal_transaction_fenced(self.database, reads) {
        let run = match self.operation_record {
          Some(record) if @host.client_request_identity_relation(
              record.request,
              request,
            )
            is SameRequest => Some(record)
          _ => submitted_run
        }
        if run is Some(_) {
          if self.borrow_admitted_run_decode(reads) is Err(issue) {
            return Err(issue)
          }
          let projection = project(submission, run)
          if projection is Err(_) {
            self.invalidate_operation_record()
          }
          return Ok(projection)
        }
      }
      // Re-admit both rows inside the original transaction. A version that
      // cannot be observed or a failed COMMIT never stamps the new handles.
      self.invalidate_operation_record()
      self
      .transaction_with_reads(
        () => {
          let version = operations.reads.effect_version().unwrap_or(None)
          read(reads).map(value => (value, version))
        },
        reads~,
      )
      .map(pair => {
        let (value, version) = pair
        if value is Ok(_) && self.operation_active {
          self.operation_checkpoint_version = version
        }
        value
      })
    },
    operations~,
  )
  .map_err(issue => NativeClientOriginalCheckpointLookupIssue::Journal(issue))
  .bind(value => value)
}

///|
priv enum NativeLocalOwnedEffectCheckpoint {
  ResumeCheckpoint(NativeLocalEffectResumeOriginal)
  DispatchCheckpoint(NativeClientEffectDispatchClaim)
  PublicationCheckpoint(NativeLocalPublisherBinding)
}

///|
// An original resume, dispatch or publisher can join its Journal's
// transaction. Ordinary lookup/reentry stays refused. Account, epoch, original
// Submission/Run and current Checkpoint remain actual, never supplied as DATA.
fn NativeLocalHostConnection::lookup_effect_checkpoint_metadata_in_owned_transaction(
  self : Self,
  original : NativeLocalOwnedEffectCheckpoint,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  operations : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  let journal = self.journal
  let reads = operations.reads
  let publication = match original {
    ResumeCheckpoint(owner) => {
      if !physical_equal(self, owner.host) ||
        owner.request != request ||
        owner.reference.wire != reference.wire ||
        !owner.prepared ||
        !owner.attempted ||
        owner.retired ||
        journal.publication_read_locked {
        return Err(Journal(Checkpoint(InvalidMaterial)))
      }
      None
    }
    DispatchCheckpoint(dispatch) => {
      if !physical_equal(journal, dispatch.journal) ||
        dispatch.request != request ||
        journal.publication_read_locked {
        return Err(Journal(Checkpoint(InvalidMaterial)))
      }
      None
    }
    PublicationCheckpoint(publisher) => {
      if publisher.request != request ||
        !publisher.matches_owned_journal(
          journal,
          @host.client_request_authority_scope_cid(request),
        ) {
        return Err(Journal(Checkpoint(InvalidMaterial)))
      }
      Some(publisher)
    }
  }
  if !journal.transaction_active ||
    journal.fenced ||
    !physical_equal(journal.database, self.epoch.database) ||
    !physical_equal(journal.database, self.database) {
    return Err(Journal(Checkpoint(InvalidMaterial)))
  }
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      ReadRunMaterials,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let allowed = authority.current_for(journal, request)
  if original is ResumeCheckpoint(_) {
    // The resume has already authenticated this exact reference before
    // BEGIN. Refresh the Account inside the Write without advancing its epoch.
    if !allowed {
      return Err(Journal(AuthorizationDenied))
    }
  } else {
    match
      self.epoch.verify_epoch_in_journal_transaction(
        journal,
        reference.epoch,
        authority.scope,
        allowed,
        now,
        operations,
        publication~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(Epoch(issue)))
    }
  }
  journal.lookup_owned_effect_checkpoint_metadata(
    original,
    reference,
    request,
    authority.scope,
    reads,
    () => authority.current_for(journal, request),
  )
}

///|
fn NativeClientRunJournal::lookup_owned_effect_checkpoint_metadata(
  self : Self,
  original : NativeLocalOwnedEffectCheckpoint,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  scope : String,
  reads : NativeClientJournalReadAccess,
  current : () -> Bool,
) -> Result[
  NativeClientOriginalCheckpointMetadata?,
  NativeClientOriginalCheckpointLookupIssue,
] {
  guard self.transaction_active &&
    !client_journal_transaction_fenced(self.database, Some(reads)) else {
    return Err(Journal(Checkpoint(InvalidMaterial)))
  }
  let approval_history = match original {
    ResumeCheckpoint(owner) => owner.approval_history()
    DispatchCheckpoint(dispatch) =>
      Some({
        journal: dispatch.journal,
        slot: dispatch.ledger_tip,
        locator: Some(dispatch.dispatching.logical_item_locator_cid),
      })
    PublicationCheckpoint(_) => None
  }
  let cached_submission = approval_history is None &&
    self.operation_active &&
    self.operation_submission is Some((saved, _)) &&
    saved.reference.wire == reference.wire
  let (submitted, selected_run) = match
    self.retained_submission_with_run(
      reference,
      reads=Some(reads),
      approval_history~,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(UnresolvedHistory)
    Err(issue) => return Err(Journal(issue))
  }
  guard submitted.run_admission is Some(admission) else {
    return Err(MissingRunAdmission)
  }
  if @host.client_request_identity_relation(admission.request, request) !=
    @host.SameRequest {
    return Err(Journal(ChangedIntent))
  }
  let retained = fn(
    admitted : NativeClientRunRecord?,
  ) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
    match original {
      ResumeCheckpoint(_) if approval_history is Some(_) &&
        admitted is Some(record) => Ok(record)
      ResumeCheckpoint(_) =>
        self
        .retained(request, reads=Some(reads))
        .bind(record => {
          match record {
            Some(value) => Ok(value)
            None => Err(CustodyLost)
          }
        })
      DispatchCheckpoint(dispatch) =>
        match admitted {
          Some(record) => confirm_effect_dispatch_original(dispatch, record)
          None =>
            self.require_effect_dispatch_locked(dispatch, reads=Some(reads))
        }
      PublicationCheckpoint(publisher) => {
        let record = match self.retained(request, reads=Some(reads)) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        if !self.transaction_active ||
          !publisher.matches_owned_journal(self, scope) ||
          record.publication_binding != Some(publisher.store_binding) ||
          @publication.publication_contract_identity(record.definition) !=
          @publication.publication_contract_identity(publisher.definition) {
          return Err(CustodyLost)
        }
        Ok(record)
      }
    }
  }
  // A dispatch may project the same admitted state across the Account
  // recheck below while the owned transaction has the same Effect version.
  let effect_read_version = if (
      original is DispatchCheckpoint(_) || approval_history is Some(_)
    ) &&
    physical_equal(reads.database, self.database) {
    reads.effect_version().unwrap_or(None)
  } else {
    None
  }
  // A fresh Submission lookup verified the witness in this transaction.
  // A cached Submission may predate the Write's SQLite snapshot.
  let admitted = if cached_submission { None } else { selected_run }
  let record = match retained(admitted) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  let definition = @publication.publication_contract_identity(record.definition)
  if definition != admission.run_definition_cid {
    return Err(Journal(ForeignRun))
  }
  if !current() ||
    !self.transaction_active ||
    (self.publication_read_locked && !(original is PublicationCheckpoint(_))) ||
    self.fenced {
    return Err(Journal(AuthorizationDenied))
  }
  // A changed or unavailable version takes the existing full custody read
  // after current authority, including the original dispatch and witness.
  let current = if effect_read_version is Some(version) &&
    reads.effect_version() is Ok(Some(actual)) &&
    actual == version &&
    !client_journal_transaction_fenced(self.database, Some(reads)) {
    record
  } else {
    if approval_history is Some(_) {
      self.invalidate_operation_run()
      self.invalidate_operation_submission()
    }
    match retained(None) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
  }
  guard current.checkpoint is Some(checkpoint) &&
    current.revision == record.revision &&
    @publication.publication_contract_identity(current.definition) == definition else {
    return Err(Journal(CustodyLost))
  }
  Ok(
    Some({
      checkpoint_cid: checkpoint.artifact.checkpoint_cid,
      run_definition_cid: definition,
      revision: current.revision,
      cancellation_requested: current.cancellation_requested(),
      state: checkpoint.state,
    }),
  )
}

///|
// A Run's waiting producer can have returned before an approved resume
// starts. The selected locator owns that stop's admitted revision. Use the
// recovery page's clock for both pending and expired work. Only the original
// claim transaction may advance the generation.
fn ready_model_resume_after_producer_stop(
  original : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  locator : @host.ClientCheckpointLocator,
  now_ms : Int64,
) -> Bool {
  // A cancelled Run can select only an existing claim. The claim owner still
  // requires an unresolved Entry and can return only a stop-only lease.
  let can_select = !run.cancellation_requested() ||
    checkpoint.resume_intent is Some({ state: @checkpoint.ResumeClaimed, .. })
  can_select &&
  checkpoint.recoverable_model_resume() is Some((definition, ready_at)) &&
  definition == @publication.publication_contract_identity(run.definition) &&
  ready_at <= now_ms &&
  checkpoint.artifact.checkpoint_cid == locator.checkpoint_cid &&
  checkpoint.resolution_cid is Some(_) &&
  locator.waiting_revision < run.revision &&
  original.restored_state_original.bind(saved => {
    saved.checkpoint_producer_stopped_revision(checkpoint)
  }) ==
  Some(locator.waiting_revision)
}
