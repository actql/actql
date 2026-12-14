///|
#external
priv type HookResult

///|
type SendResult = Result[Unit, @journal.HostError]

///|
fn[T] erase_promise(
  value : @js_async.Promise[T],
) -> @js_async.Promise[HookResult] = "%identity"

///|
extern "js" fn settle_hook(
  action : () -> @js_async.Promise[HookResult],
  close : () -> Unit,
  accept : (HookResult) -> Unit,
  refuse : (@journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, close, accept, refuse) => Promise.resolve().then(action).then(
  #|  value => { close(); accept(value); }, error => { close(); refuse(error); })

///|
extern "js" fn physical_send_handle(
  pending : @js_async.Promise[SendResult],
  finish : (SendResult) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(pending, finish) => {
  #|  const send = pending.then(finish);
  #|  void send.catch(() => {});
  #|  return send;
  #|}

///|
pub(all) struct OriginalQueryErrors {
  foreign : String
  attempted : String
  interrupted : String
  unresolved : String
}

///|
/// The journal hook can start its original physical send once. Drain that send
/// even if the hook settles early, giving precedence to the original hook error.
pub async fn[Reply] submit_original_query(
  progress : @query.HttpReadProgress,
  matches : () -> Bool,
  submit : (() -> @js_async.Promise[Unit]) -> @js_async.Promise[Reply],
  send : async () -> Result[Unit, @journal.HostError],
  record_send_failure : (@journal.HostError) -> Unit,
  errors : OriginalQueryErrors,
) -> Result[Unit, @journal.HostError] noraise {
  if !matches() {
    return Err(@journal.coded_error(errors.foreign))
  }
  if !progress.open_original() {
    return Err(@journal.coded_error(errors.attempted))
  }
  let pending : Ref[@js_async.Promise[SendResult]?] = Ref(None)
  let start = fn() {
    if !progress.claim_original() {
      @journal.abort_write(@journal.coded_error(errors.attempted))
    }
    if !matches() {
      @journal.abort_write(@journal.coded_error(errors.foreign))
    }
    let physical = @js_async.Promise::from_async(send)
    pending.val = Some(physical)
    physical_send_handle(physical, result => {
      match result {
        Ok(_) => ()
        Err(cause) => @journal.abort_write(cause)
      }
    })
  }
  let unavailable = @journal.coded_error(errors.interrupted)
  let submission : Result[HookResult, @journal.HostError] = @journal.await_host(
    (accept, refuse) => {
      settle_hook(
        () => erase_promise(submit(start)),
        () => ignore(progress.close_original()),
        accept,
        refuse,
      )
    },
    cause => cause,
    unavailable,
  ) catch {
    _ => Err(unavailable)
  }
  let sent = progress.close_original()
  if pending.val is Some(physical) {
    let result = physical.wait() catch {
      _ => Err(@journal.coded_error(errors.interrupted))
    }
    if result is Err(cause) {
      record_send_failure(cause)
      if submission is Ok(_) {
        return Err(cause)
      }
    }
  }
  match submission {
    Err(cause) => Err(cause)
    Ok(_) if sent => Ok(())
    Ok(_) => Err(@journal.coded_error(errors.unresolved))
  }
}
