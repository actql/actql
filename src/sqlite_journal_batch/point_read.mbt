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
const POINT_BODY_SQL : String = "SELECT revision, body FROM actql_records WHERE namespace = ?1 AND record_key = ?2"

///|
const POINT_HEADER_SQL : String = "SELECT revision, length(body), typeof(body) = 'blob' FROM actql_records WHERE namespace = ?1 AND record_key = ?2"

///|
const POINT_ORIGINAL_SQL : String = "SELECT revision, body, typeof(body) = 'blob' FROM actql_records WHERE namespace = ?1 AND record_key = ?2"

///|
pub fn PointRead::select(self : PointRead) -> Selection {
  match self {
    PointBody(_) => { sql: POINT_BODY_SQL, reuse: true, }
    PointHeader | PointExtent => { sql: POINT_HEADER_SQL, reuse: false, }
    PointOriginal(_, _) => { sql: POINT_ORIGINAL_SQL, reuse: false, }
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
