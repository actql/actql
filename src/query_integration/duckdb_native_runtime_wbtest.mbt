///|
fn native_runtime_command(
  database : @native_duckdb.Database,
  sql : String,
) -> Unit raise {
  let query = database.stream_query(sql, 1, 1L, 1, 256).unwrap()
  while query.next().unwrap() is Some(_) {

  }
  assert_true(query.close())
}

///|
fn native_runtime_limits() -> @acquisition_host.NativeHostLimits {
  {
    physical: { max_rows: 5, max_cells: 5, max_nodes: 5, max_text_bytes: 0, },
    metadata_work: 100,
    measurement: native_demand_physical(),
    completion: native_completion_limits(),
    retention: { max_nodes: 8, max_text_bytes: 8, max_depth: 2, max_work: 32, },
    output_rows: 2,
    output_entries: 100,
    output_name_bytes: 10000,
    transport: {
      max_bytes: 1024,
      max_nodes: 32,
      max_columns: 4,
      max_rows: 2,
      max_text_bytes: 128,
    },
  }
}

///|
fn native_runtime_setup(
  limits : @acquisition_host.NativeHostLimits,
  ceiling~ : Int32 = 100,
  filter~ : String = "id > $minimum",
  supplied~ : String = "{\"minimum\":1}",
  catalog~ : @environment.SourceRequestContracts? = None,
) -> @acquisition_host.NativeHostConfiguration raise {
  let fixture = native_issuer_fixture(ceiling~, filter~, supplied~, catalog~)
  let (query, evidence) = query_evidence_test_bodies()
  let contract = @planning.admit_query_evidence_contracts(
    query,
    evidence,
    query_capture_limits(),
  ).unwrap()
  @duckdb_query.close_duckdb_native_issuer(fixture.issuer)
  @acquisition_host.configure_native_host(
    contract,
    fixture.requirement,
    fixture.choice,
    fixture.candidate,
    limits,
  )
}

///|
test "native DuckDB executes the portable acquisition Host without Node" {
  guard native_duckdb_test_library() is Some(path) else { return }
  let library = @native_duckdb.load_library(path).unwrap()
  let database = library
    .open_database(@native_duckdb.restricted_open_limits(134217728L))
    .unwrap()
  native_runtime_command(database, "CREATE TABLE records(id DOUBLE)")
  native_runtime_command(
    database, "INSERT INTO records VALUES (3.0), (1.0), (2.0)",
  )
  // The two returned rows fit. An additional read of all three source rows
  // would exhaust the same physical row allowance before the result arrived.
  let limits = native_runtime_limits()
  let limits = { ..limits, physical: { ..limits.physical, max_rows: 2, }, }
  let runtime = @native_host.start_native_acquisition_runtime(
    native_runtime_setup(limits),
    "native-runtime",
    database,
  ).unwrap()
  @native_host.execute_native_acquisition_runtime(runtime).unwrap() |> ignore
  let output = @native_host.native_acquisition_runtime_output(runtime).unwrap()
  assert_eq(
    @execution.admitted_output_row_count(
      @duckdb_query.duckdb_native_output_rows(output).unwrap(),
    ),
    2,
  )
  @native_host.close_native_acquisition_runtime(runtime)
  @native_host.close_native_acquisition_runtime(runtime)
}

///|
test "native acquisition accepts proven numeric operands with an empty result" {
  guard native_duckdb_test_library() is Some(path) else { return }
  let library = @native_duckdb.load_library(path).unwrap()
  for filter in ["id > $minimum", "id > 123456789"] {
    for empty_source in [true, false] {
      let database = library
        .open_database(@native_duckdb.restricted_open_limits(134217728L))
        .unwrap()
      native_runtime_command(database, "CREATE TABLE records(id DOUBLE)")
      if !empty_source {
        native_runtime_command(database, "INSERT INTO records VALUES (1.0)")
      }
      let runtime = @native_host.start_native_acquisition_runtime(
        native_runtime_setup(
          native_runtime_limits(),
          ceiling=25,
          filter~,
          supplied="{\"minimum\":123456789}",
        ),
        "native-runtime-empty-result",
        database,
      ).unwrap()
      @native_host.execute_native_acquisition_runtime(runtime).unwrap()
      |> ignore
      let output = @native_host.native_acquisition_runtime_output(runtime).unwrap()
      assert_eq(
        @execution.admitted_output_row_count(
          @duckdb_query.duckdb_native_output_rows(output).unwrap(),
        ),
        0,
      )
      @native_host.close_native_acquisition_runtime(runtime)
    }
  }
}

