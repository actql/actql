///|
enum Database {
  Legacy(LegacyDatabase)
  Pinned(PinnedJournal)
}

///|
/// Observe the original provider handle without opening a Database or
/// entering its transaction. Fixed Journals never carry a legacy handle.
pub fn Database::legacy_sqlite_original(
  self : Database,
) -> @legacy_handle.LegacyDatabase? {
  match self {
    Legacy(legacy) => legacy_sqlite_original(legacy)
    Pinned(_) => None
  }
}

///|
pub fn Database::journal_durability(
  self : Database,
) -> @host.ClientJournalDurability {
  match self {
    Legacy(_) => Durable
    Pinned(journal) => journal.connection.durability
  }
}

///|
priv struct PinnedJournal {
  connection : NativeLocalJournalConnection
  max_body_bytes : Int64
  mut fenced : Bool
  mut mutation_attempt : Int64
  mut acknowledged_epoch_updates : Int64?
  mut lookup_active : Bool
  mut store_original : NativeStoreOperationOriginal?
}

///|
/// Bind the selected Local Journal connection to one immutable Database
/// identity shared by the original Journal and publication Store.
pub fn use_pinned_local_journal(
  connection : NativeLocalJournalConnection,
  max_body_bytes : Int64,
) -> Database {
  Pinned({
    connection,
    max_body_bytes,
    fenced: false,
    mutation_attempt: 0L,
    acknowledged_epoch_updates: None,
    lookup_active: false,
    store_original: None,
  })
}

///|
fn PinnedJournal::transaction_step(
  self : PinnedJournal,
  step : NativeSqliteTransactionStep,
) -> NativeSqliteTransactionObservation {
  if self.fenced && !(step is Rollback) {
    return {
      result: Err({
        step,
        reply: SqlNotIssued,
        issue: Physical("Local Journal transaction is fenced"),
      }),
      state: Some(
        (self.connection.transaction_active)().map(active => {
          if active {
            ActiveSqliteTransaction
          } else {
            NoActiveSqliteTransaction
          }
        }),
      ),
    }
  }
  let selected : @host.ClientJournalPhysicalTransactionStep = match step {
    BeginDeferred => BeginDeferred
    BeginImmediate => BeginImmediate
    Commit => Commit
    Rollback => Rollback
  }
  let observed = (self.connection.transaction_step)(selected)
  {
    result: observed.result.map_err(failure => {
      let reply : NativeSqliteTransactionReply = match failure.reply {
        @host.StepNotIssued => SqlNotIssued
        @host.StepRejected(primary, extended) =>
          SqlRejected({ primary, extended, })
        @host.StepReplyLost => SqlReplyLost
        @host.StepConfirmed => SqlConfirmed
      }
      { step, reply, issue: failure.cause, }
    }),
    state: observed.state.map(state => {
      state.map(value => {
        match value {
          @host.ActiveTransaction => ActiveSqliteTransaction
          @host.NoActiveTransaction => NoActiveSqliteTransaction
        }
      })
    }),
  }
}

///|
fn PinnedJournal::note_mutation_attempt(self : PinnedJournal) -> Unit {
  if self.mutation_attempt < 9223372036854775807L {
    self.mutation_attempt += 1L
  }
}

///|
pub fn Database::uses_pinned_local_journal(self : Database) -> Bool {
  self is Pinned(_)
}

///|
pub fn Database::original_transaction_fenced(self : Database) -> Bool {
  match self {
    Pinned(journal) => journal.fenced
    Legacy(legacy) => legacy_original_transaction_fenced(legacy)
  }
}

///|
fn valid_name(bytes : Bytes) -> Bool {
  bytes.length() > 0 && bytes.length() <= 512
}

///|
/// Failure leaves the physical owner intact. A retry never reopens SQLite or
/// repeats inspection/initialization; success is idempotent.
pub fn Database::close_checked(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.lookup_active else { return Err(Busy) }
    return (journal.connection.close)().map(_ => journal.store_original = None)
  }
  self.legacy_close_checked()
}

///|
/// The signed SQLite data_version and physical DML attempt observed inside the
/// same transaction. The second scalar certifies no durable outcome.
/// The caller owns the original transaction and the ordering of this access.
pub fn Database::read_data_version(
  self : Database,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.data_version)().map(version => {
      (version.to_int64(), journal.mutation_attempt)
    })
  }
  self.legacy_read_data_version()
}

///|
/// Version for admitted Effect data, separate from the epoch's own custody.
/// Only acknowledged epoch watermark CAS operations on this handle are
/// independent of the Effect rows. Foreign writes, uncertain attempts and
/// saturation still force the caller to revalidate the Effect data.
pub fn Database::read_effect_data_version(
  self : Database,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  guard self is Pinned(journal) else { return self.read_data_version() }
  self
  .read_data_version()
  .map(value => {
    let (version, attempt) = value
    if attempt == 9223372036854775807L {
      value
    } else {
      (version, attempt - journal.acknowledged_epoch_updates.unwrap_or(0L))
    }
  })
}

///|
/// Share an adapter's uncertain transaction outcome with other adapters on
/// this same physical handle. This does not classify the durable outcome or
/// authorize a replacement connection. There is no in-place fence reset.
pub fn Database::fence_transactions(self : Database) -> Unit {
  if self is Pinned(journal) {
    journal.fenced = true
    return
  }
  self.legacy_fence_transactions()
}

///|
pub fn Database::transaction_fenced(self : Database) -> Bool {
  if self is Pinned(journal) {
    return journal.fenced
  }
  self.legacy_transaction_fenced()
}

