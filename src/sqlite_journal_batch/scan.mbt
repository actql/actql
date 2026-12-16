///|
pub(all) enum Scan {
  Read(Int64?)
  Observe
  CopyOriginal(Int64, Int64)
}

///|
pub(all) enum ScanRowIssue {
  InvalidScanRecord
  ScanOriginalChanged
  ScanBodyTooLarge
}

///|
pub(all) struct Selection {
  sql : String
  reuse : Bool
}

///|
const SCAN_SUFFIX : String = " FROM actql_records WHERE namespace = ?1 AND record_key > ?2 ORDER BY record_key COLLATE BINARY LIMIT 1"

///|
let scan_read_sql : String = "SELECT record_key, revision, body, typeof(body) = 'blob'" +
  SCAN_SUFFIX

///|
let scan_header_sql : String = "SELECT record_key, revision, length(body), typeof(body) = 'blob'" +
  SCAN_SUFFIX

///|
let scan_exact_sql : String = "SELECT record_key, revision, body, typeof(body) = 'blob', CAST(record_key AS BLOB) = CAST(?3 AS BLOB)" +
  SCAN_SUFFIX

///|
const BUFFERED_SCAN_NEXT : String = "FROM main.actql_records WHERE namespace = ?1 AND record_key > ?2 ORDER BY record_key LIMIT 1"

///|
/// Buffered SQLite drivers materialize each returned column before the caller
/// can inspect it. The header and guarded copy therefore use separate replies.
pub fn buffered_scan_header_sql() -> String {
  "SELECT record_key, revision, length(body) AS body_bytes " +
  BUFFERED_SCAN_NEXT
}

///|
pub fn buffered_scan_copy_sql() -> String {
  "SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?3 AND revision = ?4 AND length(body) = ?5 AND record_key = (SELECT record_key " +
  BUFFERED_SCAN_NEXT +
  ")"
}

///|
pub fn buffered_scan_keys_sql(max_key : Bool, upper_bound : Bool) -> String {
  let projection = if max_key {
    "CASE WHEN length(CAST(record_key AS BLOB)) <= ? THEN record_key ELSE '' END AS record_key"
  } else {
    "record_key"
  }
  let upper = if upper_bound { " AND record_key < ?" } else { "" }
  "SELECT \{projection} FROM actql_records WHERE namespace = ? AND record_key > ?\{upper} ORDER BY actql_records.record_key LIMIT ?"
}

///|
/// SQL always selects the next key before checking an observed original. A
/// newly inserted predecessor must cause a mismatch, not be filtered out.
pub fn Scan::select(self : Scan, namespace_name : String) -> Selection {
  match self {
    Read(None) if namespace_name == PRIVATE_EFFECT_RESULT_NAMESPACE =>
      { sql: READ_PRIVATE_EFFECT_RESULT_RECOVERY, reuse: false, }
    Read(_) => { sql: scan_read_sql, reuse: true, }
    Observe => { sql: scan_header_sql, reuse: false, }
    CopyOriginal(_, _) => { sql: scan_exact_sql, reuse: false, }
  }
}

///|
pub fn Scan::observes_only(self : Scan) -> Bool {
  self is Observe
}

///|
pub fn Scan::validate_row(
  self : Scan,
  database_limit : Int64,
  key_bytes : Int32,
  revision : Int64,
  body_bytes : Int64,
  storage_is_blob : Bool,
  original_key_matches : Bool,
) -> Result[Unit, ScanRowIssue] {
  guard key_bytes > 0 && key_bytes <= 512 else { return Err(InvalidScanRecord) }
  self.validate_selected(
    database_limit, revision, body_bytes, storage_is_blob, original_key_matches,
  )
}

///|
/// Interpret the rest of the selected row after checking or bounding its key.
pub fn Scan::validate_selected(
  self : Scan,
  database_limit : Int64,
  revision : Int64,
  body_bytes : Int64,
  storage_is_blob : Bool,
  original_key_matches : Bool,
) -> Result[Unit, ScanRowIssue] {
  guard revision >= 0L && body_bytes >= 0L && body_bytes <= 2147483647L else {
    return Err(InvalidScanRecord)
  }
  match self {
    Read(_) if body_bytes > database_limit => Err(InvalidScanRecord)
    Read(Some(limit)) if body_bytes > limit => Err(ScanBodyTooLarge)
    Read(_) => Ok(())
    _ if !storage_is_blob => Err(InvalidScanRecord)
    CopyOriginal(expected_revision, expected_bytes) if !original_key_matches ||
      revision != expected_revision ||
      body_bytes != expected_bytes => Err(ScanOriginalChanged)
    _ => Ok(())
  }
}

///|
const BOUNDED_BODY_ROW_PROJECTION : String = "SELECT CASE WHEN length(CAST(record_key AS BLOB)) <= 512 THEN record_key END, revision, length(body), typeof(body) = 'blob', CASE WHEN typeof(body) = 'blob' AND length(body) <= ?3 THEN body END"

///|
pub fn bounded_scan_row_sql(
  namespace_name : String,
  use_recovery_index : Bool,
) -> String {
  let selection = if use_recovery_index &&
    namespace_name == PRIVATE_EFFECT_RESULT_NAMESPACE {
    PRIVATE_EFFECT_RESULT_RECOVERY_SELECTION
  } else {
    BUFFERED_SCAN_NEXT
  }
  BOUNDED_BODY_ROW_PROJECTION + " " + selection
}
