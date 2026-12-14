///|
#borrow(root, name, observation)
extern "C" fn stat_directory_removal_once_ffi(
  root : Root,
  name : Bytes,
  observation : FixedArray[UInt64],
) -> Int32 = "actql_native_filesystem_stat_directory_removal_once"

///|
#borrow(root, name)
extern "C" fn remove_directory_once_ffi(root : Root, name : Bytes) -> Int32 = "actql_native_filesystem_remove_directory_once"

///|
extern "C" fn directory_not_empty_errno_ffi() -> Int32 = "actql_native_filesystem_directory_not_empty_errno"

///|
extern "C" fn directory_exists_errno_ffi() -> Int32 = "actql_native_filesystem_directory_exists_errno"

///|
#borrow(root, operation)
extern "C" fn record_directory_removal_error_ffi(
  root : Root,
  operation : Bytes,
  error : Int32,
) -> Unit = "actql_native_filesystem_record_directory_removal_error"

///|
/// Durably remove one exact empty directory. A missing name is idempotent
/// success; a directory that is not empty is left, with `Ok(false)`; another
/// directory or a file at the name is never removed.
pub fn Root::remove_directory(
  self : Root,
  name : String,
  identity : NativeFileOwnership,
) -> Result[Bool, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  let failure = () => Cleanup(decode_diagnostic_message(root_error_ffi(self)))
  guard root_ready_ffi(self) else { return Err(failure()) }
  let encoded = @utf8.encode(name + "\u{0000}")
  let result = @directory_removal.remove_exact_directory(
    (identity.device, identity.inode),
    () => {
      let observation = FixedArray::make(3, 0UL)
      let error = stat_directory_removal_once_ffi(self, encoded, observation)
      if error == 0 {
        Ok((observation[0] != 0UL, observation[1], observation[2]))
      } else {
        Err(error)
      }
    },
    () => {
      let error = remove_directory_once_ffi(self, encoded)
      if error == 0 {
        Ok(())
      } else {
        Err(error)
      }
    },
    () => {
      let error = sync_root_once_ffi(self)
      if error == 0 {
        Ok(())
      } else {
        Err(error)
      }
    },
    error => error == filesystem_missing_errno_ffi(),
    error => {
      error == directory_not_empty_errno_ffi() ||
      error == directory_exists_errno_ffi()
    },
  )
  result.map_err(issue => {
    match issue {
      DirectoryChanged => GenerationMismatch
      InspectFailed(error) => {
        record_directory_removal_error_ffi(
          self, b"inspect directory for removal\x00", error,
        )
        failure()
      }
      RemoveFailed(error) => {
        record_directory_removal_error_ffi(self, b"remove directory\x00", error)
        failure()
      }
      ParentSyncFailed(_) => failure()
    }
  })
}
