///|
/// Concrete connector installation, not common Host or source configuration.
pub(all) struct DuckDBDispatchLimits {
  capacity : @connector.FixedComputeCapacity
  query : @duckdb.NativeQueryLimits
  join_validation : @execution.FixedJoinValidationLimits
  candidate_work : Int32
  execution : @compute.DuckDBComputeLimits
  transport : @duckdb.TransportFrameBudget
}

///|
struct DuckDBDispatchModule {
  preparation : DuckDBDispatchPreparation
  run : @strategy.CapturedDAG
  registry : @connector.CapabilityRegistry
  registration : @connector.CapabilityRegistration
  sequences : Array[@execution.CompletionPreparation]
  limits : DuckDBDispatchLimits
  rejections : Array[(String?, String?)]
  channel : @host.DispatchChannel[StrategyComputeHostConfiguration]
  resident_estimates : Array[DuckDBResidentEstimates]
  mut estimate_configuration : DuckDBEstimateConfiguration?
  mut retained_output : (Int64, Int64?)?
  mut output_policy_sealed : Bool
}

///|
pub(all) enum DuckDBDispatchIssue {
  InvalidConfiguration
  ForeignSelection
  Run(@strategy.RunIssue)
  Candidate(@connector.FixedComputeIssue)
  NativeCandidate(@compute.DuckDBComputeCandidateIssue)
  JoinPreparation(@duckdb.FixedJoinInputIssue)
  Dispatch(@host.DispatchIssue)
}

///|
/// Original static module inputs and results. Preparation charges its actual
/// parent Ledger before compiling each selected task, without opening a Run,
/// source, database, channel or physical attempt. Binding retains these same
/// originals and never repeats the compiler work or its consumed planning.
struct DuckDBDispatchPreparation {
  graph : @strategy.CheckedDAG
  ledger : @resources.Ledger
  registry : @connector.CapabilityRegistry
  registration : @connector.CapabilityRegistration
  sequences : Array[@execution.CompletionPreparation]
  limits : DuckDBDispatchLimits
  rejections : Array[(String?, String?)]
  retained_output : (Int64, Int64?)?
}

///|
pub fn prepare_duckdb_dispatch_plan(
  graph : @strategy.CheckedDAG,
  ledger : @resources.Ledger,
  registry : @connector.CapabilityRegistry,
  registration : @connector.CapabilityRegistration,
  sequences : Array[@execution.CompletionPreparation],
  limits : DuckDBDispatchLimits,
  retained_output~ : (Int64, Int64?)? = None,
) -> Result[DuckDBDispatchPreparation, DuckDBDispatchIssue] {
  if retained_output is Some((bytes, milliseconds)) &&
    (
      bytes <= 0L ||
      bytes > 2147483647L ||
      (milliseconds is Some(ms) && ms < 0L)
    ) {
    return Err(InvalidConfiguration)
  }
  let first = @strategy.graph_captured_prefix(graph)
  if sequences.length() != @strategy.graph_task_count(graph) - first ||
    limits.candidate_work < 1 ||
    limits.join_validation.max_rows < 0 ||
    limits.join_validation.max_work < 0 ||
    limits.join_validation.max_entries < 0 ||
    !@connector.capability_registration_matches(registration, registry) ||
    !@connector.capability_description(registration).fixed_compute {
    return Err(InvalidConfiguration)
  }
  let original_sequences = sequences.copy()
  let rejections = []
  for index, sequence in original_sequences {
    if !(@strategy.graph_task_owner(graph, first + index) is Some(owner) &&
      physical_equal(owner, @execution.completion_preparation_owner(sequence))) {
      return Err(InvalidConfiguration)
    }
    match @resources.charge_planning(ledger, limits.candidate_work) {
      Ok(_) => ()
      Err(issue) => return Err(Run(Physical(issue)))
    }
    if duckdb_task_obligation_refusal(graph, first + index) is Some(reason) {
      rejections.push((Some(reason), Some(reason)))
      continue
    }
    // The native compiler emits the whole checked Unit. Proper intervals use
    // the installed Local candidate, including intervals with several steps.
    if !@strategy.graph_task_covers_unit(graph, first + index) {
      rejections.push(
        (Some("unsupported_selected_step"), Some("unsupported_selected_step")),
      )
    } else {
      rejections.push(
        (
          @compute.duckdb_compute_static_rejection(
            @execution.completion_preparation_owner(sequence),
            limits.capacity,
            limits.query,
          ),
          @compute.duckdb_resident_static_rejection(
            @execution.completion_preparation_owner(sequence),
          ),
        ),
      )
    }
  }
  Ok({
    graph,
    ledger,
    registry,
    registration,
    sequences: original_sequences,
    limits,
    rejections,
    retained_output,
  })
}

