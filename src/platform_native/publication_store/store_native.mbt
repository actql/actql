///|
struct Store {
  root : @filesystem.Root
  writer_entrance : NativePublicationStoreEntrance?
  mut lock : @filesystem.Lock?
  mut writer_loan : NativePublicationWriterLoan?
  database : @sqlite.Database
  operation_original : @sqlite.NativeStoreOperationOriginal?
  mut operation_body_active : Bool
  mut borrowed_publication_read : Bool
  mut capture_wire_rows : @sqlite.NativeStoreRead?
  mut operation_return_pending : Bool
  mut operation_return_primary : NativePublicationStoreIssue?
  // The exact acquired child stays here until the original return and that
  // child's cleanup are confirmed. A reader count cannot replace its custody.
  mut pending_result_delivery : ResultDelivery?
  mut saved_result_material : PayloadDelivery?
  mut saved_result_lookup : NativeSavedResultLookup?
  mut pending_payload_verification : NativePayloadVerificationCleanup?
  mut payload_admission_failure : NativePayloadAdmissionFailure?
  authority_cid : String
  journal_identity : @filesystem.NativeFileOwnership
  borrowed_journal_root : @filesystem.Root?
  canonical_publication : Bool
  publication_stamp : PublicationStamp
  capacity_bytes : Int64
  max_objects : Int64
  max_record_bytes : Int32
  active_writers : Map[String, Bool]
  pending_writers : Map[String, PendingPayloadCleanup]
  // Exact ownership acquired but not yet confirmed in the durable allocation
  // record. Capacity stays with this Store until persistence and reclaim finish.
  pending_allocations : Map[String, RecordedAllocation]
  verified_result_staging : Map[String, (String, Bool)]
  preserve_abandoned_results : Bool
  mut deferred_publication_close : Bool
  active_readers : Map[String, Int32]
  clocks : @run_host.ClientPublicationClockConfirmation
  mut closed : Bool
  // Existing close responsibility; no new I/O is admitted after retirement starts.
  mut retiring : Bool
  // Acceptance evidence only: called at the steps of a payload allocation.
  mut allocation_observer : ((String) -> Unit)?
  // Whitebox fault injection at fallible allocation preparation boundaries.
  allocation_failure : Ref[((String) -> NativePublicationStoreIssue?)?]
}

///|
/// Recovery needs the original cross-process writer without a live lender.
pub fn Store::owns_exclusive_advisory_writer(self : Store) -> Bool {
  !self.closed &&
  !self.retiring &&
  (
    self.lock is Some(_) ||
    self.writer_loan is Some({ custody: AdvisoryWriter(_), stores: 1, })
  )
}

///|
// The last Store returns the original writer custody, regardless of the
// order in which the borrowers finish.
priv struct NativePublicationWriterLoan {
  custody : NativePublicationWriterCustody
  mut stores : Int32
}

///|
priv enum NativePublicationWriterCustody {
  AdvisoryWriter(@filesystem.Lock)
  PinnedJournalWriter
}

///|
priv enum NativePayloadVerificationCleanup {
  Open(@filesystem.NativeReaderOpenFailure)
  Reader(@filesystem.Reader)
  PinnedReader(PayloadReader)
  RootOpen(@filesystem.NativeRootOpenFailure)
  Child(
    @filesystem.Root,
    (() -> Result[Unit, @filesystem.NativeFilesystemIssue])?,
  )
}

///|
priv enum NativePayloadAdmissionFailure {
  Begin(@sqlite.NativeSqliteTransactionFailure)
  Body(NativePublicationStoreIssue, @sqlite.NativeSqliteTransactionStopFailure)
  Commit(@sqlite.NativeSqliteJournalCommitFailure)
}

///|
fn native_payload_stop_issue(
  stop : @sqlite.NativeSqliteTransactionStopFailure,
) -> @sqlite.NativeSqliteIssue {
  if stop.rollback is Some(Err(original)) {
    return original.issue
  }
  match stop.state {
    Err(issue) => issue
    Ok(_) =>
      @sqlite.Physical("publication payload transaction stop is unconfirmed")
  }
}

///|
fn NativePayloadAdmissionFailure::issue(
  self : Self,
) -> NativePublicationStoreIssue {
  match self {
    Begin(failure) => Database(failure.issue)
    Body(primary, stop) =>
      OperationCleanup(Some(primary), Database(native_payload_stop_issue(stop)))
    Commit(failure) => {
      let primary = Database(failure.primary.issue)
      match failure.cleanup_failure {
        None => primary
        Some(stop) =>
          OperationCleanup(
            Some(primary),
            Database(native_payload_stop_issue(stop)),
          )
      }
    }
  }
}

///|
/// Original failed preparation with the same existing physical Owners. No
/// wire, persistence, reservation, authority or substitute Store is issued.
struct NativePublicationStoreOpenFailure {
  original_issue : NativePublicationStoreIssue
  mut operation_original : @sqlite.NativeStoreOperationOriginal?
  mut operation_database_alias : @sqlite.Database?
  mut operation_return_pending : Bool
  mut operation_children_closed : Bool
  mut root : @filesystem.Root?
  mut failed_root : @filesystem.NativeRootOpenFailure?
  mut lock : @filesystem.Lock?
  mut failed_lock : @filesystem.NativeLockOpenFailure?
  mut database : @sqlite.Database?
  mut failed_database : @sqlite.NativeSqliteOpenFailure?
  // Missing original constructor custody remains pending. Its primary issue
  // retains the original diagnostic; this marker cannot acknowledge cleanup.
  cleanup_gap : Unit?
}

///|
pub fn NativePublicationStoreOpenFailure::issue(
  self : NativePublicationStoreOpenFailure,
) -> NativePublicationStoreIssue {
  self.original_issue
}

