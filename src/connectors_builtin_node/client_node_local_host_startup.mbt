///|
extern "js" fn node_startup_path_text(path : NodeRunRequestValue) -> String = "path => path"

///|
extern "js" fn node_startup_path_present(path : NodeRunRequestValue) -> Bool = "path => path !== undefined && path !== null"

///|
#export_name("clientNodeSelectLocalHostRoot")
pub fn client_node_select_local_host_root(
  read_override : () -> NodeRunRequestValue,
  resolve_override : (NodeRunRequestValue) -> String,
  read_project_directory : () -> NodeRunRequestValue,
  read_open_directory : () -> NodeRunRequestValue,
  default_directory : () -> String,
) -> String {
  let supplied = read_override()
  if !node_run_request_missing(supplied) {
    return resolve_override(supplied)
  }
  let project = read_project_directory()
  if node_startup_path_present(project) {
    return node_startup_path_text(project)
  }
  let captured = read_open_directory()
  if node_startup_path_present(captured) {
    return node_startup_path_text(captured)
  }
  default_directory()
}

///|
#export_name("clientNodePrepareLocalStartupProfile")
pub fn client_node_prepare_local_startup_profile(
  selected : NodeRunRequestValue,
  has_project : Bool,
  prepare_mock : () -> NodeRunRequestPromise,
  prepare_project : () -> NodeRunRequestPromise,
  refuse : () -> Unit,
) -> NodeRunRequestValue {
  if node_run_request_missing(selected) {
    if has_project {
      host_initialization_promise_value(prepare_project())
    } else {
      selected
    }
  } else if node_startup_path_text(selected) == "mock" {
    host_initialization_promise_value(prepare_mock())
  } else {
    refuse()
    selected
  }
}
