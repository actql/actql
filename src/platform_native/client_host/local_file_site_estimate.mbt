///|
/// The physically installed route lends its existing rate schedule and
/// transfer workspace estimate. Unknown measurements stay unknown.
priv struct NativeLocalFileSiteTransferEstimate {
  rate : @cost.RateSchedule
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
/// Defer to the installed Local path for a tie or an unknown Local cost.
/// Absence means the Local capability or its admitted row capacity declined.
fn prefer_adopted_file_site_candidate(
  local_estimate : @cost.DurationEstimate?,
  remote : @strategy.SiteCandidatePlanResult,
) -> Bool {
  guard @strategy.site_candidate_accepted_duration(remote) is Some(milliseconds) else {
    return false
  }
  match local_estimate {
    None => true
    Some(estimate) =>
      @cost.choose_serial([estimate, Complete(milliseconds)], None, 2)
      is Ok(EstimatedFastest(1, _))
  }
}

///|
/// The route transports one verified chunk stream. Model its work with
/// the common one-slot schedule; Transfer has no JOIN-pair dimension.
fn adopted_file_site_transfer_schedule(
  estimate : @host.ClientHostExecutionSiteTransferEstimate,
) -> Result[NativeLocalFileSiteTransferEstimate, @cost.RateIssue] {
  @cost.prepare_rate_schedule(
    1,
    [
      {
        work_slots: [0],
        fixed_ms: Some(estimate.fixed_ms),
        per_row_ms: Some(estimate.per_row_ms),
        per_wire_byte_ms: Some(estimate.per_wire_byte_ms),
        per_pair_ms: Some(0L),
      },
    ],
    3,
  ).map(rate => {
    rate,
    retained_bytes: estimate.retained_bytes,
    execution_bytes: estimate.execution_bytes,
  })
}

///|
fn plan_adopted_file_site_candidate(
  rows : Int64,
  canonical_wire_bytes : Int64,
  compute : @cost.DurationEstimate,
  capacity : @connector.ExecutionCapacity,
  startup_milliseconds : Int64?,
  transfer : NativeLocalFileSiteTransferEstimate?,
  budget : @remote_site.RemoteDispatchBudget,
  transfer_limit : Int64,
  compute_origin~ : @strategy.SiteComputeEstimateOrigin? = None,
) -> @strategy.SiteCandidatePlanResult {
  let compute = match compute {
    @cost.Complete(value) => Some(value)
    @cost.Unknown => None
  }
  let (retained, execution) = @remote_site.remote_dispatch_budget_capacity(
    budget,
  )
  let supports = (actual_retained : Int64, actual_execution : Int64) => {
    actual_retained <= retained && actual_execution <= execution
  }
  // The capture is canonical row wire, useful to the rate schedule. The
  // candidate's admitted Transfer capacity separately bounds physical I/O.
  let transfer_milliseconds = transfer.bind(estimate => {
    let schedule = estimate.rate
    match
      @cost.evaluate_rate_schedule(
        schedule,
        Some(rows),
        Some(canonical_wire_bytes),
        None,
      ) {
      Ok(lines) =>
        match
          @cost.assess_serial(1, lines, @cost.rate_schedule_work(schedule)) {
          Ok(@cost.Complete(value)) => Some(value)
          _ => None
        }
      Err(_) => None
    }
  })
  @strategy.plan_site_candidate_view(
    compute,
    startup_milliseconds,
    capacity.transfer_bytes <= transfer_limit &&
    supports(capacity.retained_bytes, capacity.execution_bytes),
    true,
    true,
    transfer_milliseconds,
    [true][:],
    [false][:],
    [false][:],
    [transfer_milliseconds is Some(_)][:],
    [capacity.transfer_bytes][:],
    [transfer.map(value => value.retained_bytes).unwrap_or(0L)][:],
    [transfer.map(value => value.execution_bytes).unwrap_or(0L)][:],
    placement_capacity=Some(
      (capacity.retained_bytes, capacity.execution_bytes, supports),
    ),
    compute_origin~,
  )
}
