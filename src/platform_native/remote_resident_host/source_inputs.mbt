///|
/// The original checked acquisition tasks paired with installed Source
/// configurations. The original Program and configuration own the bindings.
/// Preparation does not acquire the Source or grant access to it.
struct ResidentPreparedSourceInputs {
  prepared : @host.PreparedClientProgram
  configuration : ResidentSourceComputeConfiguration
  inputs : Array[ResidentPhysicalSourceInput]
  sequences : Array[@execution.GeneratedSequence]?
  plan : @local.ClientInstalledManagedCapturePlan?
  ledger : @resources.Ledger?
}

///|
priv struct ResidentBoundSourceInput {
  task : Int32
  requirement : @planning.QueryRequirement
  source : ResidentSourceConfiguration
}

///|
struct ResidentPhysicalSourceInput {
  original : ResidentBoundSourceInput
  setup : @duckdb_host.CaptureConfiguration
  binding : @duckdb_native.NativeReadOnlySourceBinding
  capacity : @duckdb_host.NativeCapacity
  selected_capacity : @local.ClientInstalledCaptureCapacity?
}

///|
struct ResidentOpenedSourceInput {
  evidence : ResidentAcquiredSourceCapture
  reservation : @resources.Reservation
  holding : @resources.Holding
  close : () -> Bool
}

///|
/// Physical acquisition for one preselected original Source slot. The
/// original Work owns task selection, admission and the lifetime of the result.
struct ResidentSourceAcquisitionTask {
  input : ResidentPhysicalSourceInput
  ledger : @resources.Ledger
  nonce : String
  may_open : () -> Bool
  current : () -> Bool
  transport : ResidentSourceTransportLoan?
}

///|
/// The existing captured Query carries measured Node transport in its Run ledger.
pub(all) struct ResidentSourceTransportLoan {
  transfer_bytes : Int64
  execution_bytes : Int64
}

///|
/// Lend the exact acquired input and holding to its original ledger. The
/// graph accepts these only against its checked slot and source identity.
pub fn ResidentOpenedSourceInput::original_capture(
  self : Self,
  ledger : @resources.Ledger,
) -> Result[
  (Int32, @query.CapturedInputSource, @resources.Holding),
  ResidentSourceComputeIssue,
] {
  let evidence = self.evidence
  guard @resources.holding_available(ledger, self.holding) &&
    @query.captured_source_available(evidence.source) else {
    return Err(Unavailable)
  }
  Ok((evidence.task, evidence.source, self.holding))
}

///|
/// The original holding and its creating reservation stay with this input.
pub fn ResidentOpenedSourceInput::borrow_query_input(
  self : Self,
  ledger : @resources.Ledger,
  task : Int32,
  requirement : @planning.QueryRequirement,
) -> (@query.CapturedInputSource, @resources.Reservation, @resources.Holding)? {
  guard self.original_capture(ledger) is Ok((actual, source, holding)) &&
    actual == task &&
    physical_equal(requirement, self.evidence.requirement) else {
    return None
  }
  Some((source, self.reservation, holding))
}

///|
/// Stop and settle the exact acquisition. The receiving DAG releases its
/// holding only after this operation confirms the original port has stopped.
pub fn ResidentOpenedSourceInput::close_acquisition(self : Self) -> Bool {
  (self.close)()
}

///|
priv enum ResidentCaptureWorkspace {
  TransportPending
  TransportReturned
  Guarded(@broad_source.ClientBroadResidual)
}

///|
priv struct ResidentStartedSourceInput {
  mut workspace : ResidentCaptureWorkspace
  input : ResidentPhysicalSourceInput
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  metered : Bool
}

///|
/// Direct selection borrows the installed row bound. Catalog and retained
/// callers can supply the requirements already checked for this Program.
pub(all) enum ResidentSourceRequirements {
  AdoptedRows(Int32)
  OriginalRequirements(Array[@planning.QueryRequirement])
}

