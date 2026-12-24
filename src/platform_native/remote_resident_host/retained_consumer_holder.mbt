///|
/// One exact consumer inside the original producer holder. The existing Site
/// journal owns its dispatch/start record, Transfer owns the independent
/// receiver and borrow, and Runtime owns its execution/output cleanup.
/// No Source acquisition, physical borrow or reservation occurs at preparation.
pub struct ResidentRetainedConsumer {
  custody : ResidentRetainedConsumerCustody
  request : @remote.DispatchRequest
  binding : @remote.RemoteInputBinding
  current : @output.NativeRemoteRetainedInputCurrent
  binding_limits : @output.NativeRemoteStandardTransferBindingLimits
  codec : @output.NativeRemoteStandardRowCodec
  effect_limits : @host.ClientEffectComputationLimits?
  effect_configuration : ResidentSourceComputeConfiguration?
  initial_catalog_use : Ref[@journal.NativeInitialCatalogUseCustody?]
  mut material : @transfer_client.NativeRemoteDestinationMaterialUse?
  mut executed : ResidentExecuted?
  mut pending_runtime : @runtime.NativeRemoteRuntime?
  mut effect_computation : ResidentSourceCompute?
  mut failure : ResidentRetainedExecutionIssue?
  mut closing : Bool
  mut closed : Bool
}

///|
pub enum ResidentRetainedConsumerCustody {
  Local(ResidentRetainedTransfer, @journal.Journal)
  Placed(ResidentPlacedRetainedInput)
}

///|
fn retained_consumer_failure(
  issue : ResidentRetainedExecutionIssue,
) -> ResidentRetainedExecutionFailure {
  { issue, pending_runtime: None, }
}

