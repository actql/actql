// Typed projections of the same portable Sheets provider's original handles.

///|
#export_name("sheetsClearCommandJson")
pub fn sheets_clear_command_json(
  connector_id : String,
  columns : String,
  range : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_command_json(connector_id, columns, range, {
    max_bytes,
    max_nodes,
    max_depth,
    max_cells,
  })
}

///|
#export_name("sheetsClearBinding")
pub fn sheets_clear_binding(
  configuration : String,
  command_cid : String,
  binding_cid : String,
  target : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[@catalog.ClearRangeBinding, @catalog.RangeFailure] {
  @catalog.admit_clear_range_binding(
    configuration,
    command_cid,
    binding_cid,
    target,
    { max_bytes, max_nodes, max_depth, max_cells, },
  )
}

///|
#export_name("sheetsClearPrepare")
pub fn sheets_clear_prepare(
  binding : @catalog.ClearRangeBinding,
  value : String,
  target : String,
  marker : String,
) -> Result[@catalog.ClearRangeRequest, @catalog.RangeFailure] {
  @catalog.prepare_clear_range_request(binding, value, target, marker)
}

///|
#export_name("sheetsClearTargetMatches")
pub fn sheets_clear_target_matches(
  binding : @catalog.ClearRangeBinding,
  target : String,
) -> Bool {
  @catalog.clear_range_target_matches(binding, target)
}

///|
#export_name("sheetsClearRequestJson")
pub fn sheets_clear_request_json(
  binding : @catalog.ClearRangeBinding,
  request : @catalog.ClearRangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_range_request_json(binding, request)
}

///|
#export_name("sheetsClearRequestCid")
pub fn sheets_clear_request_cid(
  binding : @catalog.ClearRangeBinding,
  request : @catalog.ClearRangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_range_request_identity(binding, request)
}

///|
#export_name("sheetsClearRequestBody")
pub fn sheets_clear_request_body(
  binding : @catalog.ClearRangeBinding,
  request : @catalog.ClearRangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_range_request_body(binding, request)
}

///|
#export_name("sheetsClearOutcomeJson")
pub fn sheets_clear_outcome_json(
  binding : @catalog.ClearRangeBinding,
  request : @catalog.ClearRangeRequest,
  status : Int32,
  body : Bytes,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_range_request_outcome(binding, request, status, body).map(outcome => {
    let value : Json = match outcome {
      Applied => { "outcome": "Applied" }
      Unknown => { "outcome": "Unknown" }
    }
    value.stringify()
  })
}

///|
pub fn sheets_clear_recovery_entry_json(
  binding : @catalog.ClearRangeBinding,
  effect_id : String,
  requests : Array[@catalog.ClearRangeRequest],
) -> Result[String, @catalog.RangeFailure] {
  @catalog.clear_range_recovery_entry(binding, effect_id, requests)
}

///|
pub fn sheets_clear_recover(
  binding : @catalog.ClearRangeBinding,
  effects : String,
  recovery : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[Array[Array[@catalog.ClearRangeRequest]], @catalog.RangeFailure] {
  @catalog.recover_clear_range_requests(binding, effects, recovery, {
    max_bytes,
    max_nodes,
    max_depth,
    max_cells,
  })
}

///|
#export_name("sheetsClearRecoveryEntryJson")
pub fn sheets_clear_recovery_entry_json__js(
  js_arg_0 : @catalog.ClearRangeBinding,
  js_arg_1 : String,
  js_arg_2 : FixedArray[@catalog.ClearRangeRequest],
) -> Result[String, @catalog.RangeFailure] {
  let js_boundary_export_result = sheets_clear_recovery_entry_json(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
  )
  js_boundary_export_result
}

///|
#export_name("sheetsClearRecover")
pub fn sheets_clear_recover__js(
  js_arg_0 : @catalog.ClearRangeBinding,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[
  FixedArray[FixedArray[@catalog.ClearRangeRequest]],
  @catalog.RangeFailure,
] {
  let js_boundary_export_result = sheets_clear_recover(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(
        {
          let js_boundary_collection_2 = js_boundary_success_0
          FixedArray::makei(js_boundary_collection_2.length(), js_boundary_index_3 => {
            FixedArray::from_array(
              js_boundary_collection_2[js_boundary_index_3][:],
            )
          })
        },
      )
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
