///|
// The port receives a detached copy of the exact checked subject. Only the
// original inventory and index held by Core can admit the callback response.
extern "js" fn invoke_installed_request_policy(
  callback : InstalledLocalOptions,
  wire : String,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[InstalledLocalOptions] =
  #| async (callback, wire, signal) => {
  #|   signal?.throwIfAborted();
  #|   const value = await callback(JSON.parse(wire), {signal});
  #|   signal?.throwIfAborted();
  #|   return value;
  #| }

///|
extern "js" fn installed_request_policy_declined(
  value : InstalledLocalOptions,
) -> Bool = "value => value === undefined"

///|
async fn installed_request_policy_answer(
  callback : InstalledLocalOptions,
  wire : String,
  signal : @js_async.AbortSignal?,
) -> Result[String?, Unit] noraise {
  let answer = invoke_installed_request_policy(
    callback,
    wire,
    signal.unwrap_or_else(no_request_policy_signal),
  ).wait() catch {
    _ => return Err(())
  }
  if installed_request_policy_declined(answer) {
    return Ok(None)
  }
  let cid = installed_local_option_text(answer)
  if cid.is_empty() {
    return Err(())
  }
  Ok(Some(cid))
}

///|
extern "js" fn no_request_policy_signal() -> @js_async.AbortSignal = "() => undefined"
