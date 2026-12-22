///|
let run_state_wire_version = "actql-run-state/0.1"

///|
#derive(Eq)
pub(all) struct RunId(String)

///|
#derive(Eq)
pub(all) struct RunRevision(Int64)

///|
#derive(Eq)
pub(all) struct ControlRevision(Int64)

///|
pub impl Compare for RunRevision with fn compare(self, other) {
  let RunRevision(left) = self
  let RunRevision(right) = other
  left.compare(right)
}

///|
pub impl Compare for ControlRevision with fn compare(self, other) {
  let ControlRevision(left) = self
  let ControlRevision(right) = other
  left.compare(right)
}

///|
#derive(Eq)
pub(all) enum RunPhysicalStop {
  Unknown
  Confirmed
}

///|
#derive(Eq)
pub(all) struct RunStateControl {
  revision : ControlRevision
  cancellation_requested : Bool
  physical_stop : RunPhysicalStop
}

///|
pub(all) struct RunStateOrder {
  id : RunId
  revision : RunRevision
  control : RunStateControl?
}

///|
#derive(Eq)
pub(all) enum RunStateWireIssue {
  MalformedRunState
  RunStateContractMismatch
  UnknownRunState
}

///|
/// The same admitted public Run state used by the Host issuer and Client
/// reader. Its validated data carries no permission or durable ownership.
pub struct RunStateWire {
  value : @json.CanonicalValue
  order : RunStateOrder
  status : RunOutcomeStatus
  status_text : String
}

///|
fn run_state_position(body : @json.CanonicalValue, field : String) -> Int64? {
  guard @json.object_field(body, field) is Some(@json.Number(number)) else {
    return None
  }
  @scalar.read_safe_integer(number)
}

///|
fn run_state_public_control(value : @json.CanonicalValue) -> RunStateControl? {
  guard run_state_position(value, "revision") is Some(revision) &&
    @json.object_field(value, "cancellation_requested")
    is Some(@json.Bool(requested)) &&
    contract_string_from_value(value, "physical_stop") is Some(stop) else {
    return None
  }
  let physical_stop : RunPhysicalStop = match stop {
    "unknown" => Unknown
    "confirmed" => Confirmed
    _ => return None
  }
  Some({
    revision: ControlRevision(revision),
    cancellation_requested: requested,
    physical_stop,
  })
}

///|
fn admit_run_state_wire(
  value : @json.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> RunStateWire? {
  guard validate_run_state_shape(value, max_bytes, max_nodes, max_depth) &&
    contract_string_from_value(value, "run_id") is Some(id) &&
    run_state_position(value, "revision") is Some(revision) &&
    contract_string_from_value(value, "status") is Some(status_text) &&
    read_run_outcome_status(status_text) is Some(status) else {
    return None
  }
  let control = match @json.object_field(value, "control") {
    None => None
    Some(value) => {
      guard run_state_public_control(value) is Some(control) else {
        return None
      }
      Some(control)
    }
  }
  Some({
    value,
    order: { id: RunId(id), revision: RunRevision(revision), control, },
    status,
    status_text,
  })
}

///|
/// Decode one already captured JSON value with the public Run state's existing
/// registered schema. The discriminants keep their public refusal precedence.
pub fn decode_run_state_wire(
  value : Json,
) -> Result[RunStateWire, RunStateWireIssue] {
  guard value is Object(fields) &&
    fields.get("version") is Some(String(version)) &&
    !version.is_empty() &&
    fields.get("status") is Some(String(status)) &&
    !status.is_empty() else {
    return Err(MalformedRunState)
  }
  if version != run_state_wire_version {
    return Err(RunStateContractMismatch)
  }
  if read_run_outcome_status(status) is None {
    return Err(UnknownRunState)
  }
  // The schema has at most four nested containers. Its text and list shapes
  // are unbounded here because the transport owns its physical wire budget.
  let max_units = 2147483647
  let canonical = @json.from_json(
    value,
    max_units,
    8,
    max_units,
    data_keys=true,
  ) catch {
    _ => return Err(MalformedRunState)
  }
  match admit_run_state_wire(canonical, max_units, max_units, 8) {
    Some(wire) => Ok(wire)
    None => Err(MalformedRunState)
  }
}

///|
pub fn RunStateWire::observation_fact(
  self : RunStateWire,
) -> (String, Int64, Bool?, String)? {
  let (revision, physical_stop) = match self.order.control {
    Some(control) => {
      let ControlRevision(revision) = control.revision
      (
        revision,
        if control.physical_stop is Confirmed {
          Some(true)
        } else {
          None
        },
      )
    }
    None => {
      let RunRevision(revision) = self.order.revision
      (revision, None)
    }
  }
  run_observation_key(self.status_text, revision, None, physical_stop).map(key => {
    (self.status_text, revision, physical_stop, key)
  })
}

///|
pub fn RunStateWire::order(self : RunStateWire) -> RunStateOrder {
  self.order
}
