///|
test "observation labels distinguish scopes from revision paths and keep the ASCII boundary" {
  let label = "0123456789abcdef".repeat(4)
  assert_true(valid_observation_label(label, revision=false))
  assert_false(valid_observation_label(label + "x", revision=true))
  assert_true(valid_observation_label("profile/v1.a_b-c", revision=true))
  assert_false(valid_observation_label("profile/v1.a_b-c", revision=false))
  for rejected in ["", "one\n", "one two", "〇", "a:b"] {
    assert_false(valid_observation_label(rejected, revision=true))
  }
}

///|
fn observation_test_input() -> ObservationInput {
  let group : ObservationSelection = {
    keys: [],
    requested: None,
    removed: None,
  }
  {
    keys: [],
    scope: None,
    revision: None,
    limits: Some([]),
    operations: Some(group),
    correlationDisabled: false,
    correlations: Some(group),
    measurements: Some(group),
    attributes: Some(group),
    events: Some({ keys: [], level: None, }),
  }
}

///|
test "metadata selects supplied Ledger fields and refuses cost only when retained" {
  let field = "actql.resource.example"
  let base = observation_test_input()
  let attributes : ObservationSelection = {
    keys: ["exclude"],
    requested: None,
    removed: Some([field]),
  }
  let request = { ..base, attributes: Some(attributes), }
  let profile = host_observation_profile([field])
  assert_true(
    (host_observation_profile([]).select)(Some(request))
    is Err("InvalidHostObservationSelection"),
  )
  let admitted = (profile.select)(Some(request)).unwrap()
  assert_eq(admitted.attributeExclusions, [field])
  for name in profile.availableMeasurements {
    assert_true(admitted.measurements.contains(name))
  }
  assert_false(admitted.measurements.contains("cost"))
  let measured : ObservationSelection = {
    keys: ["include", "exclude"],
    requested: Some(["tokens", "cost", "rows"]),
    removed: Some(["cost"]),
  }
  let without_cost = (profile.select)(
    Some({ ..request, measurements: Some(measured), }),
  ).unwrap()
  assert_eq(without_cost.measurements, ["tokens", "rows"])
  assert_true(
    (profile.select)(
      Some({ ..request, measurements: Some({ ..measured, removed: None, }), }),
    )
    is Err("UnsupportedObservationCostSource"),
  )
}

///|
test "observation settings preserve ordered limits and keep malformed groups distinct from defaults" {
  let profile = host_observation_profile([])
  let select = profile.select
  let data = observation_test_input()
  assert_true(select(None) is Err("InvalidHostObservationConfiguration"))
  assert_true(
    select(Some({ ..data, operations: None, }))
    is Err("InvalidHostObservationConfiguration"),
  )
  assert_true(
    select(Some({ ..data, correlations: None, }))
    is Err("InvalidHostObservationSelection"),
  )
  assert_true(
    select(Some({ ..data, events: None, }))
    is Err("InvalidHostObservationSelection"),
  )
  let settings = select(
    Some({
      ..data,
      limits: Some([
        { name: "runBytes", value: 8192.0, },
        { name: "recordBytes", value: 1024.0, },
      ]),
      correlationDisabled: true,
    }),
  ).unwrap()
  assert_eq(settings.limits[0], { name: "recordBytes", value: 1024, })
  assert_eq(settings.limits[5], { name: "runBytes", value: 8192, })
  assert_false(settings.externalTrace)
  assert_false(settings.correlation)
  assert_eq(select(Some(data)).unwrap().limits, profile.limits)
  for invalid in [0.0, 0.5, 4097.0] {
    assert_true(
      select(
        Some({
          ..data,
          limits: Some([{ name: "recordBytes", value: invalid, }]),
        }),
      )
      is Err("InvalidHostObservationLimit"),
    )
  }
}
