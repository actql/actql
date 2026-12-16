///|
/// The held descriptor is independent of the originating Root. Dropping that
/// Root after a Store entrance must leave its Lock live.
struct Lock {
  close_descriptor : (Int32) -> Result[Unit, NativeFilesystemIssue]
  mut descriptor : Int32?
  mut close_failure : NativeFilesystemIssue?
}

///|
fn Root::owned_advisory_lock(self : Root, descriptor : Int32) -> Lock {
  {
    close_descriptor: self.primitives.close,
    descriptor: Some(descriptor),
    close_failure: None,
  }
}

///|
pub fn Lock::close_checked(self : Lock) -> Result[Unit, NativeFilesystemIssue] {
  if self.close_failure is Some(issue) {
    return Err(issue)
  }
  guard self.descriptor is Some(descriptor) else { return Ok(()) }
  self.descriptor = None
  match (self.close_descriptor)(descriptor) {
    Ok(_) => Ok(())
    Err(issue) => {
      // Closing an uncertain raw FD again could close another user's FD.
      self.close_failure = Some(issue)
      Err(issue)
    }
  }
}

///|
pub fn Lock::close(self : Lock) -> Bool {
  self.close_checked() is Ok(_)
}

///|
pub fn Root::lock_original_directory(
  self : Root,
  original : NativeFileOwnership,
  shared~ : Bool = false,
) -> Result[Unit, NativeFilesystemIssue] {
  guard self.private_ownership() is Ok(current) && current == original else {
    return Err(Lock("Host directory lock original changed"))
  }
  if self.directory_lock_attempted {
    return Err(Lock("Host directory lock already attempted"))
  }
  self.directory_lock_attempted = true
  guard self.primitives.open_advisory_lock is Some(open_lock) else {
    return Ok(())
  }
  match open_lock(self.path, true, shared) {
    Err(issue) => Err(issue)
    Ok(descriptor) => {
      self.directory_lock = Some(self.owned_advisory_lock(descriptor))
      match (self.primitives.descriptor_info)(descriptor) {
        Ok(info) if local_mode_is(info, 0o040000U) &&
          info.links > 0UL &&
          local_owner(info) == original &&
          info.owner == self.primitives.effective_user &&
          (info.mode & 0o777U) == 0o700U &&
          self.private_ownership() is Ok(current) &&
          current == original => Ok(())
        Ok(_) => Err(Lock("Host directory lock original changed"))
        Err(issue) => Err(issue)
      }
    }
  }
}

///|
fn managed_lock_open_failure(
  issue : NativeFilesystemIssue,
  lock : Lock?,
) -> NativeLockOpenFailure {
  let failure = { original_issue: issue, lock, }
  ignore(failure.retry_cleanup())
  failure
}

///|
pub fn Root::acquire_lock_with_custody(
  self : Root,
  name : String,
) -> Result[Lock, NativeLockOpenFailure] {
  let path = match self.child_path(name) {
    Ok(path) => path
    Err(issue) => return Err(managed_lock_open_failure(issue, None))
  }
  guard self.primitives.open_advisory_lock is Some(open_lock) else {
    return Err(managed_lock_open_failure(UnsupportedTarget, None))
  }
  match open_lock(path, false, false) {
    Err(issue) => Err(managed_lock_open_failure(issue, None))
    Ok(descriptor) => {
      let lock = self.owned_advisory_lock(descriptor)
      let checked = (self.primitives.descriptor_info)(descriptor).bind(opened => {
        (self.primitives.name_info)(path).bind(named => {
          guard named is Some(current) &&
            local_mode_is(opened, 0o100000U) &&
            local_mode_is(current, 0o100000U) &&
            opened.links > 0UL &&
            current.links > 0UL &&
            local_owner(opened) == local_owner(current) else {
            return Err(Lock("Store lock original changed"))
          }
          self.require_current_original_read()
        })
      })
      match checked {
        Ok(_) => Ok(lock)
        Err(issue) => Err(managed_lock_open_failure(issue, Some(lock)))
      }
    }
  }
}

///|
pub fn Root::acquire_available_lock_with_custody(
  self : Root,
  name : String,
) -> Result[Lock?, NativeLockOpenFailure] {
  if self.primitives.open_advisory_lock is None {
    return self
      .child_path(name)
      .map(_ => None)
      .map_err(issue => managed_lock_open_failure(issue, None))
  }
  self.acquire_lock_with_custody(name).map(lock => Some(lock))
}

///|
pub fn Root::acquire_lock(
  self : Root,
  name : String,
) -> Result[Lock, NativeFilesystemIssue] {
  self.acquire_lock_with_custody(name).map_err(NativeLockOpenFailure::issue)
}
