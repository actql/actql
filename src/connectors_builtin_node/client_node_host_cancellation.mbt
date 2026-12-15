///|
type ClientNodeHostCancellationAttemptRef

///|
type ClientNodeHostCancellationAttempt

///|
type ClientNodeHostCancellationLookup

///|
type ClientNodeHostRequestCancellation

///|
type ClientNodeHostCancelledEffect

///|
extern "js" fn node_host_cancellation_attempt(
  kind : String,
  attempt_ref : ClientNodeHostCancellationAttemptRef,
  guarantee : String,
  reason : String,
) -> ClientNodeHostCancellationAttempt =
  #| (kind, attemptRef, guarantee, reason) => Object.freeze({kind, attemptRef, guarantee, reason})

///|
extern "js" fn node_host_cancellation_attempt_kind(
  attempt : ClientNodeHostCancellationAttempt,
) -> String = "(attempt) => attempt.kind"

///|
#export_name("clientRunNodeHostCancellation")
pub fn client_run_node_host_cancellation(
  current : () -> Bool,
  attempt_ref : ClientNodeHostCancellationAttemptRef,
  denied : () -> ClientNodeHostCancellationAttempt,
  write : () -> ClientNodeHostCancellationAttempt,
  observe : (ClientNodeHostCancellationAttempt) -> Unit,
) -> ClientNodeHostCancellationAttempt {
  guard current() else {
    return node_host_cancellation_attempt(
      "refused", attempt_ref, "attempt_uncommitted_unconsumed", "authorization",
    )
  }
  guard current() else { return denied() }
  let receipt = write()
  match node_host_cancellation_attempt_kind(receipt) {
    "accepted" | "already_satisfied" => observe(receipt)
    _ => ()
  }
  receipt
}

///|
#export_name("clientLookupNodeHostCancellation")
pub fn client_lookup_node_host_cancellation(
  current : () -> Bool,
  denied : () -> ClientNodeHostCancellationLookup,
  read : () -> ClientNodeHostCancellationLookup,
) -> ClientNodeHostCancellationLookup {
  if current() {
    read()
  } else {
    denied()
  }
}

///|
#export_name("clientRunNodeHostRequestCancellation")
pub fn client_run_node_host_request_cancellation(
  current : () -> Bool,
  denied : () -> ClientNodeHostRequestCancellation,
  write : () -> ClientNodeHostRequestCancellation,
) -> ClientNodeHostRequestCancellation {
  if current() {
    write()
  } else {
    denied()
  }
}

///|
extern "js" fn node_host_has_cancelled_effect(
  effect : ClientNodeHostCancelledEffect,
) -> Bool = "(effect) => effect !== undefined"

///|
#export_name("clientFinishNodeHostCancellation")
pub fn client_finish_node_host_cancellation(
  closed_waiting_checkpoint : Bool,
  pending_effect : ClientNodeHostCancelledEffect,
  stop : () -> Unit,
  retire : () -> Unit,
  launch : (ClientNodeHostCancelledEffect) -> Unit,
) -> Unit {
  stop()
  if closed_waiting_checkpoint {
    retire()
  }
  if node_host_has_cancelled_effect(pending_effect) {
    launch(pending_effect)
  }
}
