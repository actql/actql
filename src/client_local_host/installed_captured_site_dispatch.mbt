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
pub fn InstalledCapturedSitePlacement::prepare_dispatch(
  self : Self,
  run : @strategy.CapturedDAG,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  handoff : @publication_host.ClientRetainedTaskHandoff,
) -> Result[
  @publication_host.ClientCapturedSiteDispatch,
  InstalledCapturedSiteDispatchIssue,
] {
  if self.current_slot(run) is None {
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
  .bind(dispatch => {
    // Live Transfer and authority callbacks can invalidate the selected task.
    if self.current_slot(run) is Some(_) {
      Ok(dispatch)
    } else {
      Err(TaskNotCurrent)
    }
  })
}
