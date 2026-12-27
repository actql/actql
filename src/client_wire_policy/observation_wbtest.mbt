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

///|
test "observation admits private suppliers before resolving Run identity" {
  let profile = host_observation_profile([])
  let settings = (profile.select)(Some(observation_test_input())).unwrap()
  let admit = profile.admitRecord
  let logical = "logical_boundary_observed"
  let key = "actql.logical_step.key"
  assert_eq(admit(settings, "compute", logical, None, false), "limited")
  assert_eq(admit(settings, "compute", logical, Some([key]), false), "emit")
  assert_eq(
    admit(
      { ..settings, attributeExclusions: [key], },
      "compute",
      logical,
      Some([key]),
      false,
    ),
    "requiredAttributeExcluded",
  )
  assert_eq(
    admit(settings, "run", "selected_rows_observed", None, false),
    "rowsUnavailable",
  )
  assert_eq(admit(settings, "run", "not-an-event", None, true), "limited")
  assert_eq(
    admit({ ..settings, operations: [], }, "run", "not-an-event", None, false),
    "skip",
  )
}

///|
test "observation projects only the original typed facts and the admitted HTTP metadata" {
  let profile = host_observation_profile([])
  let settings = (profile.select)(Some(observation_test_input())).unwrap()
  let facts : ObservationFacts = {
    operation: "run",
    event: "segment_ended",
    diagnostic: None,
    outcome: Some("private"),
    checkVerdict: None,
    task: Some(-1.0),
    attempt: Some(0.5),
    slot: None,
    revision: None,
    cleanupPending: None,
    physicalStop: None,
    primaryDiagnostic: None,
    definition: Some("sha256:" + "F".repeat(64)),
    runId: Some("private"),
    attemptCid: Some("sha256:" + "b".repeat(63)),
    ingress: true,
    httpMethod: Some("private"),
    statusCode: Some(503.0),
    borrowed: [],
  }
  let fields = (profile.project)(settings, facts)
  assert_true(
    fields
    is [
      Text("actql.operation", "run"),
      Text("actql.event", "segment_ended"),
      Text("actql.observation.version", "actql-observation/0.1"),
      Text("http.request.method", "_OTHER"),
      Text("http.route", "/actql/client/0.1/{operation}"),
      Numeric("http.response.status_code", 503.0),
      Text("error.type", "503"),
    ],
  )
  let suppressed = (profile.project)(
    {
      ..settings,
      attributeExclusions: ["http.request.method", "http.route", "error.type"],
    },
    { ..facts, statusCode: Some(600.0), },
  )
  assert_eq(suppressed.length(), 3)
  let diagnostic_settings = {
    ..settings,
    eventLevel: "diagnostic",
    operations: ["run", "infer"],
    correlations: ["task"],
  }
  for
    (phase, kind) in [
      (
        "original_model_acquired_effect_evidence", "invocation.foreign_captured_input",
      ),
      (
        "original_effect_source_unit_result_export", "export.completed.unavailable",
      ),
      ("original_effect_source_unit_artifact", "run.foreign_original"),
      ("original_infer_component", "call_scope.foreign_input"),
    ] {
    let routes = (profile.diagnostic)(
      diagnostic_settings,
      "dispatch_failed",
      Some(phase),
    )
    assert_true(
      routes
      is [
        { operation: "infer", primaryOnly: true, .. },
        { operation: "run", primaryOnly: false, .. },
      ],
    )
    let primary : ObservationFailure = {
      code: "MoonBitHostFailure",
      phase,
      kind,
      task: Some(4.0),
      unit: Some(2.0),
      step: Some(5.0),
    }
    let dispatch = {
      ..facts,
      event: "dispatch_failed",
      diagnostic: Some(routes[1]),
      primaryDiagnostic: Some(primary),
      ingress: false,
    }
    assert_true(
      (profile.project)(diagnostic_settings, dispatch)
      is [
        Text("actql.operation", "run"),
        Text("actql.event", "dispatch_failed"),
        Text("actql.observation.version", "actql-observation/0.1"),
        Text("error.type", "MoonBitHostFailure"),
        Text("actql.failure.phase", actual_phase),
        Text("actql.failure.kind", actual_kind),
        Numeric("actql.task.ordinal", 4.0),
        Numeric("actql.unit.ordinal", 2.0),
        Numeric("actql.step.ordinal", 5.0),
      ] &&
      actual_phase == phase &&
      actual_kind == kind,
    )
    let no_occurrence = {
      ..primary,
      task: Some(-1.0),
      unit: Some(2.5),
      step: None,
    }
    assert_eq(
      (profile.project)(diagnostic_settings, {
        ..dispatch,
        primaryDiagnostic: Some(no_occurrence),
      }).length(),
      6,
    )
  }
  assert_true(
    (profile.diagnostic)(
      diagnostic_settings,
      "dispatch_failed",
      Some("unselected"),
    )
    is [{ operation: "run", primaryOnly: false, .. }],
  )
}
