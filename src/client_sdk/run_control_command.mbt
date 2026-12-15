///|
/// The SDK and Native command surfaces accept the same explicit cancellation
/// revision. Observation, when requested, supplies a value to this same check.
pub fn client_cancellation_revision(value : Double) -> Int32? {
  guard value >= 0.0 && value <= 2147483647.0 && value.floor() == value else {
    return None
  }
  Some(value.to_int())
}

///|
/// Issue the original Explorer resume command from the admitted Run reference.
pub fn prepare_client_resume_command(
  run : Json,
  operation_id : String,
  revision : Double,
  until : String,
) -> String? {
  guard client_cancellation_revision(revision) is Some(expected) &&
    (until == "step" || until == "terminal") else {
    return None
  }
  let command : Json = {
    "version": "actql-control-command/0.1",
    "operation": "resume",
    "run_ref": run,
    "operation_id": operation_id,
    "expected_control_revision": expected,
    "interval": { "until": until, "guards": Json::null() },
  }
  @publication.seal_run_evidence_value(
    "control_command",
    command.stringify(),
    65536,
    10000,
    64,
  )
  .to_option()
  .map(@publication.run_evidence_value_json)
}
