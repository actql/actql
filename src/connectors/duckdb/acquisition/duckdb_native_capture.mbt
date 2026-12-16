///|
/// Process-local retained native observation. No durable replay authority and
/// no raw engine CompletedOutput constructor is exposed by this handle.
struct DuckDBNativeObservation {
  records : DuckDBNativeRecords
  document : @encode.EncodedDocument
  cid : String
  bytes : Int32
  nodes : Int32
}

///|
pub fn capture_duckdb_native_query(
  issuer : DuckDBNativeIssuer,
  attempt : DuckDBNativeAttempt,
  records : DuckDBNativeRecords,
  limits : @planning.QueryEvidenceLimits,
) -> Result[DuckDBNativeObservation, DuckDBEvidenceIssue] {
  match verify_duckdb_native_records(issuer, attempt, records) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  if attempt.state is Captured(_) {
    return Err(AlreadyCaptured)
  }
  if limits.max_bytes < 0 || limits.max_nodes < 0 || limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  match @planning.build_query_observation_artifact(records.artifacts, limits) {
    Ok((document, cid, bytes, nodes)) => {
      let observation : DuckDBNativeObservation = {
        records,
        document,
        cid,
        bytes,
        nodes,
      }
      attempt.state = Captured(observation)
      Ok(observation)
    }
    Err(issue) => {
      abort_duckdb_native_attempt(attempt)
      Err(
        match issue {
          @planning.Encoding(cause) => Encoding(cause)
          @planning.InvalidLimits => InvalidLimits
          _ => ForeignRecords
        },
      )
    }
  }
}

///|
pub fn verify_duckdb_native_observation(
  issuer : DuckDBNativeIssuer,
  attempt : DuckDBNativeAttempt,
  observation : DuckDBNativeObservation,
) -> Result[Unit, DuckDBEvidenceIssue] {
  match verify_duckdb_native_records(issuer, attempt, observation.records) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard attempt.state is Captured(actual) && physical_equal(actual, observation) else {
    return Err(ForeignObservation)
  }
  Ok(())
}

///|
pub fn duckdb_native_observation_document(
  value : DuckDBNativeObservation,
) -> @encode.EncodedDocument {
  value.document
}

///|
pub fn duckdb_native_observation_cid(value : DuckDBNativeObservation) -> String {
  value.cid
}

///|
pub fn duckdb_native_observation_usage(
  value : DuckDBNativeObservation,
) -> (Int32, Int32) {
  (value.bytes, value.nodes)
}

///|
/// Logical value-measurement usage for the received result.
pub fn duckdb_native_observation_measurement_usage(
  value : DuckDBNativeObservation,
) -> (Int32, Int32, Int32) {
  @duckdb.native_receiving_measurement_usage(value.records.measurement.receiver)
}

///|
/// Canonical process-evidence material owned by this exact observation.
/// The live issuer/attempt checks remain separate from the serialized bytes.
pub fn duckdb_native_observation_record_at(
  value : DuckDBNativeObservation,
  index : Int32,
) -> (@encode.EncodedDocument, String)? {
  duckdb_native_record_at(value.records, index)
}
