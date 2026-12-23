///|
// Fixed public-checker conformance setup, not a product Host entry.
struct IssuedNativeFixture {
  host : @acquisition_host.NativeHostRun
  configuration : @acquisition_host.NativeHostConfiguration
  attempt : @duckdb_query.DuckDBNativeAttempt
  scan : @duckdb.NativeScan
  requirement : @planning.QueryRequirement
  consumer : @execution.GeneratedSequence
  mut observation : @duckdb_query.DuckDBNativeObservation?
}

///|
#export_name("issuedNativeCreate")
pub fn issued_native_create(
  environment_json : String,
  environment_cid : String,
  registry_json : String,
  values_json : String,
  fragment_json : String,
  query_json : String,
  evidence_json : String,
  output_rows : Int32,
  verify : (@duckdb_query.DuckDBNativeAttempt) -> Bool,
) -> IssuedNativeFixture {
  issued_native_create_impl(
    environment_json, environment_cid, registry_json, values_json, fragment_json,
    query_json, evidence_json, output_rows, verify,
  )
}

///|
fn issued_native_create_impl(
  environment_json : String,
  environment_cid : String,
  registry_json : String,
  values_json : String,
  fragment_json : String,
  query_json : String,
  evidence_json : String,
  output_rows : Int32,
  verify : (@duckdb_query.DuckDBNativeAttempt) -> Bool,
  checked_override~ : @program_check.CheckedProgram? = None,
  physical_rows~ : Int32 = 100,
) -> IssuedNativeFixture {
  try {
    let (preparation, owner) = issued_fixture_preparation(
      environment_json,
      environment_cid,
      registry_json,
      values_json,
      fragment_json,
      output_rows,
      checked_override~,
    )
    let requirement = @duckdb_query.duckdb_query_requirement(preparation)
    let registry = @connector.prepare_capability_registry(
      [
        {
          name: "duckdb",
          acquisition: true,
          fixed_compute: true,
          effect: false,
        },
      ],
      1,
      6,
    ).unwrap()
    let candidate = @duckdb_query.duckdb_native_candidate(
      @connector.capability_registration_at(registry, 0).unwrap(),
      preparation,
      [{ work_slots: [0, 1, 2, 3, 4, 5, 6], milliseconds: Some(10L), }],
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      100,
    ).unwrap()
    guard @planning.choose_acquisition_candidate(
        registry,
        requirement,
        [@planning.prepared_acquisition_candidate(candidate)],
        None,
        100,
      ).unwrap()
      is Proposed(choice) else {
      abort("native fixture choice")
    }
    let contract = @planning.admit_query_evidence_contracts(
      fixture_contract(query_json),
      fixture_contract(evidence_json),
      { max_bytes: 100000, max_nodes: 10000, max_depth: 100, },
    ).unwrap()
    let host = @acquisition_host.start_native_host(
      contract,
      requirement,
      choice,
      candidate,
      "real-node-native-fixture",
      100,
      {
        max_rows: physical_rows,
        max_cells: 1000,
        max_nodes: 1000,
        max_text_bytes: 10000,
      },
      10000,
      issued_native_measure_limits(),
      verify,
    ).unwrap()
    let attempt = @acquisition_host.native_host_attempt(host)
    {
      host,
      configuration: @acquisition_host.configure_native_host(
        contract,
        requirement,
        choice,
        candidate,
        {
          physical: {
            max_rows: physical_rows,
            max_cells: 1000,
            max_nodes: 1000,
            max_text_bytes: 10000,
          },
          metadata_work: 10000,
          measurement: issued_native_measure_limits(),
          completion: {
            receipts: {
              max_columns: 10,
              max_order_work: 10000,
              max_bytes: 100000,
              max_nodes: 10000,
              max_depth: 100,
            },
            max_received_rows: 100,
            max_received_bytes: 100000,
            max_retained_wire_bytes: 100000,
            records: {
              max_work: 1000000,
              max_fields: 100,
              max_parameters: 100,
              max_bytes: 1000000,
              max_nodes: 100000,
              max_depth: 100,
            },
            capture: { max_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
          },
          retention: {
            max_nodes: 10000,
            max_text_bytes: 100000,
            max_depth: 100,
            max_work: 1000000,
          },
          output_rows: 100,
          output_entries: 100,
          output_name_bytes: 10000,
          transport: {
            max_bytes: 100000,
            max_nodes: 10000,
            max_columns: 10,
            max_rows: 100,
            max_text_bytes: 100000,
          },
        },
      ),
      attempt,
      requirement,
      consumer: fixture_generated(
        issued_fixture_consumer(owner),
        registry_json,
        values_json,
        fragment_json,
        false,
      ),
      scan: @duckdb_query.duckdb_native_preparation_scan(
        @duckdb_query.duckdb_native_attempt_preparation(attempt),
      ),
      observation: None,
    }
  } catch {
    _ => abort("fixed checked native setup")
  }
}

///|
#export_name("issuedNativeCreateWithPhysicalRowLimit")
pub fn issued_native_create_with_physical_row_limit(
  environment_json : String,
  environment_cid : String,
  registry_json : String,
  values_json : String,
  fragment_json : String,
  query_json : String,
  evidence_json : String,
  physical_rows : Int32,
) -> IssuedNativeFixture {
  issued_native_create_impl(
    environment_json,
    environment_cid,
    registry_json,
    values_json,
    fragment_json,
    query_json,
    evidence_json,
    100,
    _ => false,
    physical_rows~,
  )
}

///|
// Test setup only: product Node code never imports this module.
#export_name("issuedNativeConfiguration")
pub fn issued_native_configuration(
  value : IssuedNativeFixture,
) -> @acquisition_host.NativeHostConfiguration {
  value.configuration
}

///|
#export_name("cooperativeSourceFixtureRows")
pub fn cooperative_source_fixture_rows(
  value : IssuedNativeFixture,
  path : String,
  memory_bytes : Int64,
  nonce : String,
  transport : @node_source.NodeCooperativeSourceRead,
  current : () -> Bool,
) -> @js_async.Promise[Int32] {
  @js_async.Promise::from_async(() => {
    let setup = value.configuration
    guard @native_source.prepare_native_read_only_source_binding(
        setup, path, memory_bytes,
      )
      is Ok(binding) else {
      return -1
    }
    let physical = @native_source.cooperative_source_with_failures(
      @node_source.node_cooperative_source_read(transport),
    )
    match
      @native_source.read_cooperative_source(
        binding, setup, nonce, physical, current,
      ) {
      Err((SourceNotCurrent, close)) => if close() { -2 } else { -3 }
      Err(
        (
          Read({ primary: Host(Attempt(Receiving(Values(RowLimit)))), .. }),
          close,
        ),
      ) => if close() { -4 } else { -3 }
      Err((_, close)) => {
        close() |> ignore
        -1
      }
      Ok(value) => {
        defer (value.close)() |> ignore
        match
          @acquisition_host.native_host_source_capture_source(value.capture) {
          Ok(source) => @query.captured_source_row_count(source).unwrap_or(-1)
          Err(_) => -1
        }
      }
    }
  })
}

///|
#export_name("issuedNativeConsumeOutput")
pub fn issued_native_consume_output(
  value : IssuedNativeFixture,
  output : @execution.CompletedOutput,
  max_rows : Int32,
) -> String {
  guard @execution.bind_completed_input(
      @execution.generated_sequence_owner(value.consumer),
      0,
      @duckdb.native_query_owner(@duckdb.native_scan_query(value.scan)),
      output,
    )
    is Ok(bound) else {
    return "null"
  }
  guard @execution.execute_generated_sequence(
      value.consumer,
      [],
      issued_execution_limits(max_rows),
      produced=[bound],
    )
    is Ok(completed) else {
    return "null"
  }
  guard @execution.completed_output(completed, Step(0)) is Some(result) else {
    return "null"
  }
  match
    @execution.identify_completed_rows(result, {
      max_columns: 10,
      max_order_work: 10000,
      max_bytes: 100000,
      max_nodes: 10000,
      max_depth: 100,
    }) {
    Ok(identity) => @execution.row_wire_cid(identity)
    Err(_) => "null"
  }
}

///|
#export_name("issuedNativeRetainedInput")
pub fn issued_native_retained_input(
  value : IssuedNativeFixture,
  output : @execution.CompletedOutput,
) -> @execution.ProducerRead? {
  let receiver = @execution.generated_sequence_owner(value.consumer)
  guard @execution.bind_completed_input(
      receiver,
      0,
      @duckdb.native_query_owner(@duckdb.native_scan_query(value.scan)),
      output,
    )
    is Ok(bound) else {
    return None
  }
  match @execution.prepare_producer_read(receiver, bound, 100, 10000) {
    Ok(input) => Some(input)
    Err(_) => None
  }
}

///|
#export_name("issuedNativeBind")
pub fn issued_native_bind(
  value : IssuedNativeFixture,
  observation : @duckdb_query.DuckDBNativeObservation,
  rows : Int32,
) -> String {
  guard @acquisition_host.bind_native_host_input(
      value.host,
      observation,
      @execution.generated_sequence_owner(value.consumer),
      0,
      100,
      {
        max_nodes: 10000,
        max_text_bytes: 100000,
        max_depth: 100,
        max_work: 1000000,
      },
      100,
      10000,
    )
    is Ok(bound) else {
    return "null"
  }
  guard @execution.execute_generated_sequence(
      value.consumer,
      [],
      issued_execution_limits(rows),
      produced=[bound],
    )
    is Ok(completed) else {
    return "null"
  }
  guard @execution.completed_output(completed, Step(0)) is Some(result) else {
    return "null"
  }
  match
    @execution.identify_completed_rows(result, {
      max_columns: 10,
      max_order_work: 10000,
      max_bytes: 100000,
      max_nodes: 10000,
      max_depth: 100,
    }) {
    Ok(identity) => @execution.row_wire_cid(identity)
    Err(_) => "null"
  }
}

///|
fn issued_native_measure_limits() -> @execution.FixedInputGuardMeasureLimits {
  { max_work: 100000, max_bytes: 100000, max_nodes: 10000, max_depth: 100, }
}

///|
#export_name("issuedNativeAttempt")
pub fn issued_native_attempt(
  value : IssuedNativeFixture,
) -> @duckdb_query.DuckDBNativeAttempt {
  value.attempt
}

///|
#export_name("issuedNativeSql")
pub fn issued_native_sql(value : IssuedNativeFixture, kind : Int32) -> String {
  match kind {
    0 => @duckdb.native_scan_metadata_sql(value.scan)
    _ => @duckdb.native_query_sql(@duckdb.native_scan_query(value.scan))
  }
}

///|
#export_name("issuedNativeParameter")
pub fn issued_native_parameter(
  value : IssuedNativeFixture,
  index : Int32,
) -> String {
  try {
    let parameter = if index < 2 {
      @duckdb.native_scan_metadata_parameter(value.scan, index).unwrap()
    } else {
      @duckdb.native_query_parameter(@duckdb.native_scan_query(value.scan))
    }
    let writer = @encode.writer(1000, 100, 10)
    @duckdb.emit_physical_parameter(parameter, writer)
    @encode.finish(writer)
  } catch {
    _ => abort("fixed native parameter")
  }
}

///|
#export_name("issuedNativeMetadata")
pub fn issued_native_metadata(
  value : IssuedNativeFixture,
  rows : Int32,
  names : String,
  data : String,
) -> Bool {
  @acquisition_host.native_host_metadata(
    value.host,
    rows,
    fields(names),
    columns(data),
  )
  is Ok(_)
}

///|
#export_name("issuedNativeBegin")
pub fn issued_native_begin(value : IssuedNativeFixture, names : String) -> Bool {
  @acquisition_host.begin_native_host_receipt(value.host, fields(names))
  is Ok(_)
}

///|
#export_name("issuedNativeAccept")
pub fn issued_native_accept(
  value : IssuedNativeFixture,
  rows : Int32,
  data : String,
) -> Bool {
  @acquisition_host.accept_native_host_chunk(value.host, rows, columns(data))
  is Ok(_)
}

///|
#export_name("issuedNativeFinish")
pub fn issued_native_finish(value : IssuedNativeFixture) -> Bool {
  @acquisition_host.finish_native_host_receipt(value.host) is Ok(_)
}

///|
#export_name("issuedNativeComplete")
pub fn issued_native_complete(
  value : IssuedNativeFixture,
  artifact_bytes : Int32,
) -> Bool {
  guard @acquisition_host.complete_native_host(value.host, {
      receipts: {
        max_columns: 10,
        max_order_work: 10000,
        max_bytes: 100000,
        max_nodes: 10000,
        max_depth: 100,
      },
      max_received_rows: 100,
      max_received_bytes: 100000,
      max_retained_wire_bytes: 100000,
      records: {
        max_work: 1000000,
        max_fields: 100,
        max_parameters: 100,
        max_bytes: 1000000,
        max_nodes: 100000,
        max_depth: 100,
      },
      capture: { max_bytes: artifact_bytes, max_nodes: 100000, max_depth: 100, },
    })
    is Ok(observation) else {
    return false
  }
  value.observation = Some(observation)
  true
}

///|
#export_name("issuedNativeObservation")
pub fn issued_native_observation(
  value : IssuedNativeFixture,
) -> @duckdb_query.DuckDBNativeObservation {
  value.observation.unwrap()
}

///|
#export_name("issuedNativeDocument")
pub fn issued_native_document(value : IssuedNativeFixture) -> String {
  match value.observation {
    Some(observation) =>
      @encode.document_text(
        @duckdb_query.duckdb_native_observation_document(observation),
      )
    None => "null"
  }
}

///|
#export_name("issuedNativeVerify")
pub fn issued_native_verify(value : IssuedNativeFixture) -> Bool {
  guard value.observation is Some(observation) else { return false }
  @acquisition_host.verify_native_host(value.host, observation)
}

///|
// Diagnostic row material only. This does not fabricate engine completion.
#export_name("issuedNativeMaterialize")
pub fn issued_native_materialize(
  value : IssuedNativeFixture,
  max_rows : Int32,
) -> String {
  guard value.observation is Some(observation) else { return "null" }
  guard @acquisition_host.native_host_output(
      value.host,
      observation,
      max_rows,
      {
        max_nodes: 10000,
        max_text_bytes: 100000,
        max_depth: 100,
        max_work: 1000000,
      },
    )
    is Ok(output) else {
    return "null"
  }
  guard @duckdb_query.duckdb_native_output_rows(output) is Ok(rows) else {
    return "null"
  }
  try {
    let writer = @encode.writer(1000000, 10000, 100)
    let schema = @execution.admitted_output_schema(rows)
    @encode.begin_array(writer)
    for row in 0..<@execution.admitted_output_row_count(rows) {
      @encode.begin_object(writer)
      for column in 0..<@schema.field_count(schema) {
        @encode.key(
          writer,
          @schema.reference_name(@schema.field_at(schema, column).unwrap().name),
        )
        @admitted.emit_wire_value(
          @execution.admitted_output_cell(rows, row, column).unwrap(),
          writer,
        )
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.finish(writer)
  } catch {
    _ => "null"
  }
}

///|
#export_name("issuedNativeAbort")
pub fn issued_native_abort(value : IssuedNativeFixture) -> Unit {
  @acquisition_host.abort_native_host(value.host)
}

///|
#export_name("issuedNativeClose")
pub fn issued_native_close(value : IssuedNativeFixture) -> Unit {
  @acquisition_host.close_native_host(value.host)
}

///|
#export_name("issuedNativeRequirement")
pub fn issued_native_requirement(value : IssuedNativeFixture) -> String {
  @encode.document_text(@planning.query_requirement_document(value.requirement))
}

///|
#export_name("issuedNativeIds")
pub fn issued_native_ids(value : IssuedNativeFixture) -> String {
  let (issuer, attempt, view) = @duckdb_query.duckdb_native_attempt_identity(
    value.attempt,
  ).unwrap()
  Json([issuer, attempt, view]).stringify()
}
