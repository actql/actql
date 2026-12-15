///|
extern "js" fn NodeManagedComputeOriginal::optional_field(
  self : Self,
  key : String,
) -> Self = "(value, key) => value?.[key]"

///|
extern "js" fn NodeManagedComputeOriginal::callable(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn NodeManagedComputeOriginal::call0(
  self : Self,
  receiver : Self,
) -> Self = "(method, receiver) => Reflect.apply(method, receiver, [])"

///|
extern "js" fn NodeManagedComputeOriginal::call1(
  self : Self,
  receiver : Self,
  argument : Self,
) -> Self = "(method, receiver, argument) => Reflect.apply(method, receiver, [argument])"

///|
extern "js" fn NodeManagedComputeOriginal::call2(
  self : Self,
  receiver : Self,
  first : Self,
  second : Self,
) -> Self = "(method, receiver, first, second) => Reflect.apply(method, receiver, [first, second])"

///|
extern "js" fn NodeManagedComputeOriginal::any_member(
  self : Self,
  predicate : (Self) -> Bool,
) -> Bool = "(members, test) => members?.some(test) === true"

///|
extern "js" fn NodeManagedComputeOriginal::member_cursor(
  self : Self,
) -> NodeManagedComputeCursor = "members => members[Symbol.iterator]()"

///|
pub(all) struct NodeManagedComputeRetirementPorts {
  return_capture : (NodeManagedComputeOriginal) -> Unit
  finish_model_scope : (
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
  ) -> NodeManagedComputeOriginal
  finish_model_group : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
  finish_effect_scope : (NodeManagedComputeOriginal) -> Unit
  retire_value : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
  cleanup_admission : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
  continuation : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
}

///|
priv struct ManagedComputeRetiringRun {
  record : NodeManagedComputeOriginal
  runtime : NodeManagedComputeOriginal
  prepared : NodeManagedComputeOriginal
  run : NodeManagedComputeOriginal
  original : NodeManagedComputeRetirementOriginal
}

///|
priv struct ManagedComputePayload {
  value : NodeManagedComputeOriginal
  request : NodeManagedComputeOriginal
  original : NodeManagedComputeOriginal
}

///|
fn ManagedComputePayload::still_owned_by(
  self : Self,
  run : NodeManagedComputeOriginal,
) -> Bool {
  run.field("value").same(self.value) &&
  run.field("request").same(self.request) &&
  run.field("original").same(self.original)
}

///|
fn ManagedComputeRetiringRun::original_payload(
  self : Self,
) -> ManagedComputePayload {
  {
    value: self.original.effect_value,
    request: self.original.effect_request,
    original: self.original.effect_original,
  }
}

///|
fn ManagedComputeRetiringRun::same_preparation(self : Self) -> Bool {
  self.run.field("prepared").same(self.prepared) && !self.run.closed()
}

///|
fn ManagedComputeRetiringRun::same_model(self : Self) -> Bool {
  self.run.field("runtime").same(self.runtime) &&
  self.run.field("model").same(self.original.model_original) &&
  self.run.kind() == "model-plan"
}

///|
fn ManagedComputeRetiringRun::check_effect(self : Self) -> Unit {
  if self.original.effect {
    guard self.record.field("computeRuns").lookup(self.prepared).same(self.run) &&
      self.record.field("computeLiveRuns").contains(self.run) &&
      self.same_preparation() &&
      self.run.field("runtime").same(self.runtime) &&
      self.run.kind() == "effect-plan" &&
      self.original_payload().still_owned_by(self.run) &&
      self.run.field("operationPlan").same(self.original.effect_plan) else {
      ignore(managed_compute_refusal("ForeignInstalledEffectManagedRun"))
      return
    }
  }
}

///|
fn ManagedComputeRetiringRun::check_model(
  self : Self,
  payload : ManagedComputePayload,
) -> Unit {
  guard self.record.field("computeRuns").lookup(self.prepared).same(self.run) &&
    self.record.field("computeLiveRuns").contains(self.run) &&
    self.same_preparation() &&
    self.same_model() &&
    payload.still_owned_by(self.run) else {
    ignore(managed_compute_refusal("ForeignInstalledModelPreparation"))
    return
  }
}

///|
fn model_read_started(model : NodeManagedComputeOriginal) -> Bool {
  model.field("taken").truthy() || !model.field("read").missing()
}

///|
fn finish_managed_model_scope(
  ports : NodeManagedComputeRetirementPorts,
  model : NodeManagedComputeOriginal,
  compiled : NodeManagedComputeOriginal,
  definition : NodeManagedComputeOriginal,
  graph : NodeManagedComputeOriginal,
  scope : NodeManagedComputeOriginal,
) -> Bool {
  let finished = if model.field("components").missing() {
    (ports.finish_model_scope)(model, compiled, definition, graph, scope)
  } else {
    (ports.finish_model_group)(model)
  }
  @node_journal.is_true(finished)
}

///|
fn ManagedComputeRetiringRun::retire_unstarted_model(
  self : Self,
  runs : NodeManagedComputeOriginal,
  live : NodeManagedComputeOriginal,
  ports : NodeManagedComputeRetirementPorts,
) -> NodeManagedComputeOriginal {
  let run = self.run
  let model = self.original.model_original
  guard !model.missing() else {
    return managed_compute_refusal("ForeignInstalledModelPreparation")
  }
  let scope = model.field("scope")
  let compiled = model.field("compiled")
  let definition = model.field("runDefinition")
  let graph = model.field("graph")
  let release_aliases = run.field("releaseModelAliases")
  let release_selection = run.field("releaseModelSelection")
  guard !model_read_started(model) &&
    !model.field("components").any_member(model_read_started) else {
    return managed_compute_refusal("InstalledMockModelCleanupPending")
  }
  if !scope.missing() && !@node_journal.is_true(model.field("scopeFinished")) {
    guard finish_managed_model_scope(
      ports, model, compiled, definition, graph, scope,
    ) else {
      return managed_compute_refusal("InstalledMockModelCleanupPending")
    }
    guard model.field("scope").same(scope) &&
      model.field("compiled").same(compiled) &&
      model.field("runDefinition").same(definition) &&
      model.field("graph").same(graph) else {
      return managed_compute_refusal("ForeignInstalledModelPreparation")
    }
    model.write_flag("scopeFinished", true)
  }
  // A finish may call current. Keep the exact indices, carrier, and release
  // methods observed before that call.
  guard self.record.field("computeRuns").same(runs) &&
    self.record.field("computeLiveRuns").same(live) &&
    runs.lookup(self.prepared).same(run) &&
    !live.nullish() &&
    live.contains(run) &&
    self.same_preparation() &&
    self.same_model() &&
    self.original_payload().still_owned_by(run) &&
    run.field("releaseModelAliases").same(release_aliases) &&
    run.field("releaseModelSelection").same(release_selection) else {
    return managed_compute_refusal("ForeignInstalledModelPreparation")
  }
  ignore(release_aliases.call0(model))
  ignore(release_selection.call1(run, self.prepared))
  runs.drop(self.prepared)
  live.drop(run)
  run.clear_fields()
  run.write_flag("closed", true)
  managed_compute_undefined()
}

///|
fn ManagedComputeRetiringRun::finish_open_model_scope(
  self : Self,
  ports : NodeManagedComputeRetirementPorts,
) -> Unit {
  let model = self.original.model_original
  if self.original.model &&
    !model.optional_field("selection").missing() &&
    !model_read_started(model) &&
    !model.field("scope").missing() &&
    !@node_journal.is_true(model.field("scopeFinished")) {
    let finished = if model.field("components").missing() {
      @node_journal.is_true(
        (ports.finish_model_scope)(
          model,
          model.field("compiled"),
          model.field("runDefinition"),
          model.field("graph"),
          model.field("scope"),
        ),
      )
    } else {
      @node_journal.is_true((ports.finish_model_group)(model))
    }
    guard finished else {
      ignore(managed_compute_refusal("InstalledModelCleanupPending"))
      return
    }
    model.write_flag("scopeFinished", true)
    self.check_model(self.original_payload())
  }
}

///|
fn ManagedComputeRetiringRun::release_mock_source(
  self : Self,
  payload : ManagedComputePayload,
  reads : NodeManagedComputeOriginal,
  release : NodeManagedComputeOriginal,
) -> Unit {
  let run = self.run
  guard self.record.field("computeRuns").lookup(self.prepared).same(run) &&
    self.same_preparation() &&
    run.field("runtime").same(self.runtime) &&
    payload.still_owned_by(run) &&
    run.field("mockSourceReads").same(reads) &&
    run.field("releaseMockSourceAliases").same(release) &&
    release.callable() else {
    ignore(managed_compute_refusal("InstalledSourcePreparationMismatch"))
    return
  }
  ignore(release.call2(run, self.prepared, payload.request))
}

///|
fn ManagedComputeRetiringRun::release_content(
  self : Self,
  payload : ManagedComputePayload,
) -> Unit {
  let run = self.run
  guard self.record.field("computeRuns").lookup(self.prepared).same(run) &&
    self.same_preparation() &&
    payload.still_owned_by(run) else {
    ignore(managed_compute_refusal("ForeignInstalledContentRun"))
    return
  }
  if !run.field("contentAliasesReleased").truthy() {
    let content = run.field("contentPreparation")
    let release = run.field("releaseContentAliases")
    guard content.optional_field("managed").same(run) && release.callable() else {
      ignore(managed_compute_refusal("ForeignInstalledContentRun"))
      return
    }
    ignore(release.call1(content, run))
    run.write_flag("contentAliasesReleased", true)
    run.set("contentPreparation", managed_compute_undefined())
    run.set("releaseContentAliases", managed_compute_undefined())
  }
}

///|
fn clear_retired_managed_compute_aliases(
  run : NodeManagedComputeOriginal,
) -> Unit {
  let empty = managed_compute_undefined()
  let members = run.field("modelMembers")
  if !members.missing() {
    let cursor = members.member_cursor()
    while true {
      let step = cursor.next()
      if step.done() {
        break
      }
      let component = step.run()
      for
        field in [
          "modelScope", "modelDemand", "modelSelection", "model", "modelRuntimeView",
          "modelRead", "modelPreparation", "modelComponent",
        ] {
        component.set(field, empty)
      }
    }
  }
  for
    field in [
      "operationPlan", "definitionOriginal", "modelDemand", "model", "modelScope",
      "modelMembers", "modelScopes", "contentCleanup", "contentOriginal", "sourceInputs",
      "modelComponents", "modelComponent", "modelSelection", "modelRead", "modelPreparation",
      "modelRunDefinition", "publicationControl", "mockSourceReads", "selectionFailure",
      "selectionResult", "selection", "requestInput", "contentCompilation", "selectedKeyed",
      "contentRecipe", "contentGraph", "serialization", "contentWorkspace", "contentLimits",
      "contentPlan", "queryTimePreparation", "queryInvocation",
    ] {
    run.set(field, empty)
  }
}

///|
fn ManagedComputeRetiringRun::retire_funded(
  self : Self,
  ports : NodeManagedComputeRetirementPorts,
) -> NodeManagedComputeOriginal {
  let run = self.run
  client_node_cleanup_managed_compute_preparation(run, {
    retire_explanation: () => {
      let manager = run.field("manager")
      let retire = manager.field("retireOriginalExplanation")
      if !retire.nullish() {
        ignore(retire.call2(manager, self.prepared, run.field("original")))
      }
    },
    cleanup_serialization: (value, storage) => {
      run
      .field("cleanupSerialization")
      .call2(run.field("content"), value, storage)
    },
  })
  let payload = {
    value: run.field("value"),
    request: run.field("request"),
    original: run.field("original"),
  }
  let reads = run.field("mockSourceReads")
  let release = run.field("releaseMockSourceAliases")
  if @node_journal.attempt(() => (ports.retire_value)(run, run.field("value")))
    is Err(cause) {
    let severed = if self.original.effect {
      self.runtime
      .field("clientProgramInstalledPreparationPayloadSevered")
      .call2(
        self.runtime,
        self.original.effect_value,
        self.original.effect_request,
      )
    } else {
      let runtime = run.field("runtime")
      runtime
      .field("clientProgramInstalledPreparationPayloadSevered")
      .call2(runtime, run.field("value"), run.field("request"))
    }
    if !@node_journal.is_true(severed) {
      @node_journal.abort_write(cause)
    }
  }
  // Neither retire nor the consumed-return observation may replace these
  // originals before their aliases and Request borrower are released.
  self.check_effect()
  if self.original.model {
    self.check_model(payload)
  }
  if self.original.mock_source {
    self.release_mock_source(payload, reads, release)
  }
  // Model releases its aliases before Content removes their shared selection.
  if run.kind() == "model-plan" && !run.field("modelAliasesReleased").truthy() {
    ignore(run.field("releaseModelAliases").call0(self.original.model_original))
    ignore(run.field("releaseModelSelection").call1(run, self.prepared))
    run.write_flag("modelAliasesReleased", true)
  }
  if self.original.content {
    self.release_content(payload)
  }
  clear_retired_managed_compute_aliases(run)
  let manager = run.field("manager")
  ignore(
    manager
    .field("severPreparation")
    .call2(manager, self.prepared, run.field("original")),
  )
  run.set("prepared", managed_compute_undefined())
  run.write_flag("closed", true)
  // The remaining borrower keeps the weak-key tombstone without retaining
  // Prepared. Return the same settlement continuation stored on this Run.
  let finish = (ports.continuation)(run)
  run.set("finishRetirement", finish)
  finish
}

///|
fn ManagedComputeRetiringRun::retire(
  self : Self,
  runs : NodeManagedComputeOriginal,
  live : NodeManagedComputeOriginal,
  ports : NodeManagedComputeRetirementPorts,
) -> NodeManagedComputeOriginal {
  let run = self.run
  guard !run.field("selecting").truthy() else {
    return managed_compute_refusal("InstalledEffectPlanSelectionPending")
  }
  (ports.return_capture)(run)
  let kind = run.kind()
  if (kind == "serialization-plan" || kind == "keyed-content-plan") &&
    run.field("value").missing() {
    // The original Request still owns the unstarted partial constructor.
    self.record.field("computeRuns").drop(self.prepared)
    self.record.field("computeLiveRuns").drop(run)
    run.clear_fields()
    run.write_flag("closed", true)
    return managed_compute_undefined()
  }
  if kind == "model-plan" && run.field("value").missing() {
    return self.retire_unstarted_model(runs, live, ports)
  }
  self.finish_open_model_scope(ports)
  let content = run.field("contentCleanup")
  if !content.nullish() &&
    content.field("cleanupPending").call0(content).truthy() {
    return managed_compute_refusal("InstalledContentPhysicalCleanupPending")
  }
  (ports.finish_effect_scope)(run)
  self.check_effect()
  if run.kind() == "effect-plan" && !run.field("controlConstruction").missing() {
    let retire = run.field("retireControlConstruction")
    guard retire.callable() &&
      @node_journal.is_true(retire.call0(run.field("controlConstruction"))) else {
      return managed_compute_refusal(
        "InstalledEffectControlConstructionCleanupPending",
      )
    }
  }
  self.check_effect()
  if run.field("preparationFunded").truthy() {
    return self.retire_funded(ports)
  }
  client_node_retire_unfunded_managed_compute(self.record, self.prepared, run, {
    finish_scope: () => (ports.finish_effect_scope)(run),
    retire_value: value => (ports.retire_value)(run, value),
    cleanup_admission: admission => (ports.cleanup_admission)(run, admission),
    retire_original: original => {
      let manager = run.field("manager")
      ignore(manager.field("retireRun").call2(manager, self.prepared, original))
    },
  })
  managed_compute_undefined()
}

///|
#export_name("clientNodeRetireManagedComputePlan")
pub fn client_node_retire_managed_compute_plan(
  record : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  ports : NodeManagedComputeRetirementPorts,
) -> NodeManagedComputeOriginal {
  client_node_retire_managed_compute_with_inventory(record, runtime, prepared, (
    run,
    runs,
    live,
    original,
  ) => {
    let retiring = { record, runtime, prepared, run, original, }
    retiring.retire(runs, live, ports)
  })
}

///|
extern "js" fn NodeManagedComputeOriginal::is_array(self : Self) -> Bool = "Array.isArray"

///|
extern "js" fn NodeManagedComputeOriginal::array_length(self : Self) -> Int32 = "array => array.length"

///|
extern "js" fn NodeManagedComputeOriginal::own_key_count(self : Self) -> Int32 = "value => Reflect.ownKeys(value).length"

///|
extern "js" fn NodeManagedComputeOriginal::own_descriptor(
  self : Self,
  key : String,
) -> Self = "Object.getOwnPropertyDescriptor"

///|
extern "js" fn NodeManagedComputeOriginal::is_bigint(self : Self) -> Bool = "value => typeof value === 'bigint'"

///|
extern "js" fn NodeManagedComputeOriginal::freeze(self : Self) -> Self = "Object.freeze"

///|
fn final_managed_compute_accounting(
  run : NodeManagedComputeOriginal,
  field_count : Int32,
  read : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal {
  guard run.field("usage").callable() else {
    return managed_compute_undefined()
  }
  match
    @node_journal.attempt(() => {
      let values = read(run)
      guard values.is_array() &&
        values.array_length() == field_count &&
        values.own_key_count() == field_count + 1 else {
        return managed_compute_undefined()
      }
      for index in 0..<field_count {
        let field = values.own_descriptor(index.to_string())
        guard !field.missing() &&
          field.owns("value") &&
          field.field("value").is_bigint() else {
          return managed_compute_undefined()
        }
      }
      values.freeze()
    }) {
    Ok(values) => values
    // Missing optional metadata cannot replace retirement.
    Err(_) => managed_compute_undefined()
  }
}

///|
// This closure keeps the Run and its inventory without capturing Prepared.
// Keep the final accounting sample across a failed parent acknowledgement.
// Retrying that acknowledgement does not call Core again.
#export_name("clientNodeManagedPreparationRetirementContinuation")
pub fn client_node_managed_preparation_retirement_continuation(
  run : NodeManagedComputeOriginal,
  record : NodeManagedComputeOriginal,
  field_count : Int32,
  read : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal,
  retire : (NodeManagedComputeOriginal) -> Unit,
) -> () -> Unit {
  let mut retired = false
  let mut final_accounting = managed_compute_undefined()
  () => {
    if !retired {
      let observed = final_managed_compute_accounting(run, field_count, read)
      retire(run)
      final_accounting = observed
      retired = true
    }
    let manager = run.field("manager")
    ignore(
      manager
      .field("retireSeveredPreparation")
      .call1(manager, run.field("original")),
    )
    record.field("computeLiveRuns").drop(run)
    run.clear_fields()
    run.write_flag("closed", true)
    if !final_accounting.missing() {
      run.set("finalAccounting", final_accounting)
    }
  }
}
