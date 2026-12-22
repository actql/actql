///|
pub(all) struct BroadHostLimits {
  physical : @duckdb.PhysicalResultLimits
  metadata_work : Int32
  retention : @execution.ValueLimits
  completion : @duckdb_query.DuckDBBroadCompletionLimits
  transport : @duckdb.TransportColumnLimits
}

///|
struct BroadHostConfiguration {
  contracts : @planning.QueryEvidenceContracts
  requirement : @planning.QueryRequirement
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement]
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBQueryPreparation,
  ]
  limits : BroadHostLimits
}

///|
struct BroadHostRun {
  configuration : BroadHostConfiguration
  issuer : @duckdb_query.DuckDBQueryIssuer
  attempt : @duckdb_query.DuckDBBroadAttempt
  scan : @duckdb.BroadScan
  mut closed : Bool
}

///|
pub(all) enum BroadHostIssue {
  InvalidState
  Evidence(@duckdb_query.DuckDBEvidenceIssue)
  Attempt(@duckdb_query.DuckDBBroadAttemptIssue)
}

///|
/// Captures exact checked ownership, not a serialized replacement or verifier.
pub fn configure_broad_host(
  contracts : @planning.QueryEvidenceContracts,
  requirement : @planning.QueryRequirement,
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBQueryPreparation,
  ],
  limits : BroadHostLimits,
) -> BroadHostConfiguration {
  { contracts, requirement, choice, candidate, limits, }
}

///|
pub fn configured_broad_host_limits(
  value : BroadHostConfiguration,
) -> BroadHostLimits {
  value.limits
}

///|
pub fn configured_broad_host_source(
  value : BroadHostConfiguration,
) -> (String, String) {
  @planning.query_requirement_source(value.requirement)
}

