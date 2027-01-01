///|
pub(all) enum LocalComputePreparationIssue {
  Registry
  Dispatch(@local_driver.LocalDispatchIssue)
}

///|
/// Select the installed Local capability and prepare dispatch from the
/// admitted graph. The caller supplies its original physical capacity.
pub fn prepare_local_compute_dispatch(
  graph : @strategy.CheckedDAG,
  sequences : Array[@execution.GeneratedSequence],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  capacity : @connector.FixedComputeCapacity,
  max_work : Int32,
  managed_providers~ : Array[@local.ManagedProvider] = [],
  inputs~ : (@local.LocalImportLimits, Int64?)? = None,
  metadata~ : @local_driver.LocalManagedMetadataLimits? = None,
  output~ : (@local.LocalExportLimits, Int64?)? = None,
  work_policy~ : @local_driver.LocalWorkPolicy = Unspecified,
  compute_capabilities~ : Array[@connector.CapabilityDescription] = [],
  meter_input_transfers~ : Bool = false,
) -> Result[
  (@connector.CapabilityRegistry, @local_driver.LocalDispatchPreparation),
  LocalComputePreparationIssue,
] {
  let declared = @builtin.local_compute_capability
  let capabilities = [declared, ..compute_capabilities]
  guard @connector.prepare_capability_registry(
      capabilities,
      capabilities.length(),
      max_work,
    )
    is Ok(registry) &&
    @connector.capability_registration_for_key(registry, declared.name)
    is Some(registration) else {
    return Err(Registry)
  }
  @local_driver.prepare_local_dispatch_plan(
    graph,
    registry,
    registration,
    sequences,
    execution,
    measurement,
    max_work,
    coverage=RequireLocalOwners,
    managed_capacity=capacity,
    managed_providers~,
    inputs~,
    metadata~,
    output~,
    work_policy~,
    meter_input_transfers~,
  )
  .map(plan => (registry, plan))
  .map_err(issue => LocalComputePreparationIssue::Dispatch(issue))
}

///|
/// Dispose of an admitted DAG whose dispatch never started. Planning charges
/// remain on the original Ledger.
pub fn stop_unstarted_local_compute(run : @strategy.CapturedDAG) -> Unit {
  @strategy.stop_captured_dag(run)
  @strategy.refresh_captured_retention(run)
}

///|
struct LocalComputeRates {
  fixed_ms : Int64
  per_row_ms : Int64
  per_wire_byte_ms : Int64
  per_pair_ms : Int64
  schedule_work : Int32
  offer_work : Int32
}

///|
/// A fixed-duration installation does not charge variable work coefficients.
pub fn local_compute_rates(
  fixed_ms : Int64,
  schedule_work : Int32,
  offer_work : Int32,
  per_row_ms~ : Int64 = 0L,
  per_wire_byte_ms~ : Int64 = 0L,
  per_pair_ms~ : Int64 = 0L,
) -> LocalComputeRates {
  {
    fixed_ms,
    per_row_ms,
    per_wire_byte_ms,
    per_pair_ms,
    schedule_work,
    offer_work,
  }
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
  search : @strategy.SearchLimits?,
  dispatch_issue : (@local_driver.LocalDispatchIssue) -> @strategy.RunIssue,
  estimate_issue : (@local_driver.LocalEstimateIssue) -> @strategy.RunIssue,
  captured_effect~ : @strategy.CapturedEffectRunDAG? = None,
) -> Result[
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  LocalComputeHostIssue,
] {
  let driver = @host_driver.open_dispatch_driver(run)
  let binding = match captured_effect {
    None =>
      @local_driver.bind_local_dispatch_plan(
        driver,
        dispatch,
        offer=MaterializedOffer,
      )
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
      guard search is Some(limits) else { return Ok(host) }
      let task_count = @strategy.graph_task_count(
        @strategy.captured_dag_graph(run),
      )
      let first_compute = @strategy.captured_compute_first_task(run)
      @host_driver.configure_compute_host_estimates(
        @builtin.configured_host_runtime(host),
        Array::make(task_count - first_compute, Some(1000)),
        limits,
        0,
      )
      .map_err(issue => Planning(issue))
      .map(_ => host)
    })
  })
}
