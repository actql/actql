///|
pub fn installed_standard_create_confirmed_construction_profile() -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  @catalog.installed_standard_create_confirmed_construction_profile()
}

///|
#export_name("installedStandardCreateConfirmedConstructionProfile")
pub fn installed_standard_create_confirmed_construction_profile__js() -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = installed_standard_create_confirmed_construction_profile()
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
