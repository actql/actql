///|
fn observation_key_values(
  key : @host_sqlite.NativeJournalObservationKey,
) -> Array[@sqlite.SqlValue] {
  [
    journal_text(key.namespace_id),
    journal_text(key.authority_scope_cid),
    journal_text(key.definition_cid),
  ]
}

///|
fn observation_text(
  value : @sqlite.SqlValue,
) -> Result[String?, LocalJournalSqliteIssue] {
  match value {
    @sqlite.Null => Ok(None)
    @sqlite.Text(body) =>
      Ok(Some(@utf8.decode(body[:]))) catch {
        _ => Err(RowUnavailable)
      }
    _ => Err(RowUnavailable)
  }
}

///|
fn LocalJournalSqlite::observation_format_current(self : Self) -> Bool {
  self.read_one_integer(
    "SELECT singleton FROM main.client_observation_format WHERE version = 'actql-client-observation-custody/0.1'",
    [],
  )
  is Ok(Some(1L))
}

///|
fn LocalJournalSqlite::read_observation_original(
  self : Self,
  sql : String,
  key : @host_sqlite.NativeJournalObservationKey,
) -> Result[String?, LocalJournalSqliteIssue] {
  self.with_statement(
    sql,
    [journal_text(key.definition_cid), journal_text(key.namespace_id)],
    statement => {
      self
      .step_row(statement)
      .bind(found => {
        if found {
          observation_text(statement.column(0))
        } else {
          Ok(None)
        }
      })
    },
  )
}

///|
fn LocalJournalSqlite::read_observation_budget(
  self : Self,
  key : @host_sqlite.NativeJournalObservationKey,
) -> Result[
  @host_sqlite.NativeJournalObservationBudget?,
  LocalJournalSqliteIssue,
] {
  guard self.in_write else { return Err(WriteUnavailable) }
  let sql =
    #| SELECT CASE WHEN length(caller_request_id) <= 256 THEN caller_request_id END,
    #| CASE WHEN length(scope) <= 64 THEN scope END,
    #| CASE WHEN length(configuration_revision) <= 64 THEN configuration_revision END,
    #| CASE WHEN length(context_json) <= 256 THEN context_json
    #|      WHEN context_json IS NULL THEN NULL ELSE 'invalid' END,
    #| records, bytes,
    #| CASE WHEN length(owner_fact_key) <= 64 THEN owner_fact_key
    #|      WHEN owner_fact_key IS NULL THEN NULL ELSE 'invalid' END
    #| FROM main.client_observation_runs
    #| WHERE namespace_id = ?1 AND authority_scope_cid = ?2 AND run_definition_cid = ?3
  self.with_statement(sql, observation_key_values(key), statement => {
    match self.step_row(statement) {
      Ok(false) => return Ok(None)
      Err(issue) => return Err(issue)
      Ok(true) => ()
    }
    guard observation_text(statement.column(0)) is Ok(Some(request_id)) &&
      observation_text(statement.column(1)) is Ok(Some(scope)) &&
      observation_text(statement.column(2)) is Ok(Some(revision)) &&
      observation_text(statement.column(3)) is Ok(context) &&
      statement.column(4) is @sqlite.Int64(records) &&
      statement.column(5) is @sqlite.Int64(bytes) &&
      observation_text(statement.column(6)) is Ok(owner_fact) else {
      return Err(RowUnavailable)
    }
    Ok(
      Some({ request_id, scope, revision, context, records, bytes, owner_fact, }),
    )
  })
}

///|
fn LocalJournalSqlite::write_observation_budget(
  self : Self,
  sql : String,
  parameters : Array[@sqlite.SqlValue],
) -> Result[Bool, LocalJournalSqliteIssue] {
  guard self.in_write else { return Err(WriteUnavailable) }
  self.with_statement(sql, parameters, statement => {
    guard statement.execute() else { return Err(self.statement_issue()) }
    self.changed_rows().map(rows => rows == 1L)
  })
}

///|
fn LocalJournalSqlite::insert_observation_budget(
  self : Self,
  key : @host_sqlite.NativeJournalObservationKey,
  budget : @host_sqlite.NativeJournalObservationBudget,
  maximum : Int32,
) -> Result[Bool, LocalJournalSqliteIssue] {
  let parameters = observation_key_values(key)
  parameters.append([
    journal_text(budget.request_id),
    journal_text(budget.scope),
    journal_text(budget.revision),
    budget.context.map(journal_text).unwrap_or(@sqlite.Null),
    @sqlite.Int64(maximum.to_int64()),
  ])
  let sql =
    #| INSERT INTO client_observation_runs
    #| SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, 0, 0, NULL
    #| WHERE (SELECT count(*) FROM main.client_observation_runs) < ?8
    #| ON CONFLICT(namespace_id, authority_scope_cid, run_definition_cid) DO NOTHING
  self.write_observation_budget(sql, parameters)
}

///|
fn LocalJournalSqlite::charge_observation_budget(
  self : Self,
  key : @host_sqlite.NativeJournalObservationKey,
  bytes : Int64,
  fact : String?,
) -> Result[Bool, LocalJournalSqliteIssue] {
  let parameters = observation_key_values(key)
  parameters.append([
    @sqlite.Int64(bytes),
    fact.map(journal_text).unwrap_or(@sqlite.Null),
  ])
  let sql =
    #| UPDATE main.client_observation_runs SET records = records + 1,
    #|   bytes = bytes + ?4, owner_fact_key = COALESCE(?5, owner_fact_key)
    #| WHERE namespace_id = ?1 AND authority_scope_cid = ?2 AND run_definition_cid = ?3
  self.write_observation_budget(sql, parameters)
}
