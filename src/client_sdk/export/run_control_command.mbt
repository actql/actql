///|
extern "js" fn JsonData::omitted(self : JsonData) -> Bool = "value => value === undefined"

///|
extern "js" fn decode_client_run_command(wire : String) -> JsonData = "wire => JSON.parse(wire)"

///|
#export_name("prepareRunResumeCommand")
pub fn prepare_run_resume_command(
  run : JsonData,
  operation_id : JsonData,
  revision : JsonData,
  until : JsonData,
) -> JsonData {
  guard operation_id.is_string() &&
    revision.is_number() &&
    until.is_string() &&
    @client.prepare_client_resume_command(
      run.read(1),
      operation_id.as_text(),
      revision.as_number(),
      until.as_text(),
    )
    is Some(wire) else {
    return json_null()
  }
  decode_client_run_command(wire)
}

///|
extern "js" fn resolved_client_cancel_revision(
  revision : JsonData,
) -> @js_async.Promise[JsonData] = "revision => Promise.resolve(revision)"

///|
extern "js" fn after_client_cancel_observation(
  observe : () -> @js_async.Promise[JsonData],
  select : (JsonData) -> JsonData,
) -> @js_async.Promise[JsonData] = "(observe, select) => observe().then(select)"

///|
#export_name("resolveRunCancellationRevision")
pub fn resolve_run_cancellation_revision(
  expected : JsonData,
  validate_reference : (Double) -> Bool,
  observe_control : () -> @js_async.Promise[JsonData],
) -> @js_async.Promise[JsonData] {
  let invalid = json_text("InvalidCancellationReference")
  if !expected.omitted() {
    guard expected.is_number() &&
      @client.client_cancellation_revision(expected.as_number())
      is Some(revision) &&
      validate_reference(revision.to_double()) else {
      return resolved_client_cancel_revision(invalid)
    }
    return resolved_client_cancel_revision(json_number(revision.to_double()))
  }
  guard validate_reference(0.0) else {
    return resolved_client_cancel_revision(invalid)
  }
  after_client_cancel_observation(observe_control, control => {
    if control.omitted() {
      json_text("CancellationRevisionUnavailable")
    } else {
      let observed = control.field("revision")
      if observed.is_number() &&
        @client.client_cancellation_revision(observed.as_number())
        is Some(revision) &&
        validate_reference(revision.to_double()) {
        json_number(revision.to_double())
      } else {
        invalid
      }
    }
  })
}