///|
/// Re-observe only the original handles, in reverse preparation order. No
/// reopen/schema repair and no capacity return are performed here. Missing
/// opaque constructor custody remains pending, not a fabricated empty ACK.
fn NativePublicationStoreOpenFailure::retry_cleanup_in_scope(
  self : NativePublicationStoreOpenFailure,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.failed_database is Some(original) {
    match original.retry_cleanup() {
      Ok(_) => self.failed_database = None
      Err(issue) => return Err(Database(issue))
    }
  }
  if self.database is Some(original) {
    match original.close_checked() {
      Ok(_) => self.database = None
      Err(issue) => return Err(Database(issue))
    }
  }
  if self.failed_lock is Some(original) {
    match original.retry_cleanup() {
      Ok(_) => self.failed_lock = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  if self.lock is Some(original) {
    match original.close_checked() {
      Ok(_) => self.lock = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  if self.cleanup_gap is Some(_) {
    return Err(CleanupPending)
  }
  if self.failed_root is Some(original) {
    match original.retry_cleanup() {
      Ok(_) => self.failed_root = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  if self.root is Some(original) {
    match original.close() {
      Ok(_) => self.root = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  Ok(())
}

///|
fn store_open_failure(
  original_issue : NativePublicationStoreIssue,
  operation_original~ : @sqlite.NativeStoreOperationOriginal? = None,
  operation_return_pending~ : Bool = false,
  root~ : @filesystem.Root? = None,
  failed_root~ : @filesystem.NativeRootOpenFailure? = None,
  lock~ : @filesystem.Lock? = None,
  failed_lock~ : @filesystem.NativeLockOpenFailure? = None,
  database~ : @sqlite.Database? = None,
  failed_database~ : @sqlite.NativeSqliteOpenFailure? = None,
  cleanup_gap~ : Unit? = None,
) -> NativePublicationStoreOpenFailure {
  {
    original_issue,
    operation_original,
    operation_database_alias: None,
    operation_return_pending,
    operation_children_closed: false,
    root,
    failed_root,
    lock,
    failed_lock,
    database,
    failed_database,
    cleanup_gap,
  }
}

///|
/// A failed open keeps the same routing carrier as well as every physical
/// child. Scope cleanup cannot acknowledge any of those children in advance.
pub fn NativePublicationStoreOpenFailure::retry_cleanup(
  self : NativePublicationStoreOpenFailure,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.operation_original is Some(original) else {
    return self.retry_cleanup_in_scope()
  }
  if self.operation_return_pending {
    match original.leave_store() {
      Ok(_) => {
        self.operation_return_pending = false
        self.operation_database_alias = None
        if self.operation_children_closed {
          self.operation_original = None
          return Ok(())
        }
      }
      Err(issue) =>
        if self.operation_children_closed {
          return Err(OperationRouting(Some(self.original_issue), issue))
        }
    }
  }
  // Retain the actual DATA shell separately before physical cleanup can clear
  // its constructor field. Last-alias retirement follows confirmed return.
  if self.operation_database_alias is None {
    self.operation_database_alias = match self.database {
      Some(database) => Some(database)
      None =>
        match self.failed_database {
          Some(failure) =>
            match failure.borrow_original_database_cleanup(original) {
              Ok(database) => database
              Err(issue) => return Err(Database(issue))
            }
          None => None
        }
    }
  }
  match original.enter_cleanup() {
    Err(issue) => return Err(Database(issue))
    Ok(_) => ()
  }
  let result = self.retry_cleanup_in_scope()
  self.operation_children_closed = result is Ok(_)
  self.operation_return_pending = true
  let after = original.leave_store()
  match after {
    Err(issue) =>
      Err(
        OperationRouting(
          match result {
            Ok(_) => None
            Err(primary) => Some(primary)
          },
          issue,
        ),
      )
    Ok(_) => {
      self.operation_return_pending = false
      self.operation_database_alias = None
      if result is Ok(_) {
        self.operation_original = None
      }
      result
    }
  }
}

///|
fn Store::require_operation_ready(
  self : Store,
  cleanup_work : Bool,
  physical_cleanup : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  if (
      self.payload_admission_failure is Some(_) ||
      self.deferred_publication_close
    ) &&
    !physical_cleanup {
    return Err(CleanupPending)
  }
  if !cleanup_work && self.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  let original = self.operation_original
  if self.operation_body_active || self.operation_return_pending {
    return Err(CleanupPending)
  }
  if original is Some(_) {
    if !cleanup_work && self.pending_result_delivery is Some(_) {
      return Err(CleanupPending)
    }
  }
  Ok(())
}

///|
/// The original Journal owns entry and return; the Store borrows its Write.
pub fn Store::require_borrowed_journal_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .require_borrowed_journal_scope(write.read_access())
  .bind(_ => {
    if self.operation_original is None {
      match write.pinned_write_current() {
        Ok(true) => ()
        Ok(false) => return Err(InvalidConfiguration)
        Err(issue) => return Err(Database(issue))
      }
    }
    Ok(())
  })
}

///|
/// The Native route retains its physical loan. A combined Store without
/// that route borrows from the identical pinned Journal this Store opened on.
fn Store::require_borrowed_journal_scope(
  self : Store,
  read : @sqlite.NativeStoreRead,
) -> Result[Unit, NativePublicationStoreIssue] {
  let authorized = match self.operation_original {
    Some(original) =>
      read.matches_original_store_operation(original) &&
      original.pending_scope() is Ok(true)
    None =>
      self.canonical_publication &&
      self.borrowed_journal_root is Some(_) &&
      self.database.uses_pinned_local_journal() &&
      read.belongs_to(self.database)
  }
  guard authorized else { return Err(InvalidConfiguration) }
  guard !self.borrowed_publication_read else { return Err(CleanupPending) }
  self.require_operation_ready(false, false)
}

///|
fn[T] Store::with_borrowed_journal_write(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  call : (@sqlite.NativeStoreWrite) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match self.require_borrowed_journal_write(write) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.operation_body_active = true
  defer {
    self.operation_body_active = false
  }
  call(write)
}

///|
// Existing Native diagnostic slots, private to the Store.
const PUBLICATION_STORE_CURRENT_COUNT = 14

///|
const PUBLICATION_STORE_SCOPE_COUNT = 15

///|
/// Admit the operation before handing its row access to the body.
fn Store::enter_operation(
  self : Store,
  cleanup_work : Bool,
  final_close : Bool,
  physical_cleanup : Bool,
) -> Result[@sqlite.NativeStoreWrite, NativePublicationStoreIssue] {
  native_publication_result_timing_count(PUBLICATION_STORE_SCOPE_COUNT)
  match self.require_operation_ready(cleanup_work, physical_cleanup) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let original = self.operation_original
  match
    self.database.enter_store_operation(original, cleanup_work~, final_close~) {
    Err(issue) => return Err(Database(issue))
    Ok(access) => {
      if original is Some(_) {
        self.operation_body_active = true
      }
      Ok(access)
    }
  }
}

///|
fn[T] Store::finish_operation(
  self : Store,
  result : Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match self.operation_original {
    None => result
    Some(original) => {
      self.operation_body_active = false
      self.complete_original_return(original, result)
    }
  }
}

///|
fn[T] Store::with_read(
  self : Store,
  call : (@sqlite.NativeStoreRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match self.enter_operation(false, false, false) {
    Err(issue) => Err(issue)
    Ok(access) => self.finish_operation(call(access.read_access()))
  }
}

///|
// The original Journal already owns entry and return. Refuse foreign, expired
// or unavailable loans before lending rows to the operation.
fn[T] Store::with_borrowed_read(
  self : Store,
  read : @sqlite.NativeStoreRead,
  call : (@sqlite.NativeStoreRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  guard read.belongs_to(self.database) &&
    self.operation_original is Some(original) &&
    read.matches_original_store_operation(original) &&
    original.pending_scope() is Ok(true) else {
    return Err(InvalidConfiguration)
  }
  guard !self.borrowed_publication_read else { return Err(CleanupPending) }
  self
  .require_operation_ready(false, false)
  .bind(_ => {
    self.borrowed_publication_read = true
    defer {
      self.borrowed_publication_read = false
    }
    call(read)
  })
}

///|
struct NativePublicationRead {
  store : Store
  rows : @sqlite.NativeStoreRead
  mut live : Bool
}

///|
/// Recheck custody while an already entered Read is lending its rows.
pub fn NativePublicationRead::retained_data_current(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.store
  guard self.live else { return Err(InvalidConfiguration) }
  if require_store_open(store) is Err(issue) {
    return Err(issue)
  }
  if store.operation_return_pending ||
    store.pending_result_delivery is Some(_) ||
    store.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  guard store.operation_original is Some(original) &&
    self.rows.matches_original_store_operation(original) &&
    original.pending_scope() is Ok(true) &&
    (!store.borrowed_publication_read || store.borrowed_journal_root is Some(_)) else {
    return Err(InvalidConfiguration)
  }
  Ok(())
}

///|
pub fn[T] Store::with_publication_read(
  self : Store,
  run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  self.with_read(rows => lend_publication_read(self, rows, run))
}

///|
pub fn[T] Store::with_journal_publication_read(
  self : Store,
  rows : @sqlite.NativeStoreRead,
  run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  self.with_borrowed_read(rows, read => lend_publication_read(self, read, run))
}

///|
fn[T] lend_publication_read(
  store : Store,
  rows : @sqlite.NativeStoreRead,
  run : (NativePublicationRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  let read : NativePublicationRead = { store, rows, live: true, }
  defer {
    read.live = false
  }
  run(read)
}

///|
fn[T] Store::with_write(
  self : Store,
  call : (@sqlite.NativeStoreWrite) -> Result[T, NativePublicationStoreIssue],
  cleanup_work~ : Bool = false,
  final_close~ : Bool = false,
  physical_cleanup~ : Bool = false,
) -> Result[T, NativePublicationStoreIssue] {
  match self.enter_operation(cleanup_work, final_close, physical_cleanup) {
    Err(issue) => Err(issue)
    Ok(access) => self.finish_operation(call(access))
  }
}

///|
struct NativePublicationWrite {
  store : Store
  rows : @sqlite.NativeStoreWrite
  context : @run_host.CommittedReadContext?
  retain_confirmation : ((@publication.CommittedPublicationConfirmation) -> Unit)?
  mut live : Bool
}

///|
pub fn[T] Store::with_publication_write(
  self : Store,
  run : (NativePublicationWrite) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  self.with_write(rows => lend_publication_write(self, rows, None, None, run))
}

///|
/// Activate one borrowed Journal Write. This is the only physical loan check
/// for the publication commit; it runs after binding the committed context.
pub fn[T] Store::with_journal_publication_write(
  self : Self,
  journal : @sqlite.NativeStoreWrite,
  run : (NativePublicationWrite) -> Result[T, NativePublicationStoreIssue],
  committed_context~ : @run_host.CommittedReadContext? = None,
  retain_confirmation~ : ((@publication.CommittedPublicationConfirmation) -> Unit)? = None,
) -> Result[T, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(journal, rows => {
    lend_publication_write(
      self, rows, committed_context, retain_confirmation, run,
    )
  })
}

///|
fn[T] lend_publication_write(
  store : Store,
  rows : @sqlite.NativeStoreWrite,
  context : @run_host.CommittedReadContext?,
  retain_confirmation : ((@publication.CommittedPublicationConfirmation) -> Unit)?,
  run : (NativePublicationWrite) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  let write : NativePublicationWrite = {
    store,
    rows,
    context,
    retain_confirmation,
    live: true,
  }
  defer {
    write.live = false
  }
  run(write)
}

///|
fn[T] Store::complete_original_return(
  self : Store,
  original : @sqlite.NativeStoreOperationOriginal,
  result : Result[T, NativePublicationStoreIssue],
  prior_primary~ : NativePublicationStoreIssue? = None,
) -> Result[T, NativePublicationStoreIssue] {
  // Register this duty before invoking a callback that can fail or reenter.
  // Physical child close alone does not acknowledge the original return.
  self.operation_return_pending = true
  self.operation_return_primary = match result {
    Ok(_) => prior_primary
    Err(primary) => Some(primary)
  }
  match original.leave_store() {
    Err(issue) => Err(OperationRouting(self.operation_return_primary, issue))
    Ok(_) => {
      self.operation_return_pending = false
      self.operation_return_primary = None
      result
    }
  }
}

///|
/// Reconcile only this Store's outstanding original return. No Store body,
/// SQL, child close or acquisition is replayed. False means no pending duty;
/// only the original coordinator's successful return clears the mirror.
pub fn Store::reconcile_original_return(
  self : Store,
) -> Result[Bool, NativePublicationStoreIssue] {
  if self.operation_body_active {
    return Err(CleanupPending)
  }
  if !self.operation_return_pending {
    return Ok(false)
  }
  guard self.operation_original is Some(original) else {
    return Err(CleanupPending)
  }
  let prior = self.operation_return_primary
  // Keep the mirror latched and deny reentry throughout both callbacks.
  self.operation_body_active = true
  let returned = match original.leave_store() {
    Ok(_) => Ok(())
    Err(_) =>
      // A failed normal return can only recover through the existing same
      // original cleanup entry. Its success alone is not a return ACK.
      match original.enter_cleanup() {
        Err(issue) => Err(issue)
        Ok(_) => original.leave_store()
      }
  }
  self.operation_body_active = false
  match returned {
    Err(issue) => Err(OperationRouting(prior, issue))
    Ok(_) => {
      self.operation_return_pending = false
      // Retain the original primary observation; this ACK cannot clear the
      // underlying operation failure or restore normal dispatch.
      Ok(true)
    }
  }
}

///|
/// Close only a Result child whose successful acquisition could not be
/// returned. The same Store retains it before the fallible return; no new
/// delivery, Reader, attempt or SQL acquisition is issued by this method.
pub fn Store::retry_pending_result_delivery_cleanup(
  self : Store,
) -> Result[Bool, NativePublicationStoreIssue] {
  match self.reconcile_original_return() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.pending_result_delivery is Some(original) else { return Ok(false) }
  match original.close() {
    Err(issue) => Err(issue)
    Ok(_) => {
      self.pending_result_delivery = None
      Ok(true)
    }
  }
}

///|
/// Open the selected Local Store. The combined case borrows the already
/// admitted Journal; a Native construction scope may accompany that Journal.
/// Observation opens preserve abandoned payloads for the next writer's
/// recovery. An observation of an existing combined Store can proceed without
/// reserving its writer entrance and still owns the handles it opens.
pub fn open_original_local_store_with_custody(
  journal : NativePublicationStoreJournal,
  original : @sqlite.NativeStoreOperationOriginal?,
  root_path : String,
  authority_cid : String,
  capacity_bytes : Int64,
  max_objects : Int64,
  max_record_bytes : Int64,
  existing~ : Bool = false,
  preserve_abandoned_results~ : Bool = false,
  diagnostic_ceiling~ : Int32? = None,
  root_ownership~ : @filesystem.NativeFileOwnership? = None,
  entrance~ : NativePublicationStoreEntrance? = None,
  writer_lender? : Store,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Store, NativePublicationStoreOpenError] {
  if capacity_bytes < 0L ||
    max_objects < 1L ||
    max_record_bytes < 1L ||
    max_record_bytes > 2147483647L {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  match journal {
    CombinedJournal((database, _, _, _)) if root_ownership is None ||
      (original is None && !database.uses_pinned_local_journal()) =>
      return Err(RefusedBeforeAcquisition(InvalidConfiguration))
    StandaloneJournal(_) if entrance is Some(_) || original is None =>
      return Err(RefusedBeforeAcquisition(InvalidConfiguration))
    _ => ()
  }
  let writer_loan : NativePublicationWriterLoan? = if writer_lender
    is Some(owner) {
    let loan = match owner.writer_loan {
      Some(loan) => Some(loan)
      None =>
        owner.lock.map(lock => { custody: AdvisoryWriter(lock), stores: 1, })
    }
    guard existing &&
      entrance is None &&
      original is Some(_) &&
      journal is CombinedJournal((database, _, _, _)) &&
      physical_equal(database, owner.database) &&
      !owner.closed &&
      !owner.retiring &&
      loan is Some(loan) else {
      return Err(RefusedBeforeAcquisition(StateCollision))
    }
    Some(loan)
  } else {
    None
  }
  if original is Some(scope) {
    match scope.enter_store() {
      Err(issue) =>
        return Err(
          CleanupRequired(
            store_open_failure(Database(issue), operation_original=Some(scope)),
          ),
        )
      Ok(_) => ()
    }
  }
  let result = open_store_owned_with_custody(
    journal,
    root_path,
    authority_cid,
    capacity_bytes,
    max_objects,
    max_record_bytes,
    existing,
    diagnostic_ceiling~,
    operation_original=original,
    preserve_abandoned_results~,
    writer_lender~,
    root_ownership~,
    entrance~,
    root_primitives?,
  )
  guard original is Some(original) else { return result }
  // Every failed constructor is retained before attempting the return scope.
  if result is Err(CleanupRequired(failure)) {
    failure.operation_original = Some(original)
  }
  match original.leave_store() {
    Ok(_) => {
      if writer_lender is Some(lender) &&
        writer_loan is Some(loan) &&
        result is Ok(store) {
        loan.stores += 1
        lender.writer_loan = Some(loan)
        store.writer_loan = Some(loan)
      }
      result
    }
    Err(issue) => {
      let failure = match result {
        Ok(store) =>
          store_open_failure(
            OperationRouting(None, issue),
            operation_original=Some(original),
            operation_return_pending=true,
            root=Some(store.root),
            lock=store.lock,
            database=if store.borrowed_journal_root is None {
              Some(store.database)
            } else {
              None
            },
          )
        Err(RefusedBeforeAcquisition(primary)) =>
          store_open_failure(
            OperationRouting(Some(primary), issue),
            operation_original=Some(original),
            operation_return_pending=true,
          )
        Err(CleanupRequired(failure)) =>
          // Preserve the original primary, plus this separate return failure.
          store_open_failure(
            OperationRouting(Some(failure.issue()), issue),
            operation_original=Some(original),
            operation_return_pending=true,
            root=failure.root,
            failed_root=failure.failed_root,
            lock=failure.lock,
            failed_lock=failure.failed_lock,
            database=failure.database,
            failed_database=failure.failed_database,
            cleanup_gap=failure.cleanup_gap,
          )
      }
      Err(CleanupRequired(failure))
    }
  }
}

///|
fn require_store_open(
  store : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  if store.closed {
    Err(Closed)
  } else if store.retiring {
    Err(CleanupPending)
  } else {
    Ok(())
  }
}

///|
/// Acceptance evidence only: `observer` is called with `"allocated"` once the
/// private staging file exists and before its ownership is durable, and with
/// `"owned"` once the ownership is durable and before the file gets its
/// public name. Effect Source custody also emits `effect-custody-before-intent`,
/// `effect-custody-intent-saved` and `effect-custody-before-terminal` around its
/// metadata persistence boundaries. These are observation seams, not state proof.
pub fn Store::observe_allocation(
  self : Store,
  observer : (String) -> Unit,
) -> Unit {
  self.allocation_observer = Some(observer)
}

///|
fn observe(store : Store, step : String) -> Unit {
  match store.allocation_observer {
    Some(observer) => observer(step)
    None => ()
  }
}

///|
fn[T] allocation_prepare(
  store : Store,
  step : String,
  operation : () -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match require_store_open(store) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if store.allocation_failure.val is Some(inject) && inject(step) is Some(issue) {
    return Err(issue)
  }
  // The existing observation seam can retire this same Store. Its callback
  // grants no permission to start I/O after returning.
  match require_store_open(store) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  operation()
}

///|
/// The name of the private allocation area a payload is first created in.
/// The area is a directory this Store creates exclusively; its recorded
/// identity, not its name, is what proves that what is inside was created by
/// this allocation.
fn allocation_name(
  request : @payload.PublicationPayloadRequest,
  ordinal : Int64,
) -> String {
  @payload.prepare_publication_payload_allocation_name(request, ordinal)
}

///|
/// The file name inside an allocation area.
const ALLOCATION_FILE : String = @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE

///|
/// What the Store recorded about a request's allocation area: its name and,
/// once the area existed, its identity. A name without an identity gives no
/// authority over anything found at that name.
priv struct RecordedAllocation {
  name : String
  identity : @filesystem.NativeFileOwnership?
}

///|
fn allocation_body(allocation : RecordedAllocation) -> Bytes {
  @payload.encode_publication_payload_allocation(
    allocation.name,
    allocation.identity.map(identity => {
      device: identity.device,
      inode: identity.inode,
    }),
  )
}

///|
/// The allocation recorded for a request, if any. A recorded body that is
/// not an allocation of this request is a collision, never a name to touch.
fn recorded_allocation(
  store_read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
) -> Result[RecordedAllocation?, NativePublicationStoreIssue] {
  match
    store_read.read(
      @payload.publication_payload_allocation_namespace(),
      record_key(request),
    ) {
    Ok(value) =>
      match @payload.admit_publication_payload_allocation(request, value.body) {
        Err(_) => Err(StateCollision)
        Ok(allocation) =>
          Ok(
            Some({
              name: @payload.publication_payload_allocation_name(allocation),
              identity: @payload.publication_payload_allocation_ownership(
                allocation,
              ).map(identity => {
                device: identity.device,
                inode: identity.inode,
              }),
            }),
          )
      }
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Database(issue))
  }
}

///|
/// The ordinal of the next allocation for a request: one more than the last
/// recorded one, so every allocation of a key has its own area, and a name
/// that could not be created is never tried again.
fn next_allocation_ordinal(
  store_read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
) -> Result[Int64, NativePublicationStoreIssue] {
  match recorded_allocation(store_read, request) {
    Ok(None) => Ok(1L)
    Ok(Some(allocation)) =>
      match
        @payload.next_publication_payload_allocation_ordinal(
          request,
          allocation.name,
        ) {
        Ok(ordinal) => Ok(ordinal)
        Err(_) => Err(StateCollision)
      }
    Err(issue) => Err(issue)
  }
}

///|
/// Record a request's allocation durably: first its name, before the area
/// exists; then, once the area was created exclusively, its identity.
fn record_allocation(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  key : String,
  allocation : RecordedAllocation,
  cleanup_owned~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  let body = allocation_body(allocation)
  let inserted = if cleanup_owned {
    insert_owned_cleanup_record(
      store_write,
      store,
      @payload.publication_payload_allocation_namespace(),
      key,
      body,
    )
  } else {
    store_write.insert(
      @payload.publication_payload_allocation_namespace(),
      key,
      body,
    )
  }
  match inserted {
    Ok(_) => return Ok(())
    Err(@sqlite.Collision) => ()
    Err(issue) => return Err(Database(issue))
  }
  let current = match
    store_write
    .read_access()
    .read(@payload.publication_payload_allocation_namespace(), key) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  match
    store_write.compare_exchange(
      @payload.publication_payload_allocation_namespace(),
      key,
      current.revision,
      body,
    ) {
    Ok(_) => Ok(())
    Err(issue) => Err(Database(issue))
  }
}

///|
/// Called only by the existing ownership-checked cleanup paths. It records an
/// already retained identity/tombstone; it cannot create a fresh reservation.
fn insert_owned_cleanup_record(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  table : String,
  key : String,
  body : Bytes,
) -> Result[Int64, @sqlite.NativeSqliteIssue] {
  match store.operation_original {
    Some(original) =>
      store_write.insert_original_store_cleanup(original, table, key, body)
    None => store_write.insert(table, key, body)
  }
}

///|
/// The allocation area of a request when, and only when, the Store proved it
/// created it: the recorded identity matches the directory found at the
/// name. Anything inside was created by this allocation, since the area was
/// empty when it was created and only this Store creates names in it.
priv struct OwnedAllocation {
  name : String
  identity : @filesystem.NativeFileOwnership
  area : @filesystem.Root
  file : @filesystem.NativeFileGeneration?
}

///|
fn owned_allocation(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[OwnedAllocation?, NativePublicationStoreIssue] {
  let (name, identity) = match recorded_allocation(store_read, request) {
    Ok(Some({ name, identity: Some(identity), })) => (name, identity)
    Ok(_) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let actual = match store.root.inspect_directory(name) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(@filesystem.GenerationMismatch) => return Ok(None)
    Err(issue) => return Err(Filesystem(issue))
  }
  if actual.device != identity.device || actual.inode != identity.inode {
    return Ok(None)
  }
  let area = match store.root.open_child(name) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let file = match area.inspect_generation(ALLOCATION_FILE) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  Ok(Some({ name, identity, area, file, }))
}

///|
// An intent without acquired ownership cannot distinguish a directory made
// by a dead process from a foreign entry. Absence can be synchronized and
// reclaimed; presence requires reconciliation, never name-only deletion.
fn allocation_owner_unknown(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[Bool, NativePublicationStoreIssue] {
  match recorded_allocation(store_read, request) {
    Ok(Some({ name, identity: None, })) =>
      match store.root.inspect_directory(name) {
        Ok(None) => Ok(false)
        Ok(Some(_)) | Err(@filesystem.GenerationMismatch) => Ok(true)
        Err(issue) => Err(Filesystem(issue))
      }
    Ok(_) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
/// Reclaim what an owned allocation area holds: the file, only when it is
/// the recorded generation or no generation was recorded yet, then the
/// area itself once empty.
fn reclaim_owned_allocation(
  store : Store,
  record : @payload.PublicationPayloadRecord,
  allocation : OwnedAllocation,
) -> Result[Unit, NativePublicationStoreIssue] {
  match allocation.file {
    Some(generation) => {
      match @payload.publication_payload_record_ownership(record) {
        Some(owner) =>
          if !allocation_matches(generation, owner) {
            return Err(Filesystem(@filesystem.GenerationMismatch))
          }
        None => ()
      }
      match
        filesystem(
          allocation.area.reclaim_generation(ALLOCATION_FILE, generation),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    None => ()
  }
  match
    filesystem(
      store.root.remove_directory(allocation.name, allocation.identity),
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(CleanupPending)
    Err(issue) => Err(issue)
  }
}

///|
let store_format_marker : String = "publication-format.json"

///|
let store_format_body : Bytes = b"{\"version\":\"actql-native-publication-store/0.1\",\"isolation\":\"execution-namespace\"}"

///|
fn read_store_format(
  root : @filesystem.Root,
  generation : @filesystem.NativeFileGeneration,
) -> Bool {
  guard generation.size == store_format_body.length().to_int64() else {
    return false
  }
  guard root.open_reader(store_format_marker, generation) is Ok(reader) else {
    return false
  }
  defer ignore(reader.close())
  match reader.next(store_format_body.length()) {
    Ok(chunk) => chunk.bytes == store_format_body
    Err(_) => false
  }
}

///|
fn admit_store_format(
  root : @filesystem.Root,
  root_path : String,
  establish : Bool,
  existing_only~ : Bool = false,
) -> Result[Unit, NativePublicationStoreIssue] {
  match root.inspect_generation(store_format_marker) {
    Ok(Some(generation)) =>
      if read_store_format(root, generation) {
        return Ok(())
      } else {
        return Err(UnknownStoreFormat(root_path))
      }
    Ok(None) if existing_only => return Err(UnknownStoreFormat(root_path))
    Ok(None) => ()
    Err(_) => return Err(StoreFormatIo(root_path))
  }
  let lock_name = ".actql-publication.lock"
  let allowed : Array[@filesystem.NativeDirectoryMember] = match
    root.inspect_generation(lock_name) {
    Ok(Some(_)) => [{ name: lock_name, kind: File, }]
    Ok(None) => []
    Err(_) => return Err(StoreFormatIo(root_path))
  }
  match root.check_directory_members(allowed) {
    Ok(_) => ()
    Err(GenerationMismatch) => return Err(UnknownStoreFormat(root_path))
    Err(_) => return Err(StoreFormatIo(root_path))
  }
  if !establish {
    return Ok(())
  }
  guard root.create_writer(
      ".actql-publication-format.tmp",
      store_format_body.length().to_int64(),
    )
    is Ok(writer) else {
    return Err(StoreFormatIo(root_path))
  }
  if writer.append(store_format_body) is Ok(_) &&
    writer.seal_file(store_format_marker) is Ok(_) {
    Ok(())
  } else {
    ignore(writer.cancel())
    Err(StoreFormatIo(root_path))
  }
}

///|
priv struct PendingPayloadCleanup {
  physical : @filesystem.Writer
  staged : @payload.PublicationResultStagingRecord?
  mut stopped : Bool
  mut reclaimed : Bool
}

///|
struct PayloadWriter {
  store : Store
  record : @payload.PublicationPayloadRecord
  physical : @filesystem.Writer
  hash : @sha.Hasher
  mut sealed_original : (
    @payload.PublicationPayloadGeneration,
    @payload.PayloadDigest,
  )?
  mut closed : Bool
}

///|
/// Exact recovery owner for one payload request whose writer could not be
/// returned or cancelled durably. It never scans or reclaims another active
/// payload occurrence.
struct PayloadCleanupOwner {
  store : Store
  request : @payload.PublicationPayloadRequest
  mut complete : Bool
}

///|
struct PayloadReader {
  store : Store
  material_generation_cid : String
  physical : @filesystem.Reader
  hash : @sha.Hasher
  proof : @payload.PayloadReadCursor
  expected_digest : @payload.PayloadDigest
  mut closed : Bool
}

///|
priv enum NativePayloadSerialization {
  SavedText(@publication.ResultDeliverySerializer)
  SavedArrow(@publication.ResultArrowDelivery)
}

///|
struct PayloadDelivery {
  reader : PayloadReader
  frames : @publication.DurableResultRowFrames
  serializer : NativePayloadSerialization
  read_workspace : PayloadDeliveryReadWorkspace?
  rows : @publication.ResultDeliveryRows
  input_chunk_bytes : Int32
  expected_rows : Int64
  max_delivery_bytes : Int64
  hash : @sha.Hasher?
  mut pending : Bytes
  mut pending_offset : Int32
  mut pending_rows : Int64
  mut input_finished : Bool
  mut produced_bytes : Int64
  mut emitted_bytes : Int64
  mut delivery_digest : String?
  // Private standalone constructor port used by the component controls. An
  // installed Store always uses its nominal operation original instead.
  mut chunk_construction : ((Int32) -> Result[Unit, NativePublicationStoreIssue])?
  mut funded_chunk_bytes : Int32
  mut closed : Bool
}

///|
priv enum PayloadDeliveryReadBudget {
  DeclaredRowNodes(Int32)
  ObservedText(@source.ParseLimits, Int32)
}

///|
priv struct PayloadDeliveryReadWorkspace {
  budget : PayloadDeliveryReadBudget
  mut row_bytes : Int32
  mut funded_peak : Int64
  mut funded_span : Int64
}

///|
struct ConfirmedPayloadDelivery {
  source : PayloadDelivery
  progress : @publication.DeliverySinkProgress
  mut closed : Bool
}

///|
struct ResultDelivery {
  store : Store
  source : ConfirmedPayloadDelivery
  index : @publication.PublicationContract
  manifest : @publication.PublicationContract
  grant : @publication.PublicationContract
  attempt : @publication.PublicationContract
  streaming : @publication.PublicationContract
  mut record_revision : Int64
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  mut source_summary : NativePublicationDeliverySummary?
  mut failure_confirmed : Int64?
  mut terminal_observed_at : String
  mut terminal_original : NativeDeliveryTerminalOriginal?
  mut succeeded : NativeResultDeliverySuccess?
  mut closed : Bool
}

///|
fn[T] protocol(
  result : Result[T, @payload.PublicationPayloadIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn[T] database(
  result : Result[T, @sqlite.NativeSqliteIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn[T] filesystem(
  result : Result[T, @filesystem.NativeFilesystemIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Filesystem(issue))
  }
}

///|
pub fn open_store(
  library : @sqlite.Library,
  root_path : String,
  authority_cid : String,
  capacity_bytes : Int64,
  max_objects : Int64,
  max_record_bytes : Int64,
) -> Result[Store, NativePublicationStoreIssue] {
  match
    open_store_with_custody(
      library, root_path, authority_cid, capacity_bytes, max_objects, max_record_bytes,
    ) {
    Ok(value) => Ok(value)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only entrance has no failure-custody return port. It is
      // not a funded fallback; new bounded callers select the explicit API.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn open_store_with_custody(
  library : @sqlite.Library,
  root_path : String,
  authority_cid : String,
  capacity_bytes : Int64,
  max_objects : Int64,
  max_record_bytes : Int64,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Store, NativePublicationStoreOpenError] {
  open_store_owned_with_custody(
    StandaloneJournal(library),
    root_path,
    authority_cid,
    capacity_bytes,
    max_objects,
    max_record_bytes,
    false,
    diagnostic_ceiling~,
  )
}

///|
/// Check the adopted publication directory's physical layout before using
/// the combined Journal. This operation acquires no writer lock.
pub fn require_combined_publication_layout(
  root : @filesystem.Root,
  root_path : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  let split = @run_host.client_local_publication_database_filename()
  for
    file in [
      split,
      split + "-wal",
      split + "-shm",
      split + "-journal",
      store_format_marker,
    ] {
    match root.inspect_generation(file) {
      Ok(None) => ()
      Ok(Some(_)) => return Err(UnknownStoreFormat(root_path))
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  Ok(())
}

///|
fn open_store_owned_with_custody(
  journal : NativePublicationStoreJournal,
  root_path : String,
  authority_cid : String,
  capacity_bytes : Int64,
  max_objects : Int64,
  max_record_bytes : Int64,
  existing_only : Bool,
  preserve_abandoned_results~ : Bool = false,
  diagnostic_ceiling~ : Int32? = None,
  operation_original~ : @sqlite.NativeStoreOperationOriginal? = None,
  root_ownership~ : @filesystem.NativeFileOwnership? = None,
  entrance~ : NativePublicationStoreEntrance? = None,
  writer_lender~ : Store? = None,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[Store, NativePublicationStoreOpenError] {
  if capacity_bytes < 0L ||
    max_objects < 1L ||
    max_record_bytes < 1L ||
    max_record_bytes > 2147483647L {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(RefusedBeforeAcquisition(Filesystem(@filesystem.InvalidLimit)))
  }
  let combined = journal is CombinedJournal(_)
  let opened_root = match root_primitives {
    Some(primitives) =>
      @filesystem.open_root_in_current_read_context_with_custody(
        root_path,
        diagnostic_ceiling.unwrap_or(4096),
        private_root=root_ownership is Some(_),
        primitives~,
      )
    None => @filesystem.open_root_with_custody(root_path, diagnostic_ceiling~)
  }
  let root = match opened_root {
    Ok(value) => value
    Err(failure) =>
      return Err(
        CleanupRequired(
          store_open_failure(
            Filesystem(failure.issue()),
            failed_root=Some(failure),
          ),
        ),
      )
  }
  if root_ownership is Some(expected) {
    let refused = match root.private_ownership() {
      Ok(actual) if actual == expected => None
      Ok(_) => Some(StateCollision)
      Err(issue) => Some(Filesystem(issue))
    }
    if refused is Some(issue) {
      return Err(CleanupRequired(store_open_failure(issue, root=Some(root))))
    }
  }
  if writer_lender is Some(owner) {
    guard owner.root.private_ownership() is Ok(expected) &&
      root_ownership == Some(expected) else {
      return Err(
        CleanupRequired(store_open_failure(StateCollision, root=Some(root))),
      )
    }
  }
  if !combined {
    match admit_store_format(root, root_path, false, existing_only~) {
      Ok(_) => ()
      Err(issue) =>
        return Err(CleanupRequired(store_open_failure(issue, root=Some(root))))
    }
  }
  let (lock, writer_loan) = match entrance {
    Some(admitted) =>
      match admitted.take(root, root_path, root_ownership) {
        Ok(lock) => (Some(lock), None)
        Err(issue) =>
          return Err(
            CleanupRequired(store_open_failure(issue, root=Some(root))),
          )
      }
    // Delivery still uses the original Journal and its deletion fence. This
    // scope leaves the writer's unpublished files and reservations to its owner.
    None if writer_lender is Some(_) ||
      (combined && existing_only && preserve_abandoned_results) => (None, None)
    None => {
      let acquired = if combined {
        root.acquire_available_lock_with_custody(publication_store_lock_name)
      } else {
        root
        .acquire_lock_with_custody(publication_store_lock_name)
        .map(lock => Some(lock))
      }
      match acquired {
        // The original Journal owns the writer where the advisory port is
        // absent. Share that custody so one Store cannot recover another's
        // still-live staging.
        Ok(None) if journal is CombinedJournal((database, _, _, _)) &&
          operation_original is Some(_) &&
          database.uses_pinned_local_journal() =>
          (None, Some({ custody: PinnedJournalWriter, stores: 1, }))
        Ok(value) => (value, None)
        Err(failure) =>
          return Err(
            CleanupRequired(
              store_open_failure(
                Filesystem(failure.issue()),
                root=Some(root),
                failed_lock=Some(failure),
              ),
            ),
          )
      }
    }
  }
  let format = if combined {
    require_combined_publication_layout(root, root_path)
  } else {
    admit_store_format(root, root_path, true, existing_only~)
  }
  match format {
    Ok(_) => ()
    Err(issue) =>
      return Err(
        CleanupRequired(store_open_failure(issue, root=Some(root), lock~)),
      )
  }
  let journal_name = if combined {
    @run_host.client_local_journal_database_filename()
  } else {
    ".actql-publication.sqlite3"
  }
  let (database, borrowed_journal_root, original_identity, clocks) = match
    journal {
    CombinedJournal((database, journal_root, ownership, clocks)) =>
      (database, Some(journal_root), Some(ownership), clocks)
    StandaloneJournal(library) => {
      let journal_path = root_path + "/" + journal_name
      let selected = if operation_original is Some(original) {
        library.open_original_local_store_database_with_custody(
          original,
          journal_path,
          max_record_bytes,
          existing=existing_only,
        )
      } else if existing_only {
        library.open_existing_database_with_custody(
          journal_path, max_record_bytes,
        )
      } else {
        library.open_database_with_custody(journal_path, max_record_bytes)
      }
      match selected {
        Ok(value) =>
          (
            value,
            None,
            None,
            @run_host.ClientPublicationClockConfirmation::new(),
          )
        Err(failure) =>
          return Err(
            CleanupRequired(
              store_open_failure(
                Database(failure.issue()),
                root=Some(root),
                lock~,
                failed_database=Some(failure),
              ),
            ),
          )
      }
    }
  }
  let journal_root = borrowed_journal_root.unwrap_or(root)
  let owned_database = if borrowed_journal_root is None {
    Some(database)
  } else {
    None
  }
  let journal_identity : @filesystem.NativeFileOwnership = match
    journal_root.inspect_generation(journal_name) {
    Ok(Some(value)) => { device: value.device, inode: value.inode, }
    other => {
      let issue = match other {
        Err(issue) => Filesystem(issue)
        _ => StateCollision
      }
      return Err(
        CleanupRequired(
          store_open_failure(
            issue,
            root=Some(root),
            lock~,
            database=owned_database,
          ),
        ),
      )
    }
  }
  if original_identity is Some(expected) && journal_identity != expected {
    return Err(
      CleanupRequired(
        store_open_failure(
          StateCollision,
          root=Some(root),
          lock~,
          database=owned_database,
        ),
      ),
    )
  }
  if combined &&
    operation_original is Some(original) &&
    !database.matches_original_store_operation(original) {
    match database.bind_original_store_operation(original) {
      Ok(_) => ()
      Err(issue) =>
        return Err(
          CleanupRequired(
            store_open_failure(Database(issue), root=Some(root), lock~),
          ),
        )
    }
  }
  Ok({
    root,
    lock,
    writer_entrance: entrance,
    writer_loan,
    database,
    operation_original,
    operation_body_active: false,
    borrowed_publication_read: false,
    capture_wire_rows: None,
    operation_return_pending: false,
    operation_return_primary: None,
    pending_result_delivery: None,
    saved_result_material: None,
    saved_result_lookup: None,
    pending_payload_verification: None,
    payload_admission_failure: None,
    authority_cid,
    journal_identity,
    borrowed_journal_root,
    canonical_publication: combined,
    publication_stamp: new_publication_stamp(),
    capacity_bytes,
    max_objects,
    max_record_bytes: max_record_bytes.to_int(),
    active_writers: Map([]),
    pending_writers: Map([]),
    pending_allocations: Map([]),
    verified_result_staging: Map([]),
    preserve_abandoned_results,
    deferred_publication_close: false,
    active_readers: Map([]),
    clocks,
    closed: false,
    retiring: false,
    allocation_observer: None,
    allocation_failure: Ref(None),
  })
}

///|
fn record_key(request : @payload.PublicationPayloadRequest) -> String {
  @payload.publication_payload_material_identity(request)
}

///|
fn admit_observed_payload_record(
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[
  @payload.DurablePublicationPayloadRecord,
  NativePublicationStoreIssue,
] {
  match
    @payload.admit_observed_publication_payload_record(key, revision, body) {
    Err(@payload.StateCollision) => Err(StateCollision)
    observed => protocol(observed)
  }
}

///|
fn load_record(
  store_read : @sqlite.NativeStoreRead,
  key : String,
) -> Result[@payload.PublicationPayloadRecord, NativePublicationStoreIssue] {
  let value = match
    store_read.read(@payload.PUBLICATION_PAYLOAD_NAMESPACE, key) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  admit_observed_payload_record(key, value.revision, value.body).bind(durable => {
    protocol(@payload.restore_durable_publication_payload_record(durable))
  })
}

///|
fn persist_transition(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  transition : @payload.PublicationPayloadTransition,
) -> Result[@payload.PublicationPayloadRecord, NativePublicationStoreIssue] {
  if @payload.publication_payload_transition_store_authority(transition) !=
    store.authority_cid {
    return Err(StateCollision)
  }
  let record = match
    protocol(@payload.publication_payload_transition_durable_json(transition)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let expected = @payload.publication_payload_transition_expected_revision(
    transition,
  ).to_int64()
  let key = @payload.publication_payload_transition_material_identity(
    transition,
  )
  let bytes = @utf8.encode(record)
  let (revision, acknowledgement) = match
    store_write.compare_exchange("publication_payload", key, expected, bytes) {
    Ok(revision) => (revision, @payload.WriteReturned)
    Err(@sqlite.Collision) =>
      match store_write.read_access().read("publication_payload", key) {
        Ok(value) if value.revision == expected + 1L && value.body == bytes =>
          (value.revision, @payload.ExactWriteSuccessorObserved)
        Ok(_) => return Err(StateCollision)
        Err(issue) => return Err(Database(issue))
      }
    Err(issue) => return Err(Database(issue))
  }
  match
    @payload.acknowledge_publication_payload_transition(
      transition,
      store.authority_cid,
      key,
      revision,
      acknowledgement,
    ) {
    Err(@payload.StateCollision) if revision != expected + 1L =>
      Err(StateCollision)
    result => protocol(result)
  }
}

///|
fn filesystem_generation(
  generation : @payload.PublicationPayloadGeneration,
) -> @filesystem.NativeFileGeneration {
  { device: generation.device, inode: generation.inode, size: generation.size, }
}

///|
fn payload_generation(
  generation : @filesystem.NativeFileGeneration,
) -> @payload.PublicationPayloadGeneration {
  { device: generation.device, inode: generation.inode, size: generation.size, }
}

///|
fn payload_ownership(
  ownership : @filesystem.NativeFileOwnership,
) -> @payload.PublicationPayloadOwnership {
  { device: ownership.device, inode: ownership.inode, }
}

///|
fn allocation_matches(
  generation : @filesystem.NativeFileGeneration,
  ownership : @payload.PublicationPayloadOwnership,
) -> Bool {
  generation.device == ownership.device && generation.inode == ownership.inode
}

///|
fn discovered_generations(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[
  (
    @filesystem.NativeFileGeneration?,
    @filesystem.NativeFileGeneration?,
    OwnedAllocation?,
  ),
  NativePublicationStoreIssue,
] {
  // The allocation area, when the Store proved it created it.
  let allocation = match owned_allocation(store_read, store, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let staging = match
    store.root.inspect_generation(
      @payload.publication_payload_staging_name(request),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let committed = match
    store.root.inspect_generation(
      @payload.publication_payload_object_name(request),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  Ok((staging, committed, allocation))
}

///|
fn reclaimable_generation(
  record : @payload.PublicationPayloadRecord,
  actual : @filesystem.NativeFileGeneration,
  committed_name : Bool,
) -> Result[Bool, NativePublicationStoreIssue] {
  // A record without durable ownership never reached a public name: the
  // file is created under the private allocation name and linked to its
  // public name only after the ownership is durable. A file found at a
  // public name is then foreign and is left alone.
  guard @payload.publication_payload_record_ownership(record) is Some(owner) else {
    return Ok(false)
  }
  if !allocation_matches(actual, owner) {
    // The owned generation is known: another generation at the public
    // staging name is a foreign file (the owned one never got that name, or
    // lost it), and at the committed name it is foreign as long as nothing
    // was committed. Both are left alone.
    return if !committed_name ||
      @payload.publication_payload_record_generation(record) is None {
      Ok(false)
    } else {
      Err(Filesystem(@filesystem.GenerationMismatch))
    }
  }
  if @payload.publication_payload_record_generation(record) is Some(expected) &&
    filesystem_generation(expected) != actual {
    return Err(Filesystem(@filesystem.GenerationMismatch))
  }
  Ok(true)
}

///|
priv enum PayloadReclaimScope {
  InspectPhysicalAllocation
  UnallocatedReservation
  CreationRefusedBeforeAllocation
}

///|
fn reclaim_record_internal(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  record : @payload.PublicationPayloadRecord,
  scope : PayloadReclaimScope,
  pending_owner : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let known_unallocated = !(scope is InspectPhysicalAllocation)
  let request = @payload.publication_payload_record_request(record)
  if @payload.publication_payload_request_store_authority(request) !=
    store.authority_cid {
    return Err(StateCollision)
  }
  let key = record_key(request)
  if store.active_writers.contains(key) {
    return Err(CleanupPending)
  }
  if !pending_owner && store.pending_writers.contains(key) {
    return Err(CleanupPending)
  }
  if store.active_readers.get(key).unwrap_or(0) != 0 {
    return Err(ReaderBusy)
  }
  if store.pending_allocations.get(key) is Some(allocation) {
    if known_unallocated {
      return Err(StateCollision)
    }
    // A failed ownership write does not discard the identity returned by
    // exclusive creation. Make that exact identity durable before recovery
    // proceeds; failure keeps both this owner and its reservation.
    match
      allocation_prepare(store, "identity", fn() {
        record_allocation(
          store_write,
          store,
          key,
          allocation,
          cleanup_owned=true,
        )
      }) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let state = @payload.publication_payload_record_state(record)
  if state == @payload.Reclaimed {
    match
      database(
        store_write.release_capacity(
          "publication_payload",
          key,
          @payload.publication_payload_request_max_bytes(request),
          1L,
        ),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    return Ok(())
  }
  // Exclusive creation was refused before it acquired any child. This
  // reservation can be returned without borrowing the refused filesystem.
  let found = if scope is CreationRefusedBeforeAllocation {
    (None, None, None)
  } else {
    match discovered_generations(store_write.read_access(), store, request) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  let mut reclaim_staging = false
  let mut reclaim_committed = false
  let mut reclaim_allocation = false
  if !known_unallocated {
    if found.0 is Some(value) {
      reclaim_staging = match reclaimable_generation(record, value, false) {
        Ok(result) => result
        Err(issue) => return Err(issue)
      }
    }
    if found.1 is Some(value) {
      reclaim_committed = match reclaimable_generation(record, value, true) {
        Ok(result) => result
        Err(issue) => return Err(issue)
      }
    }
    reclaim_allocation = found.2 is Some(_)
  } else if @payload.publication_payload_record_ownership(record) is Some(_) ||
    @payload.publication_payload_record_generation(record) is Some(_) {
    return Err(StateCollision)
  }
  if state != @payload.Reclaiming {
    let transition = match
      protocol(@payload.prepare_publication_payload_reclaiming(record)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match persist_transition(store_write, store, transition) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if !known_unallocated {
    match allocation_owner_unknown(store_write.read_access(), store, request) {
      Ok(true) => return Err(RecoveryRequired)
      Ok(false) => ()
      Err(issue) => return Err(issue)
    }
  }
  if !known_unallocated {
    if reclaim_allocation && found.2 is Some(allocation) {
      match reclaim_owned_allocation(store, record, allocation) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    if reclaim_staging && found.0 is Some(generation) {
      match
        filesystem(
          store.root.reclaim_generation(
            @payload.publication_payload_staging_name(request),
            generation,
          ),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    if reclaim_committed && found.1 is Some(generation) {
      match
        filesystem(
          store.root.reclaim_generation(
            @payload.publication_payload_object_name(request),
            generation,
          ),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
  }
  // A prior reclaim attempt can unlink the last visible name and then fail
  // while synchronizing the directory. Absence on retry is not durable proof
  // of deletion, so confirm the directory before releasing capacity or
  // persisting Reclaimed even when no generation name remains.
  if !(scope is CreationRefusedBeforeAllocation) {
    match filesystem(store.root.sync_directory()) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  match
    database(
      store_write.release_capacity(
        "publication_payload",
        key,
        @payload.publication_payload_request_max_bytes(request),
        1L,
      ),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let transition = match
    protocol(@payload.prepare_publication_payload_reclaimed(record)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match persist_transition(store_write, store, transition) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  ignore(store.pending_allocations.remove(key))
  Ok(())
}

///|
fn reclaim_record(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  record : @payload.PublicationPayloadRecord,
) -> Result[Unit, NativePublicationStoreIssue] {
  reclaim_record_internal(
    store_write,
    store,
    record,
    InspectPhysicalAllocation,
    false,
  )
}

///|
fn reclaim_unallocated_record(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  record : @payload.PublicationPayloadRecord,
) -> Result[Unit, NativePublicationStoreIssue] {
  reclaim_record_internal(
    store_write,
    store,
    record,
    UnallocatedReservation,
    false,
  )
}

///|
fn cleanup_after_begin_failure(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  record : @payload.PublicationPayloadRecord,
) -> Bool {
  reclaim_unallocated_record(store_write, store, record) is Ok(_)
}

///|
fn retain_pending_writer(
  store : Store,
  record : @payload.PublicationPayloadRecord,
  physical : @filesystem.Writer,
  stopped : Bool,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = record_key(@payload.publication_payload_record_request(record))
  store.retain_pending_writer_for_key(key, {
    physical,
    staged: None,
    stopped,
    reclaimed: false,
  })
}

///|
fn Store::retain_pending_writer_for_key(
  self : Store,
  key : String,
  pending : PendingPayloadCleanup,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.pending_writers.contains(key) {
    return Err(StateCollision)
  }
  ignore(self.active_writers.remove(key))
  self.pending_writers[key] = pending
  Ok(())
}

///|
fn retry_pending_writer(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
  key : String,
  original~ : PendingPayloadCleanup? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard store.pending_writers.get(key) is Some(pending) else {
    return Ok(false)
  }
  if original is Some(expected) && !physical_equal(expected, pending) {
    return Ok(false)
  }
  if !pending.stopped {
    match filesystem(pending.physical.cancel()) {
      Ok(_) => pending.stopped = true
      Err(issue) => return Err(issue)
    }
  }
  ignore(store.pending_writers.remove(key))
  let reclaimed = match pending.staged {
    Some(record) => store.cancel_staged_result_in_scope(store_write, record)
    None =>
      load_record(store_write.read_access(), key).bind(current => {
        reclaim_record_internal(
          store_write,
          store,
          current,
          InspectPhysicalAllocation,
          true,
        ).map(_ => true)
      })
  }
  match reclaimed {
    Ok(confirmed) => {
      pending.reclaimed = confirmed
      Ok(confirmed)
    }
    Err(issue) => {
      store.pending_writers[key] = pending
      Err(issue)
    }
  }
}

///|
/// Acquire the cleanup responsibility retained by one exact payload request.
/// The caller must use this only after an operation reports that cleanup is
/// pending; ordinary admission rejection grants no recovery authority.
pub fn Store::acquire_payload_cleanup(
  self : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[PayloadCleanupOwner, NativePublicationStoreIssue] {
  self.with_write(
    fn(store_write) {
      self.acquire_payload_cleanup_in_scope(store_write.read_access(), request)
    },
    cleanup_work=true,
  )
}

///|
fn Store::acquire_payload_cleanup_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
) -> Result[PayloadCleanupOwner, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if @payload.publication_payload_request_store_authority(request) !=
    self.authority_cid {
    return Err(StateCollision)
  }
  let key = record_key(request)
  let current = match load_record(store_read, key) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @payload.publication_payload_request_identity(
      @payload.publication_payload_record_request(current),
    ) !=
    @payload.publication_payload_request_identity(request) {
    return Err(StateCollision)
  }
  Ok({ store: self, request, complete: false, })
}

///|
pub fn PayloadCleanupOwner::pending(self : PayloadCleanupOwner) -> Bool {
  !self.complete
}

///|
/// Retry only the exact pending writer or durable payload record fixed when
/// this owner was acquired.
pub fn PayloadCleanupOwner::retry(
  self : PayloadCleanupOwner,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.store.with_write(
    fn(store_write) { self.retry_in_scope(store_write) },
    cleanup_work=true,
  )
}

///|
fn PayloadCleanupOwner::retry_in_scope(
  self : PayloadCleanupOwner,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Bool, NativePublicationStoreIssue] {
  if self.complete {
    return Ok(false)
  }
  match require_store_open(self.store) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = record_key(self.request)
  if self.store.pending_writers.contains(key) {
    match retry_pending_writer(store_write, self.store, key) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  } else {
    let current = match load_record(store_write.read_access(), key) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match reclaim_record(store_write, self.store, current) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  self.complete = true
  Ok(true)
}

///|
pub fn Store::begin_payload(
  self : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  self.with_payload_writer(fn(store_write) {
    self.begin_payload_in_scope(store_write, request)
  })
}

///|
/// Retain the original Run and its attempt in the reservation transaction.
pub fn Store::begin_run_payload(
  self : Store,
  request : @payload.PublicationPayloadRequest,
  attempt : @publication.PublicationContract,
  run : @publication.PublicationContract,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  self.with_payload_writer(fn(store_write) {
    self.begin_payload_in_scope(
      store_write,
      request,
      original=Some((attempt, run)),
    )
  })
}

///|
fn Store::with_payload_writer(
  self : Store,
  acquire : (@sqlite.NativeStoreWrite) -> Result[
    PayloadWriter,
    NativePublicationStoreIssue,
  ],
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  self
  .with_write(acquire)
  .map(writer => {
    let key = record_key(
      @payload.publication_payload_record_request(writer.record),
    )
    if self.operation_original is Some(_) {
      ignore(self.pending_writers.remove(key))
    }
    self.active_writers[key] = true
    writer
  })
}

///|
// The first durable row and its reservation are one write. Only a confirmed
// commit permits allocation; an already retained reservation cannot fund it.
fn Store::admit_initial_payload(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  key : String,
  body : Bytes,
  original~ : (
    @publication.PublicationContract,
    @publication.PublicationContract,
  )? = None,
  staging? : NativeStagedResult,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_payload_admission_transaction(() => {
    match load_record(store_write.read_access(), key) {
      Ok(existing) => {
        if @payload.publication_payload_request_identity(
            @payload.publication_payload_record_request(existing),
          ) !=
          @payload.publication_payload_request_identity(request) {
          return Err(StateCollision)
        }
        return if @payload.publication_payload_record_state(existing) ==
          @payload.Sealed {
          Err(ExistingPayload)
        } else {
          Err(RecoveryRequired)
        }
      }
      Err(Database(@sqlite.NotFound)) => ()
      Err(issue) => return Err(issue)
    }
    if staging is Some(staging) {
      let record = staging.record
      match store_write.read_access().read(RESULT_STAGING_NAMESPACE, key) {
        Ok(row) if row.revision == 0L && row.body == record.encode() => ()
        Ok(_) => return Err(StateCollision)
        Err(issue) => return Err(Database(issue))
      }
      match
        self.database.release_capacity_in_transaction(
          "publication_payload",
          record.reservation(),
          staging.reserved_bytes,
          1L,
        ) {
        Ok(true) => ()
        Ok(false) => return Err(RecoveryRequired)
        Err(issue) => return Err(Database(issue))
      }
    }
    match
      store_write.reserve_capacity_in_transaction(
        "publication_payload",
        key,
        @payload.publication_payload_request_max_bytes(request),
        1L,
        self.capacity_bytes,
        self.max_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
    if original is Some((attempt, run)) {
      // The contracts will be reused unchanged at commit. Until then, they
      // still prove the allocated generation's exact Run across a reopen.
      if put_publication_contract(store_write, run) is Err(issue) {
        return Err(issue)
      }
      if put_publication_contract(store_write, attempt) is Err(issue) {
        return Err(issue)
      }
      if self.uses_combined_publication() &&
        mark_cancellable_save_allocated(store_write, run) is Err(issue) {
        return Err(issue)
      }
    }
    match store_write.insert("publication_payload", key, body) {
      Ok(0L) => Ok(())
      Ok(_) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
// Save entry and payload reservation use the same SQLite write protocol.
// Lost replies retain the Store's existing admission cleanup custody.
fn Store::with_payload_admission_transaction(
  self : Store,
  metadata : () -> Result[Unit, NativePublicationStoreIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  let db = self.database
  if db.transaction_fenced() {
    return Err(CleanupPending)
  }
  match db.begin_journal_write() {
    Ok(_) => ()
    Err(failure) => {
      let original = Begin(failure)
      if failure.reply is @sqlite.SqlConfirmed ||
        failure.reply is @sqlite.SqlReplyLost ||
        failure.issue is @sqlite.OperationRoutingBefore(_) ||
        failure.issue is @sqlite.OperationRoutingAfter(_, _) {
        self.payload_admission_failure = Some(original)
      }
      return Err(original.issue())
    }
  }
  if metadata() is Err(primary) {
    return match db.rollback_journal_write() {
      Ok(_) => Err(primary)
      Err(stop) => {
        let original = Body(primary, stop)
        self.payload_admission_failure = Some(original)
        Err(original.issue())
      }
    }
  }
  match db.commit_journal_write() {
    Ok(_) => Ok(())
    Err(failure) => {
      let original = Commit(failure)
      if failure.outcome != @sqlite.CommitNotApplied ||
        failure.primary.issue is @sqlite.OperationRoutingBefore(_) ||
        failure.primary.issue is @sqlite.OperationRoutingAfter(_, _) {
        self.payload_admission_failure = Some(original)
      }
      Err(original.issue())
    }
  }
}

///|
fn Store::begin_payload_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  original~ : (
    @publication.PublicationContract,
    @publication.PublicationContract,
  )? = None,
  staged? : NativeStagedResult,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  if original is Some((attempt, run)) &&
    (
      @publication.publication_contract_identity(attempt) !=
      @payload.publication_payload_request_attempt(request) ||
      @publication.publication_attempt_run_definition(attempt) !=
      Some(@publication.publication_contract_identity(run)) ||
      @publication.run_definition_run_id(run) is Err(_) ||
      @scalar.admit_utf8_length(
        @publication.publication_contract_json(attempt),
        self.max_record_bytes,
      )
      is Err(_) ||
      @scalar.admit_utf8_length(
        @publication.publication_contract_json(run),
        self.max_record_bytes,
      )
      is Err(_)
    ) {
    return Err(StateCollision)
  }
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if @payload.publication_payload_request_store_authority(request) !=
    self.authority_cid {
    return Err(StateCollision)
  }
  let key = record_key(request)
  if self.active_writers.contains(key) {
    return Err(RecoveryRequired)
  }
  if self.pending_writers.contains(key) {
    return Err(CleanupPending)
  }
  let record = @payload.prepare_publication_payload_record(request)
  let initial = match
    protocol(@payload.publication_payload_record_durable_json(record)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    self.admit_initial_payload(
      store_write,
      request,
      key,
      @utf8.encode(initial),
      original~,
      staging?=staged,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let reserved = match
    protocol(@payload.prepare_publication_payload_reserved(record)) {
    Ok(transition) =>
      match persist_transition(store_write, self, transition) {
        Ok(value) => value
        Err(issue) => {
          if !cleanup_after_begin_failure(store_write, self, record) {
            return Err(CleanupPending)
          }
          return Err(issue)
        }
      }
    Err(issue) => return Err(issue)
  }
  let writing = match
    protocol(@payload.prepare_publication_payload_writing(reserved)) {
    Ok(transition) =>
      match persist_transition(store_write, self, transition) {
        Ok(value) => value
        Err(issue) => {
          if !cleanup_after_begin_failure(store_write, self, record) {
            return Err(CleanupPending)
          }
          return Err(issue)
        }
      }
    Err(issue) => return Err(issue)
  }
  if staged is Some(stage) {
    return self.finish_payload_allocation(
      store_write,
      request,
      writing,
      stage.writer,
    )
  }
  // Record the allocation intent before creation; the name alone never
  // authorizes deleting an entry found there.
  let ordinal = match
    next_allocation_ordinal(store_write.read_access(), request) {
    Ok(value) => value
    Err(issue) => {
      if !cleanup_after_begin_failure(store_write, self, writing) {
        return Err(CleanupPending)
      }
      return Err(issue)
    }
  }
  let name = allocation_name(request, ordinal)
  match record_allocation(store_write, self, key, { name, identity: None, }) {
    Ok(_) => ()
    Err(issue) => {
      if !cleanup_after_begin_failure(store_write, self, writing) {
        return Err(CleanupPending)
      }
      return Err(issue)
    }
  }
  observe(self, "allocation-recorded")
  // The allocation area is created exclusively; a name already taken is a
  // conflict and nothing there is touched. Its identity is recorded before
  // anything is created inside it, so a file found there later is this
  // allocation's by that identity, never by the name.
  let acquired = Ref(false)
  let identity = match
    self.root.create_directory(name, on_incomplete=identity => {
      acquired.val = true
      if identity is Some(_) {
        self.pending_allocations[key] = { name, identity, }
      }
    }) {
    Ok(value) => value
    Err(issue) => {
      if acquired.val {
        if reclaim_record(store_write, self, writing) is Err(_) {
          return Err(CleanupPending)
        }
        return Err(Filesystem(issue))
      }
      if reclaim_record_internal(
          store_write,
          self,
          writing,
          CreationRefusedBeforeAllocation,
          false,
        )
        is Err(_) {
        return Err(CleanupPending)
      }
      return Err(Filesystem(issue))
    }
  }
  let allocation = { name, identity: Some(identity), }
  self.pending_allocations[key] = allocation
  observe(self, "allocation-created")
  match
    allocation_prepare(self, "identity", fn() {
      record_allocation(store_write, self, key, allocation)
    }) {
    Ok(_) => ignore(self.pending_allocations.remove(key))
    Err(issue) => {
      if reclaim_record(store_write, self, writing) is Err(_) {
        return Err(CleanupPending)
      }
      return Err(issue)
    }
  }
  let area = match
    allocation_prepare(self, "open", fn() {
      filesystem(self.root.open_child(name))
    }) {
    Ok(value) => value
    Err(issue) => {
      if reclaim_record(store_write, self, writing) is Err(_) {
        return Err(CleanupPending)
      }
      return Err(issue)
    }
  }
  let physical = match
    allocation_prepare(self, "writer", fn() {
      filesystem(
        area.create_writer(
          ALLOCATION_FILE,
          @payload.publication_payload_request_max_bytes(request),
        ),
      )
    }) {
    Ok(value) => value
    Err(issue) => {
      if reclaim_record(store_write, self, writing) is Err(_) {
        return Err(CleanupPending)
      }
      return Err(issue)
    }
  }
  observe(self, "allocated")
  self.finish_payload_allocation(store_write, request, writing, physical)
}

///|
fn Store::finish_payload_allocation(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  writing : @payload.PublicationPayloadRecord,
  physical : @filesystem.Writer,
) -> Result[PayloadWriter, NativePublicationStoreIssue] {
  let key = record_key(request)
  let owned = match
    protocol(
      @payload.prepare_publication_payload_owned(
        writing,
        payload_ownership(physical.ownership()),
      ),
    ) {
    Ok(transition) =>
      match persist_transition(store_write, self, transition) {
        Ok(value) => value
        Err(issue) => {
          let stopped = physical.cancel() is Ok(_)
          let current = load_record(store_write.read_access(), key).unwrap_or(
            writing,
          )
          if stopped && reclaim_record(store_write, self, current) is Ok(_) {
            return Err(issue)
          }
          match retain_pending_writer(self, current, physical, stopped) {
            Ok(_) => return Err(CleanupPending)
            Err(_) => return Err(CleanupPending)
          }
        }
      }
    Err(issue) => {
      let stopped = physical.cancel() is Ok(_)
      if stopped && reclaim_record(store_write, self, writing) is Ok(_) {
        return Err(issue)
      }
      match retain_pending_writer(self, writing, physical, stopped) {
        Ok(_) => return Err(CleanupPending)
        Err(_) => return Err(CleanupPending)
      }
    }
  }
  observe(self, "owned")
  // Only now does the file get its public staging name, exclusively: a
  // foreign file there is a conflict, is never replaced, and this owned
  // allocation is reclaimed by its record.
  match
    physical.adopt_name(
      self.root,
      @payload.publication_payload_staging_name(request),
    ) {
    // The staging file moved out. The recorded allocation directory is still
    // part of the sealed payload's physical custody until reclamation.
    Ok(_) => ()
    Err(issue) => {
      let stopped = physical.cancel() is Ok(_)
      let current = load_record(store_write.read_access(), key).unwrap_or(owned)
      if stopped && reclaim_record(store_write, self, current) is Ok(_) {
        return Err(Filesystem(issue))
      }
      match retain_pending_writer(self, current, physical, stopped) {
        Ok(_) => return Err(CleanupPending)
        Err(_) => return Err(CleanupPending)
      }
    }
  }
  if self.operation_original is Some(_) {
    // Keep the exact writer until its fallible original Read return. Only
    // with_payload_writer can hand it to the caller after that acknowledgement.
    self.pending_writers[key] = {
      physical,
      staged: None,
      stopped: false,
      reclaimed: false,
    }
  }
  Ok({
    store: self,
    record: owned,
    physical,
    hash: @sha.hasher(),
    sealed_original: None,
    closed: false,
  })
}

///|
pub fn PayloadWriter::append(
  self : PayloadWriter,
  chunk : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.store.with_write(fn(_) { self.append_file(chunk) })
}

///|
/// Write bounded chunks to the staging file already admitted by begin_payload.
/// The replay uses its caller's execution scope. Only begin, seal and cleanup
/// need the Store's row access.
pub fn[E] PayloadWriter::append_stream(
  self : PayloadWriter,
  next : () -> Result[Bytes?, E],
  finish : () -> Result[Bytes, E],
) -> Result[Result[Unit, E], NativePublicationStoreIssue] {
  match self.require_original_payload_append() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let next_fragment = () => {
    next().map(chunk => chunk.map(bytes => @payload.EncodedPayloadBytes(bytes)))
  }
  let finish_fragment = () => {
    finish().map(bytes => @payload.EncodedPayloadBytes(bytes))
  }
  try {
    while true {
      match @payload.write_payload_step(self, next_fragment, finish_fragment) {
        Ok(PayloadWriteMore) => ()
        Ok(PayloadWriteComplete) => return Ok(Ok(()))
        Err(issue) => return Ok(Err(issue))
      }
    }
    Ok(Ok(()))
  } catch {
    NativePayloadAppendRefused(issue) => Err(issue)
    _ => Err(StateCollision)
  }
}

///|
/// Lend bounded physical append to an existing source stream. The source
/// must settle before seal. No Journal scope is entered for each fragment.
pub fn[T] PayloadWriter::with_original_payload_append(
  self : PayloadWriter,
  stream : ((Bytes) -> Result[Unit, NativePublicationStoreIssue]) -> Result[
    T,
    NativePublicationStoreIssue,
  ],
) -> Result[T, NativePublicationStoreIssue] {
  self
  .require_original_payload_append()
  .bind(_ => stream(chunk => self.append_file(chunk)))
}

///|
fn PayloadWriter::require_original_payload_append(
  self : PayloadWriter,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = record_key(@payload.publication_payload_record_request(self.record))
  guard !self.closed && self.store.active_writers.contains(key) else {
    return Err(Closed)
  }
  if self.store.require_operation_ready(false, false) is Err(issue) {
    return Err(issue)
  }
  if self.store.retained_data_current() is Err(issue) {
    return Err(issue)
  }
  Ok(())
}

///|
priv suberror NativePayloadAppendFailure {
  NativePayloadAppendRefused(NativePublicationStoreIssue)
}

///|
impl @payload.PayloadWriter for PayloadWriter with fn append_payload(
  self,
  fragment,
) {
  guard fragment is @payload.EncodedPayloadBytes(chunk) else {
    raise NativePayloadAppendRefused(StateCollision)
  }
  match self.append_file(chunk) {
    Ok(_) => ()
    Err(issue) => raise NativePayloadAppendRefused(issue)
  }
}

///|
fn PayloadWriter::append_file(
  self : PayloadWriter,
  chunk : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  match filesystem(self.physical.append(chunk)) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  @sha.update(self.hash, chunk) catch {
    _ => return Err(StateCollision)
  }
  Ok(())
}

///|
fn payload_info(
  record : @payload.PublicationPayloadRecord,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  let request = @payload.publication_payload_record_request(record)
  let generation = match
    @payload.publication_payload_record_generation(record) {
    Some(value) => filesystem_generation(value)
    None => return Err(StateCollision)
  }
  Ok({
    material_generation_cid: @payload.publication_payload_material_identity(
      request,
    ),
    publication_attempt_cid: @payload.publication_payload_request_attempt(
      request,
    ),
    result_definition_cid: @payload.publication_payload_request_result_definition(
      request,
    ),
    logical_relation_cid: @payload.publication_payload_request_logical_relation(
      request,
    ),
    result_schema_cid: @payload.publication_payload_request_schema(request),
    ordering_evidence_cid: @payload.publication_payload_request_ordering_evidence(
      request,
    ),
    durable_codec_cid: @payload.publication_payload_request_codec(request),
    row_count: @payload.publication_payload_request_row_count(request),
    physical_digest: @payload.publication_payload_record_digest(record),
    object_name: @payload.publication_payload_object_name(request),
    generation,
  })
}

///|
pub fn PayloadWriter::seal(
  self : PayloadWriter,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  self.store.with_write(fn(store_write) { self.seal_in_scope(store_write) })
}

///|
fn PayloadWriter::seal_in_scope(
  self : PayloadWriter,
  store_write : @sqlite.NativeStoreWrite,
  physical_digest? : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.sealed_original is None {
    let request = @payload.publication_payload_record_request(self.record)
    let physical = match
      filesystem(
        self.physical.seal(@payload.publication_payload_object_name(request)),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let digest = match physical_digest {
      Some(digest) => digest
      None => {
        let hex = @sha.finish_hex(self.hash) catch {
          _ => return Err(StateCollision)
        }
        "sha256:" + hex
      }
    }
    guard @payload.PayloadDigest::admit(digest) is Some(digest) else {
      return Err(StateCollision)
    }
    self.sealed_original = Some((payload_generation(physical), digest))
  }
  let (generation, digest) = self.sealed_original.unwrap()
  let transition = match
    protocol(
      @payload.prepare_publication_payload_sealed(
        self.record,
        generation,
        digest.wire(),
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let record = match persist_transition(store_write, self.store, transition) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = record_key(@payload.publication_payload_record_request(record))
  ignore(self.store.active_writers.remove(key))
  self.closed = true
  payload_info(record)
}

///|
pub fn PayloadWriter::cancel(
  self : PayloadWriter,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.store.with_write(
    fn(store_write) { self.cancel_in_scope(store_write) },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn PayloadWriter::cancel_in_scope(
  self : PayloadWriter,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(())
  }
  let stop = filesystem(self.physical.cancel())
  if self.store.payload_admission_failure is Some(_) {
    // The exact writer may stop; its durable metadata and reservation must
    // survive for reconciliation by a new admitted Store.
    match
      retain_pending_writer(
        self.store,
        self.record,
        self.physical,
        stop is Ok(_),
      ) {
      Ok(_) => self.closed = true
      Err(issue) => return Err(issue)
    }
    return match stop {
      Ok(_) => Err(CleanupPending)
      Err(issue) => Err(issue)
    }
  }
  match stop {
    Ok(_) => ()
    Err(issue) => {
      match
        retain_pending_writer(self.store, self.record, self.physical, false) {
        Ok(_) => self.closed = true
        Err(_) => ()
      }
      return Err(issue)
    }
  }
  let key = record_key(@payload.publication_payload_record_request(self.record))
  ignore(self.store.active_writers.remove(key))
  match reclaim_record(store_write, self.store, self.record) {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => {
      match
        retain_pending_writer(self.store, self.record, self.physical, true) {
        Ok(_) => self.closed = true
        Err(_) => self.store.active_writers[key] = true
      }
      Err(issue)
    }
  }
}

///|
pub fn Store::inspect_payload(
  self : Store,
  material_generation_cid : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.inspect_payload_in_scope(store_read, material_generation_cid)
  })
}

///|
fn Store::inspect_payload_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  material_generation_cid : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let record = match load_record(store_read, material_generation_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.verify_sealed_payload(store_read, record)
}

///|
fn Store::verify_sealed_payload(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  record : @payload.PublicationPayloadRecord,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  if @payload.publication_payload_record_state(record) != @payload.Sealed {
    return Err(RecoveryRequired)
  }
  let request = @payload.publication_payload_record_request(record)
  match recorded_allocation(store_read, request) {
    Ok(Some({ name, identity: Some(original), })) =>
      match self.root.inspect_directory(name) {
        Ok(Some(actual)) if actual == original => ()
        Ok(_) => return Err(Filesystem(@filesystem.GenerationMismatch))
        Err(issue) => return Err(Filesystem(issue))
      }
    Ok(_) => return Err(RecoveryRequired)
    Err(issue) => return Err(issue)
  }
  let info = match payload_info(record) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.root.inspect_generation(info.object_name) {
    Ok(Some(actual)) if actual == info.generation => Ok(info)
    Ok(_) => Err(Filesystem(@filesystem.GenerationMismatch))
    Err(issue) => Err(Filesystem(issue))
  }
}

///|
/// Reconcile one exact payload request without creating a second writer.
/// Absence is distinct from an unresolved or conflicting durable occurrence.
pub fn Store::reconcile_payload(
  self : Store,
  request : @payload.PublicationPayloadRequest,
) -> Result[NativePublicationPayloadInfo?, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.reconcile_payload_in_scope(store_read, request)
  })
}

///|
fn Store::reconcile_payload_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  request : @payload.PublicationPayloadRequest,
) -> Result[NativePublicationPayloadInfo?, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if @payload.publication_payload_request_store_authority(request) !=
    self.authority_cid {
    return Err(StateCollision)
  }
  let key = record_key(request)
  let record = match load_record(store_read, key) {
    Ok(value) => value
    Err(Database(@sqlite.NotFound)) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  if @payload.publication_payload_request_identity(
      @payload.publication_payload_record_request(record),
    ) !=
    @payload.publication_payload_request_identity(request) {
    return Err(StateCollision)
  }
  self.verify_sealed_payload(store_read, record).map(info => Some(info))
}

///|
/// Confirm the physical output seal on the existing Publisher Write. A Site
/// report carries the digest it claims, while this Store verifies the exact
/// retained generation and its bytes before the Coordinator can acknowledge.
pub fn Store::confirm_remote_output_payload_in_original_write(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  digest : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  self.with_borrowed_journal_write(write, rows => {
    self
    .reconcile_payload_in_scope(rows.read_access(), request)
    .bind(seal => {
      if seal is Some(original) && original.physical_digest == digest {
        Ok(original)
      } else {
        Err(StateCollision)
      }
    })
  })
}

///|
pub fn Store::supports_capture_wire_replay(self : Store) -> Bool {
  !self.closed && !self.retiring
}

///|
/// The bounded wire writer is already inside the original publication fence
/// and borrows its same Store rows. It must not enter a new cancellation Read.
pub fn Store::capture_wire_replay_in_write(self : Store) -> Bool {
  self.capture_wire_rows is Some(_)
}

///|
/// When an original seal is supplied, compare the Store record in the same
/// read scope that acquires the physical generation.
pub fn Store::open_payload_reader(
  self : Store,
  material_generation_cid : String,
  expected_seal? : NativePublicationPayloadInfo,
) -> Result[PayloadReader, NativePublicationStoreIssue] {
  if self.capture_wire_rows is Some(read) {
    guard expected_seal is Some(_) else { return Err(InvalidConfiguration) }
    return self.open_payload_reader_in_scope(
      read,
      material_generation_cid,
      expected_seal?,
    )
  }
  self.with_read(fn(store_read) {
    self.open_payload_reader_in_scope(
      store_read,
      material_generation_cid,
      expected_seal?,
    )
  })
}

///|
fn Store::open_payload_reader_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  material_generation_cid : String,
  expected_seal? : NativePublicationPayloadInfo,
) -> Result[PayloadReader, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let info = match
    self.inspect_payload_in_scope(store_read, material_generation_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if expected_seal is Some(original) && !payload_seal_matches(info, original) {
    return Err(StateCollision)
  }
  self.open_inspected_payload_reader(info)
}

///|
fn payload_seal_matches(
  actual : NativePublicationPayloadInfo,
  original : NativePublicationPayloadInfo,
) -> Bool {
  actual.material_generation_cid == original.material_generation_cid &&
  actual.publication_attempt_cid == original.publication_attempt_cid &&
  actual.result_definition_cid == original.result_definition_cid &&
  actual.logical_relation_cid == original.logical_relation_cid &&
  actual.result_schema_cid == original.result_schema_cid &&
  actual.ordering_evidence_cid == original.ordering_evidence_cid &&
  actual.durable_codec_cid == original.durable_codec_cid &&
  actual.row_count == original.row_count &&
  actual.physical_digest == original.physical_digest &&
  actual.object_name == original.object_name &&
  actual.generation == original.generation
}

///|
fn Store::open_inspected_payload_reader(
  self : Store,
  info : NativePublicationPayloadInfo,
) -> Result[PayloadReader, NativePublicationStoreIssue] {
  guard @payload.PayloadByteCount::admit(info.generation.size) is Some(size) &&
    @payload.PayloadDigest::admit(info.physical_digest) is Some(digest) else {
    return Err(StateCollision)
  }
  let physical = match
    filesystem(self.root.open_reader(info.object_name, info.generation)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let material_generation_cid = info.material_generation_cid
  self.active_readers[material_generation_cid] = self.active_readers
    .get(material_generation_cid)
    .unwrap_or(0) +
    1
  Ok({
    store: self,
    material_generation_cid,
    physical,
    hash: @sha.hasher(),
    proof: @payload.PayloadReadCursor::new(size),
    expected_digest: digest,
    closed: false,
  })
}

///|
pub fn PayloadReader::next(
  self : PayloadReader,
  max_bytes : Int32,
) -> Result[@filesystem.NativeFileChunk, NativePublicationStoreIssue] {
  if self.store.capture_wire_rows is Some(_) {
    return self.next_in_scope(max_bytes)
  }
  self.store.with_read(fn(_) { self.next_in_scope(max_bytes) })
}

///|
fn PayloadReader::next_in_scope(
  self : PayloadReader,
  max_bytes : Int32,
) -> Result[@filesystem.NativeFileChunk, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  let result = self.proof.verify_next(self, max_bytes) catch {
    PayloadReadPhysicalFailure(issue) => return Err(issue)
    _ => return Err(StateCollision)
  }
  match result {
    Ok(chunk) => Ok({ bytes: chunk.bytes, eof: chunk.eof, })
    Err(InvalidPayloadChunk) => Err(Filesystem(@filesystem.GenerationMismatch))
    Err(PayloadDigestMismatch) => Err(DigestMismatch)
  }
}

///|
priv suberror NativePayloadReadFailure {
  PayloadReadPhysicalFailure(NativePublicationStoreIssue)
}

///|
impl @payload.PayloadReader for PayloadReader with fn read_payload(
  self,
  _offset,
  window,
) {
  match filesystem(self.physical.next(window)) {
    Ok(chunk) => { bytes: chunk.bytes, eof: chunk.eof, }
    Err(issue) => raise PayloadReadPhysicalFailure(issue)
  }
}

///|
impl @payload.PayloadReader for PayloadReader with fn hash_payload(self, bytes) {
  @sha.update(self.hash, bytes)
}

///|
impl @payload.PayloadReader for PayloadReader with fn payload_digest(self) {
  let wire = "sha256:" + @sha.finish_hex(self.hash)
  guard @payload.PayloadDigest::admit(wire) is Some(digest) else {
    raise PayloadReadPhysicalFailure(StateCollision)
  }
  digest
}

///|
fn PayloadReader::release_pin(self : PayloadReader) -> Unit {
  let count = self.store.active_readers
    .get(self.material_generation_cid)
    .unwrap_or(0)
  if count <= 1 {
    ignore(self.store.active_readers.remove(self.material_generation_cid))
  } else {
    self.store.active_readers[self.material_generation_cid] = count - 1
  }
  self.closed = true
}

///|
pub fn PayloadReader::finish(
  self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.store.capture_wire_rows is Some(_) {
    return self.finish_in_scope()
  }
  self.store.with_read(fn(_) { self.finish_in_scope() })
}

///|
fn PayloadReader::finish_in_scope(
  self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  match filesystem(self.physical.finish()) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let actual = @payload.PayloadReader::payload_digest(self) catch {
    _ => return Err(StateCollision)
  }
  self.release_pin()
  @payload.verify_payload_digest(actual, self.expected_digest).map_err(_ => {
    DigestMismatch
  })
}

///|
pub fn PayloadReader::close(
  self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.store.capture_wire_rows is Some(_) {
    return self.close_in_scope()
  }
  self.store.with_write(
    fn(_) { self.close_in_scope() },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn PayloadReader::close_in_scope(
  self : PayloadReader,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(())
  }
  match filesystem(self.physical.close()) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.release_pin()
  Ok(())
}

///|
fn[T] delivery(
  result : Result[T, @publication.DeliverySerializationIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(Delivery(issue))
  }
}

///|
fn[T] sink_progress(
  result : Result[T, @publication.DeliverySinkProgressIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(SinkProgress(issue))
  }
}

///|
fn[T] delivery_issuance(
  result : Result[T, @publication.DeliveryIssuanceIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(DeliveryIssuance(issue))
  }
}

///|
fn put_publication_contract(
  store_write : @sqlite.NativeStoreWrite,
  contract : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  let identity = @publication.publication_contract_identity(contract)
  let body = @utf8.encode(@publication.publication_contract_json(contract))
  retain_exact_publication_body(
    store_write, "publication_contract", identity, body,
  )
}

///|
fn retain_replayed_captured_run(
  write : @sqlite.NativeStoreWrite,
  contract : @publication.PublicationContract,
  max_body_bytes~ : Int64? = None,
  replay_store~ : Store? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard @publication.publication_contract_name(contract) == "captured_run" &&
    @publication.publication_contract_wire_usage(contract)
    is Some((bytes, _, _)) else {
    return Ok(false)
  }
  guard @publication.start_publication_contract_wire_replay(contract)
    is Some(replay) else {
    return Ok(false)
  }
  defer replay.cancel()
  guard replay_store is Some(store) &&
    store.capture_wire_rows is None &&
    write.read_access().belongs_to(store.database) else {
    return Err(InvalidConfiguration)
  }
  let maximum = max_body_bytes.unwrap_or(store.max_record_bytes.to_int64())
  if bytes < 0 || bytes.to_int64() > maximum {
    return Err(Database(@sqlite.BodyTooLarge))
  }
  store.capture_wire_rows = Some(write.read_access())
  defer {
    store.capture_wire_rows = None
  }
  // This wire contains the descriptors. The Result rows stay in the
  // separately sealed files, and the existing indexed SQLite write is kept.
  let body = StringBuilder()
  let mut available = bytes
  while true {
    match replay.next() {
      Ok(Some(part)) =>
        match @scalar.admit_utf8_length(part, available) {
          Ok(size) => {
            available -= size
            body.write_string(part)
          }
          Err(_) => return Err(StateCollision)
        }
      Ok(None) => break
      Err(_) => return Err(StateCollision)
    }
  }
  if available != 0 {
    return Err(StateCollision)
  }
  let namespace_name = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let key = @publication.publication_contract_identity(contract)
  let wire = @utf8.encode(body.to_string())
  match store.insert_publication_body_extent(write, namespace_name, key, wire) {
    Ok(true) => Ok(true)
    Ok(false) =>
      verify_publication_body_extent(write, namespace_name, key, wire).map(_ => {
        true
      })
    Err(issue) => Err(issue)
  }
}

///|
/// Both the replay and the plan have admitted the wire against the Store.
/// Borrow only its exact extent on the shared Journal.
fn Store::insert_publication_body_extent(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  namespace_name : String,
  key : String,
  body : Bytes,
  lease_current~ : (() -> Bool)? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  if body.length() > self.max_record_bytes {
    return Err(Database(@sqlite.BodyTooLarge))
  }
  if namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE &&
    lease_current is Some(current) &&
    !current() {
    return Err(RecoveryRequired)
  }
  match
    write.insert_with_body_extent(
      namespace_name,
      key,
      body,
      body.length().to_int64(),
    ) {
    Ok(_) => Ok(true)
    Err(@sqlite.Collision) => Ok(false)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn verify_publication_body_extent(
  write : @sqlite.NativeStoreWrite,
  namespace_name : String,
  key : String,
  expected : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  match
    write
    .read_access()
    .read_exact_body_extent(namespace_name, key, {
      revision: 0L,
      body_bytes: expected.length().to_int64(),
    }) {
    Ok(row) if row.body == expected => Ok(())
    Ok(_) | Err(@sqlite.Collision) | Err(@sqlite.NotFound) =>
      Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn retain_exact_publication_body(
  store_write : @sqlite.NativeStoreWrite,
  table : String,
  key : String,
  body : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  match store_write.insert(table, key, body) {
    Ok(_) => return Ok(())
    Err(@sqlite.Collision) => ()
    Err(issue) => return Err(Database(issue))
  }
  match store_write.read_access().read(table, key) {
    Ok(existing) if existing.body == body => Ok(())
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(Database(issue))
  }
}

///|
pub fn Store::select_committed_publication_store(
  self : Store,
  installation : @run_host.ClientLocalJournalInstallationOriginal,
  installation_root : (UInt64, UInt64),
  namespace_id : String,
) -> Result[
  @run_host.ClientLocalPublicationStoreOriginal,
  NativePublicationStoreIssue,
] {
  guard self.borrowed_journal_root is Some(_) else {
    return Err(InvalidConfiguration)
  }
  self.root
  .private_ownership()
  .map_err(issue => Filesystem(issue))
  .bind(root => {
    @run_host.select_client_local_publication_store(
      installation,
      namespace_id,
      self.authority_cid,
      self.authority_cid,
      {
        installation_root,
        managed_root: (root.device, root.inode),
        database: (self.journal_identity.device, self.journal_identity.inode),
      },
    ).map_err(_ => StateCollision)
  })
}

///|
fn Store::apply_committed_publication_rows(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  plan : @publication.CommittedPublicationPlan,
  lease_current~ : (() -> Bool)? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  match self.database.transaction_state() {
    Ok(@sqlite.ActiveSqliteTransaction) => ()
    Ok(@sqlite.NoActiveSqliteTransaction) => return Err(InvalidConfiguration)
    Err(issue) => return Err(Database(issue))
  }
  let existing = (namespace_name, key, expected) => {
    verify_publication_body_extent(write, namespace_name, key, expected)
  }
  match
    plan.apply(
      _ => StateCollision,
      PublicationCommitConflict,
      (namespace_name, key, body) => {
        self.insert_publication_body_extent(
          write,
          namespace_name,
          key,
          body,
          lease_current~,
        )
      },
      existing,
      retain_contract=contract => {
        retain_replayed_captured_run(
          write,
          contract,
          max_body_bytes=Some(self.max_record_bytes.to_int64()),
          replay_store=Some(self),
        )
      },
    ) {
    Ok(_) => Ok(true)
    Err(PublicationCommitConflict) => {
      let (key, body) = plan.head_row()
      match
        existing(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key, body) {
        Ok(_) => Ok(false)
        Err(StateCollision) => Err(PublicationCommitConflict)
        Err(issue) => Err(issue)
      }
    }
    Err(issue) => Err(issue)
  }
}

///|
fn Store::stage_checked_publication(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  preparation : @publication.PublicationCommitPreparation,
  context : @run_host.CommittedReadContext,
  schemas : Array[String],
  limits : @publication.CommittedPublicationLimits,
  lease_current : (() -> Bool)?,
  retain_confirmation : ((@publication.CommittedPublicationConfirmation) -> Unit)?,
) -> Result[Bool, NativePublicationStoreIssue] {
  let view = match preparation.finish_view() {
    Ok(value) => value
    Err(issue) => return Err(PublicationCommit(issue))
  }
  let outcome = preparation
    .prepare_store_commit_rows(
      view,
      schemas,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .map_err(issue => PublicationCommit(issue))
    .bind(rows => {
      context.prepare_publication(rows, limits).map_err(_ => StateCollision)
    })
    .bind(plan => {
      self
      .require_original_publication_database_file()
      .bind(_ => {
        self
        .apply_committed_publication_rows(write, plan, lease_current~)
        .bind(inserted => {
          if inserted && retain_confirmation is Some(retain) {
            plan
            .confirmation()
            .map_err(_ => StateCollision)
            .map(expected => {
              retain(expected)
              true
            })
          } else {
            Ok(inserted)
          }
        })
      })
    })
  match preparation.release_view(view) {
    Ok(_) => outcome
    Err(issue) =>
      Err(
        OperationCleanup(
          match outcome {
            Ok(_) => None
            Err(issue) => Some(issue)
          },
          PublicationCommit(issue),
        ),
      )
  }
}

///|
fn load_publication_contract(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  name : String,
  identity : String,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  let wire = match
    store.read_publication_wire_point(
      store_read,
      @run_host.ReadPublicationContract(
        identity,
        store.max_record_bytes.to_int64(),
        None,
      ),
    ) {
    Ok(wire) => wire
    Err(issue) => return Err(issue)
  }
  match
    @publication.admit_stored_publication_contract(
      name,
      identity,
      wire,
      store.max_record_bytes,
      store.max_record_bytes,
      64,
    ) {
    Ok(Some(value)) => Ok(value)
    _ => Err(StateCollision)
  }
}

///|
fn read_publication_bounded_row(
  store_read : @sqlite.NativeStoreRead,
  namespace_name : String,
  key : String,
  maximum : Int64,
) -> Result[@sqlite.NativeJournalValue, @sqlite.NativeSqliteIssue] {
  if maximum <= @run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64() {
    return store_read.read_with_body_limit(namespace_name, key, maximum)
  }
  // Publication keeps the original Store's wire limit in the shared Journal.
  store_read
  .observe_body_extent(namespace_name, key)
  .bind(original => {
    if original.body_bytes > maximum {
      Err(@sqlite.BodyTooLarge)
    } else {
      store_read.read_exact_body_extent(namespace_name, key, original)
    }
  })
}

///|
fn Store::read_publication_point(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  target : @run_host.ClientJournalPhysicalBodyTarget,
) -> Result[@run_host.ClientJournalPhysicalRow?, NativePublicationStoreIssue] {
  let key = target.key
  match
    read_publication_bounded_row(
      store_read,
      key.namespace_name,
      key.key,
      Int64::min(target.max_body_bytes, self.max_record_bytes.to_int64()),
    ) {
    Ok(row) =>
      Ok(Some({ key: key.key, revision: row.revision, body: row.body, }))
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::read_publication_wire_point(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  plan : @run_host.ClientPublicationReadPlan,
) -> Result[String, NativePublicationStoreIssue] {
  @run_host.read_client_publication_store_wire(
    target => self.read_publication_point(store_read, target),
    plan,
    StateCollision,
  ).bind(wire => {
    match wire {
      Some(wire) => Ok(wire)
      None => Err(Database(@sqlite.NotFound))
    }
  })
}

///|
/// Load and re-admit one exact publication contract from durable storage.
/// Callers must separately establish authority for the requested identity.
pub fn Store::read_publication_contract(
  self : Store,
  name : String,
  identity : String,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.read_publication_contract_in_scope(store_read, name, identity)
  })
}

///|
fn Store::read_publication_contract_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  name : String,
  identity : String,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  load_publication_contract(store_read, self, name, identity)
}

///|
/// Load and revalidate the canonical schema retained for a committed Result.
pub fn Store::read_result_schema(
  self : Store,
  result_schema_cid : String,
) -> Result[String, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.read_result_schema_in_scope(store_read, result_schema_cid)
  })
}

///|
fn Store::read_result_schema_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  result_schema_cid : String,
) -> Result[String, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let wire = match
    self.read_publication_wire_point(
      store_read,
      @run_host.ReadPublicationSchema(
        result_schema_cid,
        self.max_record_bytes.to_int64(),
        None,
      ),
    ) {
    Ok(wire) => wire
    Err(issue) => return Err(issue)
  }
  match
    delivery_issuance(
      @publication.validate_result_schema_wire(
        result_schema_cid,
        wire,
        self.max_record_bytes,
        self.max_record_bytes,
        64,
      ),
    ) {
    Ok(_) => Ok(wire)
    Err(_) => Err(StateCollision)
  }
}

///|
fn publication_commit(
  result : Result[Unit, @publication.PublicationCommitIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  match result {
    Ok(_) => Ok(())
    Err(issue) => Err(PublicationCommit(issue))
  }
}

///|
fn publication_commit_key(
  result : Result[String, @publication.PublicationCommitIssuanceIssue],
) -> Result[String, NativePublicationStoreIssue] {
  match result {
    Ok(value) => Ok(value)
    Err(issue) => Err(PublicationCommitIssuance(issue))
  }
}

///|
pub fn Store::publication_clocks(
  self : Store,
) -> @run_host.ClientPublicationClockConfirmation {
  self.clocks
}

///|
/// Persist a monotonic observation for one admitted clock contract. A process
/// restart or concurrent observer cannot move the durable lower bound back.
pub fn Store::observe_trusted_clock(
  self : Store,
  clock_contract_cid : String,
  observed_at : String,
) -> Result[String, NativePublicationStoreIssue] {
  self
  .with_write(fn(store_write) {
    self.observe_trusted_clock_in_scope(
      store_write, clock_contract_cid, observed_at,
    )
  })
  .map(at => {
    self.clocks.confirm(clock_contract_cid, at)
    at
  })
}

///|
fn Store::observe_trusted_clock_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  clock_contract_cid : String,
  observed_at : String,
) -> Result[String, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  guard @run_host.admit_client_publication_clock_sample(observed_at)
    is Some(sample) else {
    return Err(ClockRegression)
  }
  for retry = 0; retry < 16; retry = retry + 1 {
    let current = match
      store_write.read_access().read("trusted_clock", clock_contract_cid) {
      Ok(value) => Some((value.revision, value.body))
      Err(@sqlite.NotFound) => None
      Err(issue) => return Err(Database(issue))
    }
    let change = match
      sample.change(clock_contract_cid, current, clock_owner=Some(self.clocks)) {
      @run_host.RetainClock => return Ok(observed_at)
      @run_host.WriteClock(change) => change
      @run_host.MalformedClock => return Err(MalformedClock)
      @run_host.ClockRegression => return Err(ClockRegression)
    }
    let written = match change.expected_revision {
      None =>
        store_write.insert(
          change.target.namespace_name,
          change.target.key,
          change.body,
        )
      Some(revision) =>
        store_write.compare_exchange(
          change.target.namespace_name,
          change.target.key,
          revision,
          change.body,
        )
    }
    match written {
      Ok(_) => return Ok(observed_at)
      Err(@sqlite.Collision) => continue
      Err(issue) => return Err(Database(issue))
    }
  }
  Err(Database(@sqlite.Busy))
}

///|
/// Make one fully validated Run-bound publication visible. Semantic contracts
/// are durable before the single scoped index row is installed. An exact
/// retry returns the existing commit; a different publication for the same
/// scoped Run is a conflict.
pub fn NativePublicationWrite::commit_publication(
  write : NativePublicationWrite,
  run_definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  derivations : Array[@publication.PublicationContract],
  orderings : Array[@publication.PublicationContract],
  retentions : Array[@publication.PublicationContract],
  bindings : Array[@publication.PublicationContract],
  binding_schema_wires : Array[String],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  capture~ : @local.ClientProgramCapture? = None,
  effectful~ : @publication.EffectfulFinalRunEvidence? = None,
  recover_prepared~ : (() -> Bool)? = None,
) -> Result[NativePublicationCommit, NativePublicationStoreIssue] {
  guard write.live else { return Err(InvalidConfiguration) }
  let self = write.store
  let store_write = write.rows
  let committed_context = write.context
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let recovering = recover_prepared is Some(_)
  if bindings.length() != binding_schema_wires.length() ||
    (recovering && effectful is None) ||
    (capture is Some(_) && effectful is Some(_)) {
    return Err(InvalidConfiguration)
  }
  let checked = match effectful {
    None if committed_context is Some(_) => Ok(())
    None =>
      match capture {
        Some(original) =>
          self.check_original_commit_in_read(
            original, run_definition, invocation, definitions, artifacts, derivations,
            orderings, retentions, bindings, manifest, receipt, captured_run, request,
            attempt, index,
          )
        None =>
          publication_commit(
            @publication.validate_effect_free_publication_commit_with_result_evidence(
              run_definition, invocation, definitions, artifacts, derivations, orderings,
              retentions, bindings, manifest, receipt, captured_run, request, attempt,
              index, max_wire_bytes, max_nodes, max_depth,
            ),
          )
      }
    Some(original) => {
      // Combined staging checks the retained contracts' limits when it
      // prepares the already matched materials.
      let limits = if committed_context is Some(_) {
        None
      } else {
        Some((max_wire_bytes, max_nodes, max_depth))
      }
      match
        @publication.validate_retained_effectful_publication_materials(
          original,
          run_definition,
          invocation,
          definitions,
          artifacts,
          derivations,
          orderings,
          retentions,
          manifest,
          receipt,
          captured_run,
          limits~,
        ) {
        Err(issue) => return Err(PublicationCommit(issue))
        Ok(_) => ()
      }
      if committed_context is Some(_) {
        Ok(())
      } else {
        @publication.validate_retained_effectful_publication_commit(
          original, bindings, request, attempt, index,
        ).map_err(issue => EffectfulPublication(issue))
      }
    }
  }
  match checked {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    self.observe_publication_payload_facts_in_scope(
      store_write.read_access(),
      bindings,
      binding_schema_wires,
      max_wire_bytes,
      max_nodes,
      max_depth,
      expected_attempt=if recovering {
        Some(@publication.publication_contract_identity(attempt))
      } else {
        None
      },
      lease_current=recover_prepared,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = match
    @publication.publication_index_storage_key(
      index, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationCommitIssuance(issue))
  }
  let identity = @publication.publication_contract_identity(index)
  if recovering {
    let material_generations = []
    for binding in bindings {
      guard @publication.project_durable_result_binding_read(binding)
        is Ok(facts) else {
        return Err(PublicationCommitConflict)
      }
      material_generations.push(facts.material_generation_cid)
    }
    guard @publication.public_index_committed_at(index) is Some(committed_at) &&
      prepared_file_publication_wire(
        @publication.publication_contract_identity(request),
        @publication.publication_contract_identity(attempt),
        @publication.publication_contract_identity(receipt),
        committed_at,
        material_generations,
        Int32::min(max_wire_bytes, self.max_record_bytes),
        max_nodes,
      )
      is Ok(wire) else {
      return Err(PublicationCommitConflict)
    }
    match store_write.read_access().read("prepared_publication_index", key) {
      Ok(prepared) if prepared.revision == 0L &&
        prepared.body == @utf8.encode(wire) => ()
      Ok(_) => return Err(PublicationCommitConflict)
      Err(@sqlite.NotFound) => return Err(RecoveryRequired)
      Err(issue) => return Err(Database(issue))
    }
  }
  if committed_context is Some(context) {
    if recover_prepared is Some(current) && !current() {
      return Err(RecoveryRequired)
    }
    let limits : @publication.CommittedPublicationLimits = {
      wire_bytes: max_wire_bytes,
      nodes: max_nodes,
      depth: max_depth,
    }
    let stage = preparation => {
      self
      .stage_checked_publication(
        store_write,
        preparation,
        context,
        binding_schema_wires,
        limits,
        recover_prepared,
        write.retain_confirmation,
      )
      .bind(committed => {
        if effectful is Some(_) {
          return Ok(committed)
        }
        self
        .confirm_result_staging_for_publication(
          store_write,
          bindings,
          @publication.publication_contract_identity(run_definition),
          @publication.publication_contract_identity(attempt),
          key,
          identity,
        )
        .map(_ => committed)
      })
    }
    let result = committed => {
      public_index_entry_cid: identity,
      committed,
      idempotent: !committed,
    }
    if capture is Some(original) {
      let mut staged = Ok(false)
      let checked = self.check_original_commit_in_read(
        original,
        run_definition,
        invocation,
        definitions,
        artifacts,
        derivations,
        orderings,
        retentions,
        bindings,
        manifest,
        receipt,
        captured_run,
        request,
        attempt,
        index,
        consume=Some(preparation => {
          staged = stage(preparation)
          staged.map(_ => ()).map_err(_ => @publication.CommitEncoding)
        }),
        retains_confirmation=write.retain_confirmation is Some(_),
      )
      return match staged {
        Err(issue) => Err(issue)
        Ok(committed) => checked.map(_ => result(committed))
      }
    }
    let workspace = @publication.publication_evidence_workspace(max_nodes)
    let preparation = match effectful {
      None => {
        let start = if write.retain_confirmation is Some(_) {
          let slots = definitions.length().to_int64() +
            artifacts.length().to_int64() +
            derivations.length().to_int64() +
            orderings.length().to_int64() +
            retentions.length().to_int64() +
            bindings.length().to_int64()
          if self.reserve_publication_confirmation_inputs(slots) is Err(issue) {
            return Err(issue)
          }
          if definitions.length().to_int64() +
            artifacts.length().to_int64() +
            derivations.length().to_int64() +
            orderings.length().to_int64() +
            retentions.length().to_int64() +
            bindings.length().to_int64() >
            slots {
            return Err(InvalidConfiguration)
          }
          @publication.start_owned_effect_free_publication_commit_check
        } else {
          @publication.start_effect_free_publication_commit_check
        }
        start(
          run_definition, invocation, definitions, artifacts, derivations, orderings,
          retentions, bindings, manifest, receipt, captured_run, request, attempt,
          index, max_wire_bytes, max_nodes, max_depth, workspace,
        )
      }
      Some(original) =>
        match
          @publication.prepare_retained_effectful_publication_commit_check(
            original, bindings, request, attempt, index, max_wire_bytes, max_nodes,
            max_depth, workspace,
          ) {
          Ok(value) => value
          Err(issue) => return Err(EffectfulPublication(issue))
        }
    }
    while true {
      match preparation.advance(256) {
        Ok((true, _)) => break
        Ok((false, _)) => ()
        Err(issue) => {
          preparation.cancel()
          return Err(PublicationCommit(issue))
        }
      }
    }
    return stage(preparation).map(result)
  }
  let body = @publication.publication_store_contract_pointer(index)
  let contracts : Array[@publication.PublicationContract] = [
    run_definition, invocation, manifest, receipt, captured_run, request, attempt,
  ]
  for
    values in [
      definitions, artifacts, derivations, orderings, retentions, bindings,
    ] {
    for contract in values {
      contracts.push(contract)
    }
  }
  contracts.push(index)
  if @publication.retain_publication_store_materials(
      contracts.length(),
      ordinal => Ok(contracts[ordinal]),
      bindings.length(),
      ordinal => {
        delivery_issuance(
          @publication.project_durable_result_binding_read(bindings[ordinal]),
        ).bind(projected => {
          let cid = projected.result_schema_cid
          let wire = binding_schema_wires[ordinal]
          // Recovery can invoke the saved claim's external current check.
          // The ordinary path already admitted these exact wires above.
          if recovering {
            if delivery_issuance(
                @publication.validate_result_schema_wire(
                  cid, wire, max_wire_bytes, max_nodes, max_depth,
                ),
              )
              is Err(issue) {
              return Err(issue)
            }
          }
          Ok((cid, @utf8.encode(wire)))
        })
      },
      (kind, cid, bytes) => {
        retain_exact_publication_body(
          store_write,
          kind.namespace_name(),
          cid,
          bytes,
        )
      },
      retain_contract=contract => {
        retain_replayed_captured_run(
          store_write,
          contract,
          replay_store=Some(self),
        )
      },
    )
    is Err(issue) {
    return Err(issue)
  }
  if recover_prepared is Some(lease_current) {
    match
      self.read_publication_index_pointer_row(store_write.read_access(), key) {
      Ok(retained) if retained.body == body &&
        (!self.canonical_publication || retained.revision == 0L) =>
        return Ok({
          public_index_entry_cid: identity,
          committed: false,
          idempotent: true,
        })
      Ok(_) => return Err(PublicationCommitConflict)
      Err(@sqlite.NotFound) => ()
      Err(issue) => return Err(Database(issue))
    }
    // The owning Journal holds the exact claim fence across this Store
    // flight. Recheck its issued deadline immediately before publication.
    if !lease_current() {
      return Err(RecoveryRequired)
    }
  }
  match
    store_write.insert(
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      key,
      body,
    ) {
    Ok(_) =>
      Ok({
        public_index_entry_cid: identity,
        committed: true,
        idempotent: false,
      })
    Err(@sqlite.Collision) => {
      let existing = match
        self.read_publication_index_pointer_row(store_write.read_access(), key) {
        Ok(value) => value
        Err(issue) => return Err(Database(issue))
      }
      if existing.body != body ||
        (self.canonical_publication && existing.revision != 0L) {
        return Err(PublicationCommitConflict)
      }
      Ok({
        public_index_entry_cid: identity,
        committed: false,
        idempotent: true,
      })
    }
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::read_publication_index_pointer_row(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  key : String,
) -> Result[@sqlite.NativeJournalValue, @sqlite.NativeSqliteIssue] {
  if self.canonical_publication {
    store_read.read_with_body_limit(
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      key,
      @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES.to_int64(),
    )
  } else {
    store_read.read(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, key)
  }
}

///|
fn Store::read_combined_publication_head(
  self : Store,
  read : @sqlite.NativeStoreRead,
  key : String,
  limits : @publication.CommittedPublicationLimits,
  effect_audit~ : Bool = false,
) -> Result[
  (
    @publication.CommittedPublicationHead,
    @run_host.ClientJournalPhysicalExactRow,
  ),
  NativePublicationStoreIssue,
] {
  let namespace_name = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let row = match
    read_publication_bounded_row(
      read,
      namespace_name,
      key,
      Int32::min(limits.wire_bytes, self.max_record_bytes).to_int64(),
    ) {
    Ok(row) => row
    Err(issue) => return Err(Database(issue))
  }
  guard row.revision == 0L &&
    @publication.decode_committed_publication_head(
      row.body,
      limits,
      effect_audit~,
    )
    is Ok(head) else {
    return Err(StateCollision)
  }
  Ok(
    (
      head,
      { namespace_name, row: { key, revision: row.revision, body: row.body, }, },
    ),
  )
}

///|
/// Resolve one durably committed index after the caller has separately
/// authorized the scoped lookup. SQLite FULL durability makes a returned row
/// the confirmed commit boundary rather than a process-local observation.
pub fn NativePublicationRead::inspect_committed_publication(
  read : NativePublicationRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract?, NativePublicationStoreIssue] {
  guard read.live else { return Err(InvalidConfiguration) }
  read.store.inspect_committed_publication_in_scope(
    read.rows,
    namespace_id,
    authority_scope_cid,
    run_definition_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn Store::inspect_committed_publication_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.PublicationContract?, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let key = match
    publication_commit_key(
      @publication.publication_index_scope_storage_key(
        namespace_id, authority_scope_cid, run_definition_cid, max_wire_bytes, max_nodes,
        max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let identity = if self.borrowed_journal_root is Some(_) {
    // This scoped lookup returns the index. Effect completion checks its
    // original receipts, while Result delivery opens the Result-specific head.
    match
      self.read_combined_publication_head(
        store_read,
        key,
        { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
        effect_audit=true,
      ) {
      Ok((head, _)) => head.index_cid()
      Err(Database(@sqlite.NotFound)) => return Ok(None)
      Err(issue) => return Err(issue)
    }
  } else {
    let stored = match
      self.read_publication_index_pointer_row(store_read, key) {
      Ok(value) => value
      Err(@sqlite.NotFound) => return Ok(None)
      Err(issue) => return Err(Database(issue))
    }
    if self.canonical_publication {
      guard stored.revision == 0L &&
        @publication.admit_publication_store_contract_pointer(stored.body)
        is Some(identity) else {
        return Err(StateCollision)
      }
      identity
    } else {
      @utf8.decode(stored.body) catch {
        _ => return Err(StateCollision)
      }
    }
  }
  let index = match
    load_publication_contract(store_read, self, "public_index_entry", identity) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let actual_key = match
    publication_commit_key(
      @publication.publication_index_storage_key(
        index, max_wire_bytes, max_nodes, max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if actual_key != key {
    return Err(StateCollision)
  }
  Ok(Some(index))
}

///|
/// Read the committed index and its Run receipt on the caller's Journal loan.
pub fn Store::inspect_committed_run_receipt(
  self : Store,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  limits : @publication.CommittedPublicationLimits,
  borrowed_journal~ : @sqlite.NativeStoreWrite,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  self.with_borrowed_journal_write(borrowed_journal, write => {
    let store_read = write.read_access()
    let read = () => {
      self
      .inspect_committed_publication_in_scope(
        store_read,
        namespace_id,
        authority_scope_cid,
        run_definition_cid,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      .bind(index => {
        guard index is Some(index) else { return Ok(None) }
        guard @publication.public_index_run_observation_cids(index)
          is Ok((receipt_cid, _)) else {
          return Err(StateCollision)
        }
        self
        .read_publication_contract_in_scope(
          store_read, "run_receipt", receipt_cid,
        )
        .map(receipt => Some((index, receipt)))
      })
    }
    require_store_open(self).bind(_ => {
      if self.canonical_publication {
        self.with_canonical_publication_snapshot(read)
      } else {
        read()
      }
    })
  })
}

///|
/// Read the manifest on the combined Journal's already entered Read.
pub fn Store::inspect_committed_result_manifest_in_original_read(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  guard self.operation_original is Some(original) &&
    store_read.matches_original_store_operation(original) &&
    original.pending_scope() is Ok(true) else {
    return Err(InvalidConfiguration)
  }
  self
  .require_operation_ready(false, false)
  .bind(_ => {
    lend_publication_read(self, store_read, read => {
      read.inspect_committed_result_manifest(
        namespace_id, authority_scope_cid, run_definition_cid, limits,
      )
    })
  })
}

///|
/// Read the actual committed index and manifest inside the caller's Store Read.
pub fn NativePublicationRead::inspect_committed_result_manifest(
  scope : NativePublicationRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract)?,
  NativePublicationStoreIssue,
] {
  guard scope.live else { return Err(InvalidConfiguration) }
  let self = scope.store
  let store_read = scope.rows
  let read = () => {
    self
    .inspect_committed_publication_in_scope(
      store_read,
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .bind(index => {
      guard index is Some(index) else { return Ok(None) }
      delivery_issuance(@publication.project_public_index_read(index)).bind(projected => {
        self
        .read_publication_contract_in_scope(
          store_read,
          "result_manifest",
          projected.result_manifest_cid,
        )
        .map(manifest => Some((index, manifest)))
      })
    })
  }
  match require_store_open(self) {
    Err(issue) => Err(issue)
    Ok(_) if self.canonical_publication =>
      self.with_canonical_publication_snapshot(read)
    Ok(_) => read()
  }
}

///|
/// The original Publication transaction supplies the bounded point. Common
/// owns the durable address and the meaning of either deletion generation.
fn Store::require_publication_delivery_available(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  retired~ : NativePublicationStoreIssue? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard @run_host.local_sdk_delivery_deletion_fence_coordinates(
      namespace_id, authority_scope_cid, run_definition_cid,
    )
    is Ok(fence) else {
    return Err(StateCollision)
  }
  fence.require_available(
    (key, limit) => {
      self.read_publication_point(store_read, {
        key,
        max_body_bytes: limit.to_int64(),
      })
    },
    () => require_store_open(self),
    DeliveryAttemptUnresolved,
    StateCollision,
    retired~,
  )
}

///|
fn Store::require_indexed_delivery_available(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  index : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  delivery_issuance(@publication.project_public_index_read(index)).bind(read => {
    self.require_publication_delivery_available(
      store_read,
      read.namespace_id,
      read.authority_scope_cid,
      read.run_definition_cid,
    )
  })
}

///|
/// Resolve one authorized Result name through the durable public index. The
/// portable publication owner selects and validates the exact binding; this
/// adapter only retrieves the indexed bodies.
pub fn NativePublicationRead::resolve_committed_result(
  read : NativePublicationRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[NativeCommittedResult?, NativePublicationStoreIssue] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let store_read = read.rows
  let resolve = () => {
    self.resolve_committed_result_in_scope(
      store_read, namespace_id, authority_scope_cid, run_definition_cid, result_name,
      max_wire_bytes, max_nodes, max_depth,
    )
  }
  if self.canonical_publication {
    self
    .prepare_combined_result_construction()
    .bind(_ => self.with_canonical_publication_snapshot(resolve))
  } else {
    resolve()
  }
}

///|
fn Store::resolve_committed_result_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[NativeCommittedResult?, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.canonical_publication {
    return self.resolve_combined_store_result(
      store_read,
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      result_name,
      { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
    )
  }
  let index = match
    self.inspect_committed_publication_in_scope(
      store_read, namespace_id, authority_scope_cid, run_definition_cid, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let index_read = match
    delivery_issuance(@publication.project_public_index_read(index)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let manifest = match
    load_publication_contract(
      store_read,
      self,
      "result_manifest",
      index_read.result_manifest_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let bindings : Array[@publication.PublicationContract] = []
  for identity in index_read.durable_result_binding_cids {
    let binding = match
      load_publication_contract(
        store_read, self, "durable_result_binding", identity,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    bindings.push(binding)
  }
  let (read, binding) = match
    delivery_issuance(
      @publication.select_committed_result_read(
        index, manifest, result_name, bindings,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let retention = match
    load_publication_contract(
      store_read,
      self,
      "result_retention_policy",
      read.effective_retention_policy_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    Some({
      public_index_entry: index,
      result_manifest: manifest,
      retention,
      binding,
      read,
    }),
  )
}

///|
fn require_committed_publication(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  index : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  let key = match
    publication_commit_key(
      @publication.publication_index_storage_key(
        index, max_wire_bytes, max_nodes, max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if store.borrowed_journal_root is Some(_) {
    return match
      store.read_combined_publication_head(store_read, key, {
        wire_bytes: max_wire_bytes,
        nodes: max_nodes,
        depth: max_depth,
      }) {
      Ok((head, _)) if head.index_cid() ==
        @publication.publication_contract_identity(index) => Ok(())
      Ok(_) => Err(PublicationCommitConflict)
      Err(Database(@sqlite.NotFound)) => Err(DeliveryAttemptUnresolved)
      Err(issue) => Err(issue)
    }
  }
  let installed = match
    store.read_publication_index_pointer_row(store_read, key) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Err(DeliveryAttemptUnresolved)
    Err(issue) => return Err(Database(issue))
  }
  let expected = @publication.publication_store_contract_pointer(index)
  if installed.body != expected ||
    (store.canonical_publication && installed.revision != 0L) {
    return Err(PublicationCommitConflict)
  }
  Ok(())
}

///|
fn delivery_attempt_key(attempt_id : String) -> String {
  @sha.hex(@sha.digest(@utf8.encode(attempt_id)))
}

///|
fn claim_result_read_grant_use(
  store_write : @sqlite.NativeStoreWrite,
  grant : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Bool, NativePublicationStoreIssue] {
  let scope = "result_read_grant_usage"
  let key = @publication.publication_contract_identity(grant)
  for _ in 0..<32 {
    let existing = match store_write.read_access().read(scope, key) {
      Ok(value) => Some(value)
      Err(@sqlite.NotFound) => None
      Err(@sqlite.Busy) => continue
      Err(issue) => return Err(Database(issue))
    }
    let existing_wire = match existing {
      Some(value) =>
        Some(@utf8.decode(value.body) catch { _ => return Err(StateCollision) })
      None => None
    }
    let claim = match
      @publication.prepare_delivery_grant_usage_claim(
        grant, existing_wire, attempt, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(DeliveryGrantUsage(issue))
    }
    if !@publication.delivery_grant_usage_claim_is_new(claim) {
      return Ok(false)
    }
    let body = @utf8.encode(@publication.delivery_grant_usage_claim_wire(claim))
    let committed = match existing {
      Some(value) =>
        store_write.compare_exchange(scope, key, value.revision, body)
      None => store_write.insert(scope, key, body)
    }
    match committed {
      Ok(_) => return Ok(true)
      Err(@sqlite.Collision) | Err(@sqlite.Busy) => continue
      Err(issue) => return Err(Database(issue))
    }
  }
  Err(Database(@sqlite.Busy))
}

///|
fn claim_delivery_attempt(
  store_write : @sqlite.NativeStoreWrite,
  attempt_id : String,
  attempt : @publication.PublicationContract,
) -> Result[Unit, NativePublicationStoreIssue] {
  let identity = @publication.publication_contract_identity(attempt)
  match
    store_write.insert(
      "delivery_attempt",
      delivery_attempt_key(attempt_id),
      @utf8.encode(identity),
    ) {
    Ok(_) => Ok(())
    Err(@sqlite.Collision) => {
      let existing = match
        store_write
        .read_access()
        .read("delivery_attempt", delivery_attempt_key(attempt_id)) {
        Ok(value) => value
        Err(issue) => return Err(Database(issue))
      }
      if existing.body == @utf8.encode(identity) {
        Err(ExistingDeliveryAttempt)
      } else {
        Err(StateCollision)
      }
    }
    Err(issue) => Err(Database(issue))
  }
}

///|
fn append_initial_delivery_record(
  store_write : @sqlite.NativeStoreWrite,
  attempt : @publication.PublicationContract,
  record : @publication.PublicationContract,
) -> Result[Int64, NativePublicationStoreIssue] {
  match put_publication_contract(store_write, record) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = @publication.publication_contract_identity(attempt)
  let body = @utf8.encode(@publication.publication_contract_json(record))
  match store_write.insert("delivery_record_head", key, body) {
    Ok(revision) => Ok(revision)
    Err(@sqlite.Collision) => Err(DeliveryAttemptUnresolved)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn append_next_delivery_record(
  store_write : @sqlite.NativeStoreWrite,
  attempt : @publication.PublicationContract,
  expected_revision : Int64,
  record : @publication.PublicationContract,
) -> Result[Int64, NativePublicationStoreIssue] {
  match put_publication_contract(store_write, record) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let key = @publication.publication_contract_identity(attempt)
  let body = @utf8.encode(@publication.publication_contract_json(record))
  match
    store_write.compare_exchange(
      "delivery_record_head", key, expected_revision, body,
    ) {
    Ok(revision) => Ok(revision)
    Err(@sqlite.Collision) => {
      let existing = match
        store_write.read_access().read("delivery_record_head", key) {
        Ok(value) => value
        Err(issue) => return Err(Database(issue))
      }
      if existing.body == body {
        Ok(existing.revision)
      } else {
        Err(StateCollision)
      }
    }
    Err(issue) => Err(Database(issue))
  }
}

///|
fn queue_delivery_output(
  stream : PayloadDelivery,
  bytes : Bytes,
  rows : Int64,
) -> Result[Unit, NativePublicationStoreIssue] {
  let size = bytes.length().to_int64()
  if size > stream.max_delivery_bytes - stream.produced_bytes {
    return Err(DeliveryLimit)
  }
  stream.produced_bytes += size
  stream.pending = bytes
  stream.pending_offset = 0
  stream.pending_rows = rows
  Ok(())
}

///|
pub fn Store::open_payload_delivery(
  self : Store,
  material_generation_cid : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  input_chunk_bytes : Int32,
  max_row_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_delivery_bytes : Int64,
) -> Result[PayloadDelivery, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.open_payload_delivery_in_scope(
      store_read,
      material_generation_cid,
      format,
      schema_wire,
      fields,
      input_chunk_bytes,
      @publication.durable_result_row_limits(max_row_bytes, max_depth),
      { wire_bytes: max_row_bytes, nodes: max_nodes, depth: max_depth, },
      max_delivery_bytes,
    )
  })
}

///|
fn Store::prepare_result_read_workspace_in_scope(
  self : Store,
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.operation_original {
    Some(original) =>
      match
        original.prepare_delivery_workspace(row, frame, schema_units, nodes) {
        Err(issue) => Err(Database(issue))
        // The original current callback can synchronously retire this Store.
        // Check local state after return without repeating that callback/IO.
        Ok(_) => require_store_open(self)
      }
    // Existing standalone component Stores have no installed Read owner.
    // They cannot certify the normal caller's backing or be selected on refusal.
    None => Ok(())
  }
}

///|
fn Store::open_payload_delivery_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  material_generation_cid : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  input_chunk_bytes : Int32,
  body : @publication.CommittedPublicationLimits,
  schema_limits : @publication.CommittedPublicationLimits,
  max_delivery_bytes : Int64,
  selected~ : @publication.CommittedResultRead? = None,
  shared_digest~ : Bool = false,
) -> Result[PayloadDelivery, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let max_row_bytes = body.wire_bytes
  if input_chunk_bytes < 1 ||
    input_chunk_bytes > 16777216 ||
    max_row_bytes < 1 ||
    max_delivery_bytes < 0L {
    return Err(InvalidConfiguration)
  }
  let info = match
    self.inspect_payload_in_scope(store_read, material_generation_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if selected is Some(original) &&
    (
      original.store_authority_cid != self.authority_cid ||
      original.material_generation_cid != info.material_generation_cid ||
      "sha256:" + original.physical_sha256 != info.physical_digest ||
      original.byte_count != info.generation.size ||
      original.row_count != info.row_count
    ) {
    return Err(StateCollision)
  }
  if info.generation.size < 0L || info.row_count < 0L {
    return Err(InvalidConfiguration)
  }
  let mut schema_units = schema_wire.length().to_int64()
  for field in fields {
    schema_units += field.length().to_int64()
  }
  if schema_units > 2147483647L {
    return Err(InvalidConfiguration)
  }
  // Text delivery grows on actual input frames. The entire payload bounds a
  // single row only for the eager paths, including Arrow's IPC window.
  let arrow = format == "arrow" && selected is Some(_)
  let incremental = !arrow && self.operation_original is Some(_)
  // Metadata retains its own codec limit. The saved row's wire and nesting
  // limits bound the actual body independently of the transport chunk.
  let saved_text = selected is Some(_) && !arrow
  let text_row_nodes = if saved_text {
    body.nodes
  } else {
    Int32::min(schema_limits.nodes, body.nodes)
  }
  let row_bound = Int64::max(
    1L,
    Int64::min(
      (if incremental {
        Int32::min(input_chunk_bytes, max_row_bytes)
      } else {
        max_row_bytes
      }).to_int64(),
      info.generation.size,
    ),
  )
  // Include the decoded row and the IPC column/framing window in the same
  // installed Read reservation. The physical input and sink chunk stay fixed.
  let workspace_frame = if arrow {
    Int64::min(
      16777216L,
      Int64::max(
        input_chunk_bytes.to_int64(),
        2L * row_bound + 96L * fields.length().to_int64() + 128L,
      ),
    ).to_int()
  } else {
    input_chunk_bytes
  }
  let initial_row = row_bound.to_int()
  // Only rows wider than the original node quote need observed growth.
  let observe_text = saved_text && schema_limits.nodes < body.nodes
  let initial_nodes = if observe_text {
    // A complete value of N nodes uses at least 2N-1 bytes. The initial
    // frame can use this existing admission without scanning its small rows.
    Int32::max(
      schema_limits.nodes,
      @publication.durable_result_row_limits(initial_row, body.depth).nodes,
    )
  } else {
    schema_limits.nodes
  }
  match
    self.prepare_result_read_workspace_in_scope(
      initial_row,
      workspace_frame,
      schema_units.to_int(),
      initial_nodes,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (serializer, prefix_bytes) : (NativePayloadSerialization, Bytes) = if arrow {
    match
      @publication.prepare_result_arrow_delivery(
        schema_wire,
        fields,
        schema_limits,
        {
          wire_bytes: body.wire_bytes,
          nodes: schema_limits.nodes,
          depth: schema_limits.depth,
        },
        workspace_frame,
      ) {
      Ok(value) => (SavedArrow(value), value.prefix())
      Err(issue) => return Err(Delivery(issue))
    }
  } else {
    let serializer = match
      @publication.prepare_result_delivery_serializer(
        format,
        schema_wire,
        fields,
        schema_limits,
        { ..body, nodes: text_row_nodes, },
      ) {
      Ok(value) => value
      Err(issue) => return Err(Delivery(issue))
    }
    match delivery(@publication.begin_result_delivery_bytes(serializer)) {
      Ok(value) => (SavedText(serializer), value)
      Err(issue) => return Err(issue)
    }
  }
  let frame_constructor = if incremental {
    @publication.prepare_growing_durable_result_row_frames
  } else {
    @publication.prepare_durable_result_row_frames
  }
  let frames = match
    frame_constructor(
      info.generation.size,
      info.row_count,
      max_row_bytes,
      body.depth,
      input_chunk_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(RowFrame(issue))
  }
  if prefix_bytes.length().to_int64() > max_delivery_bytes {
    return Err(DeliveryLimit)
  }
  let reader = match self.open_inspected_payload_reader(info) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    reader,
    frames,
    serializer,
    read_workspace: if incremental {
      Some({
        budget: if observe_text {
          ObservedText(
            {
              max_input_bytes: max_row_bytes,
              max_nodes: body.nodes,
              max_depth: body.depth,
            },
            initial_row,
          )
        } else {
          DeclaredRowNodes(text_row_nodes)
        },
        row_bytes: initial_row,
        funded_peak: 0L,
        funded_span: 0L,
      })
    } else {
      None
    },
    rows: @publication.result_delivery_rows(prefix_bytes),
    input_chunk_bytes,
    expected_rows: info.row_count,
    max_delivery_bytes,
    // Only the shared saved-result operation owns its digest elsewhere.
    // The first delivery still compares this hash with the confirmed sink.
    hash: if !shared_digest {
      Some(@sha.hasher())
    } else {
      None
    },
    pending: b"",
    pending_offset: 0,
    pending_rows: 0L,
    input_finished: false,
    produced_bytes: 0L,
    emitted_bytes: 0L,
    delivery_digest: None,
    chunk_construction: None,
    // The installed constructor already backed this complete window beside
    // its row/schema peak. Reuse it; next() must not quote/check it again.
    // Standalone compatibility controls still acquire their explicit window.
    funded_chunk_bytes: if self.operation_original is Some(_) {
      input_chunk_bytes
    } else {
      0
    },
    closed: false,
  })
}

///|
/// The encoded stream uses the existing bounded serializer. The shared
/// saved Result operation owns the delivered-output digest and sink receipts.
pub fn Store::open_saved_result_material(
  self : Store,
  selected : @publication.CommittedResultRead,
  format : String,
  schema_wire : String,
  chunk_bytes : Int32,
  row : @publication.CommittedPublicationLimits,
  limits : @publication.CommittedPublicationLimits,
  max_delivery_bytes : Int64,
) -> Result[NativeSavedResultMaterialLease, NativePublicationStoreIssue] {
  if self.saved_result_material is Some(_) {
    return Err(CleanupPending)
  }
  let opened = self.with_read(fn(store_read) {
    self
    .open_payload_delivery_in_scope(
      store_read,
      selected.material_generation_cid,
      format,
      schema_wire,
      selected.result_fields,
      chunk_bytes,
      row,
      limits,
      max_delivery_bytes,
      selected=Some(selected),
      shared_digest=true,
    )
    .map(source => {
      self.saved_result_material = Some(source)
      source
    })
  })
  opened.map(source => {
    read: (offset, maximum) => {
      self.with_read(fn(_) {
        if offset != source.emitted_bytes {
          return Err(StateCollision)
        }
        let before = source.completed_material_rows()
        source
        .next_in_scope(maximum)
        .map(chunk => {
          if chunk.eof && chunk.bytes.is_empty() {
            None
          } else {
            Some({
              bytes: chunk.bytes,
              rows: source.completed_material_rows() - before,
            })
          }
        })
      })
    },
    release: () => {
      guard self.saved_result_material is Some(active) &&
        physical_equal(active, source) else {
        return if source.closed { Ok(()) } else { Err(CleanupPending) }
      }
      self
      .with_write(
        fn(_) { source.close_in_scope() },
        cleanup_work=true,
        physical_cleanup=true,
      )
      .map(_ => self.saved_result_material = None)
    },
  })
}

///|
fn PayloadDelivery::completed_material_rows(self : PayloadDelivery) -> Int64 {
  let encoded = self.rows.row_count()
  if self.pending_offset < self.pending.length() {
    encoded - self.pending_rows
  } else {
    encoded
  }
}

///|
/// Open a delivery that keeps Store reads separate from sink confirmation.
/// `next` exposes at most one bounded chunk. The caller must confirm that
/// exact chunk before requesting another one, and must explicitly confirm the
/// sink's successful end even when the representation is empty.
pub fn Store::open_confirmed_payload_delivery(
  self : Store,
  material_generation_cid : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  input_chunk_bytes : Int32,
  max_row_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_delivery_bytes : Int64,
) -> Result[ConfirmedPayloadDelivery, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    self.open_confirmed_payload_delivery_in_scope(
      store_read,
      material_generation_cid,
      format,
      schema_wire,
      fields,
      input_chunk_bytes,
      max_row_bytes,
      { wire_bytes: max_row_bytes, nodes: max_nodes, depth: max_depth, },
      max_delivery_bytes,
    )
  })
}

///|
fn Store::open_confirmed_payload_delivery_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  material_generation_cid : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  input_chunk_bytes : Int32,
  max_row_bytes : Int32,
  schema_limits : @publication.CommittedPublicationLimits,
  max_delivery_bytes : Int64,
  selected~ : @publication.CommittedResultRead? = None,
) -> Result[ConfirmedPayloadDelivery, NativePublicationStoreIssue] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let source = match
    self.open_payload_delivery_in_scope(
      store_read,
      material_generation_cid,
      format,
      schema_wire,
      fields,
      input_chunk_bytes,
      @publication.durable_result_row_limits(max_row_bytes, schema_limits.depth),
      schema_limits,
      max_delivery_bytes,
      selected~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let progress = match
    sink_progress(
      @publication.prepare_delivery_sink_progress(max_delivery_bytes),
    ) {
    Ok(value) => value
    Err(issue) => {
      ignore(source.close())
      return Err(issue)
    }
  }
  Ok({ source, progress, closed: false, })
}

///|
fn finish_delivery_input(
  stream : PayloadDelivery,
) -> Result[Bytes, NativePublicationStoreIssue] {
  if !stream.input_finished {
    let summary = match
      @publication.finish_durable_result_row_frames(stream.frames) {
      Ok(value) => value
      Err(issue) => return Err(RowFrame(issue))
    }
    if stream.reader.finish_in_scope() is Err(issue) {
      return Err(issue)
    }
    if summary.rows != stream.expected_rows ||
      summary.rows != stream.rows.row_count() {
      return Err(DeliveryIncomplete)
    }
    stream.input_finished = true
  }
  match stream.serializer {
    SavedText(serializer) =>
      delivery(@publication.finish_result_delivery_bytes(serializer))
    SavedArrow(serializer) => delivery(serializer.finish())
  }
}

///|
fn fill_delivery_pending(
  stream : PayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  fn finish() {
    finish_delivery_input(stream)
  }
  while stream.pending_offset == stream.pending.length() &&
        !stream.rows.finished() {
    stream.pending = b""
    stream.pending_offset = 0
    let before = stream.rows.row_count()
    let output = match stream.serializer {
      SavedText(serializer) =>
        stream.rows.drive_result_delivery_rows(
          row => {
            stream
            .fund_observed_text_row(row, serializer)
            .bind(_ => {
              delivery(
                @publication.next_result_delivery_row_bytes(serializer, row),
              )
            })
          },
          finish,
        )
      SavedArrow(serializer) =>
        stream.rows.drive_result_delivery_batches(
          rows => delivery(serializer.batch(rows)),
          finish,
          DeliveryIncomplete,
        )
    }
    match output {
      Err(issue) => return Err(issue)
      Ok(
        @publication.DeliveryRowBytes(bytes)
        | @publication.DeliveryRowFraming(bytes),
      ) =>
        if queue_delivery_output(
            stream,
            bytes,
            stream.rows.row_count() - before,
          )
          is Err(issue) {
          return Err(issue)
        }
      Ok(@publication.DeliveryRowInput) => {
        let physical = match
          stream.reader.next_in_scope(stream.input_chunk_bytes) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if stream.grow_delivery_row_in_scope(physical.bytes.length())
          is Err(issue) {
          return Err(issue)
        }
        let batch = match
          @publication.feed_durable_result_row_frames(
            stream.frames,
            physical.bytes,
          ) {
          Ok(value) => value
          Err(issue) => return Err(RowFrame(issue))
        }
        stream.rows.supply(batch[:])
        if physical.eof {
          stream.rows.end_input()
        }
      }
    }
  }
  Ok(())
}

///|
/// Hold the raw framer, complete row wires from this frame, and one serial
/// constructor peak on the same Read. The existing physical callback takes
/// the peak over prior preparations, without retaining a finished phase.
fn PayloadDelivery::fund_saved_text_peak(
  self : PayloadDelivery,
  workspace : PayloadDeliveryReadWorkspace,
  row : Int32,
  additional : Int64,
  byte_span : Int64,
  references : Int64,
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.reader.store
  guard store.operation_original is Some(original) &&
    @local.result_read_frame_cost(row, self.input_chunk_bytes) is Some(frame) &&
    @execution.checked_preparation_add_product(frame, additional, 1L)
    is Some(peak) &&
    @resources.managed_text_reference_placement(
      4L * (Int64::max(row.to_int64(), byte_span) + 1L),
      reference_slots=Int64::max(
        references,
        2L * (self.input_chunk_bytes.to_int64() + 1L),
      ),
    )
    is Some(text_span) else {
    return Err(InvalidConfiguration)
  }
  let span = Int64::max(
    text_span,
    @resources.managed_byte_buffer_placement(byte_span + 1L),
  )
  if peak <= workspace.funded_peak && span <= workspace.funded_span {
    return Ok(())
  }
  original
  .prepare_publication_construction(peak, peak, span, false)
  .map_err(issue => Database(issue))
  .bind(_ => {
    require_store_open(store).map(_ => {
      workspace.funded_peak = Int64::max(workspace.funded_peak, peak)
      workspace.funded_span = Int64::max(workspace.funded_span, span)
    })
  })
}

///|
fn PayloadDelivery::fund_observed_text_row(
  self : PayloadDelivery,
  row : String,
  serializer : @publication.ResultDeliverySerializer,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.read_workspace is Some(workspace) &&
    workspace.budget is ObservedText(limits, initial_row) else {
    return Ok(())
  }
  // The initial quote covers every completed row while the framer fits
  // that extent. After a grow, UTF8 uses at most three bytes per UTF16 unit.
  let csv_quoting_quantum = serializer.csv_quoting_quantum()
  if csv_quoting_quantum is None &&
    (workspace.row_bytes <= initial_row || row.length() <= initial_row / 3) {
    return Ok(())
  }
  // The bounded framer owns this exact wire until serialization returns.
  // Preflight observes its shape without constructing an admitted row.
  let scan = @source.json_source_preflight_control_extent()
  guard @execution.preparation_representation_cost({
      record_headers: scan.record_headers,
      reference_slots: scan.reference_slots + limits.max_depth.to_int64(),
      scalar_words: scan.scalar_words + limits.max_depth.to_int64(),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return Err(InvalidConfiguration)
  }
  if self.fund_saved_text_peak(
      workspace,
      workspace.row_bytes,
      controls,
      workspace.row_bytes.to_int64(),
      0L,
    )
    is Err(issue) {
    return Err(issue)
  }
  guard @source.preflight_json_source_with_width(row, limits, data_keys=true)
    is Some((shape, _)) &&
    @local.saved_result_observed_text_cost(shape, limits, csv_quoting_quantum~)
    is Some((cost, output, references)) else {
    return Err(Delivery(DeliverySerializationInvalidRow))
  }
  self.fund_saved_text_peak(
    workspace,
    workspace.row_bytes,
    cost,
    output,
    references,
  )
}

///|
fn PayloadDelivery::grow_delivery_row_in_scope(
  self : PayloadDelivery,
  chunk_bytes : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.read_workspace is Some(workspace) else { return Ok(()) }
  let desired = match
    @publication.durable_result_row_frame_growth(self.frames, chunk_bytes) {
    Ok(value) => value
    Err(issue) => return Err(RowFrame(issue))
  }
  if desired > workspace.row_bytes {
    let funded = match workspace.budget {
      ObservedText(_, _) =>
        // Growth owns the preceding backing until the exact copy returns.
        // No decoded tree or output row is live here.
        self.fund_saved_text_peak(
          workspace,
          desired,
          workspace.row_bytes.to_int64(),
          desired.to_int64(),
          0L,
        )
      DeclaredRowNodes(nodes) =>
        self.reader.store.prepare_result_read_workspace_in_scope(
          desired,
          self.input_chunk_bytes,
          0,
          nodes,
        )
    }
    if funded is Err(issue) {
      return Err(issue)
    }
    if self.closed || self.reader.closed {
      return Err(Closed)
    }
    workspace.row_bytes = desired
  }
  @publication.grow_durable_result_row_frame_buffer(self.frames, desired).map_err(issue => {
      RowFrame(issue)
    },
  )
}

///|
fn PayloadDelivery::finished(self : Self) -> Bool {
  self.rows.finished() && self.pending_offset == self.pending.length()
}

///|
pub fn PayloadDelivery::next(
  self : PayloadDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  self.reader.store.with_read(fn(_) { self.next_in_scope(max_bytes) })
}

///|
fn PayloadDelivery::next_in_scope(
  self : PayloadDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if max_bytes < 1 || max_bytes > 16777216 {
    return Err(InvalidConfiguration)
  }
  // Both unmanaged and legacy routed Stores retain their one-row/slice path.
  // Installed constructor custody remains mandatory and cannot fall back on
  // refusal. The discriminator observes only this same normal Read flight.
  let aggregate = match self.reader.store.operation_original {
    Some(original) =>
      match original.has_delivery_constructor() {
        Ok(funded) => funded
        Err(issue) => return Err(Database(issue))
      }
    None => self.chunk_construction is Some(_)
  }
  if !aggregate {
    return self.next_row_in_scope(max_bytes)
  }
  let target = Int32::min(max_bytes, self.input_chunk_bytes)
  if self.finished() {
    return Ok({ bytes: b"", eof: true, })
  }
  if target > self.funded_chunk_bytes {
    let funded = match self.reader.store.operation_original {
      Some(original) =>
        original
        .prepare_delivery_window(target)
        .map_err(issue => Database(issue))
      None => self.chunk_construction.unwrap()(target)
    }
    match funded {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    if self.closed ||
      self.reader.closed ||
      self.reader.store.closed ||
      self.reader.store.retiring {
      return Err(Closed)
    }
    self.funded_chunk_bytes = target
  }
  // The exact size hint prevents growth. Both this backing and to_bytes' copy
  // were funded additively on the SAME Read before this first allocation.
  let output = Buffer(capacity=target)
  while output.length() < target {
    match fill_delivery_pending(self) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let count = Int32::min(
      target - output.length(),
      self.pending.length() - self.pending_offset,
    )
    if count == 0 {
      break
    }
    let end = self.pending_offset + count
    output.write_bytesview(self.pending[self.pending_offset:end])
    self.pending_offset = end
    // No call to fill_delivery_pending follows a full chunk. In particular,
    // a later row's serialization failure cannot replace this exact prefix.
  }
  let bytes = output.to_bytes()
  self.emitted_bytes += bytes.length().to_int64()
  if self.hash is Some(hash) {
    @sha.update(hash, bytes) catch {
      _ => return Err(StateCollision)
    }
  }
  Ok({ bytes, eof: self.finished(), })
}

///|
fn PayloadDelivery::next_row_in_scope(
  self : PayloadDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  match fill_delivery_pending(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.pending_offset == self.pending.length() {
    return Ok({ bytes: b"", eof: self.finished(), })
  }
  let end = self.pending_offset +
    Int32::min(max_bytes, self.pending.length() - self.pending_offset)
  let bytes = self.pending[self.pending_offset:end].to_owned()
  self.pending_offset = end
  self.emitted_bytes += bytes.length().to_int64()
  if self.hash is Some(hash) {
    @sha.update(hash, bytes) catch {
      _ => return Err(StateCollision)
    }
  }
  Ok({ bytes, eof: self.finished(), })
}

///|
pub fn PayloadDelivery::finish(
  self : PayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  self.reader.store.with_read(fn(_) { self.finish_in_scope() })
}

///|
fn PayloadDelivery::finish_in_scope(
  self : PayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  if self.closed ||
    !self.finished() ||
    self.emitted_bytes != self.produced_bytes {
    return Err(DeliveryIncomplete)
  }
  let digest = match self.delivery_digest {
    Some(value) => value
    None => {
      guard self.hash is Some(hash) else { return Err(DeliveryIncomplete) }
      let value = "sha256:" +
        (@sha.finish_hex(hash) catch { _ => return Err(StateCollision) })
      self.delivery_digest = Some(value)
      value
    }
  }
  self.closed = true
  Ok({
    bytes: self.emitted_bytes,
    rows: self.rows.row_count(),
    delivery_digest: digest,
  })
}

///|
pub fn PayloadDelivery::close(
  self : PayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.reader.store.with_write(
    fn(_) { self.close_in_scope() },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn PayloadDelivery::close_in_scope(
  self : PayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(())
  }
  if !self.input_finished {
    match self.reader.close_in_scope() {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    @publication.cancel_durable_result_row_frames(self.frames)
  }
  self.chunk_construction = None
  self.closed = true
  Ok(())
}

///|
pub fn ConfirmedPayloadDelivery::next(
  self : ConfirmedPayloadDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  self.source.reader.store.with_read(fn(_) { self.next_in_scope(max_bytes) })
}

///|
fn ConfirmedPayloadDelivery::next_in_scope(
  self : ConfirmedPayloadDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  match sink_progress(self.progress.prepare_next()) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let chunk = match self.source.next_in_scope(max_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match sink_progress(self.progress.offer(chunk.bytes, chunk.eof)) {
    Ok(_) => Ok(chunk)
    Err(issue) => Err(issue)
  }
}

///|
/// Record a physical sink acknowledgement in the retained memory state.
/// The next read or terminal record borrows the Store in its own scope.
pub fn ConfirmedPayloadDelivery::confirm_chunk(
  self : ConfirmedPayloadDelivery,
) -> Result[Int64, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  sink_progress(self.progress.confirm_chunk())
}

///|
fn ConfirmedPayloadDelivery::fail_chunk_in_scope(
  self : ConfirmedPayloadDelivery,
  confirmed_prefix_bytes : Int32,
) -> Result[Int64, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  let confirmed = match
    sink_progress(self.progress.fail_chunk(confirmed_prefix_bytes)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.source.close_in_scope() {
    Ok(_) => {
      self.closed = true
      Ok(confirmed)
    }
    Err(issue) => Err(issue)
  }
}

///|
fn ConfirmedPayloadDelivery::fail_in_scope(
  self : ConfirmedPayloadDelivery,
) -> Result[Int64, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  let confirmed = match sink_progress(self.progress.fail()) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.source.close_in_scope() {
    Ok(_) => {
      self.closed = true
      Ok(confirmed)
    }
    Err(issue) => Err(issue)
  }
}

///|
pub fn ConfirmedPayloadDelivery::confirm_sink_finished(
  self : ConfirmedPayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  self.source.reader.store.with_read(fn(_) {
    self.confirm_sink_finished_in_scope()
  })
}

///|
fn ConfirmedPayloadDelivery::confirm_sink_finished_in_scope(
  self : ConfirmedPayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  let source = match self.source.finish_in_scope() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let confirmed = match sink_progress(self.progress.confirm_finished()) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if source.bytes != confirmed.confirmed_bytes ||
    source.delivery_digest != confirmed.delivered_sha256 {
    return Err(StateCollision)
  }
  self.closed = true
  Ok(source)
}

///|
pub fn ConfirmedPayloadDelivery::close(
  self : ConfirmedPayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.source.reader.store.with_write(
    fn(_) { self.close_in_scope() },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn ConfirmedPayloadDelivery::close_in_scope(
  self : ConfirmedPayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(())
  }
  match self.source.close_in_scope() {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
/// Begin one formally admitted Result delivery. The immutable attempt and its
/// initial streaming record are durable before any payload byte is exposed.
pub fn Store::begin_result_delivery(
  self : Store,
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  binding : @publication.PublicationContract,
  material_generation_cid : String,
  result_name : String,
  format : String,
  attempt_id : String,
  requested_at : String,
  schema_wire : String,
  fields : Array[String],
  input_chunk_bytes : Int32,
  max_row_bytes : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_delivery_bytes : Int64,
  selected~ : @publication.CommittedResultRead? = None,
  evidence~ : NativePublicationFirstDeliveryEvidence? = None,
) -> Result[ResultDelivery, NativePublicationStoreIssue] {
  let start = (store_write : @sqlite.NativeStoreWrite) => {
    self.commit_result_delivery_start_in_scope(
      store_write,
      index,
      manifest,
      grant,
      retention,
      binding,
      material_generation_cid,
      result_name,
      format,
      attempt_id,
      requested_at,
      schema_wire,
      fields,
      max_wire_bytes,
      max_nodes,
      max_depth,
      max_delivery_bytes,
      evidence~,
    )
  }
  let acquire = (store_write : @sqlite.NativeStoreWrite, started) => {
    let (attempt, streaming, record_revision) = started
    let source = self.open_confirmed_payload_delivery_in_scope(
      store_write.read_access(),
      material_generation_cid,
      format,
      schema_wire,
      fields,
      input_chunk_bytes,
      max_row_bytes,
      { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
      max_delivery_bytes,
      selected~,
    )
    source
    .map_err(issue => {
      let preparation = DeliveryReaderPreparation(issue)
      match
        self.record_delivery_reader_preparation_failure(
          store_write, index, started, requested_at, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(_) => preparation
        Err(record) => OperationCleanup(Some(preparation), record)
      }
    })
    .map(source => {
      let delivery : ResultDelivery = {
        store: self,
        source,
        index,
        manifest,
        grant,
        attempt,
        streaming,
        record_revision,
        max_wire_bytes,
        max_nodes,
        max_depth,
        source_summary: None,
        failure_confirmed: None,
        terminal_observed_at: "",
        terminal_original: None,
        succeeded: None,
        closed: false,
      }
      self.pending_result_delivery = Some(delivery)
      delivery
    })
  }
  let acquired = if self.canonical_publication {
    // Wait for the physical return of the START before acquiring a reader.
    self
    .with_write(start)
    .bind(started => {
      self.with_write(store_write => acquire(store_write, started))
    })
  } else {
    self.with_write(store_write => {
      start(store_write).bind(started => acquire(store_write, started))
    })
  }
  acquired.map(original => {
    // Only a confirmed original return exposes this same acquired child.
    self.pending_result_delivery = None
    original
  })
}

///|
fn Store::commit_result_delivery_start_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  grant : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  binding : @publication.PublicationContract,
  material_generation_cid : String,
  result_name : String,
  format : String,
  attempt_id : String,
  requested_at : String,
  schema_wire : String,
  fields : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_delivery_bytes : Int64,
  evidence~ : NativePublicationFirstDeliveryEvidence? = None,
) -> Result[
  (@publication.PublicationContract, @publication.PublicationContract, Int64),
  NativePublicationStoreIssue,
] {
  match require_store_open(self) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if self.canonical_publication != (evidence is Some(_)) ||
    max_delivery_bytes < 0L {
    return Err(InvalidConfiguration)
  }
  match
    require_committed_publication(
      store_write.read_access(),
      self,
      index,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !@publication.result_read_grant_allows_bytes(grant, max_delivery_bytes) {
    return Err(DeliveryLimit)
  }
  let availability = match
    delivery_issuance(
      @publication.result_read_availability(
        manifest, result_name, retention, requested_at,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if availability != "available" {
    return Err(DeliveryLimit)
  }
  let attempt = match
    @publication.issue_delivery_attempt(
      index, manifest, grant, result_name, format, attempt_id, requested_at, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(@publication.DeliveryIssuanceExpiredGrant) => return Err(DeliveryLimit)
    Err(issue) => return Err(DeliveryIssuance(issue))
  }
  let info = match
    self.inspect_payload_in_scope(
      store_write.read_access(),
      material_generation_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !info.physical_digest.has_prefix("sha256:") {
    return Err(DigestMismatch)
  }
  let facts : @publication.DeliveryPayloadFacts = {
    store_authority_cid: self.authority_cid,
    material_generation_cid,
    logical_result_cid: info.logical_relation_cid,
    result_schema_cid: info.result_schema_cid,
    ordering_evidence_cid: info.ordering_evidence_cid,
    codec_contract_cid: info.durable_codec_cid,
    result_fields: fields.copy(),
    result_schema_wire: schema_wire,
    row_count: info.row_count,
    byte_count: info.generation.size,
    physical_sha256: info.physical_digest[7:].to_owned(),
  }
  match
    delivery_issuance(
      @publication.validate_delivery_payload_binding(
        index, manifest, attempt, binding, facts, max_wire_bytes, max_nodes, max_depth,
      ),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if evidence is None {
    for contract in [index, manifest, grant, retention, binding, attempt] {
      match put_publication_contract(store_write, contract) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    match
      claim_result_read_grant_use(
        store_write, grant, attempt, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match claim_delivery_attempt(store_write, attempt_id, attempt) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let streaming = match
    delivery_issuance(
      @publication.issue_delivery_start_record(
        attempt, requested_at, max_wire_bytes, max_nodes, max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let metadata = match evidence {
    None => append_initial_delivery_record(store_write, attempt, streaming)
    Some(original) =>
      self.commit_first_delivery_metadata(
        store_write, original, index, grant, attempt_id, attempt, streaming, max_wire_bytes,
        max_nodes, max_depth,
      )
  }
  metadata.map(revision => (attempt, streaming, revision))
}

///|
pub fn ResultDelivery::observed_text_row_nodes(self : Self) -> Int32? {
  guard self.source.source.read_workspace is Some(workspace) &&
    workspace.budget is ObservedText(limits, _) else {
    return None
  }
  Some(limits.max_nodes)
}

///|
pub fn ResultDelivery::attempt_cid(self : ResultDelivery) -> String {
  @publication.publication_contract_identity(self.attempt)
}

///|
pub fn ResultDelivery::next(
  self : ResultDelivery,
  max_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  if self.closed || self.succeeded is Some(_) {
    return Err(Closed)
  }
  self.source.next(max_bytes)
}

///|
pub fn ResultDelivery::confirm_chunk(
  self : ResultDelivery,
) -> Result[Int64, NativePublicationStoreIssue] {
  if self.closed || self.succeeded is Some(_) {
    return Err(Closed)
  }
  self.source.confirm_chunk()
}

///|
pub fn ResultDelivery::confirm_sink_finished(
  self : ResultDelivery,
  observed_at : String,
) -> Result[NativeResultDeliverySuccess, NativePublicationStoreIssue] {
  self.store
  .with_write(fn(store_write) {
    self.confirm_sink_finished_in_scope(store_write, observed_at)
  })
  .map(returned => {
    let (value, revision) = returned
    if self.store.canonical_publication {
      self.record_revision = revision
      self.succeeded = Some(value)
      self.closed = true
    }
    value
  })
}

///|
fn ResultDelivery::confirm_sink_finished_in_scope(
  self : ResultDelivery,
  store_write : @sqlite.NativeStoreWrite,
  observed_at : String,
) -> Result[(NativeResultDeliverySuccess, Int64), NativePublicationStoreIssue] {
  match self.succeeded {
    Some(value) => return Ok((value, self.record_revision))
    None => ()
  }
  if self.terminal_original is Some(original) &&
    original.proposal.receipt is None {
    return Err(original.refusal())
  }
  if self.closed {
    return Err(Closed)
  }
  match require_store_open(self.store) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let summary = match self.source_summary {
    Some(value) => value
    None => {
      let value = match self.source.confirm_sink_finished_in_scope() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self.source_summary = Some(value)
      value
    }
  }
  if !@publication.result_read_grant_allows_bytes(self.grant, summary.bytes) {
    return Err(DeliveryLimit)
  }
  if self.terminal_observed_at.is_empty() {
    self.terminal_observed_at = observed_at
  }
  if !summary.delivery_digest.has_prefix("sha256:") {
    return Err(DigestMismatch)
  }
  let delivered_sha256 = summary.delivery_digest[7:].to_owned()
  let (receipt, succeeded) = match
    delivery_issuance(
      @publication.prepare_result_delivery_success(
        self.index,
        self.manifest,
        self.grant,
        self.attempt,
        self.streaming,
        summary.bytes,
        delivered_sha256,
        self.terminal_observed_at,
        self.max_wire_bytes,
        self.max_nodes,
        self.max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let terminal_revision = if self.store.canonical_publication {
    self.commit_canonical_terminal_delivery(
      store_write,
      succeeded,
      Some(receipt),
    )
  } else {
    put_publication_contract(store_write, receipt).bind(_ => {
      append_next_delivery_record(
        store_write,
        self.attempt,
        self.record_revision,
        succeeded,
      )
    })
  }
  let revision = match terminal_revision {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let result : NativeResultDeliverySuccess = {
    delivery_attempt_cid: @publication.publication_contract_identity(
      self.attempt,
    ),
    delivery_record_cid: @publication.publication_contract_identity(succeeded),
    result_delivery_receipt_cid: @publication.publication_contract_identity(
      receipt,
    ),
    confirmed_bytes: summary.bytes,
    delivered_sha256,
    recovered_commit: self.terminal_original.bind(original => {
      original.commit_failure
    }),
  }
  if !self.store.canonical_publication {
    self.record_revision = revision
    self.succeeded = Some(result)
    self.closed = true
  }
  Ok((result, revision))
}

///|
/// Terminate a failed or cancelled attempt after reporting the sink-confirmed
/// prefix of the one outstanding chunk, if any. The payload reader is stopped
/// before the terminal record is committed, while a durability failure keeps
/// this session retryable without reading or sending more payload.
pub fn ResultDelivery::terminate(
  self : ResultDelivery,
  confirmed_prefix_bytes : Int32?,
  cancellation_observed : Bool,
  exposure : String,
  possible_unconfirmed_max_bytes : Int32?,
  failure_cid : String?,
  observed_at : String,
) -> Result[NativeResultDeliveryFailure, NativePublicationStoreIssue] {
  self.store
  .with_write(fn(store_write) {
    self.terminate_in_scope(
      store_write,
      confirmed_prefix_bytes~,
      cancellation_observed~,
      exposure~,
      possible_unconfirmed_max_bytes~,
      failure_cid~,
      observed_at~,
    )
  })
  .map(returned => {
    let (value, revision) = returned
    if self.store.canonical_publication {
      self.record_revision = revision
      self.closed = true
    }
    value
  })
}

///|
fn ResultDelivery::terminate_in_scope(
  self : ResultDelivery,
  store_write : @sqlite.NativeStoreWrite,
  confirmed_prefix_bytes~ : Int32?,
  cancellation_observed~ : Bool,
  exposure~ : String,
  possible_unconfirmed_max_bytes~ : Int32?,
  failure_cid~ : String?,
  observed_at~ : String,
) -> Result[(NativeResultDeliveryFailure, Int64), NativePublicationStoreIssue] {
  if self.terminal_original is Some(original) &&
    original.proposal.receipt is Some(_) {
    return Err(original.refusal())
  }
  if self.succeeded is Some(_) || self.closed {
    return Err(Closed)
  }
  match require_store_open(self.store) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let confirmed = match self.failure_confirmed {
    Some(value) => value
    None => {
      let value = match confirmed_prefix_bytes {
        Some(prefix) =>
          match self.source.fail_chunk_in_scope(prefix) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        None =>
          match self.source.fail_in_scope() {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
      }
      self.failure_confirmed = Some(value)
      value
    }
  }
  if self.terminal_observed_at.is_empty() {
    self.terminal_observed_at = observed_at
  }
  let action = @publication.prepare_delivery_failure_terminal(
    cancellation_observed,
  )
  let state = @publication.delivery_failure_terminal_state(action)
  let terminal = match
    delivery_issuance(
      @publication.issue_delivery_record(
        self.attempt,
        Some(self.streaming),
        state,
        confirmed,
        exposure,
        possible_unconfirmed_max_bytes.map(value => value.to_int64()),
        None,
        None,
        failure_cid,
        self.terminal_observed_at,
        [],
        self.max_wire_bytes,
        self.max_nodes,
        self.max_depth,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let terminal_revision = if self.store.canonical_publication {
    self.commit_canonical_terminal_delivery(store_write, terminal, None)
  } else {
    append_next_delivery_record(
      store_write,
      self.attempt,
      self.record_revision,
      terminal,
    )
  }
  let revision = match terminal_revision {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !self.store.canonical_publication {
    self.record_revision = revision
    self.closed = true
  }
  Ok(
    (
      {
        delivery_attempt_cid: @publication.publication_contract_identity(
          self.attempt,
        ),
        delivery_record_cid: @publication.publication_contract_identity(
          terminal,
        ),
        confirmed_bytes: confirmed,
        state,
      },
      revision,
    ),
  )
}

///|
pub fn ResultDelivery::close(
  self : ResultDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.store.with_write(
    fn(_) { self.close_in_scope() },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn ResultDelivery::close_in_scope(
  self : ResultDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(())
  }
  if self.terminal_original is Some(original) && original.lookup is Some(lookup) {
    match lookup.retry_cleanup() {
      Ok(_) => original.lookup = None
      Err(issue) => return Err(Database(issue))
    }
  }
  match self.source.close_in_scope() {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
fn read_result_delivery_attempt(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  attempt_id : String,
) -> Result[@publication.PublicationContract?, NativePublicationStoreIssue] {
  let observed = if store.canonical_publication {
    @run_host.read_client_publication_attempt_pointer(
      target => store.read_publication_point(store_read, target),
      attempt_id,
      StateCollision,
    )
  } else {
    match
      store_read.read("delivery_attempt", delivery_attempt_key(attempt_id)) {
      Ok(row) =>
        try @utf8.decode(row.body) catch {
          _ => Err(StateCollision)
        } noraise {
          cid => Ok(Some(cid))
        }
      Err(@sqlite.NotFound) => Ok(None)
      Err(issue) => Err(Database(issue))
    }
  }
  observed.bind(cid => {
    match cid {
      None => Ok(None)
      Some(cid) =>
        load_publication_contract(store_read, store, "delivery_attempt", cid).map(value => {
            Some(value)
          },
        )
    }
  })
}

///|
fn read_result_delivery_records(
  store_read : @sqlite.NativeStoreRead,
  store : Store,
  attempt : @publication.PublicationContract,
) -> Result[
  (@publication.PublicationContract?, @publication.PublicationContract?),
  NativePublicationStoreIssue,
] {
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let head = match
    store_read.read(
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      attempt_cid,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok((None, None))
    Err(issue) => return Err(Database(issue))
  }
  if store.canonical_publication {
    let original : @run_host.ClientJournalPhysicalRow = {
      key: attempt_cid,
      revision: head.revision,
      body: head.body,
    }
    return match
      @run_host.observe_client_publication_delivery_record(
        attempt,
        original,
        store.max_record_bytes,
        store.max_record_bytes,
        64,
        (namespace_name, key, maximum) => {
          match
            read_publication_bounded_row(
              store_read,
              namespace_name,
              key,
              maximum.to_int64(),
            ) {
            Ok(row) =>
              Ok(Some({ key, revision: row.revision, body: row.body, }))
            Err(@sqlite.NotFound) => Ok(None)
            Err(issue) => Err(issue)
          }
        },
        require_streaming_original=true,
      ) {
      Ok((record, receipt)) => Ok((Some(record), receipt))
      Err(Read(issue)) => Err(Database(issue))
      Err(MissingReceipt) => Err(Database(@sqlite.NotFound))
      Err(MissingRecord | ChangedOriginal | Contract(_)) => Err(StateCollision)
      Err(Issuance(issue)) => Err(DeliveryIssuance(issue))
    }
  }
  let wire = @utf8.decode(head.body) catch { _ => return Err(StateCollision) }
  let record = match
    @publication.admit_publication_contract(
      "delivery_record",
      wire,
      store.max_record_bytes,
      store.max_record_bytes,
      64,
    ) {
    Ok(value) => value
    Err(_) => return Err(StateCollision)
  }
  let projection = match
    delivery_issuance(@publication.project_delivery_record(record)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if projection.delivery_attempt_cid != attempt_cid {
    return Err(StateCollision)
  }
  let receipt = match projection.result_delivery_receipt_cid {
    Some(cid) => {
      let receipt = match
        load_publication_contract(
          store_read, store, "result_delivery_receipt", cid,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match
        delivery_issuance(
          @publication.validate_delivery_success_evidence(
            attempt, receipt, record,
          ),
        ) {
        Ok(_) => Some(receipt)
        Err(issue) => return Err(issue)
      }
    }
    None => None
  }
  Ok((Some(record), receipt))
}

///|
/// Metadata only, under the caller's separately established current authority.
/// Missing attempt mapping and retained attempt without a record are distinct.
/// Expired/deleted payload is never opened, and no grant use is claimed here.
/// The canonical profile observes all delivery rows in one original snapshot.
pub fn NativePublicationRead::lookup_result_delivery(
  read : NativePublicationRead,
  scope : @publication.DeliveryAttemptLookupScope,
) -> Result[NativeResultDeliveryLookup?, NativePublicationStoreIssue] {
  guard read.live else { return Err(InvalidConfiguration) }
  let self = read.store
  let store_read = read.rows
  if self.canonical_publication {
    self.with_canonical_publication_snapshot(() => {
      self.lookup_result_delivery_in_scope(store_read, scope)
    })
  } else {
    self.lookup_result_delivery_in_scope(store_read, scope)
  }
}

///|
fn Store::lookup_result_delivery_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  scope : @publication.DeliveryAttemptLookupScope,
) -> Result[NativeResultDeliveryLookup?, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let attempt = match
    read_result_delivery_attempt(store_read, self, scope.attempt_id) {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let grant_cid = match
    delivery_issuance(@publication.delivery_attempt_read_grant_cid(attempt)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let grant = match
    load_publication_contract(store_read, self, "result_read_grant", grant_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    delivery_issuance(
      @publication.delivery_attempt_lookup_matches_scope(attempt, grant, scope),
    ) {
    Ok(true) => ()
    Ok(false) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let (record, receipt) = match
    read_result_delivery_records(store_read, self, attempt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(Some({ attempt, record, host_release_receipt: receipt, }))
}

///|
fn Store::read_result_delivery_grant(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  attempt : @publication.PublicationContract,
) -> Result[@publication.PublicationContract, NativePublicationStoreIssue] {
  delivery_issuance(@publication.delivery_attempt_read_grant_cid(attempt)).bind(cid => {
      load_publication_contract(store_read, self, "result_read_grant", cid)
    },
  )
}

///|
/// Borrow the already-open saved Result snapshot. The existing delivery
/// readers provide the original grant and terminal rows to the common driver.
pub fn Store::read_saved_result_attempt_in_original(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  scope : @publication.DeliveryAttemptLookupScope,
) -> Result[@run_host.ClientSavedResultAttemptRead, NativePublicationStoreIssue] {
  read_result_delivery_attempt(store_read, self, scope.attempt_id).bind(observed => {
    guard observed is Some(attempt) else { return Ok(FreshSavedResult) }
    self
    .read_result_delivery_grant(store_read, attempt)
    .bind(grant => {
      delivery_issuance(
        @publication.delivery_attempt_lookup_matches_scope(
          attempt, grant, scope,
        ),
      ).bind(matches => {
        if !matches {
          return Err(StateCollision)
        }
        read_result_delivery_records(store_read, self, attempt).map(original => {
          let (record, receipt) = original
          @run_host.ClientSavedResultAttemptRead::RetainedSavedResult(
            attempt, grant, record, receipt,
          )
        })
      })
    })
  })
}

///|
/// Reconcile the latest durable terminal or unresolved fact for one delivery
/// occurrence after a process restart. This does not authorize a new delivery
/// or imply that its source material remains available.
pub fn Store::inspect_result_delivery(
  self : Store,
  attempt_id : String,
) -> Result[NativeResultDeliveryStatus, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) {
    if self.canonical_publication {
      self.with_canonical_publication_snapshot(() => {
        self.inspect_result_delivery_in_scope(store_read, attempt_id)
      })
    } else {
      self.inspect_result_delivery_in_scope(store_read, attempt_id)
    }
  })
}

///|
fn Store::inspect_result_delivery_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  attempt_id : String,
) -> Result[NativeResultDeliveryStatus, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let attempt = match
    read_result_delivery_attempt(store_read, self, attempt_id) {
    Ok(Some(value)) => value
    Ok(None) => return Err(Database(@sqlite.NotFound))
    Err(issue) => return Err(issue)
  }
  let (record, _) = match
    read_result_delivery_records(store_read, self, attempt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard record is Some(record) else { return Err(Database(@sqlite.NotFound)) }
  let projection = match
    delivery_issuance(@publication.project_delivery_record(record)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    delivery_attempt_cid: @publication.publication_contract_identity(attempt),
    delivery_record_cid: @publication.publication_contract_identity(record),
    state: projection.state,
    confirmed_bytes: projection.confirmed_byte_count,
    delivered_sha256: projection.delivered_sha256,
    result_delivery_receipt_cid: projection.result_delivery_receipt_cid,
  })
}

///|
pub fn Store::reclaim_payload(
  self : Store,
  material_generation_cid : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_write(
    fn(store_write) {
      self.reclaim_payload_in_scope(store_write, material_generation_cid)
    },
    cleanup_work=true,
  )
}

///|
/// Retire a private Transfer payload only if the original request still owns
/// its exact generation. Named Result staging belongs to the Publisher.
pub fn Store::reclaim_private_payload_request(
  self : Self,
  request : @payload.PublicationPayloadRequest,
) -> Result[Unit, NativePublicationStoreIssue] {
  if @payload.publication_payload_request_store_authority(request) !=
    self.authority_cid {
    return Err(StateCollision)
  }
  let key = record_key(request)
  self.with_write(
    write => {
      let read = write.read_access()
      match read.read_with_body_limit(RESULT_STAGING_NAMESPACE, key, 1024L) {
        Ok(_) => return Err(ExistingPayload)
        Err(@sqlite.NotFound) => ()
        Err(issue) => return Err(Database(issue))
      }
      match self.acquire_payload_cleanup_in_scope(read, request) {
        Ok(owner) => owner.retry_in_scope(write).map(_ => ())
        Err(Database(@sqlite.NotFound)) => Ok(())
        Err(issue) => Err(issue)
      }
    },
    cleanup_work=true,
  )
}

///|
fn Store::reclaim_payload_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  material_generation_cid : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  match
    store_write
    .read_access()
    .read_with_body_limit(
      RESULT_STAGING_NAMESPACE,
      material_generation_cid,
      1024L,
    ) {
    Ok(row) => {
      if row.revision == 1L {
        return Err(ExistingPayload)
      }
      let staging = match
        read_result_staging_record(material_generation_cid, row) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      return self
        .recover_result_staging_row(store_write, staging, row)
        .map(_ => ())
    }
    Err(@sqlite.NotFound) => ()
    Err(issue) => return Err(Database(issue))
  }
  let record = match
    load_record(store_write.read_access(), material_generation_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  reclaim_record(store_write, self, record)
}

///|
pub fn Store::recover(
  self : Store,
) -> Result[NativePublicationRecovery, NativePublicationStoreIssue] {
  if self.preserve_abandoned_results ||
    self.deferred_publication_close ||
    self.has_shared_writer_loan() {
    return Err(InvalidConfiguration)
  }
  self.with_write(
    fn(store_write) { self.recover_in_scope(store_write) },
    cleanup_work=true,
  )
}

///|
fn Store::recover_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  retain_other_seals~ : Bool = false,
  recover_private_results~ : Bool = true,
) -> Result[NativePublicationRecovery, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if !self.active_writers.is_empty() || !self.active_readers.is_empty() {
    return Err(CleanupPending)
  }
  if self.return_pending_writers(store_write) is Err(issue) {
    return Err(issue)
  }
  let mut reclaimed = match
    self.recover_result_staging(store_write, retain_other_seals~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut cursor = ""
  let mut retained = match recover_captured_content_records(store_write, self) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let store_read = store_write.read_access()
  if recover_private_results {
    match recover_private_effect_results(self, store_write, None) {
      Ok(value) => reclaimed += value
      Err(issue) => return Err(issue)
    }
  }
  while true {
    let entry = match
      store_read.scan_after(@payload.PUBLICATION_PAYLOAD_NAMESPACE, cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Database(issue))
    }
    cursor = entry.key
    let durable = match
      admit_observed_payload_record(entry.key, entry.revision, entry.body) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if @payload.publication_payload_request_store_authority(
        @payload.durable_publication_payload_record_request(durable),
      ) !=
      self.authority_cid {
      return Err(StateCollision)
    }
    let record = match
      protocol(@payload.restore_durable_publication_payload_record(durable)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match @payload.publication_payload_record_state(record) {
      @payload.Sealed => {
        // The Store still owns its exclusive operation. This row was just
        // admitted and restored; verify its allocation and physical generation.
        match self.verify_sealed_payload(store_read, record) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        retained += 1
      }
      @payload.Reclaimed =>
        match
          database(
            store_write.release_capacity(
              "publication_payload",
              entry.key,
              @payload.publication_payload_request_max_bytes(
                @payload.publication_payload_record_request(record),
              ),
              1L,
            ),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      _ => {
        match reclaim_record(store_write, self, record) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        reclaimed += 1
      }
    }
  }
  Ok({ retained, reclaimed, })
}

///|
pub fn Store::capacity_usage(
  self : Store,
) -> Result[@sqlite.NativeCapacityUsage, NativePublicationStoreIssue] {
  self.with_read(fn(store_read) { self.capacity_usage_in_scope(store_read) })
}

///|
fn Store::capacity_usage_in_scope(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
) -> Result[@sqlite.NativeCapacityUsage, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let payload_usage = () => {
    database(store_read.capacity_usage("publication_payload"))
  }
  if !self.uses_combined_publication() {
    return payload_usage()
  }
  let read = () => {
    payload_usage().bind(payload => {
      let mut total = payload
      for
        namespace_name in @run_host.client_store_capacity_peers(
          "publication_payload",
        ) {
        let peer = match database(store_read.capacity_usage(namespace_name)) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let maximum = 9223372036854775807L
        if total.reserved_bytes > maximum - peer.reserved_bytes ||
          total.reserved_objects > maximum - peer.reserved_objects {
          return Err(Database(@sqlite.CapacityExceeded))
        }
        total = {
          reserved_bytes: total.reserved_bytes + peer.reserved_bytes,
          reserved_objects: total.reserved_objects + peer.reserved_objects,
        }
      }
      Ok(total)
    })
  }
  match self.database.transaction_state() {
    Ok(@sqlite.NoActiveSqliteTransaction) =>
      self.with_canonical_publication_snapshot(read)
    Ok(@sqlite.ActiveSqliteTransaction) => read()
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::has_shared_writer_loan(self : Self) -> Bool {
  self.writer_loan is Some(loan) && loan.stores > 1
}

///|
fn Store::return_pending_writers(
  self : Self,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  for key in self.pending_writers.keys().to_array() {
    if retry_pending_writer(store_write, self, key) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
pub fn Store::close(
  self : Store,
  recover_private_results~ : Bool = true,
  return_writer_to~ : NativePublicationStoreEntrance? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  if self.pending_result_delivery is Some(_) {
    // The retained child has its own close/return ACK before parent cleanup.
    return Err(CleanupPending)
  }
  if self.operation_body_active {
    return Err(CleanupPending)
  }
  if self.operation_return_pending {
    guard self.operation_original is Some(original) else {
      return Err(CleanupPending)
    }
    // Retry only this same return. No Store body, SQL, open or replacement is
    // replayed while its acknowledgement remains uncertain.
    match original.leave_store() {
      Err(issue) => {
        if self.closed || return_writer_to is Some(_) {
          return Err(OperationRouting(self.operation_return_primary, issue))
        }
        // A failed NORMAL return cannot pass C's ordinary leave fence. Only
        // the existing same-original tag4 recovery can acknowledge that old
        // flight and establish cleanup Read; it never resumes business.
        let prior = self.operation_return_primary
        let store_write = match
          self.database.enter_store_operation(Some(original), final_close=true) {
          Err(cleanup) => return Err(OperationRouting(prior, cleanup))
          Ok(access) => access
        }
        self.operation_body_active = true
        let result = self
          .close_in_scope(store_write)
          .map_err(cleanup => OperationCleanup(prior, cleanup))
        self.operation_body_active = false
        return self.complete_original_return(
          original,
          result,
          prior_primary=prior,
        )
      }
      Ok(_) => {
        self.operation_return_pending = false
        self.operation_return_primary = None
        if self.closed {
          return Ok(true)
        }
      }
    }
  }
  if self.pending_payload_verification is Some(_) {
    match
      self.with_write(
        fn(_) { self.finish_payload_verification_cleanup() },
        physical_cleanup=true,
        cleanup_work=true,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if self.saved_result_material is Some(_) {
    match
      self.with_write(
        fn(_) { self.close_saved_result_material_in_scope() },
        cleanup_work=true,
        physical_cleanup=true,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  // A rejected close must not spend the original Read while an existing
  // writer or reader still needs that same normal operation to finish.
  if self.closed {
    return Ok(false)
  }
  if !self.active_writers.is_empty() || !self.active_readers.is_empty() {
    return Err(CleanupPending)
  }
  self.with_write(
    fn(store_write) {
      self.close_in_scope(
        store_write,
        recover_private_results~,
        return_writer_to~,
      )
    },
    cleanup_work=true,
    final_close=true,
    physical_cleanup=true,
  )
}

///|
fn Store::close_in_scope(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  recover_private_results~ : Bool = true,
  return_writer_to~ : NativePublicationStoreEntrance? = None,
) -> Result[Bool, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(false)
  }
  if return_writer_to is Some(target) {
    guard !self.retiring &&
      self.writer_entrance is Some(original) &&
      physical_equal(original, target) &&
      target.held is None &&
      self.lock is Some(_) &&
      self.writer_loan is None else {
      return Err(StateCollision)
    }
  }
  if self.close_saved_result_material_in_scope() is Err(issue) {
    return Err(issue)
  }
  if self.retire_saved_result_lookup() is Err(issue) {
    return Err(issue)
  }
  match self.finish_payload_verification_cleanup() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if !self.active_writers.is_empty() || !self.active_readers.is_empty() {
    return Err(CleanupPending)
  }
  if !self.retiring {
    let fenced = self.database.transaction_fenced()
    if self.payload_admission_failure is Some(_) {
      if !self.pending_allocations.is_empty() {
        return Err(CleanupPending)
      }
      for _, pending in self.pending_writers {
        if !pending.stopped {
          match filesystem(pending.physical.cancel()) {
            Ok(_) => pending.stopped = true
            Err(issue) => return Err(issue)
          }
        }
      }
    } else if self.deferred_publication_close {
      // This Store still holds the original connection under its cleanup
      // scope. Stop a fenced transaction before returning the loan. Durable
      // staging and the outcome of COMMIT remain for reconciliation.
      if fenced {
        if self.database.rollback_journal_write() is Err(_) {
          return Err(CleanupPending)
        }
      } else if !(self.database.transaction_state()
        is Ok(@sqlite.NoActiveSqliteTransaction)) {
        return Err(CleanupPending)
      }
    } else if self.borrowed_journal_root is Some(_) && fenced {
      // The original Host still owns this fenced connection. Try to stop the
      // write once under the Store's cleanup scope. If SQLite refuses, the
      // Host closes the same connection with its transaction still fenced.
      let _ = self.database.rollback_journal_write()
    } else if self.has_shared_writer_loan() {
      // Another live Store still owns its private staging.
      if self.return_pending_writers(store_write) is Err(issue) {
        return Err(issue)
      }
    } else if !self.preserve_abandoned_results {
      match
        self.recover_in_scope(
          store_write,
          retain_other_seals=true,
          recover_private_results~,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    }
    self.retiring = true
  }
  // Each original Owner is idempotent after its own ACK. On a later failure,
  // keep this Store and skip recovery/new I/O against an already closed DB.
  if self.borrowed_journal_root is None {
    match self.database.close_checked() {
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
  }
  if self.writer_loan is Some(loan) {
    if loan.stores == 1 &&
      loan.custody is AdvisoryWriter(lock) &&
      lock.close_checked() is Err(issue) {
      return Err(Filesystem(issue))
    }
    loan.stores -= 1
    self.writer_loan = None
    self.lock = None
  } else if return_writer_to is None && self.lock is Some(lock) {
    if lock.close_checked() is Err(issue) {
      return Err(Filesystem(issue))
    }
  }
  match self.root.close() {
    Ok(_) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  // An approved continuation keeps the exact writer across Store scopes.
  // Only return it after this Store has finished all fallible cleanup.
  if return_writer_to is Some(target) {
    target.held = self.lock
    self.lock = None
  }
  self.closed = true
  Ok(true)
}

///|
fn Store::close_saved_result_material_in_scope(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.saved_result_material is Some(source) else { return Ok(()) }
  source.close_in_scope().map(_ => self.saved_result_material = None)
}

///|
/// The existing physical journal's identity, not a read/write grant. Retain it
/// with the original Run so a same-authority empty replacement Store cannot
/// turn lost publication history into proof of non-publication. File length is
/// excluded; the journal grows without replacing its original ownership.
pub fn Store::custody_location(
  self : Store,
) -> Result[(String, UInt64, UInt64), NativePublicationStoreIssue] {
  Ok(
    (
      self.authority_cid,
      self.journal_identity.device,
      self.journal_identity.inode,
    ),
  )
}

///|
/// Retained immutable DATA may be reused only within the caller's existing
/// validated operation. This checks the actual Store and idle Database route;
/// it grants no authority, enters no scope and acknowledges no child or return.
/// Active payload readers retain their own separate custody and may stay live.
pub fn Store::retained_data_current(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  native_publication_result_timing_count(PUBLICATION_STORE_CURRENT_COUNT)
  self
  .require_retained_data_owner()
  .bind(_ => {
    self.database.retained_data_current().map_err(issue => Database(issue))
  })
}

///|
/// The publication fence already holds the original Journal Write. Check its
/// Store association without asking the in-use SQLite route to be idle.
pub fn Store::journal_publication_current(
  self : Store,
  database : @sqlite.Database,
) -> Result[Unit, NativePublicationStoreIssue] {
  self
  .require_retained_data_owner()
  .bind(_ => {
    guard self.operation_original is Some(bridge) &&
      self.owns_original_journal_loan(database, bridge) else {
      return Err(InvalidConfiguration)
    }
    Ok(())
  })
}

///|
fn Store::owns_original_journal_loan(
  self : Store,
  database : @sqlite.Database,
  bridge : @sqlite.NativeStoreOperationOriginal,
) -> Bool {
  self.borrowed_journal_root is Some(_) &&
  physical_equal(self.database, database) &&
  self.matches_original_operation(bridge) &&
  bridge.pending_scope() is Ok(true)
}

///|
fn Store::require_retained_data_owner(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring ||
    self.operation_body_active ||
    self.operation_return_pending ||
    self.pending_result_delivery is Some(_) ||
    self.pending_payload_verification is Some(_) {
    return Err(CleanupPending)
  }
  Ok(())
}

///|
/// Same original association only. This metadata supplies no current scope,
/// authority, physical grant or ACK; the consumer retains its original fences.
pub fn Store::matches_original_operation(
  self : Store,
  original : @sqlite.NativeStoreOperationOriginal,
) -> Bool {
  match self.operation_original {
    Some(owned) =>
      physical_equal(owned, original) &&
      self.database.matches_original_store_operation(original)
    None => false
  }
}

///|
/// The admitted physical record boundary of this selected Store.
pub fn Store::publication_record_byte_limit(self : Store) -> Int32? {
  Some(self.max_record_bytes)
}
