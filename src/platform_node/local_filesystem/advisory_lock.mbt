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
extern "js" fn linux_flock_descriptor(
  descriptor : Int32,
  shared : Bool,
) -> Int32 =
  #| (descriptor, shared) => {
  #|   const { spawnSync } = process.getBuiltinModule('node:child_process');
  #|   const result = spawnSync('/usr/bin/flock',
  #|     ['--nonblock', '--conflict-exit-code', '75', shared ? '--shared' : '--exclusive', '3'],
  #|     { stdio: ['ignore', 'ignore', 'ignore', descriptor] });
  #|   if (result.error) throw result.error;
  #|   return result.status ?? -1;
  #| }

///|
fn advisory_open_issue(
  failure : PhysicalFileFailure,
) -> @filesystem.NativeFilesystemIssue {
  match failure.code() {
    "EAGAIN" | "EWOULDBLOCK" => Lock("advisory lock is held")
    _ => RootOpen(failure.message())
  }
}

///|
fn open_node_advisory_lock(
  path : String,
  directory : Bool,
  shared : Bool,
) -> @filesystem.LocalAdvisoryLockOpening {
  match lock_platform() {
    "darwin" => {
      // Darwin fcntl.h O_SHLOCK and O_EXLOCK are not exported by node:fs.
      let flags = if shared { 0x10 } else { 0x20 }
      match
        observe_local_io(() => open_advisory_descriptor(path, directory, flags)) {
        Ok(fd) => Locked(fd)
        Err(failure) => Refused(advisory_open_issue(failure), None)
      }
    }
    "linux" => {
      let descriptor = match
        observe_local_io(() => open_advisory_descriptor(path, directory, 0)) {
        Ok(fd) => fd
        Err(failure) => return Refused(advisory_open_issue(failure), None)
      }
      // flock locks the same open file description. The host's FD keeps
      // the lock after the acquiring child exits and releases it on close.
      match observe_local_io(() => linux_flock_descriptor(descriptor, shared)) {
        Ok(0) => Locked(descriptor)
        Ok(75) => Refused(Lock("advisory lock is held"), Some(descriptor))
        Ok(_) =>
          Refused(
            RootOpen("flock could not acquire the advisory lock"),
            Some(descriptor),
          )
        Err(failure) =>
          Refused(
            RootOpen("cannot run /usr/bin/flock: " + failure.message()),
            Some(descriptor),
          )
      }
    }
    _ => Refused(UnsupportedTarget, None)
  }
}
