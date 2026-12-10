///|
/// Select a bounded page without materializing the excluded initial rows.
/// A returned empty key reports an over-sized key to the caller.
pub fn SqliteRecordLoan::keys_after_except_initial_shape(
  self : Self,
  namespace_name : String,
  after : String,
  limit : Int32,
  max_key_bytes : Int32,
  excluded_key_bytes : Int32,
  excluded_body_bytes : Int32,
) -> FixedArray[String] {
  self.require_current()
  let scan = sqlite_prepare_record(
    self.database,
    (
      #|SELECT CASE WHEN length(CAST(record_key AS BLOB)) <= ? THEN record_key ELSE '' END AS record_key
      #|FROM actql_records WHERE namespace = ? AND record_key > ?
      #|AND NOT (revision = 0 AND length(CAST(record_key AS BLOB)) = ? AND length(body) = ?)
      #|ORDER BY actql_records.record_key LIMIT ?
    ),
  )
  sqlite_key_shape_rows(
    scan, max_key_bytes, namespace_name, after, excluded_key_bytes, excluded_body_bytes,
    limit,
  ).map(row => sqlite_text_value(sqlite_header_key(row)))
}

///|
extern "js" fn sqlite_key_shape_rows(
  scan : SqliteStatement,
  max_key_bytes : Int32,
  namespace_name : String,
  after : String,
  excluded_key_bytes : Int32,
  excluded_body_bytes : Int32,
  limit : Int32,
) -> FixedArray[SqliteRow] = "(scan, maximum, namespaceName, after, keyBytes, bodyBytes, limit) => scan.all(maximum, namespaceName, after, keyBytes, bodyBytes, limit)"
