///|
#borrow(database, sql)
extern "C" fn journal_batch_prepare_ffi(
  database : LegacyDatabase,
  sql : Bytes,
  sql_length : Int32,
  first_geometry : Int32,
  base_bytes : Int64,
  slot_bytes : Int64,
  maximum : Int64,
) -> Int32 = "actql_native_sqlite_journal_batch_prepare"

///|
#borrow(database, ns, key, exact)
extern "C" fn journal_batch_bind_ffi(
  database : LegacyDatabase,
  first : Int32,
  ns : Bytes,
  ns_length : Int32,
  key : Bytes,
  key_length : Int32,
  value : Int64,
  exact : Bytes,
  exact_length : Int32,
) -> Int32 = "actql_native_sqlite_journal_batch_bind"

///|
#borrow(database)
extern "C" fn journal_batch_step_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_journal_batch_step"

///|
#borrow(database)
extern "C" fn journal_batch_field_ffi(
  database : LegacyDatabase,
  column : Int32,
) -> Int64 = "actql_native_sqlite_journal_batch_field"

///|
#borrow(database)
extern "C" fn journal_batch_body_ffi(database : LegacyDatabase) -> Bytes = "actql_native_sqlite_journal_batch_body"

///|
#borrow(database)
extern "C" fn journal_batch_finish_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_journal_batch_finish"

///|
const SQLITE_BATCH_ROW : Int32 = 100

///|
const SQLITE_BATCH_DONE : Int32 = 101

///|
const SQLITE_BATCH_NO_STATEMENT : Int32 = -2

///|
const SQLITE_BATCH_NO_BODY_BUFFER : Int32 = -4

///|
fn Database::journal_batch_issue(
  self : Database,
  status : Int32,
) -> NativeSqliteIssue {
  match status {
    SQLITE_BATCH_NO_STATEMENT => DatabaseClosed
    SQLITE_BATCH_NO_BODY_BUFFER => BodyTooLarge
    _ => operation_issue(self, sqlite_capacity_reply_code(status))
  }
}

///|
fn Database::journal_batch_next(
  self : Database,
) -> Result[Bool, NativeSqliteIssue] {
  match journal_batch_step_ffi(self.legacy_handle()) {
    SQLITE_BATCH_ROW => Ok(true)
    SQLITE_BATCH_DONE => Ok(false)
    status => Err(self.journal_batch_issue(status))
  }
}

///|
fn Database::bind_original_journal_batch(
  self : Database,
  parameter : Int32,
  namespace_name : String,
  key : String,
  value : Int64,
  exact : Bytes,
  exact_length : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  let ns = @utf8.encode(namespace_name)
  let key = @utf8.encode(key)
  if !valid_name(ns) || !valid_name(key) {
    return Err(InvalidName)
  }
  let code = journal_batch_bind_ffi(
    self.legacy_handle(),
    parameter,
    ns,
    ns.length(),
    key,
    key.length(),
    value,
    exact,
    exact_length,
  )
  if code == 0 {
    Ok(())
  } else {
    Err(self.journal_batch_issue(code))
  }
}

