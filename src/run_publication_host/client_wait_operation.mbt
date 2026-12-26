///|
/// Fallback observation interval when neither process owns a notification for
/// the Run. The caller supplies the physical timer and releases its Read first.
pub const CLIENT_WAIT_OBSERVATION_INTERVAL_MS : Int32 = 100

///|
/// Check the observation boundary on each side of the original Read. An
/// unready observation returns its Read before the caller's physical wait.
pub async fn[State, Issue] client_poll_run_until(
  observe : async () -> Result[State?, Issue],
  ready : (State) -> Result[Bool, Issue],
  await_change : async () -> Result[Unit, Issue],
  current : () -> Result[Unit, Issue],
) -> Result[State, Issue] {
  while true {
    if current() is Err(issue) {
      return Err(issue)
    }
    let state = match observe() {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    if current() is Err(issue) {
      return Err(issue)
    }
    if state is Some(value) {
      match ready(value) {
        Err(issue) => return Err(issue)
        Ok(true) => return Ok(value)
        Ok(false) => ()
      }
    }
    if await_change() is Err(issue) {
      return Err(issue)
    }
  }
  abort("unreachable run observation")
}
