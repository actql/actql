///|
/// This export borrows configuration data. Delivery, context and connection
/// registration stay with the Host. Later fields are read only after earlier
/// groups pass admission, including when the application supplies accessors.
extern "js" fn observation_object(value : WireValue) -> Bool =
  #|value => value !== null && typeof value === 'object' && !Array.isArray(value)

///|
extern "js" fn observation_false(value : WireValue) -> Bool =
  #|value => value === false

///|
extern "js" fn observation_string(value : String) -> WireValue =
  #|value => value

///|
extern "js" fn observation_record() -> WireValue =
  #|() => ({})

///|
extern "js" fn observation_copy(
  base : WireValue,
  value : WireValue,
) -> WireValue =
  #|(base, value) => ({...base, ...value})

///|
extern "js" fn observation_names(value : FixedArray[String]) -> WireValue =
  #|value => value

///|
extern "js" fn observation_unique_count(items : WireValue) -> Int32 =
  #|items => new Set(items).size

///|
extern "js" fn observation_fields(
  read : () -> WireValue,
  allowed : (String) -> Bool,
) -> Bool =
  #|(read, allowed) => read() === undefined || !!read() && typeof read() === 'object' &&
  #|  !Array.isArray(read()) && Object.keys(read()).every(allowed)

///|
fn host_observation_limits() -> WireValue {
  let result = observation_record()
  for entry in @policy.host_observation_limits() {
    wire_set(result, entry.0, wire_number_value(entry.1.to_double()))
  }
  result
}

///|
#export_name("hostObservationProfile")
pub fn host_observation_profile() -> WireValue {
  let profile = observation_record()
  wire_set(profile, "limits", host_observation_limits())
  wire_set(
    profile,
    "requiredAttributes",
    observation_names(@policy.required_observation_attributes()),
  )
  wire_set(
    profile,
    "availableMeasurements",
    observation_names(@policy.available_observation_measurements()),
  )
  profile
}

///|
#export_name("validHostObservationKeys")
pub fn valid_host_observation_keys(keys : FixedArray[String]) -> Bool {
  keys.all(key => {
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
  })
}

///|
fn observation_default(value : WireValue, fallback : WireValue) -> WireValue {
  if wire_undefined(value) {
    fallback
  } else {
    value
  }
}

///|
/// Use the caller's original iteration, membership and filtering operations.
/// Indexed accessors may throw or change later fields during admission.
extern "js" fn observation_operation_items(
  requested : WireValue,
  removed : WireValue,
) -> FixedArray[WireValue] =
  #|(requested, removed) => [...requested, ...removed]

///|
extern "js" fn observation_some(
  items : WireValue,
  rejected : (WireValue) -> Bool,
) -> Bool =
  #|(items, rejected) => items.some(rejected)

///|
extern "js" fn observation_members(
  items : WireValue,
  keep : (WireValue) -> Bool,
) -> FixedArray[String] =
  #|(items, keep) => items.filter(keep)

///|
extern "js" fn observation_contains(
  items : WireValue,
  item : WireValue,
) -> Bool =
  #|(items, item) => items.includes(item)

///|
fn observation_included(
  requested : WireValue,
  removed : WireValue,
) -> FixedArray[String] {
  observation_members(requested, item => !observation_contains(removed, item))
}

///|
fn valid_observation_list(
  items : WireValue,
  names : FixedArray[String],
) -> Bool {
  wire_is_array(items) &&
  wire_array(items).length() <= names.length() &&
  observation_unique_count(items) == wire_array(items).length() &&
  !observation_some(items, item => !names.contains(wire_string(item)))
}

///|
fn observation_selection(
  group : @policy.ObservationGroup,
  value : WireValue,
  resources~ : FixedArray[String] = [],
) -> Result[FixedArray[String], String] {
  if wire_undefined(value) || (group is Correlations && wire_true(value)) {
    return Ok(group.defaults())
  }
  if group is Correlations && observation_false(value) {
    return Ok([])
  }
  guard observation_object(value) &&
    wire_object_keys(value).all(key => key == "include" || key == "exclude") else {
    return Err("InvalidHostObservationSelection")
  }
  let names = group.names(resources~)
  let requested = observation_or(
    wire_field(value, "include"),
    observation_names(group.defaults()),
  )
  let removed = observation_or(
    wire_field(value, "exclude"),
    observation_names([]),
  )
  guard valid_observation_list(requested, names) &&
    valid_observation_list(removed, names) else {
    return Err("InvalidHostObservationSelection")
  }
  let selected = observation_included(requested, removed)
  if group is Measurements && !selected.all(name => group.supported(name)) {
    return Err("UnsupportedObservationCostSource")
  }
  Ok(selected)
}

