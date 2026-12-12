///|
pub struct SqliteRelationSampleOrdinals {
  journal : Int64
  run : Int64
}

///|
/// The receipt ordinals remain after expiry, as in the original two MAX
/// lookups. The projection yields only the old 64-bit scalar values.
pub fn SqliteRecordLoan::relation_sample_ordinals(
  self : Self,
  run_key : String,
) -> Result[SqliteRelationSampleOrdinals, SqlitePointIssue] {
  self.require_current()
  let statement = sqlite_prepare_record(
    self.database,
    (
      #|SELECT
      #|  COALESCE((SELECT MAX(substr(body, 364, 8)) FROM main.actql_records
      #|    WHERE namespace = 'client_relation_sample_adoptions'), zeroblob(8)) AS journal,
      #|  COALESCE((SELECT MAX(substr(body, 372, 8)) FROM main.actql_records
      #|    WHERE namespace = 'client_relation_sample_adoptions' AND record_key > ?1 AND record_key < ?2),
      #|    zeroblob(8)) AS run
    ),
  )
  let row = sqlite_relation_sample_query(
    statement,
    run_key + "/",
    run_key + "0",
  )
  let journal = sqlite_sample_journal_ordinal(row)
  let run = sqlite_sample_run_ordinal(row)
  guard sqlite_value_is_bytes(journal) && sqlite_value_is_bytes(run) else {
    return Err(PointChanged)
  }
  let journal = sqlite_bytes_value(journal)
  let run = sqlite_bytes_value(run)
  guard journal.length() == 8 && run.length() == 8 else {
    return Err(PointChanged)
  }
  let journal = journal.unsafe_read_uint64_be(0).reinterpret_as_int64()
  let run = run.unsafe_read_uint64_be(0).reinterpret_as_int64()
  if run >= 0L && journal >= run {
    Ok({ journal, run, })
  } else {
    Err(PointChanged)
  }
}

///|
/// Reject a second reference to the same producer generation for one Run.
pub fn SqliteRecordLoan::relation_sample_generation_exists(
  self : Self,
  run_key : String,
  generation_cid : String,
) -> Bool {
  self.require_current()
  let statement = sqlite_prepare_record(
    self.database,
    (
      #|SELECT 1 FROM main.actql_records
      #|WHERE namespace = 'client_relation_sample_adoptions' AND record_key > ?1 AND record_key < ?2
      #|  AND substr(body, 143, 71) = CAST(?3 AS BLOB)
      #|LIMIT 1
    ),
  )
  !sqlite_row_missing(
    sqlite_relation_sample_exists(
      statement,
      run_key + "/",
      run_key + "0",
      generation_cid,
    ),
  )
}

///|
/// Preserve the old ordered two-candidate lookup. The caller still verifies
/// both candidate references before deciding whether a port is ambiguous.
pub fn SqliteRecordLoan::relation_sample_keys_for_port(
  self : Self,
  run_key : String,
  port_cid : String,
) -> FixedArray[String] {
  self.require_current()
  let statement = sqlite_prepare_record(
    self.database,
    (
      #|SELECT CASE WHEN length(CAST(record_key AS BLOB)) = 143 THEN record_key ELSE '' END AS record_key
      #|FROM main.actql_records
      #|WHERE namespace = 'client_relation_sample_adoptions' AND record_key > ?1 AND record_key < ?2
      #|  AND substr(body, 408, 71) = CAST(?3 AS BLOB)
      #|ORDER BY record_key LIMIT 2
    ),
  )
  sqlite_relation_sample_keys(statement, run_key + "/", run_key + "0", port_cid).map(row => {
      sqlite_text_value(sqlite_header_key(row))
    },
  )
}

///|
extern "js" fn sqlite_relation_sample_query(
  statement : SqliteStatement,
  lower : String,
  upper : String,
) -> SqliteRow = "(statement, lower, upper) => statement.get(lower, upper)"

///|
extern "js" fn sqlite_sample_journal_ordinal(row : SqliteRow) -> SqliteValue = "(row) => row.journal"

///|
extern "js" fn sqlite_sample_run_ordinal(row : SqliteRow) -> SqliteValue = "(row) => row.run"

///|
extern "js" fn sqlite_relation_sample_exists(
  statement : SqliteStatement,
  lower : String,
  upper : String,
  target : String,
) -> SqliteRow = "(statement, lower, upper, target) => statement.get(lower, upper, target)"

///|
extern "js" fn sqlite_relation_sample_keys(
  statement : SqliteStatement,
  lower : String,
  upper : String,
  target : String,
) -> FixedArray[SqliteRow] = "(statement, lower, upper, target) => statement.all(lower, upper, target)"
