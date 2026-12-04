///|
#external
type NodeRunObservationMethods

///|
#external
priv type NodeObservationBody

///|
#external
type NodeObservationTransport

///|
#external
priv type NodeObservationCompletion

///|
#external
type NodeObservationProjection

///|
#external
priv type NodeObservationOutcome

///|
#external
priv type NodePublicFailure

///|
type NodeReply = Result[
  @client.ClientReply[JsonData],
  @client.ClientReplyIssue[NodePublicFailure],
]

///|
extern "js" fn run_methods(
  status : (JsonData) -> @js_async.Promise[NodeObservationOutcome],
  wait : (JsonData, JsonData, JsonData) -> @js_async.Promise[
    NodeObservationOutcome,
  ],
  reconcile : (JsonData) -> @js_async.Promise[NodeObservationOutcome],
) -> NodeRunObservationMethods = "(status, wait, reconcile) => ({status, wait, reconcile})"

///|
extern "js" fn run_ref(
  scope : String,
  authority : String,
  definition : String,
) -> JsonData = "(namespaceId, authorityScopeCid, runDefinitionCid) => ({namespaceId, authorityScopeCid, runDefinitionCid})"

///|
extern "js" fn status_body(ref_ : JsonData) -> NodeObservationBody = "ref => ({ref})"

///|
extern "js" fn wait_body(
  ref_ : JsonData,
  until : JsonData,
  since : JsonData,
) -> NodeObservationBody = "(ref, until, since) => ({ref, until, since})"

///|
extern "js" fn reply_completion(
  received : (JsonData) -> NodeReply,
  interrupted : (NodePublicFailure) -> NodeReply,
  refused : (String, NodePublicFailure) -> NodeReply,
  unreadable : () -> NodeReply,
  uncapturable : () -> NodeReply,
) -> NodeObservationCompletion = "(received, interrupted, refused, unreadable, uncapturable) => ({received, interrupted, refused, unreadable, uncapturable})"

///|
extern "js" fn NodeObservationTransport::send(
  self : Self,
  operation : String,
  body : NodeObservationBody,
  signal : JsonData,
  complete : NodeObservationCompletion,
) -> @js_async.Promise[NodeReply] = "(transport, operation, body, signal, complete) => transport(operation, body, signal, complete)"

///|
extern "js" fn NodeObservationProjection::accept(
  self : Self,
  data : JsonData,
) -> NodeObservationOutcome = "(project, data) => project.accept(data)"

///|
extern "js" fn NodeObservationProjection::malformed(
  self : Self,
  op : String,
) -> NodeObservationOutcome = "(project, op) => project.malformed(op)"

///|
extern "js" fn NodeObservationProjection::unreadable(
  self : Self,
  op : String,
) -> NodeObservationOutcome = "(project, op) => project.unreadable(op)"

///|
extern "js" fn NodeObservationProjection::contract(
  self : Self,
  op : String,
) -> NodeObservationOutcome = "(project, op) => project.contract(op)"

///|
extern "js" fn NodeObservationProjection::unknown_state(
  self : Self,
  op : String,
) -> NodeObservationOutcome = "(project, op) => project.unknownState(op)"

///|
extern "js" fn NodeObservationProjection::stale(
  self : Self,
  op : String,
) -> NodeObservationOutcome = "(project, op) => project.stale(op)"

///|
extern "js" fn NodeObservationProjection::unavailable(
  self : Self,
  op : String,
  error : NodePublicFailure,
) -> NodeObservationOutcome = "(project, op, error) => project.unavailable(op, error)"

///|
extern "js" fn NodeObservationProjection::bad_wait(
  self : Self,
) -> NodeObservationOutcome = "project => project.invalidWait()"

///|
extern "js" fn NodeObservationProjection::wait_aborted(
  self : Self,
) -> NodeObservationOutcome = "project => project.waitAborted()"

///|
extern "js" fn NodeObservationProjection::wait_timed_out(
  self : Self,
) -> NodeObservationOutcome = "project => project.waitTimedOut()"

