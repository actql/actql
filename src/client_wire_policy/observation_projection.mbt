///|
let observation_version = "actql-observation/0.1"

///|
pub(all) struct ObservationEvent {
  primaryOnly : Bool
  name : String
  operation : String
  event : String
}

///|
fn observation_diagnostics() -> FixedArray[ObservationEvent] {
  fn route(
    name : String,
    operation : String,
    event : String,
  ) -> ObservationEvent {
    { name, operation, event, primaryOnly: false, }
  }
  [
    route("dispatch_reserved", "run", "dispatch_reserved"),
    route("acquisition_started", "source", "attempt_started"),
    route("acquisition_completed", "source", "attempt_completed"),
    route("acquisition_cleanup_started", "cleanup", "cleanup_started"),
    route("acquisition_cleanup_completed", "cleanup", "cleanup_completed"),
    route("computed", "publication", "result_committed"),
    route("dispatch_failed", "run", "dispatch_failed"),
    route("infer_waiting_checkpoint", "approval", "waiting_checkpoint"),
    route("infer_needs_reconciliation", "infer", "needs_reconciliation"),
    route("resume_claimed", "recovery", "resume_claimed"),
    route("recovery_failed", "recovery", "recovery_failed"),
    route("resume_failed", "recovery", "resume_failed"),
    route("model_resume_failed", "recovery", "model_resume_failed"),
    route("model_call_entered", "infer", "attempt_started"),
    route("model_call_observed", "infer", "attempt_observed"),
    route("model_call_replayed", "recovery", "attempt_replayed"),
    route("checkpoint_resolved", "approval", "checkpoint_resolved"),
    route("effect_application_observed", "effect", "application_observed"),
    route("effect_write_observed", "effect", "write_observed"),
  ]
}

///|
fn ObservationSettings::diagnostic(
  self : Self,
  diagnostics : FixedArray[ObservationEvent],
  name : String,
  phase : String?,
) -> FixedArray[ObservationEvent] {
  for item in diagnostics {
    if item.name != name {
      continue
    }
    if name == "dispatch_failed" &&
      self.eventLevel == "diagnostic" &&
      self.operations.contains("infer") &&
      phase
      is Some(
        "original_model_acquired_effect_evidence"
        | "original_effect_source_unit_result_export"
        | "original_effect_source_unit_artifact"
        | "original_infer_component",
      ) {
      return [{ ..item, operation: "infer", primaryOnly: true, }, item]
    }
    return [item]
  }
  []
}

///|
/// Check the supplier before asking for a Run identity or consuming a record.
/// Logical output is all-or-nothing when an identifying field is excluded.
fn ObservationSettings::admit_record(
  self : Self,
  required : FixedArray[String],
  diagnostics : FixedArray[ObservationEvent],
  operation : String,
  event : String,
  logical : FixedArray[String]?,
  selected_rows : Bool,
) -> String {
  if !self.operations.contains(operation) {
    return "skip"
  }
  match event {
    "logical_boundary_observed" | "logical_boundary_unavailable" => {
      guard operation == "compute" &&
        self.correlations.contains("task") &&
        logical is Some(keys) else {
        return "limited"
      }
      if keys.any(key => self.attributeExclusions.contains(key)) {
        return "requiredAttributeExcluded"
      }
    }
    "selected_rows_observed" => if !selected_rows { return "rowsUnavailable" }
    "segment_started"
    | "segment_ended"
    | "check_completed"
    | "owner_observed"
    | "cancellation_requested"
    | "definition_admitted"
    | "physical_start_reserved"
    | "task_started"
    | "task_completed"
    | "transport_completed"
    | "acquisition_interval"
    | "resources_observed" => ()
    _ => if !diagnostics.any(item => item.event == event) { return "limited" }
  }
  if required.any(key => self.attributeExclusions.contains(key)) {
    return "requiredAttributeExcluded"
  }
  "emit"
}

///|
pub(all) struct ObservationFailure {
  code : String
  phase : String
  kind : String
  task : Double?
  unit : Double?
  step : Double?
}

///|
pub(all) struct ObservationFacts {
  diagnostic : ObservationEvent?
  operation : String
  event : String
  outcome : String?
  checkVerdict : String?
  task : Double?
  attempt : Double?
  slot : Double?
  revision : Double?
  cleanupPending : Bool?
  physicalStop : String?
  primaryDiagnostic : ObservationFailure?
  definition : String?
  runId : String?
  attemptCid : String?
  ingress : Bool
  httpMethod : String?
  statusCode : Double?
  borrowed : FixedArray[String]
}

