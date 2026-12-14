///|
extern "js" fn startup_string_value(path : String) -> WireValue =
  #|(path) => path

///|
extern "js" fn absent_startup_value() -> WireValue =
  #|() => null

///|
#export_name("nodeStartupStateRoot")
pub fn node_startup_state_root(
  has_override : Bool,
  supplied : String,
  resolve_path : (String) -> String,
  resolve_home : (String) -> String,
) -> WireValue {
  let original = if has_override { Some(supplied) } else { None }
  match @startup.node_state_location(original, resolve_path, resolve_home) {
    Some(path) => startup_string_value(path)
    None => absent_startup_value()
  }
}

///|
#export_name("nodeStartupFilePlatform")
pub fn node_startup_file_platform(os : String, arch : String) -> WireValue {
  match @startup.node_files_platform_name(os, arch) {
    Some(name) => startup_string_value(name)
    None => absent_startup_value()
  }
}
