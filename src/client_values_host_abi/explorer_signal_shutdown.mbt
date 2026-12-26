///|
extern "js" fn observe_explorer_close(
  close : () -> @js_async.Promise[Unit],
  closed : () -> Unit,
  failed : () -> Unit,
) -> Unit = "(close, closed, failed) => { close().then(closed, failed) }"

///|
/// The Explorer keeps its original close operation after a failed attempt.
/// Further signals during that attempt cannot start a second close.
#export_name("clientValuesHostWatchExplorerSignals")
pub fn client_values_host_watch_explorer_signals(
  register : (String, () -> Unit) -> Unit,
  close : () -> @js_async.Promise[Unit],
  failed : () -> Unit,
) -> Unit {
  let closing = Ref(false)
  let received = () => {
    if closing.val {
      return
    }
    closing.val = true
    observe_explorer_close(close, () => (), () => {
      closing.val = false
      failed()
    })
  }
  register("SIGINT", received)
  register("SIGTERM", received)
}