///|
/// Match the checked acquisitions to installed Sources in captured-task order.
/// The installation can still be configuration data. This step opens nothing.
pub fn[T] prepare_resident_source_occurrences(
  prepared : @host.PreparedClientProgram,
  sources : Array[T],
  identity_of : (T) -> (String, String),
  fragment_body_of : (T) -> String,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  selected : ResidentSourceRequirements,
) -> Result[
  Array[(Int32, T, @planning.QueryRequirement)],
  ResidentSourceComputeIssue,
] {
  let graph = @host.prepared_client_graph(prepared)
  let count = @strategy.graph_captured_prefix(graph)
  guard count > 0 &&
    !@strategy.graph_program_has_effects(graph) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    @host.client_direct_acquisition_occurrence_count(occurrences) == count else {
    return Err(UnsupportedGraph)
  }
  match selected {
    OriginalRequirements(supplied) if supplied.length() != count =>
      return Err(Source(ForeignInput))
    AdoptedRows(max_rows) if max_rows < 0 => return Err(Source(ForeignInput))
    _ => ()
  }
  let installed : Map[(String, String), T] = Map([])
  for source in sources {
    let identity = identity_of(source)
    if installed.contains(identity) {
      return Err(Source(ForeignInput))
    }
    installed[identity] = source
  }
  let inputs = []
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, source_index, _)) &&
      @host.client_direct_acquisition_binding_at(occurrences, index)
      is Some(@host.CaptureTask(task)) else {
      return Err(UnsupportedGraph)
    }
    let supplied = match selected {
      OriginalRequirements(items) => Some(items[index])
      AdoptedRows(_) => None
    }
    let identity = match supplied {
      Some(requirement) => {
        if !@host.client_query_requirement_matches_program(
            prepared, stage, source_index, requirement,
          ) {
          return Err(Source(ForeignInput))
        }
        @planning.query_requirement_source(requirement)
      }
      None => {
        guard @host.client_direct_acquisition_occurrence_subject(
            occurrences, index,
          )
          is Some(subject) &&
          @planning.selected_source_evidence_facts(subject.source)
          is Some(facts) else {
          return Err(UnsupportedGraph)
        }
        (facts.source_ref, facts.source_contract_cid)
      }
    }
    guard installed.get(identity) is Some(source) else {
      return Err(Source(ForeignInput))
    }
    let requirement = match selected {
      OriginalRequirements(items) => items[index]
      AdoptedRows(max_rows) =>
        match
          @local.prepare_local_query_occurrence_requirement(
            prepared,
            occurrences,
            index,
            installed_contracts,
            values_body,
            Some(fragment_body_of(source)),
            None,
            registered_rows=Some({ source_ref: identity.0, max_rows, }),
          ) {
          Ok(value) => value
          Err(issue) => return Err(Source(Query(issue)))
        }
    }
    match
      require_resident_source_identity(requirement, identity.0, identity.1) {
      Ok(_) => inputs.push((task, source, requirement))
      Err(issue) => return Err(Source(issue))
    }
  }
  Ok(inputs)
}

