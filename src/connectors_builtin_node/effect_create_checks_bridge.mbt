///|
#external
pub type JsEffectCreateCheckValue

///|
extern "js" fn settle_effect_create_check(
  call : () -> @js_async.Promise[JsEffectCreateCheckValue],
  fulfilled : (JsEffectCreateCheckValue) -> Unit,
  rejected : (JsEffectCreateCheckValue) -> Unit,
) -> @js_async.Promise[Unit] = "(call, fulfilled, rejected) => Promise.resolve().then(call).then(fulfilled, rejected)"

///|
extern "js" fn effect_create_check_invalid_plan() -> JsEffectCreateCheckValue =
  #|() => Object.assign(new Error('InstalledEffectPhysicalPlanUnavailable'),
  #|  {code: 'InstalledEffectPhysicalPlanUnavailable'})

///|
extern "js" fn effect_create_check_reject(
  cause : JsEffectCreateCheckValue,
) -> JsEffectCreateCheckValue = "(cause) => Promise.reject(cause)"

///|
extern "js" fn effect_create_check_complete() -> JsEffectCreateCheckValue = "() => undefined"

///|
async fn await_effect_create_check(
  call : () -> @js_async.Promise[JsEffectCreateCheckValue],
) -> Result[JsEffectCreateCheckValue, JsEffectCreateCheckValue] noraise {
  let outcome = Ref(None)
  settle_effect_create_check(call, value => outcome.val = Some(Ok(value)), cause => {
    outcome.val = Some(Err(cause))
  }).wait() catch {
    _ => return Err(effect_create_check_invalid_plan())
  }
  match outcome.val {
    Some(result) => result
    None => Err(effect_create_check_invalid_plan())
  }
}

///|
#export_name("clientReadEffectCreateChecks")
pub fn client_read_effect_create_checks(
  kind : String,
  declared : Bool,
  managed : Bool,
  physical_available : Bool,
  stage : String,
  rows : Int32,
  grant_limit : Int32,
  authorize : () -> @js_async.Promise[JsEffectCreateCheckValue],
  issue : (JsEffectCreateCheckValue, Int32) -> @js_async.Promise[
    JsEffectCreateCheckValue,
  ],
  read : (JsEffectCreateCheckValue, String, Int32) -> @js_async.Promise[
    JsEffectCreateCheckValue,
  ],
) -> @js_async.Promise[JsEffectCreateCheckValue] {
  @js_async.Promise::from_async(() => {
    match
      @effect.read_effect_create_checks(
        kind,
        declared,
        managed,
        physical_available,
        stage,
        rows,
        grant_limit,
        async fn() -> Result[JsEffectCreateCheckValue, JsEffectCreateCheckValue] noraise {
          await_effect_create_check(authorize)
        },
        async fn(
          decision,
          uses,
        ) -> Result[JsEffectCreateCheckValue, JsEffectCreateCheckValue] noraise {
          await_effect_create_check(() => issue(decision, uses))
        },
        async fn(
          grant,
          phase,
          index,
        ) -> Result[Unit, JsEffectCreateCheckValue] noraise {
          await_effect_create_check(() => {
            read(grant, phase.unwrap_or(""), index)
          }).map(fn(_) { () })
        },
        effect_create_check_invalid_plan,
      ) {
      Ok(_) => effect_create_check_complete()
      Err(cause) => effect_create_check_reject(cause)
    }
  })
}
