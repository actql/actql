///|
/// Select the existing Journal and Run ordinal heads inside the caller's
/// Write. Retired receipts still own their generation and ordinal.
fn LocalJournalSqlite::sample_append_position(
  self : Self,
  run : String,
  generation : String,
) -> Result[(Int64, Int64), LocalJournalSqliteIssue] {
  guard self.write_active() is Ok(true) else { return Err(WriteUnavailable) }
  let lower = @sqlite.Text(@utf8.encode(run + "/"))
  let upper = @sqlite.Text(@utf8.encode(run + "0"))
  let generation = @sqlite.Text(@utf8.encode(generation))
  self
  .with_statement(
    @batch.READ_RELATION_SAMPLE_GENERATION,
    [lower, upper, generation],
    statement => self.step_row(statement),
  )
  .bind(found => {
    if found {
      return Err(OriginalChanged)
    }
    self.with_statement(@batch.READ_RELATION_SAMPLE_ORDINALS, [lower, upper], statement => {
      self
      .step_row(statement)
      .bind(present => {
        guard present &&
          statement.column(0) is @sqlite.Blob(journal) &&
          statement.column(1) is @sqlite.Blob(ordinal) &&
          journal.length() == 8 &&
          ordinal.length() == 8 else {
          return Err(RowUnavailable)
        }
        let high = journal.unsafe_read_uint64_be(0).reinterpret_as_int64()
        let current = ordinal.unsafe_read_uint64_be(0).reinterpret_as_int64()
        guard current >= 0L && high >= current else {
          return Err(OriginalChanged)
        }
        Ok((high, current))
      })
    })
  })
}

///|
/// The existing port query returns the first candidate and any ambiguity
/// witness. Its key range cannot cross into a different Run.
fn LocalJournalSqlite::sample_port_keys(
  self : Self,
  run : String,
  port : String,
) -> Result[Array[String], LocalJournalSqliteIssue] {
  guard self.transaction_active() is Ok(true) else {
    return Err(ConnectionUnavailable)
  }
  self.with_statement(
    @batch.READ_RELATION_SAMPLE_PORT,
    [
      @sqlite.Text(@utf8.encode(run + "/")),
      @sqlite.Text(@utf8.encode(run + "0")),
      @sqlite.Text(@utf8.encode(port)),
    ],
    statement => {
      let keys = []
      while true {
        match self.step_row(statement) {
          Err(issue) => return Err(issue)
          Ok(false) => break
          Ok(true) => {
            guard statement.column(0) is @sqlite.Text(raw) && !raw.is_empty() else {
              return Err(RowUnavailable)
            }
            let key = @utf8.decode(raw[:]) catch {
              _ => return Err(RowUnavailable)
            }
            keys.push(key)
            continue
          }
        }
      }
      Ok(keys)
    },
  )
}
