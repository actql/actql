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
  mut closed : Bool
}

///|
/// The file owner selects the file before opening it, including first use.
/// SQLite never creates a replacement for a missing selected file.
pub fn LocalJournalSqlite::open(
  path : String,
  fresh : Bool,
  busy_timeout_ms : Int32,
) -> Result[LocalJournalSqlite, LocalJournalSqliteIssue] {
  LocalJournalSqlite::open_with_storage_limit(path, fresh, busy_timeout_ms)
}

///|
fn LocalJournalSqlite::open_with_storage_limit(
  path : String,
  fresh : Bool,
  busy_timeout_ms : Int32,
  max_database_bytes? : Int64,
) -> Result[LocalJournalSqlite, LocalJournalSqliteIssue] {
  LocalJournalSqlite::open_selected(
    path,
    fresh,
    busy_timeout_ms,
    max_database_bytes?,
  ).map(value => value.0)
}

///|
/// Only explicit adoption, after matching the original initialization
/// marker, may restart a positively empty SQLite catalog.
fn LocalJournalSqlite::open_selected(
  path : String,
  fresh : Bool,
  busy_timeout_ms : Int32,
  max_database_bytes? : Int64,
  retry_initial~ : Bool = false,
) -> Result[(LocalJournalSqlite, Bool), LocalJournalSqliteIssue] {
  local_journal_timing_count(0) // sqlite_open_calls
  guard @binding.open_local_journal(path) is Some(database) else {
    return Err(ConnectionUnavailable)
  }
  let journal = { database, in_write: false, closed: false, }
  if !database.exec("PRAGMA busy_timeout = " + busy_timeout_ms.to_string()) {
    database.close()
    return Err(ProfileUnavailable)
  }
  let initialize = fresh || (retry_initial && journal.combined_catalog_empty())
  if !@batch.configure_local_sqlite_connection(
      initialize,
      (sql, _, expected) => journal.profile_value_matches(sql, expected),
      sql => database.exec(sql),
      foreign_keys_in_sql=true,
    ) {
    database.close()
    return Err(ProfileUnavailable)
  }
  if max_database_bytes is Some(maximum) {
    match journal.bound_pager(maximum) {
      Ok(_) => ()
      Err(issue) => {
        journal.close()
        return Err(issue)
      }
    }
  }
  Ok((journal, initialize))
}

///|
pub fn LocalJournalSqlite::close(self : LocalJournalSqlite) -> Unit {
  ignore(self.close_checked())
}

///|
fn LocalJournalSqlite::close_checked(
  self : LocalJournalSqlite,
) -> Result[Unit, LocalJournalSqliteIssue] {
  if self.closed {
    return Ok(())
  }
  close_original_journal_sqlite(self.database).map(_ => {
    self.in_write = false
    self.closed = true
  })
}

///|
// Observe the original Node handle. An unavailable observation is not a
// close acknowledgement.
#cfg(target="js")
extern "js" fn node_local_journal_is_closed(
  database : @sqlite.Database,
) -> Bool = "database => database.db?.isOpen === false"

///|
#cfg(target="js")
fn close_original_journal_sqlite(
  database : @sqlite.Database,
) -> Result[Unit, LocalJournalSqliteIssue] {
  if node_local_journal_is_closed(database) {
    return Ok(())
  }
  database.close()
  // The fixed JS binding records the Node close exception here. Read its
  // outcome before another operation can overwrite it. Only a later close
  // checks whether this same DatabaseSync was consumed.
  let extended = database.extended_errcode()
  if extended != 0 {
    Err(StatementRejected(extended, database.errmsg()))
  } else {
    Ok(())
  }
}

