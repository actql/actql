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
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalSubmissionRecordIssue] {
  let current = () => {
    selection_current.map(check => check()).unwrap_or(true)
  }
  match check_native_client_submission_journal_capacity(
    native_client_submitted_preparation(preparation), reference, intent,
  ) {
    Ok(_) => ()
    Err(@host.CapacityExceeded) if !current() => return Err(Authority)
    Err(issue) => return Err(JournalCapacity(issue))
  }
  if !current() {
    return Err(Authority)
  }
  let record = match self.record_submitted_intent_in_original_read(
    principal, connection, scope, reference, intent, now(),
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
pub fn prepare_native_local_values_submission_identity(
  prepared : @host.PreparedClientProgram,
  scope : String,
  reference : NativeClientSubmissionReference,
) -> Result[@host.ClientRequestIdentity, @host.ClientRequestIdentityIssue] {
  @host.prepare_source_free_client_request_identity(
    prepared, scope, native_client_submission_request_id(reference),
  )
}
