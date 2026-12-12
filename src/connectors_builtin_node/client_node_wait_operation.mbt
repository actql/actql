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

///|
#external
priv type NodeWaitBoundary

///|
extern "js" fn node_wait_boundary(
  request : NodeWaitRequest,
  stopped : (String) -> Unit,
) -> NodeWaitBoundary =
  #|(request, stopped) => async (action, delayMs, done, refused) => {
  #|  const signal = request.signal;
  #|  if (signal?.aborted) { stopped(signal.reason?.name ?? ''); return; }
  #|  const interruption = {};
  #|  let timer, abort, value;
  #|  try {
  #|    const cancelled = new Promise((_, reject) => {
  #|      abort = () => reject(interruption);
  #|      signal?.addEventListener('abort', abort, {once: true});
  #|    });
  #|    const work = action === undefined
  #|      ? new Promise(resolve => { timer = setTimeout(resolve, delayMs); })
  #|      : Promise.resolve().then(action);
  #|    value = await Promise.race([work, cancelled]);
  #|  } catch (cause) {
  #|    if (cause === interruption) stopped(signal.reason?.name ?? '');
  #|    else refused(cause);
  #|    return;
  #|  } finally {
  #|    signal?.removeEventListener('abort', abort);
  #|    clearTimeout(timer);
  #|  }
  #|  done(value);
  #|}

///|
extern "js" fn await_node_wait_authority(
  boundary : NodeWaitBoundary,
  authorize : () -> @js_async.Promise[Bool],
  done : (Bool) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(boundary, authorize, done, refused) => boundary(authorize, 0, done, refused)"

///|
extern "js" fn await_node_wait_status(
  boundary : NodeWaitBoundary,
  observe : () -> @js_async.Promise[NodeWaitState],
  done : (NodeWaitState) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(boundary, observe, done, refused) => boundary(observe, 0, done, refused)"

///|
extern "js" fn await_node_wait_step(
  boundary : NodeWaitBoundary,
  action : (() -> @js_async.Promise[Unit])?,
  delay_ms : Int32,
  done : (Unit) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(boundary, action, delayMs, done, refused) => boundary(action, delayMs, done, refused)"

///|
async fn[Value] wait_for_node_action(
  request : NodeWaitRequest,
  action : (
    NodeWaitBoundary,
    (Value) -> Unit,
    (@node_journal.HostError) -> Unit,
  ) -> @js_async.Promise[Unit],
) -> Result[Value, @publication_host.ClientWaitIssue[@node_journal.HostError]] {
  @node_journal.await_host(
    (done, refused) => {
      let boundary = node_wait_boundary(request, name => {
        done(Err(node_wait_stopped(name)))
      })
      action(boundary, value => done(Ok(value)), refused)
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
#external
type NodeWaitOutcome

///|
extern "js" fn node_wait_success(state : NodeWaitState) -> NodeWaitOutcome = "(state) => ({state})"

///|
extern "js" fn node_wait_failure(
  cause : @node_journal.HostError,
) -> NodeWaitOutcome = "(cause) => ({failure: cause})"

///|
extern "js" fn node_wait_error(code : String) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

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
) -> @js_async.Promise[NodeWaitOutcome] {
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
        wait_for_node_action(request, (boundary, done, refused) => {
          await_node_wait_authority(boundary, authorize, done, refused)
        })
      },
      await_publication: () => {
        // A rejected execution can have committed a failed Run. Keep the
        // original error until the authorized observation proves that outcome.
        match
          wait_for_node_action(request, (boundary, done, refused) => {
            await_node_wait_step(boundary, Some(notification), 0, done, refused)
          }) {
          Err(WaitHostFailure(cause)) => rejected.val = Some(cause)
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        wait_for_node_action(request, (boundary, done, refused) => {
          await_node_wait_step(boundary, Some(cleanup), 0, done, refused)
        })
      },
      await_change: () => {
        wait_for_node_action(request, (boundary, done, refused) => {
          await_node_wait_step(
            boundary,
            None,
            NODE_WAIT_OBSERVATION_INTERVAL_MS,
            done,
            refused,
          )
        })
      },
      observe_status: () => {
        wait_for_node_action(request, (boundary, done, refused) => {
          await_node_wait_status(boundary, observe, done, refused)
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
      Err(WaitHostFailure(cause)) => node_wait_failure(cause)
      Err(issue) =>
        node_wait_failure(
          node_wait_error(
            match issue {
              InvalidWaitCondition => "InvalidWaitCondition"
              InvalidWaitRevision => "InvalidWaitRevision"
              InvalidRunWaitState => "InvalidRunWaitState"
              WaitAborted => "WaitAborted"
              WaitTimeout => "WaitTimeout"
              RunStateAccessDenied => "RunStateAccessDenied"
              RunStateObservationUnavailable => "RunStateObservationUnavailable"
              WaitHostFailure(cause) => return node_wait_failure(cause)
            },
          ),
        )
    }
  })
}
