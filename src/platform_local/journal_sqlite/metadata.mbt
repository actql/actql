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
  self.observe_selected_evidence_usage(
    @batch.READ_JOURNAL_EVIDENCE_FOR_REQUEST,
    request_wire,
    maximum,
  )
}

///|
pub fn LocalJournalSqlite::observe_publication_evidence_usage(
  self : LocalJournalSqlite,
  scope_cid : String,
  maximum : @host.ClientJournalPhysicalInventory,
) -> Result[@host.ClientJournalPhysicalInventory, LocalJournalSqliteIssue] {
  guard scope_cid.has_prefix("sha256:") &&
    scope_cid.length() == 71 &&
    scope_cid[7:]
    .iter()
    .all(c => ('0' <= c && c <= '9') || ('a' <= c && c <= 'f')) else {
    return Err(RowUnavailable)
  }
  self.observe_selected_evidence_usage(
    @batch.READ_JOURNAL_EVIDENCE_FOR_SCOPE,
    scope_cid,
    maximum,
  )
}

///|
fn LocalJournalSqlite::observe_selected_evidence_usage(
  self : LocalJournalSqlite,
  query : String,
  key : String,
  maximum : @host.ClientJournalPhysicalInventory,
) -> Result[@host.ClientJournalPhysicalInventory, LocalJournalSqliteIssue] {
  guard !self.closed && !self.database.get_autocommit() else {
    return Err(ConnectionUnavailable)
  }
  let wire = @utf8.encode(key)
  guard wire.length() > 0 &&
    wire.length() <= 4096 &&
    maximum.rows >= 0L &&
    maximum.body_bytes >= 0L else {
    return Err(RowUnavailable)
  }
  self.with_statement(
    query,
    [
      @sqlite.Text(wire),
      @sqlite.Int64(maximum.rows.min(9223372036854775806L) + 1L),
    ],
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
          length <= @host.CLIENT_READ_EVIDENCE_PACKET_BYTES.to_int64() else {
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

///|
fn LocalJournalSqlite::read_one_integer(
  self : LocalJournalSqlite,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
) -> Result[Int64?, LocalJournalSqliteIssue] {
  self.with_statement(sql, parameters, statement => {
    match self.step_row(statement) {
      Ok(false) => return Ok(None)
      Err(issue) => return Err(issue)
      Ok(true) => ()
    }
    guard statement.column(0) is @sqlite.Int64(value) && value >= 0L else {
      return Err(RowUnavailable)
    }
    self
    .step_row(statement)
    .bind(extra => if extra { Err(OriginalChanged) } else { Ok(Some(value)) })
  })
}

///|
pub fn LocalJournalSqlite::lookup_claim_ordinal(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
) -> Result[Int64?, LocalJournalSqliteIssue] {
  self.read_one_integer(
    "SELECT ordinal FROM main.actql_claims WHERE namespace = ?1 AND claim_key = ?2",
    [journal_text(key.namespace_name), journal_text(key.key)],
  )
}

///|
pub fn LocalJournalSqlite::claim_ordinal(
  self : LocalJournalSqlite,
  key : @host.ClientJournalPhysicalKey,
  maximum : Int64,
) -> Result[(Int64, Bool), LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  match self.lookup_claim_ordinal(key) {
    Ok(Some(ordinal)) => return Ok((ordinal, false))
    Err(issue) => return Err(issue)
    Ok(None) => ()
  }
  let tail = self.read_one_integer(
    "SELECT COALESCE(MAX(ordinal), 0) FROM main.actql_claims WHERE namespace = ?1",
    [journal_text(key.namespace_name)],
  )
  tail.bind(previous => {
    guard previous is Some(old) else { return Err(RowUnavailable) }
    guard @arithmetic.journal_next_claim_ordinal(old, maximum) is Some(ordinal) else {
      return Err(CapacityExceeded)
    }
    self
    .write_one_usage(
      "INSERT INTO main.actql_claims(namespace, claim_key, ordinal) VALUES(?1, ?2, ?3)",
      [
        journal_text(key.namespace_name),
        journal_text(key.key),
        @sqlite.Int64(ordinal),
      ],
    )
    .map(_ => (ordinal, true))
  })
}

///|
pub fn LocalJournalSqlite::submitted_name_census(
  self : LocalJournalSqlite,
) -> Result[Int64, LocalJournalSqliteIssue] {
  guard !self.closed && !self.database.get_autocommit() else {
    return Err(ConnectionUnavailable)
  }
  self
  .read_one_integer(
    "SELECT count(*) FROM main.actql_records WHERE namespace = ?1",
    [journal_text(@batch.SUBMISSION_NAMES_NAMESPACE)],
  )
  .bind(value => {
    match value {
      Some(count) => Ok(count)
      None => Err(RowUnavailable)
    }
  })
}

///|
pub fn LocalJournalSqlite::database_usage(
  self : LocalJournalSqlite,
) -> Result[(Int64, Int64, Int64), LocalJournalSqliteIssue] {
  self.with_statement(
    "SELECT count(*), coalesce(sum(length(body)), 0), (SELECT count(*) FROM main.actql_capacity) FROM main.actql_records",
    [],
    statement => {
      match self.step_row(statement) {
        Err(issue) => return Err(issue)
        Ok(false) => return Err(RowUnavailable)
        Ok(true) => ()
      }
      guard statement.column(0) is @sqlite.Int64(rows) &&
        statement.column(1) is @sqlite.Int64(bytes) &&
        statement.column(2) is @sqlite.Int64(reservations) else {
        return Err(RowUnavailable)
      }
      Ok((rows, bytes, reservations))
    },
  )
}
