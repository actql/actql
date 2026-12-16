///|
/// Select the locator from the exact index admitted by the caller's Journal.
/// The selected key still needs the caller's ordinary Run authentication.
pub fn LocalJournalSqlite::find_run_definition_key(
  self : LocalJournalSqlite,
  definition_cid : String,
) -> Result[String?, LocalJournalSqliteIssue] {
  guard !self.closed && !self.database.get_autocommit() else {
    return Err(ConnectionUnavailable)
  }
  let wire = @utf8.encode(definition_cid)
  guard wire.length() > 0 &&
    wire.length() <= 512 &&
    !definition_cid.contains("\u{0000}") else {
    return Err(RowUnavailable)
  }
  self.with_statement(@batch.READ_RUN_DEFINITION_OWNER, [@sqlite.Text(wire)], statement => {
    self
    .step_row(statement)
    .bind(found => {
      if !found {
        return Ok(None)
      }
      guard statement.column(0) is @sqlite.Text(key) &&
        key.length() > 0 &&
        key.length() <= 512 else {
        return Err(RowUnavailable)
      }
      let key = @utf8.decode(key[:]) catch { _ => return Err(RowUnavailable) }
      self
      .step_row(statement)
      .bind(multiple => {
        if multiple {
          Err(OriginalChanged)
        } else {
          Ok(Some(key))
        }
      })
    })
  })
}

///|
/// The original read-evidence index selects only sizes for this exact request.
/// Inspect at most one row beyond the bound and return no body bytes.
pub fn LocalJournalSqlite::observe_evidence_usage(
  self : LocalJournalSqlite,
  request_wire : String,
  maximum : @host.ClientJournalPhysicalInventory,
) -> Result[@host.ClientJournalPhysicalInventory, LocalJournalSqliteIssue] {
  guard !self.closed && !self.database.get_autocommit() else {
    return Err(ConnectionUnavailable)
  }
  let wire = @utf8.encode(request_wire)
  guard wire.length() > 0 &&
    wire.length() <= 4096 &&
    maximum.rows >= 0L &&
    maximum.rows <= 64L &&
    maximum.body_bytes >= 0L &&
    maximum.body_bytes <= 65536L else {
    return Err(RowUnavailable)
  }
  self.with_statement(
    @batch.READ_JOURNAL_EVIDENCE_FOR_REQUEST,
    [@sqlite.Text(wire), @sqlite.Int64(maximum.rows + 1L)],
    statement => {
      let mut rows = 0L
      let mut body_bytes = 0L
      while true {
        match self.step_row(statement) {
          Ok(false) => return Ok({ rows, body_bytes, })
          Ok(true) => ()
          Err(issue) => return Err(issue)
        }
        guard statement.column(0) is @sqlite.Int64(length) &&
          length >= 1L &&
          length <= 65536L else {
          return Err(RowUnavailable)
        }
        if rows == maximum.rows || length > maximum.body_bytes - body_bytes {
          return Err(CapacityExceeded)
        }
        rows += 1L
        body_bytes += length
      } nobreak {
        Ok({ rows, body_bytes, })
      }
    },
  )
}
