///|
// The shared shape owns selection and canonicalization. Native supplies the
// actual parser and writer reservations that belong to its consuming Read.
fn native_run_observation_codec(
  before_construction : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])?,
) -> @host.ClientRunObservationCodec[NativeClientRunJournalIssue] {
  {
    fields: wire => native_run_observation_cursor(wire, before_construction),
    compiled_plan_input: wire => {
      match before_construction {
        Some(reserve) =>
          native_cold_run_plan_input("compiled_plan", wire, reserve)
        None =>
          @host.client_run_observation_plan_payload(wire, 65536, 8192, 64).map_err(_ => {
              CustodyLost
            },
          )
      }
    },
    plan_view_input: wire => {
      match before_construction {
        Some(reserve) => native_cold_plan_view_input(wire, reserve)
        None =>
          @host.client_run_observation_plan_view_payload(
            wire,
            65536,
            8192,
            64,
            NativeClientRunJournalIssue::CustodyLost,
          )
      }
    },
    write_limit: (bytes, units) => {
      native_metadata_writer_limit(bytes, units, before_construction)
    },
    malformed: CustodyLost,
    foreign: ForeignRun,
    encoding: Encoding,
    capacity: CapacityExceeded,
  }
}

///|
fn native_run_observation_originals_wire(
  original : @host.ClientRunObservationOriginals,
  before_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[String, NativeClientRunJournalIssue] {
  @host.write_client_run_observation_originals(
    original,
    native_run_observation_codec(before_construction),
  )
}

///|
fn capture_native_run_observation_originals(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[@host.ClientRunObservationOriginals, NativeClientRunJournalIssue] {
  @host.capture_client_run_observation_originals(compiled, definition).map_err(_ => {
    ForeignRun
  })
}

///|
fn native_run_observation_cursor(
  wire : String,
  before_construction : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])?,
) -> Result[@decode.Cursor, NativeClientRunJournalIssue] {
  if before_construction is Some(reserve) {
    return native_metadata_fields_in_original_read(wire, reserve)
  }
  @host.client_run_observation_cursor(wire, 131072).map_err(_ => CustodyLost)
}

///|
// Immutable metadata from the existing bounded row reader. These exact
// originals supply no current permission, execution or physical lifetime.
priv struct NativeClientStoredRunObservation {
  wire : String
  definition_cid : String
  program_cid : String?
  observation : @host.ClientRunObservationOriginals
}

///|
fn NativeClientStoredRunObservation::matches(
  self : NativeClientStoredRunObservation,
  wire : String,
  definition : @publication.PublicationContract,
  program_cid : String?,
) -> Bool {
  self.wire == wire &&
  self.definition_cid == @publication.publication_contract_identity(definition) &&
  self.program_cid == program_cid
}

///|
fn read_native_stored_run_observation(
  wire : String,
  definition : @publication.PublicationContract,
  program_cid : String?,
  before_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientStoredRunObservation, NativeClientRunJournalIssue] {
  let original = match
    @host.read_client_run_observation_originals(
      definition,
      wire,
      program_cid,
      65536,
      8192,
      64,
      native_run_observation_codec(before_construction),
      _ => CustodyLost,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    wire,
    definition_cid: @publication.publication_contract_identity(definition),
    program_cid,
    observation: original,
  })
}

///|
// Only a fresh checked Computation capture can avoid cold readmission. Typed
// observations alone (including Effect callers) carry no such Run binding.
fn captured_native_run_stored_observation(
  captured : NativeClientCapturedRunPlan,
  observation : @host.ClientRunObservationOriginals,
  definition : @publication.PublicationContract,
  program : String,
  before_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientStoredRunObservation, NativeClientRunJournalIssue] {
  if captured.definition_cid !=
    @publication.publication_contract_identity(definition) ||
    captured.program_cid != program ||
    captured.prepared !=
    @publication.run_evidence_value_json(observation.prepared()) ||
    captured.authorization !=
    @publication.run_evidence_value_json(observation.authorization()) {
    return Err(ForeignRun)
  }
  let bound = match
    @host.bind_client_run_observation_plan(
      observation,
      captured.original,
      definition,
      program,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignRun)
  }
  let wire = match
    native_run_observation_originals_wire(bound, before_construction~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    wire,
    definition_cid: captured.definition_cid,
    program_cid: Some(captured.program_cid),
    observation: bound,
  })
}
