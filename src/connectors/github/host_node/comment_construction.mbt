///|
#export_name("githubAddCommentRequestConstructionCapacity")
pub fn github_add_comment_request_construction_capacity() -> @execution.ExecutionCapacity? {
  @catalog.github_add_comment_request_construction_capacity()
}

///|
#export_name("githubCommentSubjectRequestConstructionCapacity")
pub fn github_comment_subject_request_construction_capacity() -> @execution.ExecutionCapacity? {
  @catalog.github_comment_subject_request_construction_capacity()
}

///|
pub fn installed_standard_create_http_limits() -> Array[Int32] {
  @catalog.installed_standard_create_http_limits()
}

///|
pub fn installed_standard_create_construction_profile() -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  @catalog.installed_standard_create_construction_profile()
}

///|
#export_name("installedStandardCreateHttpLimits")
pub fn installed_standard_create_http_limits__js() -> FixedArray[Int32] {
  let js_boundary_export_result = installed_standard_create_http_limits()
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("installedStandardCreateConstructionProfile")
pub fn installed_standard_create_construction_profile__js() -> FixedArray[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let js_boundary_export_result = installed_standard_create_construction_profile()
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
