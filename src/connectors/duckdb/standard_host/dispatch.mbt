///|
/// Standard bounded DuckDB/Local Host configuration. Application entrypoints
/// supply checked Programs, registrations, generated plans, and physical
/// adapters without replacing this selection or dispatch authority.
/// Bounded application configuration; no source connection, SQL callback or
/// completion injection. Generated sequences retain their exact checked owners.
pub(all) struct TaskDispatchLimits {
  input_entries : Int32
  input_name_bytes : Int32
  candidate_work : Int32
  capacity : @connector.FixedComputeCapacity
  local_execution : @execution.SequenceExecutionLimits
  guards : @execution.FixedInputGuardMeasureLimits
  native_query : @duckdb.NativeQueryLimits
  join_validation : @execution.FixedJoinValidationLimits
  native : @duckdb_compute.DuckDBComputeLimits
  transport : @duckdb.TransportFrameBudget
}

///|
struct StrategyHostDispatch {
  installation : @builtin.ConfiguredComputeHost[@strategy.RunIssue]
  modules : @builtin.ConfiguredComputeModules[@strategy.RunIssue]
  run : @strategy.CapturedDAG
  driver : @host_driver.DispatchDriver
  local_registration : @connector.CapabilityRegistration
  native_registration : @connector.CapabilityRegistration
  runtime : @host_driver.ComputeHost[Unit, @strategy.RunIssue]
  limits : TaskDispatchLimits
}

///|
struct TaskDispatch {
  owner : StrategyHostDispatch
  prepared : @host_driver.PreparedTaskDispatch
}

///|
pub(all) enum DispatchIssue {
  InvalidConfiguration
  NoStrategy
  ForeignSelection
  PendingTask
  StaleTask
  Run(@strategy.RunIssue)
  Candidate(@connector.FixedComputeIssue)
  NativeCandidate(@duckdb_compute.DuckDBComputeCandidateIssue)
  Search(@strategy.SearchIssue)
  EstimateOverflow
  JoinPreparation(@duckdb.FixedJoinInputIssue)
}

///|
pub fn DispatchIssue::is_data_rejection(self : Self) -> Bool {
  self is Run(issue) && issue.is_data_rejection()
}