///|
/// Borrow only keys from the caller's already verified, original physical
/// snapshots. No resource or logical payload is read by this projection.
pub(all) enum ObservationAttribute {
  Text(String, String)
  Numeric(String, Double)
  Flag(String, Bool)
  Borrowed(String)
}

///|
fn observation_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for i in 7..<71 {
    match value[i] {
      'a'..<='f' | '0'..<='9' => ()
      _ => return false
    }
  }
  true
}

///|
fn observation_run_id(value : String) -> Bool {
  value.length() <= 128
}

///|
fn observation_outcome(value : String) -> Bool {
  match value {
    "running"
    | "resuming"
    | "succeeded"
    | "failed"
    | "cancelled"
    | "waiting_checkpoint"
    | "needs_reconciliation"
    | "unknown"
    | "pending"
    | "confirmed"
    | "accepted"
    | "already_terminal"
    | "committed"
    | "rejected" => true
    _ => false
  }
}

///|
fn ObservationSettings::project(
  self : Self,
  facts : ObservationFacts,
) -> FixedArray[ObservationAttribute] {
  let output = []
  fn text(key : String, value : String) -> Unit {
    if !self.attributeExclusions.contains(key) {
      output.push(Text(key, value))
    }
  }
  fn ordinal(key : String, value : Double?) -> Unit {
    if value is Some(n) &&
      n >= 0.0 &&
      n <= 9007199254740991.0 &&
      n.floor() == n &&
      !self.attributeExclusions.contains(key) {
      output.push(Numeric(key, n))
    }
  }
  text("actql.operation", facts.operation)
  text("actql.event", facts.event)
  text("actql.observation.version", observation_version)
  // A second infer event borrows only the primary failure and Run. The
  // ordinary diagnostic carries occurrence facts but never Owner or Check data.
  let direct = facts.diagnostic is None
  let occurrence = !(facts.diagnostic is Some({ primaryOnly: true, .. }))
  if occurrence && facts.outcome is Some(value) && observation_outcome(value) {
    text("actql.outcome", value)
  }
  if direct &&
    facts.checkVerdict is Some(value) &&
    value is ("verified" | "invalid" | "undetermined") {
    text("actql.check.verdict", value)
  }
  let task = self.correlations.contains("task")
  if task && occurrence {
    ordinal("actql.task.ordinal", facts.task)
  }
  if facts.event == "dispatch_failed" &&
    self.eventLevel == "diagnostic" &&
    facts.primaryDiagnostic is Some(failure) {
    text("error.type", failure.code)
    text("actql.failure.phase", failure.phase)
    text("actql.failure.kind", failure.kind)
    if task {
      ordinal("actql.task.ordinal", failure.task)
      ordinal("actql.unit.ordinal", failure.unit)
      ordinal("actql.step.ordinal", failure.step)
    }
  }
  let attempt = occurrence && self.correlations.contains("attempt")
  if attempt {
    ordinal("actql.attempt.ordinal", facts.attempt)
    ordinal("actql.model.slot.ordinal", facts.slot)
  }
  if direct {
    ordinal("actql.owner.revision", facts.revision)
    if facts.cleanupPending is Some(flag) &&
      !self.attributeExclusions.contains("actql.cleanup.pending") {
      output.push(Flag("actql.cleanup.pending", flag))
    }
    if facts.physicalStop is Some(value) && observation_outcome(value) {
      text("actql.physical_stop", value)
    }
  }
  for name in facts.borrowed {
    if !self.attributeExclusions.contains(name) {
      output.push(Borrowed(name))
    }
  }
  if self.correlations.contains("run") &&
    facts.definition is Some(cid) &&
    observation_cid(cid) {
    text("actql.run.definition_cid", cid)
    if facts.runId is Some(id) && observation_run_id(id) {
      text("actql.run.id", id)
    }
  }
  if attempt && facts.attemptCid is Some(cid) && observation_cid(cid) {
    text("actql.model.attempt_cid", cid)
  }
  if facts.ingress {
    let verb = match facts.httpMethod {
      Some(
        "GET"
        | "POST"
        | "PUT"
        | "DELETE"
        | "PATCH"
        | "HEAD"
        | "OPTIONS" as value,
      ) => value
      _ => "_OTHER"
    }
    text("http.request.method", verb)
    text("http.route", "/actql/client/0.1/{operation}")
    if facts.event == "segment_ended" &&
      facts.statusCode is Some(code) &&
      code >= 100.0 &&
      code <= 599.0 &&
      code.floor() == code {
      ordinal("http.response.status_code", Some(code))
      if code >= 500.0 {
        text("error.type", code.to_int().to_string())
      }
    }
  }
  FixedArray::from_array(output[:])
}
