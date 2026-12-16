///|
pub(all) struct LocalComputeRates {
  fixed_ms : Int64
  per_row_ms : Int64
  per_wire_byte_ms : Int64
  per_pair_ms : Int64
  schedule_work : Int32
  offer_work : Int32
}

///|
pub(all) struct LocalComputeSearch {
  fractions : Array[Int32?]
  limits : @strategy.SearchLimits
}

///|
pub(all) enum LocalComputeHostIssue {
  Dispatch(@local_driver.LocalDispatchIssue)
  Estimate(@local_driver.LocalEstimateIssue)
  Assembly(@strategy.RunIssue)
  Host(@host_driver.ComputeHostIssue[@strategy.RunIssue])
  Planning(@host_driver.AdaptiveEstimateIssue[@strategy.RunIssue])
}

///|
/// Bind only the caller's admitted DAG and original dispatch plan. Admission,
/// capabilities, physical capacity and rate policy are supplied by its owner.
pub fn bind_local_compute_host(
  run : @strategy.CapturedDAG,
  dispatch : @local_driver.LocalDispatchPreparation,
  registry : @connector.CapabilityRegistry,
  capacity : @connector.FixedComputeCapacity,
  dispatch_entries : Int32,
  dispatch_name_bytes : Int32,
  rates : LocalComputeRates,
  search : LocalComputeSearch?,
  dispatch_issue : (@local_driver.LocalDispatchIssue) -> @strategy.RunIssue,
  estimate_issue : (@local_driver.LocalEstimateIssue) -> @strategy.RunIssue,
  captured_effect~ : @strategy.CapturedEffectRunDAG? = None,
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  LocalComputeHostIssue,
] {
  let driver = @host_driver.open_dispatch_driver(run)
  let binding = match captured_effect {
    None => @local_driver.bind_local_dispatch_plan(driver, dispatch)
    Some(effect) =>
      @local_driver.bind_local_effect_dispatch_plan(driver, dispatch, effect)
  }
  binding
  .map_err(issue => LocalComputeHostIssue::Dispatch(issue))
  .bind(installed => {
    @builtin.assemble_configured_compute_modules(
      driver,
      registry,
      1,
      _ => @strategy.RunIssue::ForeignCandidate,
      with_local=Some((installed, dispatch_issue, estimate_issue)),
    )
    .map_err(issue => Assembly(issue))
    .bind(modules => {
      @local_driver.install_local_task_rates(
        installed,
        rates.fixed_ms,
        rates.per_row_ms,
        rates.per_wire_byte_ms,
        rates.per_pair_ms,
        rates.schedule_work,
        rates.offer_work,
      )
      .map_err(issue => LocalComputeHostIssue::Estimate(issue))
      .bind(_ => {
        @builtin.open_configured_compute_host(
          modules, registry, capacity, dispatch_entries, dispatch_name_bytes, 1,
        ).map_err(issue => Host(issue))
      })
    })
    .bind(host => {
      match search {
        None => Ok(host)
        Some(search) =>
          @host_driver.configure_compute_host_estimates(
            @builtin.configured_host_runtime(host),
            search.fractions,
            search.limits,
            0,
          )
          .map_err(issue => Planning(issue))
          .map(_ => host)
      }
    })
  })
}
