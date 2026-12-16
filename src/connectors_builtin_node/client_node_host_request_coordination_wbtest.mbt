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
  let owner = client_own_node_effect_reconciliation()
  let started = Ref(0)
  let registered = Ref(0)
  let reconcile = () => {
    owner.reconcile_recorded(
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

///|
async test "recorded Effect cleanup retries the pending child before releasing its parent" {
  let cleanup = client_own_node_recorded_effect_cleanup()
  let order : Array[String] = []
  let pending = Ref(true)
  cleanup.retain_child({
    release: () => {
      @js_async.Promise::from_async(() => {
        order.push("parent")
        absent_node_query_value()
      })
    },
    pending: () => false,
  })
  cleanup.retain_child({
    release: () => {
      @js_async.Promise::from_async(() => {
        order.push("child")
        absent_node_query_value()
      })
    },
    pending: () => pending.val,
  })
  let close = () => cleanup.close(() => order.push("preparation"))
  let failed = @node_journal.await_value(close, _ => true, false)
  assert_true(failed is Err(true))
  assert_true(cleanup.pending())
  assert_eq(order, ["child"])
  pending.val = false
  close().wait() |> ignore
  assert_false(cleanup.pending())
  assert_eq(order, ["child", "child", "parent", "preparation"])
}

///|
extern "js" fn coordination_effect_reference() -> NodeEffectResumeReference = "() => Object.freeze({})"

///|
async test "recorded Effect table read checks original identity and loads generations once" {
  let source = coordination_effect_reference()
  let artifact = coordination_effect_reference()
  let other = coordination_effect_reference()
  let owner = client_own_node_effect_table_source_read([
    { source, artifact, holding_cid: "holding", },
  ])
  let reads = Ref(0)
  let loads = Ref(0)
  let checks = Ref(0)
  let limit = Ref(7L)
  let ports : NodeEffectTableSourceReadPorts = {
    assert_current: () => checks.val += 1,
    generations: () => {
      loads.val += 1
      [
        {
          holding_cid: "holding",
          generation: {
            directory_name: "directory",
            directory: { device: 1UL, inode: 2UL, },
            file_name: "file",
            file: { device: 1UL, inode: 3UL, size: 7L, },
            digest: "sha256:original",
          },
        },
      ]
    },
    max_bytes: () => limit.val,
    unavailable: () => {
      @node_journal.coded_error("HostEffectResultPublicationUnavailable")
    },
    read: plan => {
      @js_async.Promise::from_async(() => {
        reads.val += 1
        assert_eq(plan.bytes, 7.0)
        assert_eq(plan.max_read_bytes, 14.0)
        assert_eq(plan.window_bytes, 16384)
        assert_eq(plan.digest, "original")
        absent_node_query_value()
      })
    },
  }
  let foreign = @node_journal.await_value(
    () => owner.read(source, other, ports),
    _ => true,
    false,
  )
  assert_true(foreign is Err(true))
  assert_eq(loads.val, 0)
  owner.read(source, artifact, ports).wait() |> ignore
  owner.read(source, artifact, ports).wait() |> ignore
  limit.val = 6L
  let limited = @node_journal.await_value(
    () => owner.read(source, artifact, ports),
    _ => true,
    false,
  )
  assert_true(limited is Err(true))
  assert_eq(loads.val, 1)
  assert_eq(reads.val, 2)
  assert_eq(checks.val, 6)
}
