///|
#external
pub type JsDeliveryValue

///|
priv suberror JsDeliveryRefusal {
  JsDeliveryRefusal(JsDeliveryValue)
}

///|
fn[T] delivery_value(value : T) -> JsDeliveryValue = "%identity"

///|
fn[T] delivery_cast(value : JsDeliveryValue) -> T = "%identity"

///|
extern "js" fn delivery_call(
  action : () -> JsDeliveryValue,
  returned : (JsDeliveryValue) -> Unit,
  failed : (JsDeliveryValue) -> Unit,
) -> Unit =
  #|(action, returned, failed) => {
  #|  let value;
  #|  try { value = action(); } catch (cause) { failed(cause); return; }
  #|  returned(value);
  #|}

///|
extern "js" fn delivery_wait(
  action : () -> JsDeliveryValue,
  returned : (JsDeliveryValue) -> Unit,
  failed : (JsDeliveryValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, returned, failed) => {
  #|  let value;
  #|  try { value = await action(); } catch (cause) { failed(cause); return; }
  #|  returned(value);
  #|}

///|
fn[T] delivery_sync(action : () -> T) -> T raise JsDeliveryRefusal {
  let result : Ref[Result[T, JsDeliveryValue]?] = Ref(None)
  delivery_call(
    () => delivery_value(action()),
    value => result.val = Some(Ok(delivery_cast(value))),
    cause => result.val = Some(Err(cause)),
  )
  match result.val.unwrap() {
    Ok(value) => value
    Err(cause) => raise JsDeliveryRefusal(cause)
  }
}

///|
async fn[T] delivery_await(action : () -> @js_async.Promise[T]) -> T {
  let result : Ref[Result[T, JsDeliveryValue]?] = Ref(None)
  delivery_wait(
    () => delivery_value(action()),
    value => result.val = Some(Ok(delivery_cast(value))),
    cause => result.val = Some(Err(cause)),
  ).wait()
  match result.val.unwrap() {
    Ok(value) => value
    Err(cause) => raise JsDeliveryRefusal(cause)
  }
}

///|
fn[T] observe_js_call(action : () -> T) -> Result[T, JsDeliveryValue] {
  Ok(delivery_sync(action)) catch {
    JsDeliveryRefusal(cause) => Err(cause)
  }
}

///|
/// Preserve the original thrown or rejected JavaScript value as an observation.
pub async fn[T] observe_js_operation(
  action : () -> @js_async.Promise[T],
) -> Result[T, JsDeliveryValue] noraise {
  Ok(delivery_await(action)) catch {
    JsDeliveryRefusal(cause) => Err(cause)
    issue => Err(delivery_value(issue))
  }
}

///|
extern "js" fn delivery_internal_error(message : String) -> JsDeliveryValue = "(message) => new Error(message)"
