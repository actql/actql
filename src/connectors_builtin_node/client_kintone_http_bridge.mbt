///|
#external
type JsKintoneHttpValue

///|
extern "js" fn kintone_http_call(
  action : () -> Unit,
  rejected : (JsKintoneHttpValue) -> Unit,
) -> Unit =
  #|(action, rejected) => {
  #|  try { action(); } catch (error) { rejected(error); }
  #|}

///|
fn[T] call_kintone_http_port(action : () -> T) -> Result[T, JsKintoneHttpValue] {
  let result = Ref(None)
  kintone_http_call(() => result.val = Some(Ok(action())), error => {
    result.val = Some(Err(error))
  })
  result.val.unwrap()
}

///|
extern "js" fn settle_kintone_http_port(
  action : () -> @js_async.Promise[Unit],
  fulfilled : () -> Unit,
  rejected : (JsKintoneHttpValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, fulfilled, rejected) => Promise.resolve().then(action).then(fulfilled, rejected)

///|
async fn await_kintone_http_port(
  action : () -> @js_async.Promise[Unit],
) -> Result[Unit, JsKintoneHttpValue] {
  let result = Ref(Err(kintone_http_error("KintoneManagedSequenceClosed")))
  settle_kintone_http_port(action, () => result.val = Ok(()), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn kintone_http_error(code : String) -> JsKintoneHttpValue =
  #|code => Object.assign(new Error(code), {code})

///|
extern "js" fn throw_kintone_http_error(code : String) -> Unit =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn kintone_http_failed(
  cause : JsKintoneHttpValue,
) -> JsKintoneHttpValue =
  #|cause => ({ok: false, cause})

///|
#export_name("clientProgramKintoneRequireHttpReadStatus")
pub fn client_program_require_kintone_http_read_status(
  status : Double,
  code : String,
) -> Unit {
  if !@kintone_host.require_kintone_http_read_status(status) {
    throw_kintone_http_error(code)
  }
}

///|
extern "js" fn kintone_observation_bytes(body : JsKintoneHttpValue) -> Int64 =
  #|body => body instanceof Uint8Array ? BigInt(body.byteLength) : -1n

///|
extern "js" fn throw_kintone_observation_error(code : String) -> Unit =
  #|code => { throw Object.assign(new TypeError(code), {code}); }

///|
extern "js" fn kintone_unclassified_write(
  observation : JsKintoneHttpValue,
  cause : JsKintoneHttpValue,
) -> JsKintoneHttpValue =
  #|(observation, cause) => Object.freeze({kind: 'unclassified-response', observation, cause})

///|
#export_name("clientProgramKintoneRequireBoundedHttpRead")
pub fn client_program_kintone_require_bounded_http_read(
  status : Double,
  body : () -> JsKintoneHttpValue,
  max_bytes : Int32,
  code : String,
) -> JsKintoneHttpValue {
  if !@kintone_host.require_kintone_http_read_status(status) {
    throw_kintone_observation_error(code)
    panic()
  }
  let bytes = body()
  let length = kintone_observation_bytes(bytes)
  if length < 0L ||
    !@credential_io.http_response_fits_limit(length, max_bytes.to_int64()) {
    throw_kintone_observation_error(code)
  }
  bytes
}

///|
#export_name("clientProgramKintoneClassifyHttpWrite")
pub fn client_program_kintone_classify_http_write(
  status : Double,
  observation : JsKintoneHttpValue,
  project : () -> JsKintoneHttpValue,
) -> JsKintoneHttpValue {
  match
    @kintone_host.classify_kintone_http_write(
      status,
      call_kintone_http_port(project),
    ) {
    Classified(value) => value
    Unclassified(cause) | UntypedProviderResponse(cause) =>
      kintone_unclassified_write(observation, cause)
  }
}

///|
extern "js" fn kintone_http_target_wire(
  operation : String,
  verb : String,
  path : String,
  method_override : String?,
) -> JsKintoneHttpValue =
  #|(operation, method, path, override) => Object.freeze({operation, method, path, override})

///|
#export_name("clientProgramKintoneHttpTarget")
pub fn client_program_kintone_http_target(
  operation : String,
  space : String?,
) -> JsKintoneHttpValue {
  guard @kintone_host.kintone_http_route(operation) is Some(route) else {
    throw_kintone_http_error("InvalidKintoneHttpOperation")
    panic()
  }
  let target = @kintone_host.kintone_http_target(route, space)
  kintone_http_target_wire(
    target.operation,
    target.verb.name(),
    target.path,
    target.method_override,
  )
}

///|
#export_name("clientProgramKintoneRequireHttpScope")
pub fn client_program_kintone_require_http_scope(
  operation : String,
  expected_origin : String,
  origin : String?,
  registration : String?,
  actual_operation : String?,
  issue : String,
) -> Unit {
  guard @kintone_host.kintone_http_route(operation) is Some(route) &&
    @kintone_host.kintone_http_scope_matches(
      @kintone_host.kintone_http_target(route, None),
      expected_origin,
      origin,
      registration,
      actual_operation,
    ) else {
    throw_kintone_http_error(issue)
  }
}

///|
#export_name("clientProgramKintoneEffectReadHttpTarget")
pub fn client_program_kintone_effect_read_http_target(
  slot : String,
  space : String?,
) -> JsKintoneHttpValue {
  client_program_kintone_http_target(
    if slot == "target" {
      "kintone:records:target-read"
    } else {
      "kintone:form:read"
    },
    space,
  )
}

///|
#export_name("clientProgramKintoneUpsertHttpTarget")
pub fn client_program_kintone_upsert_http_target(
  branch : String,
  space : String?,
) -> JsKintoneHttpValue {
  let operation = match branch {
    "create" => "kintone:records:create"
    "update" => "kintone:records:update"
    _ => {
      throw_kintone_http_error("ForeignKintoneKeyUpsertExecution")
      panic()
    }
  }
  client_program_kintone_http_target(operation, space)
}

///|
#export_name("clientProgramKintoneOpenFormHttpUses")
pub fn client_program_kintone_open_form_http_uses(
  remaining : Int32,
) -> @kintone_host.FormHttpUses[JsKintoneHttpValue] {
  @kintone_host.FormHttpUses::new(remaining)
}

///|
#export_name("clientProgramKintoneOpenFormHttpOccurrences")
pub fn client_program_kintone_open_form_http_occurrences() -> @kintone_host.FormHttpOccurrences {
  @kintone_host.FormHttpOccurrences::new()
}

///|
extern "js" fn settle_kintone_http_value(
  action : () -> @js_async.Promise[JsKintoneHttpValue],
  fulfilled : (JsKintoneHttpValue) -> Unit,
  rejected : (JsKintoneHttpValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, fulfilled, rejected) => Promise.resolve().then(action).then(fulfilled, rejected)

///|
async fn await_kintone_http_value(
  action : () -> @js_async.Promise[JsKintoneHttpValue],
  failure : String,
) -> Result[JsKintoneHttpValue, JsKintoneHttpValue] {
  let result = Ref(Err(kintone_http_error(failure)))
  settle_kintone_http_value(action, value => result.val = Ok(value), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn kintone_form_use(
  grant : JsKintoneHttpValue,
  use_id : String,
) -> JsKintoneHttpValue =
  #|(grant, useId) => ({ok: true, grant, useId})

///|
#export_name("clientProgramKintoneTakeFormHttpUse")
pub fn client_program_kintone_take_form_http_use(
  uses : @kintone_host.FormHttpUses[JsKintoneHttpValue],
  occurrences : @kintone_host.FormHttpOccurrences,
  dispatch : String,
  max_grant_uses : Int32,
  issue : (Int32) -> @js_async.Promise[JsKintoneHttpValue],
) -> @js_async.Promise[JsKintoneHttpValue] {
  @js_async.Promise::from_async(() => {
    match
      uses.take(max_grant_uses, cap => {
        await_kintone_http_value(() => issue(cap), "KintoneReadOccurrenceLimit")
      }) {
      Err(IssueGrant(error)) => kintone_http_failed(error)
      Err(Exhausted) =>
        kintone_http_failed(kintone_http_error("KintoneReadOccurrenceLimit"))
      Ok(grant) =>
        match occurrences.take(dispatch) {
          Some(use_id) => kintone_form_use(grant, use_id)
          None =>
            kintone_http_failed(
              kintone_http_error("KintoneReadOccurrenceLimit"),
            )
        }
    }
  })
}

///|
extern "js" fn kintone_effect_targets_done(
  rows : FixedArray[JsKintoneHttpValue],
) -> JsKintoneHttpValue =
  #|rows => ({ok: true, rows: Object.freeze(rows)})

///|
#export_name("clientProgramKintoneObserveEffectHttpTargets")
pub fn client_program_kintone_observe_effect_http_targets(
  count : Int32,
  before : (Int32) -> @js_async.Promise[JsKintoneHttpValue],
  target : (Int32) -> @js_async.Promise[JsKintoneHttpValue],
  after : (Int32, JsKintoneHttpValue) -> @js_async.Promise[Unit],
) -> @js_async.Promise[JsKintoneHttpValue] {
  @js_async.Promise::from_async(() => {
    let ports : @kintone_host.EffectHttpReadPorts[
      JsKintoneHttpValue,
      JsKintoneHttpValue,
      JsKintoneHttpValue,
    ] = {
      before: index => {
        await_kintone_http_value(
          () => before(index),
          "KintoneEffectTargetReadFailed",
        )
      },
      target: index => {
        await_kintone_http_value(
          () => target(index),
          "KintoneEffectTargetReadFailed",
        )
      },
      after: (index, form) => await_kintone_http_port(() => after(index, form)),
    }
    match @kintone_host.observe_effect_http_targets(count, ports) {
      Ok(rows) => kintone_effect_targets_done(FixedArray::from_array(rows[:]))
      Err(error) => kintone_http_failed(error)
    }
  })
}
