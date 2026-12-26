///|
/// Additional standard Source constructor DATA only. The existing reader
/// already owns raw response parsing, provider rows and output-row workspace.
/// This adds BOTH schema decoders, fixed grid request/output builders, Host
/// literal decode and body encoding before the existing HTTP size refusal.
/// It neither validates a range nor grants Source or Credential authority.
#export_name("sheetsGridReadConstructionCapacity")
pub fn sheets_grid_read_construction_capacity(
  schema_bytes : Int32,
  columns : Int32,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
) -> @execution.ExecutionCapacity? {
  @sheets_host.sheets_grid_read_construction_capacity(
    schema_bytes, columns, sheet_id, start_row, end_row, start_column, end_column,
  )
}

///|
/// Original range/clear declaration constructor only. The fixed document
/// shapes come from their SAME Catalog builders; native Source/index, JSON
/// trees, NFC identity copies, writers, escaped outputs and Host parser overlap
/// are composed here before those original builders run. No Command, Catalog,
/// permission, current observation or reservation is issued by this quote.
#export_name("sheetsRangeDeclarationConstructionCapacity")
pub fn sheets_range_declaration_construction_capacity(
  schema_bytes : Int32,
  columns : Int32,
  range_bytes : Int32,
  connector_bytes : Int32,
  declared_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @sheets_host.sheets_range_declaration_construction_capacity(
    schema_bytes, columns, range_bytes, connector_bytes, declared_bytes,
  )
}

///|
#export_name("sheetsAppendConstructionProfile")
pub fn sheets_append_construction_profile__js(
  js_arg_0 : Int32,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = @sheets_host.sheets_append_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("sheetsAppendRequestConstructionProfile")
pub fn sheets_append_request_construction_profile__js(
  js_arg_0 : Int32,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = @sheets_host.sheets_append_request_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
