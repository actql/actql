///|
/// The Node representation of a successful header or an absent point.
#external
pub type SqlitePointHeader

///|
#export_name("clientBindNodeSqlitePointHeader")
pub fn client_bind_node_sqlite_point_header(
  database : SqliteDatabase,
  sql : String,
) -> (String, String) -> SqlitePointHeader {
  let statement = sqlite_prepare_record(database, sql)
  sqlite_read_integer_columns(statement)
  (namespace_name, key) => sqlite_point_header(statement, namespace_name, key)
}

///|
#export_name("clientBindNodeSqlitePointBody")
pub fn client_bind_node_sqlite_point_body(
  database : SqliteDatabase,
  sql : String,
) -> (String, String, Int64, Int64) -> Bytes {
  let statement = sqlite_prepare_record(database, sql)
  (namespace_name, key, revision, body_bytes) => {
    sqlite_point_body(statement, namespace_name, key, revision, body_bytes)
  }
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
) -> SqlitePointHeader =
  #|(statement, namespaceName, key) => {
  #|  const row = statement.get(namespaceName, key);
  #|  if (row === undefined) return undefined;
  #|  const {record_key: recordKey, revision, body_bytes: bodyBytes} = row;
  #|  if (typeof recordKey !== 'string' || typeof revision !== 'bigint' ||
  #|      typeof bodyBytes !== 'bigint' || revision < 0n || bodyBytes < 0n) {
  #|    throw new Error('LocalSqliteRecordHeaderUnavailable');
  #|  }
  #|  return Object.freeze({key: recordKey, revision, bodyBytes});
  #|}

///|
extern "js" fn sqlite_point_body(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
) -> Bytes =
  #|(statement, namespaceName, key, revision, bodyBytes) => {
  #|  const row = statement.get(namespaceName, key, revision, bodyBytes);
  #|  if (!(row?.body instanceof Uint8Array)) throw new Error('LocalSqliteRecordChanged');
  #|  return row.body;
  #|}