///|
pub fn prepare_resident_source_inputs(
  prepared : @host.PreparedClientProgram,
  configuration : ResidentSourceComputeConfiguration,
  sources : Array[ResidentSourceConfiguration],
  requirements? : Array[@planning.QueryRequirement],
  plan? : @local.ClientInstalledManagedCapturePlan,
  catalog_sources~ : Array[ResidentPhysicalSourceInput] = [],
) -> Result[ResidentPreparedSourceInputs, ResidentSourceComputeIssue] {
  let original = match plan {
    None => None
    Some(plan) => {
      guard requirements is None &&
        @local.prepared_installed_catalog_query_inputs(
          plan,
          prepared,
          configuration.installed_contracts,
          configuration.values_body,
          configuration.source.fragment_contract_body,
        )
        is Some(value) else {
        return Err(Source(ForeignInput))
      }
      Some(value)
    }
  }
  guard @strategy.graph_ordered_inputs_complete(
    @host.prepared_client_graph(prepared),
  ) else {
    return Err(UnsupportedGraph)
  }
  let selected = match (original, requirements) {
    (Some((items, _)), _) => OriginalRequirements(items.map(item => item.0))
    (None, Some(items)) => OriginalRequirements(items)
    (None, None) => AdoptedRows(configuration.query_receive.max_rows)
  }
  let matched = match
    prepare_resident_source_occurrences(
      prepared,
      sources,
      source => (source.source_ref, source.source_contract_cid),
      source => source.fragment_contract_body,
      configuration.installed_contracts,
      configuration.values_body,
      selected,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let inputs = []
  for occurrence, (task, source, requirement) in matched {
    if plan is None && source.ledger != configuration.source.ledger {
      return Err(Source(ForeignInput))
    }
    let planned = original.map(original => original.0[occurrence])
    let physical = match planned {
      Some((_, capacity, _)) if @local.installed_selected_query_requirement(
          capacity,
        )
        is Some(_) => {
        guard @local.installed_selected_query_matches(capacity, requirement) &&
          catalog_sources.get(occurrence) is Some(input) &&
          input.matches_query_capacity(capacity) &&
          input.original.task == task else {
          return Err(Source(ForeignInput))
        }
        input
      }
      _ => {
        let bound : ResidentBoundSourceInput = { task, requirement, source, }
        match
          prepare_resident_native_source_input(
            bound,
            configuration.query_receive,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      }
    }
    if planned is Some((_, capacity, scratch)) {
      if !resident_query_capture_accepts(capacity, physical.setup) {
        return Err(Source(ForeignInput))
      }
      if physical.original.source.memory_bytes > scratch {
        return Err(Capacity(ExecutionLimit))
      }
    }
    inputs.push(physical)
  }
  if plan is Some(_) {
    let demands = inputs.map(input => {
      let source = input.original.source
      {
        source_ref: source.source_ref,
        source_contract_cid: source.source_contract_cid,
        limits: source.ledger,
        retained_bytes: input.capacity.retained_bytes,
        execution_bytes: input.capacity.execution_bytes,
        scratch_bytes: source.memory_bytes,
      }
    })
    match check_resident_source_installation_limits(demands) {
      Ok(_) => ()
      Err(issue) => return Err(Capacity(issue))
    }
  }
  Ok({
    prepared,
    configuration,
    inputs,
    sequences: original.map(value => value.1),
    plan,
    ledger: None,
  })
}

///|
pub(all) struct ResidentSourceInstallationDemand {
  source_ref : String
  source_contract_cid : String
  limits : @resources.LedgerLimits
  retained_bytes : Int64
  execution_bytes : Int64
  scratch_bytes : Int64
}

///|
/// Check the simultaneous direct-acquisition demands per installed identity.
/// Each occurrence keeps its reservation and holding until the admitted DAG
/// can release it. The single Run Ledger owns the actual reservations.
pub fn check_resident_source_installation_limits(
  inputs : Array[ResidentSourceInstallationDemand],
) -> Result[Unit, @resources.LedgerIssue] {
  let demands : Map[(String, String), (Int32, Int64, Int64)] = Map([])
  for input in inputs {
    let limits = input.limits
    let key = (input.source_ref, input.source_contract_cid)
    let (count, retained, executing) = demands.get(key).unwrap_or((0, 0L, 0L))
    if limits.planning_work < 0 ||
      limits.attempts < 0 ||
      limits.holdings < 0 ||
      limits.transfer_bytes < 0L ||
      limits.retained_bytes < 0L ||
      limits.execution_bytes < 0L {
      return Err(InvalidLimits)
    }
    if count >= limits.attempts {
      return Err(AttemptLimit)
    }
    if count >= limits.holdings {
      return Err(HoldingLimit)
    }
    if input.retained_bytes > limits.retained_bytes - retained {
      return Err(RetentionLimit)
    }
    if input.scratch_bytes > 9223372036854775807L - input.execution_bytes {
      return Err(InvalidCharge)
    }
    let execution = input.execution_bytes + input.scratch_bytes
    if execution > limits.execution_bytes - executing {
      return Err(ExecutionLimit)
    }
    demands[key] = (
      count + 1,
      retained + input.retained_bytes,
      executing + execution,
    )
  }
  Ok(())
}

///|
/// Attach the same Run's Ledger to its prepared inputs before physical Work.
pub fn ResidentPreparedSourceInputs::bind_original_run(
  self : ResidentPreparedSourceInputs,
  managed : @local.ClientInstalledManagedRun,
  request : @host.ClientRequestIdentity,
) -> Result[ResidentPreparedSourceInputs, @local.ClientInstalledManagedRunIssue] {
  guard self.plan is Some(plan) && self.ledger is None else {
    return Err(ForeignOriginal)
  }
  @local.installed_managed_catalog_query_ledger(
    managed,
    self.prepared,
    request,
    plan,
  ).map(ledger => { ..self, ledger: Some(ledger), })
}

///|
type ResidentNativeAcquisitionLimits = @duckdb_host.NativeHostLimits

///|
/// Effect capture keeps its independent Record and proposal-body limits.
/// The physical receiver and its quote come from the installed Query.
fn resident_effect_query_acquisition_limits(
  receive : ResidentQueryReceiveLimits,
  requirement : @planning.QueryRequirement,
) -> ResidentNativeAcquisitionLimits {
  let limits = receive.native_acquisition_limits(requirement)
  {
    ..limits,
    completion: {
      ..limits.completion,
      records: {
        ..limits.completion.records,
        max_bytes: 65536,
        max_nodes: 4096,
      },
      capture: {
        ..limits.completion.capture,
        max_bytes: 65536,
        max_nodes: 4096,
      },
    },
  }
}

///|
fn prepare_resident_native_source_input(
  input : ResidentBoundSourceInput,
  receive : ResidentQueryReceiveLimits,
  limits? : ResidentNativeAcquisitionLimits,
) -> Result[ResidentPhysicalSourceInput, ResidentSourceComputeIssue] {
  let source = input.source
  let setup = match
    @duckdb_host.prepare_client_duckdb_acquisition(
      input.requirement,
      source.database_schema,
      source.table,
      source.query_contract_body,
      source.evidence_contract_body,
      limits?,
      receive~,
    ) {
    Ok(value) => @duckdb_host.native_capture_configuration(value)
    Err(issue) => return Err(Source(Acquisition(issue)))
  }
  prepare_resident_physical_source_input(input, setup)
}

///|
fn prepare_resident_physical_source_input(
  input : ResidentBoundSourceInput,
  setup : @duckdb_host.CaptureConfiguration,
) -> Result[ResidentPhysicalSourceInput, ResidentSourceComputeIssue] {
  let source = input.source
  let binding = match
    @duckdb_native.prepare_configured_read_only_source_binding(
      setup,
      source.database_path,
      source.memory_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(Binding(issue)))
  }
  guard @duckdb_host.configured_capture_capacity(setup) is Some(capacity) else {
    return Err(UnsupportedGraph)
  }
  if source.memory_bytes > 9223372036854775807L - capacity.execution_bytes {
    return Err(Capacity(InvalidCharge))
  }
  Ok({ original: input, setup, binding, capacity, selected_capacity: None, })
}

///|
fn reserve_resident_physical_source_input(
  input : ResidentPhysicalSourceInput,
  ledger : @resources.Ledger,
  may_open : () -> Bool,
  transport? : ResidentSourceTransportLoan,
) -> Result[
  ResidentStartedSourceInput,
  (ResidentSourceComputeIssue, () -> Bool),
] {
  let source = input.original.source
  let capacity = input.capacity
  let (transfer_bytes, scratch_bytes) = match transport {
    Some(loan) => (loan.transfer_bytes, loan.execution_bytes)
    None => (0L, source.memory_bytes)
  }
  if scratch_bytes < 0L ||
    scratch_bytes > 9223372036854775807L - capacity.execution_bytes {
    return Err((Capacity(InvalidCharge), () => true))
  }
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      transfer_bytes,
      capacity.retained_bytes,
      capacity.execution_bytes + scratch_bytes,
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => return Err((Capacity(issue), () => true))
  }
  let started : ResidentStartedSourceInput = {
    input,
    ledger,
    reservation,
    metered: transport is Some(_),
    workspace: TransportPending,
  }
  let settle = () => started.settle()
  if !may_open() {
    return Err((ObservationUnrecorded(AcquisitionEntered), settle))
  }
  Ok(started)
}

