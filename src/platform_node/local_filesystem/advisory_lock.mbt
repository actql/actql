///|
extern "js" fn lock_platform() -> String = "() => process.platform"

///|
extern "js" fn open_advisory_descriptor(
  path : String,
  directory : Bool,
  lock_flags : Int32,
) -> Int32 =
  #| (path, directory, lockFlags) => {
  #|   const { openSync, constants: c } = process.getBuiltinModule('node:fs');
  #|   const access = directory ? c.O_RDONLY | c.O_DIRECTORY : c.O_RDWR | c.O_CREAT;
  #|   return openSync(path, access | c.O_NOFOLLOW | c.O_NONBLOCK | lockFlags, 0o600);
  #| }

///|
fn advisory_open_issue(
  failure : PhysicalFileFailure,
) -> @filesystem.NativeFilesystemIssue {
  match failure.code() {
    "EAGAIN" | "EWOULDBLOCK" | "LocalAdvisoryLockHeld" => AdvisoryLockHeld
    "LocalAdvisoryLockReturnFailed" => Cleanup(failure.message())
    _ => RootOpen(failure.message())
  }
}

///|
fn open_node_advisory_lock(
  path : String,
  directory : Bool,
  shared : Bool,
) -> Result[Int32, @filesystem.NativeFilesystemIssue] {
  if lock_platform() != "darwin" {
    return Err(UnsupportedTarget)
  }
  // Darwin fcntl.h O_SHLOCK and O_EXLOCK are not exported by node:fs.
  let flags = if shared { 0x10 } else { 0x20 }
  observe_local_io(() => open_advisory_descriptor(path, directory, flags)).map_err(
    advisory_open_issue,
  )
}
