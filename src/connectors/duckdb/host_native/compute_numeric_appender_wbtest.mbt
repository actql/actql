///|
test "native Compute closes the numeric appender when its input stops before rollback" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = @native_duckdb.load_library(path)
    .unwrap()
    .open_database(@native_duckdb.restricted_open_limits(134217728L))
    .unwrap()
  run_native_compute_command(
    database,
    "CREATE TEMP TABLE input (n DOUBLE)",
    [],
    4096,
  ).unwrap()
  database.begin_transaction().unwrap()
  let issue = with_numeric_compute_batch(database, "input", 1, 1, batch => {
    let parameter = @duckdb.prepare_physical_ordinal(7).unwrap()
    batch.append(_ => Ok(parameter)).unwrap()
    batch.append(_ => Err(Query(Parameter(InputUnavailable))))
  })
  assert_true(issue is Err(Query(Parameter(InputUnavailable))))
  database.rollback_transaction().unwrap()
  assert_eq(database.query_i64("SELECT COUNT(*) FROM input").unwrap(), 0L)
  database.close()
}
