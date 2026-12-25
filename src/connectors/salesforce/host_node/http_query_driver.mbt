///|
#external
type JsQueryHttpValue

///|
extern "js" fn invoke_query_port(
  action : () -> Unit,
  refused : (JsQueryHttpValue) -> Unit,
) -> Unit =
  #|(action, refused) => {
  #|  try { action(); } catch (error) { refused(error); }
  #|}

///|
fn[T] query_port_call(action : () -> T) -> Result[T, JsQueryHttpValue] {
  let result = Ref(None)
  invoke_query_port(() => result.val = Some(Ok(action())), error => {
    result.val = Some(Err(error))
  })
  result.val.unwrap()
}

///|
extern "js" fn invoke_query_promise(
  action : () -> @js_async.Promise[JsQueryHttpValue],
  resolve : (JsQueryHttpValue) -> Unit,
  reject : (JsQueryHttpValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, resolve, reject) => Promise.resolve().then(action).then(resolve, reject)

///|
async fn await_query_port(
  action : () -> @js_async.Promise[JsQueryHttpValue],
) -> Result[JsQueryHttpValue, JsQueryHttpValue] {
  let result = Ref(Err(query_drive_error("SalesforceQueryInterrupted")))
  invoke_query_promise(action, value => result.val = Ok(value), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn query_drive_error(code : String) -> JsQueryHttpValue = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn query_drive_failed(error : JsQueryHttpValue) -> JsQueryHttpValue =
  #|cause => ({ok: false, cause})
