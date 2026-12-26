///|
// The Source keeps this original binding beyond every individual Run. Back
// the reference, configuration String/bytes, native parse/canonical copies,
// checked Column vector and the actual retained binding before construction.
#export_name("sheetsRangeInstallationConstructionCapacity")
pub fn sheets_range_installation_construction_capacity(
  configuration_bytes : Int32,
  columns : Int32,
  origin_bytes : Int32,
  spreadsheet_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @sheets_host.sheets_range_installation_construction_capacity(
    configuration_bytes, columns, origin_bytes, spreadsheet_bytes,
  )
}

///|
#export_name("sheetsRangeConstructionProfile")
pub fn sheets_range_construction_profile__js(
  js_arg_0 : @catalog.RangeBinding,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = @sheets_host.sheets_range_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("sheetsClearConstructionProfile")
pub fn sheets_clear_construction_profile__js(
  js_arg_0 : @catalog.ClearRangeBinding,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = @sheets_host.sheets_clear_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("sheetsRangeCaptureConstructionProfile")
pub fn sheets_range_capture_construction_profile__js(
  js_arg_0 : @catalog.RangeBinding,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> FixedArray[@execution.ExecutionCapacity]? {
  let js_boundary_export_result = @sheets_host.sheets_range_capture_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8, js_arg_9,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("sheetsClearCaptureConstructionProfile")
pub fn sheets_clear_capture_construction_profile__js(
  js_arg_0 : @catalog.ClearRangeBinding,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> FixedArray[@execution.ExecutionCapacity]? {
  let js_boundary_export_result = @sheets_host.sheets_clear_capture_construction_profile(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8, js_arg_9,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
