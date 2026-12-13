///|
#borrow(root, name, observation)
extern "C" fn stat_reclaim_name_once_ffi(
  root : Root,
  name : Bytes,
  observation : FixedArray[UInt64],
) -> Int32 = "actql_native_filesystem_stat_reclaim_name_once"

///|
#borrow(root, name)
extern "C" fn unlink_reclaim_name_once_ffi(root : Root, name : Bytes) -> Int32 = "actql_native_filesystem_unlink_reclaim_name_once"

///|
#borrow(root, operation)
extern "C" fn record_reclaim_error_ffi(
  root : Root,
  operation : Bytes,
  error : Int32,
) -> Unit = "actql_native_filesystem_record_reclaim_error"

///|
/// Durably removes one exact committed generation. A missing name is
/// idempotent success, while a replacement generation is never removed.
pub fn Root::reclaim_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  guard generation.size >= 0L else { return Err(GenerationMismatch) }
  let failure = () => Cleanup(decode_diagnostic_message(root_error_ffi(self)))
  guard root_ready_ffi(self) else { return Err(failure()) }
  let encoded = @utf8.encode(name + "\u{0000}")
  @file_reclamation.reclaim_file(
    () => {
      let observation = FixedArray::make(4, 0UL)
      let error = stat_reclaim_name_once_ffi(self, encoded, observation)
      let observed = if error == 0 {
        Ok(
          (
            observation[0] != 0UL,
            observation[1],
            observation[2],
            observation[3].reinterpret_as_int64(),
          ),
        )
      } else {
        Err(error)
      }
      match
        @physical_operations.select_file_removal(
          (generation.device, generation.inode, generation.size),
          observed,
          error => error == filesystem_missing_errno_ffi(),
        ) {
        Ok(AlreadyAbsent) => Ok(false)
        Ok(RemoveOriginal) => Ok(true)
        Ok(DifferentGeneration) => {
          record_reclaim_error_ffi(self, b"generation mismatch\x00", 0)
          Err(GenerationMismatch)
        }
        Err(error) => {
          record_reclaim_error_ffi(
            self, b"inspect committed file for reclamation\x00", error,
          )
          Err(failure())
        }
      }
    },
    () => {
      let error = unlink_reclaim_name_once_ffi(self, encoded)
      if error == 0 {
        Ok(())
      } else {
        record_reclaim_error_ffi(
          self, b"remove committed generation\x00", error,
        )
        Err(failure())
      }
    },
    () => if sync_root_once_ffi(self) == 0 { Ok(()) } else { Err(failure()) },
  )
}
