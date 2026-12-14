///|
/// The linked SQLite provider owns the wait and each physical statement
/// attempt. A refusal never grants permission to reissue an operation.
pub const NATIVE_BUSY_TIMEOUT_MS : Int32 = 5000

///|
const SQLITE_OK : Int32 = 0

///|
const SQLITE_BUSY : Int32 = 5

///|
const SQLITE_LOCKED : Int32 = 6

///|
const SQLITE_CONSTRAINT : Int32 = 19

///|
const SQLITE_DONE : Int32 = 101

///|
pub fn sqlite_contention(code : Int32) -> Bool {
  let primary = code & 0xff
  code >= 0 && (primary == SQLITE_BUSY || primary == SQLITE_LOCKED)
}

///|
pub(all) enum RecordMutation {
  InsertRecord
  ReplaceRecord(Int64)
  RemoveRecord(Int64)
}

///|
pub(all) struct MutationStatement {
  sql : Bytes
  body_slot : Int32
  revision_slot : Int32
  revision : Int64
}

///|
pub(all) enum MutationIssue {
  MutationBodyTooLarge
  MutationCollision
  MutationBusy
  MutationSqlFailure
  MutationUnexpectedCount
  MutationReplyLost
}

///|
pub fn RecordMutation::select(self : RecordMutation) -> MutationStatement {
  match self {
    InsertRecord =>
      {
        sql: b"INSERT INTO actql_records(namespace, record_key, revision, body) VALUES(?1, ?2, 0, ?3)",
        body_slot: 3,
        revision_slot: 0,
        revision: 0L,
      }
    ReplaceRecord(revision) =>
      {
        sql: b"UPDATE actql_records SET revision = revision + 1, body = ?3 WHERE namespace = ?1 AND record_key = ?2 AND revision = ?4",
        body_slot: 3,
        revision_slot: 4,
        revision,
      }
    RemoveRecord(revision) =>
      {
        sql: b"DELETE FROM actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND body = ?4",
        body_slot: 4,
        revision_slot: 3,
        revision,
      }
  }
}

///|
pub fn RecordMutation::admit(
  self : RecordMutation,
  maximum : Int64,
  body_bytes : Int64,
) -> Result[Unit, MutationIssue] {
  guard body_bytes >= 0L && body_bytes <= maximum else {
    return Err(MutationBodyTooLarge)
  }
  match self {
    ReplaceRecord(revision) if revision < 0L || revision == 9223372036854775807L =>
      Err(MutationCollision)
    RemoveRecord(revision) if revision < 0L => Err(MutationCollision)
    _ => Ok(())
  }
}

///|
/// Interpret the count from the original write, regardless of which SQLite
/// driver executed its statement.
pub fn RecordMutation::changed_rows(
  self : RecordMutation,
  changes : Int64,
) -> Result[Unit, MutationIssue] {
  if changes == 1L {
    Ok(())
  } else if self is InsertRecord {
    Err(MutationUnexpectedCount)
  } else {
    Err(MutationCollision)
  }
}

///|
/// Return the revision after an admitted original write has been acknowledged.
pub fn RecordMutation::acknowledged_revision(self : RecordMutation) -> Int64 {
  match self {
    ReplaceRecord(revision) => revision + 1L
    _ => 0L
  }
}

///|
pub fn RecordMutation::outcome(
  self : RecordMutation,
  status : Int32,
  finished : Int32,
  changes : Int64,
  stepped : Bool,
  reply_lost : Bool,
) -> Result[Int64, MutationIssue] {
  let expected = if stepped { SQLITE_DONE } else { SQLITE_OK }
  if status != expected {
    if sqlite_contention(status) {
      return Err(MutationBusy)
    }
    if stepped &&
      (status & 0xff) == SQLITE_CONSTRAINT &&
      !(self is RemoveRecord(_)) {
      return Err(MutationCollision)
    }
    return Err(MutationSqlFailure)
  }
  if stepped {
    match self.changed_rows(changes) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if finished != SQLITE_OK {
    return Err(
      if sqlite_contention(finished) {
        MutationBusy
      } else {
        MutationSqlFailure
      },
    )
  }
  if reply_lost {
    return Err(MutationReplyLost)
  }
  Ok(self.acknowledged_revision())
}
