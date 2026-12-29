///|
pub fn client_values_host_effect_result_names(
  compilation : @host.ClientEffectCompilation,
) -> Array[String] {
  @host.client_effect_compilation_result_names(compilation)
}

///|
#export_name("clientValuesHostEffectResultNames")
pub fn client_values_host_effect_result_names__js(
  js_arg_0 : @host.ClientEffectCompilation,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_effect_result_names(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
