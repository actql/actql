///|
extern "js" fn node_delivery_attempt_facts(
  request : ExplorerHostValue,
) -> ExplorerHostValue =
  #|({ref, principalId, resultName, attemptId}) => Object.freeze({
  #|  indexKey: ref, principalId, resultName, purpose: "download", attemptId
  #|})

///|
extern "js" fn node_delivery_attempt_original(
  facts : ExplorerHostValue,
) -> ExplorerHostValue =
  #|({principalId, purpose, resultName, attemptId}) => ({
  #|  principal: principalId, purpose, resultName, attemptId
  #|})

///|
extern "js" fn node_delivery_attempt_live(request : ExplorerHostValue) -> Unit = "request => { request.signal?.throwIfAborted(); }"

///|
extern "js" fn node_delivery_attempt_cancelled(
  request : ExplorerHostValue,
) -> Bool = "request => request.signal?.aborted === true"

///|
extern "js" fn node_delivery_attempt_wire_bytes(wire : String) -> Int32 = "wire => Buffer.byteLength(wire)"

///|
extern "js" fn decode_node_delivery_attempt(wire : String) -> ExplorerHostValue = "wire => JSON.parse(wire)"

///|
extern "js" fn complete_node_delivery_attempt(
  pending : @js_async.Promise[
    Result[ExplorerHostValue, @node_journal.HostError],
  ],
  complete : (Result[ExplorerHostValue, @node_journal.HostError]) -> ExplorerHostValue,
) -> @js_async.Promise[ExplorerHostValue] = "(pending, complete) => pending.then(complete)"

///|
extern "js" fn refuse_node_delivery_attempt(
  cause : @node_journal.HostError,
) -> ExplorerHostValue = "cause => { throw cause; }"

///|
#export_name("clientNodeInspectValuesDeliveryAttempt")
pub fn client_node_inspect_values_delivery_attempt(
  request : ExplorerHostValue,
  authorize : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  begin : () -> Unit,
  read : (ExplorerHostValue, () -> Bool) -> String,
  fund_wire : (Int32) -> Unit,
  close : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[ExplorerHostValue] {
  let pending = @js_async.Promise::from_async(() => {
    let facts = Ref(None)
    let live = () => {
      node_delivery_attempt_live(request)
      if facts.val is None {
        facts.val = Some(node_delivery_attempt_facts(request))
      }
    }
    let denied = () => @node_journal.coded_error("ResultAccessDenied")
    let ports : @publication_host.ClientResultDescriptionPorts[
      ExplorerHostValue,
      @node_journal.HostError,
    ] = {
      live: () => @node_journal.attempt(live),
      authorize: () => {
        guard facts.val is Some(original) else { return Err(denied()) }
        explorer_await(() => authorize(original), "ResultAccessDenied").map(
          explorer_result_authorized,
        )
      },
      begin: () => @node_journal.attempt(begin),
      describe: () => {
        guard facts.val is Some(original) else { return Err(denied()) }
        @node_journal.attempt(() => {
          let wire = read(node_delivery_attempt_original(original), () => {
            node_delivery_attempt_cancelled(request)
          })
          live()
          fund_wire(node_delivery_attempt_wire_bytes(wire))
          decode_node_delivery_attempt(wire)
        })
      },
      close: failure => {
        @node_journal.attempt(() => {
          close(failure.unwrap_or_else(explorer_read_absent_error))
        })
      },
      denied,
    }
    @publication_host.client_describe_result(ports)
  })
  complete_node_delivery_attempt(pending, result => {
    match result {
      Ok(value) => value
      Err(cause) => refuse_node_delivery_attempt(cause)
    }
  })
}
