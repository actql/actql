///|
#external
pub type NodeRestoredInferValue

///|
pub(all) struct NodeRestoredInferInputPorts {
  context : NodeRestoredInferValue
  retain_source : (NodeRestoredInferValue) -> Unit
  retain_keyed_child : (NodeRestoredInferValue) -> Unit
  retain_read : (NodeRestoredInferValue) -> Unit
  complete : (
    NodeRestoredInferValue,
    NodeRestoredInferValue,
    NodeRestoredInferValue,
  ) -> NodeRestoredInferValue
}

///|
pub(all) struct NodeRestoredModelPlanPorts {
  restore : (
    NodeRestoredInferValue,
    NodeRestoredInferValue,
    NodeRestoredInferValue,
  ) -> NodeRestoredInferValue
  retain_request : (NodeRestoredInferValue, NodeRestoredInferValue) -> NodeRestoredInferValue
  bind_source : (NodeRestoredInferValue) -> Unit
  verify_policy : (NodeRestoredInferValue) -> NodeRestoredInferValue
  select : (NodeRestoredInferValue, NodeRestoredInferValue) -> Unit
  provider_unavailable : (@node_journal.HostError) -> Bool
  read_original : (NodeRestoredInferValue) -> NodeRestoredInferValue
  read_selection : (NodeRestoredInferValue) -> NodeRestoredInferValue
  admit : (
    NodeRestoredInferValue,
    NodeRestoredInferValue,
    NodeRestoredInferValue,
    NodeRestoredInferValue,
  ) -> NodeRestoredInferValue
}

///|
extern "js" fn restored_plan_materials(
  materials : NodeRestoredInferValue,
  policy_cid : NodeRestoredInferValue,
  policy_wire : NodeRestoredInferValue,
) -> NodeRestoredInferValue = "(materialsWire, cid, wire) => ({materialsWire, resultPolicyOriginal: {kind: 'data_policy', cid, wire}})"

///|
extern "js" fn restored_plan_evidence(
  prepared : NodeRestoredInferValue,
  authorization : NodeRestoredInferValue,
) -> NodeRestoredInferValue = "(prepared, authorization) => ({prepared, authorization})"

///|
extern "js" fn restored_plan_provider_unavailable() -> NodeRestoredInferValue = "() => ({kind: 'provider_unavailable'})"

///|
extern "js" fn restored_plan_ready(
  prepared : NodeRestoredInferValue,
  plan : NodeRestoredInferValue,
) -> NodeRestoredInferValue = "(prepared, plan) => ({kind: 'ready', prepared, plan})"

///|
priv suberror NodeRestoredInferInputFailure {
  NodeRestoredInferHostFailure(@node_journal.HostError)
}

///|
extern "js" fn restored_field(
  value : NodeRestoredInferValue,
  key : String,
) -> NodeRestoredInferValue = "(value, key) => value[key]"

///|
extern "js" fn restored_present(value : NodeRestoredInferValue) -> Bool = "(value) => value !== undefined"

///|
extern "js" fn restored_true(value : NodeRestoredInferValue) -> Bool = "(value) => value === true"

///|
extern "js" fn restored_callable(value : NodeRestoredInferValue) -> Bool = "(value) => typeof value === 'function'"

///|
extern "js" fn restored_invoke(
  callback : NodeRestoredInferValue,
  args : FixedArray[NodeRestoredInferValue],
) -> NodeRestoredInferValue = "(callback, args) => Reflect.apply(callback, undefined, args)"

///|
extern "js" fn restored_method(
  owner : NodeRestoredInferValue,
  key : String,
  args : FixedArray[NodeRestoredInferValue],
) -> NodeRestoredInferValue = "(owner, key, args) => Reflect.apply(owner[key], owner, args)"

///|
extern "js" fn restored_undefined() -> NodeRestoredInferValue = "() => undefined"

///|
extern "js" fn restored_to_promise(
  value : NodeRestoredInferValue,
) -> @js_async.Promise[NodeRestoredInferValue] = "value => Promise.resolve(value)"

