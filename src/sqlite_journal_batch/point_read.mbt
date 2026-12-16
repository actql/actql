///|
pub(all) enum PointRead {
  PointBody(Int64?)
  PointHeader
  PointExtent
  PointOriginal(Int64, Int64)
}

///|
pub(all) enum PointRowIssue {
  InvalidPointRecord
  InvalidPointHeader
  PointOriginalChanged
  PointBodyTooLarge
}

///|
const POINT_TARGET : String = " WHERE namespace = ?1 AND record_key = ?2"

///|
let point_body_sql : String = "SELECT revision, body FROM actql_records" +
  POINT_TARGET

///|
let point_header_sql : String = "SELECT revision, length(body), typeof(body) = 'blob' FROM actql_records" +
  POINT_TARGET

///|
let point_original_sql : String = "SELECT revision, body, typeof(body) = 'blob' FROM actql_records" +
  POINT_TARGET

///|
const POINT_WITHOUT_SIBLINGS : String = " AND NOT EXISTS (SELECT 1 FROM main.actql_records WHERE namespace = ?1 AND record_key <> ?2)"

///|
/// A buffered adapter obtains the extent without transferring the body.
pub fn buffered_point_header_sql(singleton : Bool) -> String {
  if singleton {
    "SELECT revision, length(body) AS body_bytes FROM main.actql_records" +
    POINT_TARGET +
    POINT_WITHOUT_SIBLINGS
  } else {
    "SELECT record_key, revision, length(body) AS body_bytes FROM main.actql_records" +
    POINT_TARGET
  }
}

///|
/// Restrict SQLite's materialized result to the original admitted extent.
pub fn buffered_point_copy_sql(singleton : Bool) -> String {
  let query = "SELECT body FROM main.actql_records" +
    POINT_TARGET +
    " AND revision = ?3 AND length(body) = ?4"
  if singleton {
    query + POINT_WITHOUT_SIBLINGS
  } else {
    query
  }
}

///|
pub fn PointRead::select(self : PointRead) -> Selection {
  match self {
    PointBody(_) => { sql: point_body_sql, reuse: true, }
    PointHeader | PointExtent => { sql: point_header_sql, reuse: false, }
    PointOriginal(_, _) => { sql: point_original_sql, reuse: false, }
  }
}

///|
pub fn PointRead::metadata_only(self : PointRead) -> Bool {
  self is (PointHeader | PointExtent)
}

///|
/// Validate the row before the adapter copies its body. The extent-only
/// reader describes the row even above the database's ordinary byte ceiling.
pub fn PointRead::validate_row(
  self : PointRead,
  database_limit : Int64,
  revision : Int64,
  body_bytes : Int64,
  storage_is_blob : Bool,
) -> Result[Unit, PointRowIssue] {
  let valid_geometry = revision >= 0L &&
    body_bytes >= 0L &&
    body_bytes <= 2147483647L
  match self {
    PointHeader | PointExtent => {
      guard valid_geometry &&
        storage_is_blob &&
        (self is PointExtent || body_bytes <= database_limit) else {
        return Err(InvalidPointHeader)
      }
      Ok(())
    }
    PointBody(limit) => {
      guard valid_geometry && body_bytes <= database_limit else {
        return Err(InvalidPointRecord)
      }
      if limit is Some(ceiling) && body_bytes > ceiling {
        Err(PointBodyTooLarge)
      } else {
        Ok(())
      }
    }
    PointOriginal(expected_revision, expected_bytes) => {
      guard valid_geometry else { return Err(InvalidPointRecord) }
      if revision != expected_revision ||
        body_bytes != expected_bytes ||
        !storage_is_blob {
        Err(PointOriginalChanged)
      } else {
        Ok(())
      }
    }
  }
}

///|
/// Buffers only a body within the existing copy budget, in the same statement
/// that selects the key and its geometry.
pub fn bounded_point_row_sql() -> String {
  BOUNDED_BODY_ROW_PROJECTION + " FROM main.actql_records" + POINT_TARGET
}
