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
fn[T] receive(action : ((T) -> Unit) -> Unit) -> Result[T, HostError] {
  attempt(() => {
    let result = Ref(None)
    action(value => result.val = Some(value))
    result.val.unwrap()
  })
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
pub extern "js" fn HostError::code(self : Self) -> String = "(cause) => typeof cause?.code === 'string' ? cause.code : ''"

///|
extern "js" fn clock(monotonic : Bool) -> Int64 = "(monotonic) => monotonic ? process.hrtime.bigint() / 1000000n : BigInt(Date.now())"

///|
pub fn host_clock() -> @publication_host.ClientStatusClock[HostError] {
  {
    read: source => {
      attempt(() => clock(source is @publication_host.MonotonicMilliseconds)).map_err(cause => {
          @publication_host.StatusClockFailure(cause)
        },
      )
    },
  }
}

///|
extern "js" fn invoke_async(
  action : () -> @js_async.Promise[Unit],
  done : (Unit) -> Unit,
  refused : (HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (action, done, refused) => {
  #|  try { await action(); } catch (cause) { refused(cause); return; }
  #|  done(undefined);
  #|}

///|
pub async fn[Issue] await_action(
  action : () -> @js_async.Promise[Unit],
  refused : (HostError) -> Issue,
  unavailable : Issue,
) -> Result[Unit, Issue] {
  await_host(
    (done, reject) => invoke_async(action, done, reject),
    refused,
    unavailable,
  )
}

///|
#external
pub type Budget

///|
extern "js" fn Budget::words(
  self : Self,
  rl : Double,
  rh : Double,
  wl : Double,
  wh : Double,
) -> Bool = "(reserve, rl, rh, wl, wh) => reserve(rl, rh, wl, wh)"

///|
pub fn Budget::reserve(self : Self, retained : Int64, working : Int64) -> Bool {
  let retained = @publication_host.client_journal_physical_split_word64(
    retained.reinterpret_as_uint64(),
  )
  let working = @publication_host.client_journal_physical_split_word64(
    working.reinterpret_as_uint64(),
  )
  self.words(
    retained.low.to_double(),
    retained.high.to_double(),
    working.low.to_double(),
    working.high.to_double(),
  )
}
