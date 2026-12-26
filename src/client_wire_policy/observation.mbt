///|
/// Limits are also the defaults. Preserve this order in the revision preimage.
pub fn host_observation_limits() -> FixedArray[(String, Int32)] {
  [
    ("recordBytes", 4096),
    ("queueRecords", 256),
    ("queueBytes", 1048576),
    ("requestRecords", 128),
    ("runRecords", 2048),
    ("runBytes", 1048576),
    ("segmentRecords", 512),
    ("activeSegments", 64),
    ("shutdownMs", 1000),
    ("journalRuns", 1024),
  ]
}

///|
pub fn valid_observation_limit(value : Double, maximum : Int32) -> Bool {
  value >= 1.0 && value <= maximum.to_double() && value.floor() == value
}

///|
pub fn valid_observation_label(value : String, revision~ : Bool) -> Bool {
  if value.is_empty() || value.length() > 64 {
    return false
  }
  for unit in value {
    match unit {
      'a'..<='z' | 'A'..<='Z' | '0'..<='9' | '.' | '_' | '-' => ()
      '/' if revision => ()
      _ => return false
    }
  }
  true
}

///|
pub(all) enum ObservationGroup {
  Operations
  Correlations
  Measurements
  Attributes
}

///|
pub fn required_observation_attributes() -> FixedArray[String] {
  ["actql.operation", "actql.event", "actql.observation.version"]
}

///|
pub fn available_observation_measurements() -> FixedArray[String] {
  ["duration", "resources", "rows"]
}

///|
/// Resource names come from the generated Ledger contract at installation.
pub fn ObservationGroup::names(
  self : Self,
  resources~ : FixedArray[String] = [],
) -> FixedArray[String] {
  match self {
    Operations =>
      [
        "run", "check", "planning", "source", "compute", "infer", "effect", "approval",
        "checkpoint", "recovery", "publication", "cleanup",
      ]
    Correlations => ["run", "task", "attempt", "external_trace"]
    Measurements =>
      ["duration", "rows", "bytes", "requests", "tokens", "resources", "cost"]
    Attributes => {
      let names = [
        ..required_observation_attributes(),
        "actql.outcome",
        "actql.check.verdict",
        "actql.task.ordinal",
        "actql.attempt.ordinal",
        "actql.model.slot.ordinal",
        "actql.owner.revision",
        "actql.cleanup.pending",
        "actql.physical_stop",
        "actql.run.definition_cid",
        "actql.run.id",
        "actql.model.attempt_cid",
        "http.request.method",
        "http.route",
        "http.response.status_code",
        "error.type",
        "service.name",
        "service.version",
        "deployment.environment.name",
        "actql.failure.phase",
        "actql.failure.kind",
        "actql.unit.ordinal",
        "actql.step.ordinal",
        "actql.logical_step.key",
        "actql.logical_boundary.phase",
        "actql.logical_boundary.reason",
        "actql.rows.owner",
        "actql.rows.selection",
        "actql.rows.kind",
        "actql.rows.returned",
        "actql.rows.unrelated",
        "actql.rows.coverage",
        ..resources,
      ]
      FixedArray::from_array(names[:])
    }
  }
}

///|
/// This metadata profile has no pricing source. Excluding cost is valid.
pub fn ObservationGroup::supported(self : Self, name : String) -> Bool {
  !(self is Measurements && name == "cost")
}

///|
pub fn ObservationGroup::defaults(self : Self) -> FixedArray[String] {
  match self {
    Attributes => []
    Operations | Correlations => self.names()
    Measurements =>
      FixedArray::from_iter(
        self.names().iter().filter(name => self.supported(name)),
      )
  }
}