///|
fn retained_consumer_input(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  current : @output.NativeRemoteRetainedInputCurrent,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[
  @output.NativeRemoteRetainedTaskInput,
  @output.NativeRemoteRetainedTaskInputIssue,
] {
  guard materials.compilation is @host.Tasks(compilation) &&
    resident_retained_task_index(materials, request) is Some((task, _)) else {
    return Err(@output.InvalidBinding)
  }
  let edge = match
    @host.prepare_client_retained_input_edge(
      materials.prepared,
      compilation,
      materials.admission,
      materials.run_definition,
      task,
      0,
    ) {
    Ok(value) => value
    Err(_) => return Err(@output.InvalidBinding)
  }
  // Reject a different producer before opening its completed journal record.
  if @remote.dispatch_request_task_scope(handoff.dispatch) !=
    (edge.run_definition_cid, @host.client_task_fragment_node_id(edge.producer)) {
    return Err(@output.InvalidBinding)
  }
  retained_consumer_input_from_edge(
    handoff, producer_journal, edge, request, binding, current, limits,
  )
}

///|
fn retained_effect_consumer_input(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  materials : @host.ClientEffectRunMaterials,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  current : @output.NativeRemoteRetainedInputCurrent,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[
  @output.NativeRemoteRetainedTaskInput,
  @output.NativeRemoteRetainedTaskInputIssue,
] {
  let edge = match
    @host.prepare_client_effect_retained_input_edge(
      materials.allowed,
      materials.run_definition,
    ) {
    Ok(value) => value
    Err(_) => return Err(@output.InvalidBinding)
  }
  retained_consumer_input_from_edge(
    handoff, producer_journal, edge, request, binding, current, limits,
  )
}

///|
fn retained_consumer_input_from_edge(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  edge : @host.ClientRetainedInputEdge,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  current : @output.NativeRemoteRetainedInputCurrent,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[
  @output.NativeRemoteRetainedTaskInput,
  @output.NativeRemoteRetainedTaskInputIssue,
] {
  if handoff.delivery is Some(_) {
    return Err(@output.ForeignTransfer)
  }
  if handoff.reclaimed ||
    handoff.cleanup_started ||
    handoff.result is None ||
    handoff.require_current() is Err(_) {
    return Err(@output.ProducerUnavailable)
  }
  if @remote.dispatch_request_execution_scope(request) !=
    @remote.dispatch_request_execution_scope(handoff.dispatch) {
    return Err(@output.InvalidBinding)
  }
  let route = match
    @host.admit_client_retained_task_route(
      binding,
      edge,
      request,
      limits.max_binding_bytes,
      limits.max_chunks,
      limits.max_manifest_bytes,
      limits.max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(Encoding) => return Err(@output.Encoding)
    Err(ForeignTransfer) => return Err(@output.ForeignTransfer)
    Err(_) => return Err(@output.InvalidBinding)
  }
  guard @transfer.request_cid(@host.client_retained_task_route_transfer(route)) ==
    @transfer.request_cid(handoff.request) &&
    handoff.receipt_cid ==
    Some(
      @transfer.destination_receipt_cid(
        @host.client_retained_task_route_receipt(route),
      ),
    ) else {
    return Err(@output.ForeignTransfer)
  }
  let observation = match producer_journal.observation(handoff.dispatch) {
    Ok(value) => value
    Err(_) => return Err(@output.ProducerUnavailable)
  }
  guard @journal.recovered_site_dispatch_evidence(observation) is Some(evidence) &&
    @journal.recovered_site_dispatch_subject(observation) is Some(subject) else {
    return Err(@output.ProducerUnavailable)
  }
  let record = @journal.recovered_site_dispatch_record(observation)
  let producer = match
    @host.prepare_client_retained_input_producer(
      edge, record, evidence, subject,
    ) {
    Ok(value) => value
    Err(_) => return Err(@output.ProducerUnavailable)
  }
  let input = match
    @output.restore_native_retained_input_from_destination(
      route,
      producer,
      handoff.journal,
      current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The existing Direct receiver Owner supplies this material-use role; the
  // saved binding must not choose another provider or invent its own use.
  if @output.native_remote_retained_task_input_destination_use_id(input) !=
    "direct-destination" {
    return Err(@output.ForeignTransfer)
  }
  if handoff.require_current() is Err(_) {
    return Err(@output.ProducerUnavailable)
  }
  Ok(input)
}

///|
fn retained_consumer_checked_edge(
  admission : ResidentRunAdmission,
  effect_limits : @host.ClientEffectComputationLimits?,
  configuration : ResidentSourceComputeConfiguration?,
  request : @remote.DispatchRequest,
  body : String,
  at : String,
  producer_context : (@journal.Journal, @remote.DispatchRequest)?,
) -> Result[@host.ClientRetainedInputEdge, ResidentRetainedExecutionIssue] {
  match effect_limits {
    Some(effect_limits) => {
      guard producer_context is Some((journal, producer)) else {
        return Err(Host(EnvelopeMissing))
      }
      let materials = match
        retained_effect_consumer_materials(
          journal, producer, request, body, admission, effect_limits,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if !@host.client_effect_run_start_current(
          materials.allowed,
          materials.run_definition,
          at,
        ) {
        return Err(Host(Refused(@resident.NotCurrent)))
      }
      guard configuration is Some(configuration) &&
        admission.source is Some((source_ref, source_contract_cid)) &&
        configuration.source.source_ref == source_ref &&
        configuration.source.source_contract_cid == source_contract_cid else {
        return Err(Host(Refused(@resident.ForeignSource)))
      }
      match
        prepare_resident_effect_source_requirement(
          materials.prepared,
          0,
          0,
          configuration.installed_contracts,
          configuration.values_body,
          Some(configuration.source.fragment_contract_body),
          source_ref,
          source_contract_cid,
          max_rows=configuration.query_receive.max_rows,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Compute(Source(issue)))
      }
      let fragment = match
        @host.issue_client_effect_task_fragment(materials, 1) {
        Ok(value) => value
        Err(issue) => return Err(EffectDispatch(issue))
      }
      if @remote.dispatch_request_task_scope(request) !=
        (
          @publication.publication_contract_identity(materials.run_definition),
          @host.client_task_fragment_node_id(fragment),
        ) {
        return Err(Input(@output.InvalidBinding))
      }
      @host.prepare_client_effect_retained_input_edge(
        materials.allowed,
        materials.run_definition,
      ).map_err(_ => Input(@output.InvalidBinding))
    }
    None => {
      let materials = match rebuild_materials(admission, request, body) {
        Ok(value) => value
        Err(issue) => return Err(Host(Refused(issue)))
      }
      match @resident.check_resident_materials_current(materials, at) {
        Ok(_) => ()
        Err(issue) => return Err(Host(Refused(issue)))
      }
      guard materials.compilation is @host.Tasks(compilation) &&
        resident_retained_task_index(materials, request) is Some((task, _)) else {
        return Err(Input(@output.InvalidBinding))
      }
      @host.prepare_client_retained_input_edge(
        materials.prepared,
        compilation,
        materials.admission,
        materials.run_definition,
        task,
        0,
      ).map_err(_ => Input(@output.InvalidBinding))
    }
  }
}

///|
/// Route only from the original admitted Effect Run and checked retained edge.
/// This does not authorize a start or acquire input; the selected live holder
/// must still admit actual producer evidence, receiver custody and authority.
pub fn resident_effect_retained_consumer_producer_identity(
  journal : @journal.Journal,
  admission : ResidentRunAdmission,
  effect_limits : @host.ClientEffectComputationLimits,
  configuration : ResidentSourceComputeConfiguration,
  dispatch : @remote.RemotePollDispatch,
  at : String,
) -> Result[String, ResidentRetainedExecutionIssue] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(Host(EnvelopeMissing))
  }
  let producer = match
    @host.client_retained_task_producer_lookup(
      @remote.remote_poll_dispatch_input_binding(dispatch),
      request,
      1048576,
    ) {
    Ok(value) => value
    Err(_) => return Err(Input(@output.InvalidBinding))
  }
  let edge = match
    retained_consumer_checked_edge(
      admission,
      Some(effect_limits),
      Some(configuration),
      request,
      body,
      at,
      Some((journal, producer)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let route = match
    @host.admit_client_retained_task_route(
      @remote.remote_poll_dispatch_input_binding(dispatch),
      edge,
      request,
      1048576,
      65536,
      1048576,
      9223372036854775807L,
    ) {
    Ok(value) => value
    Err(_) => return Err(Input(@output.InvalidBinding))
  }
  Ok(
    @remote.dispatch_request_identity(
      @host.client_retained_task_route_producer_dispatch(route),
    ),
  )
}

///|
pub fn prepare_resident_retained_consumer(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  at : String,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentRetainedConsumer, ResidentRetainedExecutionFailure] {
  prepare_resident_retained_consumer_owned(
    handoff,
    producer_journal,
    admission,
    dispatch,
    at,
    limits,
    None,
    None,
  )
}

///|
/// Preserve the original Effect family and current lifetime. Preparation does
/// not borrow receiver bytes, acquire a start claim, approve or execute writes.
/// The Source contract is checked against trusted Site configuration before
/// the original producer and receiver Owners admit the exact consumer edge.
pub fn prepare_resident_effect_retained_consumer(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  admission : ResidentRunAdmission,
  effect_limits : @host.ClientEffectComputationLimits,
  configuration : ResidentSourceComputeConfiguration,
  dispatch : @remote.RemotePollDispatch,
  at : String,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentRetainedConsumer, ResidentRetainedExecutionFailure] {
  prepare_resident_retained_consumer_owned(
    handoff,
    producer_journal,
    admission,
    dispatch,
    at,
    limits,
    Some(effect_limits),
    Some(configuration),
  )
}

///|
fn prepare_resident_retained_consumer_owned(
  handoff : ResidentRetainedTransfer,
  producer_journal : @journal.Journal,
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  at : String,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
  effect_limits : @host.ClientEffectComputationLimits?,
  effect_configuration : ResidentSourceComputeConfiguration?,
) -> Result[ResidentRetainedConsumer, ResidentRetainedExecutionFailure] {
  let request = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(retained_consumer_failure(Host(EnvelopeMissing)))
  }
  let edge = match
    retained_consumer_checked_edge(
      admission,
      effect_limits,
      effect_configuration,
      request,
      body,
      at,
      Some((producer_journal, handoff.dispatch)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(retained_consumer_failure(issue))
  }
  if handoff.consumer is Some(consumer) && consumer.executed is Some(_) {
    // A completed exact replay owns its output independently of retired input.
    if @remote.dispatch_request_identity(consumer.request) ==
      @remote.dispatch_request_identity(request) &&
      @remote.remote_input_binding_body(consumer.binding) ==
      @remote.remote_input_binding_body(binding) {
      return Ok(consumer)
    }
    return Err(retained_consumer_failure(Input(@output.InvalidBinding)))
  }
  let current = @output.install_native_remote_retained_input_owner_current(
    handoff.current,
  )
  match
    retained_consumer_input_from_edge(
      handoff, producer_journal, edge, request, binding, current, limits,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(retained_consumer_failure(Input(issue)))
  }
  if handoff.consumer is Some(consumer) {
    if @remote.dispatch_request_identity(consumer.request) ==
      @remote.dispatch_request_identity(request) &&
      @remote.remote_input_binding_body(consumer.binding) ==
      @remote.remote_input_binding_body(binding) {
      return Ok(consumer)
    }
    return Err(retained_consumer_failure(Input(@output.InvalidBinding)))
  }
  let consumer = match
    new_resident_retained_consumer(
      Local(handoff, producer_journal),
      request,
      binding,
      current,
      limits,
      handoff.request,
      effect_limits,
      effect_configuration,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  handoff.consumer = Some(consumer)
  Ok(consumer)
}

///|
/// Placed input uses the same lifetime and existing execution claim as a
/// locally handed-off input. The only difference is the borrowed custody port.
pub fn prepare_resident_placed_retained_consumer(
  placed : ResidentPlacedRetainedInput,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentRetainedConsumer, ResidentRetainedExecutionFailure] {
  new_resident_retained_consumer(
    Placed(placed),
    @host.client_retained_task_route_consumer_dispatch(placed.route),
    @output.native_remote_retained_task_input_binding(placed.input),
    placed.current,
    limits,
    @host.client_retained_task_route_transfer(placed.route),
    None,
    None,
  )
}

///|
fn new_resident_retained_consumer(
  custody : ResidentRetainedConsumerCustody,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
  current : @output.NativeRemoteRetainedInputCurrent,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
  transfer : @transfer.RemoteTransferRequest,
  effect_limits : @host.ClientEffectComputationLimits?,
  effect_configuration : ResidentSourceComputeConfiguration?,
) -> Result[ResidentRetainedConsumer, ResidentRetainedExecutionFailure] {
  let codec = match
    @output.register_native_remote_standard_row_codec(
      @transfer.request_schema_contract_cid(transfer),
      @transfer.request_view_contract_cid(transfer),
      @transfer.request_codec_contract_cid(transfer),
    ) {
    Ok(value) => value
    Err(_) =>
      return Err(retained_consumer_failure(Input(@output.InvalidBinding)))
  }
  Ok({
    custody,
    request,
    binding,
    current,
    binding_limits: limits,
    codec,
    effect_limits,
    effect_configuration,
    initial_catalog_use: Ref(None),
    material: None,
    executed: None,
    pending_runtime: None,
    effect_computation: None,
    failure: None,
    closing: false,
    closed: false,
  })
}

///|
pub fn resident_retained_consumer_request(
  consumer : ResidentRetainedConsumer,
) -> @remote.DispatchRequest {
  consumer.request
}

///|
/// The consumer is admitted by its live producer holder, not the slot queue.
/// The same authentication/delegation, exact envelope, durable acceptance and
/// transport ACK boundary is used by ordinary resident dispatch admission.
pub fn ResidentRetainedConsumer::accept(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
  client : @http.Client,
  observation_url : String,
  delegation : @resident.ResidentSiteDelegation,
  site_generation : Int32,
  admission : ResidentRunAdmission,
  dispatch : @remote.RemotePollDispatch,
  at : String,
  initial_catalog_use~ : (
    ResidentEffectProducerExecuted,
    @journal.NativeInitialCatalogUseEnvelope,
  )? = None,
) -> Result[ResidentAcceptance, ResidentHostIssue] {
  guard self.custody is Local(handoff, producer_journal) else {
    return Ok(Refused(@resident.ForeignSource))
  }
  if self.closing ||
    @remote.dispatch_request_identity(
      @remote.remote_poll_dispatch_request(dispatch),
    ) !=
    @remote.dispatch_request_identity(self.request) ||
    @remote.remote_input_binding_body(
      @remote.remote_poll_dispatch_input_binding(dispatch),
    ) !=
    @remote.remote_input_binding_body(self.binding) {
    return Ok(Refused(@resident.ForeignSource))
  }
  match
    @resident.check_resident_dispatch_delegation(
      delegation,
      self.request,
      site_generation,
    ) {
    Ok(_) => ()
    Err(issue) => return Ok(Refused(issue))
  }
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Ok(Refused(@resident.MaterialsMissing))
  }
  let edge = match
    retained_consumer_checked_edge(
      admission,
      self.effect_limits,
      self.effect_configuration,
      self.request,
      body,
      at,
      Some((producer_journal, handoff.dispatch)),
    ) {
    Ok(value) => value
    Err(Host(Refused(issue))) => return Ok(Refused(issue))
    Err(_) => return Ok(Refused(@resident.ForeignSource))
  }
  if self.executed is Some(executed) {
    // The original durable completion and its live output Owner admit replay;
    // historical input bytes cannot create another borrow or revive a start.
    guard journal.observation(self.request) is Ok(saved) &&
      @journal.recovered_site_dispatch_evidence(saved) is Some(evidence) &&
      @remote.remote_execution_evidence_cid(evidence) ==
      executed.completion.evidence_cid &&
      @journal.recovered_site_dispatch_subject(saved) is Some(subject) &&
      executed.runtime.inspect_output_facts(
        self.request,
        @remote.remote_managed_output_subject_projection(subject)[1],
      )
      is Ok(_) else {
      return Ok(Refused(@resident.NotCurrent))
    }
  } else {
    match
      retained_consumer_input_from_edge(
        handoff,
        producer_journal,
        edge,
        self.request,
        self.binding,
        self.current,
        self.binding_limits,
      ) {
      Ok(_) => ()
      Err(_) => return Ok(Refused(@resident.ForeignSource))
    }
  }
  let funding = match initial_catalog_use {
    None => None
    Some((producer, envelope)) => {
      guard self.effect_limits is Some(_) &&
        physical_equal(producer.executed.runtime, handoff.runtime) &&
        @remote.dispatch_request_identity(producer.executed.request) ==
        @remote.dispatch_request_identity(handoff.dispatch) &&
        producer.source_for_capture(producer_journal) is Some(source) else {
        return Ok(Refused(@resident.ForeignSource))
      }
      Some(
        (
          @strategy.captured_dag_ledger(source.run),
          envelope,
          self.initial_catalog_use,
        ),
      )
    }
  }
  retain_and_acknowledge_resident_dispatch(
    journal,
    client,
    observation_url,
    self.request,
    self.binding,
    body,
    () => (),
    initial_catalog_use=funding,
  )
}

///|
/// The caller first persists and acknowledges this exact consumer envelope in
/// its existing Site journal. Repeated calls retain the same Runtime/borrow;
/// the exclusive start Owner also refuses a restored nonstartable attempt.
pub fn ResidentRetainedConsumer::execute(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  configuration : ResidentSourceComputeConfiguration,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  claimant : String,
  current_time : () -> String,
  executor_entry : ((String) -> Bool)?,
  borrow_observe? : () -> Unit,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  if self.closing {
    return Err(retained_consumer_failure(Input(@output.ProducerUnavailable)))
  }
  if self.executed is Some(value) {
    return Ok(value)
  }
  if self.failure is Some(issue) {
    return Err({ issue, pending_runtime: self.pending_runtime, })
  }
  let record = match journal.require(self.request) {
    Ok(value) => value
    Err(issue) => return Err(retained_consumer_failure(Host(Journal(issue))))
  }
  if !@remote.remote_runtime_record_startable(record) {
    return Err(retained_consumer_failure(Host(Refused(@resident.NotCurrent))))
  }
  if self.material is None {
    self.material = Some(
      match self.pin_destination() {
        Ok(value) => value
        Err(issue) => return Err(retained_consumer_failure(Input(issue)))
      },
    )
  }
  if borrow_observe is Some(observe) {
    observe()
  }
  let attempt = match @remote.dispatch_request_attempt_identity(self.request) {
    Ok(value) => value
    Err(issue) => return Err(retained_consumer_failure(Host(Protocol(issue))))
  }
  let result = match self.effect_limits {
    Some(effect_limits) => {
      guard self.custody is Local(handoff, producer_journal) else {
        return Err(retained_consumer_failure(Input(@output.InvalidBinding)))
      }
      execute_resident_effect_retained_attempt(
        journal,
        execution,
        admission,
        effect_limits,
        configuration,
        (materials, binding) => {
          if @remote.remote_input_binding_body(binding) !=
            @remote.remote_input_binding_body(self.binding) {
            return Err(@output.InvalidBinding)
          }
          retained_effect_consumer_input(
            handoff,
            producer_journal,
            materials,
            self.request,
            binding,
            self.current,
            self.binding_limits,
          )
        },
        self.material.unwrap(),
        self.codec,
        input_limits,
        self.current,
        attempt,
        claimant,
        current_time,
        executor_entry,
        retain_computation=owner => self.effect_computation = Some(owner),
        producer_context=Some((producer_journal, handoff.dispatch)),
      )
    }
    None =>
      execute_resident_retained_original_attempt(
        journal,
        execution,
        admission,
        configuration,
        (materials, binding) => {
          if @remote.remote_input_binding_body(binding) !=
            @remote.remote_input_binding_body(self.binding) {
            return Err(@output.InvalidBinding)
          }
          match self.custody {
            Local(handoff, producer_journal) =>
              retained_consumer_input(
                handoff,
                producer_journal,
                materials,
                self.request,
                binding,
                self.current,
                self.binding_limits,
              )
            Placed(placed) => Ok(placed.input)
          }
        },
        self.material.unwrap(),
        self.codec,
        input_limits,
        self.current,
        attempt,
        claimant,
        current_time,
        executor_entry,
        Some(() => {
          let retired = match self.custody {
            Local(handoff, _) => handoff.reclaim() is Ok(_)
            Placed(placed) => placed.retire()
          }
          if retired {
            self.material = None
          }
          retired
        }),
        match self.custody {
          Placed(value) => Some(value)
          Local(_, _) => None
        },
      )
  }
  match result {
    Ok(value) => {
      self.executed = Some(value)
      Ok(value)
    }
    Err(failure) => {
      self.failure = Some(failure.issue)
      self.pending_runtime = failure.pending_runtime
      Err(failure)
    }
  }
}

///|
fn ResidentRetainedConsumer::pin_destination(
  self : ResidentRetainedConsumer,
) -> Result[
  @transfer_client.NativeRemoteDestinationMaterialUse,
  @output.NativeRemoteRetainedTaskInputIssue,
] {
  let (journal, root, request, receipt_cid) = match self.custody {
    Local(handoff, _) => {
      if handoff.require_current() is Err(_) {
        return Err(@output.ProducerUnavailable)
      }
      (
        handoff.journal,
        handoff.root,
        handoff.request,
        handoff.receipt_cid.unwrap(),
      )
    }
    Placed(placed) =>
      (
        placed.journal,
        placed.root,
        @host.client_retained_task_route_transfer(placed.route),
        @transfer.destination_receipt_cid(
          @host.client_retained_task_route_receipt(placed.route),
        ),
      )
  }
  @transfer_client.pin_durable_direct_destination_material(
    journal,
    root,
    request,
    @remote.dispatch_request_identity(self.request),
    receipt_cid,
  ).map_err(issue => @output.InputMaterial(issue))
}

///|
/// Keep the exact consumer identity through either pending cleanup order.
/// Once both existing Owners have completed, retire only their managed
/// back-reference. The reclaimed handoff still refuses another acquisition;
/// this does not close a Journal, release a resource or manufacture an ACK.
fn ResidentRetainedTransfer::retire_closed_consumer_link(
  self : ResidentRetainedTransfer,
) -> Unit {
  if self.reclaimed &&
    self.consumer is Some(original) &&
    original.closed &&
    original.custody is Local(handoff, _) &&
    physical_equal(handoff, self) {
    self.consumer = None
  }
}

///|
/// Release through Runtime, then return only this borrow. Receiver and producer
/// holdings remain with their separate existing Owners. Failed cleanup keeps
/// the same Runtime/material for retry and returns no holding reservation.
pub fn ResidentRetainedConsumer::close(self : ResidentRetainedConsumer) -> Bool {
  if self.closed {
    if self.custody is Local(handoff, _) {
      handoff.retire_closed_consumer_link()
    }
    return true
  }
  self.closing = true
  if self.executed is Some(executed) {
    match executed.runtime.release(self.request) {
      Ok(_) if !executed.runtime.retains_dispatch_resources() => ()
      _ => return false
    }
    match executed.runtime.close() {
      Ok(_) => self.executed = None
      Err(_) => return false
    }
  }
  if self.pending_runtime is Some(runtime) {
    match runtime.close() {
      Ok(_) => self.pending_runtime = None
      Err(_) => return false
    }
  }
  if self.material is Some(material) {
    match @transfer_client.release_destination_material_use(material) {
      Ok(_) => self.material = None
      Err(_) => return false
    }
  }
  self.closed = true
  self.effect_computation = None
  if self.custody is Local(handoff, _) {
    handoff.retire_closed_consumer_link()
  }
  true
}

///|
/// Access the original completed Effect computation for trusted capture work.
/// Runtime still owns its lifetime and cleanup; callers must not independently
/// close it. This acquires no borrow and grants no current approval authority.
/// Missing completion, cancelled custody or pending cleanup cannot supply an
/// Owner, and equal file bytes cannot reconstruct this process-local reference.
pub fn ResidentRetainedConsumer::effect_computation(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
) -> ResidentSourceCompute? {
  guard !self.closing &&
    !self.closed &&
    self.failure is None &&
    self.effect_limits is Some(_) &&
    self.executed is Some(executed) &&
    self.effect_computation is Some(owner) &&
    owner.effect_run() is Some(_) &&
    journal.cancellation_requested(self.request) is Ok(false) else {
    return None
  }
  guard journal.observation(self.request) is Ok(saved) &&
    @journal.recovered_site_dispatch_evidence(saved) is Some(evidence) &&
    @remote.remote_execution_evidence_cid(evidence) ==
    executed.completion.evidence_cid &&
    @journal.recovered_site_dispatch_subject(saved) is Some(subject) &&
    executed.runtime.inspect_output_facts(
      self.request,
      @remote.remote_managed_output_subject_projection(subject)[1],
    )
    is Ok(_) &&
    owner.effect_retained is Some(retained) &&
    @output.validate_native_remote_retained_task_input_borrow(
      retained.input,
      retained.material,
      retained.current,
    )
    is Ok(_) else {
    return None
  }
  Some(owner)
}

///|
/// Read-only projection of this exact original consumer dispatch after the
/// existing journal, Runtime, completed computation and receiver-borrow checks.
/// This is not a Host identity, current permission or a replacement issuer.
pub fn ResidentRetainedConsumer::effect_original_dispatch(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
) -> @remote.DispatchRequest? {
  guard self.effect_computation(journal) is Some(_) else { return None }
  Some(self.request)
}

///|
/// Project the exact admitted consumer binding only while the existing Effect
/// computation, receiver borrow, journal and original request are current.
/// The producer Source binding is a separate identity and is never substituted.
pub fn ResidentRetainedConsumer::effect_source_binding_cid(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
  inputs : @strategy.CapturedEffectInputs,
) -> String? {
  guard self.effect_computation(journal) is Some(owner) &&
    owner.request_for_effect_review(inputs) is Some(request) &&
    owner.effect_materials_for_capture() is Some(materials) &&
    materials.request == Some(request) else {
    return None
  }
  Some(@remote.remote_input_binding_cid(self.binding))
}

///|
/// Select this holder's actual completed Effect computation output. The
/// existing journal, receiver borrow and Runtime validation above remain
/// required. This does not approve an Effect or make its Result publishable.
pub fn ResidentRetainedConsumer::completed_effect_execution(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
) -> ResidentExecuted? {
  guard self.effect_computation(journal) is Some(_) else { return None }
  self.executed
}

///|
/// Called by the private holder only after its original Review/Catalog/Resource
/// Owners and receiver have retired. The consumer's own actual close must have
/// completed; callers cannot supply a boolean as its physical-cleanup evidence.
/// Stamp funding belongs to this exact original producer, whose formal release
/// is deliberately not a prerequisite for returning this control-row charge.
pub fn ResidentRetainedConsumer::cleanup_initial_catalog_use(
  self : ResidentRetainedConsumer,
  journal : @journal.Journal,
  producer : ResidentEffectProducerExecuted,
) -> Bool {
  guard self.closed &&
    self.custody is Local(handoff, _) &&
    physical_equal(producer.executed.runtime, handoff.runtime) &&
    @remote.dispatch_request_identity(producer.executed.request) ==
    @remote.dispatch_request_identity(handoff.dispatch) else {
    return false
  }
  if self.initial_catalog_use.val is Some(custody) {
    if !producer.owns_initial_catalog_use_custody(custody) ||
      @journal.initial_catalog_use_custody_dispatch(custody) !=
      @remote.dispatch_request_identity(self.request) ||
      journal.cleanup_initial_catalog_use(custody) is Err(_) {
      return false
    }
    self.initial_catalog_use.val = None
  }
  true
}

///|
/// A read-only pending-duty projection, not evidence of an unsent GET.
pub fn ResidentRetainedConsumer::has_initial_catalog_use_custody(
  self : ResidentRetainedConsumer,
) -> Bool {
  self.initial_catalog_use.val is Some(_)
}
