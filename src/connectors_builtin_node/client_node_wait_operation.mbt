///|
#external
type NodeWaitRequest

///|
#external
type NodeWaitState

///|
extern "js" fn node_wait_until(
  request : NodeWaitRequest,
  none : () -> Result[String?, Unit],
  value : (String) -> Result[String?, Unit],
  invalid : () -> Result[String?, Unit],
) -> Result[String?, Unit] =
  #|(request, none, value, invalid) => {
  #|  const until = request.until;
  #|  return until === null ? none() : typeof until === "string" ? value(until) : invalid();
  #|}

///|
extern "js" fn node_wait_revision(
  request : NodeWaitRequest,
  none : () -> Result[Int64?, Unit],
  value : (Int64) -> Result[Int64?, Unit],
  invalid : () -> Result[Int64?, Unit],
) -> Result[Int64?, Unit] =
  #|(request, none, value, invalid) => {
  #|  const since = request.since;
  #|  return since === null ? none() : Number.isSafeInteger(since) ? value(BigInt(since)) : invalid();
  #|}

///|
extern "js" fn node_wait_interruption(
  request : NodeWaitRequest,
  stopped : (String) -> @publication_host.ClientWaitIssue[
    @node_journal.HostError,
  ]?,
  live : () -> @publication_host.ClientWaitIssue[@node_journal.HostError]?,
) -> @publication_host.ClientWaitIssue[@node_journal.HostError]? = "(request, stopped, live) => request.signal?.aborted ? stopped(request.signal.reason?.name ?? '') : live()"

///|
#external
priv type NodeWaitTimer

///|
#external
priv type NodeWaitValue

///|
extern "js" fn wait_add_listener(
  request : NodeWaitRequest,
  abort : () -> Unit,
) -> Unit = "(request, abort) => request.signal?.addEventListener('abort', abort, { once: true })"

///|
extern "js" fn wait_remove_listener(
  request : NodeWaitRequest,
  abort : () -> Unit,
) -> Unit = "(request, abort) => request.signal?.removeEventListener('abort', abort)"

///|
extern "js" fn wait_register_timer(
  milliseconds : Int32,
  fire : () -> Unit,
) -> NodeWaitTimer = "(milliseconds, fire) => setTimeout(fire, milliseconds)"

///|
extern "js" fn wait_cancel_timer(timer : NodeWaitTimer) -> Unit = "(timer) => clearTimeout(timer)"

///|
extern "js" fn wait_make_promise(
  register : (() -> Unit) -> Unit,
) -> @js_async.Promise[Unit] = "(register) => new Promise(resolve => register(resolve))"

