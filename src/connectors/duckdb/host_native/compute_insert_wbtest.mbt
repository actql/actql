///|
test "native Compute rebinds full INSERT batches before running a separate tail" {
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
  let same : Ref[Bool] = Ref(false)
  let released : Ref[Bool] = Ref(false)
  with_native_compute_insert(
    database,
    "INSERT INTO input VALUES (?), (?)",
    4096,
    insert => {
      insert
      .execute(
        [1, 2].map(n => @duckdb.prepare_physical_ordinal(n).unwrap()),
        true,
      )
      .unwrap()
      let prepared = insert.query.unwrap()
      insert
      .execute(
        [3, 4].map(n => @duckdb.prepare_physical_ordinal(n).unwrap()),
        true,
      )
      .unwrap()
      same.val = physical_equal(insert.query.unwrap(), prepared)
      insert
      .execute(
        [5, 6].map(n => @duckdb.prepare_physical_ordinal(n).unwrap()),
        false,
      )
      .unwrap()
      released.val = !prepared.close()
      run_native_compute_command(
        database,
        "INSERT INTO input VALUES (?)",
        [@duckdb.prepare_physical_ordinal(7).unwrap()],
        4096,
      )
    },
  ).unwrap()
  assert_true(same.val)
  assert_true(released.val)
  assert_eq(database.query_i64("SELECT COUNT(*) FROM input").unwrap(), 7L)
  assert_eq(
    database.query_i64("SELECT CAST(SUM(n) AS BIGINT) FROM input").unwrap(),
    28L,
  )
  database.close()
}

///|
test "native Compute closes a prepared INSERT after DuckDB rejects a later batch" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = @native_duckdb.load_library(path)
    .unwrap()
    .open_database(@native_duckdb.restricted_open_limits(134217728L))
    .unwrap()
  run_native_compute_command(
    database,
    "CREATE TEMP TABLE input (n DOUBLE UNIQUE)",
    [],
    4096,
  ).unwrap()
  database.begin_transaction().unwrap()
  let owned : Ref[@native_duckdb.Query?] = Ref(None)
  let issue = with_native_compute_insert(
    database,
    "INSERT INTO input VALUES (?)",
    4096,
    insert => {
      let parameters = [@duckdb.prepare_physical_ordinal(1).unwrap()]
      insert.execute(parameters, true).unwrap()
      owned.val = insert.query
      insert.execute(parameters, false)
    },
  )
  assert_true(issue is Err(Runtime(@native_duckdb.Query(_))))
  assert_false(owned.val.unwrap().close())
  database.rollback_transaction().unwrap()
  assert_eq(database.query_i64("SELECT COUNT(*) FROM input").unwrap(), 0L)
  database.close()
}

///|
test "native Compute returns the prepared INSERT when its input stops between batches" {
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
  let owned : Ref[@native_duckdb.Query?] = Ref(None)
  let issue = with_native_compute_insert(
    database,
    "INSERT INTO input VALUES (?)",
    4096,
    insert => {
      insert
      .execute([@duckdb.prepare_physical_ordinal(1).unwrap()], true)
      .unwrap()
      owned.val = insert.query
      Err(Query(Parameter(InputUnavailable)))
    },
  )
  assert_true(issue is Err(Query(Parameter(InputUnavailable))))
  assert_false(owned.val.unwrap().close())
  database.rollback_transaction().unwrap()
  assert_eq(database.query_i64("SELECT COUNT(*) FROM input").unwrap(), 0L)
  database.close()
}

///|
test "native Compute closes its prepared INSERT after the connection requests stop" {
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
  let owned : Ref[@native_duckdb.Query?] = Ref(None)
  let issue = with_native_compute_insert(
    database,
    "INSERT INTO input VALUES (?)",
    4096,
    insert => {
      let parameters = [@duckdb.prepare_physical_ordinal(1).unwrap()]
      insert.execute(parameters, true).unwrap()
      owned.val = insert.query
      database.close()
      insert.execute(parameters, false)
    },
  )
  assert_true(issue is Err(Parameter(Runtime(@native_duckdb.Closed))))
  assert_false(owned.val.unwrap().close())
}

///|
test "native strategy projects only the original row or cell import preflight refusal" {
  let rows : NativeStandardStrategyRunIssue = DuckDB(
    Start(Physical(ImportRows)),
  )
  let cells : NativeStandardStrategyRunIssue = DuckDB(
    Start(Physical(ImportCells)),
  )
  assert_true(rows.import_limit_refusal() is Some(Rows))
  assert_true(cells.import_limit_refusal() is Some(Cells))
  for limit in [NativeComputeExecutionIssue::ImportRows, ImportCells] {
    let entered : NativeStandardStrategyRunIssue = DuckDB(
      Execution({
        primary: Physical(limit),
        rollback: None,
        settlement: None,
        cleanup: Some("physical return unconfirmed"),
      }),
    )
    assert_true(entered.import_limit_refusal() is None)
  }
  let columns : NativeStandardStrategyRunIssue = DuckDB(
    Start(Physical(ImportColumns)),
  )
  assert_true(columns.import_limit_refusal() is None)
}