///|
extern "js" fn reject_restored_input(
  cause : @node_journal.HostError,
) -> NodeRestoredInferValue = "cause => Promise.reject(cause)"

///|
fn[T] restored_value(value : T) -> NodeRestoredInferValue = "%identity"

///|
fn[T] restored_as(value : NodeRestoredInferValue) -> T = "%identity"

///|
fn restored_failure(message : String) -> NodeRestoredInferInputFailure {
  NodeRestoredInferHostFailure(node_publication_plain_error(message))
}

///|
fn[T] call_restored_input(
  action : () -> T,
) -> T raise NodeRestoredInferInputFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeRestoredInferHostFailure(cause)
  }
}

///|
async fn await_restored_input(
  action : () -> NodeRestoredInferValue,
) -> NodeRestoredInferValue raise NodeRestoredInferInputFailure {
  let value = call_restored_input(action)
  let unavailable = restored_failure(
    "InstalledModelRecoveryPreparationUnavailable",
  )
  let pending = @node_journal.await_value(
    () => restored_to_promise(value),
    cause => NodeRestoredInferHostFailure(cause),
    unavailable,
  ) catch {
    _ => raise unavailable
  }
  match pending {
    Ok(value) => value
    Err(cause) => raise cause
  }
}

///|
extern "js" fn restored_occurrence(
  stage : Double,
  input : Double,
  task : Double,
) -> NodeRestoredInferValue = "(stage, input, task) => Object.freeze({stage, input, task})"

///|
fn restored_coordinate(
  coordinates : NativeJsonValue,
  key : String,
) -> Double raise NodeRestoredInferInputFailure {
  let part = native_json_field(coordinates, key)
  guard native_json_kind(part) == 2 else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  let value = native_duckdb_number(part)
  guard value >= 0.0 &&
    value <= 9007199254740991.0 &&
    value.to_int64().to_double() == value else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  value
}

///|
fn restored_source_occurrence(
  model : NodeRestoredInferValue,
  count : Int32,
) -> NodeRestoredInferValue raise NodeRestoredInferInputFailure {
  let all = restored_as(restored_field(model, "sourceCoordinates"))
  guard count == 1 && native_json_kind(all) == 4 && native_json_length(all) == 1 else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  let coordinates = native_json_field(all, "0")
  guard native_json_kind(coordinates) == 4 &&
    native_json_length(coordinates) == 3 else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  restored_occurrence(
    restored_coordinate(coordinates, "0"),
    restored_coordinate(coordinates, "1"),
    restored_coordinate(coordinates, "2"),
  )
}

///|
fn check_restored_source_current(context : NodeRestoredInferValue) -> Unit {
  let assert_current = restored_field(context, "assertCurrent")
  if restored_present(assert_current) {
    let _ = restored_invoke(assert_current, [])
  }
  let model = restored_field(context, "restoredRequestModel")
  let _ = restored_method(model, "assertRuntimeCurrent", [])
  let _ = restored_method(restored_field(context, "signal"), "throwIfAborted", [])
}

///|
extern "js" fn restored_source(
  occurrence : NodeRestoredInferValue,
  prepared_source : NodeRestoredInferValue,
  adapter : NodeRestoredInferValue,
) -> NodeRestoredInferValue = "(occurrence, preparedSource, adapter) => ({occurrence, preparedSource, adapter})"

///|
extern "js" fn restored_source_open_options(
  context : NodeRestoredInferValue,
  saved : NodeRestoredInferValue,
  declared_results : FixedArray[NodeRestoredInferValue],
  current_run : () -> Bool,
) -> NodeRestoredInferValue =
  #|(context, continuation, declaredResults, currentRun) => ({
  #| checkpoints: context.checkpoints, sourceCaptures: context.sourceCaptures, moon: context.moon,
  #| acquired: {kind: 'infer', prepared: context.preparedProgram, requestIdentity: context.plan.requestIdentity,
  #|   runDefinition: context.plan.runDefinition, control: context.control},
  #| submission: context.submission, declaredResults, principalId: context.principalId,
  #| unitId: 'composed-source-input', signal: context.signal, currentRun,
  #| restore: {view: {kind: 'model_invocation', prepareAttemptId: null, runId: context.runId,
  #|   runDefinitionCid: context.plan.runDefinition.identity}, continuation},
  #|})

