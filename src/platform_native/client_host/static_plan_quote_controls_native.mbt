///|
// Largest fixed literal quote array has7 elements, bounded by the same
// pinned growth owner12+3N; largest record is geometry8R11W. Co-counting
// eight references and fifteen words also covers the named sort controls.
let static_plan_quote_raw : Int64 = Int64::max(
  @resources.managed_reference_array_placement(12L + 3L * 7L),
  @resources.managed_record_placement(8L, 15L),
)

///|
fn native_prepare_static_plan_quote_controls(
  reserve : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  // Keep the quote forest conservatively until the original Read ends. Later
  // construction quotes therefore cannot erase its overlapping retained cost.
  let cost = @local.client_static_plan_quote_construction_bytes()
  reserve(cost, cost, static_plan_quote_raw)
}

///|
fn native_prepare_static_plan_measurement(
  prepared : @host.PreparedClientProgram,
  reserve : (Int64, Int64, Int64) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Unit, NativeClientRunJournalIssue] {
  match native_prepare_static_plan_quote_controls(reserve) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (_, _, depth) = @host.prepared_client_artifact_limits(prepared)
  guard @local.client_static_plan_measurement_construction_bytes(depth)
    is Some(cost) else {
    return Err(CapacityExceeded)
  }
  reserve(cost, cost, static_plan_quote_raw)
}
