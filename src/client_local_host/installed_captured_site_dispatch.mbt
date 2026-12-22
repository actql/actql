///|
pub(all) enum InstalledCapturedSiteDispatchIssue {
  ForeignRun
  ForeignRegistration
  TaskNotCurrent
  Start(@strategy.RunIssue)
  Placement(@publication_host.ClientCapturedSiteDispatchIssue)
}

///|
/// The existing captured DAG owns the selected slot while Transfer is in
/// flight. This value lends the exact planned destination to the input owner.
struct InstalledCapturedSitePlacement {
  run : @strategy.CapturedDAG
  slot : Int32
  producer : Int32
  placement : @publication_host.ClientCapturedSitePlacement
  registration : InstalledCapturedSiteRegistration
}

///|
priv enum InstalledCapturedSiteRegistration {
  ConnectorRegistration(@connector.CapabilityRegistration)
  CoordinatorRegistration(
    @publication_host.ClientCapturedSiteRegistration,
    @remote_site.RemoteDispatchBudget,
    @connector.ManagedFixedComputeRequest[Int32],
    () -> Bool,
  )
}

///|
pub fn InstalledCapturedSitePlacement::destination(
  self : Self,
) -> @remote_site.RemoteRetainedInputDestination {
  self.placement.destination()
}

///|
pub fn InstalledCapturedSitePlacement::prepare_producer_dispatch(
  self : Self,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  producer : @publication_host.ClientCapturedSiteRegistration,
  task_attempt : Int32,
) -> Result[
  @publication_host.ClientCapturedSiteDispatch,
  InstalledCapturedSiteDispatchIssue,
] {
  self.placement
  .prepare_producer_dispatch(coordinator, producer, task_attempt)
  .map_err(issue => Placement(issue))
}

///|
/// Keep the checked edge in the placement when borrowing the producer proof.
pub fn InstalledCapturedSitePlacement::prepare_retained_producer(
  self : Self,
  request : @remote_site.DispatchRequest,
  evidence : @remote_site.RemoteExecutionEvidence,
  subject : @remote_site.RemoteManagedOutputSubject,
  measurement : @remote_site.RemoteManagedOutputMeasurement,
  snapshot : @remote_site.CoordinatorDispatchIntentRecord,
  current : () -> @remote_site.CoordinatorDispatchIntentRecord?,
) -> Result[
  @publication_host.ClientRetainedInputProducer,
  @publication_host.ClientRetainedInputIssue,
] {
  self.placement.prepare_retained_producer(
    request, evidence, subject, measurement, snapshot, current,
  )
}

///|
fn installed_captured_site_source(run : @strategy.CapturedDAG) -> Int32? {
  guard @strategy.captured_next_managed_producers(run) is [producer] &&
    producer >= 0 &&
    producer < @strategy.captured_compute_first_task(run) else {
    return None
  }
  Some(producer)
}