///|
extern "js" fn restored_authorization_error(
  error_class : NodeRestoredInferValue,
  decision : NodeRestoredInferValue,
) -> @node_journal.HostError = "(Constructor, decision) => new Constructor(decision)"

///|
fn restored_selected(
  context : NodeRestoredInferValue,
) -> NodeRestoredInferValue {
  restored_field(context, "selected")
}

///|
fn restored_serialized(context : NodeRestoredInferValue) -> Bool {
  restored_present(
    restored_field(restored_selected(context), "serializationGraph"),
  )
}

///|
async fn restore_node_infer_source(
  ports : NodeRestoredInferInputPorts,
  count : Int32,
) -> Unit raise NodeRestoredInferInputFailure {
  let context = ports.context
  let model = restored_field(context, "restoredRequestModel")
  let prepared = restored_field(context, "preparedProgram")
  let prepare = restored_field(context, "prepareRetainedAcquisition")
  let adapter_for = restored_field(context, "sourceAdapterFor")
  let access_for = restored_field(context, "sourceAccessFor")
  let occurrence = restored_source_occurrence(model, count)
  guard restored_callable(prepare) &&
    restored_callable(restored_field(model, "prepareSource")) &&
    restored_callable(adapter_for) &&
    restored_callable(access_for) else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  let current = () => check_restored_source_current(context)
  call_restored_input(current)
  let source = call_restored_input(() => {
    restored_method(model, "prepareSource", [
      occurrence,
      restored_value((selected : NodeRestoredInferValue) => {
        restored_invoke(prepare, [prepared, occurrence, selected])
      }),
    ])
  })
  call_restored_input(current)
  let adapter = call_restored_input(() => restored_invoke(adapter_for, [source]))
  guard restored_present(adapter) else {
    raise restored_failure("InstalledComposedInferSourceOwnerUnavailable")
  }
  let original = restored_source(occurrence, source, adapter)
  let access = call_restored_input(() => restored_invoke(access_for, [source]))
  let confirm_serialized = restored_field(context, "confirmSerializedSource")
  if restored_serialized(context) && restored_present(confirm_serialized) {
    let _ = call_restored_input(() => {
      restored_invoke(confirm_serialized, [original])
    })
    let authorization = restored_field(access, "authorization")
    let decision = await_restored_input(() => {
      restored_method(authorization, "authorize", [
        restored_value("acquisition"),
        restored_field(source, "readTuple"),
        restored_undefined(),
      ])
    })
    call_restored_input(current)
    let action : String = restored_as(restored_field(decision, "action"))
    guard action == "dispatch" else {
      raise NodeRestoredInferHostFailure(
        restored_authorization_error(
          restored_field(context, "ExecutionAuthorizationError"),
          decision,
        ),
      )
    }
    return
  }
  let input = restored_field(context, "restoredInput")
  let saved = if restored_present(input) {
    restored_field(restored_field(input, "snapshot"), "sourceContinuation")
  } else {
    restored_undefined()
  }
  guard restored_present(saved) &&
    restored_present(restored_field(context, "sourceCaptures")) else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
  let moon = restored_field(context, "moon")
  let result_count : Int32 = restored_as(
    call_restored_input(() => {
      restored_method(moon, "clientProgramResultCount", [prepared])
    }),
  )
  let names = call_restored_input(() => {
    FixedArray::makei(result_count, index => {
      restored_method(moon, "clientProgramResultName", [
        prepared,
        restored_value(index),
      ])
    })
  })
  let options = restored_source_open_options(context, saved, names, () => {
    @node_journal.attempt(current) is Ok(_)
  })
  let owner = await_restored_input(() => {
    restored_invoke(restored_field(context, "acquiredEffectContinuation"), [
      options,
    ])
  })
  (ports.retain_source)(owner)
  let _ = call_restored_input(() => {
    restored_method(owner, "accessFor", [access, occurrence])
  })
  let _ = await_restored_input(() => {
    restored_method(owner, "prepared", [
      restored_value(FixedArray::make(1, original)),
    ])
  })
  call_restored_input(current)
  let read = await_restored_input(() => {
    restored_method(owner, "beforeRead", [original])
  })
  call_restored_input(current)
  guard restored_present(restored_field(read, "retained")) else {
    raise restored_failure("ModelSourceClosureCustodyUnavailable")
  }
}

