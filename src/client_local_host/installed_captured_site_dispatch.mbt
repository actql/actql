///|
pub(all) enum InstalledCapturedSiteDispatchIssue {
  ForeignRun
  ForeignRegistration
  TaskNotCurrent
  Start(@strategy.RunIssue)
  Placement(@publication_host.ClientCapturedSiteDispatchIssue)
}

///|
/// Borrow the acquisition already received at the next task's exact input
/// port. A supplied Whole input has no acquisition-task dispatch identity.
pub fn borrow_installed_next_acquisition_for_transfer(
  owner : ClientInstalledManagedRun,
  slot : Int32,
  input : Int32,
) -> (Int32, @query.CapturedInputSource)? {
  guard owner.source_free_captured is Some(run) &&
    @strategy.next_captured_task(run) == Some(slot) &&
    @strategy.captured_next_managed_producers(run).get(input) is Some(producer) &&
    producer >= 0 &&
    producer < @strategy.captured_compute_first_task(run) &&
    installed_pending_source_capture_original(owner, producer) is Some(capture) &&
    @row_source_host.row_capture_source(capture) is Ok(source) &&
    @strategy.captured_task_source_original_matches(run, producer, source) else {
    return None
  }
  Some((producer, source))
}

///|
/// The existing captured DAG owns the selected slot while Transfer is in
/// flight. This value lends the exact planned destination to the input owner.
struct InstalledCapturedSitePlacement {
  run : @strategy.CapturedDAG
  slot : Int32
  placement : @publication_host.ClientCapturedSitePlacement
  registration : @connector.CapabilityRegistration
}

///|
pub fn InstalledCapturedSitePlacement::destination(
  self : Self,
) -> @remote_site.RemoteRetainedInputDestination {
  self.placement.destination()
}

///|
pub fn InstalledCapturedSitePlacement::current_slot(
  self : Self,
  run : @strategy.CapturedDAG,
) -> Int32? {
  if physical_equal(run, self.run) &&
    @strategy.next_captured_task(run) == Some(self.slot) {
    Some(self.slot)
  } else {
    None
  }
}

///|
pub fn plan_installed_captured_site_placement(
  owner : ClientInstalledManagedRun,
  materials : @publication_host.ClientCapturedTaskRunMaterials,
  selected_slot : Int32,
  offers : ArrayView[@publication_host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  registration_at : (@remote_site.RemoteRetainedInputDestination) -> @connector.CapabilityRegistration?,
) -> Result[InstalledCapturedSitePlacement, InstalledCapturedSiteDispatchIssue] {
  let prepared = @publication_host.client_captured_task_run_materials_prepared(
    materials,
  )
  guard owner.publication_definition is Some(definition) &&
    @publication_host.client_captured_task_run_materials_match_request(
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
  let borrow = (site : @publication_host.ClientValuesSiteSelection) => {
    let destination : @remote_site.RemoteRetainedInputDestination = {
      site_key: site.site_key,
      site_generation: site.site_generation,
      runtime_bundle_cid: site.runtime_bundle_cid,
    }
    guard registration_at(destination) is Some(registration) &&
      @connector.capability_registration_selection_key(registration) ==
      site.connector_registration &&
      @connector.capability_description(registration).fixed_compute &&
      @connector.capability_registration_available(registration) else {
      return None
    }
    Some(registration)
  }
  @publication_host.plan_client_captured_site_placement(
    materials, task, offers, site_current, borrow,
  )
  .map_err(issue => Placement(issue))
  .bind(choice => {
    // An installed registration lookup can re-enter and stop the original Run.
    if @strategy.next_captured_task(run) != Some(selected_slot) {
      return Err(TaskNotCurrent)
    }
    let (placement, registration) = choice
    Ok({ run, slot: selected_slot, placement, registration, })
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
fn InstalledCapturedSiteExecution::current(self : Self) -> Bool {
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
pub fn[I] InstalledCapturedSitePlacement::start(
  self : Self,
  run : @strategy.CapturedDAG,
  prepared : @connector.PreparedManagedExecution[I, Unit, @strategy.RunIssue],
) -> Result[InstalledCapturedSiteExecution, InstalledCapturedSiteDispatchIssue] {
  if !physical_equal(run, self.run) ||
    @strategy.next_captured_task(run) != Some(self.slot) {
    return Err(TaskNotCurrent)
  }
  let candidate = @connector.prepared_managed_execution_candidate(prepared)
  let registration = @connector.managed_fixed_compute_candidate_registration(
    candidate,
  )
  if !physical_equal(registration, self.registration) {
    return Err(ForeignRegistration)
  }
  @strategy.select_captured_managed_registration(run, self.slot, registration)
  .bind(_ => {
    @strategy.start_captured_managed_execution(run, self.slot, prepared)
  })
  .map(pair => { placement: self, execution: pair.1, })
  .map_err(issue => Start(issue))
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
  handoff : @publication_host.ClientRetainedTaskHandoff,
) -> Result[InstalledCapturedSiteDispatch, InstalledCapturedSiteDispatchIssue] {
  let placement = self.placement
  if !physical_equal(run, placement.run) || !self.current() {
    return Err(TaskNotCurrent)
  }
  @publication_host.prepare_placed_client_site_dispatch(
    placement.placement,
    coordinator,
    task_attempt,
    dispatch_id,
    handoff,
  )
  .map_err(issue => Placement(issue))
  .bind(delivery => {
    // Live Transfer and authority callbacks can invalidate the selected task.
    if !self.current() {
      Err(TaskNotCurrent)
    } else {
      Ok({ original: self, delivery, })
    }
  })
}

///|
/// Admit the original task's verified managed output through the common
/// completion port. The opaque material remains owned by that transport.
pub fn[P] InstalledCapturedSiteDispatch::complete(
  self : Self,
  port : @remote_completion.RemoteManagedCompletionPort[P, Int32],
  proof : @remote_completion.RemoteManagedCompletionProof[P],
  read_row : (Int32, Int32) -> Result[String, LocalValuesExecutionIssue],
  managed_inputs? : Array[@execution.ManagedProducerRead[Int32]],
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
    managed_inputs?,
  ).map(pair => {
    let (completed, material) = pair
    placed_values_result(completed, material, read_row)
  })
}
