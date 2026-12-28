///|
/// The physically installed route lends its existing rate schedule and
/// transfer workspace estimate. Unknown measurements stay unknown.
priv struct NativeLocalFileSiteTransferEstimate {
  rate : @cost.RateSchedule
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
/// A remote estimate is eligible only if preparation found no Local candidate.
fn prefer_adopted_file_site_candidate(
  local_estimate : @cost.DurationEstimate?,
  remote : @strategy.SiteCandidatePlanResult,
) -> Bool {
  local_estimate is None &&
  @strategy.site_candidate_accepted_duration(remote) is Some(_)
}

///|
/// File Compute and Transfer both use captured rows and canonical wire bytes.
fn adopted_file_site_rate(
  fixed_ms : Int64,
  per_row_ms : Int64,
  per_wire_byte_ms : Int64,
) -> Result[@cost.RateSchedule, @cost.RateIssue] {
  @cost.prepare_rate_schedule(
    1,
    [
      {
        work_slots: [0],
        fixed_ms: Some(fixed_ms),
        per_row_ms: Some(per_row_ms),
        per_wire_byte_ms: Some(per_wire_byte_ms),
        per_pair_ms: Some(0L),
      },
    ],
    3,
  )
}

///|
fn adopted_file_site_transfer_schedule(
  estimate : @host.ClientHostExecutionSiteTransferEstimate,
) -> Result[NativeLocalFileSiteTransferEstimate, @cost.RateIssue] {
  adopted_file_site_rate(
    estimate.fixed_ms,
    estimate.per_row_ms,
    estimate.per_wire_byte_ms,
  ).map(rate => {
    rate,
    retained_bytes: estimate.retained_bytes,
    execution_bytes: estimate.execution_bytes,
  })
}

///|
fn adopted_file_site_compute_schedule(
  estimate : @host.ClientHostExecutionSiteComputeEstimate?,
  site : @host.ClientCapturedSiteRegistration,
) -> @cost.RateSchedule? {
  guard estimate is Some(measured) &&
    measured.site_key == site.destination.site_key &&
    measured.site_generation == site.destination.site_generation &&
    measured.connector_revision == site.connector_revision &&
    measured.strategy_revision == site.strategy_revision else {
    return None
  }
  adopted_file_site_rate(
    measured.fixed_ms,
    measured.per_row_ms,
    measured.per_wire_byte_ms,
  ).to_option()
}

///|
fn adopted_file_site_duration(
  schedule : @cost.RateSchedule?,
  rows : Int64,
  canonical_wire_bytes : Int64,
) -> @cost.DurationEstimate {
  guard schedule is Some(rate) else { return @cost.Unknown }
  @cost.evaluate_rate_schedule(
    rate,
    Some(rows),
    Some(canonical_wire_bytes),
    None,
  )
  .to_option()
  .bind(lines => {
    @cost.assess_serial(1, lines, @cost.rate_schedule_work(rate)).to_option()
  })
  .unwrap_or(@cost.Unknown)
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
  let transfer_milliseconds = match
    adopted_file_site_duration(
      transfer.map(estimate => estimate.rate),
      rows,
      canonical_wire_bytes,
    ) {
    @cost.Complete(value) => Some(value)
    @cost.Unknown => None
  }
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
