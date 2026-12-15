///|
test "native DuckDB loader rejects a missing library" {
  guard load_library("/actql/missing/libduckdb") is Err(LibraryLoad(_)) else {
    fail("missing native DuckDB library was accepted")
  }
}

///|
test "native DuckDB executes through the selected C API library" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let library = load_library(path).unwrap()
  assert_true(
    library.open_database(restricted_open_limits(0L)) is Err(InvalidLimits),
  )
  assert_true(
    library.open_database({ ..restricted_open_limits(134217728L), threads: 0, })
    is Err(InvalidLimits),
  )
  assert_true(library.version().has_prefix("v"))
  let database = library
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  guard database.query_i64("select 42::bigint") is Ok(42L) else {
    fail("native DuckDB scalar result did not match")
  }
  guard database.query_i64("select 1, 2") is Err(Query(_)) else {
    fail("non-scalar result was accepted")
  }
  database.close()
  database.close()
  guard database.query_i64("select 1") is Err(Query(_)) else {
    fail("closed database accepted a query")
  }
}

///|
test "native DuckDB exposes an exact transaction boundary" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  database.begin_transaction().unwrap()
  assert_true(database.begin_transaction() is Err(Query(_)))
  assert_eq(database.query_i64("SELECT 42::BIGINT"), Ok(42L))
  database.commit_transaction().unwrap()
  assert_true(database.commit_transaction() is Err(Query(_)))
  database.begin_transaction().unwrap()
  database.rollback_transaction().unwrap()
  assert_true(database.rollback_transaction() is Err(Query(_)))
  database.close()
}

///|
test "native DuckDB streams bounded physical column batches" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  let query = database
    .stream_query(
      "SELECT * FROM (VALUES " +
      "(1::INTEGER, 'a'::VARCHAR, 1.5::DOUBLE, true, " +
      "12.34::DECIMAL(4,2)), " +
      "(2::INTEGER, '日本語'::VARCHAR, NULL::DOUBLE, false, " +
      "-0.01::DECIMAL(4,2))) " +
      "AS t(i, s, d, b, amount)",
      5,
      2L,
      1,
      256,
    )
    .unwrap()
  assert_eq(
    query.fields_json().unwrap(),
    "[[\"i\",\"INTEGER\",null,null]," +
    "[\"s\",\"VARCHAR\",null,null]," +
    "[\"d\",\"DOUBLE\",null,null]," +
    "[\"b\",\"BOOLEAN\",null,null]," +
    "[\"amount\",\"DECIMAL\",\"4\",\"2\"]]",
  )
  assert_eq(
    query.next().unwrap(),
    Some({
      row_count: 1,
      columns_json: "[[\"1\"],[\"a\"],[\"3ff8000000000000\"],[true],[\"1234\"]]",
    }),
  )
  assert_eq(
    query.next().unwrap(),
    Some({
      row_count: 1,
      columns_json: "[[\"2\"],[\"日本語\"],[null],[false],[\"-1\"]]",
    }),
  )
  assert_eq(query.next().unwrap(), None)
  assert_true(query.close())
  assert_false(query.close())
  database.close()
}

///|
test "native DuckDB reads back canonical semantic settings" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  for (setting, expected) in canonical_environment_readback() {
    let query = database
      .stream_query(
        "SELECT CAST(current_setting('" + setting + "') AS VARCHAR)",
        1,
        1L,
        1,
        256,
      )
      .unwrap()
    assert_eq(
      query.next().unwrap(),
      Some({ row_count: 1, columns_json: "[[\"" + expected + "\"]]", }),
    )
    assert_eq(query.next().unwrap(), None)
    assert_true(query.close())
  }
  let query = database
    .stream_query(
      "SELECT CAST(current_setting('enable_external_access') AS VARCHAR), " +
      "CAST(current_setting('memory_limit') AS VARCHAR), " +
      "CAST(current_setting('threads') AS VARCHAR)",
      3,
      1L,
      1,
      256,
    )
    .unwrap()
  assert_eq(
    query.next().unwrap(),
    Some({
      row_count: 1,
      columns_json: "[[\"false\"],[\"128.0 MiB\"],[\"1\"]]",
    }),
  )
  assert_eq(query.next().unwrap(), None)
  assert_true(query.close())
  database.close()
}

