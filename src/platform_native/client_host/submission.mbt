///|
/// An original public SubmissionReference, not read authority or acceptance.
struct NativeClientSubmissionReference {
  // Retain the existing Common Owner's admitted immutable DATA. An internal
  // Journal helper consumes this same original without parsing its wire again.
  original : @host.ClientSubmissionReferenceRecord
  epoch : NativeClientSubmissionEpoch
  request_id : String
  wire : String
}

///|
pub fn native_client_submission_reference_wire(
  value : NativeClientSubmissionReference,
) -> String {
  value.wire
}

///|
pub fn native_client_submission_request_id(
  value : NativeClientSubmissionReference,
) -> String {
  value.request_id
}

///|
pub fn check_native_client_submission_journal_capacity(
  prepared : NativeClientPreparation,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  max_retained_intent_bytes : Int64,
) -> Result[Unit, @host.ClientJournalEncodingIssue] {
  match prepared {
    Computation(prepared) =>
      @host.check_client_submission_journal_capacity(
        prepared,
        reference.original,
        intent,
        node_status=false,
        max_retained_intent_bytes~,
      )
    EffectComputation(prepared) =>
      @host.check_client_effect_submission_journal_capacity(
        prepared,
        reference.original,
        intent,
        max_retained_intent_bytes~,
      )
  }
}

///|
fn native_submission_reference_record(
  value : @host.ClientSubmissionReferenceRecord,
) -> NativeClientSubmissionReference {
  let epoch = @host.client_submission_reference_record_epoch(value)
  {
    original: value,
    epoch: {
      body: @host.client_submission_epoch_token_body(epoch),
      authority_scope_cid: @host.client_submission_epoch_token_authority_scope_cid(
        epoch,
      ),
      tag: @host.client_submission_epoch_token_tag(epoch),
      wire: @host.client_submission_epoch_token_wire(epoch),
    },
    request_id: @host.client_submission_reference_record_request_id(value),
    wire: @host.client_submission_reference_record_wire(value),
  }
}

///|
fn native_submission_reference_issue(
  issue : @host.ClientSubmissionReferenceRecordIssue,
) -> NativeClientRunJournalIssue {
  match issue {
    @host.InvalidReference => InvalidSubmission
    @host.Encoding => Encoding
    @host.Epoch(@host.Unverifiable) => Epoch(Unverifiable)
    @host.Epoch(@host.Identity(issue)) => Epoch(Identity(issue))
  }
}

///|
pub fn prepare_native_client_submission_reference(
  epoch : NativeClientSubmissionEpoch,
  nonce : String,
) -> Result[NativeClientSubmissionReference, NativeClientRunJournalIssue] {
  // The opaque epoch already came from the existing admitted token path.
  // The Common reference Owner validates the nonce and derives its request ID
  // once; do not compute and discard that same identity before calling it.
  let token = match @host.admit_client_submission_epoch_token(epoch.wire) {
    Ok(value) => value
    Err(@host.Unverifiable) => return Err(Epoch(Unverifiable))
    Err(@host.Identity(issue)) => return Err(Epoch(Identity(issue)))
  }
  @host.prepare_client_submission_reference_record(token, nonce)
  .map(native_submission_reference_record)
  .map_err(native_submission_reference_issue)
}

///|
pub fn admit_native_client_submission_reference(
  wire : String,
) -> Result[NativeClientSubmissionReference, NativeClientRunJournalIssue] {
  @host.admit_client_submission_reference_record(wire)
  .map(native_submission_reference_record)
  .map_err(native_submission_reference_issue)
}

