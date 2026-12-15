///|
#external
pub type NodeRunRequestValue

///|
#external
pub type NodeRunRequestPromise

///|
pub struct ClientNodeRunRequestFlights {
  flights : Map[String, NodeRunRequestPromise]
}

///|
extern "js" fn node_run_request_missing(value : NodeRunRequestValue) -> Bool = "value => value === undefined"

///|
extern "js" fn node_run_request_idle() -> NodeRunRequestPromise = "() => Promise.resolve()"

///|
extern "js" fn node_run_request_defer(
  prepare : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise = "prepare => Promise.resolve().then(prepare)"

///|
extern "js" fn node_run_request_then(
  promise : NodeRunRequestPromise,
  next : (NodeRunRequestValue) -> NodeRunRequestPromise,
) -> NodeRunRequestPromise = "(promise, next) => promise.then(next)"

///|
extern "js" fn node_run_request_after_settlement(
  promise : NodeRunRequestPromise,
  finished : () -> Unit,
) -> Unit = "(promise, finished) => { void promise.then(finished, finished); }"

///|
#export_name("clientNodeRunRequestFlightsOpen")
pub fn client_node_run_request_flights_open() -> ClientNodeRunRequestFlights {
  { flights: {}, }
}

///|
fn ClientNodeRunRequestFlights::retain(
  self : Self,
  key : String,
  promise : NodeRunRequestPromise,
  register : (NodeRunRequestPromise) -> Unit,
) -> NodeRunRequestPromise {
  self.flights[key] = promise
  register(promise)
  node_run_request_after_settlement(promise, () => {
    if self.flights.get(key) is Some(current) &&
      physical_equal(current, promise) {
      self.flights.remove(key)
    }
  })
  promise
}

///|
#export_name("clientNodeReplayRetainedRun")
pub fn client_node_replay_retained_run(
  owner : ClientNodeRunRequestFlights,
  key : String,
  live : () -> Bool,
  select : () -> NodeRunRequestValue,
  prepare : () -> NodeRunRequestPromise,
  start : (NodeRunRequestValue, NodeRunRequestValue) -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if live() {
    return node_run_request_idle()
  }
  if owner.flights.get(key) is Some(active) {
    return active
  }
  let original = select()
  if node_run_request_missing(original) {
    return node_run_request_idle()
  }
  // Register before preparation can run. Dispatch can become live while the
  // saved original's preparation is in flight.
  let promise = node_run_request_then(node_run_request_defer(prepare), prepared => {
    if live() {
      node_run_request_idle()
    } else {
      start(prepared, original)
    }
  })
  owner.retain(key, promise, _ => ())
}

///|
#export_name("clientNodeReconcileRecordedEffect")
pub fn client_node_reconcile_recorded_effect(
  owner : ClientNodeRunRequestFlights,
  key : String,
  reconcile : () -> NodeRunRequestPromise,
  register : (NodeRunRequestPromise) -> Unit,
) -> NodeRunRequestPromise {
  match owner.flights.get(key) {
    Some(active) => active
    None => owner.retain(key, reconcile(), register)
  }
}
