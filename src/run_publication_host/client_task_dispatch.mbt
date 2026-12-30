///|
pub(all) enum ClientTaskDispatchIssue {
  Binding(ClientTaskRunBindingIssue)
  Fragment(ClientTaskFragmentIssue)
  ForeignRequest
  UnsupportedTask
  InvalidInputBinding
  Protocol(@remote.DispatchIssue)
}

///|
pub struct ClientAcquisitionTaskInput {
  binding : @remote.RemoteInputBinding
  stage : Int32
  source_index : Int32
  source_ref : String
  source_contract_cid : String
}

///|
/// Project one checked task's logical input before physical Site selection.
/// A Source binding contains only the checked Source identity. Paths, tables
/// and connection credentials remain trusted Site configuration.
pub fn prepare_client_task_input_binding(
  prepared : PreparedClientProgram,
  task : Int32,
) -> Result[@remote.RemoteInputBinding, ClientTaskDispatchIssue] {
  let graph = prepared_client_graph(prepared)
  if task < 0 || task >= @strategy.graph_task_count(graph) {
    return Err(UnsupportedTask)
  }
  if task < prepared_client_captured_prefix_count(prepared) {
    return prepare_client_acquisition_task_input(prepared, task).map(input => {
      input.binding
    })
  }
  if @strategy.graph_task_input_count(graph, task) != Some(0) {
    return Err(UnsupportedTask)
  }
  @remote.prepare_remote_input_binding("{}", 8192).map_err(issue => {
    Protocol(issue)
  })
}

///|
/// Keep the Source coordinates, identity, and dispatch bytes from the same
/// checked acquisition. The Site uses these coordinates for its physical read.
pub fn prepare_client_acquisition_task_input(
  prepared : PreparedClientProgram,
  task : Int32,
) -> Result[ClientAcquisitionTaskInput, ClientTaskDispatchIssue] {
  guard task >= 0 &&
    task < prepared_client_captured_prefix_count(prepared) &&
    select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    client_direct_acquisition_task_coordinates(occurrences, task)
    is Some((stage, source_index)) &&
    prepared_client_source_evidence_facts(prepared, stage, source_index)
    is Some(facts) else {
    return Err(UnsupportedTask)
  }
  let fields = @planning.query_source_evidence_fact_values(facts)
  let writer = @encode.writer(8192, 3, 1) catch {
    _ => return Err(InvalidInputBinding)
  }
  let body = try {
    @encode.begin_object(writer)
    @encode.key(writer, "source_contract_cid")
    @encode.string_value(writer, fields[1])
    @encode.key(writer, "source_ref")
    @encode.string_value(writer, fields[0])
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(InvalidInputBinding)
  }
  match @remote.prepare_remote_input_binding(body, 8192) {
    Ok(binding) =>
      Ok({
        binding,
        stage,
        source_index,
        source_ref: fields[0],
        source_contract_cid: fields[1],
      })
    Err(issue) => Err(Protocol(issue))
  }
}

///|
/// Derive the exact task key and input from the original checked Run. This
/// issues no execution authority and performs no I/O: the existing durable
/// Coordinator must atomically retain the full envelope before any send.
pub fn prepare_client_task_dispatch(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  source~ : ClientSourcePreparation? = None,
) -> Result[@remote.DispatchRequest, ClientTaskDispatchIssue] {
  client_task_dispatch_with_input(
    prepared,
    compilation,
    admission,
    definition,
    request,
    task,
    task_attempt,
    dispatch_id,
    selected,
    () => prepare_client_task_input_binding(prepared, task),
    source,
  )
}

///|
fn client_task_dispatch_with_input(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  load_input : () -> Result[@remote.RemoteInputBinding, ClientTaskDispatchIssue],
  source : ClientSourcePreparation?,
) -> Result[@remote.DispatchRequest, ClientTaskDispatchIssue] {
  let binding = match
    bind_client_task_run(prepared, compilation, admission, definition) {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  let identity = prepared_client_identity(prepared)
  if client_request_program_cid(request) != identity.program_definition_cid ||
    client_request_parameters_cid(request) != identity.parameter_values_cid ||
    !client_task_dispatch_source_request_matches(prepared, request, source) {
    return Err(ForeignRequest)
  }
  build_client_task_dispatch(
    prepared, compilation, binding, request, task, task_attempt, dispatch_id, selected,
    load_input,
  ).map(dispatch => dispatch.0)
}

///|
fn build_client_task_dispatch(
  prepared : PreparedClientProgram,
  compilation : ClientTaskCompilation,
  run : ClientTaskRunBinding,
  request : ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  load_input : () -> Result[@remote.RemoteInputBinding, ClientTaskDispatchIssue],
) -> Result[
  (@remote.DispatchRequest, @remote.RemoteInputBinding),
  ClientTaskDispatchIssue,
] {
  if client_task_compilation_infer(compilation) is Some(_) {
    return Err(UnsupportedTask)
  }
  let input = match load_input() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let fragment = match
    issue_prepared_client_task_fragment(
      prepared,
      task,
      client_standard_values_sequence_limits(),
      1000000,
      100000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Fragment(issue))
  }
  build_original_task_dispatch(
    run, request, fragment, task_attempt, dispatch_id, selected, input,
  ).map(dispatch => (dispatch, input))
}

///|
fn build_original_task_dispatch(
  run : ClientTaskRunBinding,
  request : ClientRequestIdentity,
  fragment : ClientTaskFragmentNode,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
  input : @remote.RemoteInputBinding,
) -> Result[@remote.DispatchRequest, ClientTaskDispatchIssue] {
  @remote.prepare_dispatch_request(
    client_request_authority_scope_cid(request),
    client_task_run_binding_definition_cid(run),
    client_task_fragment_node_id(fragment),
    task_attempt,
    dispatch_id,
    selected.site_key,
    selected.site_generation,
    selected.runtime_bundle_cid,
    selected.connector_registration,
    selected.connector_revision,
    selected.strategy_revision,
    @remote.remote_input_binding_cid(input),
    selected.obligations_cid,
    selected.budget_cid,
    selected.evidence_issuer_capability_cid,
    selected.grant_cid,
  ).map_err(issue => Protocol(issue))
}

///|
/// A non-sentinel input is accepted only from its original opaque Source
/// preparation and the same nominal checked computation. The independently
/// retained request must match the request reconstructed by that Owner.
fn client_task_dispatch_source_request_matches(
  prepared : PreparedClientProgram,
  request : ClientRequestIdentity,
  source : ClientSourcePreparation?,
) -> Bool {
  match source {
    None =>
      client_request_input_cid(request) == source_free_caller_input_intent_cid()
    Some(original) => {
      guard original.preparation is Pure(current) else { return false }
      if !physical_equal(current, prepared) {
        return false
      }
      match
        client_source_computation_request(
          original,
          client_request_authority_scope_cid(request),
          client_request_caller_id(request),
        ) {
        Ok(expected) =>
          client_request_identity_relation(expected, request) == SameRequest
        Err(_) => false
      }
    }
  }
}
