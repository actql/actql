///|
pub(all) enum InstalledCapturedSiteDispatchIssue {
  ForeignRun
  TaskNotCurrent
  Placement(@publication_host.ClientCapturedSiteDispatchIssue)
}

///|
/// Borrow the task selected by the existing installed DAG. The owning Work
/// supplies the retained material, the adopted Sites and the Coordinator.
/// A stale slot or a material from another Run grants no new preparation.
pub fn prepare_installed_captured_site_dispatch(
  owner : ClientInstalledManagedRun,
  materials : @publication_host.ClientCapturedTaskRunMaterials,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  selected_slot : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  offers : ArrayView[@publication_host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  handoff~ : @publication_host.ClientRetainedTaskHandoff? = None,
) -> Result[
  @publication_host.ClientCapturedSiteDispatch,
  InstalledCapturedSiteDispatchIssue,
] {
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
  @publication_host.prepare_client_captured_site_dispatch(
    materials,
    coordinator,
    task,
    task_attempt,
    dispatch_id,
    offers,
    site_current,
    handoff~,
  ).map_err(issue => Placement(issue))
}