///|
/// Existing request-journal custody before a Run is issued. The original
/// submitted intent is admitted by the shared owner, never reconstructed from
/// a prepared Program. A retained Run admission is separate from dispatch,
/// execution outcome, retry permission and a public refusal.
struct NativeClientSubmittedIntentRecord {
  reference : NativeClientSubmissionReference
  intent : @host.ClientSubmittedIntent
  run_admission : NativeClientSubmittedRunAdmission?
  revision : Int64
  run_state_original : String?
  run_state_observation : (Int64, String?)?
  preparation_checkpoint_cid : String?
  preparation_checkpoint : @host.ClientPreparationCheckpoint?
  preparation_problem : (String, String)?
  cancelled_before_admission : Bool
  recorded_initial_refusal : Bool
  restart_cid : String?
  restart : @host.ClientSubmittedJournalRestart?
  // Same immutable state already restored by the selected Common snapshot,
  // bound to its authenticated Run definition. No availability or permission.
  restored_state_original : @host.ClientRetainedRunStateOriginal?
  // Replay hint from the Run already joined to this Submission snapshot.
  needs_cancelled_save_recovery : Bool
  unstarted_run_replay : Bool
}

///|
pub enum NativeClientSubmittedIntentLookup {
  UnresolvedSubmissionHistory
  Submitted(NativeClientSubmittedIntentRecord)
}

///|
pub fn native_client_submitted_intent(
  value : NativeClientSubmittedIntentRecord,
) -> @host.ClientSubmittedIntent {
  value.intent
}

///|
/// Report the insertion observed by this operation, never a fact inferred
/// from a retained refusal's revision.
pub fn NativeClientSubmittedIntentRecord::recorded_initial_refusal(
  self : Self,
) -> Bool {
  self.recorded_initial_refusal
}

///|
/// The same admitted original, not another parse, epoch or acceptance grant.
pub fn native_client_submitted_intent_reference(
  value : NativeClientSubmittedIntentRecord,
) -> NativeClientSubmissionReference {
  value.reference
}

///|
pub fn native_client_submitted_intent_revision(
  value : NativeClientSubmittedIntentRecord,
) -> Int64 {
  value.revision
}

///|
/// The original stored explanation only; it grants no Run or retry authority.
pub fn native_client_submitted_preparation_problem(
  value : NativeClientSubmittedIntentRecord,
) -> (String, String)? {
  if value.cancelled_before_admission {
    Some(@host.client_cancelled_submission_problem)
  } else {
    value.preparation_problem
  }
}

///|
pub fn native_client_submitted_preparation_refusal_phase(
  value : NativeClientSubmittedIntentRecord,
) -> String {
  if value.cancelled_before_admission {
    "preparation_failed"
  } else {
    @host.client_saved_preparation_refusal_phase(value.revision)
  }
}

///|
pub fn native_client_submitted_restart_history(
  value : NativeClientSubmittedIntentRecord,
) -> (String, String)? {
  value.restart.map(restart => restart.public_history())
}

///|
fn submitted_intent_body(
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  run_admission~ : NativeClientSubmittedRunAdmission? = None,
  run_state_original~ : String? = None,
  run_state_observation~ : (Int64, String?)? = None,
  restart_cid~ : String? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    @host.ClientJournalEncodingIssue,
  ])? = None,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  @host.client_submitted_intent_journal_row_body(
    reference.wire,
    intent,
    before_construction~,
    run_state_original~,
    run_state_observation~,
    restart_cid~,
    run_admission=run_admission.map(admission => {
      (admission.request, admission.run_definition_cid, admission.revision)
    }),
  ).map_err(issue => {
    match issue {
      Encoding => Encoding
      CapacityExceeded => CapacityExceeded
    }
  })
}

