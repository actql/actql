// Only typed boundary projections. The portable provider catalog owns every
// request/ref/recovery interpretation; this package performs no physical I/O.

///|
#export_name("sheetsAppendRequestIdentity")
pub fn sheets_append_request_identity(
  origin : String,
  path : String,
  body : String,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.append_request_identity(origin, path, body)
}

///|
#export_name("sheetsRangeFailureJson")
pub fn sheets_range_failure_json(issue : @catalog.RangeFailure) -> String {
  let code = @catalog.range_failure_code(issue)
  let value : Json = match @catalog.range_failure_refusal(issue) {
    Some(issue) =>
      { "code": Json(code), "refused": @sheets_host.sheets_issue_json(issue) }
    None => { "code": Json(code) }
  }
  value.stringify()
}

///|
#export_name("sheetsRangeCommandJson")
pub fn sheets_range_command_json(
  connector_id : String,
  columns : String,
  range_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_command_json(connector_id, columns, range_wire, {
    max_bytes,
    max_nodes,
    max_depth,
    max_cells,
  })
}

///|
#export_name("sheetsRangeCatalogJson")
pub fn sheets_range_catalog_json(
  declaration : String,
  command : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_catalog_json(declaration, command, {
    max_bytes,
    max_nodes,
    max_depth,
    max_cells,
  })
}

///|
#export_name("sheetsRangeSiteBindingCid")
pub fn sheets_range_site_binding_cid(
  context_cid : String,
  binding_wire : String,
  site_key : String,
  site_generation : Int32,
  namespace_id : String,
  environment : String,
  authority : String,
  key_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_site_binding_wire_cid(
    context_cid,
    binding_wire,
    site_key,
    site_generation,
    namespace_id,
    environment,
    authority,
    key_id,
    { max_bytes, max_nodes, max_depth, max_cells, },
  )
}

///|
#export_name("sheetsRangeReferenceJson")
pub fn sheets_range_reference_json(
  origin : String,
  spreadsheet_id : String,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
  catalog_cid : String,
  binding_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_reference(
    origin,
    spreadsheet_id,
    { sheet_id, start_row, end_row, start_column, end_column, },
    catalog_cid,
    binding_cid,
    { max_bytes, max_nodes, max_depth, max_cells, },
  ).map(value => value.stringify())
}

///|
#export_name("sheetsRangeBinding")
pub fn sheets_range_binding(
  configuration : String,
  command_cid : String,
  binding_cid : String,
  target : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[@catalog.RangeBinding, @catalog.RangeFailure] {
  @catalog.admit_range_binding(
    configuration,
    command_cid,
    binding_cid,
    target,
    { max_bytes, max_nodes, max_depth, max_cells, },
  )
}

///|
#export_name("sheetsRangePrepare")
pub fn sheets_range_prepare(
  binding : @catalog.RangeBinding,
  value : String,
  target : String,
) -> Result[@catalog.RangeRequest, @catalog.RangeFailure] {
  @catalog.prepare_range_request(binding, value, target)
}

///|
#export_name("sheetsRangeTargetMatches")
pub fn sheets_range_target_matches(
  binding : @catalog.RangeBinding,
  target : String,
) -> Bool {
  @catalog.range_target_matches(binding, target)
}

///|
#export_name("sheetsRangeRequestJson")
pub fn sheets_range_request_json(
  binding : @catalog.RangeBinding,
  request : @catalog.RangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_request_json(binding, request)
}

///|
#export_name("sheetsRangeRequestCid")
pub fn sheets_range_request_cid(
  binding : @catalog.RangeBinding,
  request : @catalog.RangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.admit_range_request(binding, request).map(_ => {
    @catalog.range_request_identity(request)
  })
}

///|
#export_name("sheetsRangeRequestBody")
pub fn sheets_range_request_body(
  binding : @catalog.RangeBinding,
  request : @catalog.RangeRequest,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_request_body_for(binding, request)
}

///|
#export_name("sheetsRangeRecoveryEntryJson")
pub fn sheets_range_recovery_entry_json(
  binding : @catalog.RangeBinding,
  effect_id : String,
) -> Result[String, @catalog.RangeFailure] {
  @catalog.range_recovery_entry(binding, effect_id)
}

///|
pub fn sheets_range_recover(
  binding : @catalog.RangeBinding,
  effects : String,
  recovery : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[Array[Array[@catalog.RangeRequest]], @catalog.RangeFailure] {
  @catalog.recover_range_requests(binding, effects, recovery, {
    max_bytes,
    max_nodes,
    max_depth,
    max_cells,
  })
}

///|
#export_name("sheetsRangeRecover")
pub fn sheets_range_recover__js(
  js_arg_0 : @catalog.RangeBinding,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> Result[
  FixedArray[FixedArray[@catalog.RangeRequest]],
  @catalog.RangeFailure,
] {
  let js_boundary_export_result = sheets_range_recover(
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
