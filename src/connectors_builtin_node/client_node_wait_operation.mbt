///|
#external
type NodeWaitRequest

///|
#external
type NodeWaitState

///|
#external
type NodeWaitPublication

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
extern "js" fn await_node_wait_authority(
  authorize : () -> @js_async.Promise[Bool],
  done : (Bool) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(authorize, done, refused) => Promise.resolve().then(authorize).then(done, refused)"

///|
extern "js" fn await_node_wait_publication(
  request : NodeWaitRequest,
  publication : () -> NodeWaitPublication,
  done : (Unit) -> Unit,
  stopped : (String) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (request, publication, done, stopped, refused) => {
  #|  let unsubscribe;
  #|  const interruption = {};
  #|  try {
  #|    const active = publication();
  #|    if (active !== undefined) {
  #|      const signal = request.signal;
  #|      const cancellation = new Promise((_, reject) => {
  #|        const abort = () => reject(interruption);
  #|        signal?.addEventListener('abort', abort, {once: true});
  #|        unsubscribe = () => signal?.removeEventListener('abort', abort);
  #|        if (signal?.aborted) abort();
  #|      });
  #|      await Promise.race([active, cancellation]);
  #|    }
  #|  } catch (cause) {
  #|    if (cause === interruption) stopped(request.signal.reason?.name ?? '');
  #|    else refused(cause);
  #|    return;
  #|  } finally {
  #|    unsubscribe?.();
  #|  }
  #|  done(undefined);
  #|}

///|
extern "js" fn await_node_wait_status(
  observe : () -> @js_async.Promise[NodeWaitState],
  done : (NodeWaitState) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] = "(observe, done, refused) => Promise.resolve().then(observe).then(done, refused)"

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
#export_name("clientNodeWaitRun")
pub fn client_node_wait_run(
  request : NodeWaitRequest,
  authorize : () -> @js_async.Promise[Bool],
  publication : () -> NodeWaitPublication,
  observe : () -> @js_async.Promise[NodeWaitState],
) -> @js_async.Promise[NodeWaitOutcome] {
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
        @node_journal.await_host(
          (done, refused) => await_node_wait_authority(authorize, done, refused),
          cause => cause,
          node_wait_error("RunStateAccessDenied"),
        )
      },
      await_publication: () => {
        @node_journal.await_host(
          (done, refused) => {
            await_node_wait_publication(
              request,
              publication,
              _ => done(Ok(())),
              name => done(Err(node_wait_stopped(name))),
              refused,
            )
          },
          cause => @publication_host.WaitHostFailure(cause),
          @publication_host.RunStateObservationUnavailable,
        ).bind(value => value)
      },
      observe_status: () => {
        @node_journal.await_host(
          (done, refused) => await_node_wait_status(observe, done, refused),
          cause => cause,
          node_wait_error("RunStateObservationUnavailable"),
        )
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