///|
test "native DuckDB enforces the selected engine memory budget" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let library = load_library(path).unwrap()
  let database = library
    .open_database(restricted_open_limits(16777216L))
    .unwrap()
  let setting = database
    .stream_query(
      "SELECT CAST(current_setting('memory_limit') AS VARCHAR)", 1, 1L, 1, 128,
    )
    .unwrap()
  assert_eq(
    setting.next().unwrap(),
    Some({ row_count: 1, columns_json: "[[\"16.0 MiB\"]]", }),
  )
  assert_eq(setting.next().unwrap(), None)
  assert_true(setting.close())
  assert_true(
    database.query_i64(
      "SELECT count(*) FROM (SELECT i % 1000000 AS k, count(*) " +
      "FROM range(5000000) t(i) GROUP BY k)",
    )
    is Err(Query(_)),
  )
  database.close()
}

///|
test "native DuckDB binds exact admitted physical parameters" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  let query = database
    .prepare_stream_query(
      "SELECT ?::BOOLEAN AS b, ?::DOUBLE AS d, ?::VARCHAR AS s, " +
      "?::DECIMAL(38,18) AS amount, ?::DATE AS day, " +
      "?::TIMESTAMPTZ AS instant, ?::INTEGER AS absent",
      7,
      1L,
      1,
      1024,
    )
    .unwrap()
  assert_eq(query.parameter_count(), 7)
  assert_true(query.fields_json() is Err(Query(_)))
  for
    (index, parameter) in [
      (0, BooleanValue(true)),
      (1, DoubleValue(1.5)),
      (2, TextValue("日本語")),
      (3, DecimalValue("99999999999999999999999999999999999999", 38, 18)),
      (4, DateValue(11016)),
      (5, TimestampValue(-1000L)),
      (6, NullValue),
    ] {
    query.bind_parameter(index, parameter).unwrap()
  }
  query.execute().unwrap()
  assert_eq(
    query.fields_json().unwrap(),
    "[[\"b\",\"BOOLEAN\",null,null]," +
    "[\"d\",\"DOUBLE\",null,null]," +
    "[\"s\",\"VARCHAR\",null,null]," +
    "[\"amount\",\"DECIMAL\",\"38\",\"18\"]," +
    "[\"day\",\"DATE\",null,null]," +
    "[\"instant\",\"TIMESTAMP_TZ\",null,null]," +
    "[\"absent\",\"INTEGER\",null,null]]",
  )
  assert_eq(
    query.next().unwrap(),
    Some({
      row_count: 1,
      columns_json: "[[true],[\"3ff8000000000000\"],[\"日本語\"]," +
      "[\"99999999999999999999999999999999999999\"]," +
      "[\"11016\"],[\"-1000\"],[null]]",
    }),
  )
  assert_eq(query.next().unwrap(), None)
  assert_true(query.close())
  database.close()
}

///|
test "native DuckDB rejects incomplete and contradictory parameter binding" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  let incomplete = database
    .prepare_stream_query("SELECT ?::INTEGER", 1, 1L, 1, 128)
    .unwrap()
  assert_true(incomplete.execute() is Err(Query(_)))
  assert_true(incomplete.close())
  let out_of_order = database
    .prepare_stream_query("SELECT ?::INTEGER, ?::INTEGER", 2, 1L, 1, 128)
    .unwrap()
  assert_true(out_of_order.bind_parameter(1, NullValue) is Err(Query(_)))
  assert_true(out_of_order.close())
  let invalid_decimal = database
    .prepare_stream_query("SELECT ?::DECIMAL(4,2)", 1, 1L, 1, 128)
    .unwrap()
  assert_true(
    invalid_decimal.bind_parameter(0, DecimalValue("10000", 4, 2))
    is Err(Query(_)),
  )
  assert_true(invalid_decimal.close())
  database.close()
}