///|
// Retain the attempt charge once the authorized physical open can start.
fn ResidentStartedSourceInput::begin(
  self : Self,
) -> Result[Unit, ResidentSourceComputeIssue] {
  @resources.consume_reserved_attempt(self.ledger, self.reservation).map_err(issue => {
    Capacity(issue)
  })
}

///|
fn ResidentStartedSourceInput::settle(
  self : ResidentStartedSourceInput,
) -> Bool {
  !@resources.reservation_open(self.reservation) ||
  @resources.settle_reservation(self.ledger, self.reservation) is Ok(_)
}

///|
fn ResidentStartedSourceInput::confirm_port_close(
  self : Self,
  close : () -> Bool,
) -> Bool {
  if close() {
    return true
  }
  if self.metered {
    // Keep the original loan while the physical stop is unconfirmed.
    @resources.mark_cleanup_pending(self.ledger, self.reservation) |> ignore
  }
  false
}

///|
fn ResidentStartedSourceInput::return_transport(
  self : Self,
  returned_frame~ : Int64 = 0L,
) -> Result[Unit, @resources.LedgerIssue] {
  let execution = self.input.capacity.execution_bytes
  if returned_frame < 0L || returned_frame > execution {
    return Err(InvalidCharge)
  }
  let remaining = execution - returned_frame
  let result = if self.metered {
    @resources.settle_execution_reservation(
      self.ledger,
      self.reservation,
      remaining_execution=remaining,
    )
  } else {
    @resources.reduce_execution_reservation(
      self.ledger,
      self.reservation,
      remaining,
    )
  }
  result.map(_ => self.workspace = TransportReturned)
}

