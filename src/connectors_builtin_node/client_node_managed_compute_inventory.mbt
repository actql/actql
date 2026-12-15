///|
extern "js" fn NodeManagedComputeOriginal::contains(
  self : Self,
  run : Self,
) -> Bool = "(liveRuns, run) => liveRuns.has(run)"

///|
extern "js" fn managed_compute_keep(
  runs : NodeManagedComputeOriginal,
  live : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  run : NodeManagedComputeOriginal,
) -> Unit = "(runs, liveRuns, prepared, run) => { runs.set(prepared, run); liveRuns.add(run); }"

///|
extern "js" fn managed_compute_record(
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  source_profile : NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal =
  #|(runtime, prepared, request, manager, sourceProfile) => ({runtime, prepared, request, manager,
  #| sourceProfile, original: undefined, admission: undefined, value: undefined, closed: false})

///|
extern "js" fn managed_compute_remember_failure(
  run : NodeManagedComputeOriginal,
  error : @node_journal.HostError,
) -> Unit = "(run, error) => { run.failure = error; }"

///|
pub(all) struct NodeManagedComputePreparationPorts {
  assert_current : () -> Unit
  check : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
  prepare : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
}

///|
fn same_managed_compute_request(
  run : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  profile : NodeManagedComputeOriginal,
) -> Bool {
  !run.closed() &&
  run.field("runtime").same(runtime) &&
  run.field("prepared").same(prepared) &&
  run.field("request").same(request) &&
  run.field("manager").same(manager) &&
  run.field("sourceProfile").same(profile)
}

///|
#export_name("clientNodePrepareManagedComputeWithInventory")
pub fn client_node_prepare_managed_compute_with_inventory(
  record : NodeManagedComputeOriginal,
  installation : NodeManagedComputeOriginal,
  expected_runtime : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  profile : NodeManagedComputeOriginal,
  ports : NodeManagedComputePreparationPorts,
) -> NodeManagedComputeOriginal {
  guard expected_runtime.same(runtime) && !manager.missing() else {
    return managed_compute_refusal("ForeignInstalledComputePreparation")
  }
  (ports.assert_current)()
  let { runs, live, } = client_node_managed_run_inventory(record, installation)
  let original = runs.lookup(prepared)
  if !original.missing() {
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    guard same_managed_compute_request(
      original, runtime, prepared, request, manager, profile,
    ) else {
      return managed_compute_refusal("ForeignInstalledComputeRun")
    }
    let value = original.field("value")
    (ports.check)(original, value)
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    (ports.assert_current)()
    if original.owns("failure") {
      return managed_compute_original_failure(original)
    }
    guard record.field("computeRuns").same(runs) &&
      runs.lookup(prepared).same(original) &&
      record.field("computeLiveRuns").same(live) &&
      live.contains(original) &&
      same_managed_compute_request(
        original, runtime, prepared, request, manager, profile,
      ) &&
      original.field("value").same(value) else {
      return managed_compute_refusal("ForeignInstalledComputeRun")
    }
    return value
  }
  let run = managed_compute_record(runtime, prepared, request, manager, profile)
  guard live.count() != 4096 else {
    return managed_compute_refusal("InstalledComputeRunLimit")
  }
  managed_compute_keep(runs, live, prepared, run)
  match @node_journal.attempt(() => (ports.prepare)(run)) {
    Ok(value) => value
    Err(error) => {
      managed_compute_remember_failure(run, error)
      managed_compute_original_failure(run)
    }
  }
}

///|
#external
priv type NodeManagedComputeCursor

///|
pub(all) struct NodeManagedComputeOriginalPorts {
  original_request : () -> NodeManagedComputeOriginal
  retain_capture : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
  return_capture : (NodeManagedComputeOriginal) -> Unit
  assert_current : () -> Unit
  checked : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal
}

///|
extern "js" fn NodeManagedComputeOriginal::call_args(
  self : Self,
  receiver : Self,
  args : FixedArray[Self],
) -> Self = "(operation, receiver, args) => Reflect.apply(operation, receiver, args)"

///|
extern "js" fn managed_compute_invocation(
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal =
  #|(preparedProgram, requestIdentity) => ({preparedProgram, requestIdentity,
  #| compiled: undefined, runDefinition: undefined, createdAt: undefined, validUntil: undefined,
  #| queryTimePreparation: undefined, queryTime: undefined})

///|
extern "js" fn managed_compute_invocation_port(
  prepare : (NodeManagedComputeOriginal) -> NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal = "prepare => prepare"

///|
extern "js" fn managed_compute_capture_port(
  retain : () -> NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal = "retain => retain"

///|
#export_name("clientNodePrepareManagedComputeOriginal")
pub fn client_node_prepare_managed_compute_original(
  run : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  request : NodeManagedComputeOriginal,
  manager : NodeManagedComputeOriginal,
  source_profile : NodeManagedComputeOriginal,
  invocation : NodeManagedComputeOriginal,
  journal : NodeManagedComputeOriginal,
  ports : NodeManagedComputeOriginalPorts,
) -> NodeManagedComputeOriginal {
  // Capture cleanup before acquiring the original. Failed preparation keeps its
  // original Run in the inventory for the same close operation.
  let retire = runtime.field("clientProgramInstalledManagedRunRetire")
  run.set("retire", retire)
  run.set("cleanup", runtime.field("clientProgramNodeManagedRunCleanup"))
  let check = runtime.field("clientProgramInstalledManagedRunCheck")
  run.set("check", check)
  if !retire.callable() || !check.callable() {
    return managed_compute_refusal("NodeManagedRunRuntimeUnavailable")
  }
  let original_request = (ports.original_request)()
  let missing = managed_compute_undefined()
  let construct = if invocation.callable() {
    managed_compute_invocation_port(artifact => {
      if !run.field("queryInvocation").missing() {
        return managed_compute_refusal("ForeignInstalledComputeRun")
      }
      let retained = managed_compute_invocation(prepared, request)
      run.set("queryInvocation", retained)
      let result = invocation.call_args(missing, [
        prepared, request, artifact, retained,
      ])
      if !result.field("retained").same(retained) {
        return managed_compute_refusal("ForeignInstalledComputeRun")
      }
      let original = result.field("retained")
      run.set("queryInvocation", original)
      run.set(
        "queryTimePreparation",
        result.field("retained").field("queryTimePreparation"),
      )
      result.field("original")
    })
  } else {
    missing
  }
  let source_free = source_profile.missing()
  let funded = if source_free {
    let adopt = manager.field("adoptPreparation")
    if adopt.nullish() {
      missing
    } else {
      adopt.call_args(manager, [prepared, original_request, request, construct])
    }
  } else {
    let adopt = manager.field("adoptCapturePreparation")
    if adopt.nullish() {
      missing
    } else {
      adopt.call_args(manager, [
        prepared,
        original_request,
        request,
        managed_compute_capture_port(() => (ports.retain_capture)(run)),
        construct,
        journal,
      ])
    }
  }
  if !funded.missing() {
    run.set("original", funded.field("original"))
    run.set("value", funded.field("value"))
    run.write_flag("preparationFunded", true)
    (ports.return_capture)(run)
  } else {
    let prepare = runtime.field("clientProgramNodeManagedRunPrepare")
    run.set("prepare", prepare)
    let begin = runtime.field(
      if source_free {
        "clientProgramInstalledManagedSourceFreeBegin"
      } else {
        "clientProgramInstalledManagedRunBegin"
      },
    )
    run.set("begin", begin)
    if !run.field("cleanup").callable() ||
      !prepare.callable() ||
      !begin.callable() {
      return managed_compute_refusal("NodeManagedRunRuntimeUnavailable")
    }
    run.set("original", manager.field("prepareRun").call1(manager, prepared))
    (ports.assert_current)()
    run.set(
      "admission",
      (ports.checked)(
        run.field("prepare").call2(runtime, run.field("original"), prepared),
      ),
    )
    run.set(
      "value",
      (ports.checked)(
        run
        .field("begin")
        .call_args(runtime, [
          run.field("admission"),
          prepared,
          request,
          run.field("preparedSequences"),
        ]),
      ),
    )
  }
  run.set("preparedSequences", missing)
  (ports.assert_current)()
  ignore(
    (ports.checked)(
      run
      .field("check")
      .call_args(runtime, [run.field("value"), prepared, request]),
    ),
  )
  run.field("value")
}

///|
#external
priv type NodeManagedComputeCursorStep

///|
extern "js" fn managed_compute_cursor(
  record : NodeManagedComputeOriginal,
) -> NodeManagedComputeCursor = "record => (record.computeLiveRuns ?? [])[Symbol.iterator]()"

///|
extern "js" fn NodeManagedComputeCursor::next(
  self : Self,
) -> NodeManagedComputeCursorStep = "cursor => cursor.next()"

///|
extern "js" fn NodeManagedComputeCursorStep::done(self : Self) -> Bool = "step => step.done"

///|
extern "js" fn NodeManagedComputeCursorStep::run(
  self : Self,
) -> NodeManagedComputeOriginal = "step => step.value"

///|
extern "js" fn NodeManagedComputeOriginal::kind(self : Self) -> String = "run => run.preparationKind"

///|
extern "js" fn NodeManagedComputeOriginal::truthy(self : Self) -> Bool = "Boolean"

///|
extern "js" fn NodeManagedComputeOriginal::mark_closed(self : Self) -> Unit = "run => { run.closed = true; run.preAdmissionRefusal = undefined; }"

///|
pub(all) struct NodeManagedComputeShutdownPorts {
  close_capture : (NodeManagedComputeOriginal) -> @js_async.Promise[
    NodeManagedComputeOriginal,
  ]
  close_content : (NodeManagedComputeOriginal) -> @js_async.Promise[
    NodeManagedComputeOriginal,
  ]
  content_pending : (NodeManagedComputeOriginal) -> Bool
  finish_retirement : (NodeManagedComputeOriginal) -> Unit
  retire_plan : (NodeManagedComputeOriginal) -> Unit
  finish_scope : (NodeManagedComputeOriginal) -> Unit
  retire_value : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
  cleanup_admission : (NodeManagedComputeOriginal, NodeManagedComputeOriginal) -> Unit
}

///|
async fn close_managed_compute_capture_frames(
  record : NodeManagedComputeOriginal,
  ports : NodeManagedComputeShutdownPorts,
) -> Result[Unit, @node_journal.HostError] {
  let cursor = managed_compute_cursor(record)
  let pending = node_publication_coded_error(
    "EffectCaptureResourceCleanupPending",
  )
  while true {
    let step = cursor.next()
    if step.done() {
      break
    }
    let run = step.run()
    if run.kind() != "effect-capture-recovery" || run.closed() {
      continue
    }
    if run.field("selecting").truthy() {
      return Err(pending)
    }
    let resources = run.field("resources")
    if resources.missing() {
      return Err(pending)
    }
    match
      @node_journal.await_value(
        () => (ports.close_capture)(resources),
        cause => cause,
        pending,
      ) {
      Ok(observed) =>
        if !@node_journal.is_true(observed) {
          return Err(pending)
        }
      Err(cause) => return Err(cause)
    }
  }
  Ok(())
}

///|
async fn close_managed_compute_runs(
  record : NodeManagedComputeOriginal,
  ports : NodeManagedComputeShutdownPorts,
) -> Result[Unit, @node_journal.HostError] {
  // Start the second pass only after capture frames settle. The cursor
  // stays on the live set across awaits, including deletion of a finished Run.
  let cursor = managed_compute_cursor(record)
  let pending = node_publication_coded_error(
    "InstalledContentPhysicalCleanupPending",
  )
  while true {
    let step = cursor.next()
    if step.done() {
      break
    }
    let run = step.run()
    if run.kind() == "effect-capture-recovery" {
      continue
    }
    let content = run.field("contentCleanup")
    if !content.missing() {
      let closed = @node_journal.await_value(
        () => (ports.close_content)(content),
        cause => cause,
        pending,
      )
      match closed {
        Err(cause) => return Err(cause)
        Ok(observed) => {
          guard @node_journal.is_true(observed) else { return Err(pending) }
          match @node_journal.attempt(() => (ports.content_pending)(content)) {
            Ok(false) => ()
            Ok(true) => return Err(pending)
            Err(cause) => return Err(cause)
          }
        }
      }
    }
    if @node_journal.attempt(() => {
        if !run.field("finishRetirement").missing() {
          (ports.finish_retirement)(run)
        } else if !run.closed() {
          let kind = run.kind()
          if kind == "model-plan" ||
            kind == "serialization-plan" ||
            kind == "keyed-content-plan" ||
            (
              kind == "effect-plan" &&
              (
                run.field("preparationFunded").truthy() ||
                !run.field("requestInput").missing()
              )
            ) {
            (ports.retire_plan)(run.field("prepared"))
          } else {
            (ports.finish_scope)(run)
            let value = run.field("value")
            if !value.missing() {
              (ports.retire_value)(run, value)
            } else {
              let admission = run.field("admission")
              if !admission.missing() {
                (ports.cleanup_admission)(run, admission)
              }
            }
            run.mark_closed()
          }
        }
      })
      is Err(cause) {
      return Err(cause)
    }
  }
  Ok(())
}

///|
#export_name("clientNodeCloseManagedRunInventory")
pub fn client_node_close_managed_run_inventory(
  record : NodeManagedComputeOriginal,
  ports : NodeManagedComputeShutdownPorts,
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    match close_managed_compute_capture_frames(record, ports) {
      Ok(_) => close_managed_compute_runs(record, ports)
      Err(cause) => Err(cause)
    }
  })
}

///|
pub(all) struct NodeManagedComputeRetirementOriginal {
  model : Bool
  content : Bool
  mock_source : Bool
  effect : Bool
  model_original : NodeManagedComputeOriginal
  effect_value : NodeManagedComputeOriginal
  effect_request : NodeManagedComputeOriginal
  effect_original : NodeManagedComputeOriginal
  effect_plan : NodeManagedComputeOriginal
}

///|
extern "js" fn NodeManagedComputeOriginal::write_flag(
  self : Self,
  key : String,
  value : Bool,
) -> Unit = "(target, key, value) => { target[key] = value; }"

///|
extern "js" fn managed_compute_retirement_finally(
  retire : () -> NodeManagedComputeOriginal,
  finish : () -> Unit,
) -> NodeManagedComputeOriginal = "(retire, finish) => { try { return retire(); } finally { finish(); } }"

///|
fn NodeManagedComputeRetirementOriginal::mark(
  self : Self,
  run : NodeManagedComputeOriginal,
  active : Bool,
) -> Unit {
  if self.model {
    run.write_flag("retiringModel", active)
  }
  if self.content {
    run.write_flag("retiringContent", active)
  }
  if self.mock_source {
    run.write_flag("retiringMockSources", active)
  }
  if self.effect {
    run.write_flag("retiringEffect", active)
  }
}

///|
#export_name("clientNodeRetireManagedComputeWithInventory")
pub fn client_node_retire_managed_compute_with_inventory(
  record : NodeManagedComputeOriginal,
  runtime : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  retire : (
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
    NodeManagedComputeRetirementOriginal,
  ) -> NodeManagedComputeOriginal,
) -> NodeManagedComputeOriginal {
  let runs = record.field("computeRuns")
  let live = record.field("computeLiveRuns")
  if runs.nullish() {
    return managed_compute_undefined()
  }
  let run = runs.lookup(prepared)
  if run.missing() {
    return managed_compute_undefined()
  }
  guard run.field("prepared").same(prepared) &&
    run.field("runtime").same(runtime) else {
    return managed_compute_refusal("ForeignInstalledComputeRun")
  }
  let kind = run.kind()
  let content = kind == "serialization-plan" ||
    kind == "keyed-content-plan" ||
    (kind == "model-plan" && !run.field("contentPreparation").missing())
  let model = kind == "model-plan"
  let model_original = run.field("model")
  let mock_source = !run.field("mockSourceReads").missing()
  let effect = kind == "effect-plan"
  let original = {
    model,
    content,
    mock_source,
    effect,
    model_original,
    effect_value: run.field("value"),
    effect_request: run.field("request"),
    effect_original: run.field("original"),
    effect_plan: run.field("operationPlan"),
  }
  // Check every existing reentry guard before changing any marker.
  if model && run.field("retiringModel").truthy() {
    return managed_compute_refusal("InstalledModelCleanupPending")
  }
  if content && run.field("retiringContent").truthy() {
    return managed_compute_refusal("InstalledContentRunCleanupPending")
  }
  if mock_source && run.field("retiringMockSources").truthy() {
    return managed_compute_refusal("InstalledMockSourceCleanupPending")
  }
  if effect && run.field("retiringEffect").truthy() {
    return managed_compute_refusal("InstalledEffectRunCleanupPending")
  }
  original.mark(run, true)
  managed_compute_retirement_finally(() => retire(run, runs, live, original), () => {
    original.mark(run, false)
  })
}

///|
extern "js" fn managed_compute_undefined() -> NodeManagedComputeOriginal = "() => undefined"

///|
extern "js" fn NodeManagedComputeOriginal::drop(
  self : Self,
  key : Self,
) -> Unit = "(index, key) => { index.delete(key); }"

///|
extern "js" fn NodeManagedComputeOriginal::clear_fields(self : Self) -> Unit =
  #|record => { for (const key of Object.keys(record)) record[key] = undefined; }

///|
pub(all) struct NodeUnfundedManagedComputeRetirementPorts {
  finish_scope : () -> Unit
  retire_value : (NodeManagedComputeOriginal) -> Unit
  cleanup_admission : (NodeManagedComputeOriginal) -> Unit
  retire_original : (NodeManagedComputeOriginal) -> Unit
}

///|
#export_name("clientNodeRetireUnfundedManagedCompute")
pub fn client_node_retire_unfunded_managed_compute(
  record : NodeManagedComputeOriginal,
  prepared : NodeManagedComputeOriginal,
  run : NodeManagedComputeOriginal,
  ports : NodeUnfundedManagedComputeRetirementPorts,
) -> Unit {
  (ports.finish_scope)()
  let value = run.field("value")
  if !value.missing() {
    (ports.retire_value)(value)
  } else {
    let admission = run.field("admission")
    if !admission.missing() {
      (ports.cleanup_admission)(admission)
    }
  }
  // A failed same-Request constructor still has an initial parent owned by
  // the original producer/input cleanup, independent of this unadopted Run.
  let original = run.field("original")
  if !original.missing() &&
    !(run.kind() == "effect-plan" &&
    !run.field("requestInput").missing() &&
    run.field("value").missing()) {
    (ports.retire_original)(original)
  }
  run.write_flag("closed", true)
  record.field("computeRuns").drop(prepared)
  record.field("computeLiveRuns").drop(run)
  run.clear_fields()
}

///|
pub(all) struct NodeManagedComputePreparationCleanupPorts {
  retire_explanation : () -> Unit
  cleanup_serialization : (
    NodeManagedComputeOriginal,
    NodeManagedComputeOriginal,
  ) -> NodeManagedComputeOriginal
}

///|
#export_name("clientNodeCleanupManagedComputePreparation")
pub fn client_node_cleanup_managed_compute_preparation(
  run : NodeManagedComputeOriginal,
  ports : NodeManagedComputePreparationCleanupPorts,
) -> Unit {
  // The explanation holds its admission loan independently of the handler.
  (ports.retire_explanation)()
  let kind = run.kind()
  if (
      kind == "serialization-plan" ||
      (kind == "model-plan" && !run.field("serialization").missing())
    ) &&
    !run.field("serializationCleaned").truthy() {
    let cleaned = (ports.cleanup_serialization)(
      run.field("value"),
      run.field("serialization"),
    )
    guard @node_journal.is_true(cleaned) else {
      ignore(managed_compute_refusal("InstalledContentRunCleanupPending"))
      return
    }
    // Keep this original prefix's ACK before retiring its parent can fail.
    run.write_flag("serializationCleaned", true)
  }
}
