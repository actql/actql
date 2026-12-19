///|
pub(all) enum NativeLocalFileTransferIssue {
  FileWork(NativeClientSourceWorkIssue)
  ForeignAcquisition
  Output(@host.PublicationOutputExportIssue)
  Placement(@local.InstalledCapturedSiteDispatchIssue)
  Delivery(NativeLocalPublisherBindingIssue)
}

///|
/// Open the existing Transfer export on the Local File's received holding.
/// This lends rows to the Transfer provider without transferring ownership
/// of the RowRun or retiring a producer still needed by another branch.
pub fn NativeClientRelationFileWork::prepare_original_file_transfer_export(
  self : Self,
  selected_slot : Int32,
  input : Int32,
  limits : @host.PublicationOutputExportLimits,
) -> Result[
  (Int32, @host.PublicationOutputExport),
  NativeLocalFileTransferIssue,
] {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.access.source is ManagedRelationFiles(owner, files) &&
    @local.borrow_installed_next_acquisition_for_transfer(
      owner, selected_slot, input,
    )
    is Some((producer, source)) &&
    files.get(producer) is Some({ physical: FileRow(_, _, _), .. }) &&
    @strategy.graph_task_original_index(
      @strategy.captured_dag_graph(self.run),
      producer,
    )
    is Some(original_task) else {
    return Err(ForeignAcquisition)
  }
  @host.prepare_acquired_task_publication_export(
    self.run,
    producer,
    source,
    limits,
  )
  .map(stream => (original_task, stream))
  .map_err(issue => Output(issue))
}

///|
/// Dispatch the original downstream task after its destination owns the
/// committed Transfer. The selected task uses the same Run and Publisher
/// throughout preparation, persistence and the physical send.
pub async fn[Reply] NativeClientRelationFileWork::send_original_file_compute(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  materials : @host.ClientCapturedTaskRunMaterials,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  selected_slot : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  offers : ArrayView[@host.ClientRemoteTaskPlacementOffer],
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
  handoff : @host.ClientRetainedTaskHandoff,
  send : async (String) -> Reply noraise,
) -> Result[Reply?, NativeLocalFileTransferIssue] noraise {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.access.source is ManagedRelationFiles(owner, _) &&
    self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  let selected_current = destination => {
    site_current(destination) &&
    @strategy.next_captured_task(self.run) == Some(selected_slot)
  }
  let placed = match
    @local.prepare_installed_captured_site_dispatch(
      owner,
      materials,
      coordinator,
      selected_slot,
      task_attempt,
      dispatch_id,
      offers,
      (site_key, site_generation, runtime_bundle_cid) => {
        selected_current({ site_key, site_generation, runtime_bundle_cid, })
      },
      handoff=Some(handoff),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Placement(issue))
  }
  let request = @remote_site.coordinator_dispatch_admission_request(
    placed.admission,
  )
  match publisher.record_original_placed_compute_delivery(start, placed) {
    Ok(_) => ()
    Err(issue) => return Err(Delivery(issue))
  }
  publisher
  .send_original_placed_compute(
    start,
    coordinator,
    request,
    placed.destination,
    selected_current,
    send,
  )
  .map_err(issue => Delivery(issue))
}