///|
fn read_abort(signal : JsonData) -> @client.ClientAbort? {
  guard !signal.absent() && signal.field("aborted").as_bool() else {
    return None
  }
  let reason = signal.field("reason")
  if !reason.absent() {
    let name = reason.field("name")
    if name.is_string() && name.as_text() == "TimeoutError" {
      return Some(TimedOut)
    }
  }
  Some(Aborted)
}

///|
fn project_reply(
  projection : NodeObservationProjection,
  operation : String,
  reply : Result[JsonData, @client.RunObservationIssue[NodePublicFailure]],
) -> NodeObservationOutcome {
  match reply {
    Ok(data) => projection.accept(data)
    Err(InvalidRunState(MalformedRunState) | ReplyFailure(UncapturableData)) =>
      projection.malformed(operation)
    Err(InvalidRunState(RunStateContractMismatch)) =>
      projection.contract(operation)
    Err(InvalidRunState(UnknownRunState)) => projection.unknown_state(operation)
    Err(StaleObservation) => projection.stale(operation)
    Err(ReplyFailure(UnreadableWire)) => projection.unreadable(operation)
    Err(
      ReplyFailure(
        TransportFailure(
          InterruptedOrUnconfirmed(failure)
          | TransportFailed(failure),
        ),
      ),
    ) => projection.unavailable(operation, failure)
    Err(WaitInterrupted(Aborted)) => projection.wait_aborted()
    Err(WaitInterrupted(TimedOut)) => projection.wait_timed_out()
  }
}

///|
let complete_reply : NodeObservationCompletion = reply_completion(
  value => Ok({ json: value.read(8), presentation: value, }),
  failure => Err(TransportFailure(InterruptedOrUnconfirmed(failure))),
  (wire_code, failure) => {
    // Original Host replies still serialize an interruption using these codes.
    let kind : @client.ClientTransportIssue[NodePublicFailure] = match
      wire_code {
      "WaitAborted" | "ClientTransportUnknown" =>
        InterruptedOrUnconfirmed(failure)
      _ => TransportFailed(failure)
    }
    Err(TransportFailure(kind))
  },
  () => Err(UnreadableWire),
  () => Err(UncapturableData),
)

///|
#export_name("createRunObservation")
pub fn bind_run_observation(
  reference : JsonData,
  transport : NodeObservationTransport,
  projection : NodeObservationProjection,
) -> NodeRunObservationMethods {
  let reference : @client.RunReference = {
    namespace_id: reference.field("namespaceId").as_text(),
    authority_scope_cid: reference.field("authorityScopeCid").as_text(),
    run_definition_cid: reference.field("runDefinitionCid").as_text(),
  }
  let recent = @client.RunObservation::new()
  fn run_reference(ref_ : @client.RunReference) -> JsonData {
    run_ref(
      ref_.namespace_id,
      ref_.authority_scope_cid,
      ref_.run_definition_cid,
    )
  }
  async fn read(
    request : @client.RunObservationRequest,
    signal : JsonData,
  ) -> NodeObservationOutcome {
    let operation = match request {
      Status(_) => "status"
      Wait(_, _) => "wait"
      Reconcile(_) => "reconcile"
    }
    let result = recent.observe(
      request,
      async fn(request) {
        let body = match request {
          Status(ref_) | Reconcile(ref_) => status_body(run_reference(ref_))
          Wait(ref_, options) =>
            wait_body(
              run_reference(ref_),
              options.until().map(json_text).unwrap_or_else(json_null),
              options.since().map(json_number).unwrap_or_else(json_null),
            )
        }
        transport.send(operation, body, signal, complete_reply).wait()
      },
      () => read_abort(signal),
    )
    project_reply(projection, operation, result)
  }
  run_methods(
    signal => {
      @js_async.Promise::from_async(() => read(Status(reference), signal))
    },
    (until, since, signal) => {
      @js_async.Promise::from_async(() => {
        match
          @client.make_wait_request(
            reference,
            until.wait_option(),
            since.wait_option(),
          ) {
          Ok(request) => read(request, signal)
          Err(InvalidWaitInput) => projection.bad_wait()
        }
      })
    },
    signal => {
      @js_async.Promise::from_async(() => read(Reconcile(reference), signal))
    },
  )
}
