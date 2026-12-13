///|
/// The installed Host selects the common checked occurrence, not an AST index.
#export_name("clientProgramTerminalInferStep")
pub fn client_program_terminal_infer_step(
  prepared : @publication_host.PreparedClientProgram,
) -> Int32? {
  @publication_host.prepared_client_terminal_infer_step(prepared)
}

///|
#export_name("clientProgramSelectedInferStep")
pub fn client_program_selected_infer_step(
  prepared : @publication_host.PreparedClientProgram,
) -> Int32? {
  @publication_host.prepared_client_infer_step(prepared)
}

///|
#export_name("clientProgramPrepareInferComputeSuffix")
pub fn client_program_prepare_infer_compute_suffix(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  fragment : String,
  ordered : String,
) -> Result[@execution.GeneratedSequence?, @infer_host.Issue] {
  if @publication_host.prepared_client_terminal_infer_step(prepared) ==
    Some(step) {
    return Ok(None)
  }
  guard @publication_host.prepared_client_infer_step(prepared) == Some(step) &&
    @client_local_host.prepare_client_infer_suffix(
      prepared,
      step,
      sequence_contracts,
      values,
      fragment_body=Some(fragment),
      ordered_body=Some(ordered),
    )
    is Some(sequence) else {
    return Err(@infer_host.InvalidAdvance)
  }
  let limits = @infer_host.standard_limits()
  guard @local.local_bounded_relation_provider(
      limits.input,
      limits.measurement,
      sequence,
    )
    is Some(_) else {
    return Err(@infer_host.InvalidAdvance)
  }
  Ok(Some(sequence))
}

///|
#export_name("clientProgramBindInferComputeSuffix")
pub fn client_program_bind_infer_compute_suffix(
  active : @infer_host.Execution,
  sequence : @execution.GeneratedSequence,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_compute_suffix(active, sequence)
}

///|
#export_name("clientProgramInferModelTaskCid")
pub fn client_program_infer_model_task_cid(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
) -> String? {
  @publication_host.prepared_client_infer_model_task_cid(prepared, step)
}

///|
/// Physical capacity cannot grant dispatch permission. The common execution
/// Contract clamps each installed ceiling before any bounded prefix work.
#export_name("clientProgramBindInferQuantityCapacity")
pub fn client_program_bind_infer_quantity_capacity(
  active : @infer_host.Execution,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
  per_attempt_tokens : Int64,
  per_attempt_cost_units : Int64,
  per_attempt_duration_ms : Int64,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_quantity_capacity(active, {
    limits: { tokens, cost_units, duration_ms, },
    per_attempt: {
      tokens: per_attempt_tokens,
      cost_units: per_attempt_cost_units,
      duration_ms: per_attempt_duration_ms,
    },
  })
}

///|
#export_name("clientProgramBindInferPhysicalPreflight")
pub fn client_program_bind_infer_physical_preflight(
  active : @infer_host.Execution,
  prepare : (@model.ModelRequest) -> @model.ModelRequestPreflight?,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_physical_preflight(active, request => {
    match prepare(request) {
      Some(cursor) => Ok(cursor)
      None => Err(@model.InvalidProvider)
    }
  })
}

///|
// Private installed current fence. The factory's returned cursor ALWAYS
// reaches the same Common custody before a later currentness refusal. The
// wrapper retains its exact child and delegates cleanup without a new Owner.
#export_name("clientProgramBindInferPhysicalPreflightCurrent")
pub fn client_program_bind_infer_physical_preflight_current(
  active : @infer_host.Execution,
  prepare : (@model.ModelRequest) -> @model.ModelRequestPreflight?,
  current : () -> Bool,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_physical_preflight(active, request => {
    // Check before acquisition, but never throw away a returned cursor based
    // on a post-factory observation. Its guarded first advance may refuse.
    if !current() {
      return Err(@model.Cancelled)
    }
    match prepare(request) {
      Some(cursor) =>
        Ok(@model.guard_model_request_preflight_current(cursor, current))
      None => Err(@model.InvalidProvider)
    }
  })
}

///|
/// One bounded physical preparation unit per advance. Invalid terminal
/// preparation is a barrier refusal, never a fabricated provider outcome.
#export_name("clientProgramModelRequestPreflight")
pub fn client_program_model_request_preflight(
  advance : () -> (Bool, @model.ModelPhysicalRequestPlan?),
  cleanup : () -> Bool,
) -> @model.ModelRequestPreflight {
  {
    advance: () => {
      match advance() {
        (false, None) => Ok(None)
        (true, Some(plan)) => Ok(Some(plan))
        _ => Err(@model.InvalidProvider)
      }
    },
    cleanup,
  }
}

///|
/// The payload stays in the installed adapter's closure. MoonBit checks its
/// exact request owner and its envelope against all pre-reserved slot limits.
// Known Content refusals return to the same bounded Model owner. Throwing a
// host exception is not a physical-stop observation or a typed refusal.
#export_name("clientProgramModelContentRequestPreflight")
pub fn client_program_model_content_request_preflight(
  advance : (Int32) -> (
    Result[(Bool, @model.ModelPhysicalRequestPlan?), @model.ModelContentIssue],
    Int32,
  ),
  cleanup : () -> Bool,
) -> @model.ModelRequestPreflight {
  {
    advance: () => {
      let (progress, work) = advance(1)
      if work != 1 {
        return Err(@model.InvalidProvider)
      }
      let result = match progress {
        Err(issue) => Err(@model.Content(issue))
        Ok((false, None)) => Ok(None)
        Ok((true, Some(plan))) => Ok(Some(plan))
        _ => Err(@model.InvalidProvider)
      }
      result
    },
    cleanup,
  }
}

///|
extern "js" fn observe_synchronous_model_callback(
  invoke : () -> @model.ModelResponse?,
  returned : (@model.ModelResponse?) -> Result[
    @model.ModelResponse,
    @model.ModelProviderFailure,
  ]?,
  threw : () -> Result[@model.ModelResponse, @model.ModelProviderFailure]?,
) -> Result[@model.ModelResponse, @model.ModelProviderFailure]? =
  #| (invoke, returned, threw) => {
  #|   let response;
  #|   try { response = invoke(); }
  #|   catch { return threw(); }
  #|   return returned(response);
  #| }

///|
fn invoke_synchronous_model_provider(
  invoke : () -> @model.ModelResponse?,
) -> Result[@model.ModelResponse, @model.ModelProviderFailure]? {
  observe_synchronous_model_callback(
    invoke,
    response => {
      Some(
        match response {
          Some(response) => Ok(response)
          None => Err(@model.ProviderError)
        },
      )
    },
    () => None,
  )
}

///|
/// The payload stays in the installed adapter's closure. MoonBit checks its
/// exact request owner and its envelope against all pre-reserved slot limits.
#export_name("clientProgramModelPhysicalRequestPlan")
pub fn client_program_model_physical_request_plan(
  request : @model.ModelRequest,
  wire_bytes : Int64,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
  invoke : () -> @model.ModelResponse?,
) -> Result[@model.ModelPhysicalRequestPlan, @model.ModelExecutionIssue] {
  @model.model_physical_request_plan_with_observation(
    request,
    wire_bytes,
    { tokens, cost_units, duration_ms, },
    () => invoke_synchronous_model_provider(invoke),
  )
}

///|
#export_name("clientProgramModelContentInput")
pub fn client_program_model_content_input(
  provider : @model.AdmittedModelProvider,
  request : @model.ModelRequest,
  role : String,
  item : Int32,
) -> Result[@model.ModelContentInput?, @model.ModelContentIssue] {
  @model.model_content_input(provider, request, role, item)
}

///|
#export_name("clientProgramModelContentInputDescription")
pub fn client_program_model_content_input_description(
  input : @model.ModelContentInput,
) -> (String, String, String, Int64, String) {
  @model.model_content_input_description(input)
}

///|
#export_name("clientProgramStartModelContentBytes")
pub fn client_program_start_model_content_bytes(
  input : @model.ModelContentInput,
  region : String,
  egress_scope_cid : String,
  pages : Int64?,
  frames : Int64?,
  current : () -> Bool,
) -> Result[@model.ModelContentByteCheck, @model.ModelContentIssue] {
  @model.start_model_content_byte_check(
    input, region, egress_scope_cid, pages, frames, current,
  )
}

///|
#export_name("clientProgramUpdateModelContentBytes")
pub fn client_program_update_model_content_bytes(
  check : @model.ModelContentByteCheck,
  bytes : Bytes,
) -> Result[Int32, @model.ModelContentIssue] {
  @model.update_model_content_bytes(check, bytes)
}

///|
#export_name("clientProgramFinishModelContentBytes")
pub fn client_program_finish_model_content_bytes(
  check : @model.ModelContentByteCheck,
) -> Result[@model.ModelContentAdmission, @model.ModelContentIssue] {
  @model.finish_model_content_bytes(check)
}

///|
pub fn client_program_model_media_physical_request_plan(
  request : @model.ModelRequest,
  wire_bytes : Int64,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
  attachments : Array[@model.ModelContentAdmission],
  invoke : () -> @model.ModelResponse?,
) -> Result[@model.ModelPhysicalRequestPlan, @model.ModelExecutionIssue] {
  @model.model_physical_request_plan_with_observation(
    request,
    wire_bytes,
    { tokens, cost_units, duration_ms, },
    () => invoke_synchronous_model_provider(invoke),
    attachments~,
  )
}

///|
/// Physical-port originals share the same request reservation and invoke
/// closure. This API grants no capture or evaluation disclosure permission.
#export_name("clientProgramModelPhysicalEvidencePlan")
pub fn client_program_model_physical_evidence_plan(
  request : @model.ModelRequest,
  wire_bytes : Int64,
  tokens : Int64,
  cost_units : Int64,
  duration_ms : Int64,
  rendered_input : String,
  context_manifest : String,
  invoke : () -> @model.ModelResponse?,
) -> Result[@model.ModelPhysicalRequestPlan, @model.ModelExecutionIssue] {
  @model.model_physical_request_plan_with_observation(
    request,
    wire_bytes,
    { tokens, cost_units, duration_ms, },
    () => invoke_synchronous_model_provider(invoke),
    evidence={ rendered_input, context_manifest, },
  )
}

///|
/// Optional Host-copy capacity is explicit and separate from Model dispatch.
/// The existing physical Ledger reserves before serialization; no read or
/// send authority and no new execution receipt is issued here.
#export_name("clientProgramOriginalInferUsageProjection")
pub fn client_program_original_infer_usage_projection(
  active : @infer_host.Execution,
  capacity : @model.OriginalModelPublicationCapacity,
  capture : @model.VerifiedModelCapture,
  slot : Int32,
  retained_prefix : Int64,
  execution_prefix : Int64,
  max_bytes : Int32,
) -> Result[(String, Int64, Int64), @infer_host.Issue] {
  @infer_host.project_original_infer_capture_usage(
    active, capacity, capture, slot, retained_prefix, execution_prefix, max_bytes,
  )
}

///|
/// Legacy optional full-copy entrance. The usage-only projection does not
/// select this separate Ledger or treat its maximum as admitted parent backing.
#export_name("clientProgramReserveInferEvidenceCopy")
pub fn client_program_reserve_infer_evidence_copy(
  max_bytes : Int32,
) -> Result[(@resources.Ledger, @resources.Reservation), @resources.LedgerIssue] {
  if max_bytes < 1 || max_bytes > 1048576 {
    return Err(@resources.InvalidLimits)
  }
  let bytes = max_bytes.to_int64() * 64L + 131072L
  let ledger = match
    @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: bytes,
      execution_bytes: 0L,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reservation = match @resources.reserve_attempt(ledger, 0L, bytes, 0L) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((ledger, reservation))
}

///|
#export_name("clientProgramReleaseInferEvidenceCopy")
pub fn client_program_release_infer_evidence_copy(
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
) -> Result[Unit, @resources.LedgerIssue] {
  @resources.settle_reservation(ledger, reservation)
}

///|
#export_name("clientProgramInferEvaluationRequest")
pub fn client_program_infer_evaluation_request(
  active : @infer_host.Execution,
  slot : Int32,
) -> (@model.ModelRequest, String, String)? {
  @infer_host.evaluation_request(active, slot).map(pair => {
    (pair.0, pair.1.rendered_input, pair.1.context_manifest)
  })
}

///|
#export_name("clientProgramInferTargetName")
pub fn client_program_infer_target_name(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
) -> String? {
  @publication_host.prepared_client_infer_target_name(prepared, step)
}

///|
#export_name("clientProgramBindCompiledInferResultPolicy")
pub fn client_program_bind_compiled_infer_result_policy(
  compiled : @publication_host.ClientCompiledRun,
  cid : String,
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  @publication_host.ClientCompiledRun,
  @publication_host.ClientCompiledRunIssue,
] {
  @publication_host.with_client_infer_result_policy(
    compiled, cid, wire, max_bytes, max_nodes, max_depth,
  )
}

