///|
/// Drive the four currentness checks of one Local Journal binding. The last
/// check receives the exact configuration observed for this call. The adapter
/// owns the physical scope and its return at each transition.
pub fn[Owner, Route, Configuration, ResultValue, E] check_client_journal_current(
  owner : Owner,
  route : Route,
  check_runtime : (Owner, Route) -> Result[Unit, E],
  check_transaction_fence : (Owner, Route) -> Result[Unit, E],
  observe_configuration : (Owner, Route) -> Result[Configuration, E],
  check_retained_rows : (Owner, Route, Configuration) -> Result[ResultValue, E],
) -> Result[ResultValue, E] {
  match check_runtime(owner, route) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match check_transaction_fence(owner, route) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let configuration = match observe_configuration(owner, route) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  check_retained_rows(owner, route, configuration)
}
