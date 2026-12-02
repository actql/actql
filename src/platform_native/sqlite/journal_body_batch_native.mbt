///|
#borrow(database)
extern "C" fn journal_batch_prepare_ffi(
  database : Database,
  targets : Int32,
  guards : Int32,
  maximum : Int64,
  base_bytes : Int64,
  slot_bytes : Int64,
) -> Int32 = "actql_native_sqlite_journal_batch_prepare"

///|
#borrow(database, ns, key, exact)
extern "C" fn journal_batch_bind_ffi(
  database : Database,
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
extern "C" fn journal_batch_step_ffi(database : Database) -> Int32 = "actql_native_sqlite_journal_batch_step"

///|
#borrow(database)
extern "C" fn journal_batch_field_ffi(
  database : Database,
  column : Int32,
) -> Int64 = "actql_native_sqlite_journal_batch_field"

///|
#borrow(database)
extern "C" fn journal_batch_body_ffi(database : Database) -> Bytes = "actql_native_sqlite_journal_batch_body"

///|
#borrow(database)
extern "C" fn journal_batch_finish_ffi(database : Database) -> Int32 = "actql_native_sqlite_journal_batch_finish"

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
    self,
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
    Err(operation_issue(self, code))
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
  let first = journal_batch_step_ffi(self)
  if first != 0 {
    return Err(operation_issue(self, first))
  }
  match journal_batch_field_ffi(self, 0) {
    0L => return Ok(NativeJournalBatchExactRowsChanged)
    1L => ()
    _ => return Err(Physical("invalid original journal batch guard response"))
  }
  let required = journal_batch_field_ffi(self, 1)
  if required < 0L {
    return Err(Physical("invalid original journal batch extent"))
  }
  if required > maximum {
    return Ok(NativeJournalBatchResponseTooSmall(required))
  }
  let rows : Array[Result[NativeJournalValue?, NativeSqliteIssue]] = []
  if targets.is_empty() {
    return Ok(NativeJournalBatchRows(rows))
  }
  for i in 0..<targets.length() {
    if journal_batch_field_ffi(self, 2) != i.to_int64() {
      return Err(Physical("unordered original journal batch response"))
    }
    match journal_batch_field_ffi(self, 3) {
      0L => {
        let size = journal_batch_field_ffi(self, 5)
        let revision = journal_batch_field_ffi(self, 4)
        if size < 0L || size > targets[i].max_body_bytes || revision < 0L {
          return Err(Physical("invalid original journal batch geometry"))
        }
        let body = journal_batch_body_ffi(self)
        if body.length().to_int64() != size {
          return Err(Physical("missing original journal batch body"))
        }
        rows.push(Ok(Some({ revision, body, })))
      }
      1L => rows.push(Ok(None))
      4L => {
        rows.push(Err(BodyTooLarge))
        break
      }
      7L => {
        rows.push(Err(Physical("invalid stored journal record")))
        break
      }
      _ => return Err(Physical("invalid original journal batch status"))
    }
    let next = journal_batch_step_ffi(self)
    if next != 0 && !(next == 1 && i + 1 == targets.length()) {
      return Err(operation_issue(self, next))
    }
    if next == 0 && i + 1 == targets.length() {
      return Err(Physical("extra original journal batch row"))
    }
  }
  Ok(NativeJournalBatchRows(rows))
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
  if targets.length() > 32 || guards.length() > 32 || maximum < 0L {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(true, fn() {
    let setup = journal_batch_prepare_ffi(
      self,
      targets.length(),
      guards.length(),
      maximum,
      base_bytes,
      slot_bytes,
    )
    if setup != 0 {
      return Err(operation_issue(self, setup))
    }
    let result = self.collect_original_journal_batch(targets, guards, maximum)
    let finalized = journal_batch_finish_ffi(self)
    match result {
      Err(_) => result
      Ok(_) if finalized != 0 => Err(operation_issue(self, finalized))
      Ok(_) => result
    }
  })
}
