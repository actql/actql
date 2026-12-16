///|
pub(all) enum LocalJournalSqliteIssue {
  ConnectionUnavailable
  ProfileUnavailable
  StatementRejected(Int32, Bytes)
  RowUnavailable
  OriginalChanged
  BodyTooLarge
  CapacityExceeded
  WriteUnavailable
  MutationRefused(@batch.MutationIssue)
}

///|
/// One binding connection for the selected Local Journal file. Its callers
/// own admission, transaction reconciliation and the file's lifetime.
struct LocalJournalSqlite {
  database : @sqlite.Database
  mut in_write : Bool
  mut publication_owner : Bool
  mut closed : Bool
}

///|
/// The file owner selects the file before opening it, including first use.
/// SQLite never creates a replacement for a missing selected file.
pub fn LocalJournalSqlite::open(
  path : String,
  fresh : Bool,
  busy_timeout_ms : Int32,
  exclusive~ : Bool = false,
) -> Result[LocalJournalSqlite, LocalJournalSqliteIssue] {
  guard @binding.open_local_journal(path) is Some(database) else {
    return Err(ConnectionUnavailable)
  }
  let journal = {
    database,
    in_write: false,
    publication_owner: false,
    closed: false,
  }
  let configuration_issue : Ref[LocalJournalSqliteIssue?] = Ref(None)
  let execute = sql => {
    if database.exec(sql) {
      true
    } else {
      configuration_issue.val = Some(journal.statement_issue())
      false
    }
  }
  let observe = (sql, _, expected) => {
    match journal.checked_profile_value(sql, expected) {
      Ok(matches) => matches
      Err(issue) => {
        configuration_issue.val = Some(issue)
        false
      }
    }
  }
  if !execute("PRAGMA busy_timeout = " + busy_timeout_ms.to_string()) ||
    !@batch.configure_local_sqlite_connection(
      fresh,
      observe,
      execute,
      foreign_keys_in_sql=true,
      exclusive~,
    ) {
    database.close()
    return Err(configuration_issue.val.unwrap_or(ProfileUnavailable))
  }
  if exclusive {
    // SQLite retains the exclusive file lock after this short transaction.
    // Do not create an owner database or leave a Write open around file I/O.
    if !database.begin_immediate() || !database.rollback() {
      let failure = journal.statement_issue()
      database.close()
      return Err(failure)
    }
    journal.publication_owner = true
  }
  Ok(journal)
}

///|
/// Observe the adopted Local connection that still holds SQLite's exclusive lock.
pub fn LocalJournalSqlite::publication_owner_current(
  self : LocalJournalSqlite,
) -> Bool {
  !self.closed && self.publication_owner
}

///|
pub fn LocalJournalSqlite::close(self : LocalJournalSqlite) -> Unit {
  if self.closed {
    return
  }
  self.database.close()
  self.in_write = false
  self.publication_owner = false
  self.closed = true
}

///|
/// Sample the original transaction's pager version. The operation owner
/// binds it to the selected file and owns invalidation after its own writes.
pub fn LocalJournalSqlite::observe_data_version(
  self : LocalJournalSqlite,
) -> Result[UInt32, LocalJournalSqliteIssue] {
  self.with_statement("PRAGMA main.data_version", [], statement => {
    self
    .step_row(statement)
    .bind(found => {
      guard found &&
        statement.column(0) is @sqlite.Int64(version) &&
        @host.client_journal_physical_data_version(version) is Some(original) else {
        return Err(RowUnavailable)
      }
      Ok(original)
    })
  })
}

///|
fn LocalJournalSqlite::statement_issue(
  self : LocalJournalSqlite,
) -> LocalJournalSqliteIssue {
  StatementRejected(self.database.extended_errcode(), self.database.errmsg())
}

///|
fn LocalJournalSqlite::changed_rows(
  self : LocalJournalSqlite,
) -> Result[Int64, LocalJournalSqliteIssue] {
  let changes = self.database.changes().to_int64()
  // Node reads the count through a scalar statement and returns zero if that
  // read throws. Keep the SQLite failure distinct from a confirmed zero.
  match self.database.errcode() {
    0 | 101 => Ok(changes)
    _ => Err(self.statement_issue())
  }
}

///|
fn[T] LocalJournalSqlite::with_statement(
  self : LocalJournalSqlite,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
  execute : (@sqlite.Statement) -> Result[T, LocalJournalSqliteIssue],
) -> Result[T, LocalJournalSqliteIssue] {
  guard !self.closed else { return Err(ConnectionUnavailable) }
  guard self.database.prepare(sql) is Some(statement) else {
    return Err(self.statement_issue())
  }
  let observed = if statement.bind_all(parameters) {
    execute(statement)
  } else {
    Err(self.statement_issue())
  }
  statement.finalize()
  match (observed, self.database.errcode()) {
    (Ok(_), 0 | 100 | 101) | (Err(_), _) => observed
    _ => Err(self.statement_issue())
  }
}

///|
fn LocalJournalSqlite::step_row(
  self : LocalJournalSqlite,
  statement : @sqlite.Statement,
) -> Result[Bool, LocalJournalSqliteIssue] {
  if statement.step() {
    return Ok(true)
  }
  match self.database.errcode() {
    0 | 101 => Ok(false)
    _ => Err(self.statement_issue())
  }
}