///|
fn native_runtime_broad_operand(
  library : String,
  value : String?,
  oversized : Bool,
) -> Unit raise {
  let database = @native_duckdb.load_library(library)
    .unwrap()
    .open_database(@native_duckdb.restricted_open_limits(134217728L))
    .unwrap()
  defer database.close()
  native_runtime_command(database, "CREATE TABLE records(id DOUBLE)")
  if value is Some(value) {
    native_runtime_command(
      database,
      "INSERT INTO records VALUES (" + value + ")",
    )
  }
  let (registry, requirement, prepared) = native_candidate_fixture(
    ceiling=8,
    filter="id < 0",
  )
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let quantities : @connector.QueryQuantities = {
    transfer_bytes: None,
    retained_bytes: None,
    money_units: None,
  }
  assert_true(
    @duckdb_query.duckdb_native_candidate(
      registration,
      prepared,
      [{ work_slots: [0, 1, 2, 3, 4, 5, 6], milliseconds: Some(10L), }],
      quantities,
      100,
    )
    is Err(Unsupported(RootGuard(UnsupportedCeiling))),
  )
  let broad = @duckdb_query.duckdb_broad_candidate(
    registration,
    prepared,
    [{ work_slots: [0, 1, 2, 3, 4, 5, 6, 7], milliseconds: Some(20L), }],
    quantities,
    100,
  ).unwrap()
  guard @planning.choose_acquisition_candidate(
      registry,
      requirement,
      [@planning.prepared_acquisition_candidate(broad)],
      None,
      100,
    ).unwrap()
    is Proposed(choice) else {
    abort("expected an eligible broad acquisition candidate")
  }
  let (query, evidence) = query_evidence_test_bodies()
  let contracts = @planning.admit_query_evidence_contracts(
    query,
    evidence,
    query_capture_limits(),
  ).unwrap()
  let transported : Ref[@duckdb_query.DuckDBBroadAttempt?] = Ref(None)
  let issuer = @duckdb_query.prepare_duckdb_query_issuer(
    contracts,
    requirement,
    "comparison-field",
    100,
    attempt => {
      transported.val is Some(original) && physical_equal(original, attempt)
    },
  ).unwrap()
  defer @duckdb_query.close_duckdb_query_issuer(issuer)
  let attempt = @duckdb_query.prepare_issued_duckdb_broad_attempt(
    issuer, choice, broad,
  ).unwrap()
  defer @duckdb_query.abort_duckdb_broad_attempt(attempt)
  let scan = @duckdb_query.duckdb_query_broad_scan(prepared)
  let limits = native_runtime_limits()
  database.begin_transaction().unwrap()
  let metadata = database
    .prepare_stream_query(
      @duckdb.broad_scan_metadata_sql(scan),
      1,
      1L,
      1,
      limits.transport.max_bytes,
    )
    .unwrap()
  for i in 0..<2 {
    @native_host.bind_native_parameter(
      metadata,
      i,
      @duckdb.broad_scan_metadata_parameter(scan, i).unwrap(),
    ).unwrap()
  }
  metadata.execute().unwrap() |> ignore
  let fields = @duckdb.decode_physical_fields(
    metadata.fields_json().unwrap(),
    limits.transport,
  ).unwrap()
  let row = metadata.next().unwrap().unwrap()
  @duckdb_query.admit_duckdb_broad_metadata(
    attempt,
    row.row_count,
    fields,
    @duckdb.decode_transport_columns(row.columns_json, limits.transport).unwrap(),
  ).unwrap()
  assert_true(metadata.next().unwrap() is None)
  assert_true(metadata.close())
  let rows = database
    .stream_query(
      @duckdb.broad_scan_sql(scan),
      1,
      2L,
      1,
      limits.transport.max_bytes,
    )
    .unwrap()
  let fields = @duckdb.decode_physical_fields(
    rows.fields_json().unwrap(),
    limits.transport,
  ).unwrap()
  @duckdb_query.begin_duckdb_broad_receipt(
    attempt,
    fields,
    limits.physical,
    limits.metadata_work,
    limits.retention,
  ).unwrap()
  let mut read = 0
  while rows.next().unwrap() is Some(chunk) {
    read += chunk.row_count
    @duckdb_query.accept_duckdb_broad_chunk(
      attempt,
      chunk.row_count,
      @duckdb.decode_transport_columns(chunk.columns_json, limits.transport).unwrap(),
    ).unwrap()
  }
  assert_true(rows.close())
  assert_eq(read, if value is Some(_) { 1 } else { 0 })
  @duckdb_query.finish_duckdb_broad_receipt(attempt).unwrap()
  database.commit_transaction().unwrap()
  transported.val = Some(attempt)
  let result = @duckdb_query.complete_duckdb_broad_capture(
    issuer,
    attempt,
    broad_host_completion_limits(),
  )
  if oversized {
    assert_true(result is Err(BroadAttempt(Residual(ValueBytes(Scan, 0, -1)))))
    assert_eq(@duckdb_query.duckdb_broad_attempt_row_count(attempt), None)
    assert_true(
      @duckdb_query.issue_duckdb_broad_records(attempt, query_material_limits())
      is Err(NotRetained),
    )
  } else {
    assert_true(result is Ok(_))
    assert_eq(@duckdb_query.duckdb_broad_attempt_row_count(attempt), Some(0))
  }
}