///|
fn NativeClientRunJournal::submitted_intent_custody(
  self : NativeClientRunJournal,
  reads~ : NativeClientJournalReadAccess? = None,
  runs~ : Map[String, NativeClientRunRecord]? = None,
  observe~ : ((@host.ClientSubmittedJournalEncoding) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[(Int32, Int64, Int64), NativeClientRunJournalIssue] {
  @host.inspect_client_submitted_journal_inventory(
    self.max_records,
    (table_name, cursor) => {
      client_journal_scan(self.database, table_name, cursor, reads~)
    },
    (table_name, key) => {
      client_journal_read(self.database, table_name, key, reads~)
    },
    row => {
      let original = match
        self.inspect_submitted_intent_row(row, reads~, runs~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if observe is Some(visit) {
        match visit(original) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      Ok(original)
    },
    CustodyLost,
  )
}

///|
fn NativeClientRunJournal::inspect_submitted_intent_row(
  self : NativeClientRunJournal,
  row : @host.ClientJournalPhysicalRow,
  reads~ : NativeClientJournalReadAccess? = None,
  runs~ : Map[String, NativeClientRunRecord]? = None,
) -> Result[@host.ClientSubmittedJournalEncoding, NativeClientRunJournalIssue] {
  self
  .inspect_submitted_intent_row_with_record(row, reads~, runs~)
  .map(pair => pair.0)
}

///|
// Preserve the same already-checked Native projection for original-reference
// consumers. They must not throw this row away and select/decode it again.
fn NativeClientRunJournal::inspect_submitted_intent_row_with_record(
  self : NativeClientRunJournal,
  row : @host.ClientJournalPhysicalRow,
  reads~ : NativeClientJournalReadAccess? = None,
  runs~ : Map[String, NativeClientRunRecord]? = None,
) -> Result[
  (@host.ClientSubmittedJournalEncoding, NativeClientSubmittedIntentRecord),
  NativeClientRunJournalIssue,
] {
  let original = match
    @host.decode_client_submitted_journal_row(
      row.body,
      before_construction=submitted_decode_construction(self.database, reads),
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let record : NativeClientSubmittedIntentRecord = {
    reference: native_submission_reference_record(original.reference),
    intent: original.intent,
    run_admission: original.run_admission.map(value => {
      request: value.0,
      run_definition_cid: value.1,
      revision: value.2,
    }),
    revision: row.revision,
    run_state_original: original.run_state_original,
    run_state_observation: original.run_state_observation,
    preparation_checkpoint: None,
    preparation_checkpoint_cid: original.preparation_checkpoint_cid,
    preparation_problem: original.preparation_problem,
    cancelled_before_admission: false,
    recorded_initial_refusal: false,
    restart_cid: original.restart_cid,
    restart: None,
    restored_state_original: None,
    needs_cancelled_save_recovery: false,
    unstarted_run_replay: false,
  }
  if record.reference.request_id != row.key {
    return Err(CustodyLost)
  }
  match self.validate_submitted_run_admission(record, reads~, runs~) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  Ok((original, record))
}

///|
fn NativeClientRunJournal::verify_submission_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  authority_scope_cid : String,
  current_authorization : Bool,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@scope.SubmissionEpochValidity, NativeClientRunJournalIssue] {
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  authority
  .verify_epoch_locked(
    reference.epoch,
    authority_scope_cid,
    current_authorization,
    reads~,
  )
  .map_err(issue => Epoch(issue))
}

///|
fn NativeClientRunJournal::retained_submission(
  self : NativeClientRunJournal,
  reference : NativeClientSubmissionReference,
  reads~ : NativeClientJournalReadAccess? = None,
  before_run~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
  unreadable_admission_is_unresolved~ : Bool = false,
) -> Result[NativeClientSubmittedIntentRecord?, NativeClientRunJournalIssue] {
  self
  .retained_submission_with_run(
    reference,
    reads~,
    before_run~,
    unreadable_admission_is_unresolved~,
  )
  .map(value => value.map(pair => pair.0))
}

///|
fn NativeClientRunJournal::retained_submission_with_run(
  self : NativeClientRunJournal,
  reference : NativeClientSubmissionReference,
  reads~ : NativeClientJournalReadAccess? = None,
  before_run~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
  unreadable_admission_is_unresolved~ : Bool = false,
  approval_history~ : NativeEffectApprovalHistory? = None,
) -> Result[
  (NativeClientSubmittedIntentRecord, NativeClientRunRecord?)?,
  NativeClientRunJournalIssue,
] {
  if reads is Some(access) && !physical_equal(access.database, self.database) {
    self.invalidate_operation_submission()
    return Err(Physical(@sqlite.Collision))
  }
  if self.fenced || client_journal_transaction_fenced(self.database, reads) {
    self.invalidate_operation_submission()
    return Err(Fenced)
  }
  if approval_history is None &&
    self.operation_active &&
    self.operation_submission is Some((original, run)) &&
    original.reference.wire == reference.wire {
    if original.run_admission is Some(_) && before_run is Some(admit) {
      match admit() {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    let current = match (original.run_admission, run) {
      (Some(admission), None) => {
        let retained = match self.retained(admission.request, reads~) {
          Ok(Some(value)) => value
          Ok(None) => {
            self.invalidate_operation_record()
            return Err(CustodyLost)
          }
          Err(issue) => {
            self.invalidate_operation_record()
            return Err(issue)
          }
        }
        if @host.validate_client_submitted_retained_run(
            original.reference.original,
            (
              admission.request,
              admission.run_definition_cid,
              admission.revision,
            ),
            retained.request,
            retained.definition,
            retained.revision,
          )
          is Err(_) {
          self.invalidate_operation_record()
          return Err(CustodyLost)
        }
        Some(retained)
      }
      _ => run
    }
    return self
      .observe_submitted_request_cancellation(original, reads)
      .map(selected => {
        let selected = selected.with_saved_work_recovery(current)
        self.operation_submission = Some((selected, current))
        Some((selected, current))
      })
  }
  // The admitted Submission slot includes its issuance anchor. A relevant
  // mutation/failure or public operation end spends the same slot, so pure
  // consumers need not select and decode that unchanged anchor again.
  if self.operation_active {
    match
      client_journal_issuance_anchor(
        self.database,
        "client_submitted_intent_custody",
        self.max_records,
        reads~,
      ) {
      Ok(_) => ()
      Err(issue) => {
        self.invalidate_operation_submission()
        return Err(issue)
      }
    }
  }
  // Count actual selected-row admission attempts, never entries or cache hits.
  if self.operation_active {
    native_timing_count(39)
  }
  let selected_run : Ref[NativeClientRunRecord?] = Ref(None)
  let result = self
    .read_saved_submission_snapshot(
      reference,
      reads,
      selected_run,
      before_run~,
      unreadable_admission_is_unresolved~,
      approval_history~,
    )
    .bind(value => {
      guard value is Some(snapshot) else { return Ok(None) }
      self
      .restore_saved_submission_snapshot(snapshot, selected_run.val, reads)
      .map(original => Some((original, selected_run.val)))
    })
  match result {
    Ok(Some(original)) => {
      if self.operation_active {
        self.operation_submission = Some(original)
      }
      Ok(Some(original))
    }
    Ok(None) => Ok(None)
    Err(issue) => {
      self.invalidate_operation_submission()
      Err(issue)
    }
  }
}

///|
fn NativeClientRunJournal::restore_saved_submission_snapshot(
  self : Self,
  snapshot : @host.ClientSavedSubmissionSnapshot,
  selected_run : NativeClientRunRecord?,
  reads : NativeClientJournalReadAccess?,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let decoded = @host.client_saved_submission_record(snapshot)
  @host.read_client_submitted_journal_restart(
    decoded,
    (namespace_name, key, max_body_bytes) => {
      self.read_bounded_journal_point(
        { key: { namespace_name, key, }, max_body_bytes, },
        reads,
      )
    },
    CustodyLost,
  ).bind(restart => {
    let original : NativeClientSubmittedIntentRecord = {
      reference: native_submission_reference_record(decoded.reference),
      intent: decoded.intent,
      run_admission: decoded.run_admission.map(value => {
        request: value.0,
        run_definition_cid: value.1,
        revision: value.2,
      }),
      revision: @host.client_saved_submission_revision(snapshot),
      run_state_original: decoded.run_state_original,
      run_state_observation: decoded.run_state_observation,
      preparation_checkpoint: None,
      preparation_checkpoint_cid: decoded.preparation_checkpoint_cid,
      preparation_problem: decoded.preparation_problem,
      cancelled_before_admission: false,
      recorded_initial_refusal: false,
      restart_cid: decoded.restart_cid,
      restart,
      restored_state_original: @host.client_saved_submission_retained_state_original(
        snapshot,
      ),
      needs_cancelled_save_recovery: false,
      unstarted_run_replay: false,
    }
    self
    .observe_submitted_request_cancellation(original, reads)
    .map(selected => selected.with_saved_work_recovery(selected_run))
  })
}

///|
// Borrow the receipt with the selected Submission. No second terminal row is
// written, and a previously confirmed receipt is immutable in this operation.
fn NativeClientRunJournal::observe_submitted_request_cancellation(
  self : Self,
  original : NativeClientSubmittedIntentRecord,
  reads : NativeClientJournalReadAccess?,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  if original.run_admission is Some(_) ||
    original.preparation_problem is Some(_) ||
    original.cancelled_before_admission {
    return Ok(original)
  }
  let gate = if original.preparation_checkpoint_cid is Some(cid) {
    match self.held_preparation_locked(original, cid, reads) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  self
  .submitted_request_cancellation(original.reference, original.intent, reads)
  .map(is_cancelled => {
    ..original,
    cancelled_before_admission: is_cancelled,
    preparation_checkpoint: gate,
  })
}

///|
fn NativeClientRunJournal::submitted_request_cancellation(
  self : Self,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  reads : NativeClientJournalReadAccess?,
) -> Result[Bool, NativeClientRunJournalIssue] {
  @host.observe_client_submitted_request_cancellation(
    reference.original,
    intent,
    (namespace_name, key, max_body_bytes) => {
      self.read_bounded_journal_point(
        { key: { namespace_name, key, }, max_body_bytes, },
        reads,
      )
    },
    CustodyLost,
  )
}

///|
fn NativeClientRunJournal::read_saved_submission_snapshot(
  self : NativeClientRunJournal,
  reference : NativeClientSubmissionReference,
  reads : NativeClientJournalReadAccess?,
  selected_run : Ref[NativeClientRunRecord?],
  before_run~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
  unreadable_admission_is_unresolved~ : Bool = false,
  approval_history~ : NativeEffectApprovalHistory? = None,
) -> Result[@host.ClientSavedSubmissionSnapshot?, NativeClientRunJournalIssue] {
  @host.read_client_saved_submission(
    reference.original,
    (table_name, key) => {
      client_journal_read(self.database, table_name, key, reads~)
    },
    row => {
      self.inspect_saved_submission_run(
        row,
        reads,
        selected_run,
        approval_history~,
      )
    },
    CustodyLost,
    before_run~,
    unreadable_admission_is_unresolved~,
    before_construction=submitted_decode_construction(self.database, reads),
  )
}

///|
fn NativeClientRunJournal::inspect_saved_submission_run(
  self : Self,
  row : @host.ClientJournalPhysicalRow,
  reads : NativeClientJournalReadAccess?,
  selected_run : Ref[NativeClientRunRecord?],
  approval_history~ : NativeEffectApprovalHistory? = None,
) -> Result[@host.ClientRunJournalInspection, NativeClientRunJournalIssue] {
  let physical : @sqlite.NativeJournalValue = {
    body: row.body,
    revision: row.revision,
  }
  let borrowed = match approval_history {
    Some(history) =>
      self.read_approval_effect_prefix(history, row.key, physical, reads)
    None => Ok(None)
  }
  let record = match borrowed {
    Ok(Some(record)) => record
    Ok(None) => {
      let record = match self.admit_retained_record(row.key, physical, reads~) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      match confirm_effect_ledger_custody(self.database, record, reads~) {
        Ok(_) => record
        Err(issue) => return Err(issue)
      }
    }
    Err(issue) => return Err(issue)
  }
  selected_run.val = Some(record)
  Ok({
    request: record.request,
    definition: record.definition,
    checkpoint: record.checkpoint.map(value => value.effect_ledger),
    cancellation_head: record.cancellation_head,
    task_materials_cid: record.task_materials_cid,
  })
}

///|
/// Preserve one exact unchecked intent in the existing request journal. The
/// returned record acknowledges preparing only; it cannot authorize work.
/// Count and row commit together. A lost commit reply fences the same handle.
pub fn NativeClientRunJournal::record_submitted_intent(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  self.record_submitted_intent_with_operations(
    authority,
    reference,
    intent,
    authority_scope_cid,
    current_authorization,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::record_submitted_intent_with_operations(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  restart~ : (NativeClientSubmissionReference, String, String)? = None,
  initial_problem~ : @host.ClientNodeSubmissionInitialProblem? = None,
  preparing_attempt~ : (String, String)? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  match
    authority.verify_epoch_with_operations(
      reference.epoch,
      authority_scope_cid,
      current_authorization,
      now,
      operations~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Epoch(issue))
  }
  self.transaction_with_reads(
    () => {
      self.record_submitted_intent_locked(
        authority,
        reference,
        intent,
        authority_scope_cid,
        current_authorization,
        operations~,
        restart~,
        initial_problem~,
        preparing_attempt~,
      )
    },
    reads=Some(operations.reads),
  )
}

///|
// Same append plan and exact rows as the ordinary reference path. The caller
// already owns this journal transaction and has committed the epoch clock.
fn NativeClientRunJournal::record_submitted_intent_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  authority_scope_cid : String,
  current_authorization : Bool,
  operations~ : NativeClientJournalOperationAccess,
  restart~ : (NativeClientSubmissionReference, String, String)? = None,
  initial_problem~ : @host.ClientNodeSubmissionInitialProblem? = None,
  preparing_attempt~ : (String, String)? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let validity = match
    self.verify_submission_locked(
      authority,
      reference,
      authority_scope_cid,
      current_authorization,
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original_reference = reference.original
  let read_bounded = (namespace_name, key, max_body_bytes) => {
    self.read_bounded_journal_point(
      { key: { namespace_name, key, }, max_body_bytes, },
      reads,
    )
  }
  let decision = match restart {
    None => None
    Some((prior, actor, acknowledgement)) => {
      match
        self.verify_submission_locked(
          authority,
          prior,
          authority_scope_cid,
          current_authorization,
          reads~,
        ) {
        Ok(Expired) => ()
        Ok(_) => return Err(InvalidSubmission)
        Err(issue) => return Err(issue)
      }
      match
        @host.prepare_client_submitted_journal_restart(
          prior.original,
          original_reference,
          actor,
          @host.client_submitted_intent_cid(intent),
          acknowledgement,
        ) {
        Ok(value) => Some(value)
        Err(_) => return Err(InvalidSubmission)
      }
    }
  }
  let retired = match
    client_journal_read(
      self.database,
      "client_submitted_intent_retirement",
      "retired",
      reads~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retained_run : Ref[NativeClientRunRecord?] = Ref(None)
  let plan = match
    @host.prepare_client_submitted_journal_append(
      original_reference,
      intent,
      validity,
      self.max_records,
      (table, cursor) => {
        client_journal_scan(self.database, table, cursor, reads~)
      },
      (table, key) => client_journal_read(self.database, table, key, reads~),
      row => self.inspect_submitted_intent_row(row, reads~),
      row => {
        let record = match
          self.admit_retained_record(
            row.key,
            { body: row.body, revision: row.revision, },
            reads~,
          ) {
          Ok(value) => value
          Err(_) => return Err(CustodyLost)
        }
        if @host.client_request_caller_id(record.request) ==
          reference.request_id {
          retained_run.val = Some(record)
        }
        Ok({
          request: record.request,
          definition: record.definition,
          checkpoint: record.checkpoint.map(value => value.effect_ledger),
          cancellation_head: record.cancellation_head,
          task_materials_cid: record.task_materials_cid,
        })
      },
      CustodyLost,
      before_decode_construction=submitted_decode_construction(
        self.database,
        reads,
      ),
      before_construction=submitted_encode_construction(
        self.database,
        operations,
      ),
      usage=Some(() => {
        if self.append_schema != 1 {
          return Err(CustodyLost)
        }
        client_journal_read(
          self.database,
          "client_submitted_intent_usage",
          "retained",
          reads~,
        )
      }),
      max_retained_intent_bytes=self.max_retained_intent_bytes,
      retired~,
      check_restart_usage=true,
      restart=decision,
      preparation_problem=initial_problem.map(refusal => refusal.problem),
    ) {
    Ok(@host.Retained(snapshot)) => {
      if initial_problem is Some(refusal) {
        match
          @host.confirm_client_saved_initial_problem_attempt(
            snapshot,
            refusal.namespace_id,
            read_bounded,
            CustodyLost,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      let original = @host.client_saved_submission_record(snapshot)
      let restart = match
        @host.read_client_submitted_journal_restart(
          original,
          read_bounded,
          CustodyLost,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      return self
        .observe_submitted_request_cancellation(
          {
            reference: native_submission_reference_record(original.reference),
            intent: original.intent,
            run_admission: original.run_admission.map(value => {
              request: value.0,
              run_definition_cid: value.1,
              revision: value.2,
            }),
            revision: @host.client_saved_submission_revision(snapshot),
            run_state_original: original.run_state_original,
            run_state_observation: original.run_state_observation,
            preparation_checkpoint: None,
            preparation_checkpoint_cid: original.preparation_checkpoint_cid,
            preparation_problem: original.preparation_problem,
            cancelled_before_admission: false,
            recorded_initial_refusal: false,
            restart_cid: original.restart_cid,
            restart,
            restored_state_original: @host.client_saved_submission_retained_state_original(
              snapshot,
            ),
            needs_cancelled_save_recovery: false,
            unstarted_run_replay: false,
          },
          reads,
        )
        .map(record => {
          record
          .with_saved_work_recovery(retained_run.val)
          .with_current_recovery_epoch(validity)
        })
    }
    Ok(@host.Append(plan)) => plan
    Err(@host.Observation(issue)) => return Err(issue)
    Err(@host.ChangedIntent) => return Err(ChangedIntent)
    Err(@host.EpochRejected(validity)) =>
      return Err(SubmissionEpochRejected(validity))
    Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
    Err(@host.Encoding(@host.Encoding)) => return Err(Encoding)
    Err(@host.Encoding(@host.CapacityExceeded)) => return Err(CapacityExceeded)
  }
  let (key, body, revision, issued_body) = @host.client_submitted_journal_append_rows(
    plan,
  )
  let (usage_revision, usage_body) = match
    @host.client_submitted_journal_append_usage(plan) {
    Some(value) => value
    None => return Err(CustodyLost)
  }
  let ingress = match initial_problem {
    Some(refusal) => Some((refusal.namespace_id, refusal.attempt_id))
    None => preparing_attempt
  }
  if ingress is Some((namespace_id, attempt_id)) {
    guard submitted_encode_construction(self.database, operations) is Some(fund) else {
      return Err(CapacityExceeded)
    }
    let attempt = match
      @host.prepare_client_submission_preparing_attempt(
        namespace_id,
        original_reference,
        @host.client_submitted_intent_cid(intent),
        attempt_id,
        fund,
      ) {
      Ok(value) => value
      Err(@host.CapacityExceeded) => return Err(CapacityExceeded)
      Err(_) => return Err(Encoding)
    }
    match apply_client_journal_mutation(self.database, attempt, operations) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  let restart_cid = match decision {
    None => None
    Some(restart) => {
      match
        @host.check_unresolved_client_submitted_restart(
          restart,
          read_bounded,
          CustodyLost,
        ) {
        Ok(true) => ()
        Ok(false) => return Err(InvalidSubmission)
        Err(issue) => return Err(issue)
      }
      guard plan.restart_rows() is Some((cid, custody, link)) else {
        return Err(CustodyLost)
      }
      for mutation in [custody, link] {
        match
          apply_client_journal_mutation(self.database, mutation, operations) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      Some(cid)
    }
  }
  match
    compare_exchange_client_journal_value(
      self.database,
      "client_submitted_intent_custody",
      "issued",
      revision,
      issued_body,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  match
    compare_exchange_client_journal_value(
      self.database,
      "client_submitted_intent_usage",
      "retained",
      usage_revision,
      usage_body,
      operations,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  self.invalidate_operation_submission()
  insert_client_journal_value(
    self.database,
    "client_submitted_intents",
    key,
    body,
    operations,
  )
  .map(revision => {
    reference,
    intent,
    run_admission: None,
    revision,
    run_state_original: None,
    run_state_observation: None,
    preparation_checkpoint: None,
    preparation_checkpoint_cid: None,
    preparation_problem: initial_problem.map(refusal => refusal.problem),
    cancelled_before_admission: false,
    recorded_initial_refusal: initial_problem is Some(_),
    restart_cid,
    restart: decision,
    restored_state_original: None,
    needs_cancelled_save_recovery: false,
    unstarted_run_replay: false,
  })
  .map_err(issue => Physical(issue))
}

///|
/// Lookup authenticates the original epoch even after expiry, with current
/// scope authority. Missing history never means nonexecution or a new start.
/// It does not prepare a Program, bind a Run, reserve work or dispatch.
pub fn NativeClientRunJournal::lookup_submitted_intent(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
) -> Result[NativeClientSubmittedIntentLookup, NativeClientRunJournalIssue] {
  self.lookup_submitted_intent_with_operations(
    authority,
    reference,
    authority_scope_cid,
    current_authorization,
    now,
    operations=standalone_journal_access(self.database),
  )
}

///|
fn NativeClientRunJournal::lookup_submitted_intent_with_operations(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  before_run~ : (() -> Result[Unit, NativeClientRunJournalIssue])? = None,
) -> Result[NativeClientSubmittedIntentLookup, NativeClientRunJournalIssue] {
  self.with_submitted_intent_lookup(
    authority,
    reference,
    authority_scope_cid,
    current_authorization,
    now,
    (reads, epoch) => {
      self
      .retained_submission(
        reference,
        reads~,
        before_run~,
        unreadable_admission_is_unresolved=true,
      )
      .map(record => {
        match record {
          Some(value) => Submitted(value.with_current_recovery_epoch(epoch))
          None => UnresolvedSubmissionHistory
        }
      })
    },
    operations~,
  )
}

///|
// Authenticate lookup once. A closed operation already owns SQL access; its
// selector owns the admission anchor. Otherwise the selector runs in the
// checked lookup transaction, after the issuance anchor has been verified.
fn[T] NativeClientRunJournal::with_submitted_intent_lookup(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  reference : NativeClientSubmissionReference,
  authority_scope_cid : String,
  current_authorization : Bool,
  now : Double,
  select : (NativeClientJournalReadAccess?, @scope.SubmissionEpochValidity) -> Result[
    T,
    NativeClientRunJournalIssue,
  ],
  operations~ : NativeClientJournalOperationAccess,
) -> Result[T, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  if !current_authorization {
    return Err(AuthorizationDenied)
  }
  if !physical_equal(self.database, authority.database) {
    return Err(InvalidSubmission)
  }
  let epoch = match
    authority.verify_epoch_for_lookup(
      reference.epoch,
      authority_scope_cid,
      current_authorization,
      now,
      operations,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.invalidate_operation_record()
      return Err(Epoch(issue))
    }
  }
  if self.operation_active {
    // This closed command already owns its current originals and actual SQL
    // access. Epoch authentication above retains its monotonic clock/CAS;
    // selected-row admission owns the anchor and immutable relationship once.
    // A trusted target read creates no new transaction or authorization point.
    match self.check_transaction_context(reads~) {
      Ok(_) => ()
      Err(issue) => {
        self.invalidate_operation_record()
        return Err(issue)
      }
    }
    return select(reads, epoch)
  }
  self.transaction_with_reads(
    () => {
      let epoch = match
        self.verify_submission_locked(
          authority,
          reference,
          authority_scope_cid,
          current_authorization,
          reads~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        client_journal_issuance_anchor(
          self.database,
          "client_submitted_intent_custody",
          self.max_records,
          reads~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      select(reads, epoch)
    },
    reads~,
  )
}

///|
/// A retained reference remains readable after its authorization epoch ends.
fn NativeClientSubmittedIntentRecord::with_current_recovery_epoch(
  self : Self,
  epoch : @scope.SubmissionEpochValidity,
) -> Self {
  if epoch is @scope.Admissible {
    self
  } else {
    {
      ..self,
      unstarted_run_replay: false,
      needs_cancelled_save_recovery: false,
    }
  }
}