///|
fn LocalJournalSqlite::checked_profile_value(
  self : LocalJournalSqlite,
  sql : String,
  expected : String,
) -> Result[Bool, LocalJournalSqliteIssue] {
  self.with_statement(sql, [], statement => {
    guard self.step_row(statement) is Ok(true) else { return Ok(false) }
    let matches = match statement.column(0) {
      @sqlite.Text(value) => value == @utf8.encode(expected)
      @sqlite.Int64(value) => value.to_string() == expected
      _ => false
    }
    Ok(matches && self.step_row(statement) is Ok(false))
  })
}

///|
fn LocalJournalSqlite::profile_value_matches(
  self : LocalJournalSqlite,
  sql : String,
  expected : String,
) -> Bool {
  self.checked_profile_value(sql, expected) is Ok(true)
}

///|
/// Install the same catalog selected by the initial Journal Write. A retained
/// Journal is opened with its original schema and does not pass here.
pub fn LocalJournalSqlite::initialize_combined_catalog(
  self : LocalJournalSqlite,
) -> Result[Unit, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let catalog = @batch.local_sqlite_catalog("combined")
  if catalog.initialize(
      () => self.profile_value_matches("PRAGMA main.application_id", "0"),
      sql => {
        self.with_statement(sql, [], statement => self.step_row(statement))
        is Ok(false)
      },
      sql => self.database.exec(sql),
      application_first=false,
    ) {
    self.write_one_usage(@batch.SQLITE_INSERT_STORE_USAGE, [
      @sqlite.Int64(1L),
      @sqlite.Int64(0L),
      @sqlite.Null,
      @sqlite.Null,
    ])
  } else {
    Err(ProfileUnavailable)
  }
}

///|
/// Match the catalog in the caller's original Read, using the same bounded
/// inventory and order as initialization and the current Local Journal.
pub fn LocalJournalSqlite::observe_combined_catalog(
  self : LocalJournalSqlite,
) -> Result[Int64, LocalJournalSqliteIssue] {
  let catalog = @batch.local_sqlite_catalog("combined")
  guard self.profile_value_matches(
    "PRAGMA main.application_id",
    catalog.application_id.to_string(),
  ) else {
    return Err(ProfileUnavailable)
  }
  self
  .with_statement(catalog.query, [], statement => {
    let mut failure = None
    let status = catalog.matches(
      () => {
        match self.step_row(statement) {
          Ok(true) => 100
          Ok(false) => 101
          Err(issue) => {
            failure = Some(issue)
            1
          }
        }
      },
      entry => {
        statement.column(0) is @sqlite.Text(kind) &&
        kind == @utf8.encode(entry.kind) &&
        statement.column(1) is @sqlite.Text(name) &&
        name == @utf8.encode(entry.name) &&
        statement.column(2) is @sqlite.Text(table) &&
        table == @utf8.encode(entry.table) &&
        statement.column(3) is @sqlite.Text(ddl) &&
        ddl == @utf8.encode(entry.ddl)
      },
    )
    if status == 0 {
      Ok(())
    } else {
      Err(failure.unwrap_or(ProfileUnavailable))
    }
  })
  .bind(_ => self.read_store_reservations())
}

///|
pub fn LocalJournalSqlite::transaction_step(
  self : LocalJournalSqlite,
  step : @host.ClientJournalPhysicalTransactionStep,
) -> @host.ClientJournalPhysicalTransactionObservation[LocalJournalSqliteIssue] {
  if self.closed {
    return {
      result: Err({ reply: @host.StepNotIssued, cause: ConnectionUnavailable, }),
      state: None,
    }
  }
  let database = self.database
  let success = match step {
    @host.BeginDeferred => database.begin()
    @host.BeginImmediate => database.begin_immediate()
    @host.Commit => database.commit()
    @host.Rollback => database.rollback()
  }
  let result : Result[
    Unit,
    @host.ClientJournalPhysicalTransactionFailure[LocalJournalSqliteIssue],
  ] = if success {
    Ok(())
  } else {
    let extended = database.extended_errcode()
    let reply = if extended != 0 {
      @host.StepRejected(extended & 255, extended)
    } else {
      @host.StepReplyLost
    }
    Err({ reply, cause: self.statement_issue(), })
  }
  let state = if database.get_autocommit() {
    self.in_write = false
    @host.NoActiveTransaction
  } else {
    if success && step is @host.BeginImmediate {
      self.in_write = true
    }
    @host.ActiveTransaction
  }
  { result, state: Some(Ok(state)), }
}

///|
/// Observe transaction state without issuing SQL or changing the connection.
pub fn LocalJournalSqlite::transaction_active(
  self : LocalJournalSqlite,
) -> Result[Bool, LocalJournalSqliteIssue] {
  guard !self.closed else { return Err(ConnectionUnavailable) }
  Ok(!self.database.get_autocommit())
}

///|
/// Whether this connection still owns its confirmed immediate transaction.
/// A deferred transaction does not lend a publication Write.
pub fn LocalJournalSqlite::write_active(
  self : LocalJournalSqlite,
) -> Result[Bool, LocalJournalSqliteIssue] {
  self.transaction_active().map(active => self.in_write && active)
}
