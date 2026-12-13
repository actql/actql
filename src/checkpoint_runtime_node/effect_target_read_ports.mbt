///|
#external
pub type TargetReadHostValue

///|
pub(all) struct TargetReadHostPorts {
  encode : (TargetReadHostValue) -> String
  bindInventory : (TargetReadHostValue) -> TargetReadHostValue
  continuationVersion : String
  refusal : (String) -> TargetReadHostValue
  isRefusal : (TargetReadHostValue) -> Bool
  rememberRefusal : (TargetReadHostValue) -> Unit
  denied : (TargetReadHostValue) -> TargetReadHostValue
  recordApproval : (TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue
  resumeJournal : (TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue
}

///|
priv suberror TargetReadHostFailure {
  TargetReadFailed(TargetReadHostValue)
}

///|
extern "js" fn TargetReadHostValue::field(self : Self, name : String) -> Self = "(value, name) => value?.[name]"

///|
extern "js" fn TargetReadHostValue::text(self : Self) -> String = "value => value"

///|
extern "js" fn TargetReadHostValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn TargetReadHostValue::nullish(self : Self) -> Bool = "value => value === null || value === undefined"

///|
extern "js" fn TargetReadHostValue::is_true(self : Self) -> Bool = "value => value === true"

///|
extern "js" fn TargetReadHostValue::is_false(self : Self) -> Bool = "value => value === false"

///|
extern "js" fn TargetReadHostValue::truthy(self : Self) -> Bool = "value => !!value"

///|
extern "js" fn TargetReadHostValue::callable(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn TargetReadHostValue::index(self : Self) -> Int32 = "value => Number.isSafeInteger(value) && value >= 0 && value <= 0x7fffffff ? value : -1"

///|
extern "js" fn TargetReadHostValue::values(self : Self) -> FixedArray[Self] = "value => value"

///|
extern "js" fn TargetReadHostValue::call(
  self : Self,
  args : FixedArray[Self],
) -> Self = "(operation, args) => operation(...args)"

///|
extern "js" fn TargetReadHostValue::invoke(
  self : Self,
  name : String,
  args : FixedArray[Self],
) -> Self = "(receiver, name, args) => receiver[name](...args)"

///|
extern "js" fn target_read_string(text : String) -> TargetReadHostValue = "text => text"

///|
extern "js" fn target_read_int(index : Int32) -> TargetReadHostValue = "index => index"

///|
extern "js" fn target_read_indices(
  indices : FixedArray[Int32],
) -> TargetReadHostValue = "indices => indices"

///|
extern "js" fn target_read_undefined() -> TargetReadHostValue = "() => undefined"

///|
extern "js" fn target_read_parse(wire : String) -> TargetReadHostValue = "wire => JSON.parse(wire)"

///|
extern "js" fn target_read_ignore_async(value : TargetReadHostValue) -> Unit = "value => { void Promise.resolve(value).catch(() => {}); }"

///|
extern "js" fn target_read_try(
  call : () -> TargetReadHostValue,
) -> TargetReadHostValue = "call => { try { return [true, call()]; } catch (cause) { return [false, cause]; } }"

///|
extern "js" fn target_read_settle(
  call : () -> TargetReadHostValue,
) -> @js_async.Promise[TargetReadHostValue] = "async call => { try { return [true, await call()]; } catch (cause) { return [false, cause]; } }"

///|
fn[T] target_read_erase(value : T) -> TargetReadHostValue = "%identity"

///|
fn[T] target_read_restore(value : TargetReadHostValue) -> T = "%identity"

///|
fn[T] target_read_result(
  value : TargetReadHostValue,
) -> T raise TargetReadHostFailure {
  let fields = value.values()
  if fields[0].is_true() {
    target_read_restore(fields[1])
  } else {
    raise TargetReadFailed(fields[1])
  }
}

///|
fn[T] target_read_attempt(call : () -> T) -> T raise TargetReadHostFailure {
  target_read_result(target_read_try(() => target_read_erase(call())))
}

///|
async fn target_read_await(
  call : () -> TargetReadHostValue,
) -> TargetReadHostValue {
  target_read_result(target_read_settle(call).wait())
}

///|
extern "js" fn target_read_throw(
  cause : TargetReadHostValue,
) -> TargetReadHostValue = "cause => { throw cause; }"

///|
extern "js" fn target_read_reject(
  cause : TargetReadHostValue,
) -> TargetReadHostValue = "cause => Promise.reject(cause)"

///|
fn[T] target_read_sync(call : () -> T raise TargetReadHostFailure) -> T {
  call() catch {
    TargetReadFailed(cause) => target_read_restore(target_read_throw(cause))
  }
}

///|
fn target_read_async(
  call : async () -> TargetReadHostValue,
) -> @js_async.Promise[TargetReadHostValue] {
  @js_async.Promise::from_async(() => {
    call() catch {
      TargetReadFailed(cause) => target_read_reject(cause)
      other => raise other
    }
  })
}

///|
extern "js" fn target_read_opening(
  options : TargetReadHostValue,
  inventory_cid : String,
  target : TargetReadHostValue,
  continuation : () -> String,
  before_defer : () -> Unit,
  journal : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(options, inventoryCid, target, continuation, beforeDefer, journalPort) => ({
  #|  runId: options.runId, runDefinitionCid: options.runDefinitionCid, unitId: options.unitId,
  #|  declaredResults: options.declaredResults, inventoryCid, target, continuation, beforeDefer,
  #|  ...(options.effectTargetAuthority === undefined ? {} : {effectTargetAuthority: options.effectTargetAuthority}),
  #|  ...(journalPort === undefined ? {} : {journalPort}),
  #|})

///|
extern "js" fn target_read_signal_option(
  signal : TargetReadHostValue,
) -> TargetReadHostValue = "signal => ({signal})"

///|
extern "js" fn target_read_resume_option(
  signal : TargetReadHostValue,
  checkpoint : String,
  claim : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(signal, checkpointCid, claim) => ({signal, resumption: {claim: {checkpointCid, claim}}})

///|
extern "js" fn target_read_checkpoint_view(
  view : TargetReadHostValue,
) -> TargetReadHostValue =
  #|view => ({checkpoint_cid: view.checkpointCid, scope_cid: view.requiredArtifact?.cid,
  #|  unit_id: view.subject?.unit_id, approved: view.closure === 'resolved'})

///|
extern "js" fn target_read_binding_value(
  submission : TargetReadHostValue,
  inventory_cid : String,
  targets : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(submission, inventory_cid, targets) => ({
  #|  version: 'actql-effect-target-read-binding/0.1', submission, inventory_cid, targets,
  #|})

///|
extern "js" fn target_read_continuation_value(
  version : String,
  run_definition_cid : String,
  unit_id : String,
  submission : TargetReadHostValue,
  inventory_cid : String,
  targets : TargetReadHostValue,
  pending_target : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(version, run_definition_cid, unit_id, submission, inventory_cid, targets, pending_target) =>
  #|  ({version, run_definition_cid, unit_id, submission, inventory_cid, targets, pending_target})

///|
extern "js" fn target_read_ready() -> TargetReadHostValue = "() => ({status: 'ready'})"

///|
extern "js" fn target_read_waiting(
  checkpoint : TargetReadHostValue,
) -> TargetReadHostValue = "checkpoint => ({status: 'waiting_checkpoint', checkpoint})"

///|
extern "js" fn target_read_dispatch() -> TargetReadHostValue = "() => ({action: 'dispatch'})"

///|
extern "js" fn target_read_approved_decision(
  decision : TargetReadHostValue,
  basis : TargetReadHostValue,
  tuple : TargetReadHostValue,
  principal : String,
  subjectCid : String,
) -> TargetReadHostValue =
  #|(decision, basis, tuple, principal, subjectCid) => Object.freeze({...decision,
  #|  action: 'dispatch', basis, reason: undefined, boundary: 'acquisition',
  #|  tuple: Object.freeze({...tuple, principal}), subjectCid})

///|
extern "js" fn target_read_approval_facts(
  principalId : String,
  runDefinitionCid : String,
  gate : TargetReadHostValue,
  inventoryCid : String,
  checkpointCid : TargetReadHostValue,
  target : TargetReadHostValue,
  assertCurrent : () -> Unit,
  enter : () -> Unit,
) -> TargetReadHostValue =
  #|(principalId, runDefinitionCid, gate, inventoryCid, checkpointCid, target, assertCurrent, enter) =>
  #|  ({kind: 'effect_target', principalId, runDefinitionCid,
  #|    configurationCid: gate.configurationCid, contextCid: gate.contextCid, inventoryCid,
  #|    checkpointCid, readTuple: target.readTuple, physicalBindings: target.physicalBindings,
  #|    assertCurrent, enter})

///|
extern "js" fn target_read_cleanup_failure(
  error : TargetReadHostValue,
) -> TargetReadHostValue =
  #|error => {
  #|  const attachable = error !== null && typeof error === 'object' &&
  #|    Object.isExtensible(error) && ['cleanupHandle', 'cleanupPending'].every(key => {
  #|      const descriptor = Object.getOwnPropertyDescriptor(error, key);
  #|      return descriptor === undefined || descriptor.writable === true;
  #|    });
  #|  return attachable ? error
  #|    : Object.assign(new Error('EffectTargetReadCleanupPending', {cause: error}),
  #|      {code: error?.code ?? 'EffectTargetReadCleanupPending', primaryFailure: error});
  #|}

///|
extern "js" fn target_read_cleanup_status(
  pending : Bool,
  errors : FixedArray[TargetReadHostValue],
) -> TargetReadHostValue =
  #|(pending, errors) => Object.freeze({pending, errors: Object.freeze(errors)})

///|
extern "js" fn target_read_attach_cleanup(
  failure : TargetReadHostValue,
  status : () -> TargetReadHostValue,
  retry : () -> @js_async.Promise[TargetReadHostValue],
) -> Unit =
  #|(failure, status, retry) => {
  #|  const handle = Object.freeze({status, retry});
  #|  Object.defineProperties(failure, {
  #|    cleanupHandle: {value: handle, writable: true},
  #|    cleanupPending: {value: true, writable: true},
  #|  });
  #|}

///|
extern "js" fn target_read_update_pending(
  failure : TargetReadHostValue,
  pending : Bool,
) -> Unit = "(failure, pending) => { failure.cleanupPending = pending; }"

///|
extern "js" fn target_read_missing_cleanup_error() -> TargetReadHostValue = "() => new Error('EffectTargetReadCleanupOwnerMissing')"

///|
extern "js" fn target_read_owner_value(
  inventoryCid : String,
  captureBinding : () -> TargetReadHostValue,
  enterComputation : () -> Unit,
  prepare : () -> @js_async.Promise[TargetReadHostValue],
  authorize : (TargetReadHostValue, TargetReadHostValue) -> @js_async.Promise[
    TargetReadHostValue,
  ],
  close : () -> Bool,
  cleanupPending : () -> Bool,
) -> TargetReadHostValue =
  #|(inventoryCid, captureBinding, enterComputation, prepare, authorize, close, cleanupPending) =>
  #|  Object.freeze({inventoryCid, captureBinding, enterComputation, prepare, authorize,
  #|    close, cleanup: close, cleanupPending})