///|
test "DuckDB refuses a filtered oversized comparison field before capture" {
  guard native_duckdb_test_library() is Some(path) else { return }
  native_runtime_broad_operand(path, Some("123456789"), true)
}

///|
test "DuckDB broad acquisition captures empty and small inputs under a tight value ceiling" {
  guard native_duckdb_test_library() is Some(path) else { return }
  native_runtime_broad_operand(path, None, false)
  native_runtime_broad_operand(path, Some("1"), false)
}

///|
test "DuckDB retains native Number and Boolean comparisons without a validation scan" {
  guard native_duckdb_test_library() is Some(path) else { return }
  let library = @native_duckdb.load_library(path).unwrap()
  for
    (type_name, values, filter, ceiling, catalog, expected_rows) in [
      ("DOUBLE", "(1), (3)", "id > 2", 25, None, 1),
      (
        "BOOLEAN",
        "(TRUE), (TRUE)",
        "id = false",
        5,
        Some(query_program_catalog_fixture(boolean_id=true)),
        0,
      ),
    ] {
    let database = library
      .open_database(@native_duckdb.restricted_open_limits(134217728L))
      .unwrap()
    native_runtime_command(
      database,
      "CREATE TABLE records(id " + type_name + ")",
    )
    native_runtime_command(database, "INSERT INTO records VALUES " + values)
    let limits = native_runtime_limits()
    // A scan of the two source rows could not fit this one-row allowance.
    let limits = { ..limits, physical: { ..limits.physical, max_rows: 1, }, }
    let runtime = @native_host.start_native_acquisition_runtime(
      native_runtime_setup(limits, ceiling~, filter~, catalog~),
      "native-comparison",
      database,
    ).unwrap()
    defer @native_host.close_native_acquisition_runtime(runtime)
    @native_host.execute_native_acquisition_runtime(runtime).unwrap() |> ignore
    let output = @native_host.native_acquisition_runtime_output(runtime).unwrap()
    assert_eq(
      @execution.admitted_output_row_count(
        @duckdb_query.duckdb_native_output_rows(output).unwrap(),
      ),
      expected_rows,
    )
  }
}

///|
test "native acquisition failure rolls back before releasing its Host attempt" {
  guard native_duckdb_test_library() is Some(path) else { return }
  let database = @native_duckdb.load_library(path)
    .unwrap()
    .open_database(@native_duckdb.restricted_open_limits(134217728L))
    .unwrap()
  let limits = native_runtime_limits()
  let runtime = @native_host.start_native_acquisition_runtime(
    native_runtime_setup(limits),
    "native-runtime-failure",
    database,
  ).unwrap()
  assert_true(
    @native_host.execute_native_acquisition_runtime(runtime) is Err(_),
  )
  database.begin_transaction().unwrap()
  database.rollback_transaction().unwrap()
  assert_true(@native_host.native_acquisition_runtime_output(runtime) is Err(_))
  @native_host.close_native_acquisition_runtime(runtime)
}
