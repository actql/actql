///|
/// Resolve the original checked consumer edge. This value grants neither
/// execution nor access to retained material; producer evidence and Transfer
/// custody must still be admitted by their existing owners.
#export_name("clientValuesHostRetainedInputEdge")
pub fn client_values_host_retained_input_edge(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  consumer_task : Int32,
  input_index : Int32,
) -> Result[@host.ClientRetainedInputEdge, @host.ClientRetainedInputIssue] {
  @host.prepare_client_retained_input_edge(
    prepared, compilation, admission, definition, consumer_task, input_index,
  )
}

///|
pub fn client_values_host_retained_input_edge_facts(
  edge : @host.ClientRetainedInputEdge,
) -> Array[String] {
  let facts = @host.client_retained_input_edge_projection(edge)
  facts.push(@host.client_retained_input_edge_schema_cid(edge))
  facts
}

///|
pub fn client_values_host_retained_input_producer(
  edge : @host.ClientRetainedInputEdge,
  read_current : () -> Array[String],
) -> Result[@host.ClientRetainedInputProducer, @host.ClientRetainedInputIssue] {
  @host.prepare_client_retained_input_producer_from_coordinator(edge, () => {
    match read_current() {
      [authority, wire] => Some((authority, wire))
      _ => None
    }
  })
}

///|
#export_name("clientValuesHostRetainedInputProducerAvailable")
pub fn client_values_host_retained_input_producer_available(
  producer : @host.ClientRetainedInputProducer,
) -> Bool {
  @host.client_retained_input_producer_available(producer)
}

///|
/// Canonical evidence projection is not material access or execution authority.
pub fn client_values_host_retained_input_producer_facts(
  producer : @host.ClientRetainedInputProducer,
) -> Result[Array[String], @remote.DispatchIssue] {
  let request = @host.client_retained_input_producer_dispatch(producer)
  let evidence = @host.client_retained_input_producer_evidence(producer)
  let subject = @host.client_retained_input_producer_subject(producer)
  let request_wire = match @remote.dispatch_request_json(request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let evidence_wire = match @remote.remote_execution_evidence_json(evidence) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let subject_wire = match @remote.remote_managed_output_subject_json(subject) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok([
    @remote.dispatch_request_identity(request),
    request_wire,
    @remote.remote_execution_evidence_cid(evidence),
    evidence_wire,
    @remote.remote_managed_output_subject_cid(subject),
    subject_wire,
  ])
}

///|
#export_name("clientValuesHostRetainedInputEdgeFacts")
pub fn client_values_host_retained_input_edge_facts__js(
  js_arg_0 : @host.ClientRetainedInputEdge,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_retained_input_edge_facts(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostRetainedInputProducer")
pub fn client_values_host_retained_input_producer__js(
  js_arg_0 : @host.ClientRetainedInputEdge,
  js_arg_1 : () -> FixedArray[String],
) -> Result[@host.ClientRetainedInputProducer, @host.ClientRetainedInputIssue] {
  let js_boundary_export_result = client_values_host_retained_input_producer(
    js_arg_0,
    {
      let js_boundary_callback_0 = js_arg_1
      let js_boundary_callback_wrapper_1 = fn() -> Array[String] {
        let js_boundary_returned_2 = js_boundary_callback_0()
        Array::from_fixed_array(js_boundary_returned_2)
      }
      js_boundary_callback_wrapper_1
    },
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostRetainedInputProducerFacts")
pub fn client_values_host_retained_input_producer_facts__js(
  js_arg_0 : @host.ClientRetainedInputProducer,
) -> Result[FixedArray[String], @remote.DispatchIssue] {
  let js_boundary_export_result = client_values_host_retained_input_producer_facts(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