///|
pub fn bind_duckdb_dispatch_plan(
  driver : @host.DispatchDriver,
  original : DuckDBDispatchPreparation,
) -> Result[DuckDBDispatchModule, DuckDBDispatchIssue] {
  bind_duckdb_dispatch_original(driver, original, true)
}

///|
fn bind_duckdb_dispatch_original(
  driver : @host.DispatchDriver,
  original : DuckDBDispatchPreparation,
  policy_sealed : Bool,
) -> Result[DuckDBDispatchModule, DuckDBDispatchIssue] {
  let run = @host.dispatch_driver_run(driver)
  if !physical_equal(@strategy.captured_dag_graph(run), original.graph) ||
    !physical_equal(@strategy.captured_dag_ledger(run), original.ledger) {
    return Err(ForeignSelection)
  }
  let channel = match
    @host.open_dispatch_channel(
      driver,
      original.registry,
      original.registration,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Dispatch(issue))
  }
  Ok({
    preparation: original,
    run,
    registry: original.registry,
    registration: original.registration,
    sequences: original.sequences,
    limits: original.limits,
    rejections: original.rejections,
    channel,
    resident_estimates: [],
    estimate_configuration: None,
    retained_output: original.retained_output,
    output_policy_sealed: policy_sealed,
  })
}

///|
/// Exact configuration DATA only, not a task, capacity grant or cleanup ACK.
pub fn duckdb_dispatch_original_preparation(
  installed : DuckDBDispatchModule,
) -> DuckDBDispatchPreparation {
  installed.preparation
}

///|
/// Existing late-configuration caller until its preparation migrates. The
/// static compiler and planning charge have only the original implementation.
pub fn prepare_duckdb_dispatch_module(
  driver : @host.DispatchDriver,
  registry : @connector.CapabilityRegistry,
  registration : @connector.CapabilityRegistration,
  sequences : Array[@execution.CompletionPreparation],
  limits : DuckDBDispatchLimits,
) -> Result[DuckDBDispatchModule, DuckDBDispatchIssue] {
  let run = @host.dispatch_driver_run(driver)
  let original = match
    prepare_duckdb_dispatch_plan(
      @strategy.captured_dag_graph(run),
      @strategy.captured_dag_ledger(run),
      registry,
      registration,
      sequences,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  bind_duckdb_dispatch_original(driver, original, false)
}

///|
fn duckdb_dispatch_task_slot(
  installed : DuckDBDispatchModule,
  task : Int32,
) -> Int32 {
  task - @strategy.captured_compute_first_task(installed.run)
}

///|
/// Diagnostics for this exact installation. Runtime owner/liveness/capacity
/// binding remains mandatory even when static rejection is absent.
pub fn duckdb_dispatch_rejection(
  installed : DuckDBDispatchModule,
  task : Int32,
  resident~ : Bool = false,
) -> String? {
  guard installed.rejections.get(duckdb_dispatch_task_slot(installed, task))
    is Some(reasons) else {
    return Some("invalid_task")
  }
  if resident {
    reasons.1
  } else {
    reasons.0
  }
}

///|
fn duckdb_task_obligation_refusal(
  graph : @strategy.CheckedDAG,
  task : Int32,
) -> String? {
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return Some("invalid_task")
  }
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(check) {
      match check {
        GroupExecution(_)
        | JoinOutputLimit(_)
        | JoinRowOrder(_)
        | JoinInputValidation(_)
        | JoinIdentity(_) => ()
        _ => return Some("unsupported_execution_obligation")
      }
    }
  }
  None
}

///|
pub fn duckdb_dispatch_prepared_task_owners(
  original : DuckDBDispatchPreparation,
) -> (@strategy.CheckedDAG, ArrayView[Bool]) {
  (original.graph, original.rejections.map(reasons => reasons.0 is None)[:])
}

