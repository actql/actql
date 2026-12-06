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
  current : () -> NodeSqliteLoanIdentity
}

///|
struct SqliteRecordWriteLoan {
  records : SqliteRecordLoan
  insert : SqliteStatement
  replace : SqliteStatement
  insert_if_absent : SqliteStatement
}

///|
pub(all) struct SqliteRecordPoint {
  revision : Int64
  body : Bytes
}

///|
pub fn SqliteRecordLoan::read(
  self : Self,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  fund : (Int64) -> Bool,
) -> Result[SqliteRecordPoint?, SqlitePointIssue] {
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
pub fn SqliteRecordWriteLoan::matches(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
) -> Bool {
  self.records.matches(namespace_name, key, Some(original))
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
pub fn SqliteRecordWriteLoan::insert_if_absent(
  self : Self,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Bool {
  self.records.require_current()
  sqlite_insert_record(self.insert_if_absent, namespace_name, key, body)
}

///|
/// Borrow each bounded record from the same Write that can retire it.
pub fn SqliteRecordWriteLoan::scan_revision(
  self : Self,
  namespace_name : String,
  revision : Int64,
  max_body_bytes : Int32,
) -> (String) -> Result[(String, Bytes)?, SqlitePointIssue] {
  self.records.require_current()
  let statement = sqlite_prepare_record(
    self.records.database,
    "SELECT record_key, CASE WHEN length(body) <= ? THEN body END AS body FROM main.actql_records WHERE namespace = ? AND revision = ? AND record_key >= ? ORDER BY record_key LIMIT 1",
  )
  after => {
    self.records.require_current()
    let row = sqlite_record_after(
      statement, max_body_bytes, namespace_name, revision, after,
    )
    if sqlite_row_missing(row) {
      return Ok(None)
    }
    let key = sqlite_header_key(row)
    let body = sqlite_body_value(row)
    guard sqlite_value_is_text(key) else { return Err(PointHeaderInvalid) }
    guard sqlite_value_is_bytes(body) else { return Err(PointUnfunded) }
    Ok(Some((sqlite_text_value(key), sqlite_bytes_value(body))))
  }
}

///|
#export_name("clientBindNodeSqliteRecordPoints")
pub fn client_bind_node_sqlite_record_points(
  database : SqliteDatabase,
  header_sql : String,
  body_sql : String,
  exact_sql : String,
) -> SqlitePointBindings {
  let header = sqlite_prepare_record(database, header_sql)
  sqlite_read_integer_columns(header)
  let body = sqlite_prepare_record(database, body_sql)
  let exact = sqlite_prepare_record(database, exact_sql)
  let bind = current => { database, header, body, exact, current, }
  sqlite_point_bindings(header, body, exact, bind, (
    current,
    insert,
    replace,
    insert_if_absent,
  ) => { records: bind(current), insert, replace, insert_if_absent, })
}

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
extern "js" fn sqlite_record_after(
  statement : SqliteStatement,
  max_body_bytes : Int32,
  namespace_name : String,
  revision : Int64,
  after : String,
) -> SqliteRow = "(statement, bodyBytes, namespaceName, revision, after) => statement.get(bodyBytes, namespaceName, revision, after)"

///|
extern "js" fn sqlite_point_body(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
) -> SqliteRow = "(statement, namespaceName, key, revision, bodyBytes) => statement.get(namespaceName, key, revision, bodyBytes)"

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
  bind_write : (
    () -> NodeSqliteLoanIdentity,
    SqliteStatement,
    SqliteStatement,
    SqliteStatement,
  ) -> SqliteRecordWriteLoan,
) -> SqlitePointBindings = "(header, body, exact, bind, bindWrite) => ({header, body, exact, bind, bindWrite})"
