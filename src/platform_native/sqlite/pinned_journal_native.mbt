///|
priv struct PinnedJournal {
  connection : NativeLocalJournalConnection
  max_body_bytes : Int64
  mut fenced : Bool
  mut mutation_attempt : Int64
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
fn PinnedJournal::observe_header(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalHeader, NativeSqliteIssue] {
  (self.connection.observe_header)(target).bind(header => {
    match header {
      Some(value) => Ok(value)
      None => Err(NotFound)
    }
  })
}

///|
fn PinnedJournal::observe_scan_header(
  self : PinnedJournal,
  scope : String,
  after_key : String,
) -> Result[@host.ClientJournalPhysicalHeader, NativeSqliteIssue] {
  guard valid_name(@utf8.encode(scope)) &&
    @utf8.encode(after_key).length() <= 512 else {
    return Err(InvalidName)
  }
  self.observe_header(
    @host.ReadAfter({ namespace_name: scope, key: after_key, }),
  )
}

///|
fn PinnedJournal::read_body(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
  limit : Int64?,
) -> Result[@host.ClientJournalPhysicalRow, NativeSqliteIssue] {
  let maximum = self.max_body_bytes.min(limit.unwrap_or(self.max_body_bytes))
  (self.connection.read_row)(target, maximum, limit is None).bind(observed => {
    match observed {
      Some(row) => Ok(row)
      None => Err(NotFound)
    }
  })
}

///|
fn PinnedJournal::read_original(
  self : PinnedJournal,
  target : @host.ClientJournalPhysicalReadTarget,
  original : @host.ClientJournalPhysicalHeader,
) -> Result[@host.ClientJournalPhysicalRow, NativeSqliteIssue] {
  (self.connection.read_exact_body)(target, original)
}

///|
fn[T] Database::with_pinned_capacity_write(
  self : Database,
  journal : PinnedJournal,
  caller_transaction : Bool,
  change : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  if journal.fenced {
    return Err(Physical("Local Journal transaction is fenced"))
  }
  if caller_transaction {
    journal.note_mutation_attempt()
    return change()
  }
  match self.begin_journal_write() {
    Ok(_) => ()
    Err(failure) => return Err(failure.issue)
  }
  journal.note_mutation_attempt()
  match change() {
    Ok(value) =>
      match self.commit_journal_write() {
        Ok(_) => Ok(value)
        Err(failure) if failure.outcome is CommitNotApplied =>
          Err(failure.primary.issue)
        Err(_) => Err(Physical("Local Journal capacity commit is uncertain"))
      }
    Err(issue) =>
      match self.rollback_journal_write() {
        Ok(_) => Err(issue)
        Err(_) => Err(Physical("Local Journal capacity rollback is uncertain"))
      }
  }
}

///|
pub fn Database::grow_pinned_capacity(
  self : Database,
  scope : @host.ClientJournalPhysicalCapacityScope,
  key : @host.ClientJournalPhysicalKey,
  previous : @host.ClientJournalPhysicalCapacity,
  amount : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
) -> Result[Unit, NativeSqliteIssue]? {
  guard self is Pinned(journal) else { return None }
  Some(
    self.with_pinned_capacity_write(journal, true, () => {
      (journal.connection.grow_capacity)(scope, key, previous, amount, maximum)
    }),
  )
}

///|
pub fn Database::uses_pinned_local_journal(self : Database) -> Bool {
  self is Pinned(_)
}

///|
pub fn Database::original_transaction_fenced(self : Database) -> Bool {
  match self {
    Pinned(journal) => journal.fenced
    Legacy(legacy) => database_transaction_fenced_ffi(legacy)
  }
}

///|
pub fn Database::pinned_submitted_name_schema(
  self : Database,
) -> Result[Int32, NativeSqliteIssue]? {
  guard self is Pinned(journal) else { return None }
  Some((journal.connection.observe_schema)(@host.SubmittedNameSchema))
}

///|
pub fn Database::pinned_submitted_name_census(
  self : Database,
) -> Result[Int64, NativeSqliteIssue]? {
  guard self is Pinned(journal) else { return None }
  Some((journal.connection.submitted_name_census)())
}