///|
pub fn prepare_duckdb_dispatch(
  installed : DuckDBDispatchModule,
  task : Int32,
  revision : @strategy.StrategyRevision,
  request : @connector.FixedComputeRequest,
) -> Result[@host.DispatchWork, DuckDBDispatchIssue] {
  guard installed.sequences.get(duckdb_dispatch_task_slot(installed, task))
    is Some(sequence) else {
    return Err(ForeignSelection)
  }
  if !physical_equal(
      @connector.fixed_compute_request_owner(request),
      @execution.completion_preparation_owner(sequence),
    ) ||
    !(@strategy.captured_dag_strategy(installed.run) is Some(current) &&
    physical_equal(current, revision)) ||
    !(@strategy.strategy_registration(revision, task) is Some(selected) &&
    physical_equal(selected, installed.registration)) ||
    !@connector.capability_registration_available(installed.registration) {
    return Err(ForeignSelection)
  }
  if duckdb_dispatch_rejection(installed, task) is Some(_) ||
    (
      @strategy.strategy_resident_profile(revision, task) is Some(_) &&
      duckdb_dispatch_rejection(installed, task, resident=true) is Some(_)
    ) {
    return Err(ForeignSelection)
  }
  let preparation = match
    @compute.prepare_duckdb_dispatch_candidate(
      installed.registry,
      installed.registration,
      request,
      installed.limits.query,
      installed.limits.join_validation,
      @strategy.captured_task_join_output_limit(installed.run, task, 0),
      installed.limits.candidate_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(NativeCandidate(issue))
  }
  if @compute.duckdb_dispatch_preflight_work(preparation) is Some(work) {
    match
      @resources.charge_planning(
        @strategy.captured_dag_ledger(installed.run),
        work,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Run(Physical(issue)))
    }
  }
  let selected = match @compute.bind_duckdb_dispatch_candidate(preparation) {
    Ok(value) => value
    Err(Native(JoinPreparation(issue))) => {
      @strategy.stop_captured_dag(installed.run)
      return Err(JoinPreparation(issue))
    }
    Err(Native(issue)) => return Err(NativeCandidate(issue))
    Err(Selection(issue)) => return Err(Candidate(issue))
    Err(NotSelected) => return Err(ForeignSelection)
  }
  let choice = @compute.duckdb_selected_compute_choice(selected)
  let candidate = @compute.duckdb_selected_compute_candidate(selected)
  guard @connector.fixed_compute_choice_payload(choice, candidate)
    is Some(query) else {
    return Err(ForeignSelection)
  }
  let mut width = @duckdb.fixed_compute_output_column_count(query)
  for port in 0..<@duckdb.fixed_compute_import_count(query) {
    guard @duckdb.fixed_compute_import(query, port) is Some(input) else {
      return Err(ForeignSelection)
    }
    width = Int32::max(width, @duckdb.fixed_import_column_count(input))
  }
  @host.stage_dispatch_work(
    installed.channel,
    task,
    revision,
    request,
    configure_strategy_compute_host(
      installed.run,
      task,
      configure_compute_host(
        choice,
        candidate,
        sequence,
        installed.limits.execution,
        installed.limits.transport.for_width(width),
      ),
      output_file_bytes=installed.retained_output
        .map(policy => policy.0)
        .unwrap_or(0L),
    ),
  ).map_err(issue => Dispatch(issue))
}

///|
pub fn[C, E] take_duckdb_dispatch(
  installed : DuckDBDispatchModule,
  host : @host.DispatchHost[C, E],
  task : @host.PreparedTaskDispatch,
) -> Result[StrategyComputeHostConfiguration, DuckDBDispatchIssue] {
  @host.take_installed_task(host, task, installed.channel).map_err(issue => {
    Dispatch(issue)
  })
}

