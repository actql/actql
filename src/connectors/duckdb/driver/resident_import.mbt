///|
/// Concrete table naming and schema compilation stay in the connector. The
/// common boundary selects the exact producer storage, charges planning, and
/// allocates retention only after successful preparation against that storage.
pub fn prepare_resident_table(
  run : @strategy.CapturedDAG,
  store : DuckDBResidentStore,
  producer : Int32,
  bytes : Int64,
  max_entries : Int32,
  max_name_bytes : Int32,
  max_sql_bytes : Int32,
) -> Result[@strategy.ResidentTable, @strategy.RunIssue] {
  let imported : Ref[@duckdb.ResidentImport?] = Ref(None)
  @strategy.prepare_resident_storage(
    run,
    store.environment,
    producer,
    bytes,
    max_entries,
    max_name_bytes,
    fn(storage, ordinal) {
      @duckdb.prepare_resident_import(
        storage,
        "resident_" + ordinal.to_string(),
        max_entries,
        max_sql_bytes,
      )
      .map(value => {
        imported.val = Some(value)
        @duckdb.resident_import_storage(value)
      })
      .map_err(issue => preparation_failure(issue))
    },
  ).map(table => {
    store.imports.set(producer, imported.val.unwrap())
    table
  })
}
