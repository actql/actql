///|
struct NativeRemoteJournalOpenFailure {
  original_issue : NativeRemoteJournalIssue
  mut failed_open : @sqlite.NativeSqliteOpenFailure?
  mut initialized_database : @sqlite.Database?
}

///|
pub fn NativeRemoteJournalOpenFailure::issue(
  self : NativeRemoteJournalOpenFailure,
) -> NativeRemoteJournalIssue {
  self.original_issue
}

///|
/// Retire the same physical handles only. Durable dispatch/cancel/receipt/
/// holding records and reservations are not deleted or settled by this ACK.
pub fn NativeRemoteJournalOpenFailure::retry_cleanup(
  self : NativeRemoteJournalOpenFailure,
) -> Result[Unit, NativeRemoteJournalIssue] {
  if self.failed_open is Some(original) {
    match original.retry_cleanup() {
      Ok(_) => self.failed_open = None
      Err(issue) => return Err(Physical(issue))
    }
  }
  if self.initialized_database is Some(original) {
    match original.close_checked() {
      Ok(_) => self.initialized_database = None
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
struct CoordinatorJournal {
  database : @sqlite.Database
  control : @remote.CoordinatorDispatchJournal
  mut closed : Bool
  mut retiring : Bool
}

///|
pub fn open_journal(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  control : @remote.SiteDispatchJournal,
) -> Result[Journal, NativeRemoteJournalIssue] {
  match open_journal_with_custody(library, path, max_record_bytes, control) {
    Ok(value) => Ok(value)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only construction cannot hand pending custody upward.
      // Actual bounded setup uses the explicit original-custody return port.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn open_journal_with_custody(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  control : @remote.SiteDispatchJournal,
  existing_binding_only~ : Bool = false,
) -> Result[Journal, NativeRemoteJournalOpenError] {
  if max_record_bytes < 0L {
    return Err(RefusedBeforeAcquisition(Physical(@sqlite.InvalidLimit)))
  }
  // Validate the same nominal binding before physical entry. Installation
  // below still compares the actual durable original, with no new identity.
  let expected = match expected_site_binding(control) {
    Ok(value) => value
    Err(issue) => return Err(RefusedBeforeAcquisition(issue))
  }
  let opened = if existing_binding_only {
    library.open_existing_database_with_custody(path, max_record_bytes)
  } else {
    library.open_database_with_custody(path, max_record_bytes)
  }
  let database = match opened {
    Ok(value) => value
    Err(original) =>
      return Err(
        CleanupRequired({
          original_issue: Physical(original.issue()),
          failed_open: Some(original),
          initialized_database: None,
        }),
      )
  }
  let binding = if existing_binding_only {
    require_existing_site_binding(database, expected)
  } else {
    install_site_binding(database, control)
  }
  match binding {
    Ok(_) =>
      Ok({
        database,
        owns_database: true,
        control,
        max_record_bytes,
        closed: false,
        retiring: false,
      })
    Err(issue) =>
      Err(
        CleanupRequired({
          original_issue: issue,
          failed_open: None,
          initialized_database: Some(database),
        }),
      )
  }
}

///|
pub fn open_coordinator_journal(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  control : @remote.CoordinatorDispatchJournal,
) -> Result[CoordinatorJournal, NativeRemoteJournalIssue] {
  match inspect_coordinator_source(library, path, max_record_bytes, control) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match library.open_database(path, max_record_bytes) {
    Ok(database) => Ok({ database, control, closed: false, retiring: false, })
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn CoordinatorJournal::restore_entry(
  self : CoordinatorJournal,
  key : String,
  value : @sqlite.NativeJournalValue,
) -> Result[RecoveredCoordinatorDispatch, NativeRemoteJournalIssue] {
  let durable = match
    @remote.admit_durable_coordinator_dispatch_record(value.body) {
    Ok(record) => record
    Err(issue) => return Err(Protocol(issue))
  }
  let expected_key = match
    @remote.durable_coordinator_dispatch_record_attempt_identity(durable) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  if key != expected_key ||
    value.revision !=
    @remote.durable_coordinator_dispatch_record_revision(durable).to_int64() {
    return Err(StateCollision)
  }
  restore_coordinator_dispatch_observation(self.control, key, durable)
}

///|
fn CoordinatorJournal::require_operational(
  self : CoordinatorJournal,
) -> Result[Unit, NativeRemoteJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  Ok(())
}

///|
fn CoordinatorJournal::restore_request(
  self : CoordinatorJournal,
  request : @remote.DispatchRequest,
  key : String,
  value : @sqlite.NativeJournalValue,
) -> Result[@remote.CoordinatorDispatchIntentRecord, NativeRemoteJournalIssue] {
  self
  .restore_entry(key, value)
  .bind(recovered => {
    if @remote.coordinator_dispatch_intent_matches_request(
        recovered.record,
        request,
      ) {
      Ok(recovered.record)
    } else {
      Err(StateCollision)
    }
  })
}

///|
/// Save the immutable delivery and the initial intent under one commit. An
/// indeterminate commit leaves the existing Database fence in force.
fn CoordinatorJournal::insert_intent(
  self : CoordinatorJournal,
  key : String,
  admission : @remote.CoordinatorDispatchIntentAdmission,
  delivery : String?,
) -> Result[Unit, NativeRemoteJournalIssue] {
  guard delivery is Some(delivery) else {
    return @remote.coordinator_dispatch_admission_durable_json(admission)
      .map_err(issue => Protocol(issue))
      .bind(body => {
        self.database
        .insert("coordinator_dispatch", key, @utf8.encode(body))
        .map(_ => ())
        .map_err(issue => Physical(issue))
      })
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(failure) => return Err(Physical(failure.issue))
  }
  let stored = self.database
    .enter_store_operation(None)
    .map_err(issue => Physical(issue))
    .bind(write => {
      insert_coordinator_dispatch_delivery_in_original_write(
        write, admission, delivery,
      )
    })
  match stored {
    Ok(_) =>
      self.database
      .commit_journal_write()
      .map_err(issue => TransactionCommit(issue))
    Err(issue) => stop_journal_transaction(self.database, Err(issue))
  }
}

///|
fn CoordinatorJournal::accept_existing(
  self : CoordinatorJournal,
  request : @remote.DispatchRequest,
  key : String,
  value : @sqlite.NativeJournalValue,
  delivery : String?,
) -> Result[
  (@remote.DispatchAcceptance, @remote.CoordinatorDispatchIntentRecord),
  NativeRemoteJournalIssue,
] {
  if delivery is Some(delivery) {
    let saved = self.database
      .enter_store_operation(None)
      .map_err(issue => Physical(issue))
      .bind(write => {
        coordinator_original_delivery_bytes(write.read_access(), key)
      })
    match saved {
      Ok(original) if original == @utf8.encode(delivery) => ()
      Ok(_) =>
        match @remote.coordinator_delivery_envelope_json(request, delivery) {
          Ok(_) => return Err(StateCollision)
          Err(issue) => return Err(Protocol(issue))
        }
      Err(issue) => return Err(issue)
    }
  }
  self
  .restore_request(request, key, value)
  .map(record => (@remote.ExistingDispatch, record))
}

///|
/// When a delivery is offered it must be the original canonical poll. An
/// existing intent without a delivery cannot acquire one on replay, since its
/// earlier physical send could already have used different materials.
pub fn CoordinatorJournal::accept(
  self : CoordinatorJournal,
  request : @remote.DispatchRequest,
  delivery~ : String? = None,
) -> Result[
  (@remote.DispatchAcceptance, @remote.CoordinatorDispatchIntentRecord),
  NativeRemoteJournalIssue,
] {
  match self.require_operational() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = match @remote.dispatch_request_attempt_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.read("coordinator_dispatch", key) {
    Ok(value) => return self.accept_existing(request, key, value, delivery)
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Physical(issue))
  }
  let admission = match
    @remote.prepare_coordinator_dispatch_intent(self.control, request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.insert_intent(key, admission, delivery) {
    Ok(_) =>
      @remote.commit_coordinator_dispatch_intent(admission, true).map_err(issue => {
        Protocol(issue)
      })
    Err(Physical(@sqlite.Collision)) =>
      match self.database.read("coordinator_dispatch", key) {
        Ok(value) => self.accept_existing(request, key, value, delivery)
        Err(issue) => Err(Physical(issue))
      }
    Err(issue) => Err(issue)
  }
}

///|
/// Resolve an already durable intent without creating a new one. Query and
/// cancellation operations use this boundary so they cannot admit execution.
pub fn CoordinatorJournal::require(
  self : CoordinatorJournal,
  request : @remote.DispatchRequest,
) -> Result[@remote.CoordinatorDispatchIntentRecord, NativeRemoteJournalIssue] {
  self
  .require_operational()
  .bind(_ => {
    @remote.dispatch_request_attempt_identity(request).map_err(issue => {
      Protocol(issue)
    })
  })
  .bind(key => {
    match self.database.read("coordinator_dispatch", key) {
      Ok(value) => self.restore_request(request, key, value)
      Err(@sqlite.NotFound) => Err(StateCollision)
      Err(issue) => Err(Physical(issue))
    }
  })
}

///|
/// Lend the durable history and immutable delivery from the same original
/// SQLite Read. The caller still applies the live Site and Run authorization.
pub fn CoordinatorJournal::read_dispatch_delivery(
  self : CoordinatorJournal,
  request : @remote.DispatchRequest,
) -> Result[(String, String), NativeRemoteJournalIssue] {
  match self.require_operational() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.database.transaction_step(@sqlite.BeginDeferred) {
    Ok(_) => ()
    Err(failure) => {
      if failure.reply is (@sqlite.SqlConfirmed | @sqlite.SqlReplyLost) {
        self.database.fence_transactions()
      }
      return Err(Physical(failure.issue))
    }
  }
  let result = self.database
    .enter_store_operation(None)
    .map_err(issue => Physical(issue))
    .bind(write => {
      read_coordinator_dispatch_delivery_in_original_read(
        write.read_access(),
        self.control,
        request,
      )
    })
  stop_journal_transaction(self.database, result)
}

///|
pub fn CoordinatorJournal::commit_transition(
  self : CoordinatorJournal,
  transition : @remote.CoordinatorDispatchTransition,
  evidence~ : @remote.RemoteExecutionEvidence? = None,
  subject~ : @remote.RemoteManagedOutputSubject? = None,
  measurement~ : @remote.RemoteManagedOutputMeasurement? = None,
  source_observation~ : @remote.RemoteSourceObservation? = None,
) -> Result[Unit, NativeRemoteJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match
    @remote.coordinator_dispatch_transition_attempt_identity(transition) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let expected = @remote.coordinator_dispatch_transition_expected_revision(
    transition,
  )
  let current_value = match self.database.read("coordinator_dispatch", key) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  if current_value.revision != expected.to_int64() {
    return Err(StateCollision)
  }
  let current = match
    @remote.admit_durable_coordinator_dispatch_record(current_value.body) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let body = match
    @remote.coordinator_dispatch_transition_durable_json(
      current,
      transition,
      evidence~,
      subject~,
      measurement~,
      source_observation~,
    ) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let durable = if @remote.coordinator_dispatch_transition_is_replay(transition) {
    // The exact history is already durable. Read/admission above is the
    // replay linearization point; no CAS/revision write is performed.
    body == current_value.body
  } else {
    match
      self.database.compare_exchange(
        "coordinator_dispatch",
        key,
        expected.to_int64(),
        body,
      ) {
      Ok(revision) => revision == expected.to_int64() + 1L
      Err(@sqlite.Collision) =>
        match self.database.read("coordinator_dispatch", key) {
          Ok(value) =>
            value.revision == expected.to_int64() + 1L && value.body == body
          Err(issue) => return Err(Physical(issue))
        }
      Err(issue) => return Err(Physical(issue))
    }
  }
  if !durable {
    return Err(StateCollision)
  }
  match @remote.commit_coordinator_dispatch_transition(transition, true) {
    Ok(_) => Ok(())
    Err(issue) => Err(Protocol(issue))
  }
}

///|
pub fn CoordinatorJournal::recover_after(
  self : CoordinatorJournal,
  after_key : String,
) -> Result[RecoveredCoordinatorDispatch?, NativeRemoteJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match self.database.scan_after("coordinator_dispatch", after_key) {
    Ok(entry) =>
      self
      .restore_entry(entry.key, { revision: entry.revision, body: entry.body, })
      .map(value => Some(value))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn CoordinatorJournal::close(self : CoordinatorJournal) -> Bool {
  if self.closed {
    return false
  }
  self.close_checked() is Ok(_)
}

///|
/// Retain this same Journal/control/Database until physical retirement. A
/// close intent blocks new I/O; it neither deletes durable records nor returns
/// reservations, and failure cannot become a Closed acknowledgement.
pub fn CoordinatorJournal::close_checked(
  self : CoordinatorJournal,
) -> Result[Unit, NativeRemoteJournalIssue] {
  if self.closed {
    return Ok(())
  }
  self.retiring = true
  match self.database.close_checked() {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => Err(Physical(issue))
  }
}