///|
fn ResidentStartedSourceInput::retain_capture(
  self : ResidentStartedSourceInput,
  capture : ResidentDuckDBCapture,
  close : () -> Bool,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] {
  let source = match capture {
    NativeReceipt(value) =>
      @duckdb_host.native_host_source_capture_source(value)
    BroadReceipt(value) => @duckdb_host.broad_host_source_capture_source(value)
  }
  guard source.bind(value => {
      @query.bind_captured_query_registration(
        value,
        @duckdb_host.configured_capture_registration(self.input.setup),
      )
    })
    is Ok(captured) else {
    return Err((Capture, close))
  }
  // Only confirmed physical return and detached children retire execution.
  // The original receipt and its holding stay live through final cleanup.
  match self.workspace {
    Guarded(child) =>
      match child.release_completed_workspace() {
        Ok(true) => self.workspace = TransportReturned
        Ok(false) => ()
        Err(issue) => return Err((BroadResidualExecution(Local(issue)), close))
      }
    _ => ()
  }
  let input = self.input
  let holding = match
    @resources.retain_allocation(
      self.ledger,
      self.reservation,
      input.capacity.retained_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err((Capacity(issue), close))
  }
  if self.workspace is TransportReturned {
    match @resources.settle_reservation(self.ledger, self.reservation) {
      Ok(_) => ()
      Err(issue) =>
        return Err(
          (
            Capacity(issue),
            () => {
              close() &&
              @resources.release_allocation(self.ledger, holding) is Ok(_)
            },
          ),
        )
    }
  }
  Ok({
    evidence: {
      task: input.original.task,
      requirement: input.original.requirement,
      setup: input.setup,
      capture,
      source: captured,
    },
    reservation: self.reservation,
    holding,
    close,
  })
}

///|
pub fn ResidentSourceAcquisitionTask::acquire(
  self : Self,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] {
  open_resident_physical_source_input(
    self.input,
    self.ledger,
    self.nonce,
    self.may_open,
    self.current,
  )
}

///|
pub async fn ResidentSourceAcquisitionTask::acquire_cooperative(
  self : Self,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] noraise {
  open_resident_cooperative_source_input(
    self.input,
    self.ledger,
    self.nonce,
    self.may_open,
    self.current,
    self.transport,
  )
}

