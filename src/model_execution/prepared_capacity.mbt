///|
// Internal connection only. A consuming owner must derive all additional live
// retention and concurrent scratch from admitted originals and an installed
// physical profile. This is not a public descriptor, an adopted total formula,
// or permission to keep additional input keys without that derivation.
// Private numerical arguments in prepared-row, retained-byte, scratch-byte order.
// This alias is package-private and carries no authority or public constructor.
type PreparedModelCapacity = (Int32, Int64, Int64)

///|
fn reserve_prepared_model_capacity(
  ledger : @resources.Ledger,
  prepared_rows : Int32,
  bound : PreparedModelCapacity?,
) -> Result[@resources.CapacityReservation?, ModelExecutionIssue] {
  guard bound is Some(bound) else { return Ok(None) }
  let (bound_rows, retained_bytes, execution_bytes) = bound
  if prepared_rows < 0 ||
    bound_rows != prepared_rows ||
    retained_bytes <= 0L ||
    execution_bytes < 0L {
    return Err(InvalidLimits)
  }
  @resources.reserve_capacity(ledger, retained_bytes, execution_bytes)
  .map(value => Some(value))
  .map_err(issue => Ledger(issue))
}

///|
fn finish_prepared_model_capacity(
  state : ModelState,
) -> Result[Bool, ModelExecutionIssue] {
  if state.prepared_capacity is Some(reservation) &&
    state.original_startup is Some(original) &&
    (
      !original.used ||
      !physical_equal(original.ledger, state.ledger) ||
      !physical_equal(original.capacity, reservation)
    ) {
    return Err(RequestIdentity)
  }
  // Only the existing physical/alias cleanup reaches this function. The Host
  // custody caller must also have settled its SAME attempt/Store obligations.
  if state.attempt_proof_capacity is Some(proof) {
    match @resources.settle_capacity(state.ledger, proof.capacity) {
      Err(issue) => return Err(Ledger(issue))
      Ok(_) => state.attempt_proof_capacity = None
    }
  }
  if state.invocation_scope_capacity is Some(scope) {
    match @resources.settle_capacity(state.ledger, scope.capacity) {
      Err(issue) => return Err(Ledger(issue))
      Ok(_) => state.invocation_scope_capacity = None
    }
  }
  if state.prepared_capacity is Some(reservation) {
    // The caller reaches here only after all original output uses and the
    // bounded physical cleanup have permitted retirement. Failure preserves
    // this exact token. Historical/unknown proof custody is not declared free.
    match @resources.settle_capacity(state.ledger, reservation) {
      Ok(_) => ()
      Err(issue) => return Err(Ledger(issue))
    }
    state.prepared_capacity = None
    state.original_startup = None
  }
  // Only our borrowed installation reference retires here. Do not close the
  // shared Host admission or another Run's live IO/holding duties. A failed
  // original cleanup/capacity settlement above preserves this exact reference.
  if state.prepared_call_set is Some(prepared) {
    prepared.io_access = None
    // The escaped set can still identify its reclaimed owner. The owner no
    // longer needs the reverse edge, which would retain the entire execution.
    state.prepared_call_set = None
  }
  // A retired output may still retain this state. Its live adapter ports
  // can point back to this execution or keep the Native Store and Host open.
  // Drop our references after the same physical cleanup and capacity return.
  state.enter_call = None
  state.dispatch_admission = None
  state.physical_preflight = None
  state.egress_admission = None
  Ok(true)
}
