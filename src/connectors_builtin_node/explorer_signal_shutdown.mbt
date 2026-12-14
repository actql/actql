///|
extern "js" fn register_explorer_signal(
  name : String,
  received : () -> Unit,
) -> Unit = "(name, received) => { process.on(name, received) }"

///|
extern "js" fn observe_explorer_close(
  close : () -> @js_async.Promise[Unit],
  closed : () -> Unit,
  failed : () -> Unit,
) -> Unit = "(close, closed, failed) => { close().then(closed, failed) }"

///|
/// The Explorer keeps its original close operation after a failed attempt.
/// Further signals during that attempt cannot start a second close.
#export_name("clientNodeWatchExplorerSignals")
pub fn client_node_watch_explorer_signals(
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
  register_explorer_signal("SIGINT", received)
  register_explorer_signal("SIGTERM", received)
}