///|
fn open_resident_physical_source_input(
  input : ResidentPhysicalSourceInput,
  ledger : @resources.Ledger,
  occurrence : String,
  may_open : () -> Bool,
  current : () -> Bool,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] {
  guard input.original.source.physical is Native(operations) else {
    return Err((Unavailable, () => true))
  }
  let started = match
    reserve_resident_physical_source_input(input, ledger, may_open) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if started.begin() is Err(issue) {
    return Err((issue, () => started.settle()))
  }
  let broad = match @duckdb_host.configured_capture_owner(input.setup) {
    @duckdb_host.Broad(broad) => broad
    @duckdb_host.Native(native) =>
      return started.finish_native_capture(
        read_resident_native_source(
          operations,
          input.binding,
          native,
          occurrence,
          () => (),
        ).map(value => (value.0, value.2)),
      )
  }
  let scan = operations
    .scan_broad(input.binding, broad, occurrence, current)
    .map_err(issue => (CooperativeAcquisition(issue), () => true))
  let work = match prepare_resident_broad_source(started, scan, broad) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for ;; {
    match work.advance(current) {
      Ok(Some(opened)) => break Ok(opened)
      Ok(None) => ()
      Err(issue) => break Err(issue)
    }
  }
}

///|
fn ResidentStartedSourceInput::finish_native_capture(
  self : Self,
  read : Result[
    (@duckdb_host.NativeHostSourceCapture, () -> Bool),
    (ResidentSourceComputeIssue, () -> Bool),
  ],
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] {
  match read {
    Ok((capture, close)) =>
      self.retain_capture(NativeReceipt(capture), () => close() && self.settle())
    Err((issue, close)) => Err((issue, () => close() && self.settle()))
  }
}

///|
/// Read and capture one native Source under the caller's original operation.
/// The caller retains the physical release even when the read fails.
fn[Observation] read_resident_native_source(
  operations : @duckdb_native.NativeSourceOperations,
  binding : @duckdb_native.NativeReadOnlySourceBinding,
  setup : @duckdb_host.NativeHostConfiguration,
  occurrence : String,
  observe_completed : () -> Observation,
) -> Result[
  (@duckdb_host.NativeHostSourceCapture, Observation, () -> Bool),
  (ResidentSourceComputeIssue, () -> Bool),
] {
  let acquisition = match
    operations.open_read_only(binding, setup, occurrence) {
    Ok(value) => value
    Err(issue) => return Err((Acquisition(issue), () => true))
  }
  let close = () => {
    @duckdb_native.close_native_acquisition_runtime(acquisition)
    true
  }
  match @duckdb_native.execute_native_acquisition_runtime(acquisition) {
    Ok(_) => ()
    Err(issue) => return Err((Execution(issue), close))
  }
  let completed = observe_completed()
  guard @duckdb_native.native_acquisition_runtime_source_capture(acquisition)
    is Ok(capture) else {
    return Err((Capture, close))
  }
  Ok((capture, completed, close))
}

///|
fn resident_native_cooperative_issue(
  exact : Bool,
  issue : @duckdb_native.CooperativeSourceFailure,
) -> ResidentSourceComputeIssue {
  if !exact {
    return CooperativeAcquisition(issue)
  }
  match issue {
    Binding(refusal) => Acquisition(refusal)
    Read(failure) => Execution(failure)
    Capture => Capture
    _ => CooperativeAcquisition(issue)
  }
}