///|
/// Trusted bootstrap only. The standard Node entry owns the verifier installation.
pub fn start_configured_broad_host(
  configuration : BroadHostConfiguration,
  nonce : String,
  verify : (@duckdb_query.DuckDBBroadAttempt) -> Bool,
) -> Result[BroadHostRun, BroadHostIssue] {
  let issuer = match
    @duckdb_query.prepare_duckdb_query_issuer(
      configuration.contracts,
      configuration.requirement,
      nonce,
      128,
      verify,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let attempt = match
    @duckdb_query.prepare_issued_duckdb_broad_attempt(
      issuer,
      configuration.choice,
      configuration.candidate,
    ) {
    Ok(value) => value
    Err(issue) => {
      @duckdb_query.close_duckdb_query_issuer(issuer)
      return Err(Evidence(issue))
    }
  }
  // Selection was validated above; retrieve the exact registered payload.
  let preparation = @planning.acquisition_choice_payload(
    configuration.choice,
    configuration.candidate,
  ).unwrap()
  Ok({
    configuration,
    issuer,
    attempt,
    scan: @duckdb_query.duckdb_query_broad_scan(preparation),
    closed: false,
  })
}

///|
pub fn broad_host_attempt(
  run : BroadHostRun,
) -> @duckdb_query.DuckDBBroadAttempt {
  run.attempt
}

///|
pub fn broad_host_scan(run : BroadHostRun) -> @duckdb.BroadScan {
  run.scan
}

///|
pub fn broad_host_source_statement(
  run : BroadHostRun,
  kind : NativeSourceStatementKind,
) -> Result[NativeSourceStatement, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  let scan = broad_host_scan(run)
  match kind {
    Metadata => {
      guard @duckdb.broad_scan_metadata_parameter(scan, 0) is Some(schema) &&
        @duckdb.broad_scan_metadata_parameter(scan, 1) is Some(table) else {
        return Err(InvalidState)
      }
      Ok({
        sql: @duckdb.broad_scan_metadata_sql(scan),
        parameters: [schema, table],
        max_rows: 1,
      })
    }
    Rows =>
      Ok({
        sql: @duckdb.broad_scan_sql(scan),
        parameters: [],
        max_rows: run.configuration.limits.physical.max_rows,
      })
  }
}

///|
pub fn broad_host_metadata(
  run : BroadHostRun,
  rows : Int32,
  fields : Array[(String, @duckdb.PhysicalType)],
  columns : Array[@decode.Cursor],
) -> Result[Unit, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.admit_duckdb_broad_metadata(run.attempt, rows, fields, columns).map_err(issue => {
      Attempt(issue)
    },
  )
}

///|
pub fn begin_broad_host_receipt(
  run : BroadHostRun,
  fields : Array[(String, @duckdb.PhysicalType)],
) -> Result[Unit, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  let limits = run.configuration.limits
  @duckdb_query.begin_duckdb_broad_receipt(
    run.attempt,
    fields,
    limits.physical,
    limits.metadata_work,
    limits.retention,
  ).map_err(issue => Attempt(issue))
}

///|
pub fn accept_broad_host_chunk(
  run : BroadHostRun,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.accept_duckdb_broad_chunk(run.attempt, rows, columns).map_err(issue => {
    Attempt(issue)
  })
}

///|
pub fn finish_broad_host_receipt(
  run : BroadHostRun,
) -> Result[Unit, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.finish_duckdb_broad_receipt(run.attempt).map_err(issue => {
    Attempt(issue)
  })
}

///|
pub fn complete_broad_host(
  run : BroadHostRun,
) -> Result[@duckdb_query.DuckDBBroadObservation, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.complete_duckdb_broad_capture(
    run.issuer,
    run.attempt,
    run.configuration.limits.completion,
  ).map_err(issue => Evidence(issue))
}

///|
pub fn bind_broad_host_input(
  run : BroadHostRun,
  observation : @duckdb_query.DuckDBBroadObservation,
  receiver : @lower.BoundPrepared,
  input_index : Int32,
) -> Result[@execution.BoundProducerInput, BroadHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  let producer = @query.query_sequence_owner(
    @planning.query_material_owner(
      @planning.query_requirement_material(run.configuration.requirement),
    ),
  )
  @duckdb_query.bind_captured_duckdb_broad_input(
    run.issuer,
    run.attempt,
    observation,
    receiver,
    input_index,
    producer,
  ).map_err(issue => Evidence(issue))
}

///|
/// Keep the exact completed broad observation and its existing verified
/// Source owner together. This does not re-execute the residual computation
/// or establish authority from a caller-supplied observation CID.
struct BroadHostSourceCapture {
  run : BroadHostRun
  observation : @duckdb_query.DuckDBBroadObservation
  source : @query.CapturedInputSource
}

///|
pub fn capture_broad_host_source(
  run : BroadHostRun,
  observation : @duckdb_query.DuckDBBroadObservation,
) -> Result[BroadHostSourceCapture, @query.CapturedSourceIssue] {
  if run.closed {
    return Err(Unavailable)
  }
  @duckdb_query.broad_captured_source(run.issuer, run.attempt, observation).map(source => {
      run,
      observation,
      source,
    },
  )
}

///|
pub fn broad_host_source_capture_document(
  capture : BroadHostSourceCapture,
) -> String {
  @encode.document_text(
    @duckdb_query.duckdb_broad_observation_document(capture.observation),
  )
}

///|
pub fn broad_host_source_capture_source(
  capture : BroadHostSourceCapture,
) -> Result[@query.CapturedInputSource, @query.CapturedSourceIssue] {
  if capture.run.closed || !@query.captured_source_available(capture.source) {
    return Err(Unavailable)
  }
  Ok(capture.source)
}

///|
pub fn broad_host_source_capture_identity_matches(
  capture : BroadHostSourceCapture,
  identity : @query.CapturedSourceRelationIdentity,
) -> Bool {
  match broad_host_source_capture_source(capture) {
    Ok(source) =>
      @query.captured_source_relation_identity_matches_source(identity, source)
    Err(_) => false
  }
}

///|
pub fn broad_host_source_capture_observation_cid(
  capture : BroadHostSourceCapture,
) -> String? {
  match broad_host_source_capture_source(capture) {
    Ok(_) =>
      Some(@duckdb_query.duckdb_broad_observation_cid(capture.observation))
    Err(_) => None
  }
}

///|
pub fn broad_host_source_capture_source_ref(
  capture : BroadHostSourceCapture,
) -> String? {
  match broad_host_source_capture_source(capture) {
    Ok(_) =>
      Some(
        @planning.query_requirement_source(
          capture.run.configuration.requirement,
        ).0,
      )
    Err(_) => None
  }
}

///|
pub fn abort_broad_host(run : BroadHostRun) -> Unit {
  @duckdb_query.abort_duckdb_broad_attempt(run.attempt)
}

///|
pub fn close_broad_host(run : BroadHostRun) -> Unit {
  if !run.closed {
    abort_broad_host(run)
    @duckdb_query.close_duckdb_query_issuer(run.issuer)
    run.closed = true
  }
}
