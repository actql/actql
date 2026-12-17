///|
fn open_installed_root(
  _path : String,
  _diagnostic_ceiling : Int32,
  _private_root : Bool,
  _primitives : LocalRootPrimitives,
) -> Result[Root, NativeRootOpenFailure] {
  Err({ original_issue: UnsupportedTarget, root: None, })
}
