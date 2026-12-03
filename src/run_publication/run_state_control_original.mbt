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
    is Ok(state) &&
    @json.object_fields(state) is Some(fields) else {
    return Err(InvalidObservation)
  }
  guard issue_run_control_observation_wire(
      control_revision, cancellation_requested, physically_unstarted, pre_dispatch_failure_confirmed,
      physical_close_confirmed,
    )
    is Ok(control_wire) &&
    parse_contract_wire(control_wire, 1024, 16, 4, data_keys=true)
    is Ok(control) else {
    return Err(InvalidObservation)
  }
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    let mut inserted = false
    for (name, value) in fields {
      if name == "control" {
        continue
      }
      if !inserted && @canonical.compare_utf16("control", name) < 0 {
        @encode.key(writer, "control")
        @json.emit_value(control, writer)
        inserted = true
      }
      @encode.key(writer, name)
      @json.emit_value(value, writer)
    }
    if !inserted {
      @encode.key(writer, "control")
      @json.emit_value(control, writer)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(ObservationEncoding)
  }
}