///|
extern "js" fn restored_keyed_options(
  context : NodeRestoredInferValue,
  source : NodeRestoredInferValue,
  ledger : NodeRestoredInferValue,
  store : NodeRestoredInferValue,
  retain : (NodeRestoredInferValue) -> Unit,
) -> NodeRestoredInferValue =
  #|(context, keyedSource, ledger, store, retainExecution) => ({
  #| keyedSource, ledger, store, retainExecution, preparedProgram: context.preparedProgram,
  #| plan: context.plan, principalId: context.principalId, signal: context.signal,
  #| modelController: context.modelController, inputToken: context.token,
  #|})

///|
async fn restore_node_infer_keyed_input(
  ports : NodeRestoredInferInputPorts,
) -> NodeRestoredInferValue raise NodeRestoredInferInputFailure {
  let context = ports.context
  let borrow = restored_field(context, "borrowModelContentStore")
  let prepare = restored_field(context, "prepareKeyedRecovery")
  let runner = restored_field(context, "runContent")
  guard restored_callable(borrow) &&
    restored_callable(prepare) &&
    restored_present(runner) &&
    restored_callable(restored_field(runner, "recoverKeyed")) else {
    raise restored_failure("InstalledCapturedContentRecoveryUnavailable")
  }
  let keyed_source = await_restored_input(() => restored_invoke(prepare, []))
  let store = await_restored_input(() => restored_invoke(borrow, []))
  let ledger = call_restored_input(() => {
    restored_method(
      restored_field(context, "restoredRequestModel"),
      "sourceLedger",
      [],
    )
  })
  let mut retained = false
  let options = restored_keyed_options(context, keyed_source, ledger, store, child => {
    if retained {
      @node_journal.abort_write(
        @node_journal.type_error("KeyedContentChildAlreadyRetained"),
      )
    }
    retained = true
    (ports.retain_keyed_child)(child)
  })
  let frame = await_restored_input(() => {
    restored_method(runner, "recoverKeyed", [options])
  })
  if restored_serialized(context) {
    restored_undefined()
  } else {
    restored_field(frame, "referenceIssuer")
  }
}

///|
extern "js" fn restored_composed_input(
  occurrence : NodeRestoredInferValue,
  prefix : NodeRestoredInferValue,
) -> NodeRestoredInferValue = "(occurrence, prefix) => ({occurrence, prefix, inputs: []})"

///|
fn finish_node_restored_infer_input(
  ports : NodeRestoredInferInputPorts,
  issuer : NodeRestoredInferValue,
) -> NodeRestoredInferValue raise NodeRestoredInferInputFailure {
  let context = ports.context
  let model = restored_field(context, "restoredRequestModel")
  let input = restored_field(context, "restoredInput")
  let selected = restored_selected(context)
  let original = call_restored_input(() => {
    restored_method(model, "restoreRead", [input])
  })
  let occurrence = restored_field(selected, "occurrence")
  (ports.retain_read)(original)
  let deferred = restored_true(
    restored_field(selected, "deferredRestoredSegments"),
  )
  let (prefix, suffix) = if deferred {
    call_restored_input(() => {
      let _ = restored_method(model, "assertRuntimeCurrent", [])
      let segments = restored_method(
        restored_field(context, "moon"),
        "clientProgramPrepareComposedInferSegments",
        [
          restored_field(context, "preparedProgram"),
          occurrence,
          restored_field(context, "registry"),
          restored_field(context, "values"),
          restored_field(context, "fragment"),
          restored_field(context, "ordered"),
        ],
      )
      let checked = restored_invoke(restored_field(context, "checked"), [
        segments,
      ])
      let field = restored_field(context, "runtimeField")
      let prefix = restored_invoke(field, [checked, restored_value(0)])
      let suffix = restored_invoke(field, [checked, restored_value(1)])
      let _ = restored_method(model, "assertRuntimeCurrent", [])
      (prefix, suffix)
    })
  } else {
    (
      restored_field(selected, "computePrefix"),
      restored_field(context, "computeSuffix"),
    )
  }
  let composed = if restored_serialized(context) {
    restored_undefined()
  } else {
    restored_composed_input(occurrence, prefix)
  }
  (ports.complete)(composed, suffix, issuer)
}

