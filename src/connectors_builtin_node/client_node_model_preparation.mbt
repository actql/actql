///|
#external
type NodeModelPreparationValue

///|
extern "js" fn model_preparation_undefined() -> NodeModelPreparationValue = "() => undefined"

///|
extern "js" fn NodeModelPreparationValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeModelPreparationValue::field(
  self : Self,
  key : String,
) -> Self = "(value, key) => value[key]"

///|
extern "js" fn NodeModelPreparationValue::set(
  self : Self,
  key : String,
  value : Self,
) -> Unit = "(target, key, value) => { target[key] = value; }"

///|
extern "js" fn NodeModelPreparationValue::has(
  self : Self,
  key : String,
) -> Bool = "(value, key) => Object.hasOwn(value, key)"

///|
extern "js" fn NodeModelPreparationValue::true_value(self : Self) -> Bool = "value => value === true"

///|
extern "js" fn NodeModelPreparationValue::same(
  self : Self,
  other : Self,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn NodeModelPreparationValue::is_array(self : Self) -> Bool = "Array.isArray"

///|
extern "js" fn NodeModelPreparationValue::frozen(self : Self) -> Bool = "Object.isFrozen"

///|
extern "js" fn NodeModelPreparationValue::items(
  self : Self,
) -> FixedArray[Self] = "value => value"

///|
extern "js" fn NodeModelPreparationValue::number(self : Self) -> Double = "value => value"

///|
extern "js" fn model_preparation_boolean(
  value : Bool,
) -> NodeModelPreparationValue = "value => value"

///|
extern "js" fn model_preparation_array(
  values : FixedArray[NodeModelPreparationValue],
) -> NodeModelPreparationValue = "values => Object.freeze(values)"

///|
extern "js" fn NodeModelPreparationValue::keys(
  self : Self,
) -> FixedArray[String] = "Object.keys"

///|
extern "js" fn model_preparation_throw(
  error : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "error => { throw error; }"

///|
extern "js" fn model_preparation_error(
  code : String,
) -> NodeModelPreparationValue = "code => { throw Object.assign(new Error(code), {code}); }"

///|
extern "js" fn model_preparation_plain_error(
  code : String,
) -> NodeModelPreparationValue = "code => { throw new Error(code); }"

///|
extern "js" fn model_preparation_type_error(
  code : String,
) -> NodeModelPreparationValue = "code => { throw new TypeError(code); }"

///|
extern "js" fn model_preparation_attempt(
  run : () -> NodeModelPreparationValue,
  on_error : (NodeModelPreparationValue) -> Unit,
  finish : () -> Unit,
) -> NodeModelPreparationValue =
  #|(run, onError, finish) => {
  #|  try { return run(); } catch (error) { onError(error); throw error; } finally { finish(); }
  #|}

///|
extern "js" fn model_preparation_entry(
  prepared : NodeModelPreparationValue,
  requested : NodeModelPreparationValue,
  request_id : NodeModelPreparationValue,
  restored : NodeModelPreparationValue,
  plan : NodeModelPreparationValue,
  recovery : Bool,
) -> NodeModelPreparationValue =
  #|(prepared, requested, requestId, restored, plan, recovery) =>
  #|  ({prepared, requested, requestId, restored, plan, recovery, selecting: true, aliasesReleased: false})

///|
fn model_preparation_clear(record : NodeModelPreparationValue) -> Unit {
  for key in record.keys() {
    record.set(key, model_preparation_undefined())
  }
  record.set("closed", model_preparation_boolean(true))
}

///|
fn model_preparation_scope_pending(model : NodeModelPreparationValue) -> Bool {
  !model.field("read").missing() ||
  (
    !model.field("scope").missing() &&
    !model.field("scopeFinished").true_value()
  )
}

///|
fn model_preparation_release(
  owner : NodeModelPreparationValue,
  lookup : () -> NodeModelPreparationValue,
  model : NodeModelPreparationValue,
  actual : NodeModelPreparationValue,
) -> Unit {
  if !actual.same(model) {
    ignore(model_preparation_error("ForeignInstalledModelPreparation"))
  }
  if owner.field("aliasesReleased").true_value() {
    return
  }
  let components = model.field("components")
  let recovery = owner.field("recovery").true_value()
  if !lookup().same(owner) ||
    !owner.field("model").same(model) ||
    model_preparation_scope_pending(model) ||
    (
      !components.missing() &&
      (
        components.items().iter().any(model_preparation_scope_pending) ||
        (
          !recovery &&
          !model.field("scopes").missing() &&
          !model.field("scopeFinished").true_value()
        )
      )
    ) {
    ignore(model_preparation_error("InstalledModelCleanupPending"))
  }
  if !components.missing() {
    for component in components.items() {
      model_preparation_clear(component)
    }
  }
  model_preparation_clear(model)
  let fields = if recovery {
    ["prepared", "requested", "restored", "plan", "view"]
  } else {
    ["prepared", "requestId", "requested", "plan", "managed", "failure"]
  }
  for field in fields {
    owner.set(field, model_preparation_undefined())
  }
  owner.set("aliasesReleased", model_preparation_boolean(true))
}

///|
fn model_preparation_plan_ready(
  model : NodeModelPreparationValue,
  plan : NodeModelPreparationValue,
) -> Unit {
  model.set("compiled", plan.field("compiled"))
  model.set("runDefinition", plan.field("runDefinition"))
  model.set("queryTimePreparation", plan.field("queryTimePreparation"))
  let components = model.field("components")
  if !components.missing() {
    for component in components.items() {
      component.set("compiled", model.field("compiled"))
      component.set("runDefinition", model.field("runDefinition"))
    }
  }
}

///|
#export_name("clientNodePrepareLiveModel")
pub fn node_model_prepare_live(
  prepared : NodeModelPreparationValue,
  request_id : NodeModelPreparationValue,
  requested : NodeModelPreparationValue,
  selection : NodeModelPreparationValue,
  registered_selection : NodeModelPreparationValue,
  acquisitions : Int32,
  has_runtime : Bool,
  lookup : () -> NodeModelPreparationValue,
  retain : (NodeModelPreparationValue) -> Unit,
  create : (
    Bool,
    (NodeModelPreparationValue, NodeModelPreparationValue) -> Unit,
  ) -> NodeModelPreparationValue,
  compile : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  prepare_model : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  prepare_content : (NodeModelPreparationValue, NodeModelPreparationValue) -> Unit,
) -> NodeModelPreparationValue {
  let components = selection.field("components")
  let group = !components.missing()
  let graph = selection.field("graph")
  let read_installation = selection.field("originalReadInstallation")
  if !has_runtime ||
    !registered_selection.same(selection) ||
    selection.field("localMock").true_value() ||
    (
      !group &&
      read_installation.missing() &&
      (acquisitions > 1 || !selection.field("serializationGraph").missing())
    ) ||
    (!group && selection.field("occurrence").missing()) ||
    (
      group &&
      (
        !components.is_array() ||
        !components.frozen() ||
        components.items().length() < 2 ||
        !graph.is_array() ||
        graph.items().length() != components.items().length()
      )
    ) ||
    acquisitions > (if group { 2 } else { 1 }) {
    return model_preparation_error("HostResultPublicationPurposeUnavailable")
  }
  if group {
    for index, component in components.items() {
      if component.field("occurrence").missing() ||
        !component.field("graph").same(graph.items()[index]) {
        return model_preparation_error(
          "HostResultPublicationPurposeUnavailable",
        )
      }
    }
  }
  let previous = lookup()
  if !previous.missing() {
    if previous.has("failure") {
      return model_preparation_throw(previous.field("failure"))
    }
    if previous.field("selecting").true_value() {
      return model_preparation_error("InstalledModelPlanSelectionPending")
    }
    let existing = previous.field("model")
    let managed = previous.field("managed")
    if !previous.field("requestId").same(request_id) ||
      !previous.field("requested").same(requested) ||
      existing.missing() ||
      !existing.field("graph").same(graph) ||
      !existing.field("originalReadInstallation").same(read_installation) ||
      existing.field("closed").true_value() ||
      managed.missing() ||
      !prepare_model(existing).same(managed) {
      return model_preparation_error("ForeignInstalledModelPreparation")
    }
    return existing
  }
  let state = model_preparation_entry(
    prepared,
    requested,
    request_id,
    model_preparation_undefined(),
    model_preparation_undefined(),
    false,
  )
  let model = create(group, (original, actual) => {
    model_preparation_release(state, lookup, original, actual)
  })
  state.set("model", model)
  retain(state)
  model_preparation_attempt(
    () => {
      let plan = compile(state)
      state.set("plan", plan)
      model_preparation_plan_ready(model, plan)
      let managed = if model.field("serializationGraph").missing() {
        prepare_model(model)
      } else {
        prepare_content(model, plan)
        let content = model.field("contentPreparation")
        if content.missing() {
          model_preparation_undefined()
        } else {
          content.field("managed")
        }
      }
      state.set("managed", managed)
      if managed.missing() {
        return model_preparation_error("NodeManagedRunAdmissionUnavailable")
      }
      model.set("managed", managed)
      let children = model.field("components")
      if !children.missing() {
        for child in children.items() {
          child.set("managed", managed)
        }
      }
      model
    },
    error => state.set("failure", error),
    () => state.set("selecting", model_preparation_boolean(false)),
  )
}

///|
extern "js" fn model_recovery_census(
  reservations : Double,
  holdings : Double,
  delegations : Double,
) -> NodeModelPreparationValue = "(maxReservations, maxHoldings, maxDelegations) => Object.freeze({maxReservations, maxHoldings, maxDelegations})"

///|
fn model_recovery_count(previous : Double, component : Double) -> Double {
  let total = previous + component
  if !total.is_finite() ||
    total.floor() != total ||
    total < -9007199254740991.0 ||
    total > 2147483647.0 {
    ignore(model_preparation_error("InstalledModelRecoveryCapacityUnavailable"))
  }
  total
}

///|
#export_name("clientNodePrepareRecoveredModel")
pub fn node_model_prepare_recovery(
  prepared : NodeModelPreparationValue,
  plan : NodeModelPreparationValue,
  selection : NodeModelPreparationValue,
  registered_selection : NodeModelPreparationValue,
  restored : NodeModelPreparationValue,
  requested : NodeModelPreparationValue,
  has_runtime : Bool,
  check_original : () -> Unit,
  lookup : () -> NodeModelPreparationValue,
  retain : (NodeModelPreparationValue) -> Unit,
  create : (
    Bool,
    (NodeModelPreparationValue, NodeModelPreparationValue) -> Unit,
  ) -> NodeModelPreparationValue,
  acquisitions : () -> Int32,
  retain_bounds : (Int32, NodeModelPreparationValue) -> Unit,
  prepare_view : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  assert_current : (NodeModelPreparationValue) -> Unit,
) -> NodeModelPreparationValue {
  let graph = selection.field("graph")
  if restored.missing() ||
    !selection.field("restoredRun").same(restored) ||
    !graph.same(restored.field("graph")) ||
    !plan.field("inferGraph").same(restored.field("graph")) ||
    !plan.field("compiled").same(restored.field("compiled")) ||
    !plan.field("runDefinition").same(restored.field("runDefinition")) ||
    !registered_selection.same(selection) ||
    requested.missing() ||
    !has_runtime {
    return model_preparation_error("ForeignInstalledModelRecovery")
  }
  check_original()
  let previous = lookup()
  if !previous.missing() {
    if previous.has("failure") {
      return model_preparation_throw(previous.field("failure"))
    }
    let existing = previous.field("model")
    let view = previous.field("view")
    if !previous.field("recovery").true_value() ||
      previous.field("selecting").true_value() ||
      !previous.field("plan").same(plan) ||
      !previous.field("restored").same(restored) ||
      !previous.field("requested").same(requested) ||
      existing.missing() ||
      !existing.field("selection").same(selection) ||
      existing.field("closed").true_value() ||
      view.missing() {
      return model_preparation_error("ForeignInstalledModelRecovery")
    }
    assert_current(view)
    return view
  }
  let state = model_preparation_entry(
    prepared,
    requested,
    model_preparation_undefined(),
    restored,
    plan,
    true,
  )
  let model = create(!selection.field("components").missing(), (
    original,
    actual,
  ) => model_preparation_release(state, lookup, original, actual))
  state.set("model", model)
  retain(state)
  model_preparation_attempt(
    () => {
      let children = model.field("components")
      let count = acquisitions()
      if children.missing() {
        retain_bounds(count, model)
      } else {
        let mut reservations = 0.0
        let mut holdings = 0.0
        let mut delegations = 0.0
        for child in children.items() {
          retain_bounds(count, child)
          let budget = child.field("budget")
          reservations = model_recovery_count(
            reservations,
            budget.field("maxReservations").number(),
          )
          holdings = model_recovery_count(
            holdings,
            budget.field("maxHoldings").number(),
          )
          delegations = model_recovery_count(
            delegations,
            budget.field("maxDelegations").number(),
          )
        }
        model.set(
          "budget",
          model_recovery_census(reservations, holdings, delegations),
        )
      }
      let view = prepare_view(model)
      state.set("view", view)
      view
    },
    error => state.set("failure", error),
    () => state.set("selecting", model_preparation_boolean(false)),
  )
}

///|
extern "js" fn model_preparation_single_graph(
  graph : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "graph => [graph]"

///|
extern "js" fn model_preparation_compiled(
  admitted : NodeModelPreparationValue,
  graph : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  serialization : NodeModelPreparationValue,
) -> NodeModelPreparationValue =
  #|(admitted, inferGraph, originalInferRun, serializationGraph) => Object.freeze({
  #|  ...admitted, inferGraph, ...(originalInferRun === undefined ? {} : {originalInferRun}),
  #|  ...(serializationGraph === undefined ? {} : {serializationGraph})
  #|})

///|
#export_name("clientNodeCompileModelOriginal")
pub fn node_model_compile(
  selection : NodeModelPreparationValue,
  retain : Bool,
  admit : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  capture : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  let graph = selection.field("graph")
  let compilation_graph = if selection.field("occurrence").missing() ||
    graph.is_array() {
    graph
  } else {
    model_preparation_single_graph(graph)
  }
  let admitted = admit(compilation_graph)
  let original = if retain {
    capture(admitted)
  } else {
    model_preparation_undefined()
  }
  model_preparation_compiled(
    admitted,
    graph,
    original,
    selection.field("serializationGraph"),
  )
}

///|
extern "js" fn model_preparation_group(
  components : NodeModelPreparationValue,
  capacity : NodeModelPreparationValue,
  coordinates : NodeModelPreparationValue,
  restored : NodeModelPreparationValue,
  graph : NodeModelPreparationValue,
  failure : NodeModelPreparationValue,
) -> NodeModelPreparationValue =
  #|(components, quantityCapacity, sourceCoordinates, restoredRun, graph, egressFailure) =>
  #|  Object.freeze({components, quantityCapacity, sourceCoordinates,
  #|    ...(restoredRun === undefined ? {} : {restoredRun}), graph, egressFailure})

///|
#export_name("clientNodeSelectModelGroup")
pub fn node_model_select_group(
  existing : NodeModelPreparationValue,
  occurrences : FixedArray[NodeModelPreparationValue],
  coordinates : NodeModelPreparationValue,
  select : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  original : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if !existing.missing() {
    return model_preparation_undefined()
  }
  let members = occurrences.map(select)
  let mut capacity = members[0].field("quantityCapacity")
  for component in members {
    if !component.field("quantityCapacity").same(capacity) {
      capacity = model_preparation_undefined()
      break
    }
  }
  let restored = original()
  let graph = if restored.missing() {
    model_preparation_array(members.map(component => component.field("graph")))
  } else {
    restored.field("graph")
  }
  if !graph.is_array() || graph.items().length() != members.length() {
    return model_preparation_type_error("ForeignInstalledInferOriginalGraph")
  }
  let mut failure = model_preparation_undefined()
  for index, component in members {
    if !component.field("graph").same(graph.items()[index]) ||
      !component.field("restoredRun").same(restored) {
      return model_preparation_type_error("ForeignInstalledInferOriginalGraph")
    }
    if failure.missing() {
      failure = component.field("egressFailure")
    }
  }
  model_preparation_group(
    model_preparation_array(members),
    capacity,
    coordinates,
    restored,
    graph,
    failure,
  )
}

///|
#export_name("clientNodeReuseModelSelection")
pub fn node_model_reuses_selection(
  existing : NodeModelPreparationValue,
  occurrence : NodeModelPreparationValue,
  retain : Bool,
  coordinates : NodeModelPreparationValue,
) -> Bool {
  if !retain || occurrence.missing() || existing.missing() {
    return false
  }
  if !coordinates.missing() &&
    !existing.field("sourceCoordinates").same(coordinates) {
    ignore(model_preparation_error("ForeignInstalledModelSourceCoordinates"))
  }
  true
}

///|
extern "js" fn model_preparation_mock_entry(
  request_id : NodeModelPreparationValue,
  requested : NodeModelPreparationValue,
  plan : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(requestId, requested, plan) => ({requestId, requested, plan})"

///|
#export_name("clientNodePrepareMockModel")
pub fn node_model_prepare_mock(
  previous : NodeModelPreparationValue,
  request_id : NodeModelPreparationValue,
  requested : NodeModelPreparationValue,
  acquisitions : Int32,
  has_runtime : Bool,
  compile : () -> NodeModelPreparationValue,
  retain : (NodeModelPreparationValue) -> Unit,
  prepare : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if (acquisitions != 0 && acquisitions != 1 && acquisitions != 2) ||
    !has_runtime {
    return model_preparation_error(
      "InstalledMockModelOperationalAdmissionUnavailable",
    )
  }
  let state = if previous.missing() {
    let entry = model_preparation_mock_entry(request_id, requested, compile())
    retain(entry)
    entry
  } else {
    previous
  }
  let plan = state.field("plan")
  if !state.field("requestId").same(request_id) ||
    !state.field("requested").same(requested) ||
    plan.missing() {
    return model_preparation_error("ForeignInstalledModelPreparation")
  }
  prepare(plan)
}

///|
#export_name("clientNodeSelectSingleModelQuerySource")
pub fn node_model_select_single_query_source(
  acquisitions : Int32,
  model : NodeModelPreparationValue,
  read : () -> NodeModelPreparationValue,
  kind : (NodeModelPreparationValue) -> String,
) -> NodeModelPreparationValue {
  guard acquisitions == 1 else { return model_preparation_undefined() }
  let source = read()
  match kind(source) {
    "query" => source
    "whole-input" => {
      let selection = model.field("selection")
      guard selection.object_present() &&
        selection.field("localMock").true_value() &&
        model.field("serializationGraph").missing() else {
        return model_preparation_error(
          "InstalledModelSourcePreparationUnavailable",
        )
      }
      model_preparation_undefined()
    }
    _ => model_preparation_error("InstalledModelSourcePreparationUnavailable")
  }
}

///|
#export_name("clientNodeMatchesMockModelCapture")
pub fn node_model_matches_mock_capture(
  acquisitions : Int32,
  acquired : NodeModelPreparationValue,
  managed_run : NodeModelPreparationValue,
) -> Bool {
  guard acquired.object_present() else { return false }
  match acquisitions {
    1 =>
      !managed_run.missing() &&
      acquired.field("managedRun").same(managed_run) &&
      acquired.field("captured").object_present() &&
      !acquired.field("ledger").missing() &&
      acquired.field("sources").missing()
    2 => {
      let sources = acquired.field("sources")
      sources.is_array() && sources.items().length() == 2
    }
    _ => false
  }
}

///|
#export_name("clientNodeReadOriginalMockModel")
pub fn node_model_prepare_original_mock(
  early : NodeModelPreparationValue,
  plan : NodeModelPreparationValue,
  has_runtime : Bool,
  prepare : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if early.missing() || !early.field("plan").same(plan) || !has_runtime {
    return model_preparation_error(
      "InstalledMockModelOperationalAdmissionUnavailable",
    )
  }
  prepare()
}

///|
extern "js" fn model_preparation_async(
  start : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] = "async start => start()"

///|
extern "js" fn model_preparation_after(
  pending : @js_async.Promise[Unit],
  next : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] = "(pending, next) => Promise.resolve(pending).then(next)"

///|
extern "js" fn model_preparation_done() -> @js_async.Promise[Unit] = "() => Promise.resolve()"

///|
#export_name("clientNodePrepareMockModelInputs")
pub fn node_model_prepare_mock_inputs(
  selection : NodeModelPreparationValue,
  prepare : (NodeModelPreparationValue) -> @js_async.Promise[Unit],
  current : (NodeModelPreparationValue) -> Unit,
) -> @js_async.Promise[Unit] {
  model_preparation_async(() => {
    if selection.missing() {
      return model_preparation_done()
    }
    let components = selection.field("components")
    let members = if components.missing() {
      FixedArray::make(1, selection)
    } else {
      components.items()
    }
    fn next(start : Int32) -> @js_async.Promise[Unit] {
      for index in start..<members.length() {
        let component = members[index]
        if component.field("localMock").true_value() {
          return model_preparation_after(
            prepare(component.field("originalMockInstallation")),
            () => {
              current(component)
              next(index + 1)
            },
          )
        }
      }
      model_preparation_done()
    }
    next(0)
  })
}

///|
#export_name("clientNodePrepareRetainedModelSource")
pub fn node_model_prepare_retained_source(
  request : NodeModelPreparationValue,
  source_kind : () -> String,
  read_original : () -> NodeModelPreparationValue,
  prepare : (NodeModelPreparationValue, NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if request.missing() || source_kind() != "query" {
    return model_preparation_error("InstalledSourcePreparationMismatch")
  }
  let original = read_original()
  if original.missing() {
    return model_preparation_error(
      "InstalledSourceRecoveryPreparationUnavailable",
    )
  }
  prepare(request, original)
}

///|
extern "js" fn NodeModelPreparationValue::object_present(self : Self) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn NodeModelPreparationValue::is_null(self : Self) -> Bool = "value => value === null"

///|
extern "js" fn NodeModelPreparationValue::thenable(self : Self) -> Bool = "value => typeof value?.then === 'function'"

///|
extern "js" fn model_preparation_drain_thenable(
  value : NodeModelPreparationValue,
) -> Unit = "value => { void Promise.resolve(value).catch(() => {}); }"

///|
extern "js" fn NodeModelPreparationValue::same_string(
  self : Self,
  value : String,
) -> Bool = "(actual, expected) => actual === expected"

///|
extern "js" fn model_preparation_decode(
  wire : String,
) -> NodeModelPreparationValue = "wire => JSON.parse(wire)"

///|
extern "js" fn model_preparation_original_selection(
  original : NodeModelPreparationValue,
  occurrence : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(original, occurrence) => ({original, occurrence})"

///|
#export_name("clientNodeSelectOriginalModelCompilation")
pub fn node_model_select_original_compilation(
  compilation : NodeModelPreparationValue,
  occurrence : NodeModelPreparationValue,
  read_all : () -> NodeModelPreparationValue,
  read_one : () -> NodeModelPreparationValue,
  all_available : Bool,
  fields : (NodeModelPreparationValue, Int32) -> NodeModelPreparationValue,
  coordinates : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if compilation.missing() {
    return model_preparation_original_selection(
      model_preparation_undefined(),
      occurrence,
    )
  }
  let mut original = model_preparation_undefined()
  if all_available {
    let originals = read_all()
    let expected = coordinates(occurrence)
    if originals.is_array() {
      for candidate in originals.items() {
        let actual = coordinates(fields(candidate, 1))
        if fields(actual, 0).same(fields(expected, 0)) &&
          fields(actual, 1).same(fields(expected, 1)) &&
          fields(actual, 2).same(fields(expected, 2)) {
          original = candidate
          break
        }
      }
    }
  } else {
    original = read_one()
  }
  if original.thenable() {
    model_preparation_drain_thenable(original)
    return model_preparation_plain_error(
      "InstalledInferOriginalCompilationUnavailable",
    )
  }
  if !original.object_present() {
    return model_preparation_plain_error(
      "InstalledInferOriginalCompilationUnavailable",
    )
  }
  let graph = fields(original, 0)
  let selected = fields(original, 1)
  let execution = fields(original, 2)
  if graph.missing() ||
    graph.is_null() ||
    selected.missing() ||
    selected.is_null() ||
    execution.missing() ||
    execution.is_null() {
    return model_preparation_plain_error(
      "InstalledInferOriginalCompilationUnavailable",
    )
  }
  model_preparation_original_selection(original, selected)
}

///|
#export_name("clientNodeSelectModelExecution")
pub fn node_model_select_execution(
  restored : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  read_original : () -> NodeModelPreparationValue,
  read_installed : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if !restored.missing() {
    restored.field("execution")
  } else if original.missing() {
    read_installed()
  } else {
    read_original()
  }
}

///|
extern "js" fn model_preparation_route(
  effect_graph : NodeModelPreparationValue,
  serialization : NodeModelPreparationValue,
  segments : NodeModelPreparationValue,
  suffix : NodeModelPreparationValue,
  deferred_restored : Bool,
) -> NodeModelPreparationValue =
  #|(effectGraph, serializationGraph, segments, computeSuffix, deferredRestoredSegments) =>
  #|  ({effectGraph, serializationGraph, segments, computeSuffix, deferredRestoredSegments})

///|
#export_name("clientNodeSelectModelComputeRoute")
pub fn node_model_select_compute_route(
  occurrence : NodeModelPreparationValue,
  restored : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  effectful : Bool,
  managed : Bool,
  retain : Bool,
  read_installation : NodeModelPreparationValue,
  read_recipe : NodeModelPreparationValue,
  has_serialization : () -> Bool,
  select_effect_graph : () -> NodeModelPreparationValue,
  graph_serialization : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  original_graph : () -> NodeModelPreparationValue,
  select_serialization : () -> NodeModelPreparationValue,
  acquisitions : () -> Int32,
  tasks : () -> Int32,
  select_segments : () -> NodeModelPreparationValue,
  composed_suffix : () -> NodeModelPreparationValue,
  single_suffix : () -> NodeModelPreparationValue,
  segment_suffix : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  let effect_graph = if !managed && effectful && has_serialization() {
    select_effect_graph()
  } else {
    model_preparation_undefined()
  }
  let serialization = if !restored.missing() {
    graph_serialization(restored.field("graph"))
  } else if !original.missing() {
    graph_serialization(original_graph())
  } else if !effect_graph.missing() {
    graph_serialization(effect_graph)
  } else if has_serialization() {
    select_serialization()
  } else {
    model_preparation_undefined()
  }
  let count = acquisitions()
  let deferred_input = restored.missing() &&
    managed &&
    !occurrence.missing() &&
    serialization.missing() &&
    !effectful &&
    (
      !retain ||
      count == 1 ||
      (count == 0 && read_installation.missing() && read_recipe.missing())
    )
  let deferred_restored = !restored.missing() &&
    !effectful &&
    serialization.missing() &&
    tasks() == 1
  let segments = if deferred_input ||
    !restored.missing() ||
    occurrence.missing() ||
    !serialization.missing() {
    model_preparation_undefined()
  } else {
    select_segments()
  }
  let suffix = if deferred_input ||
    deferred_restored ||
    !effect_graph.missing() ||
    (effectful && !serialization.missing()) {
    model_preparation_undefined()
  } else if !serialization.missing() {
    composed_suffix()
  } else if occurrence.missing() {
    single_suffix()
  } else if !restored.missing() {
    composed_suffix()
  } else {
    segment_suffix(segments)
  }
  model_preparation_route(
    effect_graph, serialization, segments, suffix, deferred_restored,
  )
}

///|
#export_name("clientNodeSelectModelPreparationGraph")
pub fn node_model_select_plan_graph(
  restored : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  effect_graph : NodeModelPreparationValue,
  occurrence : NodeModelPreparationValue,
  serialization : NodeModelPreparationValue,
  managed : Bool,
  original_graph : () -> NodeModelPreparationValue,
  managed_graph : () -> NodeModelPreparationValue,
  serialized_graph : () -> NodeModelPreparationValue,
  single_graph : () -> NodeModelPreparationValue,
  composed_graph : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if !restored.missing() {
    restored.field("graph")
  } else if !original.missing() {
    original_graph()
  } else if !effect_graph.missing() {
    effect_graph
  } else if managed && !occurrence.missing() {
    managed_graph()
  } else if !serialization.missing() {
    serialized_graph()
  } else if occurrence.missing() {
    single_graph()
  } else {
    composed_graph()
  }
}

///|
extern "js" fn model_preparation_egress(
  admission : NodeModelPreparationValue,
  failure : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(egressAdmission, egressFailure) => ({egressAdmission, egressFailure})"

///|
extern "js" fn model_preparation_observe(
  observe : () -> NodeModelPreparationValue,
  refused : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(observe, refused) => { try { return observe(); } catch (error) { return refused(error); } }"

///|
#export_name("clientNodeObservePreparedModelEgress")
pub fn node_model_observe_egress(
  occurrence : NodeModelPreparationValue,
  durable : Bool,
  restored_policies : NodeModelPreparationValue,
  single : () -> NodeModelPreparationValue,
  composed : () -> NodeModelPreparationValue,
  restored : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  model_preparation_observe(
    () => {
      model_preparation_egress(
        if !restored_policies.missing() {
          restored(restored_policies)
        } else if occurrence.missing() {
          single()
        } else {
          composed()
        },
        model_preparation_undefined(),
      )
    },
    error => {
      if durable {
        model_preparation_egress(model_preparation_undefined(), error)
      } else {
        model_preparation_throw(error)
      }
    },
  )
}

///|
extern "js" fn model_preparation_authority_error(
  cause : NodeModelPreparationValue,
) -> Unit = "cause => { const code = 'InstalledInferAuthorityUnavailable'; throw Object.assign(new Error(code), {code, cause}); }"

///|
#export_name("clientNodeCheckPreparedModelAuthority")
pub fn node_model_check_authority(
  durable : Bool,
  evaluate : () -> String,
) -> Unit {
  if !durable {
    let outcome = model_preparation_decode(evaluate())
    if !outcome.field("outcome").same_string("allow") {
      model_preparation_authority_error(outcome)
    }
  }
}

///|
#export_name("clientNodeSelectModelTaskReference")
pub fn node_model_select_task_reference(
  occurrence : NodeModelPreparationValue,
  single : () -> NodeModelPreparationValue,
  composed : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if occurrence.missing() {
    single()
  } else {
    composed()
  }
}

///|
#export_name("clientNodePrepareMockModelDependency")
pub fn node_model_prepare_mock_dependency(
  mock : Bool,
  find : () -> NodeModelPreparationValue,
  available : () -> Bool,
) -> NodeModelPreparationValue {
  if !mock {
    return model_preparation_undefined()
  }
  let original = find()
  if original.missing() || !available() {
    return model_preparation_error("InstalledMockModelOriginalUnavailable")
  }
  original.field("installation")
}

///|
extern "js" fn model_preparation_admission(
  admitted : NodeModelPreparationValue,
  physical : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(admittedProvider, physicalBase) => ({admittedProvider, physicalBase})"

///|
#export_name("clientNodeSelectModelProviderAdmission")
pub fn node_model_select_provider_admission(
  mock : Bool,
  physical_original : () -> NodeModelPreparationValue,
  admit_physical : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  admit_mock : () -> NodeModelPreparationValue,
  observe_mock : () -> Unit,
) -> NodeModelPreparationValue {
  if mock {
    let admitted = admit_mock()
    observe_mock()
    return model_preparation_admission(admitted, model_preparation_undefined())
  }
  let original = physical_original()
  if original.missing() {
    return model_preparation_error("InstalledInferModelProviderUnavailable")
  }
  model_preparation_admission(admit_physical(original), original)
}

///|
#export_name("clientNodeUnavailableRestoredModelProvider")
pub fn node_model_unavailable_restored_provider(
  restored : NodeModelPreparationValue,
  cause : NodeModelPreparationValue,
  typed_cause : NodeModelPreparationValue,
) -> Bool {
  !restored.missing() &&
  (
    cause.same_string("InstalledInferModelProviderUnavailable") ||
    typed_cause.same_string("unsupported_prompt")
  )
}

///|
extern "js" fn model_preparation_mock_route(
  serialization : NodeModelPreparationValue,
  prefix : NodeModelPreparationValue,
  suffix : NodeModelPreparationValue,
  graph : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(serializationGraph, computePrefix, computeSuffix, graph) => ({serializationGraph, computePrefix, computeSuffix, graph})"

///|
#export_name("clientNodeSelectMockModelRoute")
pub fn node_model_select_mock_route(
  occurrence : NodeModelPreparationValue,
  restored : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  effectful : Bool,
  managed : Bool,
  retain : Bool,
  has_serialization : () -> Bool,
  prepare_serialization : () -> NodeModelPreparationValue,
  prepare_segments : () -> NodeModelPreparationValue,
  required : (NodeModelPreparationValue, Int32) -> NodeModelPreparationValue,
  optional : (NodeModelPreparationValue, Int32) -> NodeModelPreparationValue,
  managed_graph : (NodeModelPreparationValue) -> NodeModelPreparationValue,
  unowned_graph : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if occurrence.missing() || !restored.missing() || !original.missing() {
    return model_preparation_error(
      "InstalledMockModelOriginalCompositionUnavailable",
    )
  }
  let has_serialization = has_serialization()
  if has_serialization && !managed {
    return model_preparation_error(
      "InstalledMockModelOriginalCompositionUnavailable",
    )
  }
  let serialization = if has_serialization {
    prepare_serialization()
  } else {
    model_preparation_undefined()
  }
  let segments = if !serialization.missing() ||
    (!effectful && managed && !retain) {
    model_preparation_undefined()
  } else {
    prepare_segments()
  }
  let graph = if managed {
    managed_graph(serialization)
  } else {
    unowned_graph()
  }
  let (prefix, suffix) = if segments.missing() {
    (model_preparation_undefined(), model_preparation_undefined())
  } else if effectful {
    (required(segments, 0), optional(segments, 1))
  } else {
    (optional(segments, 0), required(segments, 1))
  }
  model_preparation_mock_route(serialization, prefix, suffix, graph)
}

///|
#export_name("clientNodeSelectPhysicalModelOriginal")
pub fn node_model_select_physical_original(
  base : NodeModelPreparationValue,
  choose_task : Bool,
  select_task : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if choose_task {
    select_task()
  } else {
    base
  }
}

///|
#export_name("clientNodePhysicalModelOriginalCurrent")
pub fn node_model_physical_original_current(
  base : NodeModelPreparationValue,
  installed : NodeModelPreparationValue,
  physical : NodeModelPreparationValue,
  per_task : Bool,
  select : () -> NodeModelPreparationValue,
) -> Bool {
  base.same(installed) &&
  (if per_task { select() } else { base }).same(physical)
}

///|
#export_name("clientNodeSelectStructuredModelPreflight")
pub fn node_model_select_structured_preflight(
  structured : NodeModelPreparationValue,
  unstructured : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if structured.missing() {
    unstructured()
  } else if structured.field("kind").same_string("ready") {
    structured.field("prepare")
  } else {
    model_preparation_undefined()
  }
}

///|
extern "js" fn model_preparation_read_installation(
  bounds : NodeModelPreparationValue,
  installation : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "(selectedBounds, originalReadInstallation) => ({selectedBounds, originalReadInstallation})"

///|
#export_name("clientNodeBindPreparedModelRead")
pub fn node_model_bind_prepared_read(
  recipe : NodeModelPreparationValue,
  original : NodeModelPreparationValue,
  select_bounds : () -> NodeModelPreparationValue,
  has_ledger : () -> Bool,
  bind : (NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if recipe.missing() {
    return model_preparation_read_installation(
      model_preparation_undefined(),
      original,
    )
  }
  let bounds = select_bounds()
  if !has_ledger() {
    return model_preparation_error("NodeManagedRunRuntimeUnavailable")
  }
  model_preparation_read_installation(bounds, bind(bounds))
}

///|
#export_name("clientNodePrepareDurableModelBinding")
pub fn node_model_prepare_durable_binding(
  durable : Bool,
  prepare : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if durable {
    prepare()
  } else {
    model_preparation_undefined()
  }
}

///|
#export_name("clientNodeRouteModelOccurrences")
pub fn node_model_route_occurrences(
  occurrences : FixedArray[NodeModelPreparationValue],
  single : (NodeModelPreparationValue) -> Unit,
  group : (FixedArray[NodeModelPreparationValue]) -> Unit,
) -> Unit {
  if occurrences.length() > 1 {
    group(occurrences)
  } else if occurrences.length() == 1 {
    single(occurrences[0])
  }
}

///|
#export_name("clientNodePrepareCombinedModelSelection")
pub fn node_model_prepare_combined_selection(
  occurrences : FixedArray[NodeModelPreparationValue],
  acquisition_count : Int32,
  read_coordinates : () -> NodeModelPreparationValue,
  single : (NodeModelPreparationValue, NodeModelPreparationValue) -> Unit,
  group : (FixedArray[NodeModelPreparationValue], NodeModelPreparationValue) -> Unit,
  read_selection : () -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if occurrences.length() == 0 {
    return model_preparation_undefined()
  }
  let coordinates = read_coordinates()
  if !coordinates.missing() && coordinates.items().length() != acquisition_count {
    return model_preparation_error("InstalledSourcePreparationMismatch")
  }
  node_model_route_occurrences(
    occurrences,
    occurrence => single(occurrence, coordinates),
    originals => group(originals, coordinates),
  )
  let selection = read_selection()
  if selection.missing() {
    return model_preparation_error(
      "InstalledModelOperationalAdmissionUnavailable",
    )
  }
  let failure = selection.field("egressFailure")
  if !failure.missing() {
    return model_preparation_unsupported(failure)
  }
  selection
}

///|
extern "js" fn model_preparation_unsupported(
  cause : NodeModelPreparationValue,
) -> NodeModelPreparationValue = "cause => { throw Object.assign(new Error('ClientProgramUnsupported', {cause}), {code: 'ClientProgramUnsupported'}); }"

///|
#export_name("clientNodePrepareModelReplaySelection")
pub fn node_model_prepare_replay_selection(
  occurrences : FixedArray[NodeModelPreparationValue],
  count_acquisitions : () -> Int32,
  read_coordinates : () -> NodeModelPreparationValue,
  single : (NodeModelPreparationValue, NodeModelPreparationValue) -> Unit,
  group : (FixedArray[NodeModelPreparationValue], NodeModelPreparationValue) -> Unit,
) -> Unit {
  let coordinates = if count_acquisitions() == 0 {
    model_preparation_undefined()
  } else {
    read_coordinates()
  }
  node_model_route_occurrences(
    occurrences,
    occurrence => single(occurrence, coordinates),
    originals => group(originals, coordinates),
  )
}

///|
#export_name("clientNodeWithModelStep")
pub fn node_model_with_step(
  selected : NodeModelPreparationValue,
  prepare : (Int32) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  if selected.missing() {
    model_preparation_undefined()
  } else {
    prepare(selected.number().to_int())
  }
}

///|
#export_name("clientNodeKeepModelSelection")
pub fn node_model_keep_selection(
  selected : NodeModelPreparationValue,
  retain : Bool,
  store : (NodeModelPreparationValue) -> Unit,
) -> NodeModelPreparationValue {
  if retain {
    store(selected)
  }
  selected
}

///|
#export_name("clientNodeTraceModelPreparation")
pub fn node_model_trace_preparation(
  prepare : ((String) -> Unit) -> NodeModelPreparationValue,
  refused : (String, NodeModelPreparationValue) -> NodeModelPreparationValue,
) -> NodeModelPreparationValue {
  let mut phase = "compute_suffix"
  model_preparation_observe(() => prepare(next => phase = next), error => {
    refused(phase, error)
  })
}

///|
#export_name("clientNodeHasDurableModelPreparation")
pub fn node_model_has_durable_preparation(
  controller : Bool,
  host : Bool,
) -> Bool {
  controller && host
}
