///|
/// A different backend cannot infer a Native layout from this portable type.
pub fn native_filesystem_read_layout() -> NativeFilesystemReadLayout? {
  None
}

///|
pub fn native_filesystem_write_layout() -> NativeFilesystemWriteLayout? {
  None
}

///|
pub fn Root::diagnostic_ceiling(_self : Self) -> Int32? {
  None
}
