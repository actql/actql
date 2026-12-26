///|
#external
pub type NodeConfiguredHttpsSite

///|
extern "js" fn NodeConfiguredHttpsSite::supplied(self : Self) -> Bool =
  #| value => value !== undefined

///|
extern "js" fn NodeConfiguredHttpsSite::abort(self : Self) -> Unit = "owner => owner.abort()"

///|
fn NodeConfiguredHttpsSite::stop_port(self : Self) -> (() -> Unit)? {
  if self.supplied() {
    Some(() => self.abort())
  } else {
    None
  }
}

///|
extern "js" fn observe_site_physical_close(
  close : () -> @js_async.Promise[Bool],
  observe : (Bool) -> Unit,
) -> Unit =
  #| (close, observe) => { Promise.resolve().then(close).then(observe, () => observe(false)); }

///|
priv enum SitePhysicalClose {
  ReadyToClose
  Closing
  Returned
}

///|
fn retry_site_physical_close(
  close : () -> @js_async.Promise[Bool],
) -> () -> Bool {
  let state = Ref(ReadyToClose)
  () => {
    match state.val {
      Returned => true
      Closing => false
      ReadyToClose => {
        state.val = Closing
        observe_site_physical_close(close, confirmed => {
          state.val = if confirmed { Returned } else { ReadyToClose }
        })
        false
      }
    }
  }
}