///|
extern "js" fn wait_observe_action(
  action : () -> @js_async.Promise[NodeWaitValue],
  done : (NodeWaitValue) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> Unit = "(action, done, refused) => { Promise.resolve().then(action).then(done, refused) }"

///|
fn[Value] erase_wait_promise(
  promise : @js_async.Promise[Value],
) -> @js_async.Promise[NodeWaitValue] = "%identity"

///|
fn[Value] restore_wait_value(value : NodeWaitValue) -> Value = "%identity"

///|
fn[Value] wait_action_observer(
  action : () -> @js_async.Promise[Value],
  done : (Value) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> (() -> Unit)? {
  wait_observe_action(
    () => erase_wait_promise(action()),
    value => done(restore_wait_value(value)),
    refused,
  )
  None
}

///|
async fn[Value] wait_for_node_action(
  request : NodeWaitRequest,
  register : ((Value) -> Unit, (@node_journal.HostError) -> Unit) -> (() -> Unit)?,
) -> Result[Value, @publication_host.ClientWaitIssue[@node_journal.HostError]] {
  @node_journal.await_host(
    (done, refused) => {
      wait_make_promise(complete => {
        let wait = @physical.WaitCompletion::new()
        let remove_abort : Ref[(() -> Unit)?] = Ref(None)
        let cancel_wait : Ref[(() -> Unit)?] = Ref(None)
        let interrupted = () => {
          node_wait_interruption(
            request,
            name => Some(node_wait_stopped(name)),
            () => None,
          )
        }
        let finish = (settle : () -> Unit) => {
          if wait.finish() {
            if remove_abort.val is Some(remove) {
              remove()
              remove_abort.val = None
            }
            if cancel_wait.val is Some(cancel) {
              cancel()
              cancel_wait.val = None
            }
            settle()
            complete()
          }
        }
        if interrupted() is Some(issue) {
          finish(() => done(Err(issue)))
          return
        }
        let abort = () => {
          if interrupted() is Some(issue) {
            finish(() => done(Err(issue)))
          }
        }
        match @node_journal.attempt(() => wait_add_listener(request, abort)) {
          Err(cause) => {
            finish(() => refused(cause))
            return
          }
          Ok(_) => ()
        }
        remove_abort.val = Some(() => wait_remove_listener(request, abort))
        // Observe cancellation once more at the registration boundary.
        abort()
        if !wait.finished() {
          match
            @node_journal.attempt(() => {
              register(value => finish(() => done(Ok(value))), cause => {
                finish(() => refused(cause))
              })
            }) {
            Ok(cancel) => cancel_wait.val = cancel
            Err(cause) => finish(() => refused(cause))
          }
        }
      })
    },
    cause => @publication_host.WaitHostFailure(cause),
    @publication_host.RunStateObservationUnavailable,
  ).bind(value => value)
}

///|
// Existing Local wait's fallback interval for work in another process.
const NODE_WAIT_OBSERVATION_INTERVAL_MS : Int32 = 100

///|
extern "js" fn node_wait_state_wire(state : NodeWaitState) -> String = "(state) => JSON.stringify(state)"

///|
extern "js" fn node_wait_success(
  state : NodeWaitState,
) -> @node_journal.HostOperationOutcome = "(state) => ({state})"

///|
fn node_wait_stopped(
  name : String,
) -> @publication_host.ClientWaitIssue[@node_journal.HostError] {
  if name == "TimeoutError" {
    WaitTimeout
  } else {
    WaitAborted
  }
}

///|
extern "js" fn node_wait_status(state : NodeWaitState) -> String = "(state) => state.status"

///|
#export_name("clientNodeWaitRun")
pub fn client_node_wait_run(
  request : NodeWaitRequest,
  authorize : () -> @js_async.Promise[Bool],
  notification : () -> @js_async.Promise[Unit],
  cleanup : () -> @js_async.Promise[Unit],
  observe : () -> @js_async.Promise[NodeWaitState],
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  let rejected : Ref[@node_journal.HostError?] = Ref(None)
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientWaitPorts[
      NodeWaitState,
      @node_journal.HostError,
    ] = {
      interrupted: () => {
        node_wait_interruption(request, name => Some(node_wait_stopped(name)), () => {
          None
        })
      },
      authorize: () => {
        wait_for_node_action(request, (done, refused) => {
          wait_action_observer(authorize, done, refused)
        })
      },
      await_publication: () => {
        // A rejected execution can have committed a failed Run. Keep the
        // original error until the authorized observation proves that outcome.
        match
          wait_for_node_action(request, (done, refused) => {
            wait_action_observer(notification, done, refused)
          }) {
          Err(WaitHostFailure(cause)) => rejected.val = Some(cause)
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        wait_for_node_action(request, (done, refused) => {
          wait_action_observer(cleanup, done, refused)
        })
      },
      await_change: () => {
        wait_for_node_action(request, (done, _) => {
          let timer = wait_register_timer(NODE_WAIT_OBSERVATION_INTERVAL_MS, () => {
            done(())
          })
          Some(() => wait_cancel_timer(timer))
        })
      },
      observe_status: () => {
        wait_for_node_action(request, (done, refused) => {
          wait_action_observer(observe, done, refused)
        }).bind(state => {
          if rejected.val is Some(cause) && node_wait_status(state) != "failed" {
            Err(WaitHostFailure(cause))
          } else {
            Ok(state)
          }
        })
      },
      state_wire: state => {
        @node_journal.attempt(() => node_wait_state_wire(state))
      },
    }
    match
      @publication_host.client_wait_run(
        node_wait_until(request, () => Ok(None), value => Ok(Some(value)), () => {
          Err(())
        }),
        () => {
          node_wait_revision(
            request,
            () => Ok(None),
            value => Ok(Some(value)),
            () => Err(()),
          )
        },
        ports,
      ) {
      Ok(state) => node_wait_success(state)
      Err(issue) =>
        @node_journal.operation_refusal(
          match issue {
            InvalidWaitCondition => "InvalidWaitCondition"
            InvalidWaitRevision => "InvalidWaitRevision"
            InvalidRunWaitState => "InvalidRunWaitState"
            WaitAborted => "WaitAborted"
            WaitTimeout => "WaitTimeout"
            RunStateAccessDenied => "RunStateAccessDenied"
            RunStateObservationUnavailable => "RunStateObservationUnavailable"
            WaitHostFailure(cause) =>
              return @node_journal.operation_failure(cause)
          },
        )
    }
  })
}