///|
fn has_restored_keyed_input(context : NodeRestoredInferValue) -> Bool {
  let input = restored_field(context, "restoredInput")
  restored_present(input) &&
  restored_present(restored_field(input, "capturedContent"))
}

///|
#export_name("clientRestoreNodeModelPlan")
pub fn client_restore_node_model_plan(
  original : NodeRestoredInferValue,
  ports : NodeRestoredModelPlanPorts,
) -> @js_async.Promise[NodeRestoredInferValue] {
  @js_async.Promise::from_async(() => {
    try {
      let request = restored_field(original, "request")
      let materials = restored_plan_materials(
        restored_field(original, "materials_wire"),
        restored_field(original, "policy_cid"),
        restored_field(original, "policy_wire"),
      )
      let evidence = restored_plan_evidence(
        restored_field(original, "prepared_wire"),
        restored_field(original, "authorization_wire"),
      )
      let prepared = call_restored_input(() => {
        (ports.restore)(materials, request, evidence)
      })
      let retained = call_restored_input(() => {
        (ports.retain_request)(prepared, request)
      })
      call_restored_input(() => (ports.bind_source)(prepared))
      let policy = await_restored_input(() => (ports.verify_policy)(prepared))
      match @node_journal.attempt(() => (ports.select)(prepared, policy)) {
        Err(cause) =>
          if (ports.provider_unavailable)(cause) {
            restored_plan_provider_unavailable()
          } else {
            reject_restored_input(cause)
          }
        Ok(_) => {
          let original = call_restored_input(() => {
            (ports.read_original)(prepared)
          })
          let selection = call_restored_input(() => {
            (ports.read_selection)(prepared)
          })
          let serialization = if restored_present(selection) {
            restored_field(selection, "serializationGraph")
          } else {
            restored_undefined()
          }
          let plan = call_restored_input(() => {
            (ports.admit)(prepared, original, retained, serialization)
          })
          restored_plan_ready(prepared, plan)
        }
      }
    } catch {
      NodeRestoredInferHostFailure(cause) => reject_restored_input(cause)
    }
  })
}

///|
#export_name("clientRestoreNodeInferInput")
pub fn client_restore_node_infer_input(
  ports : NodeRestoredInferInputPorts,
) -> NodeRestoredInferValue {
  try {
    let context = ports.context
    let model = restored_field(context, "restoredRequestModel")
    let _ = call_restored_input(() => restored_method(model, "retain", []))
    let count : Int32 = restored_as(
      call_restored_input(() => {
        restored_method(
          restored_field(context, "moon"),
          "clientProgramAcquisitionCount",
          [restored_field(context, "preparedProgram")],
        )
      }),
    )
    if count == 0 && !has_restored_keyed_input(context) {
      // Start the existing execution before returning to the event loop.
      finish_node_restored_infer_input(ports, restored_undefined())
    } else {
      restored_value(
        @js_async.Promise::from_async(() => {
          try {
            if count != 0 {
              restore_node_infer_source(ports, count)
            }
            let issuer = if count == 0 || has_restored_keyed_input(context) {
              restore_node_infer_keyed_input(ports)
            } else {
              restored_undefined()
            }
            finish_node_restored_infer_input(ports, issuer)
          } catch {
            NodeRestoredInferHostFailure(cause) => reject_restored_input(cause)
          }
        }),
      )
    }
  } catch {
    NodeRestoredInferHostFailure(cause) => {
      @node_journal.abort_write(cause)
      panic()
    }
  }
}
