///|
fn journal_text(value : String) -> @sqlite.SqlValue {
  @sqlite.Text(@utf8.encode(value))
}

///|
pub fn LocalJournalSqlite::observe_header(
  self : LocalJournalSqlite,
  target : @host.ClientJournalPhysicalReadTarget,
) -> Result[@host.ClientJournalPhysicalHeader?, LocalJournalSqliteIssue] {
  let (selection, original, after) = match target {
    @host.ReadKey(original) => (@batch.PointExtent.select(), original, false)
    @host.ReadAfter(original) =>
      (@batch.Observe.select(original.namespace_name), original, true)
  }
  self.with_statement(
    selection.sql,
    [journal_text(original.namespace_name), journal_text(original.key)],
    statement => {
      match self.step_row(statement) {
        Ok(false) => return Ok(None)
        Err(issue) => return Err(issue)
        Ok(true) => ()
      }
      let base = if after { 1 } else { 0 }
      guard statement.column(base) is @sqlite.Int64(revision) &&
        statement.column(base + 1) is @sqlite.Int64(body_bytes) else {
        return Err(RowUnavailable)
      }
      let storage_is_blob = statement.column(base + 2) is @sqlite.Int64(1L)
      let key = if after {
        guard statement.column(0) is @sqlite.Text(raw_key) &&
          @batch.Observe.validate_row(
            2147483647L,
            raw_key.length(),
            revision,
            body_bytes,
            storage_is_blob,
            true,
          )
          is Ok(_) else {
          return Err(RowUnavailable)
        }
        @utf8.decode(raw_key[:]) catch {
          _ => return Err(RowUnavailable)
        }
      } else {
        guard @batch.PointExtent.validate_row(
            2147483647L, revision, body_bytes, storage_is_blob,
          )
          is Ok(_) else {
          return Err(RowUnavailable)
        }
        original.key
      }
      Ok(Some({ key, revision, body_bytes, }))
    },
  )
}

///|
/// The SQL bounds the copy to the admitted extent before the binding can
/// materialize the BLOB. A new predecessor invalidates a scanned original.
pub fn LocalJournalSqlite::read_exact_body(
  self : LocalJournalSqlite,
  target : @host.ClientJournalPhysicalReadTarget,
  original : @host.ClientJournalPhysicalHeader,
) -> Result[@host.ClientJournalPhysicalRow, LocalJournalSqliteIssue] {
  let (sql, parameters) = match target {
    @host.ReadKey(key) => {
      guard key.key == original.key else { return Err(OriginalChanged) }
      (
        @batch.buffered_point_copy_sql(false),
        [
          journal_text(key.namespace_name),
          journal_text(key.key),
          @sqlite.Int64(original.revision),
          @sqlite.Int64(original.body_bytes),
        ],
      )
    }
    @host.ReadAfter(key) =>
      (
        @batch.buffered_scan_copy_sql(),
        [
          journal_text(key.namespace_name),
          journal_text(key.key),
          journal_text(original.key),
          @sqlite.Int64(original.revision),
          @sqlite.Int64(original.body_bytes),
        ],
      )
  }
  self.with_statement(sql, parameters, statement => {
    match self.step_row(statement) {
      Ok(false) => return Err(OriginalChanged)
      Err(issue) => return Err(issue)
      Ok(true) => ()
    }
    guard statement.column(0) is @sqlite.Blob(body) &&
      body.length().to_int64() == original.body_bytes else {
      return Err(OriginalChanged)
    }
    Ok({ key: original.key, revision: original.revision, body, })
  })
}

///|
pub fn LocalJournalSqlite::read_row(
  self : LocalJournalSqlite,
  target : @host.ClientJournalPhysicalReadTarget,
  max_body_bytes : Int64,
  use_recovery_index~ : Bool = false,
) -> Result[@host.ClientJournalPhysicalRow?, LocalJournalSqliteIssue] {
  let (key, sql) = match target {
    @host.ReadKey(key) => (key, @batch.bounded_point_row_sql())
    @host.ReadAfter(key) =>
      (key, @batch.bounded_scan_row_sql(key.namespace_name, use_recovery_index))
  }
  self.with_statement(
    sql,
    [
      journal_text(key.namespace_name),
      journal_text(key.key),
      @sqlite.Int64(max_body_bytes),
    ],
    statement => {
      match self.step_row(statement) {
        Ok(false) => return Ok(None)
        Err(issue) => return Err(issue)
        Ok(true) => ()
      }
      guard statement.column(0) is @sqlite.Text(raw_key) &&
        raw_key.length() > 0 &&
        raw_key.length() <= 512 &&
        statement.column(1) is @sqlite.Int64(revision) &&
        revision >= 0L &&
        statement.column(2) is @sqlite.Int64(body_bytes) &&
        body_bytes >= 0L &&
        body_bytes <= 2147483647L &&
        statement.column(3) is @sqlite.Int64(1L) else {
        return Err(RowUnavailable)
      }
      if body_bytes > max_body_bytes {
        return Err(BodyTooLarge)
      }
      guard statement.column(4) is @sqlite.Blob(body) &&
        body.length().to_int64() == body_bytes else {
        return Err(RowUnavailable)
      }
      let name = @utf8.decode(raw_key[:]) catch {
        _ => return Err(RowUnavailable)
      }
      Ok(Some({ key: name, revision, body, }))
    },
  )
}