///|
/// Prepare the next unary managed task inside the installed DuckDB module.
/// The standard dispatcher supplies only the exact predecessor completion;
/// this function constructs the receiving request, compiles the registered
/// candidate, compares it and fixes the common completion configuration.
pub fn prepare_duckdb_managed_dispatch(
  installed : DuckDBDispatchModule,
  outputs : Array[@execution.ManagedCompletedOutput[Int32]],
  obligations : @execution.ManagedObligations,
  output_file_bytes : Int64,
) -> Result[
  ManagedStrategyComputeHostConfiguration[Int32]?,
  DuckDBDispatchIssue,
] {
  guard @strategy.next_captured_task(installed.run) is Some(task) &&
    installed.sequences.get(duckdb_dispatch_task_slot(installed, task))
    is Some(sequence) &&
    @connector.capability_registration_available(installed.registration) else {
    return Err(ForeignSelection)
  }
  let graph = @strategy.captured_dag_graph(installed.run)
  if !@strategy.graph_task_covers_unit(graph, task) {
    return Ok(None)
  }
  guard @strategy.graph_task_input_origins(graph, task) is Some(origins) else {
    return Err(ForeignSelection)
  }
  let inputs = []
  for index, output in outputs {
    match
      @strategy.captured_managed_task_input(
        installed.run,
        task,
        output,
        // Binding a checked schema is connector metadata work. Native-query
        // entries and SQL bytes bound compilation, not producer-name matching.
        limits=Some(
          @execution.producer_read_visit_limits(
            installed.limits.execution.metadata_work,
            installed.limits.execution.completion_name_bytes,
          ),
        ),
        input_index=index,
      ) {
      Ok(value) => inputs.push(value)
      Err(issue) => return Err(Run(issue))
    }
  }
  let request = match
    @connector.prepare_managed_fixed_compute_request(
      @execution.completion_preparation_owner(sequence),
      origins,
      inputs,
      installed.limits.capacity,
      obligations,
    ) {
    Ok(value) => value
    Err(
      LogicalIdentityUnsupported
      | CommonFragmentUnsupported
      | UnsupportedInputShape,
    ) => return Ok(None)
    Err(issue) => return Err(Candidate(issue))
  }
  let estimates = match duckdb_managed_estimate_lines(installed, task, inputs) {
    Ok(value) => value
    Err(_) => return Err(InvalidConfiguration)
  }
  let prepared = match
    @compute.duckdb_managed_fixed_compute_candidate(
      installed.registration,
      request,
      "managed_input",
      installed.limits.query,
      estimates,
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      installed.limits.candidate_work,
    ) {
    Ok(value) => value
    Err(issue) => {
      if @compute.duckdb_managed_candidate_unsupported(issue) {
        return Ok(None)
      }
      return Err(NativeCandidate(issue))
    }
  }
  let choice = match
    @connector.choose_managed_fixed_compute_candidate(
      installed.registry,
      request,
      [@connector.prepared_managed_compute_candidate(prepared)],
      Some([0]),
      installed.limits.candidate_work,
    ) {
    Ok(Proposed(value)) => value
    Ok(_) => return Err(ForeignSelection)
    Err(issue) => return Err(Candidate(issue))
  }
  guard @connector.managed_fixed_compute_choice_payload(choice, prepared)
    is Some(query) else {
    return Err(ForeignSelection)
  }
  let rows = @duckdb.managed_fixed_query_output_row_ceiling(
    query,
    installed.limits.capacity.max_rows,
  )
  let width = @duckdb.managed_fixed_query_output_column_count(query)
  if rows < 0 || width < 0 || (width > 0 && rows > 2147483647 / width) {
    return Err(InvalidConfiguration)
  }
  let max_index_cells = rows * width
  let mut transport_width = width
  for port in 0..<@duckdb.managed_fixed_query_input_count(query) {
    guard @duckdb.managed_fixed_query_input_at(query, port) is Some(input) else {
      return Err(ForeignSelection)
    }
    transport_width = Int32::max(
      transport_width,
      @schema.field_count(@execution.managed_producer_read_schema(input)),
    )
  }
  let join_output_ceilings = []
  guard @strategy.captured_task_join_output_count(installed.run, task)
    is Some(join_count) else {
    return Err(InvalidConfiguration)
  }
  for index in 0..<join_count {
    guard @strategy.captured_task_join_output_at(installed.run, task, index)
      is Some(ceiling) else {
      return Err(InvalidConfiguration)
    }
    join_output_ceilings.push(ceiling)
  }
  configure_managed_strategy_compute_host(
    installed.run,
    task,
    choice,
    prepared,
    sequence,
    @execution.selected_managed_execution_profile(),
    installed.limits.execution,
    installed.limits.transport.for_width(transport_width),
    output_file_bytes,
    max_index_cells,
    join_output_ceilings,
  )
  .map(value => Some(value))
  .map_err(issue => Run(issue))
}