///|
async fn open_resident_cooperative_source_input(
  input : ResidentPhysicalSourceInput,
  ledger : @resources.Ledger,
  occurrence : String,
  may_open : () -> Bool,
  current : () -> Bool,
  transport : ResidentSourceTransportLoan?,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] noraise {
  let source = input.original.source.physical
  let physical = match source {
    Native(operations) => operations.cooperative_read()
    Cooperative(read) => @duckdb_native.cooperative_source_with_failures(read)
  }
  let started = match
    reserve_resident_physical_source_input(input, ledger, may_open, transport?) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut beginning : Result[Unit, ResidentSourceComputeIssue]? = None
  let before_io = () => {
    if !current() {
      return false
    }
    // The port can yield while resolving the path. Its next current check
    // runs immediately before physical open and consumes the reserved attempt.
    if beginning is None {
      beginning = Some(started.begin())
    }
    beginning is Some(Ok(_))
  }
  let owner = @duckdb_host.configured_capture_owner(input.setup)
  let capture_issue = (issue : @duckdb_native.CooperativeSourceFailure) => {
    if beginning is Some(Err(refusal)) {
      return refusal
    }
    match source {
      Native(_) =>
        resident_native_cooperative_issue(
          owner is @duckdb_host.Native(_),
          issue,
        )
      Cooperative(_) => CooperativeAcquisition(issue)
    }
  }
  let charge = transport.map(_ => {
    bytes => {
      @resources.charge_transfer(ledger, started.reservation, bytes) is Ok(_)
    }
  })
  let broad = match owner {
    @duckdb_host.Broad(broad) => broad
    @duckdb_host.Native(native) => {
      let captured = @duckdb_native.read_cooperative_source(
        input.binding,
        native,
        occurrence,
        physical,
        before_io,
        charge?,
      )
      let captured = match captured {
        Ok(value) => {
          match started.return_transport() {
            Ok(_) => ()
            Err(issue) =>
              return Err(
                (
                  Capacity(issue),
                  () => {
                    started.confirm_port_close(value.close) && started.settle()
                  },
                ),
              )
          }
          Ok((value.capture, value.close))
        }
        Err((issue, close)) =>
          Err((capture_issue(issue), () => started.confirm_port_close(close)))
      }
      return started.finish_native_capture(captured)
    }
  }
  let scan = @duckdb_native.read_cooperative_broad_source(
    input.binding,
    broad,
    occurrence,
    physical,
    before_io,
    charge?,
  ).map_err(error => {
    (capture_issue(error.0), () => started.confirm_port_close(error.1))
  })
  let work = match prepare_resident_broad_source(started, scan, broad) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for ;; {
    match work.advance(current) {
      Ok(Some(opened)) => break Ok(opened)
      Ok(None) => @async.sleep(0)
      Err(issue) => break Err(issue)
    }
  }
}

///|
/// Preserve the checked query and the exact physical choice from the installed
/// capacity. Assembly performs no provider open or permission decision.
pub fn prepare_resident_catalog_query(
  task : Int32,
  source : ResidentSourceConfiguration,
  requirement : @planning.QueryRequirement,
  capacity : @local.ClientInstalledCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Result[ResidentPhysicalSourceInput, ResidentSourceComputeIssue] {
  guard require_resident_source_identity(
      requirement,
      source.source_ref,
      source.source_contract_cid,
    )
    is Ok(_) &&
    @local.installed_selected_query_matches(capacity, requirement) &&
    physical_equal(
      @duckdb_host.configured_capture_requirement(selected),
      requirement,
    ) &&
    resident_query_capture_accepts(capacity, selected) else {
    return Err(Source(ForeignInput))
  }
  prepare_resident_physical_source_input(
    { task, source, requirement, },
    selected,
  ).map(input => { ..input, selected_capacity: Some(capacity), })
}

///|
fn resident_query_capture_accepts(
  capacity : @local.ClientInstalledCaptureCapacity,
  selected : @duckdb_host.CaptureConfiguration,
) -> Bool {
  guard @local.installed_query_capture_capacity_parts(capacity)
    is Some((requirement, retained, execution)) else {
    return false
  }
  @duckdb_host.duckdb_capture_capacity_accepts(
    requirement, retained, execution, selected,
  )
}

///|
pub fn ResidentPhysicalSourceInput::requirement(
  self : Self,
) -> @planning.QueryRequirement {
  self.original.requirement
}

///|
pub fn ResidentPhysicalSourceInput::matches_query_capacity(
  self : Self,
  capacity : @local.ClientInstalledCaptureCapacity,
) -> Bool {
  self.selected_capacity is Some(original) && physical_equal(original, capacity)
}

///|
/// Use the existing resident opener on the original Run's Ledger.
pub fn ResidentPhysicalSourceInput::acquisition(
  self : Self,
  ledger : @resources.Ledger,
  nonce : String,
  current : () -> Bool,
  authorize_start~ : (() -> Bool)? = None,
) -> ResidentSourceAcquisitionTask {
  {
    input: self,
    ledger,
    nonce,
    may_open: authorize_start.unwrap_or(current),
    current,
    transport: None,
  }
}

///|
pub fn ResidentOpenedSourceInput::release_borrowed_capture(
  self : Self,
  ledger : @resources.Ledger,
) -> Bool {
  self.close_acquisition() &&
  (
    !@resources.holding_available(ledger, self.holding) ||
    @resources.release_allocation(ledger, self.holding) is Ok(_)
  )
}
