///|
pub(all) enum InstalledCapturedSiteDispatchIssue {
  ForeignRun
  TaskNotCurrent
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
  @publication_host.plan_client_captured_site_placement(
    materials, task, offers, site_current,
  )
  .map_err(issue => Placement(issue))
  .bind(placement => {
    // Site observation can re-enter the owning Host and stop this DAG.
    if @strategy.next_captured_task(run) == Some(selected_slot) {
      Ok({ run, slot: selected_slot, placement, })
    } else {
      Err(TaskNotCurrent)
    }
  })
}

///|
/// The chosen dispatch is carried by the same running task that owns its
/// resources and will receive its completion.
struct InstalledCapturedSiteDispatch {
  run : @strategy.CapturedDAG
  task : Int32
  execution : @strategy.TaskExecution
  delivery : @publication_host.ClientCapturedSiteDispatch
}

///|
pub fn InstalledCapturedSiteDispatch::delivery(
  self : Self,
) -> @publication_host.ClientCapturedSiteDispatch {
  self.delivery
}

///|
pub fn InstalledCapturedSiteDispatch::current(self : Self) -> Bool {
  @strategy.captured_task_execution_current(self.run, self.task, self.execution)
}

///|
pub fn InstalledCapturedSiteDispatch::begin_physical_use(
  self : Self,
) -> Result[Unit, @resources.LedgerIssue] {
  @strategy.begin_task_execution_use(self.run, self.execution)
}

///|
pub fn InstalledCapturedSitePlacement::prepare_dispatch(
  self : Self,
  run : @strategy.CapturedDAG,
  execution : @strategy.TaskExecution,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  handoff : @publication_host.ClientRetainedTaskHandoff,
) -> Result[InstalledCapturedSiteDispatch, InstalledCapturedSiteDispatchIssue] {
  let current = () => {
    @strategy.captured_task_execution_current(self.run, self.slot, execution)
  }
  if !physical_equal(self.run, run) || !current() {
    return Err(TaskNotCurrent)
  }
  @publication_host.prepare_placed_client_site_dispatch(
    self.placement,
    coordinator,
    task_attempt,
    dispatch_id,
    handoff,
  )
  .map_err(issue => Placement(issue))
  .bind(delivery => {
    let request = @remote_site.coordinator_dispatch_admission_request(
      delivery.admission,
    )
    // Live Transfer and authority callbacks can invalidate the selected task.
    if !current() ||
      @strategy.task_execution_registration_key(run, execution) !=
      Some(@remote_site.dispatch_request_connector_registration(request)) {
      Err(TaskNotCurrent)
    } else {
      Ok({ run, task: self.slot, execution, delivery, })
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
    self.run,
    self.task,
    self.execution,
    request,
    proof,
    managed_inputs?,
  ).map(pair => {
    let (completed, material) = pair
    placed_values_result(completed, material, read_row)
  })
}
