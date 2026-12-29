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
