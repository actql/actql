///|
extern "js" fn state_root_result(path : String) -> WireValue =
  #|(path) => path

///|
extern "js" fn invalid_state_root() -> WireValue =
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
    Some(path) => state_root_result(path)
    None => invalid_state_root()
  }
}
