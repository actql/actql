///|
#external
pub type HostError

///|
extern "js" fn invoke(
  action : () -> Unit,
  refused : (HostError) -> Unit,
) -> Unit =
  #|(action, refused) => {
  #|  try { action(); } catch (cause) { refused(cause); }
  #|}

///|
pub fn[T] attempt(action : () -> T) -> Result[T, HostError] {
  let result = Ref(None)
  invoke(() => result.val = Some(Ok(action())), cause => {
    result.val = Some(Err(cause))
  })
  result.val.unwrap()
}

///|
pub async fn[T, Issue] await_host(
  action : ((T) -> Unit, (HostError) -> Unit) -> @js_async.Promise[Unit],
  refused : (HostError) -> Issue,
  unavailable : Issue,
) -> Result[T, Issue] {
  let result = Ref(Err(unavailable))
  action(value => result.val = Ok(value), cause => {
    result.val = Err(refused(cause))
  }).wait() catch {
    _ => return Err(unavailable)
  }
  result.val
}

///|
#external
priv type HostValue

///|
/// The JS boundary only transports the Promise's original settlement. Keep
/// type erasure private to the bridge and restore the value at its caller.
fn[T] erase_host_promise(
  promise : @js_async.Promise[T],
) -> @js_async.Promise[HostValue] = "%identity"

///|
fn[T] restore_host_value(value : HostValue) -> T = "%identity"

///|
extern "js" fn invoke_async(
  action : () -> @js_async.Promise[HostValue],
  done : (HostValue) -> Unit,
  refused : (HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, done, refused) => {
  #|  let value;
  #|  try { value = await action(); } catch (cause) { refused(cause); return; }
  #|  done(value);
  #|}

///|
async fn[T, Issue] await_value(
  action : () -> @js_async.Promise[T],
  refused : (HostError) -> Issue,
  unavailable : Issue,
) -> Result[T, Issue] {
  await_host(
    (done, reject) => {
      invoke_async(
        () => erase_host_promise(action()),
        value => done(restore_host_value(value)),
        reject,
      )
    },
    refused,
    unavailable,
  )
}

///|
pub async fn[Issue] await_action(
  action : () -> @js_async.Promise[Unit],
  refused : (HostError) -> Issue,
  unavailable : Issue,
) -> Result[Unit, Issue] {
  await_value(action, refused, unavailable).map(_ => ())
}

///|
pub extern "js" fn coded_error(code : String) -> HostError = "(code) => Object.assign(new Error(code), {code})"

///|
pub extern "js" fn abort_write(cause : HostError) -> Unit = "(cause) => { throw cause; }"
