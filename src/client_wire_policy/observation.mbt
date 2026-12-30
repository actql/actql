///|
#derive(Eq, Debug)
pub(all) struct ObservationLimit[T] {
  name : String
  value : T
}

///|
/// All application data has been copied before this boundary. A missing
/// group means the input was malformed. Missing lists use the profile.
pub(all) struct ObservationSelection {
  keys : FixedArray[String]
  requested : FixedArray[String]?
  removed : FixedArray[String]?
}

///|
pub(all) struct ObservationEvents {
  keys : FixedArray[String]
  level : String?
}

///|
pub(all) struct ObservationInput {
  keys : FixedArray[String]
  scope : String?
  revision : String?
  limits : FixedArray[ObservationLimit[Double]]?
  operations : ObservationSelection?
  correlationDisabled : Bool
  correlations : ObservationSelection?
  measurements : ObservationSelection?
  attributes : ObservationSelection?
  events : ObservationEvents?
}

///|
pub(all) struct ObservationSettings {
  scope : String
  revision : String
  limits : FixedArray[ObservationLimit[Int32]]
  operations : FixedArray[String]
  correlations : FixedArray[String]
  correlation : Bool
  externalTrace : Bool
  measurements : FixedArray[String]
  attributeExclusions : FixedArray[String]
  eventLevel : String
}

///|
pub(all) struct HostObservationProfile {
  limits : FixedArray[ObservationLimit[Int32]]
  requiredAttributes : FixedArray[String]
  version : String
  validCid : (String) -> Bool
  validRunId : (String) -> Bool
  diagnostic : (ObservationSettings, String, String?) -> FixedArray[
    ObservationEvent,
  ]
  admitRecord : (ObservationSettings, String, String, FixedArray[String]?, Bool) -> String
  localBudget : (ObservationSettings) -> ObservationLocalBudget
  project : (ObservationSettings, ObservationFacts) -> FixedArray[
    ObservationAttribute,
  ]
  availableMeasurements : FixedArray[String]
  maxOperations : Int32
  maxCorrelations : Int32
  maxMeasurements : Int32
  maxAttributes : Int32
  select : (ObservationInput?) -> Result[ObservationSettings, String]
}

///|
priv struct ObservationNames {
  operations : FixedArray[String]
  correlations : FixedArray[String]
  measurements : FixedArray[String]
  default_measurements : FixedArray[String]
  attributes : FixedArray[String]
}

///|
/// Limits are also the defaults. Preserve this order in the revision preimage.
fn host_observation_limits() -> FixedArray[ObservationLimit[Int32]] {
  [
    { name: "recordBytes", value: 4096, },
    { name: "queueRecords", value: 256, },
    { name: "queueBytes", value: 1048576, },
    { name: "requestRecords", value: 128, },
    { name: "runRecords", value: 2048, },
    { name: "runBytes", value: 1048576, },
    { name: "segmentRecords", value: 512, },
    { name: "activeSegments", value: 64, },
    { name: "shutdownMs", value: 1000, },
    { name: "journalRuns", value: 1024, },
  ]
}

///|
fn valid_positive_limit(value : Double, maximum : Int32) -> Bool {
  value >= 1.0 && value <= maximum.to_double() && value.floor() == value
}

