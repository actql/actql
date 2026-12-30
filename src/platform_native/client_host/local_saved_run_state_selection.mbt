///|
/// Original identity and saved observation, not a grant or a new Run. The
/// definition/reference come only from the authenticated retained journal.
struct NativeClientSavedRunStateSelection {
  original : NativeClientOriginalRunSelection
  state : NativeClientSavedRunState
}

///|
/// The same authenticated original selected while restoring this state. This
/// metadata neither repeats the lookup nor grants Result access or execution.
pub fn NativeClientSavedRunStateSelection::original(
  self : NativeClientSavedRunStateSelection,
) -> NativeClientOriginalRunSelection {
  self.original
}

///|
pub fn NativeClientSavedRunStateSelection::reference(
  self : NativeClientSavedRunStateSelection,
) -> NativeClientSubmissionReference {
  self.original.reference
}

///|
pub fn NativeClientSavedRunStateSelection::definition(
  self : NativeClientSavedRunStateSelection,
) -> @publication.PublicationContract {
  self.original.definition
}

///|
pub fn NativeClientSavedRunStateSelection::state(
  self : NativeClientSavedRunStateSelection,
) -> NativeClientSavedRunState {
  self.state
}

///|
// Resolve the authenticated scope and retain its current check for this same
// Host and original Read. Selectors must still check at each transaction fence.
fn NativeLocalHostConnection::admit_saved_run_lookup_scope(
  self : Self,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  capture : NativeLocalJournalCapture?,
) -> Result[(String, () -> Bool), NativeClientRunJournalIssue] {
  let scope_result = match capture {
    None => self.authority_scope_cid(principal, connection, crypto)
    Some(original) => {
      guard original.opening is JournalAcquired(host) &&
        physical_equal(host, self) else {
        return Err(AuthorizationDenied)
      }
      original.authority_scope_cid_in_original_read(principal, connection)
    }
  }
  let scope = match scope_result {
    Ok(value) => value
    Err(_) => return Err(AuthorizationDenied)
  }
  let current = () => {
    saved_run_selection_current(
      self,
      crypto,
      principal,
      connection,
      scope,
      capture~,
    )
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  Ok((scope, current))
}

///|
// The argument is a selector only. Check this concrete Host's current adopted
// scope and run/read before and after the bounded, full-custody identity scan.
fn saved_run_selection_current(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
  capture~ : NativeLocalJournalCapture? = None,
) -> Bool {
  if capture is Some(original) {
    return original.authority_scope_cid_in_original_read(principal, connection)
      is Ok(current) &&
      current == scope &&
      original.authorize_in_original_read({
        principal,
        connection,
        resource: "run",
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
  }
  host.authority_scope_cid(principal, connection, crypto) is Ok(current) &&
  current == scope &&
  host.authorize({ principal, connection, resource: "run", operation: "read", })
  is Ok(@authorization.Allow(_))
}

///|
// Shared journal readers validate the selected row/body/Run join. Keep only one
// original selection, with no authority or caller-provided scan callback.
fn NativeClientRunJournal::select_saved_state_run_id_locked(
  self : NativeClientRunJournal,
  authority : NativeClientEpochAuthority,
  scope : String,
  run_id : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[
  (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )?,
  NativeClientRunJournalIssue,
] {
  if !self.transaction_active {
    return Err(CustodyLost)
  }
  self.select_saved_state_run_id_in_snapshot(authority, scope, run_id, reads)
}

///|
/// The lookup is shared by read-only snapshots and the existing Write owners.
fn NativeClientRunJournal::select_saved_state_run_id_in_snapshot(
  self : Self,
  authority : NativeClientEpochAuthority,
  scope : String,
  run_id : String,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (
    NativeClientSubmissionReference,
    @host.ClientRequestIdentity,
    @publication.PublicationContract,
  )?,
  NativeClientRunJournalIssue,
] {
  // Count actual indexed identity selections, not cached Run admissions.
  native_timing_count(30)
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
  match
    @host.read_client_saved_run_by_id(
      scope,
      run_id,
      point => self.read_bounded_journal_point(point, reads),
      original => {
        self.inspect_saved_run_locator_reference(
          authority, original, scope, reads,
        )
      },
    ) {
    Ok((reference, request, definition)) =>
      Ok(
        Some(
          (native_submission_reference_record(reference), request, definition),
        ),
      )
    Err(@host.Absent) => Ok(None)
    Err(@host.Ambiguous) => Err(ForeignRun)
    Err(@host.InvalidOriginal) => Err(CustodyLost)
    Err(@host.Observation(issue)) => Err(issue)
  }
}
