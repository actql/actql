///|
pub(all) enum NativeLocalSubmissionRecordIssue {
  JournalCapacity(@host.ClientJournalEncodingIssue)
  Authority
  Journal(NativeLocalAdoptionIssue)
}

///|
pub(all) enum NativeLocalSubmissionRecordPhase {
  PreparationRefused
  AlreadyAdmitted(NativeClientSubmittedRunAdmission)
  AwaitingAdmission
}

///|
/// A retained preparation problem takes precedence over admission reporting.
pub fn native_local_submission_record_phase(
  original : NativeClientSubmittedIntentRecord,
) -> NativeLocalSubmissionRecordPhase {
  if native_client_submitted_preparation_problem(original) is Some(_) {
    return PreparationRefused
  }
  match native_client_submitted_run_admission(original) {
    Some(admission) => AlreadyAdmitted(admission)
    None => AwaitingAdmission
  }
}

///|
pub fn NativeLocalJournalCapture::record_checked_named_local_submission(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  name : String,
  scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  intent : @host.ClientSubmittedIntent,
  now : Double,
) -> Result[NativeClientNamedSubmissionLookup, NativeLocalSubmissionRecordIssue] {
  let checked = check_native_client_submission_journal_capacity(
    native_client_submitted_preparation(preparation),
    reference,
    intent,
  )
  checked
  .map_err(issue => NativeLocalSubmissionRecordIssue::JournalCapacity(issue))
  .bind(_ => {
    self
    .resolve_local_submission_name_in_original_read(
      policy,
      name,
      intent,
      Some(reference),
      scope,
      now,
    )
    .map_err(issue => NativeLocalSubmissionRecordIssue::Journal(issue))
  })
}

///|
/// Check the encoded journal budget before recording the original intent.
/// The CLI may still need its original physical selection around that Write.
pub fn NativeLocalJournalCapture::record_checked_local_submission(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  intent : @host.ClientSubmittedIntent,
  now : () -> Double,
  selection_current~ : (() -> Bool)? = None,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
  restart~ : (NativeClientSubmissionReference, String)? = None,
  initial_problem~ : @host.ClientNodeSubmissionInitialProblem? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalSubmissionRecordIssue] {
  let current = () => selection_current.map(check => check()).unwrap_or(true)
  match
    check_native_client_submission_journal_capacity(
      native_client_submitted_preparation(preparation),
      reference,
      intent,
    ) {
    Ok(_) => ()
    Err(@host.CapacityExceeded) if !current() => return Err(Authority)
    Err(issue) => return Err(JournalCapacity(issue))
  }
  if !current() {
    return Err(Authority)
  }
  let record = match
    self.record_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      reference,
      intent,
      now(),
      https_write~,
      restart~,
      initial_problem~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  if !current() {
    return Err(Authority)
  }
  Ok(record)
}

///|
/// Persist a confirmed preparation refusal for the same recorded intent.
/// Recheck the exact preparing revision after the caller has returned its
/// preparation loan. A lost Write acknowledgement stays unresolved.
pub fn NativeLocalJournalCapture::record_local_preparation_refusal_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  expected : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  clock : () -> Double,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard native_local_submission_record_phase(expected) is AwaitingAdmission else {
    return Err(Journal(CustodyLost))
  }
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    guard physical_equal(host, policy.host) else { return Err(CustodyLost) }
    let (principal, connection) = policy.subjects()
    let reference = expected.reference
    let scope = reference.epoch.authority_scope_cid
    let allowed = () => {
      self.original_submit_allowed(
        host,
        material,
        principal,
        connection,
        scope,
        https_write=policy.https_write,
      )
    }
    match allowed() {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    // Reuse the current epoch clock of the original Submission operation.
    match
      host.epoch.verify_epoch_with_operations(
        reference.epoch,
        scope,
        true,
        clock(),
        operations~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Epoch(issue))
    }
    host.journal
    .record_local_preparation_refusal_with_operations(
      host.epoch,
      expected,
      problem,
      () => allowed() is Ok(true),
      operations,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
fn NativeClientRunJournal::record_local_preparation_refusal_with_operations(
  self : Self,
  epoch : NativeClientEpochAuthority,
  expected : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let reference = expected.reference
  self.transaction_with_reads(
    () => {
      match
        self.verify_submission_locked(
          epoch,
          reference,
          reference.epoch.authority_scope_cid,
          current(),
          reads~,
        ) {
        Ok(_) => ()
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
      let original = match
        self.read_saved_submission_snapshot(reference, reads, Ref(None)) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let row = @host.client_saved_submission_row(original)
      if row.revision != expected.revision {
        return Err(CustodyLost)
      }
      let body = match
        @host.client_saved_submission_preparation_failure_body(
          original,
          expected.intent,
          problem,
          before_construction=submitted_encode_construction(
            self.database,
            operations,
          ),
        ) {
        Ok(value) => value
        Err(_) => return Err(CustodyLost)
      }
      if !current() {
        return Err(AuthorizationDenied)
      }
      self.invalidate_operation_submission()
      match
        compare_exchange_client_journal_value(
          self.database,
          "client_submitted_intents",
          row.key,
          row.revision,
          body,
          operations,
        ) {
        Ok(_) if current() => Ok(())
        Ok(_) => Err(AuthorizationDenied)
        Err(issue) => Err(Physical(issue))
      }
    },
    reads~,
  )
}

///|
pub fn prepare_native_local_values_submission_identity(
  prepared : @host.PreparedClientProgram,
  scope : String,
  reference : NativeClientSubmissionReference,
) -> Result[@host.ClientRequestIdentity, @host.ClientRequestIdentityIssue] {
  @host.prepare_source_free_client_request_identity(
    prepared,
    scope,
    native_client_submission_request_id(reference),
  )
}
