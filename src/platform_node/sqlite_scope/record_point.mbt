///|
#external
priv type SqliteValue

///|
#external
priv type SqlitePointReply

///|
#external
priv type SqlitePointObserver

///|
#external
pub type SqlitePointBindings

///|
priv enum SqlitePointIssue {
  PointChanged
  PointUnfunded
}

///|
priv struct SqliteRecordPoints {
  header : SqliteStatement
  body : SqliteStatement
}

///|
priv struct SqliteRecordPoint {
  revision : Int64
  body : Bytes
}

///|
fn SqliteRecordPoints::read(
  self : Self,
  loan : () -> NodeSqliteLoanIdentity,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  fund : (Double, Double) -> Bool,
) -> Result[SqliteRecordPoint?, SqlitePointIssue] {
  ignore(loan())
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
    return Err(PointChanged)
  }
  let revision = sqlite_integer_value(revision)
  let extent = sqlite_integer_value(extent)
  guard sqlite_text_value(observed_key) == key &&
    revision >= 0L &&
    extent >= 0L &&
    extent <= max_body_bytes else {
    return Err(PointChanged)
  }
  guard fund(extent.to_uint().to_double(), (extent >> 32).to_uint().to_double()) else {
    return Err(PointUnfunded)
  }
  ignore(loan())
  let row = sqlite_point_body(self.body, namespace_name, key, revision, extent)
  guard !sqlite_row_missing(row) else { return Err(PointChanged) }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return Err(PointChanged) }
  Ok(Some({ revision, body: sqlite_bytes_value(body), }))
}

///|
type SqlitePointRead = (
  String,
  String,
  Double,
  Double,
  (String, Double, Double, Bytes) -> SqlitePointReply,
  SqlitePointReply,
  SqlitePointReply,
) -> SqlitePointReply

///|
/// Bind the same bounded statements to the current loan. Other record
/// operations may use the bare statements without allocating a second pair.
#export_name("clientBindNodeSqlitePublicationPoints")
pub fn client_bind_node_sqlite_publication_points(
  database : SqliteDatabase,
  header_sql : String,
  body_sql : String,
) -> SqlitePointBindings {
  let header = sqlite_prepare_record(database, header_sql)
  sqlite_read_integer_columns(header)
  let body = sqlite_prepare_record(database, body_sql)
  let points : SqliteRecordPoints = { header, body, }
  sqlite_point_bindings(header, body, (loan, fund, observer) => {
    let retain = !sqlite_point_observer_missing(observer)
    (namespace_name, key, low, high, present, missing, failed) => {
      let max_body_bytes = low.to_uint().to_int64() |
        (high.to_uint().to_int64() << 32)
      match points.read(loan, namespace_name, key, max_body_bytes, fund) {
        Ok(None) => {
          if retain {
            sqlite_retain_missing_point(observer, namespace_name, key)
          }
          missing
        }
        Ok(Some({ revision, body, })) => {
          if retain {
            sqlite_retain_record(observer, namespace_name, key, revision, body)
          }
          present(
            key,
            revision.to_uint().to_double(),
            (revision >> 32).to_uint().to_double(),
            body,
          )
        }
        Err(PointChanged | PointUnfunded) => failed
      }
    }
  })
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
extern "js" fn sqlite_point_body(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
) -> SqliteRow = "(statement, namespaceName, key, revision, bodyBytes) => statement.get(namespaceName, key, revision, bodyBytes)"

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
  read : (
    () -> NodeSqliteLoanIdentity,
    (Double, Double) -> Bool,
    SqlitePointObserver,
  ) -> SqlitePointRead,
) -> SqlitePointBindings = "(header, body, read) => ({header, body, read})"

///|
extern "js" fn sqlite_point_observer_missing(
  observer : SqlitePointObserver,
) -> Bool = "(observer) => observer === undefined"

///|
extern "js" fn sqlite_retain_missing_point(
  observer : SqlitePointObserver,
  namespace_name : String,
  key : String,
) -> Unit = "(observer, namespace, key) => { observer({kind: 'absent', key: {namespace, key}}); }"

///|
extern "js" fn sqlite_retain_record(
  observer : SqlitePointObserver,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Unit = "(observer, namespace, key, revision, body) => { observer({kind: 'present', key: {namespace, key}, revision, body}); }"
