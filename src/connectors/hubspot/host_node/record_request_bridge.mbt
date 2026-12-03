///|
/// Keep typed selectors and body documents in this provider runtime. These
/// exports prepare DATA only; the Host's original nominal claim authorizes I/O.
#export_name("hubspotPrepareRecordTarget")
pub fn hubspot_prepare_record_target(
  catalog : @catalog.PropertyCatalog,
  key : String,
  bytes : Bytes,
  max_input_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
  max_name_bytes : Int32,
  max_value_nodes : Int32,
  max_value_text_bytes : Int32,
  max_comparison_work : Int32,
  max_output_bytes : Int32,
  max_output_nodes : Int32,
  max_output_depth : Int32,
) -> Result[@catalog.RecordTarget, @catalog.RecordRequestIssue] {
  @catalog.prepare_record_target(catalog, key, bytes, {
    max_input_bytes,
    max_nodes,
    max_depth,
    max_fields,
    max_name_bytes,
    max_value_nodes,
    max_value_text_bytes,
    max_comparison_work,
    max_output_bytes,
    max_output_nodes,
    max_output_depth,
  })
}

///|
#export_name("hubspotCreateRecordWriteInput")
pub fn hubspot_create_record_write_input(
  body : @catalog.WriteBody,
  trace_id : String,
) -> @catalog.RecordWriteInput {
  { body, target: None, trace_id, }
}

///|
#export_name("hubspotTargetedRecordWriteInput")
pub fn hubspot_targeted_record_write_input(
  body : @catalog.WriteBody,
  target : @catalog.RecordTarget,
  trace_id : String,
) -> @catalog.RecordWriteInput {
  { body, target: Some(target), trace_id, }
}

///|
pub fn hubspot_prepare_record_batch(
  catalog : @catalog.PropertyCatalog,
  kind : Int32,
  key : String,
  inputs : Array[@catalog.RecordWriteInput],
  max_rows : Int32,
  max_properties : Int32,
  max_trace_bytes : Int32,
  max_body_bytes : Int32,
  max_body_nodes : Int32,
  max_body_depth : Int32,
) -> Result[@catalog.RecordBatchRequest, @catalog.RecordRequestIssue] {
  let operation = match (kind, key) {
    (0, "") => @catalog.Create
    (1, "id") => @catalog.Update
    (2, key) if !key.is_empty() && key != "id" => @catalog.Upsert(key)
    _ => return Err(@catalog.ForeignTargetKey)
  }
  @catalog.prepare_record_batch_request(catalog, operation, inputs, {
    max_rows,
    max_properties,
    max_trace_bytes,
    max_body_bytes,
    max_body_nodes,
    max_body_depth,
  })
}

///|
#export_name("hubspotRecordBatchBody")
pub fn hubspot_record_batch_body(
  request : @catalog.RecordBatchRequest,
) -> String {
  @catalog.record_batch_request_body(request)
}

///|
#export_name("hubspotRecordBatchObjectType")
pub fn hubspot_record_batch_object_type(
  request : @catalog.RecordBatchRequest,
) -> String {
  @catalog.record_batch_request_object_type(request)
}

///|
#export_name("hubspotRecordBatchEndpoint")
pub fn hubspot_record_batch_endpoint(
  request : @catalog.RecordBatchRequest,
) -> String {
  match request.operation {
    Create => "create"
    Update => "update"
    Upsert(_) => "upsert"
  }
}

///|
#export_name("hubspotRecordBatchCount")
pub fn hubspot_record_batch_count(
  request : @catalog.RecordBatchRequest,
) -> Int32 {
  @catalog.record_batch_request_count(request)
}

///|
#export_name("hubspotRecheckRecordBatch")
pub fn hubspot_recheck_record_batch(
  request : @catalog.RecordBatchRequest,
  current : @catalog.PropertyCatalog,
  max_properties : Int32,
) -> Result[Unit, @catalog.PropertyIssue] {
  @catalog.recheck_record_batch_request(request, current, max_properties)
}

///|
#export_name("hubspotPrepareRecordBatch")
pub fn hubspot_prepare_record_batch__js(
  js_arg_0 : @catalog.PropertyCatalog,
  js_arg_1 : Int32,
  js_arg_2 : String,
  js_arg_3 : FixedArray[@catalog.RecordWriteInput],
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> Result[@catalog.RecordBatchRequest, @catalog.RecordRequestIssue] {
  let js_boundary_export_result = hubspot_prepare_record_batch(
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
  )
  js_boundary_export_result
}
