///|
pub(all) struct SourceReadHostPorts {
  encode : (TargetReadHostValue) -> String
  refusal : (String) -> TargetReadHostValue
  selection_changed : () -> TargetReadHostValue
  denied : (TargetReadHostValue) -> TargetReadHostValue
  approval_facts : (TargetReadHostValue) -> TargetReadHostValue
  record_approval : (TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue
  installation_binding_valid : (TargetReadHostValue) -> Bool
  checked : (TargetReadHostValue) -> TargetReadHostValue
}

///|
extern "js" fn TargetReadHostValue::identical(
  self : Self,
  other : Self,
) -> Bool = "(value, other) => value === other"

///|
extern "js" fn TargetReadHostValue::array(self : Self) -> Bool = "value => Array.isArray(value)"

///|
extern "js" fn TargetReadHostValue::string(self : Self) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn TargetReadHostValue::safe_integer(self : Self) -> Bool = "value => Number.isSafeInteger(value)"

///|
extern "js" fn TargetReadHostValue::length(self : Self) -> Int32 = "value => value.length"

///|
extern "js" fn TargetReadHostValue::has_own(self : Self, name : String) -> Bool = "(value, name) => Object.hasOwn(value, name)"

///|
extern "js" fn source_read_this_object(
  value : TargetReadHostValue,
) -> TargetReadHostValue = "value => Object.freeze(value)"

///|
extern "js" fn source_read_object(
  fields : FixedArray[(String, TargetReadHostValue)],
) -> TargetReadHostValue =
  #|fields => Object.fromEntries(fields.map(({_0, _1}) => [_0, _1]))

///|
extern "js" fn source_read_values(
  values : FixedArray[TargetReadHostValue],
) -> TargetReadHostValue = "values => values"

///|
extern "js" fn source_read_null() -> TargetReadHostValue = "() => null"

///|
extern "js" fn source_read_bool(value : Bool) -> TargetReadHostValue = "value => value"

///|
extern "js" fn source_read_task_key(value : TargetReadHostValue) -> String =
  #|value => typeof value + ':' + String(value)

///|
extern "js" fn source_read_shaped_source(
  prepared : TargetReadHostValue,
) -> TargetReadHostValue =
  #|prepared => ({...prepared.occurrence, checkedSource: prepared.checkedSource,
  #|  readTuple: prepared.readTuple, physicalBinding: prepared.physicalBinding,
  #|  physicalPolicy: prepared.physicalPolicy})

///|
extern "js" fn source_read_installation(
  scope : TargetReadHostValue,
  binding : TargetReadHostValue,
) -> TargetReadHostValue = "(scope, installationBinding) => ({...scope, installationBinding})"

///|
extern "js" fn source_read_binding_input(
  original : TargetReadHostValue,
  occurrence : TargetReadHostValue,
) -> TargetReadHostValue = "(original, occurrence) => ({...original, occurrence})"

///|
extern "js" fn source_read_continuation_journal(
  journal : TargetReadHostValue,
  persist : (TargetReadHostValue) -> TargetReadHostValue,
) -> TargetReadHostValue =
  #|(journal, persistCheckpoint) => ({...journal, persistCheckpoint,
  #|  submitResolution: item => journal.submitResolution(item)})

///|
extern "js" fn source_read_checkpoint_wrapper(
  checkpoint : TargetReadHostValue,
) -> TargetReadHostValue = "checkpoint => ({checkpoint})"

///|
extern "js" fn source_read_resume_option(
  checkpoint_cid : TargetReadHostValue,
  claim : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(checkpointCid, claim) => ({resumption: {claim: {checkpointCid, claim}}})

///|
extern "js" fn source_read_access(
  base : TargetReadHostValue,
  assert_current : () -> Unit,
  authorize : (TargetReadHostValue, TargetReadHostValue, TargetReadHostValue) -> @js_async.Promise[
    TargetReadHostValue,
  ],
) -> TargetReadHostValue =
  #|(base, assertCurrent, authorize) => Object.freeze({...base, assertCurrent,
  #|  authorization: Object.freeze({...base.authorization, authorize})})

///|
extern "js" fn source_read_approved_decision(
  decision : TargetReadHostValue,
  boundary : TargetReadHostValue,
  tuple : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(decision, boundary, tuple) => Object.freeze({...decision, boundary, tuple: Object.freeze({...tuple})})

///|
extern "js" fn source_read_gate_input(
  run_id : String,
  run_definition_cid : String,
  unit_id : String,
  occurrence : TargetReadHostValue,
  declared_results : TargetReadHostValue,
  before_defer : () -> @js_async.Promise[TargetReadHostValue],
  continuation : () -> @js_async.Promise[TargetReadHostValue],
  journal : TargetReadHostValue,
) -> TargetReadHostValue =
  #|(runId, runDefinitionCid, unitId, occurrence, declaredResults, beforeDefer, continuation, journalPort) =>
  #|  ({runId, runDefinitionCid, unitId, occurrence, declaredResults, beforeDefer, continuation,
  #|    ...(journalPort === undefined ? {} : {journalPort})})

///|
extern "js" fn source_read_field(
  receiver : TargetReadHostValue,
  name : String,
  value : TargetReadHostValue,
) -> Unit = "(receiver, name, value) => { receiver[name] = value; }"

///|
extern "js" fn source_read_exact_original_input(
  value : TargetReadHostValue,
) -> Bool =
  #|value => value !== null && !Array.isArray(value) &&
  #|  Object.keys(value).sort().join(',') === 'rows,rows_cid,schema_cid,version'

///|
extern "js" fn source_read_utf8(value : TargetReadHostValue) -> String = "value => value.toString('utf8')"

///|
extern "js" fn source_read_byte_count(wire : String) -> Int32 = "wire => Buffer.byteLength(wire)"

///|
extern "js" fn source_read_legacy_input(
  schema : TargetReadHostValue,
  rows_cid : TargetReadHostValue,
  rows : TargetReadHostValue,
) -> TargetReadHostValue = "(schema, cid, rows) => ({_0: schema, _1: cid, _2: rows})"

///|
extern "js" fn source_read_restored_capture(
  source : () -> TargetReadHostValue,
  original_read : () -> TargetReadHostValue,
  close : () -> @js_async.Promise[TargetReadHostValue],
) -> TargetReadHostValue =
  #|(source, originalRead, close) => ({source, originalRead, close})

///|
extern "js" fn source_read_capture_original_input(
  capture : TargetReadHostValue,
  read : (TargetReadHostValue) -> TargetReadHostValue,
) -> Unit =
  #|(capture, read) => { capture.originalCapturedInput = function () { return read(this); }; }

///|
extern "js" fn source_read_enters(enter : () -> Unit) -> TargetReadHostValue = "enter => enter"

///|
extern "js" fn source_read_owner_value(
  restoring_model : Bool,
  journal : TargetReadHostValue,
  access_for : (TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue,
  prepared : (TargetReadHostValue) -> @js_async.Promise[TargetReadHostValue],
  before_read : (TargetReadHostValue) -> @js_async.Promise[TargetReadHostValue],
  restore : (TargetReadHostValue, TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue,
  captured : (
    TargetReadHostValue,
    TargetReadHostValue,
    TargetReadHostValue,
    TargetReadHostValue,
    TargetReadHostValue,
    TargetReadHostValue,
  ) -> @js_async.Promise[TargetReadHostValue],
  retain_all : () -> @js_async.Promise[TargetReadHostValue],
  times : () -> TargetReadHostValue,
  close : () -> @js_async.Promise[TargetReadHostValue],
) -> TargetReadHostValue =
  #|(restoringModel, nextJournal, accessFor, prepared, beforeRead, restore, captured, retainAll, times, close) =>
  #| Object.freeze({restoringModel, nextJournal, accessFor, prepared, beforeRead, restore, captured, retainAll, times, close})

///|
extern "js" fn source_read_availability(
  call : () -> Bool,
) -> TargetReadHostValue = "call => call"

///|
extern "js" fn source_read_async_operation(
  call : () -> @js_async.Promise[TargetReadHostValue],
) -> TargetReadHostValue = "call => call"

///|
extern "js" fn source_read_capture_retain(
  capture : TargetReadHostValue,
  retain : (TargetReadHostValue, TargetReadHostValue) -> TargetReadHostValue,
) -> Unit = "(capture, retain) => { capture.retainTask = retain; }"

///|
extern "js" fn source_read_bound_method(
  receiver : TargetReadHostValue,
  name : String,
) -> TargetReadHostValue = "(receiver, method) => receiver[method].bind(receiver)"
