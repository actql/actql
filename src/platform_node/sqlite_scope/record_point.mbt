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
fn SqliteRecordPoints::read(
  self : Self,
  loan : () -> NodeSqliteLoanIdentity,
  target : @host.ClientJournalPhysicalBodyTarget,
  fund : (Double, Double) -> Bool,
) -> Result[@host.ClientJournalPhysicalRow?, SqlitePointIssue] {
  ignore(loan())
  let target_key = target.key
  let header = sqlite_point_header(
    self.header,
    target_key.namespace_name,
    target_key.key,
  )
  if sqlite_row_missing(header) {
    return Ok(None)
  }
  let key = sqlite_header_key(header)
  let revision = sqlite_header_revision(header)
  let extent = sqlite_header_extent(header)
  guard sqlite_value_kind(key) == "string" &&
    sqlite_value_kind(revision) == "bigint" &&
    sqlite_value_kind(extent) == "bigint" else {
    return Err(PointChanged)
  }
  let key = sqlite_text_value(key)
  let revision = sqlite_integer_value(revision)
  let extent = sqlite_integer_value(extent)
  guard key == target_key.key &&
    revision >= 0L &&
    extent >= 0L &&
    extent <= target.max_body_bytes else {
    return Err(PointChanged)
  }
  let words = @host.client_journal_physical_split_word64(
    extent.reinterpret_as_uint64(),
  )
  guard fund(words.low.to_double(), words.high.to_double()) else {
    return Err(PointUnfunded)
  }
  ignore(loan())
  let row = sqlite_point_body(
    self.body,
    target_key.namespace_name,
    key,
    revision,
    extent,
  )
  guard !sqlite_row_missing(row) else { return Err(PointChanged) }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return Err(PointChanged) }
  Ok(Some({ key, revision, body: sqlite_bytes_value(body), }))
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
      let max_body_bytes = @host.client_journal_physical_join_word64({
        low: low.to_uint(),
        high: high.to_uint(),
      }).reinterpret_as_int64()
      match
        points.read(
          loan,
          { key: { namespace_name, key, }, max_body_bytes, },
          fund,
        ) {
        Ok(None) => {
          if retain {
            sqlite_retain_missing_point(observer, namespace_name, key)
          }
          missing
        }
        Ok(Some(row)) => {
          if retain {
            sqlite_retain_record(
              observer,
              namespace_name,
              row.key,
              row.revision,
              row.body,
            )
          }
          let words = @host.client_journal_physical_split_word64(
            row.revision.reinterpret_as_uint64(),
          )
          present(
            row.key,
            words.low.to_double(),
            words.high.to_double(),
            row.body,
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
extern "js" fn sqlite_value_kind(value : SqliteValue) -> String = "(value) => typeof value"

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