///|
fn observation_or(value : WireValue, fallback : WireValue) -> WireValue {
  if wire_null(value) || wire_undefined(value) {
    fallback
  } else {
    value
  }
}

///|
extern "js" fn observation_projection(
  scope : String,
  revision : String,
  limits : WireValue,
  operations : FixedArray[String],
  correlations : FixedArray[String],
  correlation : Bool,
  external_trace : Bool,
  measurements : FixedArray[String],
  attribute_exclusions : WireValue,
  event_level : String,
) -> WireValue =
  #|(scope, revision, limits, operations, correlations, correlation, externalTrace, measurements, attributeExclusions, eventLevel) =>
  #|  ({scope, revision, limits, operations, correlations, correlation, externalTrace, measurements, attributeExclusions, eventLevel})

///|
#export_name("selectHostObservation")
pub fn select_host_observation(
  options : WireValue,
  resources : FixedArray[String],
  measurements : () -> WireValue,
  attributes : () -> WireValue,
  events : () -> WireValue,
) -> WireValue {
  let scope = wire_string(
    observation_default(
      wire_field(options, "scope"),
      observation_string("local"),
    ),
  )
  let revision = wire_string(
    observation_default(
      wire_field(options, "revision"),
      observation_string("metadata/0.1"),
    ),
  )
  let limits = observation_default(
    wire_field(options, "limits"),
    observation_record(),
  )
  let operations = @policy.ObservationGroup::Operations
  let names = operations.names()
  let requested = observation_default(
    wire_field(options, "include"),
    observation_names(names),
  )
  let removed = observation_default(
    wire_field(options, "exclude"),
    observation_names([]),
  )
  let maxima = host_observation_limits()
  guard @policy.valid_observation_label(scope, revision=false) &&
    @policy.valid_observation_label(revision, revision=true) &&
    wire_is_array(requested) &&
    wire_is_array(removed) &&
    wire_array(requested).length() <= names.length() &&
    wire_array(removed).length() <= names.length() &&
    observation_unique_count(requested) == wire_array(requested).length() &&
    observation_unique_count(removed) == wire_array(removed).length() &&
    observation_operation_items(requested, removed).all(item => {
      names.contains(wire_string(item))
    }) &&
    observation_object(limits) &&
    wire_object_keys(limits).all(key => wire_has(maxima, key)) else {
    return observation_string("InvalidHostObservationConfiguration")
  }
  let correlations = match
    observation_selection(Correlations, wire_field(options, "correlation")) {
    Ok(value) => value
    Err(issue) => return observation_string(issue)
  }
  let measured = match observation_selection(Measurements, measurements()) {
    Ok(value) => value
    Err(issue) => return observation_string(issue)
  }
  if !wire_undefined(attributes()) {
    let copied = observation_copy(observation_record(), attributes())
    if observation_selection(Attributes, copied, resources~) is Err(issue) {
      return observation_string(issue)
    }
  }
  guard observation_fields(attributes, key => key == "exclude") else {
    return observation_string("InvalidHostObservationSelection")
  }
  let exclusions = optional_wire_field(attributes(), "exclude")
  let level = optional_wire_field(events(), "level")
  let event_level = if wire_undefined(level) || wire_null(level) {
    "lifecycle"
  } else {
    wire_string(level)
  }
  guard observation_fields(events, key => key == "level") &&
    (event_level == "lifecycle" || event_level == "diagnostic") else {
    return observation_string("InvalidHostObservationSelection")
  }
  let selected = observation_copy(maxima, limits)
  for key in wire_object_keys(selected) {
    guard wire_has(maxima, key) &&
      @policy.valid_observation_limit(
        wire_number(wire_field(selected, key)),
        wire_number(wire_field(maxima, key)).to_int(),
      ) else {
      return observation_string("InvalidHostObservationLimit")
    }
  }
  observation_projection(
    scope,
    revision,
    selected,
    observation_included(requested, removed),
    correlations,
    !correlations.is_empty(),
    correlations.contains("external_trace"),
    measured,
    observation_or(exclusions, observation_names([])),
    event_level,
  )
}
