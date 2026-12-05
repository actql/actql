///|
#external
priv type SqliteValue

///|
#external
pub type SqlitePointBindings

///|
pub(all) enum SqlitePointIssue {
  PointHeaderInvalid
  PointChanged
  PointUnfunded
}

///|
struct SqliteRecordLoan {
  database : SqliteDatabase
  header : SqliteStatement
  body : SqliteStatement
  exact : SqliteStatement
  window : () -> (SqliteStatement, SqliteStatement)
  current : () -> NodeSqliteLoanIdentity
}

///|
struct SqliteRecordWriteLoan {
  records : SqliteRecordLoan
  insert : SqliteStatement
  replace : SqliteStatement
}

///|
pub(all) struct SqliteRecordPoint {
  revision : Int64
  body : Bytes
}

///|
struct SqliteRecordBody {
  loan : SqliteRecordLoan
  namespace_name : String
  key : String
  revision : Int64
  body_bytes : Int64
  window_bytes : Int32
}

///|
fn SqliteRecordLoan::observe(
  self : Self,
  namespace_name : String,
  key : String,
) -> Result[(Int64, Int64)?, SqlitePointIssue] {
  self.require_current()
  let header = sqlite_point_header(self.header, namespace_name, key)
  if sqlite_row_missing(header) {
    return Ok(None)
  }
  let observed_key = sqlite_header_key(header)
  let revision = sqlite_header_revision(header)
  let extent = sqlite_header_extent(header)
  guard sqlite_value_is_text(observed_key) &&
    sqlite_value_is_integer(revision) &&
    sqlite_value_is_integer(extent) else {
    return Err(PointHeaderInvalid)
  }
  let revision = sqlite_integer_value(revision)
  let extent = sqlite_integer_value(extent)
  guard sqlite_text_value(observed_key) == key && revision >= 0L && extent >= 0L else {
    return Err(PointHeaderInvalid)
  }
  Ok(Some((revision, extent)))
}

///|
pub fn SqliteRecordLoan::read(
  self : Self,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  fund : (Int64) -> Bool,
) -> Result[SqliteRecordPoint?, SqlitePointIssue] {
  let (revision, extent) = match self.observe(namespace_name, key) {
    Ok(Some(geometry)) => geometry
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  guard extent <= max_body_bytes && fund(extent) else {
    return Err(PointUnfunded)
  }
  self.require_current()
  let row = sqlite_point_body(self.body, namespace_name, key, revision, extent)
  guard !sqlite_row_missing(row) else { return Err(PointChanged) }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return Err(PointChanged) }
  Ok(Some({ revision, body: sqlite_bytes_value(body), }))
}

///|
pub fn SqliteRecordLoan::observe_body(
  self : Self,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  window_bytes : Int32,
) -> Result[SqliteRecordBody?, SqlitePointIssue] {
  self
  .observe(namespace_name, key)
  .bind(observed => {
    guard observed is Some((revision, body_bytes)) else { return Ok(None) }
    guard window_bytes > 0 && body_bytes <= max_body_bytes else {
      return Err(PointUnfunded)
    }
    Ok(
      Some({
        loan: self,
        namespace_name,
        key,
        revision,
        body_bytes,
        window_bytes,
      }),
    )
  })
}

///|
pub fn SqliteRecordBody::extent(self : Self) -> Int64 {
  self.body_bytes
}

///|
struct SqliteRecordMark {
  database : SqliteDatabase
  data_version : Int64
  local_changes : Int64
}

///|
pub fn SqliteRecordMark::same_original(self : Self, current : Self) -> Bool {
  physical_equal(self.database, current.database) &&
  self.data_version == current.data_version &&
  self.local_changes == current.local_changes
}

///|
pub fn SqliteRecordLoan::mark(
  self : Self,
) -> Result[SqliteRecordMark, SqlitePointIssue] {
  self.require_current()
  let (_, version) = (self.window)()
  let row = sqlite_record_mark_row(version)
  let data_version = sqlite_record_mark_version(row)
  let local_changes = sqlite_record_mark_changes(row)
  guard sqlite_value_is_integer(data_version) &&
    sqlite_value_is_integer(local_changes) else {
    return Err(PointHeaderInvalid)
  }
  Ok({
    database: self.database,
    data_version: sqlite_integer_value(data_version),
    local_changes: sqlite_integer_value(local_changes),
  })
}

///|
pub fn SqliteRecordBody::read_window(
  self : Self,
  offset : Int64,
  size : Int32,
) -> Result[Bytes, SqlitePointIssue] {
  guard size > 0 &&
    size <= self.window_bytes &&
    offset >= 0L &&
    size.to_int64() <= self.body_bytes - offset else {
    return Err(PointUnfunded)
  }
  self.loan.require_current()
  let (window, _) = (self.loan.window)()
  let row = sqlite_point_window(
    window,
    self.namespace_name,
    self.key,
    self.revision,
    self.body_bytes,
    offset + 1L,
    size,
  )
  guard !sqlite_row_missing(row) else { return Err(PointChanged) }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return Err(PointChanged) }
  let bytes = sqlite_bytes_value(body)
  if bytes.length() == size {
    Ok(bytes)
  } else {
    Err(PointChanged)
  }
}

///|
pub fn SqliteRecordLoan::matches(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint?,
) -> Bool {
  self.require_current()
  match original {
    None =>
      sqlite_row_missing(sqlite_point_header(self.header, namespace_name, key))
    Some(point) =>
      !sqlite_row_missing(
        sqlite_point_exact(
          self.exact,
          namespace_name,
          key,
          point.revision,
          point.body,
        ),
      )
  }
}