///|
pub fn plan_installed_captured_site_placement(
  owner : ClientInstalledManagedRun,
  materials : @publication_host.ClientCapturedTaskRunMaterials,
  definition : @publication.PublicationContract,
  selected_slot : Int32,
  offers : ArrayView[@publication_host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  registration_at : (@remote_site.RemoteRetainedInputDestination) -> @connector.CapabilityRegistration?,
  admit_registration~ : ((@publication_host.ClientCapturedSiteRegistration) -> Bool)? = None,
) -> Result[InstalledCapturedSitePlacement, InstalledCapturedSiteDispatchIssue] {
  let borrow = (site : @publication_host.ClientCapturedSiteRegistration) => {
    guard registration_at(site.destination) is Some(registration) &&
      @connector.capability_registration_selection_key(registration) ==
      site.connector_registration &&
      @connector.capability_description(registration).fixed_compute &&
      @connector.capability_registration_available(registration) else {
      return None
    }
    Some(registration)
  }
  plan_checked_installed_captured_site(
    owner,
    materials,
    definition,
    selected_slot,
    offers,
    site_current,
    borrow,
    admit_registration~,
  ).map(choice => {
    let (run, producer, placement, registration) = choice
    {
      run,
      slot: selected_slot,
      producer,
      placement,
      registration: ConnectorRegistration(registration),
    }
  })
}

///|
/// Select the existing adopted Resident implementation using the common Site
/// decision. The checked request and live admission are retained for start.
pub fn plan_installed_coordinator_file_placement(
  owner : ClientInstalledManagedRun,
  materials : @publication_host.ClientCapturedTaskRunMaterials,
  definition : @publication.PublicationContract,
  selected_slot : Int32,
  original : @connector.ManagedFixedComputeRequest[Int32],
  offers : ArrayView[@publication_host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  budget_at : (@publication_host.ClientCapturedSiteRegistration) -> @remote_site.RemoteDispatchBudget?,
  admit_registration : (@publication_host.ClientCapturedSiteRegistration) -> Bool,
) -> Result[InstalledCapturedSitePlacement, InstalledCapturedSiteDispatchIssue] {
  let borrow = (site : @publication_host.ClientCapturedSiteRegistration) => {
    guard budget_at(site) is Some(budget) &&
      site.budget_cid == @remote_site.remote_dispatch_budget_cid(budget) else {
      return None
    }
    let destination = site.destination
    Some(
      CoordinatorRegistration(site, budget, original, () => {
        site_current(
          destination.site_key,
          destination.site_generation,
          destination.runtime_bundle_cid,
        ) &&
        admit_registration(site)
      }),
    )
  }
  plan_checked_installed_captured_site(
    owner,
    materials,
    definition,
    selected_slot,
    offers,
    site_current,
    borrow,
    admit_registration=Some(admit_registration),
  ).map(choice => {
    let (run, producer, placement, registration) = choice
    { run, slot: selected_slot, producer, placement, registration, }
  })
}

///|
/// Bind the chosen Site to the original checked slot before any execution
/// starts. The admitted Run already holds the Definition at this point.
/// Its publication invocation is issued after Compute completes.
fn[T] plan_checked_installed_captured_site(
  owner : ClientInstalledManagedRun,
  materials : @publication_host.ClientCapturedTaskRunMaterials,
  definition : @publication.PublicationContract,
  selected_slot : Int32,
  offers : ArrayView[@publication_host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  borrow : (@publication_host.ClientCapturedSiteRegistration) -> T?,
  admit_registration~ : ((@publication_host.ClientCapturedSiteRegistration) -> Bool)? = None,
) -> Result[
  (
    @strategy.CapturedDAG,
    Int32,
    @publication_host.ClientCapturedSitePlacement,
    T,
  ),
  InstalledCapturedSiteDispatchIssue,
] {
  let prepared = @publication_host.client_captured_task_run_materials_prepared(
    materials,
  )
  guard @publication_host.client_captured_task_run_materials_match_request(
      materials,
      owner.request,
      definition,
    ) &&
    installed_managed_preparation_admission_original(
      owner,
      prepared,
      owner.request,
    )
    is Some(_) &&
    owner.source_free_captured is Some(run) else {
    return Err(ForeignRun)
  }
  guard @strategy.next_captured_task(run) == Some(selected_slot) &&
    @strategy.graph_task_original_index(
      @strategy.captured_dag_graph(run),
      selected_slot,
    )
    is Some(task) else {
    return Err(TaskNotCurrent)
  }
  if offers.is_empty() {
    return Err(Placement(@publication_host.NoEligibleRemoteSite))
  }
  // This transfer can borrow only a single completed acquisition. A
  // current task with other input geometry remains eligible for Local.
  guard installed_captured_site_source(run) is Some(producer) else {
    return Err(Placement(@publication_host.NoEligibleRemoteSite))
  }
  @publication_host.plan_client_captured_site_placement(
    materials,
    task,
    offers,
    site_current,
    borrow,
    admit_registration~,
  )
  .map_err(issue => Placement(issue))
  .bind(choice => {
    // An installed registration lookup can re-enter and stop the original Run.
    if @strategy.next_captured_task(run) != Some(selected_slot) {
      return Err(TaskNotCurrent)
    }
    let (placement, original) = choice
    Ok((run, producer, placement, original))
  })
}

///|
/// Prepare the actual candidate input before comparing Site costs. A task with
/// another input geometry or above the candidate's row ceiling stays on the
/// normal driver before a remote reservation or a physical start.
pub fn prepare_installed_site_compute_request(
  run : @strategy.CapturedDAG,
  task : Int32,
  capacity : @connector.FixedComputeCapacity,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[
  @connector.ManagedFixedComputeRequest[Int32]?,
  InstalledCapturedSiteDispatchIssue,
] {
  if @strategy.next_captured_task(run) != Some(task) {
    return Err(TaskNotCurrent)
  }
  if installed_captured_site_source(run) is None {
    return Ok(None)
  }
  guard @strategy.graph_task_owner(@strategy.captured_dag_graph(run), task)
    is Some(owner) else {
    return Err(Start(@strategy.ForeignCandidate))
  }
  let input = match
    @strategy.captured_task_input(run, task, max_entries, max_name_bytes) {
    Ok(read) => read
    Err(issue) => return Err(Start(issue))
  }
  guard @strategy.captured_managed_operation_input_binding(
      run,
      0,
      @execution.ordinary_relation_input_binding(input),
    )
    is Some(binding) else {
    return Err(Start(@strategy.Compute(@connector.InputUnavailable)))
  }
  let obligations = match
    @strategy.captured_next_managed_obligations(run, max_entries) {
    Ok(value) => value
    Err(_) => return Err(Start(@strategy.Compute(@connector.InvalidLimits)))
  }
  @connector.prepare_managed_fixed_compute_request_for_bindings(
    owner,
    [binding],
    capacity,
    obligations,
  )
  .map_err(issue => Start(@strategy.Compute(issue)))
  .map(request => {
    if @execution.producer_read_row_count(input) > capacity.max_rows {
      None
    } else {
      Some(request)
    }
  })
}

///|
/// Completion and physical row bounds of a checked slot in the adopted capture
/// plan. The placement reuses the Local sequence for the exact output port.
pub struct InstalledPlacedCompletion {
  preparation : @execution.CompletionPreparation
  target : @pipeline.Target
  max_rows : Int32
  max_wire_bytes : Int32
  max_batch_bytes : Int32
  max_entries : Int32
  max_name_bytes : Int32
  values : @execution.ValueLimits
  wire : @execution.RetainedRowDecodeLimits
  measurement : @execution.FixedInputGuardMeasureLimits
}

///|
pub fn installed_placed_completion(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> InstalledPlacedCompletion? {
  let graph = @strategy.captured_dag_graph(run)
  guard owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    owner.captured_preparation is Some(plan) &&
    plan.configuration is Some(configuration) &&
    @strategy.captured_task_target(run, task) is Some(target) &&
    @local_driver.local_dispatch_preparation_selected_sequence(
      configuration.dispatch,
      graph,
      task,
    )
    is Some(sequence) else {
    return None
  }
  let limits = plan.capacity_plan
  let preparation = @execution.generated_completion_preparation(sequence)
  guard @execution.trusted_output_metadata_demand(preparation, target)
    is Some((entries, name_bytes)) &&
    entries <= limits.metadata.completion_entries &&
    name_bytes <= limits.metadata.name_bytes else {
    return None
  }
  Some({
    preparation,
    target,
    max_rows: limits.exports.max_rows,
    max_wire_bytes: limits.exports.wire.max_bytes,
    max_batch_bytes: limits.exports.max_batch_bytes,
    max_entries: entries,
    max_name_bytes: name_bytes,
    values: limits.exports.values,
    wire: limits.imports.row,
    measurement: limits.measurement,
  })
}

///|
/// The checked slot owns the existing TaskExecution throughout Transfer,
/// physical dispatch and completion.
struct InstalledCapturedSiteExecution {
  placement : InstalledCapturedSitePlacement
  execution : @strategy.TaskExecution
}

///|
/// Whether this reservation still owns the selected checked task.
pub fn InstalledCapturedSiteExecution::current(self : Self) -> Bool {
  @strategy.captured_task_execution_current(
    self.placement.run,
    self.placement.slot,
    self.execution,
  )
}

///|
/// Lend the original reservation to the installed task's cleanup hooks.
pub fn InstalledCapturedSiteExecution::execution(
  self : Self,
) -> @strategy.TaskExecution {
  self.execution
}

///|
fn[I] InstalledCapturedSitePlacement::start(
  self : Self,
  registration : @connector.CapabilityRegistration,
  prepared : @connector.PreparedManagedExecution[I, Unit, @strategy.RunIssue],
) -> Result[InstalledCapturedSiteExecution, InstalledCapturedSiteDispatchIssue] {
  let run = self.run
  if @strategy.next_captured_task(run) != Some(self.slot) {
    return Err(TaskNotCurrent)
  }
  @strategy.select_captured_managed_registration(run, self.slot, registration)
  .bind(_ => {
    @strategy.start_captured_managed_execution(run, self.slot, prepared)
  })
  .map(pair => { placement: self, execution: pair.1, })
  .map_err(issue => Start(issue))
}

///|
/// An adopted Site that cannot reconstruct the checked output obligations
/// declines the slot before the ordinary driver chooses its execution.
pub fn[I] InstalledCapturedSitePlacement::values_task(
  self : Self,
  original : @connector.ManagedFixedComputeRequest[I],
  prepared : @connector.PreparedManagedExecution[I, Unit, @strategy.RunIssue],
  advance : async (InstalledCapturedSiteExecution) -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise,
  stopped : () -> Bool,
  refuse : (InstalledCapturedSiteDispatchIssue) -> LocalValuesExecutionIssue,
) -> Result[InstalledPlacedValuesTask?, InstalledCapturedSiteDispatchIssue] {
  if @strategy.next_captured_task(self.run) != Some(self.slot) {
    return Err(TaskNotCurrent)
  }
  guard self.registration is ConnectorRegistration(registration) else {
    return Err(ForeignRegistration)
  }
  let candidate = @connector.prepared_managed_execution_candidate(prepared)
  if !physical_equal(
      @connector.managed_fixed_compute_candidate_registration(candidate),
      registration,
    ) ||
    !physical_equal(
      @connector.managed_fixed_compute_candidate_request(candidate),
      original,
    ) {
    return Err(ForeignRegistration)
  }
  if !self.placement.accepts_obligations(
      @connector.managed_fixed_compute_request_obligations(original),
    ) {
    return Ok(None)
  }
  Ok(
    Some(
      self.started_values_task(
        () => self.start(registration, prepared),
        advance,
        stopped,
        refuse,
      ),
    ),
  )
}

///|
/// Drive the existing retained File Work under its Coordinator-owned attempt.
/// The adopted budget caps this reservation. Dispatch still requires the
/// Work's exact input receipt and the existing durable Coordinator write.
pub fn InstalledCapturedSitePlacement::coordinator_values_task(
  self : Self,
  original : @connector.ManagedFixedComputeRequest[Int32],
  capacity : @connector.ExecutionCapacity,
  hooks : @connector.ExecutionLifecycleOperations[@strategy.RunIssue],
  retained_bytes : () -> Result[Int64, @strategy.RunIssue],
  advance : async (InstalledCapturedSiteExecution) -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise,
  stopped : () -> Bool,
  refuse : (InstalledCapturedSiteDispatchIssue) -> LocalValuesExecutionIssue,
) -> Result[InstalledPlacedValuesTask?, InstalledCapturedSiteDispatchIssue] {
  if @strategy.next_captured_task(self.run) != Some(self.slot) {
    return Err(TaskNotCurrent)
  }
  guard self.registration
    is CoordinatorRegistration(site, budget, checked, current) &&
    physical_equal(original, checked) else {
    return Err(ForeignRegistration)
  }
  let (retained, execution) = @remote_site.remote_dispatch_budget_capacity(
    budget,
  )
  if !@strategy.captured_coordinator_file_execution_supported(
      self.run,
      self.slot,
      original,
    ) ||
    capacity.retained_bytes > retained ||
    capacity.execution_bytes > execution ||
    !self.placement.accepts_obligations(
      @connector.managed_fixed_compute_request_obligations(original),
    ) ||
    !current() {
    return Ok(None)
  }
  Ok(
    Some(
      self.started_values_task(
        () => {
          @strategy.start_captured_coordinator_file_execution(
            self.run,
            self.slot,
            original,
            site.connector_registration,
            capacity,
            current,
            hooks,
            retained_bytes,
          )
          .map(execution => { placement: self, execution, })
          .map_err(issue => Start(issue))
        },
        advance,
        stopped,
        refuse,
      ),
    ),
  )
}

///|
fn InstalledCapturedSitePlacement::started_values_task(
  self : Self,
  start : () -> Result[
    InstalledCapturedSiteExecution,
    InstalledCapturedSiteDispatchIssue,
  ],
  advance : async (InstalledCapturedSiteExecution) -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise,
  stopped : () -> Bool,
  refuse : (InstalledCapturedSiteDispatchIssue) -> LocalValuesExecutionIssue,
) -> InstalledPlacedValuesTask {
  let next = Ref(Some(start))
  let running : Ref[InstalledCapturedSiteExecution?] = Ref(None)
  let starting = Ref(false)
  let closed = Ref(false)
  {
    advance: () => {
      if closed.val {
        return Err(Fenced)
      }
      let original = match running.val {
        Some(original) => original
        None => {
          guard next.val is Some(start) else { return Err(Fenced) }
          next.val = None
          starting.val = true
          let started = start()
          starting.val = false
          match started {
            Ok(original) => {
              running.val = Some(original)
              if closed.val {
                @strategy.close_task_execution(self.run, original.execution)
                return Err(Fenced)
              }
              original
            }
            Err(issue) => return Err(refuse(issue))
          }
        }
      }
      if !original.current() {
        return Err(Fenced)
      }
      advance(original)
    },
    close: () => {
      closed.val = true
      next.val = None
      if running.val is Some(original) {
        @strategy.close_task_execution(self.run, original.execution)
      }
    },
    reclaim: () => {
      if starting.val {
        return false
      }
      guard running.val is Some(original) else { return true }
      match
        @strategy.reclaim_closed_task_execution(
          self.run,
          original.execution,
          stopped,
        ) {
        Ok(true) => {
          running.val = None
          true
        }
        _ => false
      }
    },
  }
}

///|
/// Borrow the already received input of this reserved task. Once started,
/// the slot is running and no longer appears in the selector for new tasks.
pub fn InstalledCapturedSiteExecution::borrow_acquisition_for_transfer(
  self : Self,
  owner : ClientInstalledManagedRun,
) -> (Int32, @query.CapturedInputSource, @row_source_host.RowSourceCapture)? {
  let run = self.placement.run
  let producer = self.placement.producer
  guard self.current() &&
    installed_site_transfer_source(owner, run, producer) is Some(value) &&
    self.current() else {
    return None
  }
  Some(value)
}

///|
/// Use the actual already captured source to estimate this one incoming
/// Transfer. This only reads carried statistics, without reopening its file.
pub fn installed_site_transfer_statistics(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> @query.CapturedSourceStatistics? {
  guard @strategy.next_captured_task(run) == Some(task) &&
    @strategy.captured_next_managed_producers(run) is [producer] &&
    installed_site_transfer_source(owner, run, producer) is Some((_, source, _)) else {
    return None
  }
  @query.captured_source_statistics(source)
}

///|
fn installed_site_transfer_source(
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  producer : Int32,
) -> (Int32, @query.CapturedInputSource, @row_source_host.RowSourceCapture)? {
  guard producer >= 0 &&
    owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    producer < @strategy.captured_compute_first_task(run) &&
    installed_pending_source_capture_original(owner, producer) is Some(capture) &&
    @row_source_host.row_capture_source(capture) is Ok(source) &&
    @strategy.captured_task_source_original_matches(run, producer, source) else {
    return None
  }
  Some((producer, source, capture))
}

///|
/// Charge the next owned Transfer slice before offering its bytes.
pub fn InstalledCapturedSiteExecution::charge_transfer(
  self : Self,
  bytes : Int64,
) -> Result[Unit, @resources.LedgerIssue] {
  let placement = self.placement
  if !self.current() {
    return Err(ClosedReservation)
  }
  @strategy.charge_task_execution_transfer(placement.run, self.execution, bytes)
}

///|
/// The chosen dispatch is carried by the same running task that owns its
/// resources and will receive its completion.
struct InstalledCapturedSiteDispatch {
  original : InstalledCapturedSiteExecution
  delivery : @publication_host.ClientCapturedSiteDispatch
}

///|
pub fn InstalledCapturedSiteDispatch::delivery(
  self : Self,
) -> @publication_host.ClientCapturedSiteDispatch {
  self.delivery
}

///|
pub fn InstalledCapturedSiteDispatch::current(
  self : Self,
  run : @strategy.CapturedDAG,
) -> Bool {
  physical_equal(self.original.placement.run, run) && self.original.current()
}

///|
pub fn InstalledCapturedSiteDispatch::begin_physical_use(
  self : Self,
) -> Result[Unit, @resources.LedgerIssue] {
  @strategy.begin_task_execution_use(
    self.original.placement.run,
    self.original.execution,
  )
}

///|
pub fn InstalledCapturedSiteExecution::prepare_dispatch(
  self : Self,
  run : @strategy.CapturedDAG,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  producer : @publication_host.ClientRetainedInputProducer,
  receipt : @publication_host.ClientRetainedTransferReceipt,
  transfer_destination : @remote_site.RemoteRetainedInputDestination,
  transfer_authority : @publication_host.ClientRetainedTransferAuthority,
  authority : () -> String,
  authorize_route~ : ((@transfer.RemoteTransferRequest) -> Bool)? = None,
) -> Result[
  (InstalledCapturedSiteDispatch, @publication_host.ClientRetainedTaskHandoff),
  InstalledCapturedSiteDispatchIssue,
] {
  let placement = self.placement
  if !physical_equal(run, placement.run) || !self.current() {
    return Err(TaskNotCurrent)
  }
  @publication_host.prepare_placed_client_site_dispatch(
    placement.placement,
    coordinator,
    task_attempt,
    dispatch_id,
    producer,
    receipt,
    transfer_destination,
    transfer_authority,
    authority,
    authorize_route~,
  )
  .map_err(issue => Placement(issue))
  .bind(pair => {
    // Live Transfer and authority callbacks can invalidate the selected task.
    if !self.current() {
      Err(TaskNotCurrent)
    } else {
      let (delivery, handoff) = pair
      Ok(({ original: self, delivery, }, handoff))
    }
  })
}

///|
/// Prepare the receiver against the same original inputs as the reservation.
pub fn InstalledCapturedSiteDispatch::completion_inputs(
  self : Self,
) -> Array[@execution.ManagedInputBinding]? {
  @strategy.task_execution_managed_input_bindings(
    self.original.placement.run,
    self.original.execution,
  )
}

///|
/// Admit the original task's verified managed output through the common
/// completion port. The opaque material remains owned by that transport.
pub fn[P] InstalledCapturedSiteDispatch::complete(
  self : Self,
  port : @remote_completion.RemoteManagedCompletionPort[P, Int32],
  proof : @remote_completion.RemoteManagedCompletionProof[P],
  read_row : (Int32, Int32) -> Result[String, LocalValuesExecutionIssue],
) -> Result[
  InstalledPlacedValuesResult,
  @remote_completion.RemoteManagedTaskCompletionIssue,
] {
  let request = @remote_site.coordinator_dispatch_admission_request(
    self.delivery.admission,
  )
  @remote_completion.finish_remote_managed_task_completion(
    port,
    self.original.placement.run,
    self.original.placement.slot,
    self.original.execution,
    request,
    proof,
  ).map(pair => {
    let (completed, material) = pair
    placed_values_result(completed, material, read_row)
  })
}
