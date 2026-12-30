///|
pub(all) enum NativeLocalFileTransferIssue {
  FileWork(NativeClientSourceWorkIssue)
  ForeignAcquisition
  Output(@host.PublicationOutputExportIssue)
  SourceExport(@local.ClientSourceCaptureIssue)
  Placement(@local.InstalledCapturedSiteDispatchIssue)
  Physical(@resources.LedgerIssue)
  Delivery(NativeLocalPublisherBindingIssue)
  DispatchUnconfirmed
  TransferUnavailable
  OutputTransfer(@transfer_client.NativeRemoteTransferClientIssue)
  OutputDecode(@remote_output.NativeRemoteStandardInputFailure)
  DirectOutputIngress(@transfer_client.NativeDirectDestinationOperationIssue)
  RetainedInput(@host.ClientRetainedTaskInputIssue)
  Producer(@host.ClientRetainedInputIssue)
  DispatchUnavailable(@remote_site.CoordinatorExecutionObservation)
  Completion(@remote_completion.RemoteManagedTaskCompletionIssue)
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
async fn NativeLocalStoreOperation::return_placed_dispatch_in_original_business(
  self : Self,
  cleanup : NativeLocalFileTransferCleanup,
) -> Bool noraise {
  if self.receiver.borrowed_read {
    return cleanup()
  }
  let run = async fn() noraise {
    self.with_original_business_async(async fn() noraise { Ok(cleanup()) }, issue =>
      issue)
  }
  let capture = self.receiver.capture
  if capture.read_operation.is_entered() {
    return run() is Ok(true)
  }
  // Submission close can retry after the foreground Read has returned.
  // Borrow this capture's original Host and Store again for the same Work.
  capture.with_original_read_async(_ => run()) is Ok(Ok(true))
}

///|
priv struct NativePlacedFileAcquisition {
  task : Int32
  slot : Int32
  source : @execution_query.CapturedInputSource
  capture : @rows.RowSourceCapture
  snapshot_ref : String
}

///|
/// Borrow the exact File capture selected for Transfer. The RowRun still
/// owns those rows when another branch needs the same acquisition.
fn NativeClientRelationFileWork::original_file_acquisition_for_transfer(
  self : Self,
  execution : @local.InstalledCapturedSiteExecution,
) -> Result[NativePlacedFileAcquisition, NativeLocalFileTransferIssue] {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.run is Some(run) &&
    self.access.source.managed_keyed_source() is None &&
    self.access.source is ManagedRelationFiles(owner, files, _) &&
    execution.borrow_acquisition_for_transfer(owner)
    is Some((producer, source, capture)) &&
    @rows.row_capture_query_snapshot_ref(capture) is Some(snapshot_ref) &&
    files.get(producer)
    is Some(
      { input: ReadRows({ authority: { file_locator: Some(_), .. }, .. }), },
    ) &&
    @strategy.graph_task_original_index(
      @strategy.captured_dag_graph(run),
      producer,
    )
    is Some(original_task) else {
    return Err(ForeignAcquisition)
  }
  Ok({ task: original_task, slot: producer, source, capture, snapshot_ref, })
}

///|
/// Bind an already committed Transfer once. Status observation borrows this
/// same delivery and never opens another Transfer or execution reservation.
fn NativeClientRelationFileWork::prepare_original_file_compute_dispatch(
  self : Self,
  execution : @local.InstalledCapturedSiteExecution,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  producer : @host.ClientRetainedInputProducer,
  transfer_cid : String,
  receipt : @host.ClientRetainedTransferReceipt,
  transfer_destination : @remote_site.RemoteRetainedInputDestination,
  transfer_authority : @host.ClientRetainedTransferAuthority,
  publisher : NativeLocalPublisherBinding,
) -> Result[NativePlacedFileDispatch, NativeLocalFileTransferIssue] {
  guard self.run is Some(run) else {
    return Err(Placement(@local.TaskNotCurrent))
  }
  execution
  .prepare_dispatch(
    run,
    coordinator,
    task_attempt,
    dispatch_id,
    producer,
    receipt,
    transfer_destination,
    transfer_authority,
    () => publisher.authority.scope,
    authorize_route=Some(request => {
      @transfer.request_cid(request) == transfer_cid
    }),
  )
  .map(pair => {
    let (dispatch, handoff) = pair
    { dispatch, coordinator, handoff, observe_only: false, }
  })
  .map_err(issue => {
    match issue {
      @local.Placement(@host.RetainedInput(@host.Input(input))) =>
        RetainedInput(input)
      _ => Placement(issue)
    }
  })
}

///|
/// A prepared delivery keeps the original attempt across cooperative waits.
/// Once this owner tries its durable claim, it can only observe the outcome.
struct NativePlacedFileDispatch {
  dispatch : @local.InstalledCapturedSiteDispatch
  coordinator : @remote_site.CoordinatorDispatchJournal
  handoff : @host.ClientRetainedTaskHandoff
  mut observe_only : Bool
}

///|
/// Lend the exact receiving Site the active Task's retained input route.
/// The peer comes from the authenticated Site transport. The original Run
/// publisher owns the Coordinator snapshot and the current Start check.
pub fn NativeClientRelationFileWork::read_original_file_consumer_plan(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativePlacedFileDispatch,
  consumer_cid : String,
  peer_site : String,
  peer_generation : Int32,
) -> Result[@host.ClientRetainedConsumerPlan, NativeLocalFileTransferIssue] {
  guard self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  guard self.run is Some(run) && original.dispatch.current(run) else {
    return Err(Placement(@local.TaskNotCurrent))
  }
  let request = @remote_site.coordinator_dispatch_admission_request(
    original.dispatch.delivery().admission,
  )
  guard @remote_site.dispatch_request_identity(request) == consumer_cid else {
    return Err(RetainedInput(@host.InvalidBinding))
  }
  self.access.base.operation
  .with_original_file_delivery_read(() => {
    publisher.read_original_placed_dispatch(start, request, read => {
      @journal.read_coordinator_consumer_in_original_read(
        read,
        original.coordinator,
        request,
      ).map(pair => {
        let (delivery, record) = pair
        original.handoff.admit_current_consumer(
          delivery, record, peer_site, peer_generation,
        )
      })
    })
  })
  .bind(result => result.map_err(issue => RetainedInput(issue)))
}

///|
pub(all) enum NativePlacedFileProgress {
  AwaitingFileEvidence
  PlacedFileOutput(NativePlacedFileCompute)
}

///|
/// The authenticated transport acknowledges a Site observation only after
/// this callback returns its original Coordinator commit.
pub type NativePlacedFileReceive = (
  String,
  Int32,
  @remote_site.RemoteDispatchResponse,
) -> Result[NativePlacedFileObservation, NativeLocalFileTransferIssue]

///|
struct NativePlacedFileObservation {
  record : @remote_site.CoordinatorDispatchIntentRecord
  response : @remote_site.RemoteDispatchResponse
}

///|
/// Send the original dispatch only if its durable claim supplies its body.
/// Later turns query the same admitted attempt through the authenticated Site.
pub async fn NativeClientRelationFileWork::advance_original_file_compute(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativePlacedFileDispatch,
  site_current : (@remote_site.RemoteRetainedInputDestination) -> Bool,
  send : async (String, NativePlacedFileReceive) -> NativePlacedFileObservation? noraise,
  observe : async (@remote_site.DispatchRequest, NativePlacedFileReceive) -> NativePlacedFileObservation? noraise,
) -> Result[NativePlacedFileProgress, NativeLocalFileTransferIssue] noraise {
  match self.require_current(observe_fresh_run=true) {
    Ok(_) => ()
    Err(issue) => return Err(FileWork(issue))
  }
  guard self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  let dispatched = original.dispatch
  let coordinator = original.coordinator
  guard self.run is Some(run) && dispatched.current(run) else {
    return Err(Placement(@local.TaskNotCurrent))
  }
  let placed = dispatched.delivery()
  let selected_current = destination => {
    site_current(destination) &&
    self.run is Some(current) &&
    dispatched.current(current)
  }
  let request = @remote_site.coordinator_dispatch_admission_request(
    placed.admission,
  )
  let operation = self.access.base.operation
  let body = if original.observe_only {
    None
  } else {
    original.observe_only = true
    match
      operation.with_original_file_delivery_read(() => {
        publisher.claim_saved_placed_file(
          start, coordinator, placed, selected_current,
        )
      }) {
      Ok(body) => body
      Err(issue) => return Err(issue)
    }
  }
  let receive : NativePlacedFileReceive = (peer_site, peer_generation, response) => {
    let destination = placed.destination
    if peer_site != destination.site_key ||
      peer_generation != destination.site_generation ||
      !selected_current(destination) {
      return Err(RetainedInput(@host.AuthorizationUnavailable))
    }
    operation.record_file_site_observation(
      publisher, start, coordinator, request, response,
    )
  }
  let observation = match
    await_original_placed_file_compute(
      request,
      body,
      () => selected_current(placed.destination),
      () => dispatched.begin_physical_use(),
      wire => send(wire, receive),
      selected => observe(selected, receive),
      value => {
        @remote_site.remote_dispatch_response_kind(value.response)
        is @remote_site.StatusReply
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !selected_current(placed.destination) {
    return Err(Placement(@local.TaskNotCurrent))
  }
  match confirmed_placed_file_output(request, observation) {
    Ok(Some((record, output))) =>
      Ok(PlacedFileOutput({ dispatched, record, output, }))
    Ok(None) => Ok(AwaitingFileEvidence)
    Err(issue) => Err(issue)
  }
}

///|
fn confirmed_placed_file_output(
  request : @remote_site.DispatchRequest,
  confirmed : NativePlacedFileObservation?,
) -> Result[
  (
    @remote_site.CoordinatorDispatchIntentRecord,
    @remote_completion.RemoteManagedOutputProof,
  )?,
  NativeLocalFileTransferIssue,
] {
  // The durable offer may already be executing. Preserve that task and its
  // holding through the next observation when the transport has no reply.
  guard confirmed is Some({ record, response, }) else { return Ok(None) }
  let (definition, task) = @remote_site.dispatch_request_task_scope(request)
  guard @remote_site.coordinator_dispatch_intent_matches_request(
      record, request,
    ) &&
    @remote_site.coordinator_execution_observation(
      record,
      @remote_site.dispatch_request_journal_key(request)[0],
      definition,
      task,
    )
    is Ok(observation) else {
    return Err(DispatchUnconfirmed)
  }
  guard observation.cleanup is Some(@remote_site.CleanupActive) &&
    !observation.evidence_rejected else {
    return Err(DispatchUnavailable(observation))
  }
  match observation.execution {
    Some(
      @remote_site.Accepted
      | @remote_site.Provisioning
      | @remote_site.Running,
    ) => Ok(None)
    Some(@remote_site.NativeSettled) =>
      match
        (
          @remote_site.remote_dispatch_response_evidence(response),
          @remote_site.remote_dispatch_response_subject(response),
          @remote_site.remote_dispatch_response_measurement(response),
        ) {
        (Some(evidence), Some(subject), Some(measurement)) =>
          if @remote_site.coordinator_managed_output_matches(
              record, request, evidence, subject, measurement,
            ) {
            Ok(Some((record, { evidence, subject, measurement, })))
          } else {
            Err(DispatchUnconfirmed)
          }
        _ => Ok(None)
      }
    Some(@remote_site.ExecutionFailed | @remote_site.ExecutionCancelled) =>
      Err(DispatchUnavailable(observation))
    Some(@remote_site.ExecutionUnknown) | None => Err(DispatchUnconfirmed)
  }
}

///|
async fn[T] await_original_placed_file_compute(
  request : @remote_site.DispatchRequest,
  body : String?,
  current : () -> Bool,
  begin : () -> Result[Unit, @resources.LedgerIssue],
  send : async (String) -> T? noraise,
  observe : async (@remote_site.DispatchRequest) -> T? noraise,
  is_status : (T) -> Bool,
) -> Result[T?, NativeLocalFileTransferIssue] noraise {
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
  Ok(observe(request).filter(is_status))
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
/// The returned payload uses its own checked task preparation and capacity.
priv struct NativePlacedFileOutputReceiver {
  preparation : @execution.CompletionPreparation
  target : @pipeline_typing.Target
  limits : @remote_output.NativeRemoteStandardTransferSourceLimits
  measurement : @execution.FixedInputGuardMeasureLimits
}

///|
fn prepare_placed_file_output_receiver(
  completion : @local.InstalledPlacedCompletion,
  route : @host.ClientHostExecutionSiteOutputRoute,
  transfer_limit : Int64,
  compute : @connector.ManagedFixedComputeRequest[Int32],
) -> NativePlacedFileOutputReceiver? {
  let preparation = completion.preparation
  guard physical_equal(
    @execution.completion_preparation_owner(preparation),
    @connector.managed_fixed_compute_request_owner(compute),
  ) else {
    return None
  }
  let capacity = @connector.managed_fixed_compute_request_capacity(compute)
  let (max_wire_bytes, max_read_bytes) = match route {
    @host.DirectOutput(limits) =>
      (Int64::min(transfer_limit, limits.max_bytes), limits.max_read_bytes)
    @host.StoredOutput =>
      (transfer_limit, @transfer.destination_read_window_limit)
  }
  Some({
    preparation,
    target: completion.target,
    limits: {
      max_rows: Int32::min(completion.max_rows, capacity.max_rows),
      max_wire_bytes: Int64::min(
        max_wire_bytes,
        completion.max_wire_bytes.to_int64(),
      ).to_int(),
      max_read_bytes: Int32::min(max_read_bytes, completion.max_batch_bytes),
      max_entries: completion.max_entries,
      max_name_bytes: completion.max_name_bytes,
      values: completion.values,
      wire: completion.wire,
    },
    measurement: completion.measurement,
  })
}

///|
fn NativePlacedFileCompute::complete_stored_output(
  self : Self,
  request : @remote_site.DispatchRequest,
  payload : @payload.PublicationPayloadRequest,
  task : Int32,
  compute : @connector.ManagedFixedComputeRequest[Int32],
  receiver : NativePlacedFileOutputReceiver,
  inputs : Array[@execution.ManagedInputBinding],
  completed : @execution.CompletedOutput,
) -> Result[@local.InstalledPlacedValuesResult, NativeLocalFileTransferIssue] {
  let limits = receiver.limits
  let capacity = @connector.managed_fixed_compute_request_capacity(compute)
  let row = match
    @execution.prepare_completed_output_row_wire_reader(
      completed,
      limits.wire.max_nodes,
      limits.wire.max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Output(@host.Output(issue)))
  }
  let values = match
    @execution.prepare_managed_output_values(
      @connector.managed_fixed_compute_request_owner(compute),
      receiver.target,
      limits.max_rows,
      limits.values,
      capacity.max_value_bytes,
      receiver.measurement,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        Completion(
          @remote_completion.Remote(
            @remote_completion.Values(@execution.Values(issue)),
          ),
        ),
      )
  }
  let profile = @execution.selected_managed_execution_profile()
  let expectation : @remote_completion.RemoteManagedOutputExpectation = {
    managed_profile_cid: @execution.managed_execution_profile_cid(profile),
    result_schema_cid: @payload.publication_payload_request_schema(payload),
    logical_view_cid: @payload.publication_payload_request_logical_relation(
      payload,
    ),
    representation_codec_cid: @payload.publication_payload_request_codec(
      payload,
    ),
  }
  let port = match
    @remote_completion.prepare_remote_managed_completion_port(
      values,
      request,
      expectation,
      profile,
      receiver.preparation,
      receiver.target,
      limits.max_entries,
      limits.max_name_bytes,
      (_ : Unit, _, _, _, _) => {
        Some((task, () => @execution.completed_output_available(completed)))
      },
      common_inputs=inputs,
      obligations=@connector.managed_fixed_compute_request_obligations(compute),
    ) {
    Ok(value) => value
    Err(issue) => {
      @execution.cancel_managed_output_values(values) |> ignore
      return Err(Completion(@remote_completion.Remote(issue)))
    }
  }
  self.dispatched
  .complete(
    port,
    { coordinator: self.record, output: self.output, material: (), },
    (_, index) => {
      row(index, limits.wire.max_bytes).map_err(_ => @local.MissingOutput)
    },
  )
  .map_err(issue => {
    @remote_completion.cancel_remote_managed_completion_port(port) |> ignore
    Completion(issue)
  })
}

///|
priv struct NativePlacedFilePublication {
  attempt : @publication.PublicationContract
  result : @publication.PublicationContract
}

///|
/// Borrow the publication occurrence already chosen by the common File Host.
/// Every Result contributes to the Run request. Its first Named Result in
/// checked order names this task's one retained return Transfer.
fn NativeClientRelationFileWork::placed_file_publication(
  self : Self,
  task : Int32,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
) -> Result[NativePlacedFilePublication?, NativeLocalFileTransferIssue] {
  guard self.run is Some(run) else {
    return Err(Placement(@local.TaskNotCurrent))
  }
  let graph = @strategy.captured_dag_graph(run)
  let program = @strategy.graph_program_definition_cid(graph)
  let definitions = []
  let mut selected = None
  for index in 0..<@strategy.graph_result_count(graph) {
    guard @strategy.graph_result_name(graph, index) is Some(name) &&
      @publication.prepare_result_definition(program, name) is Ok(result) else {
      return Err(DispatchUnconfirmed)
    }
    let definition = @publication.result_definition_contract(result)
    definitions.push(definition)
    if selected is None &&
      @strategy.graph_result_task(graph, index) == Some(task) {
      selected = Some(definition)
    }
  }
  guard selected is Some(result) else { return Ok(None) }
  let (max_wire_bytes, max_nodes, max_depth) = file_publication_contract_limits
  intent
  .issue_request(
    self.definition,
    definitions,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
  .bind(request => {
    occurrence.issue_attempt(
      request,
      self.definition,
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
  })
  .map(attempt => Some({ attempt, result, }))
  .map_err(_ => DispatchUnconfirmed)
}

///|
pub struct NativePlacedFileOutputPlanPoll {
  dispatch : @remote_site.DispatchRequest
  intent : @remote_site.RemoteOutputIntent
  subject : @remote_site.RemoteManagedOutputSubject
  envelope : String
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
  admit : (String) -> Result[
    NativePlacedFileOutputDelivery,
    NativeLocalFileTransferIssue,
  ]
}

///|
pub struct NativePlacedFileOutputDelivery {
  original : @remote_site.DurableCoordinatorOutputRecord
  offer : String?
  direct_ingress : NativePlacedFileDirectIngress?
  retain_store_payload : ((
    @transfer_client.NativeRemoteDestinationMaterialUse,
    Int32,
  ) -> Result[
    @publication_store.NativePublicationPayloadInfo,
    NativeLocalFileTransferIssue,
  ])?
}

///|
pub struct NativePlacedFileOutputReportPoll {
  dispatch : @remote_site.DispatchRequest
  intent : @remote_site.RemoteOutputIntent
  payload_request : @payload.PublicationPayloadRequest
  transfer_request : @transfer.RemoteTransferRequest
  envelope : String
  observe_only : Bool
  direct : Bool
  delivery : NativePlacedFileOutputDelivery
  admit : (String) -> Result[
    NativePlacedFileOutputAcknowledgement,
    NativeLocalFileTransferIssue,
  ]
}

///|
pub struct NativePlacedFileOutputAcknowledgement {
  priv attempt : @local.InstalledCapturedSiteDispatch
  priv output : @remote_site.DurableCoordinatorOutputRecord
  priv verified_seal : @publication_store.NativePublicationPayloadInfo?
  wire : String
}

///|
pub type NativePlacedFileOutputReportReceiver = (
  @remote_site.DurableCoordinatorOutputRecord,
  String,
) -> Result[NativePlacedFileOutputAcknowledgement, NativeLocalFileTransferIssue]

///|
pub(all) struct NativePlacedFileConsumerCurrentReply {
  query : String
  reply : String
}

///|
pub type NativePlacedFileConsumerCurrent = async (String, String, Int32, String) -> Result[
  NativePlacedFileConsumerCurrentReply?,
  NativeLocalFileTransferIssue,
] noraise

///|
/// Serve a retained input observation from the same Host that owns the File
/// producer. After the physical receipt read, borrow current Run authority
/// again before issuing the existing retained-current wire.
async fn observe_original_placed_file_consumer(
  read : () -> Result[
    @host.ClientRetainedConsumerPlan,
    NativeLocalFileTransferIssue,
  ],
  query_id : String,
  transfer_journal : @transfer_journal.Journal,
  exchange : @transfer_client.NativeDirectTransferHttpExchange,
  origin : String,
  current : () -> Bool,
) -> Result[NativePlacedFileConsumerCurrentReply?, NativeLocalFileTransferIssue] noraise {
  let original = match read() {
    Ok(value) => value
    Err(
      ForeignAcquisition
      | Placement(@local.TaskNotCurrent)
      | RetainedInput(@host.InvalidBinding),
    ) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let (query, envelope) = match
    @remote_site.prepare_remote_poll_retained_input_current(
      original.plan,
      query_id,
    ) {
    Ok(value) => value
    Err(_) => return Err(RetainedInput(@host.Encoding))
  }
  let request = @remote_site.remote_retained_input_plan_transfer(original.plan)
  let receipt = match
    @transfer_client.observe_direct_destination_material_cooperative(
      exchange, origin, request, current,
    ) {
    Ok((value, false)) if @transfer.destination_receipt_cid(value) ==
      original.receipt_cid => value
    Ok(_) => return Err(RetainedInput(@host.ForeignTransfer))
    Err(issue) => return Err(OutputTransfer(issue))
  }
  let latest = match read() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if latest.receipt_cid != original.receipt_cid ||
    @remote_site.remote_retained_input_plan_identity(latest.plan) !=
    @remote_site.remote_retained_input_plan_identity(original.plan) {
    return Err(RetainedInput(@host.ForeignTransfer))
  }
  let record = match transfer_journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
  }
  @remote_site.prepare_remote_retained_input_current_reply(
    query, record, receipt,
  )
  .map_err(_ => RetainedInput(@host.ForeignTransfer))
  .map(reply => {
    Some({
      query: envelope,
      reply: @remote_site.remote_retained_input_current_reply_json(reply),
    })
  })
}

///|
fn NativeLocalStoreOperation::record_file_site_observation(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  start : NativeClientWorkFirstStart,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  request : @remote_site.DispatchRequest,
  response : @remote_site.RemoteDispatchResponse,
  admission~ : @journal.CoordinatorResponseAdmission = ExecutionObservation,
) -> Result[NativePlacedFileObservation, NativeLocalFileTransferIssue] {
  self.with_original_file_delivery_read(() => {
    publisher
    .record_original_placed_file_response(
      start,
      coordinator,
      request,
      response,
      admission~,
    )
    .map(record => { record, response, })
  })
}

///|
fn[T] NativeClientRelationFileWork::with_current_placed_output(
  self : Self,
  dispatch : @local.InstalledCapturedSiteDispatch,
  site_current : () -> Bool,
  work : () -> Result[T, NativeLocalFileTransferIssue],
) -> Result[T, NativeLocalFileTransferIssue] {
  guard self.run is Some(run) && dispatch.current(run) && site_current() else {
    return Err(Placement(@local.TaskNotCurrent))
  }
  self
  .require_current(observe_fresh_run=true)
  .map_err(issue => FileWork(issue))
  .bind(_ => {
    self.access.base.operation
    .with_original_file_delivery_read(() => Ok(work()))
    .bind(result => result)
  })
}

///|
/// Export the already captured File task through the existing Site output
/// owner. The export borrows its rows; the original Work still owns the DAG.
fn NativeClientRelationFileWork::prepare_file_producer_output(
  self : Self,
  acquisition : NativePlacedFileAcquisition,
  request : @remote_site.DispatchRequest,
  budget : @remote_site.RemoteDispatchBudget,
  transfer : @host.ClientRetainedTransferAuthority,
  current : () -> Bool,
) -> Result[
  @remote_runtime.NativeRemotePhysicalExecution,
  NativeLocalFileTransferIssue,
] {
  guard current() &&
    self.run is Some(run) &&
    self.access.source is ManagedRelationFiles(owner, _, _) &&
    self.capture_times is Some((started, completed)) &&
    @local.installed_managed_capture_plan(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Ok(plan) &&
    @local.prepared_installed_managed_capture_acquisition(
      plan,
      acquisition.slot,
    )
    is Some(original) else {
    return Err(ForeignAcquisition)
  }
  let (held, _) = @remote_site.remote_dispatch_budget_capacity(budget)
  let max_retained_bytes = Int64::min(held, transfer.max_referenced_bytes)
  let output_export = match
    @local.client_adopted_source_transfer_export_limits(
      acquisition.source,
      original,
      Int64::min(max_retained_bytes, 2147483647L).to_int(),
      @transfer.destination_read_window_limit - 1,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceExport(issue))
  }
  let limits : @remote_output.NativeRemoteStandardTaskLimits = {
    output_export,
    max_manifest_bytes: transfer.max_manifest_bytes,
    max_retained_bytes,
    transfer_chunk_target: transfer.max_chunks,
  }
  let output = match
    @host.prepare_acquired_task_publication_export(
      run,
      acquisition.slot,
      acquisition.source,
      limits.output_export,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Output(issue))
  }
  let graph = @strategy.captured_dag_graph(run)
  let scope = @host.client_request_authority_scope_cid(self.start.request())
  Ok(
    @remote_output.prepare_native_remote_standard_output_from_export(
      request,
      acquisition.task,
      output,
      () => true,
      limits,
      budget,
      confirm_output=Some(current),
      source_observation=Some((dispatch, exported) => {
        guard exported.captured_source_identity(acquisition.source)
          is Ok(identity) &&
          issue_original_query_file_evidence(
            graph,
            acquisition.slot,
            original,
            acquisition.capture,
            acquisition.source,
            identity,
            scope,
            completed,
          )
          is Ok((input, source)) else {
          return Err("file-producer-source-evidence")
        }
        @remote_site.prepare_remote_source_observation(
          dispatch,
          acquisition.task,
          source,
          input,
          started,
          completed,
        ).map_err(_ => "file-producer-source-observation")
      }),
    ),
  )
}

///|
/// Observe a durable producer first. If it has no receipt yet, query its
/// original attempt through the adopted Site. This never starts the File read.
fn NativeClientRelationFileWork::prepare_original_file_producer(
  self : Self,
  placement : @local.InstalledCapturedSitePlacement,
  publisher : NativeLocalPublisherBinding,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  acquisition : NativePlacedFileAcquisition,
  dispatch : @host.ClientCapturedSiteDispatch,
  claim : Bool,
  producer_runtime : NativeLocalFileProducerRuntime,
  publish : (NativePlacedFileReceive) -> NativePlacedFileObservation?,
  adopted : NativeLocalFileProducer,
  execution : @local.InstalledCapturedSiteExecution,
) -> Result[@host.ClientRetainedInputProducer?, NativeLocalFileTransferIssue] {
  guard self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  let operation = self.access.base.operation
  let request = @remote_site.coordinator_dispatch_admission_request(
    dispatch.admission,
  )
  let matches_capture = (source : @remote_site.RemoteSourceObservation) => {
    @remote_site.remote_source_observation_matches_capture(
      source,
      acquisition.task,
      acquisition.snapshot_ref,
    )
  }
  let receive : NativePlacedFileReceive = (peer_site, peer_generation, response) => {
    if peer_site != adopted.binding.site_key ||
      peer_generation != adopted.binding.site_generation ||
      !execution.current() {
      return Err(RetainedInput(@host.AuthorizationUnavailable))
    }
    if @remote_site.remote_dispatch_response_evidence(response) is Some(_) {
      guard @remote_site.remote_dispatch_response_source_observation(response)
        is Some(source) &&
        matches_capture(source) else {
        return Err(ForeignAcquisition)
      }
    }
    operation.record_file_site_observation(
      publisher, start, coordinator, request, response,
    )
  }
  let borrow = (
    record : @remote_site.CoordinatorDispatchIntentRecord,
    output : @remote_completion.RemoteManagedOutputProof,
  ) => {
    placement
    .prepare_retained_producer(
      request,
      output.evidence,
      output.subject,
      output.measurement,
      record,
      () => {
        operation
        .with_original_file_delivery_read(() => {
          publisher.read_original_placed_dispatch(start, request, original => {
            @journal.read_current_coordinator_dispatch_in_original_read(
              original, coordinator, request,
            )
          })
        })
        .to_option()
      },
    )
    .map(value => Some(value))
    .map_err(issue => Producer(issue))
  }
  let accept = (observation : NativePlacedFileObservation?) => {
    confirmed_placed_file_output(request, observation).bind(confirmed => {
      guard confirmed is Some((record, output)) else { return Ok(None) }
      borrow(record, output)
    })
  }
  if claim {
    let body = match
      operation.with_original_file_delivery_read(() => {
        publisher.claim_original_placed_file(start, coordinator, dispatch, source_site => {
          execution.current() && producer_runtime.site_current(source_site)
        })
      }) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if body is Some(_) {
      return accept(publish(receive))
    }
  }
  let original = match
    operation.with_original_file_delivery_read(() => {
      publisher.read_original_placed_dispatch(start, request, original => {
        @journal.read_coordinator_dispatch_observation_in_original_read(
          original, coordinator, request,
        )
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let saved = @journal.recovered_coordinator_dispatch_record(original)
  if @journal.recovered_coordinator_dispatch_source_observation(original)
    is Some(source) {
    guard matches_capture(source) &&
      @journal.recovered_coordinator_dispatch_evidence(original)
      is Some(evidence) &&
      @journal.recovered_coordinator_dispatch_subject(original) is Some(subject) &&
      @journal.recovered_coordinator_dispatch_measurement(original)
      is Some(measurement) else {
      return Err(ForeignAcquisition)
    }
    return borrow(saved, { evidence, subject, measurement, })
  }
  let (run_definition, task_key) = @remote_site.dispatch_request_task_scope(
    request,
  )
  guard @remote_site.coordinator_execution_observation(
      saved,
      @remote_site.dispatch_request_journal_key(request)[0],
      run_definition,
      task_key,
    )
    is Ok(status) else {
    return Err(DispatchUnconfirmed)
  }
  if status.execution_terminal ||
    status.evidence_rejected ||
    status.cleanup_complete {
    return Err(DispatchUnavailable(status))
  }
  accept(producer_runtime.observe(request, receive))
}

///|
/// A lost reply can lend an exact receipt observation for the original
/// Transfer. That observation has no authority to issue another copy.
pub(all) enum NativePlacedFileTransferProgress[T] {
  TransferReceived(T)
  TransferWaiting(async () -> Result[T?, NativeLocalFileTransferIssue] noraise)
}

///|
priv enum NativePlacedFileTransferState[T] {
  TransferNotStarted
  TransferObserving(
    async () -> Result[T?, NativeLocalFileTransferIssue] noraise,
  )
  TransferReturned
}

///|
priv struct NativePlacedFileTransferGate[T] {
  mut state : NativePlacedFileTransferState[T]
  mut started : Bool
}

///|
fn[T] NativePlacedFileTransferGate::close(
  self : Self[T],
  stopped : () -> Bool,
) -> Bool {
  !self.started || stopped()
}

///|
async fn[T] NativePlacedFileTransferGate::advance(
  self : Self[T],
  begin : async () -> Result[
    NativePlacedFileTransferProgress[T],
    NativeLocalFileTransferIssue,
  ] noraise,
) -> Result[T?, NativeLocalFileTransferIssue] noraise {
  let state = self.state
  self.state = TransferReturned
  match state {
    TransferNotStarted =>
      match begin() {
        Ok(TransferReceived(receipt)) => Ok(Some(receipt))
        Ok(TransferWaiting(observe)) => {
          self.state = TransferObserving(observe)
          Ok(None)
        }
        Err(issue) => Err(issue)
      }
    TransferObserving(observe) =>
      match observe() {
        Ok(None) => {
          self.state = TransferObserving(observe)
          Ok(None)
        }
        outcome => outcome
      }
    TransferReturned => Err(TransferUnavailable)
  }
}

///|
/// Prepare the retained producer output under the already claimed Site task.
pub type NativePlacedFileProducerOutput = () -> Result[
  @remote_runtime.NativeRemotePhysicalExecution,
  NativeLocalFileTransferIssue,
]

///|
/// Synchronous preparation and custody from the admitted implementation.
pub(all) struct NativePlacedFileSynchronousPhysical {
  now_unix_ms : () -> Int64
  destination_current : (@remote_site.RemoteRetainedInputDestination) -> Bool
}

///|
/// I/O borrowed from one already adopted execution Site and its Transfer.
/// Transfer reads the exact retained producer output. Its physical reader stays
/// with the Transfer until the receipt or a confirmed stop returns it.
pub(all) struct NativePlacedFilePhysical {
  synchronous : NativePlacedFileSynchronousPhysical
  exchange_input : @transfer_client.NativeDirectTransferHttpExchange
  send : async (
    String,
    NativePlacedFileReceive,
    NativePlacedFileConsumerCurrent,
  ) -> NativePlacedFileObservation? noraise
  observe : async (
    @remote_site.DispatchRequest,
    NativePlacedFileReceive,
    NativePlacedFileConsumerCurrent,
  ) -> NativePlacedFileObservation? noraise
  prepare_cleanup : (
    @remote_site.DispatchRequest,
    Bool,
    NativePlacedFileReceive,
    (NativePlacedFileObservation) -> Bool,
  ) -> async (Bool) -> Bool noraise
  seal_stored_output : ((NativePlacedFileOutputDelivery) -> Result[
    Unit,
    NativeLocalFileTransferIssue,
  ])?
  plan_output : async (NativePlacedFileOutputPlanPoll) -> Result[
    NativePlacedFileOutputDelivery,
    NativeLocalFileTransferIssue,
  ] noraise
  report_output : async (NativePlacedFileOutputReportPoll) -> Result[
    NativePlacedFileOutputAcknowledgement,
    NativeLocalFileTransferIssue,
  ] noraise
}

///|
fn NativeClientRelationFileWork::prepare_placed_dispatch_cleanup(
  self : Self,
  original : NativePlacedFileDispatch,
  publisher : NativeLocalPublisherBinding,
  start : NativeClientWorkFirstStart,
  physical : NativePlacedFilePhysical,
  release_output : Bool,
) -> NativeLocalFileTransferCleanup {
  let delivery = original.dispatch.delivery()
  let request = @remote_site.coordinator_dispatch_admission_request(
    delivery.admission,
  )
  let destination = delivery.destination
  let coordinator = original.coordinator
  let admission : @journal.CoordinatorResponseAdmission = if release_output {
    OutputReleaseObservation
  } else {
    CancellationCleanupObservation
  }
  let operation = self.access.base.operation
  let receive : NativePlacedFileReceive = (peer, generation, response) => {
    guard peer == destination.site_key &&
      generation == destination.site_generation else {
      return Err(RetainedInput(@host.AuthorizationUnavailable))
    }
    operation.record_file_site_observation(
      publisher,
      start,
      coordinator,
      request,
      response,
      admission~,
    )
  }
  let retired = if release_output {
    @remote_site.coordinator_can_retire_release_delivery
  } else {
    @remote_site.coordinator_can_retire_cancellation_delivery
  }
  let current_retirement = () => {
    operation.with_original_file_delivery_read(() => {
      publisher.read_original_placed_dispatch(
        start,
        request,
        read => {
          @journal.read_current_coordinator_dispatch_in_original_read(
            read, coordinator, request,
          ).map(retired)
        },
        admission~,
      )
    })
  }
  let offer = (physical.prepare_cleanup)(request, release_output, receive, observed => {
    // Another admitted observation can replace this record with loss or
    // quarantine while the acknowledgement handler is suspended.
    retired(observed.record) && current_retirement() is Ok(true)
  })
  async fn() noraise {
    // A lost acknowledgement may already have committed. Reuse that
    // exact observation, and check the current owner before another offer.
    match current_retirement() {
      Ok(already_retired) => offer(already_retired)
      Err(_) => false
    }
  }
}

///|
/// A single observation on the adopted gateway's existing mTLS channel.
pub(all) struct NativePlacedFileSiteAdmission {
  observe : async (String, Int32, String, String, Int32, (String) -> Bool) -> Bool noraise
}

///|
priv struct NativeLocalFileSiteObservation {
  query : @remote_site.RemoteSiteAdmissionQuery
  statistics : @execution_query.CapturedSourceStatistics
}

///|
/// Current Site registration and physical loans for the adopted Coordinator.
pub(all) struct NativeLocalFileSitePorts {
  physical : NativePlacedFilePhysical
}

///|
pub fn NativeLocalFileSiteInstallation::receiver_destination(
  self : Self,
) -> @remote_site.RemoteRetainedInputDestination? {
  self.receiver.map(receiver => receiver.site.destination)
}

///|
fn placed_file_execution_issue(
  issue : NativeLocalFileTransferIssue,
) -> @local.LocalValuesExecutionIssue {
  match issue {
    Physical(_) | Placement(Start(@strategy.Physical(_))) =>
      @local.InvalidLimits
    Output(_) | OutputDecode(_) | Completion(_) => @local.MissingOutput
    _ => @local.Fenced
  }
}

///|
/// The one adopted Host, its execution placement and its gateway credentials
/// are captured together. The listener and physical ports are acquired after
/// the Read has returned.
pub struct NativeLocalFileSiteInstallation {
  priv host : NativeLocalHostConnection
  priv journal : NativeLocalJournalCapture
  site : NativeLocalExecutionSite
  priv receiver : NativeLocalFileReceiverRegistration?
  coordinator : @remote_site.CoordinatorDispatchJournal
  gateway : NativeLocalSiteGatewayOriginal
  priv priced_input_transfer : (
    NativeLocalSiteInputTransfer,
    Int64,
    NativeLocalFileSiteTransferEstimate,
  )?
}

///|
pub fn NativeLocalJournalCapture::prepare_file_site_installation(
  self : Self,
  fingerprint : (String) -> String?,
) -> Result[NativeLocalFileSiteInstallation?, NativeLocalAdoptionIssue] {
  guard !self.closing && self.file_site_placement is None else {
    return Err(OriginalResourceScopePending)
  }
  self
  .with_original_read(_ => {
    self.with_current_adoption_material_in_original_read((host, material, _) => {
      host
      .execution_site_configuration_original()
      .bind(configuration => {
        guard configuration is Some(configuration) &&
          configuration.execution_site_gateway_file() is Some(gateway_file) else {
          return Ok(None)
        }
        self
        .admit_execution_site_original(host, material, configuration)
        .bind(selected => {
          guard selected is Some(site) &&
            site.file_producer is Some(producer) &&
            site.receiver_registration is Some(_) else {
            return Ok(None)
          }
          let coordinator = match
            @remote_site.create_coordinator_dispatch_journal(
              producer.movement.dispatch.coordinator_authority,
            ) {
            Ok(value) => value
            Err(_) => return Err(InvalidInput)
          }
          host
          .admit_execution_site_gateway_original(
            configuration, gateway_file, site, fingerprint,
          )
          .bind(gateway => {
            if gateway.peers.length() != 2 {
              return Ok(None)
            }
            let priced_input_transfer = gateway.input_transfer.bind(route => {
              route.credentials.estimate.bind(settings => {
                adopted_file_site_transfer_schedule(settings)
                .to_option()
                .map(transfer => (route, settings.startup_ms, transfer))
              })
            })
            site
            .file_receiver_registration()
            .map(receiver => {
              Some({
                host,
                journal: self,
                site,
                receiver,
                coordinator,
                gateway,
                priced_input_transfer,
              })
            })
          })
        })
      })
    })
  })
  .bind(result => result)
}

///|
/// The producer can start only with its own existing Store and measured route.
pub fn NativeLocalFileSiteInstallation::adopts_placed_file_producer(
  self : Self,
) -> Bool {
  self.priced_input_transfer
  is Some(({ credentials: { receiver_limits: Some(_), .. }, .. }, _, _)) &&
  self.gateway.output_transfer is Some({ receiver_limits: Some(_), .. }) &&
  self.site.file_producer is Some({ runtime_store: Some(_), .. })
}

///|
/// Borrow the selected File producer's Site records in the original Host DB.
/// The receiver Site runs in its own process and cannot take this loan.
pub fn NativeLocalFileSiteInstallation::borrow_producer_site_journal(
  self : Self,
  control : @remote_site.SiteDispatchJournal,
  max_record_bytes : Int64,
) -> Result[@journal.Journal, @journal.NativeRemoteJournalIssue] {
  guard self.site.file_producer is Some(producer) else {
    return Err(@journal.StaleSiteBinding)
  }
  producer
  .check_site_control(control)
  .bind(_ => {
    @journal.borrow_pinned_site_journal(
      self.host.database,
      max_record_bytes,
      control,
    )
  })
}

///|
fn NativeLocalFileProducer::check_site_control(
  self : Self,
  control : @remote_site.SiteDispatchJournal,
) -> Result[Unit, @journal.NativeRemoteJournalIssue] {
  let binding = @remote_site.site_dispatch_binding_json(control).bind(
    @remote_site.admit_site_journal_binding_json,
  )
  guard binding is Ok(selected) &&
    selected.site_key == self.binding.site_key &&
    selected.site_generation == self.binding.site_generation &&
    selected.runtime_revision == self.binding.runtime_revision else {
    return Err(@journal.StaleSiteBinding)
  }
  Ok(())
}

///|
fn NativeLocalFileSiteInstallation::borrow_transfer_journal(
  self : Self,
  input : @host.ClientHostExecutionSiteTransferReceiverLimits,
  output : @host.ClientHostExecutionSiteTransferReceiverLimits,
) -> Result[@transfer_journal.Journal, NativeLocalAdoptionIssue] {
  // Both roles share this decoder; each poll and admission uses its own limits.
  @transfer_journal.borrow_pinned_transfer_journal(
    self.host.database,
    Int32::max(input.manifest_chunks(), output.manifest_chunks()),
    Int32::max(input.max_manifest_bytes, output.max_manifest_bytes),
    Int64::max(input.max_bytes, output.max_bytes),
    max_destination_readers=1024L,
  ).map_err(_ => OriginalResourceScopePending)
}

///|
/// Install physical ports on the same retained Host. No selected file or Site
/// is opened again after the listener has been acquired.
pub fn NativeLocalJournalCapture::install_file_site_placement(
  self : Self,
  original : NativeLocalFileSiteInstallation,
  producer_runtime : NativeLocalFileProducerRuntime,
  ports : NativeLocalFileSitePorts,
  admission~ : NativePlacedFileSiteAdmission? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard !self.closing &&
    self.file_site_placement is None &&
    physical_equal(original.journal, self) &&
    physical_equal(producer_runtime.installation, original) &&
    original.receiver is Some(receiver) &&
    original.gateway.output_transfer
    is Some({ receiver_limits: Some(output_limits), .. } as output_transfer) &&
    original.priced_input_transfer is Some((input_transfer, startup, transfer)) &&
    input_transfer.credentials.receiver_limits is Some(input_limits) else {
    return Err(OriginalResourceScopePending)
  }
  guard admission is Some(admission) else { return Ok(()) }
  let compute_rate = adopted_file_site_compute_schedule(
    input_transfer.credentials.compute_estimate,
    receiver.site,
  )
  let transfer_journal = match
    original.borrow_transfer_journal(input_limits, output_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let { host, site, coordinator, .. } = original
  let producer = site.file_producer.unwrap()
  let destination = receiver.site.destination
  let physical = ports.physical
  let refuse = placed_file_execution_issue
  let observe = async fn(
    work : NativeClientRelationFileWork,
    publisher : NativeLocalPublisherBinding,
    task : Int32,
  ) noraise {
    guard work.run is Some(run) &&
      physical_equal(work.access.base.host, host) &&
      work.access.source is ManagedRelationFiles(owner, _, _) &&
      work.capture_times is Some(_) &&
      publisher.authority.scope ==
      producer.movement.dispatch.coordinator_authority &&
      @local.installed_site_transfer_statistics(owner, run, task)
      is Some(statistics) &&
      (physical.synchronous.destination_current)(destination) &&
      self.crypto.random_bytes(16) is Ok(nonce) else {
      return None
    }
    let now = (physical.synchronous.now_unix_ms)()
    let timeout = @host.CLIENT_WAIT_OBSERVATION_INTERVAL_MS
    guard now >= 0L &&
      now <= 9223372036854775807L - timeout.to_int64() &&
      @remote_site.prepare_remote_site_admission_query(
        receiver.site.site_admission_scope(publisher.authority.scope),
        @sha.hex_bytes(nonce),
        now + timeout.to_int64(),
      )
      is Ok(query) else {
      return None
    }
    let (wire, request_cid) = @remote_site.remote_site_admission_query_wire(
      query,
    )
    let admitted = (admission.observe)(
      destination.site_key,
      destination.site_generation,
      request_cid,
      wire,
      timeout,
      body => {
        @remote_site.admit_remote_site_admission_observation_json(
          query,
          body,
          (physical.synchronous.now_unix_ms)(),
        ) ==
        Ok(true)
      },
    )
    if admitted {
      Some({ query, statistics, })
    } else {
      None
    }
  }
  let select = fn(
    work : NativeClientRelationFileWork,
    publisher : NativeLocalPublisherBinding,
    intent : @native_publication.NativeRunPublicationIntent,
    occurrence : @native_publication.NativeRunPublicationOccurrence,
    materials : @host.ClientCapturedTaskRunMaterials,
    task : Int32,
    local_estimate : @cost.DurationEstimate?,
    file : NativeLocalFileRun,
    observed : NativeLocalFileSiteObservation,
  ) -> Result[
    @local.InstalledPlacedValuesTask?,
    @local.LocalValuesExecutionIssue,
  ] {
    // The observation only belongs to this Work and its original checked slot.
    guard work.run is Some(run) &&
      work.access.source is ManagedRelationFiles(owner, _, _) else {
      return Err(@local.Fenced)
    }
    match work.require_current(observe_fresh_run=true) {
      Ok(_) => ()
      Err(issue) => return Err(refuse(FileWork(issue)))
    }
    let planned = @host.client_captured_task_run_materials_prepared(materials)
    guard @remote_output.native_remote_retained_compute_limits(
        @host.prepared_client_checked_row_ceiling(planned),
        observed.statistics.rows,
        receiver.budget,
      )
      is Some(limits) else {
      return Ok(None)
    }
    let bytes = observed.statistics.canonical_wire_bytes.to_int64()
    if !limits.accepts_input(bytes, input_limits.max_bytes) {
      return Ok(None)
    }
    let transfer_limit = Int64::min(
      input_limits.max_bytes,
      limits.decoder.max_wire_bytes.to_int64(),
    )
    let compute_limits = limits.compute
    let compute = match
      @local.prepare_installed_site_compute_request(
        run,
        task,
        compute_limits.capacity,
        compute_limits.input_entries,
        compute_limits.input_name_bytes,
      ) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(None)
      Err(issue) => return Err(refuse(Placement(issue)))
    }
    if output_transfer.route is @host.StoredOutput &&
      physical.seal_stored_output is None {
      return Ok(None)
    }
    guard @local.installed_placed_completion(owner, run, task)
      is Some(completion) &&
      prepare_placed_file_output_receiver(
        completion,
        output_transfer.route,
        output_limits.max_bytes,
        compute,
      )
      is Some(output_receiver) else {
      return Ok(None)
    }
    let admission_current = (site : @host.ClientCapturedSiteRegistration) => {
      @remote_site.remote_site_admission_query_matches(
        observed.query,
        site.site_admission_scope(publisher.authority.scope),
        (physical.synchronous.now_unix_ms)(),
      )
    }
    // Price and reserve the existing bounded decoder against the exact
    // output limits. Transfer has its own admitted byte ceiling.
    guard (physical.synchronous.destination_current)(destination) &&
      admission_current(receiver.site) &&
      @remote_output.native_remote_standard_transfer_source_capacity(
        output_receiver.limits,
      )
      is Some(decode_capacity) else {
      return Ok(None)
    }
    let capacity : @connector.ExecutionCapacity = {
      transfer_bytes: bytes,
      retained_bytes: decode_capacity.retained_bytes,
      scratch_bytes: decode_capacity.execution_bytes,
      execution_bytes: decode_capacity.execution_bytes,
    }
    let rows = observed.statistics.rows.to_int64()
    let compute_duration = adopted_file_site_duration(compute_rate, rows, bytes)
    let estimate = plan_adopted_file_site_candidate(
      rows,
      bytes,
      compute_duration,
      capacity,
      Some(startup),
      Some(transfer),
      receiver.budget,
      transfer_limit,
      compute_origin=if compute_duration is @cost.Complete(_) {
        Some(@strategy.MeasuredSiteComputeEstimate)
      } else {
        None
      },
    )
    if !prefer_adopted_file_site_candidate(local_estimate, estimate) {
      return Ok(None)
    }
    let offer : @host.ClientRemoteTaskPlacementOffer = {
      key: receiver.site.destination.site_key,
      site: receiver.site,
      capability: receiver.capability,
      issuer: receiver.issuer,
      estimate,
    }
    let placement = match
      @local.plan_installed_coordinator_file_placement(
        owner,
        materials,
        work.definition,
        task,
        compute,
        [offer][:],
        (site_key, site_generation, runtime_bundle_cid) => {
          (ports.physical.synchronous.destination_current)({
            site_key,
            site_generation,
            runtime_bundle_cid,
          })
        },
        _ => Some(receiver.budget),
        admission_current,
      ) {
      Ok(value) => value
      Err(@local.Placement(@host.NoEligibleRemoteSite)) => return Ok(None)
      Err(issue) => return Err(refuse(Placement(issue)))
    }
    guard work.start is FirstValuesStart(start) &&
      @strategy.graph_task_original_index(
        @strategy.captured_dag_graph(run),
        task,
      )
      is Some(original_task) else {
      return Err(@local.Fenced)
    }
    let publication = match
      work.placed_file_publication(task, intent, occurrence) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(None)
      Err(issue) => return Err(refuse(issue))
    }
    // This Work has the first-start claim. On an unknown response it
    // observes the same attempt; no repeat or new attempt is authorized.
    work
    .placed_compute_task(
      placement,
      publisher,
      coordinator,
      1,
      site,
      1,
      start.definition_cid + "/compute/" + original_task.to_string(),
      input_transfer.credentials.origin,
      output_transfer,
      input_limits,
      output_limits,
      transfer_journal,
      publication,
      output_receiver,
      task,
      compute,
      capacity,
      producer_runtime,
      physical,
      refuse,
      file,
    )
    .map_err(refuse)
  }
  self.file_site_placement = Some({ observe, select, })
  Ok(())
}

///|
/// Drive the chosen File Compute as one ordinary DAG task. Transfer finishes
/// before the durable Dispatch; subsequent turns observe that same attempt.
fn NativeClientRelationFileWork::placed_compute_task(
  self : Self,
  placement : @local.InstalledCapturedSitePlacement,
  publisher : NativeLocalPublisherBinding,
  coordinator : @remote_site.CoordinatorDispatchJournal,
  producer_attempt : Int32,
  site : NativeLocalExecutionSite,
  task_attempt : Int32,
  dispatch_id : String,
  input_origin : String,
  output_transfer : @host.ClientHostExecutionSiteOutputTransfer,
  input_limits : @host.ClientHostExecutionSiteTransferReceiverLimits,
  output_limits : @host.ClientHostExecutionSiteTransferReceiverLimits,
  transfer_journal : @transfer_journal.Journal,
  publication : NativePlacedFilePublication,
  receiver : NativePlacedFileOutputReceiver,
  checked_task : Int32,
  compute : @connector.ManagedFixedComputeRequest[Int32],
  capacity : @connector.ExecutionCapacity,
  producer_runtime : NativeLocalFileProducerRuntime,
  physical : NativePlacedFilePhysical,
  refuse : (NativeLocalFileTransferIssue) -> @local.LocalValuesExecutionIssue,
  file : NativeLocalFileRun,
) -> Result[@local.InstalledPlacedValuesTask?, NativeLocalFileTransferIssue] {
  guard self.start is FirstValuesStart(start) else {
    return Err(ForeignAcquisition)
  }
  let destination = placement.destination()
  guard site.file_producer is Some(adopted) &&
    adopted.destination == destination else {
    return Err(RetainedInput(@host.AuthorizationUnavailable))
  }
  guard @publication.run_definition_lifetime(self.definition)
    is Some((_, until)) &&
    @values.timestamp_epoch_milliseconds(until) is Some(transfer_deadline) else {
    return Err(ForeignAcquisition)
  }
  let producer_dispatch = match
    placement.prepare_producer_dispatch(
      coordinator,
      adopted.dispatch_registration(),
      producer_attempt,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Placement(issue))
  }
  let producer_request = @remote_site.coordinator_dispatch_admission_request(
    producer_dispatch.admission,
  )
  let delivery : Ref[NativePlacedFileDispatch?] = Ref(None)
  let output_writer : Ref[@publication_store.PayloadWriter?] = Ref(None)
  let output_reader : Ref[@transfer_client.NativeRemoteDestinationMaterialUse?] = Ref(
    None,
  )
  let output_plan : Ref[@remote_site.DurableCoordinatorOutputRecord?] = Ref(
    None,
  )
  let admitted_store_reader : Ref[@publication_store.PayloadReader?] = Ref(None)
  let decoded_output : Ref[@remote_output.NativeRemoteRetainedTaskOutput?] = Ref(
    None,
  )
  let producer_claimed = Ref(false)
  let transfer : NativePlacedFileTransferGate[NativePlacedFileDispatch] = {
    state: TransferNotStarted,
    started: false,
  }
  let input_returned = Ref(true)
  let remote_cleanup : Ref[(NativeLocalFileTransferCleanup, Bool)?] = Ref(None)
  let remote_returned = Ref(false)
  let source_site = producer_dispatch.destination
  let authority : @host.ClientRetainedTransferAuthority = {
    site_current: (key, generation, revision) => {
      let local_producer = key == source_site.site_key
      let expected = if local_producer { source_site } else { destination }
      key == expected.site_key &&
      generation == expected.site_generation.to_string() &&
      revision == expected.runtime_bundle_cid &&
      (if local_producer {
        producer_runtime.site_current(source_site)
      } else {
        (physical.synchronous.destination_current)(destination)
      })
    },
    now_unix_ms: physical.synchronous.now_unix_ms,
    authorized: (producer, request) => {
      adopted.admits_transfer(
        @host.client_retained_input_producer_dispatch(producer),
        request,
      )
    },
    max_chunks: input_limits.manifest_chunks(),
    max_manifest_bytes: input_limits.max_manifest_bytes,
    max_referenced_bytes: capacity.transfer_bytes,
    max_binding_bytes: input_limits.max_binding_bytes,
  }
  let transfer_current = authority.input_current(
    () => publisher.authority.scope,
    Some(destination),
  )
  let begin_transfer = async fn(
    execution : @local.InstalledCapturedSiteExecution,
    original : @host.ClientRetainedInputProducer,
  ) noraise {
    if (authority.now_unix_ms)() >= transfer_deadline {
      return Err(RetainedInput(@host.TransferExpired))
    }
    let intent = match
      adopted.prepare_transfer_intent(
        original,
        dispatch_id + "/input",
        transfer_deadline,
        authority.max_referenced_bytes,
      ) {
      Ok(value) => value
      Err(issue) => return Err(RetainedInput(issue))
    }
    let plan = match
      producer_runtime.plan_transfer(
        original, intent, transfer_current, authority,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // The live authorization port can change the selected slot.
    if !execution.current() {
      return Err(Placement(@local.TaskNotCurrent))
    }
    let request = @remote_site.remote_retained_input_plan_transfer(plan)
    let context : NativePlacedFileForwardTransfer = {
      journal: transfer_journal,
      origin: input_origin,
      exchange: physical.exchange_input,
      request,
      returned: input_returned,
      file,
      stopping: false,
      current: () => {
        execution.current() &&
        !self.stopping &&
        @host.validate_client_retained_input_transfer_current(
          original, request, transfer_current,
        )
        is Ok(_)
      },
    }
    let receive = fn(receipt : @transfer.RemoteTransferDestinationReceipt) {
      let wire = match @transfer.destination_receipt_json(receipt) {
        Ok(value) => value
        Err(_) => return Err(RetainedInput(@host.ForeignTransfer))
      }
      let original_receipt : @host.ClientRetainedTransferReceipt = {
        read_record: () => {
          transfer_journal
          .require(request)
          .to_option()
          .bind(record => {
            @transfer.remote_transfer_record_durable_json(record).to_option()
          })
          .unwrap_or("")
        },
        wire,
        cid: @transfer.destination_receipt_cid(receipt),
        destination_use_id: @transfer_client.direct_destination_use_id(),
      }
      let prepared = match
        self.prepare_original_file_compute_dispatch(
          execution,
          coordinator,
          task_attempt,
          dispatch_id,
          original,
          @transfer.request_cid(request),
          original_receipt,
          destination,
          authority,
          publisher,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self.access.base.operation
      .with_original_file_delivery_read(() => {
        publisher.save_original_placed_file_delivery(
          start,
          coordinator,
          prepared.dispatch.delivery(),
        )
      })
      .map(_ => prepared)
    }
    transfer.started = true
    context.advance(
      producer_runtime,
      producer_request,
      bytes => execution.charge_transfer(bytes),
      receive,
    )
  }
  let returned = () => {
    if !input_returned.val ||
      !transfer.close(() => delivery.val is None || remote_returned.val) {
      return false
    }
    if output_writer.val is None &&
      output_reader.val is None &&
      admitted_store_reader.val is None &&
      decoded_output.val is None &&
      output_plan.val is None {
      return true
    }
    self.access.base.operation
    .with_original_file_delivery_read(() => {
      if output_writer.val is Some(writer) {
        match writer.cancel() {
          Ok(_) => output_writer.val = None
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
      }
      if decoded_output.val is Some(decoded) {
        if !@remote_output.finish_native_remote_retained_task_output(decoded) {
          return Ok(Err(TransferUnavailable))
        }
        decoded_output.val = None
      }
      Ok(
        return_placed_store_output_reader(admitted_store_reader)
        .bind(_ => return_placed_direct_payload_reader(output_reader))
        .bind(_ => {
          retire_placed_output_plan(
            output_plan,
            transfer_journal,
            self.access.base.host.session.root,
            publisher.store,
          )
        }),
      )
    })
    .bind(result => result)
    is Ok(_)
  }
  let disposed = Ref(false)
  let released = () => disposed.val && returned()
  let hooks : @connector.ExecutionLifecycleOperations[@strategy.RunIssue] = {
    // The File owner drives cancellation and release against the original
    // dispatch. These hooks only observe the return of those physical loans.
    cancel: () => (),
    dispose: () => disposed.val = true,
    settled: () => (),
    retention_released: released,
    scratch_released: released,
    released: () => (),
    ready: () => {
      if decoded_output.val is Some(_) {
        Ok(())
      } else {
        Err(@strategy.MissingOutput)
      }
    },
  }
  placement
  .coordinator_values_task(
    compute,
    capacity,
    hooks,
    () => {
      guard decoded_output.val is Some(decoded) else {
        return Err(@strategy.MissingOutput)
      }
      Ok(
        @remote_output.native_remote_retained_task_output_wire_bytes(decoded).to_int64(),
      )
    },
    async fn(execution) noraise {
      let original = match delivery.val {
        Some(original) => original
        None => {
          if !(physical.synchronous.destination_current)(destination) {
            return Err(@local.Fenced)
          }
          let first_transfer = if transfer.state is TransferNotStarted {
            let acquisition = match
              self.original_file_acquisition_for_transfer(execution) {
              Ok(value) => value
              Err(issue) => return Err(refuse(issue))
            }
            let claim = !producer_claimed.val
            producer_claimed.val = true
            match
              self.prepare_original_file_producer(
                placement,
                publisher,
                coordinator,
                acquisition,
                producer_dispatch,
                claim,
                producer_runtime,
                receive => {
                  // The parent holds this producer until all dependent
                  // Transfers return, including other checked branches.
                  self.retain_placed_file_producer(() => {
                    producer_runtime.runtime.retire_dispatch(producer_request)
                    is Ok(true)
                  })
                  producer_runtime.publish(
                    producer_request,
                    producer_dispatch.input,
                    () => {
                      self.prepare_file_producer_output(
                        acquisition,
                        producer_request,
                        adopted.budget,
                        authority,
                        () => {
                          execution.current() &&
                          producer_runtime.site_current(
                            producer_dispatch.destination,
                          )
                        },
                      )
                    },
                    receive,
                  )
                },
                adopted,
                execution,
              ) {
              Ok(Some(producer)) => {
                if !execution.current() ||
                  !(physical.synchronous.destination_current)(destination) {
                  return Err(@local.Fenced)
                }
                Some(producer)
              }
              Ok(None) => return Ok(@local.AwaitingPlacedEvidence)
              Err(issue) => return Err(refuse(issue))
            }
          } else {
            None
          }
          let saved = match
            transfer.advance(async fn() noraise {
              guard first_transfer is Some(producer) else {
                return Err(TransferUnavailable)
              }
              begin_transfer(execution, producer)
            }) {
            Ok(Some(value)) => value
            Ok(None) => return Ok(@local.AwaitingPlacedEvidence)
            Err(issue) => return Err(refuse(issue))
          }
          remote_cleanup.val = Some(
            (
              self.prepare_placed_dispatch_cleanup(
                saved, publisher, start, physical, false,
              ),
              false,
            ),
          )
          if !file.retain_placed_transfer_cleanup(async fn() noraise {
              guard remote_cleanup.val is Some((return_remote, _)) else {
                return false
              }
              remote_cleanup.val = Some((return_remote, true))
              remote_returned.val = self.access.base.operation.return_placed_dispatch_in_original_business(
                return_remote,
              )
              remote_returned.val
            }) {
            return Err(refuse(TransferUnavailable))
          }
          delivery.val = Some(saved)
          saved
        }
      }
      let consumer_current : NativePlacedFileConsumerCurrent = async fn(
        cid,
        site,
        generation,
        challenge,
      ) noraise {
        observe_original_placed_file_consumer(
          () => {
            self.read_original_file_consumer_plan(
              publisher, original, cid, site, generation,
            )
          },
          challenge,
          transfer_journal,
          physical.exchange_input,
          input_origin,
          () => execution.current() && !self.stopping,
        )
      }
      let output = match
        self.advance_original_file_compute(
          publisher,
          original,
          physical.synchronous.destination_current,
          (wire, receive) => (physical.send)(wire, receive, consumer_current),
          (request, receive) => {
            (physical.observe)(request, receive, consumer_current)
          },
        ) {
        Ok(AwaitingFileEvidence) => return Ok(@local.AwaitingPlacedEvidence)
        Ok(PlacedFileOutput(value)) => value
        Err(issue) => return Err(refuse(issue))
      }
      let request = @remote_site.coordinator_dispatch_admission_request(
        output.dispatched.delivery().admission,
      )
      guard output.dispatched.completion_inputs() is Some(inputs) else {
        return Err(@local.Fenced)
      }
      let prepare_plan = fn() -> Result[
        NativePlacedFileOutputPlanPoll,
        NativeLocalFileTransferIssue,
      ] {
        let (logical, schema) = @remote_site.remote_managed_output_subject_result_contracts(
          output.output.subject,
        )
        let (max_wire_bytes, max_nodes, max_depth) = file_publication_contract_limits
        let (_, _, _, _, input_relations, policy) = match
          self.publication_invocation(max_wire_bytes, max_nodes, max_depth) {
          Ok(value) => value
          Err(issue) => return Err(FileWork(issue))
        }
        let ordering = match
          @publication.issue_result_occurrence_evidence(
            publication.result,
            logical,
            schema,
            @publication.publication_contract_identity(
              @host.client_compiled_run_plan(self.compiled),
            ),
            input_relations,
            @publication.publication_contract_identity(self.definition),
            policy,
            @publication.result_export_issuer_id(),
            @host.client_request_authority_scope_cid(self.start.request()),
            max_wire_bytes,
            max_nodes,
            max_depth,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Output(@host.Evidence(issue)))
        }
        let attempt = publication.attempt
        let definition = @publication.publication_contract_identity(
          publication.result,
        )
        let return_limit = receiver.limits.max_wire_bytes.to_int64()
        let intent = match
          @remote_site.prepare_remote_output_intent(request, {
            store_authority_cid: publisher.target_cid,
            publication_attempt_cid: @publication.publication_contract_identity(
              attempt,
            ),
            result_definition_cid: definition,
            ordering_evidence_cid: @publication.result_ordering_evidence_cid(
              ordering,
            ),
            coordinator_authority: publisher.authority.scope,
            transfer_attempt: dispatch_id + "/output",
            transfer_route: output_transfer.transfer_route(),
            destination_site_key: output_transfer.destination_site_key,
            destination_site_generation: output_transfer.destination_site_generation,
            transfer_max_bytes: return_limit,
            transfer_expires_unix_ms: transfer_deadline,
            source_grant_cid: output_transfer.source_grant_cid,
            destination_grant_cid: output_transfer.destination_grant_cid,
            route_capability_cid: output_transfer.route_capability_cid,
            transfer_origin: output_transfer.origin,
          }) {
          Ok(value) => value
          Err(_) => return Err(DispatchUnconfirmed)
        }
        let (poll, envelope) = match
          @remote_site.prepare_remote_output_plan_poll(request, intent) {
          Ok(value) => value
          Err(_) => return Err(DispatchUnconfirmed)
        }
        Ok({
          dispatch: request,
          intent,
          subject: output.output.subject,
          envelope,
          max_chunks: output_limits.manifest_chunks(),
          max_manifest_bytes: output_limits.max_manifest_bytes,
          max_referenced_bytes: return_limit,
          admit: wire => {
            guard self.run is Some(run) &&
              output.dispatched.current(run) &&
              (physical.synchronous.destination_current)(destination) else {
              return Err(Placement(@local.TaskNotCurrent))
            }
            self.access.base.operation
            .with_original_file_delivery_read(() => {
              publisher.with_placed_compute_write(start, request, write => {
                @journal.claim_coordinator_output_plan_in_original_write(
                  write,
                  coordinator,
                  poll,
                  wire,
                  definition,
                  output_limits.manifest_chunks(),
                  output_limits.max_manifest_bytes,
                  return_limit,
                ).map_err(placed_delivery_journal_issue)
              })
            })
            .bind(pair => {
              let (original, offer) = pair
              output_plan.val = Some(original)
              let transfer = @remote_site.durable_coordinator_output_transfer_request(
                original,
              )
              let direct_return = match
                prepare_placed_file_direct_return(transfer) {
                Ok(value) => value
                Err(issue) => return Err(issue)
              }
              let root = self.access.base.host.session.root
              let site_current = () => {
                (physical.synchronous.destination_current)(destination)
              }
              let payload = @remote_site.durable_coordinator_output_payload_request(
                original,
              )
              let direct_ingress = match
                (direct_return, output_transfer.route) {
                (Some(expectation), @host.DirectOutput(capacity)) =>
                  Some(
                    bind_placed_file_direct_ingress(
                      expectation,
                      Int64::min(capacity.max_bytes, output_limits.max_bytes),
                      Int64::min(
                        capacity.max_objects,
                        output_limits.max_objects,
                      ),
                      (request, operation) => {
                        self.with_current_placed_output(
                          output.dispatched,
                          site_current,
                          () => {
                            @transfer_client.advance_direct_destination(
                              transfer_journal,
                              root,
                              request,
                              Some((authority.now_unix_ms)()),
                              operation,
                            )
                            .map_err(issue => DirectOutputIngress(issue))
                            .bind(reply => {
                              finish_placed_direct_destination(
                                operation,
                                reply,
                                publisher.store,
                                payload,
                                () => {
                                  if output_reader.val is Some(reader) &&
                                    !@transfer_client.destination_material_use_matches_transfer(
                                      reader, transfer_journal, request,
                                    ) {
                                    return Err(ForeignAcquisition)
                                  }
                                  persist_placed_transfer_payload(
                                    publisher.store,
                                    publisher.definition,
                                    attempt,
                                    payload,
                                    () => {
                                      borrow_placed_direct_payload_reader(
                                        output_reader, transfer_journal, root, request,
                                      )
                                    },
                                    receiver.limits.max_read_bytes,
                                    output_writer,
                                  ).bind(seal => {
                                    return_placed_direct_payload_reader(
                                      output_reader,
                                    ).map(_ => seal)
                                  })
                                },
                              )
                            })
                          },
                        )
                      },
                    ),
                  )
                (None, @host.StoredOutput) => None
                _ => return Err(TransferUnavailable)
              }
              let retain_store_payload = if direct_ingress is Some(_) {
                None
              } else {
                Some(fn(material, frame_bytes) {
                  guard @transfer_client.destination_material_use_matches_transfer(
                    material, transfer_journal, transfer,
                  ) else {
                    return Err(ForeignAcquisition)
                  }
                  self.with_current_placed_output(
                    output.dispatched,
                    site_current,
                    () => {
                      persist_placed_transfer_payload(
                        publisher.store,
                        publisher.definition,
                        attempt,
                        payload,
                        () => Ok(material),
                        Int32::min(frame_bytes, receiver.limits.max_read_bytes),
                        output_writer,
                      )
                    },
                  )
                })
              }
              Ok({ original, offer, direct_ingress, retain_store_payload, })
            })
          },
        })
      }
      let receive_report : NativePlacedFileOutputReportReceiver = (
        expected,
        wire,
      ) => {
        guard self.run is Some(run) &&
          output.dispatched.current(run) &&
          (physical.synchronous.destination_current)(destination) else {
          return Err(Placement(@local.TaskNotCurrent))
        }
        let verified_seal = Ref(None)
        self.access.base.operation
        .with_original_file_delivery_read(() => {
          publisher.with_placed_compute_write(start, request, write => {
            @journal.stage_coordinator_output_report_in_original_write(
              write,
              coordinator,
              request,
              expected,
              wire,
              output_limits.manifest_chunks(),
              output_limits.max_manifest_bytes,
              receiver.limits.max_wire_bytes.to_int64(),
              (payload, digest, transfer, transfer_reply) => {
                transfer_journal
                .confirm_destination_reply_in_original_read(
                  write.read_access(),
                  transfer,
                  transfer_reply,
                )
                .map_err(issue => {
                  match issue {
                    @transfer_journal.Physical(original) =>
                      NativeClientRunJournalIssue::Physical(original)
                    _ => NativeClientRunJournalIssue::CustodyLost
                  }
                })
                .bind(_ => {
                  publisher.store
                  .confirm_remote_output_payload_in_original_write(
                    write, payload, digest,
                  )
                  .map(value => verified_seal.val = Some(value))
                  .map_err(issue => PublicationObservation(issue))
                })
              },
              placed_delivery_journal_issue,
            )
          })
        })
        .map(wire => {
          attempt: output.dispatched,
          output: expected,
          verified_seal: verified_seal.val,
          wire,
        })
      }
      let poll = match prepare_plan() {
        Ok(value) => value
        Err(issue) => return Err(refuse(issue))
      }
      let delivered = match (physical.plan_output)(poll) {
        Ok(value) => value
        Err(issue) => return Err(refuse(issue))
      }
      let envelope = match delivered.offer {
        Some(wire) => wire
        None =>
          match
            @remote_site.durable_coordinator_output_request_json(
              delivered.original,
            ) {
            Ok(wire) => wire
            Err(_) => return Err(refuse(DispatchUnconfirmed))
          }
      }
      let direct = delivered.direct_ingress is Some(_)
      let seal_store = physical.seal_stored_output
      if !direct && seal_store is None {
        return Err(refuse(TransferUnavailable))
      }
      let acknowledgement = match
        (physical.report_output)({
          dispatch: request,
          intent: poll.intent,
          payload_request: @remote_site.durable_coordinator_output_payload_request(
            delivered.original,
          ),
          transfer_request: @remote_site.durable_coordinator_output_transfer_request(
            delivered.original,
          ),
          envelope,
          observe_only: delivered.offer is None,
          direct,
          delivery: delivered,
          admit: wire => {
            if !direct && seal_store is Some(seal) {
              // A report for another output cannot initiate a Store write.
              match
                @remote_site.prepare_durable_coordinator_output_report(
                  delivered.original,
                  wire,
                ) {
                Ok((Some(_), _, _, _, _)) =>
                  match seal(delivered) {
                    Ok(_) => ()
                    Err(issue) => return Err(issue)
                  }
                Ok((None, _, _, _, _)) => ()
                Err(_) => return Err(DispatchUnconfirmed)
              }
            }
            receive_report(delivered.original, wire)
          },
        }) {
        Ok(value) => value
        Err(issue) => return Err(refuse(issue))
      }
      guard physical_equal(acknowledgement.attempt, output.dispatched) &&
        acknowledgement.output.same_plan(delivered.original) else {
        return Err(
          refuse(
            Completion(
              @remote_completion.Remote(
                @remote_completion.UncommittedCoordinatorEvidence,
              ),
            ),
          ),
        )
      }
      // The acknowledged output is sealed in the original Store. Any
      // subsequent failure owes Release for this same dispatch.
      guard remote_cleanup.val is Some((_, false)) else {
        return Err(refuse(DispatchUnconfirmed))
      }
      remote_cleanup.val = Some(
        (
          self.prepare_placed_dispatch_cleanup(
            original, publisher, start, physical, true,
          ),
          false,
        ),
      )
      let decoded = match
        self.with_current_placed_output(
          output.dispatched,
          () => (physical.synchronous.destination_current)(destination),
          () => {
            let expected = @remote_site.durable_coordinator_output_payload_request(
              delivered.original,
            )
            let seal = match acknowledgement.verified_seal {
              Some(value) => value
              None =>
                match publisher.store.reconcile_payload(expected) {
                  Ok(Some(value)) => value
                  Ok(None) => return Err(DispatchUnconfirmed)
                  Err(issue) => return Err(placed_transfer_store_issue(issue))
                }
            }
            let transfer_request = @remote_site.durable_coordinator_output_transfer_request(
              delivered.original,
            )
            @remote_output.read_native_remote_standard_published_task_output(
              transfer_request,
              receiver.preparation,
              receiver.target,
              receiver.limits,
              () => !self.stopping,
              (window, emit) => {
                stream_placed_store_output(
                  publisher.store,
                  seal,
                  transfer_request,
                  window,
                  admitted_store_reader,
                  emit,
                )
              },
              () => {
                return_placed_store_output_reader(admitted_store_reader)
                is Ok(_)
              },
            ).map_err(issue => OutputDecode(issue))
          },
        ) {
        Ok(value) => value
        Err(issue) => return Err(refuse(issue))
      }
      decoded_output.val = Some(decoded)
      // Release mutates this Coordinator record and revokes the Site's
      // material. Admit the sealed Store copy while its output proof is still
      // current. The DAG driver receives the result only after Release.
      let completed = match
        output.complete_stored_output(
          request,
          @remote_site.durable_coordinator_output_payload_request(
            delivered.original,
          ),
          checked_task,
          compute,
          receiver,
          inputs,
          @remote_output.native_remote_retained_task_output(decoded),
        ) {
        Ok(value) => value
        Err(issue) => return Err(refuse(issue))
      }
      if !file.finish_placed_transfer_cleanup() {
        return Err(refuse(DispatchUnconfirmed))
      }
      match self.require_current(observe_fresh_run=true) {
        Ok(_) => Ok(@local.PlacedValuesCompleted(completed))
        Err(issue) => Err(refuse(FileWork(issue)))
      }
    },
    returned,
    issue => refuse(Placement(issue)),
  )
  .map_err(issue => Placement(issue))
}