///|
fn valid_observation_label(value : String, revision~ : Bool) -> Bool {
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
fn valid_observation_names(
  values : FixedArray[String],
  admitted : FixedArray[String],
) -> Bool {
  if values.length() > admitted.length() {
    return false
  }
  for i, value in values {
    if values[:i].contains(value) || !admitted.contains(value) {
      return false
    }
  }
  true
}

///|
fn ObservationSelection::select(
  self : Self,
  names : FixedArray[String],
  defaults~ : FixedArray[String],
) -> FixedArray[String]? {
  let requested = self.requested.unwrap_or(defaults)
  let removed = self.removed.unwrap_or([])
  guard self.keys.all(key => key == "include" || key == "exclude") &&
    valid_observation_names(requested, names) &&
    valid_observation_names(removed, names) else {
    return None
  }
  Some(
    FixedArray::from_iter(
      requested.iter().filter(name => !removed.contains(name)),
    ),
  )
}

///|
fn valid_observation_key(key : String) -> Bool {
  match key {
    "deliver"
    | "currentContext"
    | "scope"
    | "revision"
    | "limits"
    | "include"
    | "exclude"
    | "correlation"
    | "measurements"
    | "attributes"
    | "events" => true
    _ => false
  }
}

///|
fn ObservationNames::select(
  self : Self,
  input : ObservationInput?,
  maxima : FixedArray[ObservationLimit[Int32]],
) -> Result[ObservationSettings, String] {
  let invalid = "InvalidHostObservationConfiguration"
  let invalid_selection = "InvalidHostObservationSelection"
  guard input is Some(data) &&
    data.keys.all(valid_observation_key) &&
    data.limits is Some(limits) &&
    data.operations is Some(requested) else {
    return Err(invalid)
  }
  let scope = data.scope.unwrap_or("local")
  let revision = data.revision.unwrap_or("metadata/0.1")
  guard valid_observation_label(scope, revision=false) &&
    valid_observation_label(revision, revision=true) &&
    requested.select(self.operations, defaults=self.operations)
    is Some(operations) else {
    return Err(invalid)
  }
  guard valid_observation_names(
    limits.map(item => item.name),
    maxima.map(item => item.name),
  ) else {
    return Err(invalid)
  }
  let correlations : FixedArray[String] = if data.correlationDisabled {
    []
  } else {
    guard data.correlations is Some(group) &&
      group.select(self.correlations, defaults=self.correlations) is Some(names) else {
      return Err(invalid_selection)
    }
    names
  }
  guard data.measurements is Some(group) &&
    group.select(self.measurements, defaults=self.default_measurements)
    is Some(measurements) else {
    return Err(invalid_selection)
  }
  if measurements.contains("cost") {
    return Err("UnsupportedObservationCostSource")
  }
  guard data.attributes is Some(attributes) &&
    attributes.keys.all(key => key == "exclude") &&
    data.events is Some(events) &&
    events.keys.all(key => key == "level") else {
    return Err(invalid_selection)
  }
  let exclusions = attributes.removed.unwrap_or([])
  let level = events.level.unwrap_or("lifecycle")
  guard valid_observation_names(exclusions, self.attributes) &&
    (level == "lifecycle" || level == "diagnostic") else {
    return Err(invalid_selection)
  }
  let selected = maxima.copy()
  for i, entry in maxima {
    if limits.iter().find_first(item => item.name == entry.name)
      is Some(supplied) {
      guard valid_positive_limit(supplied.value, entry.value) else {
        return Err("InvalidHostObservationLimit")
      }
      selected[i] = { ..entry, value: supplied.value.to_int(), }
    }
  }
  Ok({
    scope,
    revision,
    limits: selected,
    operations,
    correlations,
    correlation: !correlations.is_empty(),
    externalTrace: correlations.contains("external_trace"),
    measurements,
    attributeExclusions: exclusions,
    eventLevel: level,
  })
}

///|
/// Resource attributes belong to the generated Ledger contract. The adapter
/// uses these sizes to bound its copy before passing the snapshot to select.
pub fn host_observation_profile(
  resources : FixedArray[String],
) -> HostObservationProfile {
  let maxima = host_observation_limits()
  let required : FixedArray[String] = [
    "actql.operation", "actql.event", "actql.observation.version",
  ]
  let operations : FixedArray[String] = [
    "run", "check", "planning", "source", "compute", "infer", "effect", "approval",
    "checkpoint", "recovery", "publication", "cleanup",
  ]
  let correlations : FixedArray[String] = [
    "run", "task", "attempt", "external_trace",
  ]
  let measurements : FixedArray[String] = [
    "duration", "rows", "bytes", "requests", "tokens", "resources", "cost",
  ]
  let attributes = [
    ..required, "actql.outcome", "actql.check.verdict", "actql.task.ordinal", "actql.attempt.ordinal",
    "actql.model.slot.ordinal", "actql.owner.revision", "actql.cleanup.pending",
    "actql.physical_stop", "actql.run.definition_cid", "actql.run.id", "actql.model.attempt_cid",
    "http.request.method", "http.route", "http.response.status_code", "error.type",
    "service.name", "service.version", "deployment.environment.name", "actql.failure.phase",
    "actql.failure.kind", "actql.unit.ordinal", "actql.step.ordinal", "actql.logical_step.key",
    "actql.logical_boundary.phase", "actql.logical_boundary.reason", "actql.rows.owner",
    "actql.rows.selection", "actql.rows.kind", "actql.rows.returned", "actql.rows.unrelated",
    "actql.rows.coverage", ..resources,
  ]
  let diagnostics = observation_diagnostics()
  let groups : ObservationNames = {
    operations,
    correlations,
    measurements,
    default_measurements: FixedArray::from_iter(
      measurements.iter().filter(name => name != "cost"),
    ),
    attributes: FixedArray::from_array(attributes[:]),
  }
  {
    limits: maxima,
    requiredAttributes: required,
    version: observation_version,
    validCid: wire_cid,
    validRunId: observation_run_id,
    diagnostic: (settings, name, phase) => {
      settings.diagnostic(diagnostics, name, phase)
    },
    admitRecord: (settings, operation, event, logical, rows) => {
      settings.admit_record(
        required, diagnostics, operation, event, logical, rows,
      )
    },
    localBudget: observation_local_budget,
    project: (settings, facts) => settings.project(facts),
    availableMeasurements: ["duration", "resources", "rows"],
    maxOperations: operations.length(),
    maxCorrelations: correlations.length(),
    maxMeasurements: measurements.length(),
    maxAttributes: attributes.length(),
    select: input => groups.select(input, maxima),
  }
}
