///|
pub(all) enum LocalJournalSqliteIssue {
  ConnectionUnavailable
  ProfileUnavailable
  StatementRejected(Int32, Bytes)
  RowUnavailable
  OriginalChanged
  BodyTooLarge
  MutationRefused(@batch.MutationIssue)
}

///|
/// One binding connection for the selected Local Journal file. Its callers
/// own admission, transaction reconciliation and the file's lifetime.
struct LocalJournalSqlite {
  database : @sqlite.Database
}

///|
/// The file owner selects the file before opening it, including first use.
/// SQLite never creates a replacement for a missing selected file.
pub fn LocalJournalSqlite::open(
  path : String,
  fresh : Bool,
  busy_timeout_ms : Int32,
) -> Result[LocalJournalSqlite, LocalJournalSqliteIssue] {
  guard @binding.open_local_journal(path) is Some(database) else {
    return Err(ConnectionUnavailable)
  }
  let journal = { database, }
  if !database.exec("PRAGMA busy_timeout = " + busy_timeout_ms.to_string()) ||
    !@batch.configure_local_sqlite_connection(
      fresh,
      (sql, _, expected) => journal.profile_value_matches(sql, expected),
      sql => database.exec(sql),
      foreign_keys_in_sql=true,
    ) {
    database.close()
    return Err(ProfileUnavailable)
  }
  Ok(journal)
}

///|
pub fn LocalJournalSqlite::close(self : LocalJournalSqlite) -> Unit {
  self.database.close()
}

///|
fn LocalJournalSqlite::statement_issue(
  self : LocalJournalSqlite,
) -> LocalJournalSqliteIssue {
  StatementRejected(self.database.extended_errcode(), self.database.errmsg())
}

///|
fn[T] LocalJournalSqlite::with_statement(
  self : LocalJournalSqlite,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
  execute : (@sqlite.Statement) -> Result[T, LocalJournalSqliteIssue],
) -> Result[T, LocalJournalSqliteIssue] {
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
fn LocalJournalSqlite::profile_value_matches(
  self : LocalJournalSqlite,
  sql : String,
  expected : String,
) -> Bool {
  self.with_statement(sql, [], statement => {
    guard self.step_row(statement) is Ok(true) else { return Ok(false) }
    let matches = match statement.column(0) {
      @sqlite.Text(value) => value == @utf8.encode(expected)
      @sqlite.Int64(value) => value.to_string() == expected
      _ => false
    }
    Ok(matches && self.step_row(statement) is Ok(false))
  })
  is Ok(true)
}

///|
/// Install the same catalog selected by the initial Journal Write. A retained
/// Journal is opened with its original schema and does not pass here.
pub fn LocalJournalSqlite::initialize_catalog(
  self : LocalJournalSqlite,
  catalog : @batch.SqliteCatalog,
) -> Result[Unit, LocalJournalSqliteIssue] {
  if catalog.initialize(
      () => self.profile_value_matches("PRAGMA main.application_id", "0"),
      sql => {
        self.with_statement(sql, [], statement => self.step_row(statement))
        is Ok(false)
      },
      sql => self.database.exec(sql),
      application_first=false,
    ) {
    Ok(())
  } else {
    Err(ProfileUnavailable)
  }
}

///|
pub fn LocalJournalSqlite::transaction_step(
  self : LocalJournalSqlite,
  step : @host.ClientJournalPhysicalTransactionStep,
) -> @host.ClientJournalPhysicalTransactionObservation[LocalJournalSqliteIssue] {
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
    @host.NoActiveTransaction
  } else {
    @host.ActiveTransaction
  }
  { result, state: Some(Ok(state)), }
}