///|
/// Start a deferred physical snapshot on this same connection, without a
/// write or COMMIT. The caller must explicitly stop the original transaction.
pub fn Database::begin_deferred(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(BeginDeferred).map_err(failure => failure.issue)
}

///|
/// Begin one physical SQLite transaction for an adapter operation that must
/// install several already prepared records atomically.
pub fn Database::begin_immediate(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(BeginImmediate).map_err(failure => failure.issue)
}

///|
/// Commit the current physical transaction. Application state must still be
/// committed separately by the portable owner after this succeeds.
pub fn Database::commit(self : Database) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(Commit).map_err(failure => failure.issue)
}

///|
/// Roll back the current physical transaction after a failed adapter step.
pub fn Database::rollback(self : Database) -> Result[Unit, NativeSqliteIssue] {
  self.transaction_step(Rollback).map_err(failure => failure.issue)
}

///|
/// Execute a fixed transaction step on this same Database. Keep the original
/// SQLite result across a later routing failure without reading a mutable
/// error code after cleanup or issuing any new SQL.
pub fn Database::transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> Result[Unit, NativeSqliteTransactionFailure] {
  if self is Pinned(journal) {
    return journal.transaction_step(step).result
  }
  self.legacy_transaction_step(step)
}

///|
pub fn Database::observe_transaction_step(
  self : Database,
  step : NativeSqliteTransactionStep,
) -> NativeSqliteTransactionObservation {
  if self is Pinned(journal) {
    return journal.transaction_step(step)
  }
  self.legacy_observe_transaction_step(step)
}

///|
pub fn Database::transaction_state(
  self : Database,
) -> Result[NativeSqliteTransactionState, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return journal.transaction_state()
  }
  self.legacy_transaction_state()
}

///|
fn PinnedJournal::transaction_state(
  self : PinnedJournal,
) -> Result[NativeSqliteTransactionState, NativeSqliteIssue] {
  (self.connection.transaction_active)().map(active => {
    if active {
      ActiveSqliteTransaction
    } else {
      NoActiveSqliteTransaction
    }
  })
}

///|
/// The actual result and any later routing failure remain distinct. Returned
/// values keep their SQL-domain aliases; scope leave is not their retirement.
fn[T] Database::with_original_store_sql(
  self : Database,
  cleanup_allowed : Bool,
  call : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  if self is Pinned(_) {
    return call()
  }
  self.with_legacy_store_sql(cleanup_allowed, call)
}

///|
/// Original association only, including the existing process/thread fence.
/// This neither enters a scope nor proves Library currentness or a close ACK.
pub fn Database::matches_original_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Bool {
  if self is Pinned(journal) {
    return journal.store_original is Some(bound) &&
      physical_equal(bound, original)
  }
  self.legacy_matches_original_store_operation(original)
}

///|
/// Bind the already-open Database once to the same activated original Read
/// operation. This performs no SQL, callback, open, grant or physical ACK.
pub fn Database::bind_original_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.fenced && journal.store_original is None else {
      return Err(OperationRoutingBefore(-1))
    }
    guard (journal.connection.transaction_active)() is Ok(false) else {
      return Err(OperationRoutingBefore(-1))
    }
    journal.store_original = Some(original)
    return Ok(())
  }
  self.legacy_bind_original_store_operation(original)
}

///|
/// Return the exact closed Store's route to the original Journal. An active
/// transaction can return only on a fenced connection that the Journal must
/// close. An outstanding lookup always retains the route.
pub fn Database::return_pinned_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  guard self is Pinned(journal) else { return Err(OperationRoutingBefore(-1)) }
  guard journal.store_original is Some(bound) else { return Ok(()) }
  guard physical_equal(bound, original) &&
    !journal.lookup_active &&
    (journal.fenced || (journal.connection.transaction_active)() is Ok(false)) else {
    return Err(OperationRoutingBefore(-1))
  }
  journal.store_original = None
  Ok(())
}

///|
/// Return the observation Store's route while retaining the Journal for
/// continuation. A fenced Journal may only be released for final close.
pub fn Database::return_borrowed_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.fenced && journal.store_original is Some(_) else {
      return Err(OperationRoutingBefore(-1))
    }
    return self.return_pinned_store_operation(original)
  }
  guard self.matches_original_store_operation(original) else {
    return Err(OperationRoutingBefore(-1))
  }
  original
  .enter_cleanup()
  .bind(_ => {
    let state = self.transaction_state()
    original
    .leave_store()
    .bind(_ => {
      match state {
        Ok(NoActiveSqliteTransaction) =>
          self.legacy_return_borrowed_store_operation(original)
        Ok(ActiveSqliteTransaction) => Err(Busy)
        Err(issue) => Err(issue)
      }
    })
  })
}

///|
/// Cheap original Database/Library and idle-route lifetime only. The caller
/// retains its actual Host/capture and distinct authority checks. This does
/// not enter Read/SQL, invoke a callback, observe rows or acknowledge cleanup.
pub fn Database::retained_data_current(
  self : Database,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard !journal.fenced else { return Err(Busy) }
    return (journal.connection.transaction_active)().bind(active => {
      if active {
        Err(Busy)
      } else {
        Ok(())
      }
    })
  }
  self.legacy_retained_data_current()
}

///|
pub fn Database::close(self : Database) -> Unit {
  if self is Pinned(_) {
    ignore(self.close_checked())
    return
  }
  self.legacy_close()
}