///|
#export_name("clientProgramModelRequestInputFrame")
pub fn client_program_model_request_input_frame(
  request : @model.ModelRequest,
) -> String? {
  client_program_model_request_input_frame_bounded(request, 65536)
}

///|
#export_name("clientProgramModelRequestInputFrameBounded")
pub fn client_program_model_request_input_frame_bounded(
  request : @model.ModelRequest,
  max_bytes : Int32,
) -> String? {
  if max_bytes < 1 || max_bytes > 65536 {
    return None
  }
  let writer = @encode.writer(max_bytes, 10000, 64) catch { _ => return None }
  try {
    emit_client_program_model_request_input_frame(writer, request)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
fn emit_client_program_model_request_input_frame(
  writer : @encode.Writer,
  request : @model.ModelRequest,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for
    (name, value) in [
      (
        "model_task_contract_cid",
        @check_environment.model_task_identity(request.task).2,
      ),
      ("model_call_slot_cid", request.slot_cid),
      ("semantic_request_cid", request.fixed_request_cid),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, value)
  }
  @encode.key(writer, "input_contract")
  @parameter_contract.emit_checked(
    @check_environment.model_task_input(request.task),
    writer,
  )
  @encode.key(writer, "output_contract")
  @parameter_contract.emit_checked(
    @check_environment.model_task_output(request.task),
    writer,
  )
  @encode.key(writer, "key")
  @encode.begin_array(writer)
  for value in request.key {
    @admitted.emit_checked_wire_value(value, writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "key_contracts")
  @encode.begin_array(writer)
  for value in request.key {
    @parameter_contract.emit_checked(value.contract, writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "inputs")
  @encode.begin_object(writer)
  for (name, value) in request.inputs {
    @encode.key(writer, name)
    @admitted.emit_checked_wire_value(value, writer)
  }
  @encode.end_object(writer)
  @encode.end_object(writer)
}

///|
/// Measure the SAME original typed-input emitter before its wire is allocated.
#export_name("clientProgramModelRequestInputFrameGeometry")
pub fn client_program_model_request_input_frame_geometry(
  request : @model.ModelRequest,
  max_bytes : Int32,
) -> Result[@encode.EncodingConstructionGeometry, @model.ModelExecutionIssue] {
  if max_bytes < 1 || max_bytes > 65536 {
    return Err(@model.InvalidLimits)
  }
  let writer = @encode.construction_measuring_writer(max_bytes, 10000, 64) catch {
    _ => return Err(@model.InvalidLimits)
  }
  try {
    emit_client_program_model_request_input_frame(writer, request)
    Ok(@encode.finish_construction_measurement(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(@model.OutputValue)
    }
  }
}

///|
#export_name("clientProgramEffectModelEvidenceCopyCapacity")
pub fn client_program_effect_model_evidence_copy_capacity(
  bundle_bytes : Int32,
  bundle_nodes : Int32,
  bundle_depth : Int32,
  input : @encode.EncodingConstructionGeometry,
  other_text_units : Int32,
  calls : Int32,
) -> Result[(Int64, Int64), @model.ModelExecutionIssue] {
  match
    @client_local_host.client_effect_model_evidence_copy_capacity(
      bundle_bytes, bundle_nodes, bundle_depth, input, other_text_units, calls,
    ) {
    Some(capacity) =>
      Ok(
        (
          @execution.execution_capacity_retained_bytes(capacity),
          @execution.execution_capacity_execution_bytes(capacity),
        ),
      )
    None => Err(@model.InvalidLimits)
  }
}

///|
#export_name("clientProgramInferQuantityUsage")
pub fn client_program_infer_quantity_usage(
  active : @infer_host.Execution,
) -> @resources.QuantityUsage? {
  @infer_host.execution_quantity_usage(active)
}

///|
/// Compile the retained checked barrier through the existing task Run owner.
/// Compilation does not grant model egress or attest to captured execution.
#export_name("clientProgramCompileLocalInfer")
pub fn client_program_compile_local_infer(
  prepared : @publication_host.PreparedClientProgram,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[
  @publication_host.ClientTaskCompilation,
  ClientProgramTaskCompilationBridgeIssue,
] {
  let manifests = match
    @publication_host.admit_client_compilation_manifests(
      @check_environment.compiler_grammar_manifest_wire(),
      @check_environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Manifests(issue))
  }
  @publication_host.issue_prepared_client_infer_compilation(
    prepared, graph, manifests, 1000, 10000, 1000000, 100000, 100,
  ).map_err(issue => Compilation(issue))
}

///|
/// The installed Host retains the checked barrier and derives call identity
/// from the exact completed input before the first physical model dispatch.
#export_name("clientProgramAdmitInferCapturedInput")
pub fn client_program_admit_infer_captured_input(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  source : @query.CapturedInputSource,
  identity : @query.CapturedSourceRelationIdentity,
  requirement : @planning.QueryRequirement,
  logical : @publication.RunEvidenceValue,
  source_evidence : @publication.RunEvidenceValue,
  authority_scope_cid : String,
  data_policy_cid : String,
  started_at : String,
  completed_at : String,
) -> Result[
  @publication_host.ClientInferCapturedInput,
  @publication_host.ClientInferCallScopeIssue,
] {
  match
    check_client_infer_original_evidence("source_evidence", source_evidence) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (source_ref, source_contract) = @planning.query_requirement_source(
    requirement,
  )
  let observation = match
    @publication.admit_model_source_observation(
      source_evidence, logical, source_ref, source_contract, authority_scope_cid,
      data_policy_cid, started_at, completed_at,
    ) {
    Ok(value) => value
    Err(issue) => return Err(@publication_host.Evidence(issue))
  }
  @publication_host.admit_client_infer_captured_input(
    prepared, step, source, identity, requirement, logical, observation,
  )
}

///|
#export_name("clientProgramStartAcquiredInferExecution")
pub fn client_program_start_acquired_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  input : @publication_host.ClientInferCapturedInput,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start(
    prepared,
    step,
    sequence_contracts,
    values,
    provider,
    @publication_host.client_infer_plan_graph_request_cid(graph),
    @infer_host.standard_limits(),
    plan=Some(graph),
    acquired_input=Some(input),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramRestoreInferCapturedInput")
pub fn client_program_restore_infer_captured_input(
  input : @publication_host.ClientInferCapturedInput,
  source : @publication.RunEvidenceValue,
  observation : @publication.RunEvidenceValue,
) -> Result[
  @publication_host.ClientInferCapturedInput,
  @publication_host.ClientInferCallScopeIssue,
] {
  @publication_host.restore_client_infer_captured_input(
    input, source, observation,
  )
}

///|
#export_name("clientProgramStartAcquiredInferSlotReplay")
pub fn client_program_start_acquired_infer_slot_replay(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  read : @model.ModelSlotReplayRead,
  input : @publication_host.ClientInferCapturedInput,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_slot_replay(
    prepared,
    step,
    sequence_contracts,
    values,
    read,
    @infer_host.standard_limits(),
    graph,
    acquired_input=Some(input),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramStartScopedInferExecution")
pub fn client_program_start_scoped_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start(
    prepared,
    step,
    sequence_contracts,
    values,
    provider,
    @publication_host.client_infer_plan_graph_request_cid(graph),
    @infer_host.standard_limits(),
    plan=Some(graph),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramStartSerializedInferExecution")
pub fn client_program_start_serialized_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  output : @execution.CompletedOutput,
  provider : @model.ModelProvider,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_serialized(
    prepared,
    step,
    graph,
    output,
    provider,
    @infer_host.standard_limits(),
  )
}

///|
#export_name("clientProgramSerializedInferPlanGraph")
pub fn client_program_serialized_infer_plan_graph(
  occurrence : @publication_host.ClientInferOccurrence,
  component : @publication_host.ClientSerializationPlanGraph,
  execution : @check_environment.ModelExecutionContract,
) -> Result[
  @publication_host.ClientInferPlanGraph,
  @publication_host.ClientInferPlanGraphIssue,
] {
  @publication_host.issue_prepared_client_serialized_infer_plan_graph(
    occurrence,
    component,
    execution,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  )
}

///|
#export_name("clientProgramStartGeneratedInferExecution")
pub fn client_program_start_generated_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  provider : @model.ModelProvider,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_generated(
    prepared,
    compiled,
    generation,
    graph,
    provider,
    @infer_host.standard_limits(),
  )
}

///|
/// Borrow the exact completed Model edge in a mixed Content/Model Local chain.
/// The original compiled owner and generation determine the occurrence; an
/// Effect Program is never recast as a freshly prepared pure Program.
pub fn client_program_start_generated_infer_inputs(
  compiled : @publication_host.ClientCompiledRun,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_generated_inputs(
    compiled,
    generation,
    graph,
    inputs,
    provider,
    @infer_host.standard_limits(),
  )
}

///|
#export_name("clientProgramStartOriginalGeneratedInferExecution")
pub fn client_program_start_original_generated_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  provider : @model.ModelProvider,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_original_generated(
    prepared,
    compiled,
    generation,
    graph,
    provider,
    @infer_host.standard_limits(),
    definition,
    consumer,
    read_retained_bytes,
    read_execution_bytes,
    model_retained_bytes,
    model_execution_bytes,
  )
}

///|
pub fn client_program_start_original_generated_infer_inputs(
  compiled : @publication_host.ClientCompiledRun,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_original_generated_inputs(
    compiled,
    generation,
    graph,
    inputs,
    provider,
    @infer_host.standard_limits(),
    definition,
    consumer,
    read_retained_bytes,
    read_execution_bytes,
    model_retained_bytes,
    model_execution_bytes,
  )
}

///|
/// Replay has no physical provider and prepares the normal input again.
#export_name("clientProgramStartInferReplay")
pub fn client_program_start_infer_replay(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  capture : @model.VerifiedModelCapture,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_replay(
    prepared,
    step,
    sequence_contracts,
    values,
    capture,
    @infer_host.standard_limits(),
    graph,
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramAcquireInferCapture")
pub fn client_program_acquire_infer_capture(
  active : @infer_host.Execution,
) -> @model.VerifiedModelCapture? {
  @infer_host.acquire_capture(active)
}

///|
/// The installing publication owner supplies this physical metadata envelope.
/// It is distinct from model attempts, usage observations and logical budgets;
/// creating capacity grants neither dispatch nor publication authority.
#export_name("clientProgramInferPublicationLedger")
pub fn client_program_infer_publication_ledger(
  retained_bytes : Int64,
  planning_work : Int32,
) -> Result[@resources.Ledger, @resources.LedgerIssue] {
  @resources.create_ledger({
    retained_bytes,
    planning_work,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 0L,
    execution_bytes: 0L,
  })
}

///|
#export_name("clientProgramInferPublicationUsage")
pub fn client_program_infer_publication_usage(
  ledger : @resources.Ledger,
) -> (Int32, Int64) {
  let usage = @resources.ledger_usage(ledger)
  (usage.planning_work, usage.reserved_retention_bytes)
}

///|
#export_name("clientProgramStartInferObservationIssuance")
pub fn client_program_start_infer_observation_issuance(
  active : @infer_host.Execution,
  ledger : @resources.Ledger,
  max_slots : Int32,
  max_wire_bytes : Int32,
  max_work : Int32,
) -> Result[@infer_host.ObservationIssuance, @infer_host.Issue] {
  @infer_host.start_observation_issuance(active, ledger, {
    max_slots,
    max_wire_bytes,
    max_work,
  })
}

///|
#export_name("clientProgramAdvanceInferObservationIssuance")
pub fn client_program_advance_infer_observation_issuance(
  active : @infer_host.ObservationIssuance,
  quantum : Int32,
) -> Result[(Bool, Int64), @infer_host.Issue] {
  @infer_host.advance_observation_issuance(active, quantum)
}

///|
#export_name("clientProgramCancelInferObservationIssuance")
pub fn client_program_cancel_infer_observation_issuance(
  active : @infer_host.ObservationIssuance,
) -> Bool {
  @infer_host.cancel_observation_issuance(active)
}

///|
#export_name("clientProgramCleanupInferObservationIssuance")
pub fn client_program_cleanup_infer_observation_issuance(
  active : @infer_host.ObservationIssuance,
) -> Result[Bool, @infer_host.Issue] {
  @infer_host.cleanup_observation_issuance(active)
}

///|
#export_name("clientProgramBindIssuedInferInvocation")
pub fn client_program_bind_issued_infer_invocation(
  execution : @infer_host.Execution,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  issued : @infer_host.ObservationIssuance,
) -> Result[@infer_host.InvocationBinding, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_issued_invocation(execution, compiled, definition, issued)
}

///|
/// Existing bounded all-slot verification. External evidence and Store
/// confirmation remain the installing capture owner's responsibilities.
pub fn client_program_start_infer_observation_verification(
  capture : @model.VerifiedModelCapture,
  observation : @publication.RunEvidenceValue,
  records : Array[@publication.RunEvidenceValue],
  max_slots : Int32,
  max_slot_wire_units : Int32,
  max_work : Int32,
) -> Result[@model.ModelObservationVerification, @model.ModelExecutionIssue] {
  @model.start_model_observation_verification(capture, observation, records, {
    max_slots,
    max_slot_wire_units,
    max_work,
  })
}

///|
#export_name("clientProgramAdvanceInferObservationVerification")
pub fn client_program_advance_infer_observation_verification(
  active : @model.ModelObservationVerification,
  quantum : Int32,
) -> Result[(Bool, Int64), @model.ModelExecutionIssue] {
  @model.advance_model_observation_verification(active, quantum)
}

///|
#export_name("clientProgramCancelInferObservationVerification")
pub fn client_program_cancel_infer_observation_verification(
  active : @model.ModelObservationVerification,
) -> Bool {
  @model.cancel_model_observation_verification(active)
}

///|
#export_name("clientProgramCleanupInferObservationVerification")
pub fn client_program_cleanup_infer_observation_verification(
  active : @model.ModelObservationVerification,
) -> Result[Bool, @model.ModelExecutionIssue] {
  @model.cleanup_model_observation_verification(active)
}

///|
/// Bind to the admitted compiled owner without preparing or compiling again.
/// This retains output custody, not authority to commit a public Result.
#export_name("clientProgramBindInferRun")
pub fn client_program_bind_infer_run(
  active : @infer_host.Execution,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_run(active, compiled, definition)
}

///|
/// Private installed original-read connection, before any prefix advance.
/// Grants do not establish an adopted physical profile or send permission.
#export_name("clientProgramBindInferOriginalPreparation")
pub fn client_program_bind_infer_original_preparation(
  active : @infer_host.Execution,
  read : @publication_host.ClientModelReadPreparation,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_original_model_preparation(
    active, read, retained_bytes, execution_bytes,
  )
}

///|
/// Private installation probe before allocating Node operation/IO controls.
/// The complete envelope must already be reserved by the original Run owner.
#export_name("clientProgramInferOriginalPreparationAvailable")
pub fn client_program_infer_original_preparation_available(
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Bool {
  @infer_host.original_model_preparation_available(
    read, compiled, definition, graph, retained_bytes, execution_bytes,
  )
}

///|
/// Private original-Run bootstrap. The installation supplies justified limits;
/// this moves the same Common Model Ledger before read, without exposing it.
#export_name("clientProgramBeginInferOriginalReadScope")
pub fn client_program_begin_infer_original_read_scope(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  quantity_capacity : @model.ModelQuantityCapacity?,
  retained_bytes : Int64,
  execution_bytes : Int64,
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
) -> Result[@publication_host.ClientModelReadScope, @infer_host.Issue] {
  @infer_host.begin_original_model_read_scope(
    compiled,
    definition,
    graph,
    @infer_host.standard_limits().model,
    quantity_capacity,
    retained_bytes,
    execution_bytes,
    max_reservations,
    max_holdings,
    max_delegations,
  )
}

///|
// Private current predicate only; park is legal lifetime, not permission to
// allocate/unpark/send. Original checked binding and Resource custody decide.
#export_name("clientProgramInferOriginalReadScopeLive")
pub fn client_program_infer_original_read_scope_live(
  scope : @publication_host.ClientModelReadScope,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
) -> Bool {
  @publication_host.client_model_read_scope_live(
    scope, compiled, definition, graph,
  )
}

///|
/// The same scoped original Ledger admits the installed complete read envelope.
/// C's original binding/layout issuer supplies the opaque result, not Node.
#export_name("clientProgramPrepareInferNodeReadLayout")
pub fn client_program_prepare_infer_node_read_layout(
  scope : @publication_host.ClientModelReadScope,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
) -> Result[
  @publication_host.ClientModelReadPreparation,
  @publication_host.ClientModelPreparationLayoutIssue,
] {
  @publication_host.prepare_client_node_model_read_layout(
    scope, compiled, definition, graph, layout, installation, runtime_artifact_cid,
    layout_artifact_cid, probability,
  )
}

///|
/// The original owning Run keeps the scope even if no read was admitted.
/// The acknowledgement is a separate physical-cleanup fact, not read failure.
#export_name("clientProgramFinishInferOriginalReadScope")
pub fn client_program_finish_infer_original_read_scope(
  scope : @publication_host.ClientModelReadScope,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  original_run_cleanup_complete : Bool,
) -> Result[Bool, @publication_host.ClientModelReadPreparationIssue] {
  @publication_host.finish_client_model_read_scope(
    scope, compiled, definition, graph, original_run_cleanup_complete,
  )
}

///|
/// Settle the same stopped or unused read after its own physical cleanup.
/// Physical read cleanup is not the final acknowledgement for all Run children.
#export_name("clientProgramSettleInferOriginalReadPreparation")
pub fn client_program_settle_infer_original_read_preparation(
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  physical_cleanup_complete : Bool,
) -> Result[Unit, @publication_host.ClientModelReadPreparationIssue] {
  @publication_host.settle_client_model_read_checked(
    read, compiled, definition, graph, physical_cleanup_complete,
  )
}

///|
/// Stop the same scope's read without observing physical cleanup or settling.
#export_name("clientProgramStopInferOriginalReadPreparation")
pub fn client_program_stop_infer_original_read_preparation(
  scope : @publication_host.ClientModelReadScope,
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[Unit, @publication_host.ClientModelReadPreparationIssue] {
  @publication_host.stop_client_model_read_checked(
    scope, read, compiled, definition, graph,
  )
}

///|
/// Claim the original funded read once before Node IO/control allocation.
#export_name("clientProgramClaimInferOriginalPreparation")
pub fn client_program_claim_infer_original_preparation(
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[
  @publication_host.ClientModelReadConsumer,
  @publication_host.ClientModelReadPreparationIssue,
] {
  @publication_host.claim_client_model_read_preparation(
    read, compiled, definition, graph, retained_bytes, execution_bytes,
  )
}

///|
/// Private trusted Node layout selection, before any operation/IO allocation.
/// The original Resource Owner issues the same one-shot consumer. This is not
/// a physical-layout proof, a numerical default, or Model dispatch authority.
#export_name("clientProgramClaimInferNodePreparationLayout")
pub fn client_program_claim_infer_node_preparation_layout(
  read : @publication_host.ClientModelReadPreparation,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @publication_host.ClientInferPlanGraph,
  layout : @publication_host.ClientNodeModelPreparationLayout?,
  installation : @check_environment.ModelResponseProfileInstallation,
  runtime_artifact_cid : String,
  layout_artifact_cid : String,
  probability : @check_environment.DecisionProbabilityProfile?,
) -> Result[
  @publication_host.ClientModelReadConsumer,
  @publication_host.ClientModelPreparationLayoutIssue,
] {
  @publication_host.claim_client_node_model_preparation_layout(
    read, compiled, definition, graph, layout, installation, runtime_artifact_cid,
    layout_artifact_cid, probability,
  )
}

///|
/// Recheck original funding before the ordinary bounded input/Execution start.
/// This private caller does not install a public asynchronous capability.
#export_name("clientProgramStartOriginalInferExecution")
pub fn client_program_start_original_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  // Even the installed limits/config projection follows the funded probe.
  if !@publication_host.client_model_read_consumer_available(
      consumer, compiled, definition, graph, read_retained_bytes, read_execution_bytes,
    ) {
    return Err(
      @infer_host.OriginalCapacity(
        @publication_host.Read(
          @publication_host.Resource(@resources.ChangedOriginalState),
        ),
      ),
    )
  }
  @infer_host.start_original_model_preparation(
    prepared,
    step,
    sequence_contracts,
    values,
    provider,
    @infer_host.standard_limits(),
    compiled,
    definition,
    graph,
    consumer,
    read_retained_bytes,
    read_execution_bytes,
    model_retained_bytes,
    model_execution_bytes,
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
/// Expose the admitted account token, never adapter-authored authority JSON.
#export_name("clientProgramIssueInferDispatchAdmission")
pub fn client_program_issue_infer_dispatch_admission(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  account : AuthorizationAccount,
  principal : String,
  at : String,
  delegated : AuthorizationDecision?,
  observe_account : () -> AuthorizationAccount,
  observe_at : () -> String,
) -> Result[
  @publication_host.ClientInferDispatchAdmission,
  @publication_host.ClientInferDispatchIssue,
] {
  guard account.state is @authorization.Admitted(configuration) else {
    return Err(@publication_host.Authorization(@authorization.Denied))
  }
  let observe_current : () -> Result[
    (@authorization.AdmittedAccountConfiguration, String),
    @publication_host.ClientInferDispatchIssue,
  ] = () => {
    guard observe_account().state is @authorization.Admitted(current) else {
      return Err(@publication_host.Authorization(@authorization.Denied))
    }
    Ok((current, observe_at()))
  }
  @publication_host.issue_client_infer_dispatch_admission(
    compiled,
    definition,
    configuration,
    principal,
    at,
    delegated_action=match delegated {
      Some(value) => value.action
      None => None
    },
    observe_clock=observe_at,
    observe_current~,
  )
}

///|
#export_name("clientProgramBindInferDispatchAdmission")
pub fn client_program_bind_infer_dispatch_admission(
  active : @infer_host.Execution,
  admission : @publication_host.ClientInferDispatchAdmission,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_dispatch_admission(active, admission)
}

///|
#export_name("clientProgramInferAttemptEvidence")
pub fn client_program_infer_attempt_evidence(
  active : @infer_host.Execution,
  slot : Int32,
) -> Result[@model.ModelAttemptEvidence, @model.ModelExecutionIssue] {
  @infer_host.attempt_evidence(active, slot)
}

///|
#export_name("clientProgramAdvanceInferStoppedRawUsage")
pub fn client_program_advance_infer_stopped_raw_usage(
  active : @infer_host.Execution,
  slot : Int32,
  quantum : Int32,
) -> Result[
  (Bool, Int64, @model.ModelExecutionIssue?),
  @model.ModelExecutionIssue,
] {
  @infer_host.advance_stopped_attempt_raw_usage(active, slot, quantum)
}

///|
#export_name("clientProgramInferStoppedAttemptCount")
pub fn client_program_infer_stopped_attempt_count(
  active : @infer_host.Execution,
) -> Int32? {
  @infer_host.stopped_attempt_count(active)
}

///|
#export_name("clientProgramInferAttemptLeaf")
pub fn client_program_infer_attempt_leaf(
  value : @model.ModelAttemptEvidence,
  kind : String,
) -> @publication.RunEvidenceValue? {
  match kind {
    "attempt" => Some(@model.model_attempt_identity(value))
    "accounting" => Some(@model.model_attempt_accounting(value))
    "outcome" => Some(@model.model_attempt_outcome(value))
    "authority" => Some(@model.model_attempt_authority(value))
    _ => None
  }
}

///|
#export_name("clientProgramIssueInferSlotCapture")
pub fn client_program_issue_infer_slot_capture(
  active : @infer_host.Execution,
  slot : Int32,
) -> Result[@publication.RunEvidenceValue, @model.ModelExecutionIssue] {
  @infer_host.issued_slot_capture(active, slot)
}

///|
#export_name("clientProgramIssueInferAttachmentAdmission")
pub fn client_program_issue_infer_attachment_admission(
  active : @infer_host.Execution,
  slot : Int32,
) -> Result[@publication.RunEvidenceValue?, @model.ModelExecutionIssue] {
  @infer_host.issued_attachment_admission(active, slot)
}

///|
#export_name("clientProgramVerifyInferAttachmentAdmission")
pub fn client_program_verify_infer_attachment_admission(
  capture : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
  admission : @publication.RunEvidenceValue?,
) -> Result[Unit, @publication.RunEvidenceValueIssue] {
  @publication.verify_model_slot_attachment_admission(
    capture, authority, admission,
  )
}

///|
#export_name("clientProgramBindInferInvocation")
pub fn client_program_bind_infer_invocation(
  active : @infer_host.Execution,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  verified : @model.ModelObservationVerification,
  invocation : @publication.PublicationContract,
  data_policy_cid : String,
) -> Result[@infer_host.InvocationBinding, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_invocation(
    active, compiled, definition, verified, invocation, data_policy_cid,
  )
}

///|
#export_name("clientProgramInferInvocationBindingOutput")
pub fn client_program_infer_invocation_binding_output(
  binding : @infer_host.InvocationBinding,
) -> @execution.CompletedOutput? {
  @infer_host.invocation_binding_output(binding)
}

///|
#export_name("clientProgramInferInvocationBindingObservation")
pub fn client_program_infer_invocation_binding_observation(
  binding : @infer_host.InvocationBinding,
) -> @publication.RunEvidenceValue? {
  @infer_host.invocation_binding_observation(binding)
}

///|
#export_name("clientProgramInferInvocationBindingInvocation")
pub fn client_program_infer_invocation_binding_invocation(
  binding : @infer_host.InvocationBinding,
) -> @publication.PublicationContract? {
  @infer_host.invocation_binding_invocation(binding)
}

///|
#export_name("clientProgramReleaseInferInvocationBinding")
pub fn client_program_release_infer_invocation_binding(
  binding : @infer_host.InvocationBinding,
) -> Bool {
  @infer_host.release_invocation_binding(binding)
}

///|
#export_name("clientProgramAcquireInferOutcomes")
pub fn client_program_acquire_infer_outcomes(
  active : @infer_host.Execution,
) -> @model.ModelOutcomeRead? {
  @infer_host.acquire_outcomes(active)
}

///|
#export_name("clientProgramInferOutcomesAccepted")
pub fn client_program_infer_outcomes_accepted(
  read : @model.ModelOutcomeRead,
) -> Bool {
  @model.model_outcomes_accepted(read)
}

///|
#export_name("clientProgramInferOutcomesCount")
pub fn client_program_infer_outcomes_count(
  read : @model.ModelOutcomeRead,
) -> Int32? {
  @model.model_outcomes_count(read)
}

///|
#export_name("clientProgramInferOutcomesSlotAt")
pub fn client_program_infer_outcomes_slot_at(
  read : @model.ModelOutcomeRead,
  index : Int32,
) -> Int32? {
  @model.model_outcomes_slot_at(read, index)
}

///|
#export_name("clientProgramInferOutcomesCall")
pub fn client_program_infer_outcomes_call(
  read : @model.ModelOutcomeRead,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  @model.model_outcomes_call_at(read, slot)
}

///|
#export_name("clientProgramInferOutcomesOutcome")
pub fn client_program_infer_outcomes_outcome(
  read : @model.ModelOutcomeRead,
  slot : Int32,
) -> String? {
  @model.model_outcomes_outcome(read, slot)
}

///|
#export_name("clientProgramReleaseInferOutcomes")
pub fn client_program_release_infer_outcomes(
  read : @model.ModelOutcomeRead,
) -> Bool {
  @model.release_model_outcomes(read)
}

///|
/// The installed capture owner reads the actual accepted call inventory;
/// successful bundle records are not a substitute for this inventory.
#export_name("clientProgramInferCaptureCallCount")
pub fn client_program_infer_capture_call_count(
  capture : @model.VerifiedModelCapture,
) -> Int32? {
  @model.verified_model_capture_call_count(capture)
}

///|
#export_name("clientProgramInferCaptureOutcome")
pub fn client_program_infer_capture_outcome(
  capture : @model.VerifiedModelCapture,
  slot : Int32,
) -> String? {
  @model.verified_model_capture_outcome(capture, slot)
}

///|
#export_name("clientProgramInferCaptureCall")
pub fn client_program_infer_capture_call(
  capture : @model.VerifiedModelCapture,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  @model.verified_model_capture_call_at(capture, slot)
}

///|
/// This checks exact execution references, not external attempt, authority or
/// accounting evidence. Those remain the installing capture owner's duties.
#export_name("clientProgramBindInferSlotCapture")
pub fn client_program_bind_infer_slot_capture(
  capture : @model.VerifiedModelCapture,
  slot : Int32,
  record : @publication.RunEvidenceValue,
) -> Result[@publication.BoundModelSlotCapture, @model.ModelExecutionIssue] {
  @model.bind_verified_model_slot_capture(capture, slot, record)
}

///|
/// The existing Store must authenticate and confirm the expected holding
/// before these bytes are offered to the common record reader. This bridge
/// performs protocol admission, not execution or publication authorization.
#export_name("clientProgramReadInferCaptureBundle")
pub fn client_program_read_infer_capture_bundle(
  wire : String,
  expected_cid : String,
) -> Result[
  @publication.ModelCaptureBundleRead,
  @publication.RunEvidenceValueIssue,
] {
  @publication.read_model_capture_bundle(wire, expected_cid, 100000, 20000, 100)
}

///|
#export_name("clientProgramStartRestoredInferReplay")
pub fn client_program_start_restored_infer_replay(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  capture : @publication.ModelCaptureBundleRead,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_replay(
    prepared,
    step,
    sequence_contracts,
    values,
    capture,
    @infer_host.standard_limits(),
    graph,
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramReleaseInferCaptureBundle")
pub fn client_program_release_infer_capture_bundle(
  capture : @publication.ModelCaptureBundleRead,
) -> Bool {
  @publication.release_model_capture_bundle_read(capture)
}

///|
/// The capture owner authenticates and confirms each private holding first.
/// This is structural admission, not permission to publish or dispatch.
pub fn client_program_read_infer_slot_replay(
  observation : @publication.RunEvidenceValue,
  records : Array[@publication.RunEvidenceValue],
  bundle : @publication.ModelCaptureBundleRead,
  max_slots : Int32,
  max_slot_wire_units : Int32,
) -> Result[@model.ModelSlotReplayRead, @model.ModelExecutionIssue] {
  @model.read_model_slot_replay(
    observation, records, bundle, max_slots, max_slot_wire_units,
  )
}

///|
/// Imported leaves are observations, not a newly issued proof or grant.
#export_name("clientProgramInferAttemptRecords")
pub fn client_program_infer_attempt_records(
  attempt : @publication.RunEvidenceValue,
  accounting : @publication.RunEvidenceValue,
  outcome : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
) -> @model.ModelAttemptRecords {
  { attempt, accounting, outcome, authority, }
}

///|
/// The installing Store owner authenticates the saved holdings first. Replay
/// verifies the original admitted Run and complete leaf chain per slot.
pub fn client_program_read_verified_infer_slot_replay(
  observation : @publication.RunEvidenceValue,
  records : Array[@publication.RunEvidenceValue],
  bundle : @publication.ModelCaptureBundleRead,
  proofs : Array[@model.ModelAttemptRecords],
  saved : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  max_slots : Int32,
  max_slot_wire_units : Int32,
) -> Result[@model.ModelSlotReplayRead, @model.ModelExecutionIssue] {
  if @publication_host.check_client_compiled_run_definition(saved, definition)
    is Err(_) {
    return Err(@model.OutputIdentity)
  }
  @model.read_verified_model_slot_replay(
    observation,
    records,
    bundle,
    proofs,
    @publication_host.client_compiled_run_admission(saved),
    definition,
    max_slots,
    max_slot_wire_units,
  )
}

///|
#export_name("clientProgramStartRestoredInferSlotReplay")
pub fn client_program_start_restored_infer_slot_replay(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  read : @model.ModelSlotReplayRead,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_slot_replay(
    prepared,
    step,
    sequence_contracts,
    values,
    read,
    @infer_host.standard_limits(),
    graph,
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramReleaseInferSlotReplay")
pub fn client_program_release_infer_slot_replay(
  read : @model.ModelSlotReplayRead,
) -> Bool {
  @model.release_model_slot_replay(read)
}

///|
#export_name("clientProgramInferExecutionRestoring")
pub fn client_program_infer_execution_restoring(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.restoring(active)
}

///|
#export_name("clientProgramReleaseInferCapture")
pub fn client_program_release_infer_capture(
  capture : @model.VerifiedModelCapture,
) -> Bool {
  @model.release_verified_model_capture(capture)
}

///|
#export_name("clientProgramStartInferCaptureExport")
pub fn client_program_start_infer_capture_export(
  capture : @model.VerifiedModelCapture,
  max_bytes : Int32,
  max_work : Int32,
) -> Result[@model.ModelCaptureExport, @model.ModelExecutionIssue] {
  @model.start_model_capture_export(capture, {
    max_bytes,
    max_nodes: 20000,
    max_depth: 100,
    max_chunk_bytes: 65536,
    max_work,
  })
}

///|
#export_name("clientProgramAdvanceInferCaptureExport")
pub fn client_program_advance_infer_capture_export(
  active : @model.ModelCaptureExport,
  quantum : Int32,
) -> Result[(Bool, String, Int64), @model.ModelExecutionIssue] {
  @model.advance_model_capture_export(active, quantum)
}

///|
#export_name("clientProgramInferCaptureExportIdentity")
pub fn client_program_infer_capture_export_identity(
  active : @model.ModelCaptureExport,
) -> String? {
  @model.model_capture_export_identity(active)
}

///|
#export_name("clientProgramInferCaptureExportWireUsage")
pub fn client_program_infer_capture_export_wire_usage(
  active : @model.ModelCaptureExport,
) -> Result[(Int32, Int32, Int32), @model.ModelExecutionIssue] {
  match @model.model_capture_export_wire_usage(active) {
    Some(value) => Ok(value)
    None => Err(@model.OutputIdentity)
  }
}

///|
#export_name("clientProgramCancelInferCaptureExport")
pub fn client_program_cancel_infer_capture_export(
  active : @model.ModelCaptureExport,
) -> Bool {
  @model.cancel_model_capture_export(active)
}

///|
#export_name("clientProgramInferCaptureExportResponsePending")
pub fn client_program_infer_capture_export_response_pending(
  active : @model.ModelCaptureExport,
) -> Bool {
  @model.model_capture_export_response_pending(active)
}

///|
#export_name("clientProgramCleanupInferCaptureExport")
pub fn client_program_cleanup_infer_capture_export(
  active : @model.ModelCaptureExport,
) -> Result[Bool, @model.ModelExecutionIssue] {
  @model.cleanup_model_capture_export(active)
}

///|
/// Start one owned physical operation only after the Host admits model access.
/// Preparation, dispatch and output share the original checked Program owner.
#export_name("clientProgramStartInferExecution")
pub fn client_program_start_infer_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  fixed_request_cid : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start(
    prepared,
    step,
    sequence_contracts,
    values,
    provider,
    fixed_request_cid,
    @infer_host.standard_limits(),
  )
}

///|
#export_name("clientProgramAdvanceInferExecution")
pub fn client_program_advance_infer_execution(
  active : @infer_host.Execution,
  quantum : Int32,
) -> Result[@infer_host.Poll, @infer_host.Issue] {
  @infer_host.advance(active, quantum)
}

///|
#export_name("clientProgramInferExecutionOutput")
pub fn client_program_infer_execution_output(
  value : @infer_host.Poll,
) -> @execution.CompletedOutput? {
  @infer_host.completed(value)
}

///|
#export_name("clientProgramInferExecutionStopped")
pub fn client_program_infer_execution_stopped(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.execution_stopped(active)
}

///|
#export_name("clientProgramInferExecutionPollKind")
pub fn client_program_infer_execution_poll_kind(
  value : @infer_host.Poll,
) -> String {
  @infer_host.poll_kind(value)
}

///|
#export_name("clientProgramInferExecutionPollIssue")
pub fn client_program_infer_execution_poll_issue(
  value : @infer_host.Poll,
) -> @infer_host.Issue? {
  @infer_host.poll_issue(value)
}

///|
#export_name("clientProgramInferExecutionHandoffPending")
pub fn client_program_infer_execution_handoff_pending(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.handoff_pending(active)
}

///|
#export_name("clientProgramInferRequestPreflightPending")
pub fn client_program_infer_request_preflight_pending(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.request_preflight_pending(active)
}

///|
#export_name("clientProgramInferIdentityPending")
pub fn client_program_infer_identity_pending(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.identity_pending(active)
}

///|
#export_name("clientProgramInferExecutionCapture")
pub fn client_program_infer_execution_capture(
  active : @infer_host.Execution,
) -> @model.ModelCaptureBundle? {
  @infer_host.capture(active)
}

///|
#export_name("clientProgramCancelInferExecution")
pub fn client_program_cancel_infer_execution(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.cancel(active)
}

///|
#export_name("clientProgramCleanupInferExecution")
pub fn client_program_cleanup_infer_execution(
  active : @infer_host.Execution,
) -> Result[Bool, @infer_host.Issue] {
  @infer_host.cleanup(active)
}

///|
#export_name("clientProgramAcquireInferOutput")
pub fn client_program_acquire_infer_output(
  active : @infer_host.Execution,
) -> @infer_host.OutputUse? {
  @infer_host.acquire_output(active)
}

///|
#export_name("clientProgramInferOutputUse")
pub fn client_program_infer_output_use(
  value : @infer_host.OutputUse,
) -> @execution.CompletedOutput? {
  @infer_host.output(value)
}

///|
#export_name("clientProgramReleaseInferOutput")
pub fn client_program_release_infer_output(
  value : @infer_host.OutputUse,
) -> Bool {
  @infer_host.release_output(value)
}

///|
/// Admit compiler dependency material under the normal prepared Program.
#export_name("clientProgramReadInferModelExecution")
pub fn client_program_read_infer_model_execution(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  body : String,
  expected_cid : String,
) -> Result[
  @check_environment.ModelExecutionContract,
  @publication_host.ClientInferPlanGraphIssue,
] {
  @publication_host.read_prepared_client_infer_model_execution(
    prepared,
    step,
    @utf8.encode(body),
    expected_cid,
    { max_bytes: 100000, max_nodes: 10000, max_depth: 100, max_members: 10000, },
    1000000,
  )
}

///|
/// Diagnostic reader only. Preserve the original typed issue as the cause;
/// this label is neither an evidence body nor a new public failure category.
#export_name("clientProgramInferModelExecutionIssueKind")
pub fn client_program_infer_model_execution_issue_kind(
  issue : @publication_host.ClientInferPlanGraphIssue,
) -> String {
  match issue {
    @publication_host.Execution(failure) =>
      match failure.kind {
        @check_environment.IdentityMismatch => "identity_mismatch"
        @check_environment.ReferenceMismatch => "reference_mismatch"
        @check_environment.InvalidBody => "invalid_body"
        @check_environment.BodyLimit | @check_environment.WorkLimit => "limit"
        _ => "invalid_execution"
      }
    _ => "unsupported_program"
  }
}

///|
#export_name("clientProgramReadInferModelDependencies")
pub fn client_program_read_infer_model_dependencies(
  execution : @check_environment.ModelExecutionContract,
  prompt : String?,
  retry : String?,
  backoff : String?,
) -> Result[
  @check_environment.SingleAttemptModelDependencies,
  @check_environment.ModelDependencyIssue,
] {
  @check_environment.read_single_attempt_model_dependencies(
    execution,
    prompt.map(value => @utf8.encode(value)),
    retry.map(value => @utf8.encode(value)),
    backoff.map(value => @utf8.encode(value)),
    { max_bytes: 100000, max_nodes: 10000, max_depth: 100, max_members: 10000, },
    1000000,
  )
}

///|
#export_name("clientProgramInferDependencyReferences")
pub fn client_program_infer_dependency_references(
  execution : @check_environment.ModelExecutionContract,
) -> (String, String, String) {
  (
    @check_environment.model_task_prompt_cid(
      @check_environment.model_execution_task(execution),
    ),
    @check_environment.model_execution_retry_cid(execution),
    @check_environment.model_execution_backoff_cid(execution),
  )
}

///|
pub fn client_program_infer_media_dependency_references(
  execution : @check_environment.ModelExecutionContract,
) -> Array[(String, String)] {
  Array::makei(@check_environment.model_execution_media_count(execution), index => {
    @check_environment.model_execution_media_at(execution, index).unwrap()
  })
}

///|
pub fn client_program_read_infer_model_dependencies_with_media(
  execution : @check_environment.ModelExecutionContract,
  prompt : String?,
  retry : String?,
  backoff : String?,
  media : Array[(String, String)],
) -> Result[
  @check_environment.SingleAttemptModelDependencies,
  @check_environment.ModelDependencyIssue,
] {
  @check_environment.read_single_attempt_model_dependencies(
    execution,
    prompt.map(value => @utf8.encode(value)),
    retry.map(value => @utf8.encode(value)),
    backoff.map(value => @utf8.encode(value)),
    { max_bytes: 100000, max_nodes: 10000, max_depth: 100, max_members: 128, },
    1000000,
    media=media.map(entry => (entry.0, @utf8.encode(entry.1))),
  )
}

///|
#export_name("clientProgramInferProviderId")
pub fn client_program_infer_provider_id(
  execution : @check_environment.ModelExecutionContract,
) -> String {
  @check_environment.model_task_connector(
    @check_environment.model_execution_task(execution),
  )
}

///|
#export_name("clientProgramInferModelDependencyIssueKind")
pub fn client_program_infer_model_dependency_issue_kind(
  issue : @check_environment.ModelDependencyIssue,
) -> String {
  match issue {
    @check_environment.Missing(_) => "missing_body"
    @check_environment.UnsupportedPolicy(_) => "unsupported_policy"
    @check_environment.MediaRole(_, _) => "media_role_mismatch"
    @check_environment.Body(_, failure) =>
      match failure.kind {
        @check_environment.IdentityMismatch => "identity_mismatch"
        @check_environment.InvalidBody => "invalid_body"
        @check_environment.BodyLimit | @check_environment.WorkLimit => "limit"
        _ => "invalid_dependency"
      }
  }
}

///|
/// Provider registration supplies the interpretation; common owners bind it
/// to the selected Task and dependencies before Run or physical dispatch.
#export_name("clientProgramAdmitModelProvider")
pub fn client_program_admit_model_provider(
  provider : @model.ModelProvider,
  execution : @check_environment.ModelExecutionContract,
  dependencies : @check_environment.SingleAttemptModelDependencies,
  validate : (String, String, String) -> Bool,
) -> Result[@model.AdmittedModelProvider, @model.ModelProviderAdmissionIssue] {
  @model.admit_model_provider(provider, execution, dependencies, (task, prompt) => {
    let writer = @encode.writer(100000, 10000, 100) catch { _ => return false }
    let emitted = @check_environment.emit_model_prompt_payload(prompt, writer) catch {
      _ => return false
    }
    if !emitted {
      return false
    }
    let wire = @encode.finish(writer) catch { _ => return false }
    let (_, _, task_cid) = @check_environment.model_task_identity(task)
    validate(task_cid, @check_environment.model_task_model_selector(task), wire)
  })
}

///|
#export_name("clientProgramModelProviderAdmissionIssueKind")
pub fn client_program_model_provider_admission_issue_kind(
  issue : @model.ModelProviderAdmissionIssue,
) -> String {
  match issue {
    @model.ForeignDependencies => "foreign_dependencies"
    @model.ForeignProvider => "foreign_provider"
    @model.UnsupportedPrompt => "unsupported_prompt"
  }
}

///|
#export_name("clientProgramAdmittedModelProvider")
pub fn client_program_admitted_model_provider(
  value : @model.AdmittedModelProvider,
  execution : @check_environment.ModelExecutionContract,
) -> @model.ModelProvider? {
  @model.admitted_model_provider_for(value, execution)
}

///|
/// Provider-specific preparation reads admitted originals without dispatch.
#export_name("clientProgramProjectOpenAIChatRequest")
pub fn client_program_project_openai_chat_request(
  provider : @model.AdmittedModelProvider,
  request : @model.ModelRequest,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_frames : Int32,
  max_work : Int32,
) -> Result[
  (String, String, String, String, String, String, String),
  @model.OpenAIChatProjectionIssue,
] {
  @model.project_openai_chat_request(
    provider, request, max_bytes, max_nodes, max_depth, max_frames, max_work,
  )
}

///|
#export_name("clientProgramOpenAIChatProjectionIssueKind")
pub fn client_program_openai_chat_projection_issue_kind(
  issue : @model.OpenAIChatProjectionIssue,
) -> String {
  match issue {
    @model.ForeignRequest => "foreign_request"
    @model.Unsupported => "unsupported"
    @model.Limit => "limit"
  }
}

///|
#export_name("clientProgramAdvanceOpenAIChatProjection")
pub fn client_program_advance_openai_chat_projection(
  cursor : @model.OpenAIChatProjection,
) -> Result[
  (String, String, String, String, String, String, String)?,
  @model.OpenAIChatProjectionIssue,
] {
  @model.advance_openai_chat_projection(cursor)
}

///|
#export_name("clientProgramRetireOpenAIChatProjection")
pub fn client_program_retire_openai_chat_projection(
  cursor : @model.OpenAIChatProjection,
) -> Unit {
  @model.retire_openai_chat_projection(cursor)
}

///|
/// The graph binds references but does not authorize a Run or a model call.
#export_name("clientProgramInferPlanGraph")
pub fn client_program_infer_plan_graph(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  execution : @check_environment.ModelExecutionContract,
  limits_cid : String,
  egress_cid : String,
) -> Result[
  @publication_host.ClientInferPlanGraph,
  @publication_host.ClientInferPlanGraphIssue,
] {
  @publication_host.issue_prepared_client_infer_plan_graph(
    prepared,
    step,
    execution,
    limits_cid,
    egress_cid,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  )
}

///|
#export_name("clientProgramAdmitInferEgress")
pub fn client_program_admit_infer_egress(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  execution : @check_environment.ModelExecutionContract,
  observe : () -> (String, String, Bool, Bool)?,
) -> Result[
  @publication_host.ClientInferEgressAdmission,
  @publication_host.ClientInferEgressIssue,
] {
  @publication_host.admit_prepared_client_infer_egress(
    prepared,
    step,
    execution,
    () => client_infer_egress_observation(observe()),
  )
}

///|
fn client_infer_egress_observation(
  observation : (String, String, Bool, Bool)?,
) -> @publication_host.ClientInferEgressObservation? {
  guard observation is Some((name, region, provider_retention, training_use)) else {
    return None
  }
  let classification = match name {
    "public" => @check_environment.Public
    "internal" => @check_environment.Internal
    "confidential" => @check_environment.Confidential
    "restricted" => @check_environment.Restricted
    "unknown" => @check_environment.Unknown
    _ => return None
  }
  Some({ classification, region, provider_retention, training_use, })
}

///|
#export_name("clientProgramInstalledInferPlanGraph")
pub fn client_program_installed_infer_plan_graph(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  execution : @check_environment.ModelExecutionContract,
) -> Result[
  @publication_host.ClientInferPlanGraph,
  @publication_host.ClientInferPlanGraphIssue,
] {
  @publication_host.issue_installed_client_infer_plan_graph(
    prepared,
    step,
    execution,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  )
}

///|
#export_name("clientProgramModelPrivateHoldingCid")
pub fn client_program_model_private_holding_cid(
  definition : @publication.PublicationContract,
  store : String,
  role : String,
  slot : Int32,
) -> String? {
  @publication.model_private_holding_cid(definition, store, role, slot)
}

///|
#export_name("clientProgramBindInferEgress")
pub fn client_program_bind_infer_egress(
  active : @infer_host.Execution,
  admission : @publication_host.ClientInferEgressAdmission,
) -> Result[Unit, @infer_host.Issue] {
  @infer_host.bind_egress_admission(active, admission)
}

///|
/// Reobserve the original egress admission before authorized credential
/// preparation. The final dispatch gate still checks it independently.
#export_name("clientProgramCheckInferEgressCurrent")
pub fn client_program_check_infer_egress_current(
  admission : @publication_host.ClientInferEgressAdmission,
) -> Result[Unit, @publication_host.ClientInferEgressIssue] {
  @publication_host.check_client_infer_egress_current(admission)
}

///|
#export_name("clientProgramInferEgressIssueKind")
pub fn client_program_infer_egress_issue_kind(
  issue : @publication_host.ClientInferEgressIssue,
) -> String {
  match issue {
    @publication_host.ForeignOwner => "foreign_owner"
    @publication_host.MissingObservation => "missing_observation"
    @publication_host.UnknownClassification => "unknown_classification"
    @publication_host.ClassificationDenied => "classification_denied"
    @publication_host.RegionDenied => "region_denied"
    @publication_host.RetentionDenied => "retention_denied"
    @publication_host.TrainingDenied => "training_denied"
    @publication_host.ChangedObservation => "changed_observation"
    @publication_host.InputPolicyUnavailable => "input_policy_unavailable"
  }
}

///|
#export_name("clientProgramInferPlanGraphWire")
pub fn client_program_infer_plan_graph_wire(
  value : @publication_host.ClientInferPlanGraph,
) -> String {
  @publication_host.client_infer_plan_graph_wire(value)
}

///|
#export_name("clientProgramInferPlanRequestWire")
pub fn client_program_infer_plan_request_wire(
  value : @publication_host.ClientInferPlanGraph,
) -> String {
  @publication_host.client_infer_plan_graph_request_wire(value)
}

///|
pub(all) enum ClientProgramInferMaterialBridgeIssue {
  Manifests(@publication_host.ClientCompilationManifestIssue)
  Material(@publication_host.ClientExecutionMaterialIssue)
}

///|
/// Compile profile/template and Result material under the original owner.
/// This does not issue a runnable Plan or authorize a provider dispatch.
#export_name("clientProgramInferExecutionMaterial")
pub fn client_program_infer_execution_material(
  prepared : @publication_host.PreparedClientProgram,
  graph : @publication_host.ClientInferPlanGraph,
) -> Result[
  @publication_host.ClientExecutionMaterial,
  ClientProgramInferMaterialBridgeIssue,
] {
  let manifests = match
    @publication_host.admit_client_compilation_manifests(
      @check_environment.compiler_grammar_manifest_wire(),
      @check_environment.compiler_barrier_contract_manifest_wire(),
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Manifests(issue))
  }
  @publication_host.issue_prepared_client_infer_execution_material(
    prepared, graph, manifests, 100000, 10000, 100,
  ).map_err(issue => Material(issue))
}

///|
#export_name("clientProgramInferExecutionMaterialWire")
pub fn client_program_infer_execution_material_wire(
  value : @publication_host.ClientExecutionMaterial,
) -> String {
  @publication_host.client_execution_material_wire(value)
}

///|
#export_name("clientProgramInferExecutionMaterialTemplateWire")
pub fn client_program_infer_execution_material_template_wire(
  value : @publication_host.ClientExecutionMaterial,
) -> String {
  @publication_host.client_execution_material_template_wire(value)
}

///|
/// The acquisition compiler uses the same checked pure prefix as execution.
/// This fragment alone is not a runnable Infer Plan.
#export_name("clientProgramInferPrefixFragment")
pub fn client_program_infer_prefix_fragment(
  prepared : @publication_host.PreparedClientProgram,
  task : Int32,
  step : Int32,
) -> Result[
  @publication_host.ClientTaskFragmentNode,
  @publication_host.ClientTaskFragmentIssue,
] {
  @publication_host.issue_prepared_client_infer_prefix_fragment(
    prepared,
    task,
    step,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  )
}

///|
/// Begin normal checked input execution, not a capture assembled by a caller.
#export_name("clientProgramStartInferInput")
pub fn client_program_start_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  installed_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values_body : String,
  step : Int32,
) -> @client_local_host.ClientInferInputExecution? {
  let values : @execution.ValueLimits = {
    max_nodes: 20000,
    max_depth: 100,
    max_text_bytes: 500000,
    max_work: 20000000,
  }
  let execution : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: 100,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: values,
      output_values: values,
    },
    max_work: values.max_work,
    max_frames: 100,
  }
  match
    @client_local_host.start_client_infer_input(
      prepared,
      0,
      step,
      installed_contracts,
      values_body,
      execution,
      {
        max_work: values.max_work,
        max_bytes: values.max_text_bytes,
        max_nodes: values.max_nodes,
        max_depth: values.max_depth,
      },
      {
        max_items: 100,
        max_work: values.max_work,
        max_frames: 100,
        max_workspace_slots: 10000,
        values: {
          max_nodes: values.max_nodes,
          max_depth: values.max_depth,
          max_text_bytes: values.max_text_bytes,
        },
        logical: {
          max_input_rows: 100L,
          max_value_bytes: 10000L,
          max_live_value_bytes: 100000L,
          max_work: values.max_work.to_int64(),
        },
      },
    ) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientProgramAdvanceInferInput")
pub fn client_program_advance_infer_input(
  active : @client_local_host.ClientInferInputExecution,
  quantum : Int32,
) -> Result[
  @client_local_host.ClientInferInputPoll,
  @client_local_host.ClientInferInputIssue,
] {
  @client_local_host.advance_client_infer_input(active, quantum)
}

///|
#export_name("clientProgramInferInputRows")
pub fn client_program_infer_input_rows(
  poll : @client_local_host.ClientInferInputPoll,
) -> @execution.PreparedInferRows? {
  match poll {
    @client_local_host.Complete(rows, ..) => Some(rows)
    _ => None
  }
}

///|
#export_name("clientProgramCancelInferInput")
pub fn client_program_cancel_infer_input(
  active : @client_local_host.ClientInferInputExecution,
) -> Bool {
  @client_local_host.cancel_client_infer_input(active)
}

///|
#export_name("clientProgramCleanupInferInput")
pub fn client_program_cleanup_infer_input(
  active : @client_local_host.ClientInferInputExecution,
) -> Result[Bool, @client_local_host.ClientInferInputIssue] {
  @client_local_host.cleanup_client_infer_input(active)
}

///|
/// Trusted Host registration. A returned response is admitted again against
/// the installed ModelTask; the Program cannot choose the callback.
#export_name("clientProgramInstallModelProvider")
pub fn client_program_install_model_provider(
  provider_id : String,
  invoke : (@model.ModelRequest) -> @model.ModelResponse?,
) -> @model.ModelProvider? {
  match
    @model.install_model_provider(provider_id, request => {
      match invoke(request) {
        Some(response) => Ok(response)
        None => Err(@model.ProviderError)
      }
    }) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
/// Exclusive async registration retains no synchronous fallback callback.
#export_name("clientProgramInstallAsyncModelProvider")
pub fn client_program_install_async_model_provider(
  provider_id : String,
) -> @model.ModelProvider? {
  match @model.install_async_model_provider(provider_id) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientProgramModelRequestInput")
pub fn client_program_model_request_input(
  request : @model.ModelRequest,
  role : String,
) -> String? {
  for (name, value) in request.inputs {
    if role != name {
      continue
    }
    let writer = @encode.writer(65536, 10000, 64) catch { _ => return None }
    @admitted.emit_checked_wire_value(value, writer) catch {
      _ => return None
    }
    return Some(@encode.finish(writer)) catch { _ => None }
  }
  None
}

///|
/// Physical response decoding is bounded and task-typed. Provider metadata
/// is observation, not a contract or execution permit supplied by a Program.
#export_name("clientProgramModelResponse")
pub fn client_program_model_response(
  request : @model.ModelRequest,
  value_body : String,
  provider_model : String,
  provider_request_id : String,
  input_tokens : Int64,
  output_tokens : Int64,
  observed_at : String,
) -> @model.ModelResponse? {
  let source = match
    @source.parse_json(value_body, {
      max_input_bytes: 65536,
      max_nodes: 10000,
      max_depth: 64,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  let cursor = match
    @decode.admit(source, {
      max_nodes: 10000,
      max_depth: 64,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  let checked = match
    @admitted.admit(
      @check_environment.model_task_output(request.task),
      cursor,
      { max_nodes: 10000, max_depth: 64, max_text_bytes: 65536, },
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  Some({
    value: checked.value,
    provider_model,
    provider_request_id,
    input_tokens,
    output_tokens,
    observed_at,
  })
}

///|
#export_name("clientProgramStartModelExecution")
pub fn client_program_start_model_execution(
  rows : @execution.PreparedInferRows,
  provider : @model.ModelProvider,
  fixed_request_cid : String,
) -> Result[@model.ModelExecution, @model.ModelExecutionIssue] {
  @model.start_model_execution(rows, provider, fixed_request_cid, {
    max_items: 100,
    max_work: 10000,
    max_request_bytes: 65536L,
    max_response_bytes: 65536L,
    value_limits: { max_nodes: 10000, max_depth: 64, max_text_bytes: 65536, },
    ledger: {
      planning_work: 10000,
      attempts: 100,
      holdings: 100,
      transfer_bytes: 13107200L,
      retained_bytes: 6553600L,
      execution_bytes: 6553600L,
    },
  })
}

///|
#export_name("clientProgramAdvanceModelExecution")
pub fn client_program_advance_model_execution(
  active : @model.ModelExecution,
  quantum : Int32,
) -> Result[@model.ModelObservation, @model.ModelExecutionIssue] {
  @model.advance_model_execution(active, quantum)
}

///|
#export_name("clientProgramModelCapture")
pub fn client_program_model_capture(
  poll : @model.ModelObservation,
) -> @model.ModelCaptureBundle? {
  match poll {
    @model.Completed(bundle, _, _) => Some(bundle)
    _ => None
  }
}

///|
#export_name("clientProgramModelCaptureJson")
pub fn client_program_model_capture_json(
  bundle : @model.ModelCaptureBundle,
) -> String? {
  @model.model_capture_bundle_json(bundle, 100000, 10000, 64)
}

///|
// A failed observation is terminal even though advancing its session returned
// Ok. Preserve that original issue rather than advancing into Session(Terminal).
#export_name("clientProgramModelExecutionPollIssue")
pub fn client_program_model_execution_poll_issue(
  poll : @model.ModelObservation,
) -> @model.ModelExecutionIssue? {
  match poll {
    @model.Failed(issue, _, _) => Some(issue)
    _ => None
  }
}

///|
// Diagnostic projection only; the typed original remains the failure cause.
#export_name("clientProgramModelExecutionContentIssue")
pub fn client_program_model_execution_content_issue(
  issue : @model.ModelExecutionIssue,
) -> String? {
  match issue {
    @model.Content(reason) => Some(@debug.to_string(reason))
    _ => None
  }
}

///|
// Diagnostic projection only; preserve the original composed execution issue.
#export_name("clientProgramInferExecutionContentIssue")
pub fn client_program_infer_execution_content_issue(
  issue : @infer_host.Issue,
) -> String? {
  match issue {
    @infer_host.Model(reason) =>
      client_program_model_execution_content_issue(reason)
    _ => None
  }
}

///|
#export_name("clientProgramInferInvocationEvidence")
pub fn client_program_infer_invocation_evidence(
  active : @infer_host.Execution,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  @infer_host.invocation_evidence(active, slot)
}

///|
#export_name("clientProgramInferObservationPending")
pub fn client_program_infer_observation_pending(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.sealing_observation(active)
}

///|
#export_name("clientProgramCleanupModelExecution")
pub fn client_program_cleanup_model_execution(
  active : @model.ModelExecution,
) -> Result[Bool, @model.ModelExecutionIssue] {
  @model.cleanup_model_execution(active)
}

///|
#export_name("clientProgramCancelModelExecution")
pub fn client_program_cancel_model_execution(
  active : @model.ModelExecution,
) -> Bool {
  @model.request_model_cancel(active)
}

///|
#export_name("clientProgramReplayModelCapture")
pub fn client_program_replay_model_capture(
  rows : @execution.PreparedInferRows,
  fixed_request_cid : String,
  bundle : @model.ModelCaptureBundle,
) -> Bool {
  @model.replay_model_capture_rows(rows, fixed_request_cid, bundle) is Ok(_)
}

///|
#export_name("clientProgramStartModelOutput")
pub fn client_program_start_model_output(
  input : @client_local_host.ClientInferInputExecution,
  rows : @execution.PreparedInferRows,
  model : @model.ModelExecution,
) -> Result[@model.ModelOutputPreparation, @model.ModelExecutionIssue] {
  guard @client_local_host.client_infer_completion_preparation(input, rows)
    is Some(completion) else {
    return Err(@model.OutputIdentity)
  }
  @model.start_model_output_preparation(
    model,
    completion,
    100,
    {
      max_nodes: 20000,
      max_text_bytes: 500000,
      max_depth: 100,
      max_work: 20000000,
    },
    20000000,
    10000,
  )
}

///|
#export_name("clientProgramAdvanceModelOutput")
pub fn client_program_advance_model_output(
  value : @model.ModelOutputPreparation,
  quantum : Int32,
) -> Result[@execution.AdmittedOutputPoll, @model.ModelExecutionIssue] {
  @model.advance_model_output_preparation(value, quantum)
}

///|
#export_name("clientProgramCompleteModelOutput")
pub fn client_program_complete_model_output(
  value : @model.ModelOutputPreparation,
) -> Result[@execution.CompletedOutput, @model.ModelExecutionIssue] {
  @model.complete_model_output(value)
}

///|
#export_name("clientProgramCancelModelOutput")
pub fn client_program_cancel_model_output(
  value : @model.ModelOutputPreparation,
) -> Bool {
  @model.cancel_model_output_preparation(value)
}

///|
#export_name("clientProgramCleanupModelOutput")
pub fn client_program_cleanup_model_output(
  value : @model.ModelOutputPreparation,
) -> Result[Bool, @model.ModelExecutionIssue] {
  @model.cleanup_model_output_preparation(value)
}

///|
/// An issued Invocation, not an adapter-authored output, owns this export.
#export_name("clientProgramInferPublicationBegin")
pub fn client_program_infer_publication_begin(
  binding : @infer_host.InvocationBinding,
  result : Int32,
) -> Result[@infer_host.ResultPublication, @infer_host.ResultPublicationIssue] {
  @infer_host.start_result_publication(
    binding,
    result,
    client_infer_result_limits(),
  )
}

///|
#export_name("clientProgramInferPublicationSelection")
pub fn client_program_infer_publication_selection(
  value : @infer_host.ResultPublication,
) -> @publication_host.ClientResultTransformation? {
  @infer_host.result_publication_selection(value)
}

///|
#export_name("clientProgramInferPublicationAdvance")
pub fn client_program_infer_publication_advance(
  value : @infer_host.ResultPublication,
  quantum : Int32,
) -> Result[(Bool, Int32), @infer_host.ResultPublicationIssue] {
  @infer_host.advance_result_publication(value, quantum)
}

///|
#export_name("clientProgramInferPublicationFinish")
pub fn client_program_infer_publication_finish(
  value : @infer_host.ResultPublication,
) -> Result[
  @publication_host.PublicationOutputExport,
  @infer_host.ResultPublicationIssue,
] {
  @infer_host.finish_result_publication(value)
}

///|
/// Reuse the standard Store export bridge without reconstructing output rows.
/// The ResultPublication owner retains the underlying export until Store I/O
/// and any cleanup retry have settled.
#export_name("clientProgramInferPublicationStoreExport")
pub fn client_program_infer_publication_store_export(
  value : @infer_host.ResultPublication,
) -> Result[StrategyHostOutputExport, @infer_host.ResultPublicationIssue] {
  @infer_host.finish_result_publication(value).map(core => {
    core,
    managed_import: None,
  })
}

///|
#export_name("clientProgramInferPublicationCancel")
pub fn client_program_infer_publication_cancel(
  value : @infer_host.ResultPublication,
) -> Bool {
  @infer_host.cancel_result_publication(value)
}

///|
#export_name("clientProgramInferPublicationRelease")
pub fn client_program_infer_publication_release(
  value : @infer_host.ResultPublication,
) -> Bool {
  @infer_host.release_result_publication(value)
}

///|
#export_name("clientProgramInferResultName")
pub fn client_program_infer_result_name(
  value : @publication_host.ClientResultTransformation,
) -> String {
  @publication_host.client_result_transformation_name(value)
}

///|
#export_name("clientProgramInferResultTask")
pub fn client_program_infer_result_task(
  value : @publication_host.ClientResultTransformation,
) -> Int32 {
  @publication_host.client_result_transformation_task(value)
}

///|
#export_name("clientProgramInferResultDefinition")
pub fn client_program_infer_result_definition(
  value : @publication_host.ClientResultTransformation,
) -> @publication.PublicationContract {
  @publication_host.client_result_transformation_definition(value)
}

///|
/// Select the existing Result transform under the original Program owner.
/// This is an export, not Run acceptance or a committed Named Result index.
#export_name("clientProgramInferResultExportBegin")
pub fn client_program_infer_result_export_begin(
  prepared : @publication_host.PreparedClientProgram,
  result : Int32,
  output : @execution.CompletedOutput,
) -> Result[
  @publication_host.ClientResultTransformationPreparation,
  @publication_host.ClientResultTransformationIssue,
] {
  let selection = match
    @publication_host.prepare_client_result_transformation(
      prepared, result, 500000, 20000, 100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @publication_host.start_client_result_transformation(
    selection,
    output,
    client_infer_result_limits(),
  )
}

///|
/// Shared installed envelope for both existing component exports and issued
/// Invocation exports. This does not grant permission to commit a Result.
fn client_infer_result_limits() -> @publication_host.PublicationOutputExportLimits {
  let wire : @execution.RowWireLimits = {
    max_columns: 256,
    max_order_work: 20000000,
    max_bytes: 500000,
    max_nodes: 20000,
    max_depth: 100,
  }
  {
    max_result_fields: 256,
    max_result_mapping_work: 20000000,
    max_result_order_work: 20000000,
    max_result_workspace_entries: 10000,
    max_rows: 100,
    values: {
      max_nodes: 20000,
      max_text_bytes: 500000,
      max_depth: 100,
      max_work: 20000000,
    },
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: 256,
      max_bytes: 500000,
      max_nodes: 20000,
      max_depth: 100,
    },
    max_batch_bytes: 500000,
  }
}

///|
#export_name("clientProgramInferResultExportAdvance")
pub fn client_program_infer_result_export_advance(
  value : @publication_host.ClientResultTransformationPreparation,
  quantum : Int32,
) -> Result[(Bool, Int32), @publication_host.ClientResultTransformationIssue] {
  value.advance(quantum)
}

///|
#export_name("clientProgramInferResultExportFinish")
pub fn client_program_infer_result_export_finish(
  value : @publication_host.ClientResultTransformationPreparation,
) -> Result[
  @publication_host.PublicationOutputExport,
  @publication_host.ClientResultTransformationIssue,
] {
  value.finish()
}

///|
#export_name("clientProgramInferResultExportNext")
pub fn client_program_infer_result_export_next(
  value : @publication_host.PublicationOutputExport,
) -> Result[String?, @publication_host.PublicationOutputExportIssue] {
  value.next()
}

///|
#export_name("clientProgramInferResultExportSeal")
pub fn client_program_infer_result_export_seal(
  value : @publication_host.PublicationOutputExport,
) -> Result[String, @publication_host.PublicationOutputExportIssue] {
  value.finish()
}

///|
#export_name("clientProgramInferResultExportClose")
pub fn client_program_infer_result_export_close(
  value : @publication_host.PublicationOutputExport,
) -> Unit {
  value.cancel()
}

///|
#export_name("clientProgramModelProviderBinding")
pub fn client_program_model_provider_binding(
  provider_id : String,
  installation_wire : String,
  configuration_contract_wire : String,
  configuration_wire : String,
) -> Result[@publication.RunEvidenceValue, @publication.RunEvidenceValueIssue] {
  @publication_host.issue_client_model_provider_binding(
    provider_id, installation_wire, configuration_contract_wire, configuration_wire,
  )
}

///|
#export_name("clientProgramRequireInferCallEntry")
pub fn client_program_require_infer_call_entry(
  active : @infer_host.Execution,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.require_model_call_entry(active)
}

///|
#export_name("clientProgramInferPreparedCallSet")
pub fn client_program_infer_prepared_call_set(
  active : @infer_host.Execution,
) -> @model.ModelPreparedCallSet? {
  @infer_host.prepared_call_set(active)
}

///|
#export_name("clientProgramInferPreparedCallCount")
pub fn client_program_infer_prepared_call_count(
  value : @model.ModelPreparedCallSet,
) -> Int32? {
  @model.prepared_model_call_count(value)
}

///|
#export_name("clientProgramInferPreparedCallAt")
pub fn client_program_infer_prepared_call_at(
  value : @model.ModelPreparedCallSet,
  slot : Int32,
) -> @publication.RunEvidenceValue? {
  @model.prepared_model_call_at(value, slot)
}

///|
#export_name("clientProgramInferPreparedInputArtifact")
pub fn client_program_infer_prepared_input_artifact(
  value : @model.ModelPreparedCallSet,
) -> @publication.RunEvidenceValue? {
  @model.prepared_model_input_artifact(value)
}

///|
#export_name("clientProgramInferPreparedRequest")
pub fn client_program_infer_prepared_request(
  value : @model.ModelPreparedCallSet,
  slot : Int32,
) -> @model.ModelRequest? {
  @model.prepared_model_request(value, slot)
}

///|
#export_name("clientProgramInferPreparedPhysicalRequest")
pub fn client_program_infer_prepared_physical_request(
  value : @model.ModelPreparedCallSet,
  slot : Int32,
) -> (@model.ModelRequest, String, String)? {
  @model.prepared_model_physical_request(value, slot).map(pair => {
    (pair.0, pair.1.rendered_input, pair.1.context_manifest)
  })
}

///|
#export_name("clientProgramInferPreparedInput")
pub fn client_program_infer_prepared_input(
  value : @model.ModelPreparedCallSet,
) -> @execution.CompletedOutput? {
  @model.prepared_model_input(value)
}

///|
#export_name("clientProgramInferPreparedIdentities")
pub fn client_program_infer_prepared_identities(
  value : @model.ModelPreparedCallSet,
) -> (String, String, String)? {
  @model.prepared_model_identities(value)
}

///|
#export_name("clientProgramBindInferModelScope")
pub fn client_program_bind_infer_model_scope(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  scope : @publication.RunEvidenceValue,
  provider : @publication.RunEvidenceValue,
  expected : @publication.ModelInvocationBoundary,
) -> Result[
  @publication.BoundModelInvocationScope,
  @infer_host.InvocationBindingIssue,
] {
  @infer_host.bind_model_scope(active, prepared, scope, provider, expected)
}

///|
#export_name("clientProgramIssueScopedInferDispatchAdmission")
pub fn client_program_issue_scoped_infer_dispatch_admission(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  scope : @publication.BoundModelInvocationScope,
  account : AuthorizationAccount,
  principal : String,
  at : String,
  delegated : AuthorizationDecision?,
  observe_account : () -> AuthorizationAccount,
  observe_at : () -> String,
) -> Result[
  @publication_host.ClientInferDispatchAdmission,
  @publication_host.ClientInferDispatchIssue,
] {
  guard account.state is @authorization.Admitted(configuration) else {
    return Err(@publication_host.Authorization(@authorization.Denied))
  }
  @publication_host.issue_client_infer_dispatch_admission(
    compiled,
    definition,
    configuration,
    principal,
    at,
    model_scope=Some(scope),
    delegated_action=match delegated {
      Some(value) => value.action
      None => None
    },
    observe_clock=observe_at,
    observe_current=() => {
      guard observe_account().state is @authorization.Admitted(current) else {
        return Err(@publication_host.Authorization(@authorization.Denied))
      }
      Ok((current, observe_at()))
    },
  )
}

///|
#export_name("clientProgramBindInferModelDispatch")
pub fn client_program_bind_infer_model_dispatch(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  enter : (@model.ModelCallEntry) -> Bool,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_model_dispatch(active, prepared, admission, enter)
}

///|
#export_name("clientProgramInferCallEntryOriginals")
pub fn client_program_infer_call_entry_originals(
  value : @model.ModelCallEntry,
) -> (Int32, String, String, String)? {
  @model.model_call_entry_originals(value)
}

///|
#export_name("clientProgramBindInferModelObservation")
pub fn client_program_bind_infer_model_observation(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  observe : (@model.ModelPhysicalObservation) -> Unit,
) -> Bool {
  @infer_host.bind_model_observation(active, prepared, observe)
}

///|
#export_name("clientProgramInferPhysicalObservationFacts")
pub fn client_program_infer_physical_observation_facts(
  value : @model.ModelPhysicalObservation,
) -> (Int32, String, String, String) {
  @model.model_physical_observation_facts(value)
}

///|
#export_name("clientProgramInferCallEntryCurrent")
pub fn client_program_infer_call_entry_current(
  value : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
) -> Bool {
  @model.model_call_entry_current(value, prepared)
}

///|
#export_name("clientProgramInferCallSettlement")
pub fn client_program_infer_call_settlement(
  active : @infer_host.Execution,
) -> @model.ModelCallSettlement? {
  @infer_host.call_settlement(active)
}

///|
#export_name("clientProgramInferCallSettlementSlot")
pub fn client_program_infer_call_settlement_slot(
  value : @model.ModelCallSettlement,
) -> Int32? {
  @model.model_call_settlement_slot(value)
}

///|
#export_name("clientProgramAcknowledgeInferCallSettlement")
pub fn client_program_acknowledge_infer_call_settlement(
  value : @model.ModelCallSettlement,
) -> Bool {
  @model.acknowledge_model_call_settlement(value)
}

///|
#export_name("clientProgramStartInferCallSettlementExport")
pub fn client_program_start_infer_call_settlement_export(
  value : @model.ModelCallSettlement,
  max_bytes : Int32,
  max_work : Int32,
) -> Result[@model.ModelCaptureExport, @model.ModelExecutionIssue] {
  @model.start_model_call_settlement_export(
    value,
    @model.model_call_settlement_export_limits(max_bytes, max_work),
  )
}

///|
#export_name("clientProgramRestoreInferPreparedCall")
pub fn client_program_restore_infer_prepared_call(
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
  record : @publication.RunEvidenceValue,
  proof : @model.ModelAttemptRecords,
  bundle : @publication.ModelCaptureBundleRead?,
  attachment_admission : @publication.RunEvidenceValue?,
) -> Result[Unit, @model.ModelExecutionIssue] {
  @model.restore_prepared_model_call(
    prepared, slot, record, proof, bundle, attachment_admission,
  )
}

///|
#export_name("clientProgramRestoreInferPreparedUnknown")
pub fn client_program_restore_infer_prepared_unknown(
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
  attempt : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
) -> Result[Unit, @model.ModelExecutionIssue] {
  @model.restore_prepared_model_unknown(prepared, slot, attempt, authority)
}

///|
#export_name("clientProgramInferHasUnknownCalls")
pub fn client_program_infer_has_unknown_calls(
  active : @infer_host.Execution,
) -> Bool {
  @infer_host.unknown_calls(active)
}

///|
#export_name("clientProgramPrepareInferResponseReconciliation")
pub fn client_program_prepare_infer_response_reconciliation(
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
  attempt : @publication.RunEvidenceValue,
  authority : @publication.RunEvidenceValue,
) -> Result[@model.ModelResponseReconciliation, @model.ModelExecutionIssue] {
  @model.prepare_model_response_reconciliation(
    prepared, slot, attempt, authority,
  )
}

///|
#export_name("clientProgramAdoptReconciledInferResponse")
pub fn client_program_adopt_reconciled_infer_response(
  token : @model.ModelResponseReconciliation,
  response : @model.ModelResponse,
) -> Result[Unit, @model.ModelExecutionIssue] {
  @model.adopt_reconciled_model_response(token, response)
}

///|
#export_name("clientProgramInferStoppedAttemptSlot")
pub fn client_program_infer_stopped_attempt_slot(
  active : @infer_host.Execution,
  index : Int32,
) -> Int32? {
  @infer_host.stopped_attempt_slot(active, index)
}

///|
#export_name("clientProgramModelScopedPrivateHoldingCid")
pub fn client_program_model_scoped_private_holding_cid(
  definition : @publication.PublicationContract,
  store : String,
  scope : String,
  slot : String,
  attempt : String,
  index : Int32,
  phase : String,
  role : String,
) -> String? {
  @publication.model_scoped_private_holding_cid(
    definition, store, scope, slot, attempt, index, phase, role,
  )
}

///|
#export_name("clientProgramInferPlanBoundary")
pub fn client_program_infer_plan_boundary(
  value : @publication_host.ClientInferPlanGraph,
) -> (Int32, Int32, Int32, String) {
  @publication_host.client_infer_plan_boundary(value)
}

///|
#export_name("clientProgramInferPlanProgramCid")
pub fn client_program_infer_plan_program_cid(
  value : @publication_host.ClientInferPlanGraph,
) -> String {
  @publication_host.client_infer_plan_program_cid(value)
}

///|
#export_name("clientProgramInferPlanParametersCid")
pub fn client_program_infer_plan_parameters_cid(
  value : @publication_host.ClientInferPlanGraph,
) -> String {
  @publication_host.client_infer_plan_parameters_cid(value)
}

///|
#export_name("clientProgramInferCallScopeUnitId")
pub fn client_program_infer_call_scope_unit_id(
  active : @infer_host.Execution,
) -> String? {
  match @infer_host.call_scope(active) {
    Some(scope) => @publication_host.client_infer_call_scope_unit_id(scope)
    None => None
  }
}

///|
#export_name("clientProgramInferCallScopeSnapshot")
pub fn client_program_infer_call_scope_snapshot(
  active : @infer_host.Execution,
) -> Result[String, @publication_host.ClientInferCallScopeIssue] {
  @infer_host.call_scope_snapshot(active)
}

///|
#export_name("clientProgramExportInferPreparedInput")
pub fn client_program_export_infer_prepared_input(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  binding : String,
) -> Result[
  @client_local_host.ClientInferRetainedInputExport,
  @client_local_host.ClientInferRetainedInputIssue,
] {
  @infer_host.export_prepared_input(active, prepared, binding)
}

///|
#export_name("clientProgramInferPreparedInputExportMatches")
pub fn client_program_infer_prepared_input_export_matches(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  exported : @client_local_host.ClientInferRetainedInputExport,
) -> Bool {
  @infer_host.prepared_input_export_matches(active, prepared, exported)
}

///|
#export_name("clientProgramInferPreparedInputExportDescriptor")
pub fn client_program_infer_prepared_input_export_descriptor(
  value : @client_local_host.ClientInferRetainedInputExport,
) -> String {
  @client_local_host.client_infer_retained_input_export_descriptor(value)
}

///|
#export_name("clientProgramInferPreparedInputExportRows")
pub fn client_program_infer_prepared_input_export_rows(
  value : @client_local_host.ClientInferRetainedInputExport,
) -> FixedArray[String] {
  @client_local_host.client_infer_retained_input_export_rows_fixed(value)
}

///|
#export_name("clientProgramReadSavedInferInputScope")
pub fn client_program_read_saved_infer_input_scope(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  snapshot_wire : String,
  authority_scope_cid : String,
  custody_available : () -> Bool,
) -> Result[
  @publication_host.ClientInferSavedCallScope,
  @publication_host.ClientInferCallScopeIssue,
] {
  @infer_host.read_saved_input_scope(
    compiled, definition, prepared, step, graph, snapshot_wire, authority_scope_cid,
    custody_available,
  )
}

///|
#export_name("clientProgramStartRestoredInferInput")
pub fn client_program_start_restored_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  step : Int32,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  binding : String,
  descriptor : String,
  rows : FixedArray[String],
  custody : () -> Bool,
  saved_scope : @publication_host.ClientInferSavedCallScope,
  fragment : String,
  ordered : String,
  reference_issuer : @admitted.ReferenceIssuer?,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_input_rows(
    prepared,
    step,
    sequence_contracts,
    values,
    provider,
    graph,
    binding,
    binding,
    descriptor,
    rows,
    custody,
    @infer_host.standard_limits(),
    saved_scope=Some(saved_scope),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
    reference_issuer?,
  )
}

///|
pub fn client_program_restrict_infer_send_slots(
  active : @infer_host.Execution,
  eligible : Array[Bool],
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.restrict_model_send_slots(active, eligible)
}

///|
#export_name("clientProgramStartRestoredGeneratedInferInput")
pub fn client_program_start_restored_generated_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  binding : String,
  descriptor : String,
  rows : FixedArray[String],
  custody : () -> Bool,
  fragment : String,
  ordered : String,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_generated_input_rows(
    prepared,
    compiled,
    definition,
    generation,
    graph,
    sequence_contracts,
    values,
    provider,
    binding,
    binding,
    descriptor,
    rows,
    custody,
    @infer_host.standard_limits(),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
  )
}

///|
#export_name("clientProgramStartOriginalRestoredGeneratedInferInput")
pub fn client_program_start_original_restored_generated_infer_input(
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  sequence_contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  provider : @model.ModelProvider,
  binding : String,
  descriptor : String,
  rows : FixedArray[String],
  custody : () -> Bool,
  fragment : String,
  ordered : String,
  consumer : @publication_host.ClientModelReadConsumer,
  read_retained_bytes : Int64,
  read_execution_bytes : Int64,
  model_retained_bytes : Int64,
  model_execution_bytes : Int64,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_generated_input_rows(
    prepared,
    compiled,
    definition,
    generation,
    graph,
    sequence_contracts,
    values,
    provider,
    binding,
    binding,
    descriptor,
    rows,
    custody,
    @infer_host.standard_limits(),
    fragment_body=Some(fragment),
    ordered_body=Some(ordered),
    original=Some(
      (
        consumer, read_retained_bytes, read_execution_bytes, model_retained_bytes,
        model_execution_bytes,
      ),
    ),
  )
}

///|
pub fn client_program_start_restored_generated_infer_inputs(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @publication_host.ClientSerializationGeneration,
  graph : @publication_host.ClientInferPlanGraph,
  inputs : Array[@local.ManagedProviderInput],
  provider : @model.ModelProvider,
  binding : String,
  descriptor : String,
  custody : () -> Bool,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_generated_inputs(
    compiled,
    definition,
    generation,
    graph,
    inputs,
    provider,
    binding,
    descriptor,
    custody,
    @infer_host.standard_limits(),
  )
}

///|
#export_name("clientProgramReadSavedComposedInferInputScope")
pub fn client_program_read_saved_composed_infer_input_scope(
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  snapshot_wire : String,
  authority_scope_cid : String,
  custody_available : () -> Bool,
) -> Result[
  @publication_host.ClientInferSavedCallScope,
  @publication_host.ClientInferCallScopeIssue,
] {
  @publication_host.read_client_infer_saved_call_scope(
    compiled, definition, occurrence, graph, snapshot_wire, authority_scope_cid,
    custody_available,
  )
}

///|
#export_name("clientProgramStartRestoredComposedInferInput")
pub fn client_program_start_restored_composed_infer_input(
  occurrence : @publication_host.ClientInferOccurrence,
  graph : @publication_host.ClientInferPlanGraph,
  prefix : @execution.GeneratedSequence,
  provider : @model.ModelProvider,
  binding : String,
  descriptor : String,
  rows : FixedArray[String],
  custody : () -> Bool,
  saved_scope : @publication_host.ClientInferSavedCallScope,
  reference_issuer : @admitted.ReferenceIssuer?,
  root_ledger : @resources.Ledger?,
  suffix : @execution.GeneratedSequence?,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  @infer_host.start_restored_composed_input_rows(
    occurrence,
    graph,
    prefix,
    provider,
    binding,
    binding,
    descriptor,
    rows,
    custody,
    @infer_host.standard_limits(),
    saved_scope=Some(saved_scope),
    reference_issuer?,
    root=root_ledger.map(ledger => (suffix, ledger)),
  )
}

///|
#export_name("clientProgramInferCleanupProgress")
pub fn client_program_infer_cleanup_progress(
  active : @infer_host.Execution,
) -> Int32 {
  @infer_host.model_cleanup_progress(active)
}

///|
#export_name("clientProgramPrepareOriginalInferUsage")
pub fn client_program_prepare_original_infer_usage(
  active : @infer_host.Execution,
  capacity : @model.OriginalModelPublicationCapacity,
  capture : @model.VerifiedModelCapture,
  retained_prefix : Int64,
  execution_prefix : Int64,
) -> Result[(Int64, Int64), @infer_host.Issue] {
  @infer_host.prepare_original_infer_capture_usage(
    active, capacity, capture, retained_prefix, execution_prefix,
  )
}

///|
#export_name("clientProgramModelMediaPhysicalRequestPlan")
pub fn client_program_model_media_physical_request_plan__js(
  js_arg_0 : @model.ModelRequest,
  js_arg_1 : Int64,
  js_arg_2 : Int64,
  js_arg_3 : Int64,
  js_arg_4 : Int64,
  js_arg_5 : FixedArray[@model.ModelContentAdmission],
  js_arg_6 : () -> @model.ModelResponse?,
) -> Result[@model.ModelPhysicalRequestPlan, @model.ModelExecutionIssue] {
  let js_boundary_export_result = client_program_model_media_physical_request_plan(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramStartGeneratedInferInputs")
pub fn client_program_start_generated_infer_inputs__js(
  js_arg_0 : @publication_host.ClientCompiledRun,
  js_arg_1 : @publication_host.ClientSerializationGeneration,
  js_arg_2 : @publication_host.ClientInferPlanGraph,
  js_arg_3 : FixedArray[@local.ManagedProviderInput],
  js_arg_4 : @model.ModelProvider,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  let js_boundary_export_result = client_program_start_generated_infer_inputs(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramStartOriginalGeneratedInferInputs")
pub fn client_program_start_original_generated_infer_inputs__js(
  js_arg_0 : @publication_host.ClientCompiledRun,
  js_arg_1 : @publication_host.ClientSerializationGeneration,
  js_arg_2 : @publication_host.ClientInferPlanGraph,
  js_arg_3 : FixedArray[@local.ManagedProviderInput],
  js_arg_4 : @model.ModelProvider,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication_host.ClientModelReadConsumer,
  js_arg_7 : Int64,
  js_arg_8 : Int64,
  js_arg_9 : Int64,
  js_arg_10 : Int64,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  let js_boundary_export_result = client_program_start_original_generated_infer_inputs(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramStartInferObservationVerification")
pub fn client_program_start_infer_observation_verification__js(
  js_arg_0 : @model.VerifiedModelCapture,
  js_arg_1 : @publication.RunEvidenceValue,
  js_arg_2 : FixedArray[@publication.RunEvidenceValue],
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
) -> Result[@model.ModelObservationVerification, @model.ModelExecutionIssue] {
  let js_boundary_export_result = client_program_start_infer_observation_verification(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    js_arg_3,
    js_arg_4,
    js_arg_5,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramReadInferSlotReplay")
pub fn client_program_read_infer_slot_replay__js(
  js_arg_0 : @publication.RunEvidenceValue,
  js_arg_1 : FixedArray[@publication.RunEvidenceValue],
  js_arg_2 : @publication.ModelCaptureBundleRead,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
) -> Result[@model.ModelSlotReplayRead, @model.ModelExecutionIssue] {
  let js_boundary_export_result = client_program_read_infer_slot_replay(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
    js_arg_4,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramReadVerifiedInferSlotReplay")
pub fn client_program_read_verified_infer_slot_replay__js(
  js_arg_0 : @publication.RunEvidenceValue,
  js_arg_1 : FixedArray[@publication.RunEvidenceValue],
  js_arg_2 : @publication.ModelCaptureBundleRead,
  js_arg_3 : FixedArray[@model.ModelAttemptRecords],
  js_arg_4 : @publication_host.ClientCompiledRun,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
) -> Result[@model.ModelSlotReplayRead, @model.ModelExecutionIssue] {
  let js_boundary_export_result = client_program_read_verified_infer_slot_replay(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInferMediaDependencyReferences")
pub fn client_program_infer_media_dependency_references__js(
  js_arg_0 : @check_environment.ModelExecutionContract,
) -> FixedArray[(String, String)] {
  let js_boundary_export_result = client_program_infer_media_dependency_references(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramReadInferModelDependenciesWithMedia")
pub fn client_program_read_infer_model_dependencies_with_media__js(
  js_arg_0 : @check_environment.ModelExecutionContract,
  js_arg_1 : String?,
  js_arg_2 : String?,
  js_arg_3 : String?,
  js_arg_4 : FixedArray[(String, String)],
) -> Result[
  @check_environment.SingleAttemptModelDependencies,
  @check_environment.ModelDependencyIssue,
] {
  let js_boundary_export_result = client_program_read_infer_model_dependencies_with_media(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramRestrictInferSendSlots")
pub fn client_program_restrict_infer_send_slots__js(
  js_arg_0 : @infer_host.Execution,
  js_arg_1 : FixedArray[Bool],
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  let js_boundary_export_result = client_program_restrict_infer_send_slots(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramStartRestoredGeneratedInferInputs")
pub fn client_program_start_restored_generated_infer_inputs__js(
  js_arg_0 : @publication_host.ClientCompiledRun,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : @publication_host.ClientSerializationGeneration,
  js_arg_3 : @publication_host.ClientInferPlanGraph,
  js_arg_4 : FixedArray[@local.ManagedProviderInput],
  js_arg_5 : @model.ModelProvider,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : () -> Bool,
) -> Result[@infer_host.Execution, @infer_host.Issue] {
  let js_boundary_export_result = client_program_start_restored_generated_infer_inputs(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    Array::from_fixed_array(js_arg_4),
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}