///|
test "native DuckDB rejects physical results before crossing hard bounds" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  assert_true(
    database.stream_query("SELECT 1, 2", 1, 1L, 1, 256) is Err(CapacityExceeded),
  )
  assert_true(database.stream_query("SELECT ?", 1, 1L, 1, 256) is Err(Query(_)))
  assert_true(
    database.stream_query("SELECT [1, 2]", 1, 1L, 1, 256) is Err(Query(_)),
  )
  let row_limit = database
    .stream_query("SELECT * FROM (VALUES (1), (2)) t(i)", 1, 1L, 2, 256)
    .unwrap()
  assert_true(row_limit.next() is Err(CapacityExceeded))
  assert_true(row_limit.next() is Err(CapacityExceeded))
  assert_true(row_limit.close())
  let byte_limit = database
    .stream_query("SELECT repeat('x', 1024)::VARCHAR AS value", 1, 1L, 1, 64)
    .unwrap()
  assert_true(byte_limit.next() is Err(CapacityExceeded))
  assert_true(byte_limit.next() is Err(CapacityExceeded))
  assert_true(byte_limit.close())
  let closing = database
    .stream_query("SELECT 1::INTEGER", 1, 1L, 1, 64)
    .unwrap()
  database.close()
  assert_true(closing.next() is Err(Closed))
  assert_true(closing.close())
  assert_true(database.stream_query("SELECT 1", 1, 1L, 1, 64) is Err(Closed))
}

///|
fn create_appender_test_table(database : Database, sql : String) -> Unit raise {
  let query = database.stream_query(sql, 1, 1L, 1, 4096).unwrap()
  while query.next().unwrap() is Some(_) {
    ()
  }
  assert_true(query.close())
}

///|
test "numeric appender carries NULL across validity words and resets its tail" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  create_appender_test_table(
    database, "CREATE TEMP TABLE append_data (a DOUBLE, b DOUBLE)",
  )
  database.begin_transaction().unwrap()
  let appender = database.open_numeric_appender("append_data", 2).unwrap()
  let values = FixedArray::makei(130, i => i.to_double())
  let mask : FixedArray[UInt64] = [
    18446744073709551615UL, 0UL, 18446744073709551614UL, 1UL,
  ]
  appender.append_columns(values, mask, 65, 65).unwrap()
  let all : FixedArray[UInt64] = FixedArray::make(4, 18446744073709551615UL)
  appender.append_columns(values, all, 65, 1).unwrap()
  appender.close().unwrap()
  assert_true(appender.append_columns(values, all, 65, 1) is Err(Closed))
  database.commit_transaction().unwrap()
  assert_eq(
    database.query_i64("SELECT COUNT(*) FROM append_data").unwrap(),
    66L,
  )
  assert_eq(
    database
    .query_i64("SELECT COUNT(*) FROM append_data WHERE a IS NULL AND b = 129")
    .unwrap(),
    1L,
  )
  assert_eq(
    database
    .query_i64("SELECT COUNT(*) FROM append_data WHERE b IS NULL AND a = 0")
    .unwrap(),
    1L,
  )
  assert_eq(
    database
    .query_i64("SELECT COUNT(*) FROM append_data WHERE a = 0 AND b = 65")
    .unwrap(),
    1L,
  )
  database.close()
}

///|
test "numeric appender failure closes both handles before rollback" {
  guard @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY") is Some(path) else {
    return
  }
  let database = load_library(path)
    .unwrap()
    .open_database(restricted_open_limits(134217728L))
    .unwrap()
  create_appender_test_table(
    database, "CREATE TEMP TABLE append_fail (a DOUBLE UNIQUE)",
  )
  |> ignore
  database.begin_transaction().unwrap()
  let appender = database.open_numeric_appender("append_fail", 1).unwrap()
  let value : FixedArray[Double] = [1.0, 1.0]
  let mask : FixedArray[UInt64] = [3UL]
  match appender.append_columns(value, mask, 2, 2) {
    Ok(_) => assert_true(appender.close() is Err(Query(_)))
    Err(Query(_)) => assert_true(appender.close() is Err(Query(_)))
    _ => fail("the original DuckDB constraint failure must survive")
  }
  database.rollback_transaction().unwrap()
  assert_eq(database.query_i64("SELECT COUNT(*) FROM append_fail").unwrap(), 0L)
  database.begin_transaction().unwrap()
  let cancelled = database.open_numeric_appender("append_fail", 1).unwrap()
  database.close()
  assert_true(cancelled.append_columns(value, mask, 2, 1) is Err(Closed))
  assert_true(cancelled.close() is Err(Closed))
}