///|
fn Database::collect_original_journal_batch(
  self : Database,
  targets : Array[NativeJournalBatchTarget],
  guards : Array[NativeJournalBatchGuard],
  maximum : Int64,
) -> Result[NativeJournalBatchResult, NativeSqliteIssue] {
  for i, target in targets {
    if target.max_body_bytes < 0L {
      return Err(InvalidLimit)
    }
    match
      self.bind_original_journal_batch(
        1 + 3 * i,
        target.namespace_name,
        target.key,
        target.max_body_bytes,
        b"",
        -1,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  for i, guard_row in guards {
    if guard_row.revision < 0L {
      return Err(InvalidLimit)
    }
    match
      self.bind_original_journal_batch(
        1 + 3 * targets.length() + 4 * i,
        guard_row.namespace_name,
        guard_row.key,
        guard_row.revision,
        guard_row.body,
        guard_row.body.length(),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  @batch.collect(
    targets,
    maximum,
    () => self.journal_batch_next(),
    column => Some(journal_batch_field_ffi(self.legacy_handle(), column)),
    () => Some(journal_batch_body_ffi(self.legacy_handle())),
    message => Physical(message),
  ).map(result => {
    match result {
      @batch.ExactRowsChanged => NativeJournalBatchExactRowsChanged
      @batch.ResponseTooSmall(required) =>
        NativeJournalBatchResponseTooSmall(required)
      @batch.Rows(rows) =>
        NativeJournalBatchRows(
          rows.map(row => {
            match row {
              Ok(value) =>
                Ok(
                  value.map(value => {
                    revision: value.revision,
                    body: value.body,
                  }),
                )
              Err(@batch.BodyTooLarge) => Err(BodyTooLarge)
              Err(@batch.InvalidRecord) =>
                Err(Physical("invalid stored journal record"))
            }
          }),
        )
    }
  })
}

///|
/// Execute one ordered, physically scoped SQLite SELECT. Selection, input
/// funding and response geometry are supplied by the caller. SQLite's actual
/// finalizer and scope return must both succeed before a result is usable.
pub fn Database::read_original_journal_batch(
  self : Database,
  targets : Array[NativeJournalBatchTarget],
  guards : Array[NativeJournalBatchGuard],
  maximum : Int64,
  base_bytes : Int64,
  slot_bytes : Int64,
) -> Result[NativeJournalBatchResult, NativeSqliteIssue] {
  if targets.length() > @batch.BATCH_SLOTS ||
    guards.length() > @batch.BATCH_SLOTS ||
    maximum < 0L ||
    base_bytes < 0L ||
    base_bytes > 2147483647L ||
    slot_bytes < 0L ||
    slot_bytes > 2147483647L {
    return Err(InvalidLimit)
  }
  if self is Pinned(journal) {
    for target in targets {
      guard valid_name(@utf8.encode(target.namespace_name)) &&
        valid_name(@utf8.encode(target.key)) else {
        return Err(InvalidName)
      }
    }
    for guard_row in guards {
      guard valid_name(@utf8.encode(guard_row.namespace_name)) &&
        valid_name(@utf8.encode(guard_row.key)) else {
        return Err(InvalidName)
      }
    }
    let exact : FixedArray[@host.ClientJournalPhysicalExactRow] = FixedArray::makei(
      guards.length(),
      index => {
        let { namespace_name, key, revision, body, } = guards[index]
        { namespace_name, row: { key, revision, body, }, }
      },
    )
    let selected : FixedArray[@host.ClientJournalPhysicalBodyTarget] = FixedArray::makei(
      targets.length(),
      index => {
        let { namespace_name, key, max_body_bytes, } = targets[index]
        { key: { namespace_name, key, }, max_body_bytes, }
      },
    )
    return (journal.connection.read_body_batch)({
      exact,
      targets: selected,
      max_response_bytes: maximum,
    }).bind(result => {
      match result {
        @host.BodyRows(rows) =>
          Ok(
            NativeJournalBatchRows(
              Array::makei(rows.length(), index => {
                let row = rows[index]
                row.map(value => {
                  value.map(item => {
                    revision: item.revision,
                    body: item.body,
                  })
                })
              }),
            ),
          )
        @host.ResponseTooSmall(required) =>
          Ok(NativeJournalBatchResponseTooSmall(required))
        @host.ExactRowsChanged => Ok(NativeJournalBatchExactRowsChanged)
        @host.BodyWindowUnfunded => Err(BodyTooLarge)
      }
    })
  }
  self.with_original_store_sql(true, fn() {
    let sql = @utf8.encode(@batch.select(targets.length(), guards.length()))
    let setup = journal_batch_prepare_ffi(
      self.legacy_handle(),
      sql,
      sql.length(),
      1 + 3 * targets.length() + 4 * guards.length(),
      base_bytes,
      slot_bytes,
      maximum,
    )
    if setup != 0 {
      return Err(self.journal_batch_issue(setup))
    }
    let result = self.collect_original_journal_batch(targets, guards, maximum)
    let finalized = journal_batch_finish_ffi(self.legacy_handle())
    match result {
      Err(_) => result
      Ok(_) if finalized != 0 => Err(self.journal_batch_issue(finalized))
      Ok(_) => result
    }
  })
}
