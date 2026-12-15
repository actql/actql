///|
pub struct ClientNodeHostInitializationFlights {
  mut journal : NodeRunRequestPromise?
  mut values : NodeRunRequestPromise?
  mut compute : NodeRunRequestPromise?
  mut values_attempted : Bool
}

///|
#export_name("clientNodeHostInitializationFlightsOpen")
pub fn client_node_host_initialization_flights_open() -> ClientNodeHostInitializationFlights {
  { journal: None, values: None, compute: None, values_attempted: false, }
}

///|
#export_name("clientNodeInitializeHostJournal")
pub fn client_node_initialize_host_journal(
  owner : ClientNodeHostInitializationFlights,
  prepare : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if owner.journal is Some(active) {
    return active
  }
  // Keep the same carrier even if the supplier fails.
  let promise = node_run_request_defer(prepare)
  owner.journal = Some(promise)
  promise
}

///|
#export_name("clientNodeInitializeHostValues")
pub fn client_node_initialize_host_values(
  owner : ClientNodeHostInitializationFlights,
  can_open : Bool,
  can_close : Bool,
  matches_runtime : () -> Bool,
  retain_close : () -> Unit,
  prepare : () -> NodeRunRequestPromise,
  refuse : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if !can_open || owner.values_attempted || !can_close || !matches_runtime() {
    return refuse()
  }
  // Claim both children before construction can yield.
  owner.values_attempted = true
  retain_close()
  let promise = node_run_request_defer(prepare)
  owner.values = Some(promise)
  promise
}

///|
#export_name("clientNodeInitializeHostCompute")
pub fn client_node_initialize_host_compute(
  owner : ClientNodeHostInitializationFlights,
  prepare : () -> NodeRunRequestPromise,
) -> NodeRunRequestPromise {
  if owner.compute is Some(active) {
    return active
  }
  let promise = node_run_request_defer(prepare)
  owner.compute = Some(promise)
  promise
}

///|
#export_name("clientNodeHostInitializationValuesFlight")
pub fn client_node_host_initialization_values_flight(
  owner : ClientNodeHostInitializationFlights,
  missing : NodeRunRequestValue,
) -> NodeRunRequestValue {
  match owner.values {
    Some(promise) => host_initialization_promise_value(promise)
    None => missing
  }
}

///|
extern "js" fn host_initialization_promise_value(
  promise : NodeRunRequestPromise,
) -> NodeRunRequestValue = "promise => promise"

///|
#export_name("clientNodeFinishHostJournalInitialization")
pub fn client_node_finish_host_journal_initialization(
  owner : ClientNodeHostInitializationFlights,
) -> Unit {
  owner.journal = None
  owner.values = None
}

///|
#export_name("clientNodeFinishHostComputeInitialization")
pub fn client_node_finish_host_compute_initialization(
  owner : ClientNodeHostInitializationFlights,
) -> Unit {
  owner.compute = None
}