///|
fn SqliteRecordLoan::require_current(self : Self) -> Unit {
  ignore((self.current)())
  if !sqlite_active(self.database) {
    sqlite_scope_refusal("LocalSqliteRecordTransactionRequired")
  }
}

///|
pub fn SqliteRecordWriteLoan::stage(
  self : Self,
  namespace_name : String,
  key : String,
  expected_revision : Int64?,
  body : Bytes,
) -> Bool {
  self.records.require_current()
  match expected_revision {
    None => sqlite_insert_record(self.insert, namespace_name, key, body)
    Some(revision) =>
      sqlite_replace_record(self.replace, namespace_name, key, revision, body)
  }
}

///|
#export_name("clientBindNodeSqliteRecordPoints")
pub fn client_bind_node_sqlite_record_points(
  database : SqliteDatabase,
  header_sql : String,
  body_sql : String,
  exact_sql : String,
  window_sql : String,
  mark_sql : String,
) -> SqlitePointBindings {
  let header = sqlite_prepare_record(database, header_sql)
  sqlite_read_integer_columns(header)
  let body = sqlite_prepare_record(database, body_sql)
  let exact = sqlite_prepare_record(database, exact_sql)
  let prepared : Ref[(SqliteStatement, SqliteStatement)?] = Ref(None)
  let window = () => {
    match prepared.val {
      Some(statement) => statement
      None => {
        let statement = sqlite_prepare_record(database, window_sql)
        let mark = sqlite_prepare_record(database, mark_sql)
        sqlite_read_integer_columns(mark)
        let pair = (statement, mark)
        prepared.val = Some(pair)
        pair
      }
    }
  }
  let bind = current => { database, header, body, exact, window, current, }
  sqlite_point_bindings(header, body, exact, bind, (current, insert, replace) => {
    records: bind(current),
    insert,
    replace,
  })
}

///|
extern "js" fn sqlite_record_mark_row(statement : SqliteStatement) -> SqliteRow = "(statement) => statement.get()"

///|
extern "js" fn sqlite_record_mark_version(row : SqliteRow) -> SqliteValue = "(row) => row?.data_version"

///|
extern "js" fn sqlite_record_mark_changes(row : SqliteRow) -> SqliteValue = "(row) => row?.local_changes"

///|
extern "js" fn sqlite_prepare_record(
  database : SqliteDatabase,
  sql : String,
) -> SqliteStatement = "(database, sql) => database.prepare(sql)"

///|
extern "js" fn sqlite_read_integer_columns(statement : SqliteStatement) -> Unit = "(statement) => { statement.setReadBigInts(true); }"

///|
extern "js" fn sqlite_point_header(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
) -> SqliteRow = "(statement, namespaceName, key) => statement.get(namespaceName, key)"

///|
extern "js" fn sqlite_point_body(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
) -> SqliteRow = "(statement, namespaceName, key, revision, bodyBytes) => statement.get(namespaceName, key, revision, bodyBytes)"

///|
extern "js" fn sqlite_point_window(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
  start : Int64,
  size : Int32,
) -> SqliteRow = "(statement, namespaceName, key, revision, bodyBytes, start, size) => statement.get(namespaceName, key, revision, bodyBytes, start, size)"

///|
extern "js" fn sqlite_point_exact(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> SqliteRow = "(statement, namespaceName, key, revision, body) => statement.get(namespaceName, key, revision, body)"

///|
extern "js" fn sqlite_insert_record(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Bool = "(statement, namespaceName, key, body) => statement.run(namespaceName, key, body).changes === 1"

///|
extern "js" fn sqlite_replace_record(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Bool = "(statement, namespaceName, key, revision, body) => statement.run(namespaceName, key, revision, body).changes === 1"

///|
extern "js" fn sqlite_row_missing(row : SqliteRow) -> Bool = "(row) => row === undefined"

///|
extern "js" fn sqlite_header_key(row : SqliteRow) -> SqliteValue = "(row) => row.record_key"

///|
extern "js" fn sqlite_header_revision(row : SqliteRow) -> SqliteValue = "(row) => row.revision"

///|
extern "js" fn sqlite_header_extent(row : SqliteRow) -> SqliteValue = "(row) => row.body_bytes"

///|
extern "js" fn sqlite_body_value(row : SqliteRow) -> SqliteValue = "(row) => row.body"

///|
extern "js" fn sqlite_value_is_text(value : SqliteValue) -> Bool = "(value) => typeof value === 'string'"

///|
extern "js" fn sqlite_value_is_integer(value : SqliteValue) -> Bool = "(value) => typeof value === 'bigint'"

///|
extern "js" fn sqlite_value_is_bytes(value : SqliteValue) -> Bool = "(value) => value instanceof Uint8Array"

///|
extern "js" fn sqlite_text_value(value : SqliteValue) -> String = "(value) => value"

///|
extern "js" fn sqlite_integer_value(value : SqliteValue) -> Int64 = "(value) => value"

///|
extern "js" fn sqlite_bytes_value(value : SqliteValue) -> Bytes = "(value) => value"

///|
extern "js" fn sqlite_point_bindings(
  header : SqliteStatement,
  body : SqliteStatement,
  exact : SqliteStatement,
  bind : (() -> NodeSqliteLoanIdentity) -> SqliteRecordLoan,
  bind_write : (() -> NodeSqliteLoanIdentity, SqliteStatement, SqliteStatement) -> SqliteRecordWriteLoan,
) -> SqlitePointBindings = "(header, body, exact, bind, bindWrite) => ({header, body, exact, bind, bindWrite})"
