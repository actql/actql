///|
extern "js" fn coordination_request_fixture(
  attempted : Bool,
) -> NodeSubmissionRequest = "attempted => attempted ? {attemptRef: {}} : {}"

///|
extern "js" fn coordination_ports_fixture() -> NodeSubmissionWorkPorts = "() => Object.freeze({})"

///|
extern "js" fn coordination_replay_fixture() -> NodeRunRequestValue = "() => Object.freeze({})"

///|
extern "js" fn coordination_observe_promise(
  work : NodeRunRequestPromise,
) -> @js_async.Promise[Unit] = "work => work"

///|
test "submission request aliases preserve the original and release funding once" {
  let index = client_node_submission_work_index_open()
  let request = coordination_request_fixture(true)
  let derived_request = coordination_request_fixture(false)
  let foreign = coordination_request_fixture(true)
  let closed = Ref(0)
  let decisions = Ref(0)
  let bindings = Ref(0)
  let checks = Ref(0)
  let binding = () => bindings.val += 1
  let close = (decisions, workspace) => {
    decisions()
    workspace()
  }
  let funding = client_node_submission_funding_open(() => closed.val += 1)
  client_node_submission_work_register(
    index,
    request,
    coordination_ports_fixture(),
    funding,
  )
  client_node_submission_work_register(
    index,
    foreign,
    coordination_ports_fixture(),
    client_node_submission_funding_open(() => ()),
  )
  let original = client_node_submission_work_lookup(index, request).unwrap()
  assert_true(
    client_node_submission_work_bind(index, original, derived_request, binding),
  )
  assert_false(
    client_node_submission_work_bind(index, original, foreign, binding),
  )
  assert_eq(bindings.val, 2)
  assert_true(
    physical_equal(
      client_node_submission_work_lookup(index, derived_request).unwrap(),
      original,
    ),
  )
  assert_false(client_node_submission_work_current(original, () => false))
  client_node_submission_work_preparation_current(original, () => {
    checks.val += 1
  })
  assert_true(client_node_submission_work_current(original, () => false))
  assert_eq(checks.val, 1)
  client_node_submission_work_retain_decision(original, () => decisions.val += 1)
  client_node_submission_work_release(original, close)
  client_node_submission_funding_return(funding, close)
  assert_eq(closed.val, 1)
  assert_eq(decisions.val, 1)
}

///|
async test "retained replay shares preparation and reobserves live dispatch" {
  let owner = client_node_run_request_flights_open()
  let selected = Ref(0)
  let started = Ref(0)
  let live = Ref(false)
  let replay = () => {
    client_node_replay_retained_run(
      owner,
      "run",
      () => live.val,
      () => {
        selected.val += 1
        coordination_replay_fixture()
      },
      () => {
        live.val = true
        node_run_request_idle()
      },
      (_, _) => {
        started.val += 1
        node_run_request_idle()
      },
    )
  }
  let original = replay()
  assert_true(physical_equal(replay(), original))
  coordination_observe_promise(original).wait()
  assert_eq(selected.val, 1)
  assert_eq(started.val, 0)
  let idle = replay()
  assert_false(physical_equal(idle, original))
  coordination_observe_promise(idle).wait()
  assert_eq(selected.val, 1)
}

///|
async test "recorded Effect reconciliation registers one operation per live Run" {
  let owner = client_node_run_request_flights_open()
  let started = Ref(0)
  let registered = Ref(0)
  let reconcile = () => {
    client_node_reconcile_recorded_effect(
      owner,
      "run",
      () => {
        started.val += 1
        node_run_request_idle()
      },
      _ => registered.val += 1,
    )
  }
  let original = reconcile()
  assert_true(physical_equal(reconcile(), original))
  assert_eq(started.val, 1)
  assert_eq(registered.val, 1)
  coordination_observe_promise(original).wait()
  let later = reconcile()
  assert_false(physical_equal(later, original))
  coordination_observe_promise(later).wait()
  assert_eq(started.val, 2)
  assert_eq(registered.val, 2)
}