///|
#cfg(target="native")
fn close_original_journal_sqlite(
  database : @sqlite.Database,
) -> Result[Unit, LocalJournalSqliteIssue] {
  // The pinned Native binding currently returns no close status.
  database.close()
  Ok(())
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
#cfg(target="native")
extern "C" fn local_journal_timing_count(tag : Int32) -> Unit = "actql_native_timing_count"

///|
#cfg(target="js")
fn local_journal_timing_count(_tag : Int32) -> Unit {
  ()
}

///|
#cfg(target="js")
extern "js" fn node_journal_uses_numbered_names() -> Bool =
  #| () => {
  #|   const version = globalThis.process?.versions?.node;
  #|   if (!version) return false;
  #|   const [major, minor] = version.split(".").map(Number);
  #|   return (major === 22 && minor < 20) || (major === 24 && minor < 7);
  #| }

///|
#cfg(target="js")
let node_journal_numbered_names : Bool = node_journal_uses_numbered_names()

///|
/// The pinned binding accepts positional arguments. On Node releases before
/// nodejs/node#59350, map the Journal's numbered markers in encounter order.
/// Keep quoted SQL and comments intact and continue to bind every value.
#cfg(target="js")
extern "js" fn node_journal_positional_sql(
  sql : String,
  positional : (String, FixedArray[Int32]) -> (String, Array[@sqlite.SqlValue]),
) -> (String, Array[@sqlite.SqlValue]) =
  #| (sql, positional) => {
  #|   const slots = [];
  #|   let next = 0;
  #|   const tokens = /'(?:[^']|'')*'|"(?:[^"]|"")*"|\x60(?:[^\x60]|\x60\x60)*\x60|\[[^\]]*\]|--[^\r\n]*|\/\*[\s\S]*?\*\/|\?(\d*)/g;
  #|   const statement = sql.replace(tokens, (token, ordinal) => {
  #|     if (ordinal === undefined) return token;
  #|     const slot = ordinal === "" ? next : Number(ordinal) - 1;
  #|     slots.push(slot);
  #|     next = Math.max(next, slot + 1);
  #|     return "?";
  #|   });
  #|   return positional(statement, slots);
  #| }

///|
// Node can bind a zero-length external ArrayBuffer as SQL NULL. A zero-length
// view with backing storage binds the same bytes as an empty BLOB.
#cfg(target="js")
extern "js" fn node_journal_empty_blob() -> Bytes =
  #| () => new Uint8Array(new ArrayBuffer(1), 0, 0)

///|
#cfg(target="js")
fn local_journal_statement_inputs(
  sql : String,
  parameters : Array[@sqlite.SqlValue],
) -> (String, Array[@sqlite.SqlValue]) {
  let parameters = if parameters
    .iter()
    .any(parameter => parameter is @sqlite.Blob(body) && body.is_empty()) {
    parameters.map(parameter => {
      match parameter {
        @sqlite.Blob(body) if body.is_empty() =>
          @sqlite.Blob(node_journal_empty_blob())
        _ => parameter
      }
    })
  } else {
    parameters
  }
  if node_journal_numbered_names && !parameters.is_empty() {
    node_journal_positional_sql(sql, (statement, slots) => {
      (statement, Array::from_fixed_array(slots.map(slot => parameters[slot])))
    })
  } else {
    (sql, parameters)
  }
}

///|
#cfg(target="native")
fn local_journal_statement_inputs(
  sql : String,
  parameters : Array[@sqlite.SqlValue],
) -> (String, Array[@sqlite.SqlValue]) {
  (sql, parameters)
}

///|
fn[T] LocalJournalSqlite::with_statement(
  self : LocalJournalSqlite,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
  execute : (@sqlite.Statement) -> Result[T, LocalJournalSqliteIssue],
) -> Result[T, LocalJournalSqliteIssue] {
  guard !self.closed else { return Err(ConnectionUnavailable) }
  let (sql, parameters) = local_journal_statement_inputs(sql, parameters)
  local_journal_timing_count(1) // sqlite_prepare_calls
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
  local_journal_timing_count(2) // sqlite_step_calls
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
fn LocalJournalSqlite::pragma_integer(
  self : LocalJournalSqlite,
  sql : String,
) -> Result[Int64, LocalJournalSqliteIssue] {
  self.with_statement(sql, [], statement => {
    guard self.step_row(statement) is Ok(true) &&
      statement.column(0) is @sqlite.Int64(value) &&
      self.step_row(statement) is Ok(false) else {
      return Err(ProfileUnavailable)
    }
    Ok(value)
  })
}

///|
/// Apply the configured Pager limit to the one connection that owns the file.
fn LocalJournalSqlite::bound_pager(
  self : LocalJournalSqlite,
  maximum : Int64,
) -> Result[Unit, LocalJournalSqliteIssue] {
  self
  .pragma_integer("PRAGMA main.page_size")
  .bind(page => {
    guard @batch.local_sqlite_pager_max_pages(page, maximum.to_double())
      is Some(pages) else {
      return Err(ProfileUnavailable)
    }
    self
    .pragma_integer("PRAGMA main.max_page_count = " + pages.to_string())
    .bind(observed => {
      if @batch.local_sqlite_pager_limit_applied(
          observed.to_double(),
          pages.to_double(),
        ) {
        Ok(())
      } else if observed > pages {
        Err(CapacityExceeded)
      } else {
        Err(ProfileUnavailable)
      }
    })
  })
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
fn LocalJournalSqlite::combined_catalog_empty(self : Self) -> Bool {
  self.profile_value_matches("PRAGMA main.application_id", "0") &&
  self.with_statement(@batch.local_sqlite_catalog("combined").query, [], statement => {
    self.step_row(statement)
  })
  is Ok(false)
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
