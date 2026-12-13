///|
pub(all) enum Scan {
  Read(Int64?)
  Observe
  CopyOriginal(Int64, Int64)
}

///|
pub(all) enum RowIssue {
  InvalidRecord
  OriginalChanged
  BodyTooLarge
}

///|
pub(all) struct Header {
  revision : Int64
  body_bytes : Int64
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
  header : Header,
  storage_is_blob : Bool,
  original_key_matches : Bool,
) -> Result[Unit, RowIssue] {
  let { revision, body_bytes, } = header
  guard key_bytes > 0 &&
    key_bytes <= 512 &&
    revision >= 0L &&
    body_bytes >= 0L &&
    body_bytes <= 2147483647L else {
    return Err(InvalidRecord)
  }
  match self {
    Read(_) if body_bytes > database_limit => Err(InvalidRecord)
    Read(Some(limit)) if body_bytes > limit => Err(BodyTooLarge)
    Read(_) => Ok(())
    _ if !storage_is_blob => Err(InvalidRecord)
    CopyOriginal(expected_revision, expected_bytes) if !original_key_matches ||
      revision != expected_revision ||
      body_bytes != expected_bytes => Err(OriginalChanged)
    _ => Ok(())
  }
}
