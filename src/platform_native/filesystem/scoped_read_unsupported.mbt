///|
fn open_entered_read_root(
  _path : String,
  _diagnostic_ceiling : Int32,
  _private_root : Bool,
) -> Result[Root, NativeRootOpenFailure] {
  Err({ original_issue: UnsupportedTarget, root: None, })
}

///|
#cfg(not(target="js"))
pub fn Root::open_child_with_custody(
  _self : Root,
  _name : String,
) -> Result[Root, NativeRootOpenFailure] {
  Err({ original_issue: UnsupportedTarget, root: None, })
}

///|
#cfg(not(target="js"))
pub fn Root::require_current_original_read(
  _self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::open_directory_component_with_custody(
  _self : Root,
  _name : String,
) -> Result[Root, NativeRootOpenFailure] {
  Err({ original_issue: UnsupportedTarget, root: None, })
}
