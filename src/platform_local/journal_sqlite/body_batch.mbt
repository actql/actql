///|
fn append_guards(
  bindings : Array[@sqlite.SqlValue],
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Unit {
  for guard_row in guards {
    let { namespace_name, row, } = guard_row
    bindings.push(journal_text(namespace_name))
    bindings.push(journal_text(row.key))
    bindings.push(@sqlite.Int64(row.revision))
    bindings.push(@sqlite.Blob(row.body))
  }
}

///|
pub fn LocalJournalSqlite::match_exact_rows(
  self : LocalJournalSqlite,
  guards : FixedArray[@host.ClientJournalPhysicalExactRow],
) -> Result[Bool, LocalJournalSqliteIssue] {
  guard guards.length() <= @batch.BATCH_SLOTS else {
    return Err(RowUnavailable)
  }
  let bindings = []
  append_guards(bindings, guards)
  self.with_statement(@batch.select_exact_guards(guards.length()), bindings, statement => {
    self.step_row(statement)
  })
}

///|
pub fn LocalJournalSqlite::read_body_batch(
  self : LocalJournalSqlite,
  batch : @host.ClientJournalPhysicalBodyBatch,
) -> Result[
  @host.ClientJournalPhysicalBodyBatchResult[LocalJournalSqliteIssue],
  LocalJournalSqliteIssue,
] {
  guard batch.targets.length() <= @batch.BATCH_SLOTS &&
    batch.exact.length() <= @batch.BATCH_SLOTS &&
    batch.max_response_bytes >= 0L else {
    return Err(RowUnavailable)
  }
  let bindings = []
  let targets : Array[@batch.Target] = []
  for target in batch.targets {
    guard target.max_body_bytes >= 0L else { return Err(RowUnavailable) }
    let { namespace_name, key, } = target.key
    bindings.push(journal_text(namespace_name))
    bindings.push(journal_text(key))
    bindings.push(@sqlite.Int64(target.max_body_bytes))
    targets.push({ namespace_name, key, max_body_bytes: target.max_body_bytes, })
  }
  append_guards(bindings, batch.exact)
  let (control, slot) = @host.client_journal_physical_body_response_layout()
  bindings.push(@sqlite.Int64(control))
  bindings.push(@sqlite.Int64(slot))
  bindings.push(@sqlite.Int64(batch.max_response_bytes))
  self
  .with_statement(
    @batch.select(targets.length(), batch.exact.length()),
    bindings,
    statement => {
      @batch.collect(
        targets,
        batch.max_response_bytes,
        () => self.step_row(statement),
        column => {
          match statement.column(column) {
            @sqlite.Int64(value) => Some(value)
            _ => None
          }
        },
        () => {
          match statement.column(6) {
            @sqlite.Blob(value) => Some(value)
            _ => None
          }
        },
        _ => RowUnavailable,
      )
    },
  )
  .map(result => {
    match result {
      @batch.ExactRowsChanged => @host.ExactRowsChanged
      @batch.ResponseTooSmall(required) => @host.ResponseTooSmall(required)
      @batch.Rows(rows) =>
        @host.BodyRows(
          FixedArray::makei(rows.length(), index => {
            match rows[index] {
              Ok(row) =>
                Ok(
                  row.map(value => {
                    key: targets[index].key,
                    revision: value.revision,
                    body: value.body,
                  }),
                )
              Err(@batch.BodyTooLarge) => Err(BodyTooLarge)
              Err(@batch.InvalidRecord) => Err(RowUnavailable)
            }
          }),
        )
    }
  })
}