///|
pub fn LocalJournalSqlite::mutate_record(
  self : LocalJournalSqlite,
  mutation : @batch.RecordMutation,
  target : @host.ClientJournalPhysicalKey,
  body : Bytes,
  max_body_bytes : Int64,
  single_statement~ : Bool = false,
) -> Result[Int64, LocalJournalSqliteIssue] {
  guard self.in_write ||
    (
      single_statement &&
      !self.closed &&
      self.database.get_autocommit() &&
      !(mutation is @batch.RemoveRecord(_))
    ) else {
    return Err(WriteUnavailable)
  }
  if mutation.admit(max_body_bytes, body.length().to_int64()) is Err(issue) {
    return Err(MutationRefused(issue))
  }
  let selected = mutation.select()
  let sql = @utf8.decode(selected.sql[:]) catch {
    _ => return Err(RowUnavailable)
  }
  let parameters = [
    journal_text(target.namespace_name),
    journal_text(target.key),
  ]
  match mutation {
    @batch.InsertRecord => parameters.push(@sqlite.Blob(body))
    @batch.ReplaceRecord(revision) => {
      parameters.push(@sqlite.Blob(body))
      parameters.push(@sqlite.Int64(revision))
    }
    @batch.RemoveRecord(revision) => {
      parameters.push(@sqlite.Int64(revision))
      parameters.push(@sqlite.Blob(body))
    }
  }
  self.execute_record_mutation(sql, parameters, mutation)
}

///|
/// Stage one counted successor in the enclosing Write. Bind the original
/// body in the UPDATE so a stale witness cannot be replaced at the same revision.
fn LocalJournalSqlite::replace_exact_record(
  self : Self,
  replacement : @host.ClientJournalPhysicalExactReplacement,
  max_body_bytes : Int64,
) -> Result[Unit, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let { original: { namespace_name, row, }, revision, body, } = replacement
  guard revision > row.revision else { return Err(OriginalChanged) }
  let mutation : @batch.RecordMutation = ReplaceRecord(row.revision)
  if mutation.admit(max_body_bytes, body.length().to_int64()) is Err(issue) {
    return Err(MutationRefused(issue))
  }
  self
  .execute_record_mutation(
    "UPDATE actql_records SET revision = ?3, body = ?4 WHERE namespace = ?1 AND record_key = ?2 AND revision = ?5 AND body = ?6",
    [
      journal_text(namespace_name),
      journal_text(row.key),
      @sqlite.Int64(revision),
      @sqlite.Blob(body),
      @sqlite.Int64(row.revision),
      @sqlite.Blob(row.body),
    ],
    mutation,
  )
  .map(_ => ())
}

///|
fn LocalJournalSqlite::execute_record_mutation(
  self : Self,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
  mutation : @batch.RecordMutation,
) -> Result[Int64, LocalJournalSqliteIssue] {
  self.with_statement(sql, parameters, statement => {
    let issued = statement.execute()
    let status = if issued { 101 } else { self.database.extended_errcode() }
    let changes = if issued {
      match self.changed_rows() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    } else {
      0L
    }
    mutation
    .outcome(status, 0, changes, true, false)
    .map_err(issue => MutationRefused(issue))
  })
}

///|
/// Apply the ordinary Run mutations only after their exact guards match in
/// this caller-owned Write. The caller still observes the eventual COMMIT.
pub fn LocalJournalSqlite::stage_run_mutations(
  self : LocalJournalSqlite,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
  mutations : FixedArray[@host.ClientJournalPhysicalMutation],
  max_body_bytes : Int64,
) -> Result[Unit, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  if !guards.is_empty() {
    match self.match_exact_rows(guards) {
      Ok(true) => ()
      Ok(false) => return Err(OriginalChanged)
      Err(issue) => return Err(issue)
    }
  }
  @host.stage_client_journal_mutations(
    mutations,
    mutation => {
      let change = match mutation.expected_revision {
        None => @batch.InsertRecord
        Some(revision) => @batch.ReplaceRecord(revision)
      }
      match
        self.mutate_record(
          change,
          mutation.target,
          mutation.body,
          max_body_bytes,
        ) {
        Ok(_) => Ok(true)
        Err(MutationRefused(@batch.MutationCollision)) => Ok(false)
        Err(issue) => Err(issue)
      }
    },
    original => self.match_exact_rows([original]),
    OriginalChanged,
  )
}
