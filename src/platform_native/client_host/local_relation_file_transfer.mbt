///|
pub(all) enum NativeLocalFileTransferIssue {
  FileWork(NativeClientSourceWorkIssue)
  ForeignAcquisition
  Output(@host.PublicationOutputExportIssue)
  Placement(@local.InstalledCapturedSiteDispatchIssue)
  Physical(@resources.LedgerIssue)
  Delivery(NativeLocalPublisherBindingIssue)
}

///|
fn[T] NativeLocalStoreOperation::with_original_file_delivery_read(
  self : Self,
  step : () -> Result[T, NativeLocalPublisherBindingIssue],
) -> Result[T, NativeLocalFileTransferIssue] {
  let phase_issue = (issue : NativeLocalStoreOperationIssue) => {
    NativeLocalFileTransferIssue::Delivery(OriginalOperation(None, issue))
  }
  self
  .with_original_work_read(_ => step(), _ => Ok(()), () => ())
  .map_err(phase_issue)
  .bind(pair => {
    let (result, entered) = pair
    result
    .map_err(issue => Delivery(issue))
    .bind(value => entered.map(_ => value).map_err(phase_issue))
  })
}

///|
/// Open the existing Transfer export on the Local File's received holding.
/// This lends rows to the Transfer provider without transferring ownership
/// of the RowRun or retiring a producer still needed by another branch.
pub fn NativeClientRelationFileWork::prepare_original_file_transfer_export(
  self : Self,
  placement : @local.InstalledCapturedSitePlacement,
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
  guard placement.current_slot(self.run) is Some(selected_slot) &&
    self.access.source is ManagedRelationFiles(owner, files) &&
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
/// Choose the exact destination before opening any Transfer writer for the
/// original File Work. The same placement is used to issue the Compute.
pub fn NativeClientRelationFileWork::plan_original_file_compute_placement(
  self : Self,
  materials : @host.ClientCapturedTaskRunMaterials,
  selected_slot : Int32,
  offers : ArrayView[@host.ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  registration_at : (@remote_site.RemoteRetainedInputDestination) -> @connector.CapabilityRegistration?,
) -> Result[@local.InstalledCapturedSitePlacement, NativeLocalFileTransferIssue] {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.access.source is ManagedRelationFiles(owner, _) else {
    return Err(ForeignAcquisition)
  }
  @local.plan_installed_captured_site_placement(
    owner, materials, selected_slot, offers, site_current, registration_at,
  ).map_err(issue => Placement(issue))
}

///|
/// Register the adopted Compute against the same File Work before Transfer.
/// The calling task scope retains this original execution through cleanup.
pub fn NativeClientRelationFileWork::start_original_file_compute(
  self : Self,
  placement : @local.InstalledCapturedSitePlacement,
  prepared : @connector.PreparedManagedExecution[
    Int32,
    Unit,
    @strategy.RunIssue,
  ],
) -> Result[@local.InstalledCapturedSiteExecution, NativeLocalFileTransferIssue] {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  placement.start(self.run, prepared).map_err(issue => Placement(issue))
}

///|
/// Dispatch the original downstream task after its destination owns the
/// committed Transfer. Borrow its handoff on both dispatch and observation.
/// A lost response only permits observing the same saved attempt.
/// The physical ports share the selected Site and its authenticated channel.
pub async fn NativeClientRelationFileWork::send_original_file_compute(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  execution : @local.InstalledCapturedSiteExecution,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
  handoff : @host.ClientRetainedTaskHandoff,
  send : async (String) -> @remote_site.RemoteDispatchResponse? noraise,
  observe : async (@remote_site.DispatchRequest) -> @remote_site.RemoteDispatchResponse? noraise,
) -> Result[NativePlacedFileCompute?, NativeLocalFileTransferIssue] noraise {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  let dispatched = match
    execution.prepare_dispatch(
      self.run,
      coordinator,
      task_attempt,
      dispatch_id,
      handoff,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Placement(issue))
  }
  let placed = dispatched.delivery()
  let selected_current = destination => {
    site_current(destination) && dispatched.current()
  }
  let request = @remote_site.coordinator_dispatch_admission_request(
    placed.admission,
  )
  let operation = self.access.base.operation
  let body = match
    operation.with_original_file_delivery_read(() => {
      publisher.claim_original_placed_compute(
        start, coordinator, placed, selected_current,
      )
    }) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  let response = match
    await_original_placed_file_compute(
      request,
      body,
      () => selected_current(placed.destination),
      () => dispatched.begin_physical_use(),
      send,
      observe,
    ) {
    Ok(Some(response)) => response
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  if !selected_current(placed.destination) {
    return Err(Placement(@local.TaskNotCurrent))
  }
  let record = match
    operation.with_original_file_delivery_read(() => {
      publisher.record_original_placed_compute_response(
        start, coordinator, request, response,
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @remote_site.remote_dispatch_response_evidence(response)
    is Some(evidence) &&
    @remote_site.remote_dispatch_response_subject(response) is Some(subject) &&
    @remote_site.remote_dispatch_response_measurement(response)
    is Some(measurement) else {
    return Ok(None)
  }
  Ok(Some({ dispatched, record, output: { evidence, subject, measurement, }, }))
}

///|
async fn await_original_placed_file_compute(
  request : @remote_site.DispatchRequest,
  body : String?,
  current : () -> Bool,
  begin : () -> Result[Unit, @resources.LedgerIssue],
  send : async (String) -> @remote_site.RemoteDispatchResponse? noraise,
  observe : async (@remote_site.DispatchRequest) -> @remote_site.RemoteDispatchResponse? noraise,
) -> Result[@remote_site.RemoteDispatchResponse?, NativeLocalFileTransferIssue] noraise {
  if body is Some(wire) {
    if !current() {
      return Err(Placement(@local.TaskNotCurrent))
    }
    match begin() {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
    if send(wire) is Some(response) {
      return Ok(Some(response))
    }
  }
  if !current() {
    return Err(Placement(@local.TaskNotCurrent))
  }
  // Absence of a response supplies no permission to send again.
  Ok(
    observe(request).filter(response => {
      @remote_site.remote_dispatch_response_kind(response)
      is @remote_site.StatusReply
    }),
  )
}

///|
/// Observed output from the original Publisher after its Write returned.
/// The physical receiver still owns the output material and must lend it
/// through the existing managed completion port.
struct NativePlacedFileCompute {
  dispatched : @local.InstalledCapturedSiteDispatch
  record : @remote_site.CoordinatorDispatchIntentRecord
  output : @remote_completion.RemoteManagedOutputProof
}

///|
pub fn[P] NativePlacedFileCompute::complete(
  self : Self,
  port : @remote_completion.RemoteManagedCompletionPort[P, Int32],
  material : P,
  read_row : (Int32, Int32) -> Result[String, @local.LocalValuesExecutionIssue],
  managed_inputs? : Array[@execution.ManagedProducerRead[Int32]],
) -> Result[
  @local.InstalledPlacedValuesResult,
  @remote_completion.RemoteManagedTaskCompletionIssue,
] {
  self.dispatched.complete(
    port,
    { coordinator: self.record, output: self.output, material, },
    read_row,
    managed_inputs?,
  )
}