///|
pub fn configure_strategy_dispatch(
  run : @strategy.CapturedDAG,
  registry : @connector.CapabilityRegistry,
  local_registration : @connector.CapabilityRegistration,
  native_registration : @connector.CapabilityRegistration,
  generated : Array[@execution.GeneratedSequence],
  limits : TaskDispatchLimits,
) -> Result[StrategyHostDispatch, DispatchIssue] {
  let graph = @strategy.captured_dag_graph(run)
  if generated.length() !=
    @strategy.graph_task_count(graph) -
    @strategy.captured_compute_first_task(run) ||
    limits.input_entries < 0 ||
    limits.input_name_bytes < 0 ||
    limits.candidate_work < 1 ||
    limits.join_validation.max_rows < 0 ||
    limits.join_validation.max_work < 0 ||
    limits.join_validation.max_entries < 0 ||
    !@connector.capability_registration_matches(local_registration, registry) ||
    !@connector.capability_registration_matches(native_registration, registry) ||
    physical_equal(local_registration, native_registration) {
    return Err(InvalidConfiguration)
  }
  let driver = @host_driver.open_dispatch_driver(run)
  let modules = match
    @builtin.configure_compute_modules(
      driver,
      registry,
      2,
      _issue => wrap_issue(InvalidConfiguration),
      with_local=Some(
        (
          local_registration,
          {
            sequences: generated,
            managed_providers: [],
            managed_capacity: limits.capacity,
            execution: limits.local_execution,
            measurement: limits.guards,
            max_work: limits.candidate_work,
          },
          issue => wrap_issue(local_dispatch_issue(issue)),
          issue => wrap_issue(local_estimate_issue(issue)),
        ),
      ),
      with_duckdb=Some(
        (
          native_registration,
          {
            sequences: generated.map(
              @execution.generated_completion_preparation,
            ),
            limits: {
              capacity: limits.capacity,
              query: limits.native_query,
              join_validation: limits.join_validation,
              candidate_work: limits.candidate_work,
              execution: limits.native,
              transport: limits.transport,
            },
          },
          issue => wrap_issue(duckdb_dispatch_issue(issue)),
          issue => wrap_issue(duckdb_estimate_issue(issue)),
        ),
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(unwrap_issue(issue))
  }
  let installation = match
    @builtin.open_configured_compute_host(
      modules,
      registry,
      limits.capacity,
      limits.input_entries,
      limits.input_name_bytes,
      2,
    ) {
    Ok(value) => value
    Err(issue) => return Err(compute_host_issue(issue))
  }
  let runtime = @builtin.configured_host_runtime(installation)
  Ok({
    installation,
    modules,
    run,
    driver,
    local_registration,
    native_registration,
    runtime,
    limits,
  })
}

///|
/// The same actual Local and DuckDB modules before Source acquisition. This
/// record owns immutable configuration DATA, not an admission or cleanup
/// engine. The caller funds construction on its original preparation owner.
struct StrategyDispatchPreparation {
  graph : @strategy.CheckedDAG
  ledger : @resources.Ledger
  registry : @connector.CapabilityRegistry
  local_registration : @connector.CapabilityRegistration
  native_registration : @connector.CapabilityRegistration
  local_preparation : @local_driver.LocalDispatchPreparation
  local_offer : @local_driver.LocalDispatchOffer
  native : @duckdb_driver.DuckDBDispatchPreparation
  limits : TaskDispatchLimits
}

///|
/// The Resident Site selects the declared Local and DuckDB implementations
/// in the original registry order.
pub fn prepare_declared_strategy_dispatch(
  graph : @strategy.CheckedDAG,
  ledger : @resources.Ledger,
  generated : Array[@execution.GeneratedSequence],
  limits : TaskDispatchLimits,
  local_original~ : (
    @connector.CapabilityRegistry,
    @local_driver.LocalDispatchPreparation,
  )? = None,
) -> Result[StrategyDispatchPreparation, DispatchIssue] {
  let local_capability = @builtin.local_compute_capability
  let duckdb_capability = @builtin.duckdb_compute_capability
  let prepared_registry = match local_original {
    Some((registry, _)) => Ok(registry)
    None =>
      @connector.prepare_capability_registry(
        [local_capability, duckdb_capability],
        2,
        100,
      )
  }
  guard prepared_registry is Ok(registry) &&
    @connector.capability_registration_for_key(registry, local_capability.name)
    is Some(local_registration) &&
    @connector.capability_registration_for_key(registry, duckdb_capability.name)
    is Some(duckdb_registration) else {
    return Err(InvalidConfiguration)
  }
  prepare_strategy_dispatch(
    graph,
    ledger,
    registry,
    local_registration,
    duckdb_registration,
    generated,
    limits,
    local_prepared=local_original.map(pair => pair.1),
  )
}

///|
pub fn prepare_strategy_dispatch(
  graph : @strategy.CheckedDAG,
  ledger : @resources.Ledger,
  registry : @connector.CapabilityRegistry,
  local_registration : @connector.CapabilityRegistration,
  native_registration : @connector.CapabilityRegistration,
  generated : Array[@execution.GeneratedSequence],
  limits : TaskDispatchLimits,
  local_prepared~ : @local_driver.LocalDispatchPreparation? = None,
  local_retained_output~ : (
    @local.LocalImportLimits,
    @local.LocalExportLimits,
    Int64?,
  )? = None,
  native_retained_output~ : (Int64, Int64?)? = None,
) -> Result[StrategyDispatchPreparation, DispatchIssue] {
  if generated.length() !=
    @strategy.graph_task_count(graph) - @strategy.graph_captured_prefix(graph) ||
    limits.input_entries < 0 ||
    limits.input_name_bytes < 0 ||
    limits.candidate_work < 1 ||
    limits.join_validation.max_rows < 0 ||
    limits.join_validation.max_work < 0 ||
    limits.join_validation.max_entries < 0 ||
    !@connector.capability_registration_matches(local_registration, registry) ||
    !@connector.capability_registration_matches(native_registration, registry) ||
    physical_equal(local_registration, native_registration) {
    return Err(InvalidConfiguration)
  }
  // Both backends consume one snapshot of the caller's original sequence
  // inventory. Callback reentry cannot give them different task selections.
  let original_sequences = generated.copy()
  let native = match
    @duckdb_driver.prepare_duckdb_dispatch_plan(
      graph,
      ledger,
      registry,
      native_registration,
      original_sequences.map(@execution.generated_completion_preparation),
      {
        capacity: limits.capacity,
        query: limits.native_query,
        join_validation: limits.join_validation,
        candidate_work: limits.candidate_work,
        execution: limits.native,
        transport: limits.transport,
      },
      retained_output=native_retained_output,
    ) {
    Ok(value) => value
    Err(issue) => return Err(duckdb_dispatch_issue(issue))
  }
  let local_preparation = match local_prepared {
    Some(original) => original
    None => {
      let (checked, owners) = @duckdb_driver.duckdb_dispatch_prepared_task_owners(
        native,
      )
      match
        @local_driver.prepare_local_dispatch_plan(
          graph,
          registry,
          local_registration,
          original_sequences,
          limits.local_execution,
          limits.guards,
          limits.candidate_work,
          coverage=CombinedPrepared(checked, owners),
          managed_capacity=limits.capacity,
          inputs=local_retained_output.map(value => (value.0, value.2)),
          output=local_retained_output.map(value => (value.1, value.2)),
        ) {
        Ok(value) => value
        Err(issue) => return Err(local_dispatch_issue(issue))
      }
    }
  }
  Ok({
    graph,
    ledger,
    registry,
    local_registration,
    native_registration,
    local_preparation,
    local_offer: match local_prepared {
      Some(_) => ManagedOffer
      None => MaterializedOffer
    },
    native,
    limits,
  })
}

///|
/// Expose the exact selected Local envelope before the captured input exists.
/// It does not include Native source/database backing or initial constructors.
pub fn strategy_dispatch_preparation_local_capacity(
  original : StrategyDispatchPreparation,
  task : Int32,
) -> @strategy.PhysicalEnvelope? {
  @local_driver.local_dispatch_preparation_task_capacity(
    original.local_preparation,
    task,
  )
}

///|
/// Bind the same graph, parent Ledger, module originals and sealed IO policies.
/// Estimates/search keep their existing actual Run and currentness boundaries.
pub fn bind_strategy_dispatch(
  run : @strategy.CapturedDAG,
  original : StrategyDispatchPreparation,
) -> Result[StrategyHostDispatch, DispatchIssue] {
  if !physical_equal(@strategy.captured_dag_graph(run), original.graph) ||
    !physical_equal(@strategy.captured_dag_ledger(run), original.ledger) {
    return Err(ForeignSelection)
  }
  let driver = @host_driver.open_dispatch_driver(run)
  let native = match
    @duckdb_driver.bind_duckdb_dispatch_plan(driver, original.native) {
    Ok(value) => value
    Err(issue) => return Err(duckdb_dispatch_issue(issue))
  }
  let local_preparation = match
    @local_driver.bind_local_dispatch_plan(
      driver,
      original.local_preparation,
      offer=original.local_offer,
    ) {
    Ok(value) => value
    Err(issue) => return Err(local_dispatch_issue(issue))
  }
  let modules = match
    @builtin.assemble_configured_compute_modules(
      driver,
      original.registry,
      2,
      _ => wrap_issue(InvalidConfiguration),
      with_local=Some(
        (
          local_preparation,
          issue => wrap_issue(local_dispatch_issue(issue)),
          issue => wrap_issue(local_estimate_issue(issue)),
        ),
      ),
      with_duckdb=Some(
        (
          native,
          issue => wrap_issue(duckdb_dispatch_issue(issue)),
          issue => wrap_issue(duckdb_estimate_issue(issue)),
        ),
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(unwrap_issue(issue))
  }
  let installation = match
    @builtin.open_configured_compute_host(
      modules,
      original.registry,
      original.limits.capacity,
      original.limits.input_entries,
      original.limits.input_name_bytes,
      2,
    ) {
    Ok(value) => value
    Err(issue) => return Err(compute_host_issue(issue))
  }
  Ok({
    installation,
    modules,
    run,
    driver,
    local_registration: original.local_registration,
    native_registration: original.native_registration,
    runtime: @builtin.configured_host_runtime(installation),
    limits: original.limits,
  })
}

///|
/// Select the existing Local materializing path before any offer escapes.
/// Native storage remains an implementation of its retention callbacks;
/// selection and completion still belong to the common dispatch owner.
pub fn configure_dispatch_local_retained_output(
  host : StrategyHostDispatch,
  imports : @local.LocalImportLimits,
  output : @local.LocalExportLimits,
  milliseconds : Int64?,
) -> Result[Unit, DispatchIssue] {
  guard @builtin.configured_local_module(host.modules) is Some(installed) else {
    return Err(InvalidConfiguration)
  }
  match
    @local_driver.configure_local_retained_inputs(
      installed, imports, milliseconds,
    ) {
    Err(issue) => return Err(local_dispatch_issue(issue))
    Ok(_) => ()
  }
  @local_driver.configure_local_retained_output(installed, output, milliseconds).map_err(
    local_dispatch_issue,
  )
}

///|
/// Expose the installed Local module's exact capacity formula to a Host that
/// makes an explicit strategy choice before starting the native runtime.
pub fn prepare_dispatch_local_offer(
  host : StrategyHostDispatch,
  task : Int32,
  milliseconds : Int64?,
) -> Result[@strategy.TaskOffer, DispatchIssue] {
  guard @builtin.configured_local_module(host.modules) is Some(installed) else {
    return Err(InvalidConfiguration)
  }
  @local_driver.estimate_local_dispatch_offer(
    installed,
    task,
    [{ work_slots: [0, 1, 2, 3, 4], milliseconds, }],
    host.limits.candidate_work,
  ).map_err(local_dispatch_issue)
}

///|
/// The original registration and revision, before preparing fixed row inputs.
pub fn select_next_dispatch(
  host : StrategyHostDispatch,
) -> Result[
  (Int32, @strategy.StrategyRevision, @connector.CapabilityRegistration)?,
  DispatchIssue,
] {
  @host_driver.select_next_compute_task(host.runtime).map_err(
    compute_host_issue,
  )
}

///|
/// Prepare only the next checked-ready task, against its actual completed input.
pub fn prepare_next_dispatch(
  host : StrategyHostDispatch,
) -> Result[TaskDispatch?, DispatchIssue] {
  match select_next_dispatch(host) {
    Err(issue) => Err(issue)
    Ok(None) => Ok(None)
    Ok(Some((task, revision, _))) =>
      prepare_selected_dispatch(host, task, revision).map(value => Some(value))
  }
}

///|
pub fn prepare_selected_dispatch(
  host : StrategyHostDispatch,
  task : Int32,
  revision : @strategy.StrategyRevision,
  borrow_managed~ : @strategy.CapturedManagedRelationRead? = None,
) -> Result[TaskDispatch, DispatchIssue] {
  @host_driver.prepare_selected_compute_task(
    host.runtime,
    (),
    task,
    revision,
    borrow_managed~,
  )
  .map(prepared => { owner: host, prepared, })
  .map_err(compute_host_issue)
}

///|
fn compute_host_issue(
  issue : @host_driver.ComputeHostIssue[@strategy.RunIssue],
) -> DispatchIssue {
  match issue {
    ForeignInstallation => InvalidConfiguration
    Installation(_) => InvalidConfiguration
    Estimate(issue) => adaptive_estimate_issue(issue)
    Dispatch(NoStrategy) => NoStrategy
    Dispatch(Dispatch(issue)) => dispatch_driver_issue(issue)
    Dispatch(MissingImplementation) => ForeignSelection
    Dispatch(Implementation(issue)) => unwrap_issue(issue)
  }
}

///|
pub fn dispatch_excluded_realizations(
  host : StrategyHostDispatch,
  max_work : Int32,
) -> Result[
  Array[(Int32, String, String)],
  @host_driver.ComputeDiagnosticsIssue,
] {
  @host_driver.compute_host_exclusions(host.runtime, max_work)
}

///|
fn dispatch_driver_issue(issue : @host_driver.DispatchIssue) -> DispatchIssue {
  match issue {
    PendingTask => PendingTask
    StaleTask => StaleTask
    Run(issue) => Run(issue)
    Candidate(issue) => Candidate(issue)
  }
}

///|
pub fn execute_synchronous_dispatch(
  dispatch : TaskDispatch,
) -> Result[Unit, DispatchIssue] {
  @builtin.execute_configured_in_process(
    dispatch.owner.installation,
    dispatch.prepared,
  ).map_err(configured_dispatch_issue)
}

///|
/// Return the selected Local operations before their completion callback.
/// The native owner must retain and seal the output before invoking complete.
pub fn take_local_dispatch(
  dispatch : TaskDispatch,
) -> Result[@local_driver.LocalDispatchOperations, DispatchIssue] {
  @builtin.dispatch_local(
    dispatch.owner.modules,
    @host_driver.compute_host_dispatch(dispatch.owner.runtime),
    dispatch.prepared,
  ).map_err(configured_dispatch_issue)
}

///|
pub fn take_native_dispatch(
  dispatch : TaskDispatch,
) -> Result[@duckdb_driver.StrategyComputeHostConfiguration, DispatchIssue] {
  @builtin.dispatch_duckdb(
    dispatch.owner.modules,
    @host_driver.compute_host_dispatch(dispatch.owner.runtime),
    dispatch.prepared,
  ).map_err(configured_dispatch_issue)
}

///|
fn configured_dispatch_issue(
  issue : @builtin.ConfiguredDispatchIssue[@strategy.RunIssue],
) -> DispatchIssue {
  match issue {
    MissingImplementation => InvalidConfiguration
    Implementation(issue) => unwrap_issue(issue)
  }
}

///|
pub fn dispatch_task(dispatch : TaskDispatch) -> Int32 {
  @host_driver.prepared_task_index(dispatch.prepared)
}

///|
/// Report the same revision and task used by the installed dispatch.
pub fn record_dispatch_selection(
  dispatch : TaskDispatch,
) -> Result[Unit, DispatchIssue] {
  @strategy.record_captured_strategy_selection(
    dispatch.owner.run,
    dispatch_task(dispatch),
    @host_driver.prepared_task_revision(dispatch.prepared),
  ).map_err(issue => Run(issue))
}

///|
/// Exact selected registration for transport dispatch, not a backend category.
pub fn dispatch_registration(
  dispatch : TaskDispatch,
) -> @connector.CapabilityRegistration? {
  Some(@host_driver.prepared_task_registration(dispatch.prepared))
}

///|
pub fn dispatch_local_registration(
  host : StrategyHostDispatch,
) -> @connector.CapabilityRegistration {
  host.local_registration
}

///|
pub fn dispatch_duckdb_registration(
  host : StrategyHostDispatch,
) -> @connector.CapabilityRegistration {
  host.native_registration
}

///|
pub fn dispatch_is_resident(dispatch : TaskDispatch) -> Bool {
  dispatch_resource_binding(dispatch) is Some(_)
}

///|
/// The exact selected resource, not a connector name or content identity.
pub fn dispatch_resource_binding(
  dispatch : TaskDispatch,
) -> @connector.ResourceBinding? {
  @strategy.strategy_resident_profile(
    @host_driver.prepared_task_revision(dispatch.prepared),
    @host_driver.prepared_task_index(dispatch.prepared),
  ).map(@strategy.resident_profile_resource_binding)
}

///|
pub fn dispatch_run(host : StrategyHostDispatch) -> @strategy.CapturedDAG {
  host.run
}

///|
pub fn dispatch_configured_compute(
  host : StrategyHostDispatch,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  host.installation
}

///|
/// The actual configured subset, not every implementation present in the build.
pub fn dispatch_module_keys(host : StrategyHostDispatch) -> Array[String] {
  @builtin.configured_compute_module_keys(host.modules)
}

///|
pub fn stop_strategy_dispatch(host : StrategyHostDispatch) -> Unit {
  @host_driver.stop_dispatch_driver(host.driver)
}

///|
priv suberror ExampleDispatchFailure {
  Failure(DispatchIssue)
}

///|
fn wrap_issue(issue : DispatchIssue) -> @strategy.RunIssue {
  Implementation(ExampleDispatchFailure::Failure(issue))
}

///|
fn unwrap_issue(issue : @strategy.RunIssue) -> DispatchIssue {
  match issue {
    Implementation(ExampleDispatchFailure::Failure(value)) => value
    _ => Run(issue)
  }
}

///|
/// Expose the standard installed implementation set.
pub fn dispatch_installation(
  value : StrategyHostDispatch,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  value.installation
}

///|
pub fn configure_dispatch_retained_output(
  value : StrategyHostDispatch,
  max_file_bytes : Int64,
  file_work_ms : Int64?,
) -> Result[Unit, DispatchIssue] {
  guard @builtin.configured_duckdb_module(value.modules) is Some(installed) else {
    return Err(InvalidConfiguration)
  }
  @duckdb_driver.configure_duckdb_retained_output(
    installed, max_file_bytes, file_work_ms,
  ).map_err(duckdb_dispatch_issue)
}
