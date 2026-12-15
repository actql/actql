///|
extern "js" fn publication_activation_fixture_value() -> NodePublicationActivationValue = "() => ({})"

///|
extern "js" fn publication_activation_fixture_ready(
  value : NodePublicationActivationValue,
) -> @js_async.Promise[NodePublicationActivationValue] = "value => Promise.resolve(value)"

///|
extern "js" fn publication_activation_fixture_hold(
  value : NodePublicationActivationValue,
  keep : (() -> Unit) -> Unit,
) -> @js_async.Promise[NodePublicationActivationValue] = "(value, keep) => new Promise(resolve => keep(() => resolve(value)))"

///|
extern "js" fn publication_activation_fixture_refusal(
  reason : @node_journal.HostError,
) -> @js_async.Promise[NodePublicationActivationValue] = "reason => Promise.reject(reason)"

///|
async test "installed publication waits for the shared flight and shuts down the original handle" {
  let owner = client_own_node_publication_activation()
  let calls = []
  let active = publication_activation_fixture_value()
  let release : Ref[(() -> Unit)?] = Ref(None)
  let current = () => calls.push("current")
  let start = () => {
    calls.push("start")
    publication_activation_fixture_hold(active, finish => {
      release.val = Some(finish)
    })
  }
  let first = client_activate_node_publication(owner, current, start)
  let second = client_activate_node_publication(owner, current, () => panic())
  assert_true(physical_equal(first, second))
  let closing = client_stop_node_publication_activation(
    owner,
    () => calls.push("stop"),
    original => {
      if !physical_equal(original, active) {
        panic()
      }
      calls.push("close")
      publication_activation_fixture_ready(active)
    },
  )
  assert_eq(calls, ["current", "start", "current", "stop"])
  guard release.val is Some(finish) else { fail("missing original activation") }
  finish()
  let opened = first.wait()
  assert_true(physical_equal(opened, active))
  closing.wait() |> ignore
  assert_eq(calls, ["current", "start", "current", "stop", "close"])
}

///|
async test "failed publication activation is sticky while shutdown only waits for custody" {
  let owner = client_own_node_publication_activation()
  let cause = @node_journal.coded_error("initial publication failed")
  let first = client_activate_node_publication(owner, () => (), () => {
    publication_activation_fixture_refusal(cause)
  })
  let found = @node_journal.await_value(
    () => first,
    error => error,
    @node_journal.coded_error("unexpected activation result"),
  )
  guard found is Err(observed) else { fail("failed activation was returned") }
  assert_true(physical_equal(observed, cause))
  let next = client_activate_node_publication(owner, () => (), () => panic())
  assert_true(physical_equal(first, next))
  client_stop_node_publication_activation(owner, () => (), _ => panic()).wait()
  |> ignore
}

///|
async test "publication starts the checkpoint clock after retirement and recovery" {
  let calls = []
  let ports : NodePublicationActivationRecovery = {
    start_retirement: () => {
      calls.push("retirement")
      publication_activation_fixture_ready(
        publication_activation_fixture_value(),
      )
    },
    recover_approved: () => calls.push("approved"),
    recover_models: () => calls.push("models"),
    start_clock: () => calls.push("clock"),
  }
  client_start_node_publication_activation_recovery(true, false, ports).wait()
  |> ignore
  client_start_node_publication_activation_recovery(false, true, ports).wait()
  |> ignore
  assert_eq(calls, [])
  client_start_node_publication_activation_recovery(false, false, ports).wait()
  |> ignore
  assert_eq(calls, ["retirement", "approved", "models", "clock"])
}

///|
extern "js" fn file_effect_original_fixture_ref() -> NodeFileEffectValue = "() => ({})"

///|
extern "js" fn file_effect_original_fixture_facts(
  prepared : NodeFileEffectValue,
  allowed : NodeFileEffectValue,
  definition : NodeFileEffectValue,
  identity : NodeFileEffectValue,
) -> NodeFileEffectValue = "(prepared, allowed, definition, identity) => ({prepared, allowed, definition, identity})"

///|
extern "js" fn file_effect_original_fixture_managed(
  facts : NodeFileEffectValue,
  runtime : NodeFileEffectValue,
) -> NodeFileEffectValue =
  #|(facts, runtime) => ({...facts, managedEffect: {
  #|  runtime, prepared: facts.prepared, request: facts.identity, controlConstruction() {},
  #|}})

///|
extern "js" fn file_effect_original_fixture_shape() -> NodeFileEffectValue = "() => ({_0: 101, _1: 17})"

///|
extern "js" fn file_effect_original_fixture_ceiling(
  value : NodeFileEffectValue,
) -> Int32 = "value => value.maxRows"

///|
test "Local File effect borrows only the matching Journal original and managed plan extent" {
  let owner = client_own_node_local_file_effect_runs()
  let calls = []
  let runtime = file_effect_original_fixture_ref()
  let prepared = file_effect_original_fixture_ref()
  let allowed = file_effect_original_fixture_ref()
  let definition = file_effect_original_fixture_ref()
  let identity = file_effect_original_fixture_ref()
  let facts = file_effect_original_fixture_facts(
    prepared, allowed, definition, identity,
  )
  let ports : NodeLocalFileEffectPorts = {
    project_current: () => calls.push("project"),
    publication_current: () => calls.push("publication"),
    request_id: _ => "request",
    definition_wire: _ => "definition",
    authority_scope: _ => "scope",
    bind: (_, _, _) => {
      calls.push("nominal")
      file_effect_original_fixture_ref()
    },
    base_limits: () => {
      calls.push("limits")
      file_effect_original_fixture_ref()
    },
    plan_shape_available: () => true,
    read_shape: _ => file_effect_original_fixture_shape(),
  }
  let supplied = file_effect_original_fixture_managed(facts, runtime)
  let missing = @node_journal.attempt(() => {
    client_bind_node_local_file_effect_run(
      owner, supplied, runtime, "scope", ports,
    )
  })
  assert_true(missing is Err(_))
  assert_eq(calls, ["project", "publication"])
  calls.clear()
  client_keep_node_local_file_effect_journal_run(owner, true, facts, () => {
    calls.push("journal")
  })
  let first = client_bind_node_local_file_effect_run(
    owner, supplied, runtime, "scope", ports,
  )
  assert_eq(calls, [
    "project", "publication", "journal", "nominal", "limits", "project", "publication",
  ])
  let second = client_bind_node_local_file_effect_run(
    owner, supplied, runtime, "scope", ports,
  )
  assert_true(physical_equal(first, second))
  let limits = client_node_local_file_effect_run_limits(
    owner,
    first,
    () => (),
    () => (),
  )
  assert_eq(file_effect_original_fixture_ceiling(limits), 1717)
  client_retire_node_local_file_effect_runs(owner)
  let retired = @node_journal.attempt(() => {
    client_check_node_local_file_effect_run(owner, first, () => (), () => ())
  })
  assert_true(retired is Err(_))
}
