///|
#export_name("hubspotProjectRecordWriteSuccess")
pub fn hubspot_project_record_write_success(
  request : @catalog.RecordBatchRequest,
  status : Int32,
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
) -> Result[@catalog.RecordWriteResponse, @catalog.RecordWriteResponseIssue] {
  @catalog.project_record_write_success(
    request, status, bytes, max_bytes, max_nodes, max_depth, max_rows,
  )
}

///|
pub fn hubspot_record_write_response_rows(
  response : @catalog.RecordWriteResponse,
) -> Array[Array[String]] {
  let rows = []
  for index in 0..<@catalog.record_write_response_count(response) {
    let row = @catalog.record_write_response_result(response, index).unwrap()
    rows.push([row.id, if row.created { "created" } else { "updated" }])
  }
  rows
}

///|
#export_name("hubspotRecordWriteResponseSha256")
pub fn hubspot_record_write_response_sha256(
  response : @catalog.RecordWriteResponse,
) -> String {
  response.response_sha256
}

///|
#export_name("hubspotRecordWriteResponseRows")
pub fn hubspot_record_write_response_rows__js(
  js_arg_0 : @catalog.RecordWriteResponse,
) -> FixedArray[FixedArray[String]] {
  let js_boundary_export_result = hubspot_record_write_response_rows(js_arg_0)
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}
