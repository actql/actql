///|
/// The five admitted inputs to the public control observation.
pub(all) struct RunControlFacts {
  revision : Int32
  cancellation_requested : Bool
  physically_unstarted : Bool
  pre_dispatch_failure_confirmed : Bool
  physical_close_confirmed : Bool
}

///|
fn RunControlFacts::value(
  self : Self,
) -> Result[@json.CanonicalValue, RunStateIssue] {
  if self.revision < 0 {
    return Err(ActionStatusMismatch)
  }
  let stopped = self.physical_close_confirmed ||
    self.pre_dispatch_failure_confirmed ||
    (self.cancellation_requested && self.physically_unstarted)
  let value = Json::object(
    Map([
      ("cancellation_requested", Json(self.cancellation_requested)),
      (
        "physical_stop",
        Json::string(if stopped { "confirmed" } else { "unknown" }),
      ),
      ("revision", Json(self.revision)),
    ]),
  )
  Ok(@json.from_json(value, 16, 4, 1024, data_keys=true)) catch {
    _ => Err(Encoding)
  }
}

///|
/// Control data in an already validated RunState observation.
pub fn RunStateObservation::control_revision_and_stop(
  self : RunStateObservation,
) -> (Int64, Bool)? {
  guard @json.object_field(self.value, "control") is Some(control) &&
    @json.object_field(control, "revision") is Some(@json.Number(number)) &&
    @scalar.read_safe_integer(number) is Some(revision) &&
    contract_string_from_value(control, "physical_stop") is Some(stop) else {
    return None
  }
  Some((revision, stop == "confirmed"))
}

///|
/// Insert the existing control projection into the state issued by the
/// original published or unpublished observation. The resulting state is
/// still validated and revisioned by prepare_run_state_observation.
pub fn run_state_wire_with_control(
  state_wire : String,
  control_revision : Int32,
  cancellation_requested : Bool,
  physically_unstarted : Bool,
  pre_dispatch_failure_confirmed : Bool,
  physical_close_confirmed : Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunStateObservationIssue] {
  guard parse_contract_wire(
      state_wire,
      max_bytes,
      max_nodes,
      max_depth,
      data_keys=true,
    )
    is Ok(state) else {
    return Err(InvalidObservation)
  }
  let facts : RunControlFacts = {
    revision: control_revision,
    cancellation_requested,
    physically_unstarted,
    pre_dispatch_failure_confirmed,
    physical_close_confirmed,
  }
  guard facts.value() is Ok(control) &&
    @json.object_set_field(state, "control", control) is Some(candidate) else {
    return Err(InvalidObservation)
  }
  Ok(@json.stringify_value(candidate, max_bytes, max_nodes, max_depth)) catch {
    _ => Err(ObservationEncoding)
  }
}
