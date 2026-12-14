///|
#borrow(writer)
extern "C" fn writer_close_observation_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_close_observation"

///|
#borrow(writer)
extern "C" fn writer_cancelled_ffi(writer : Writer) -> Bool = "actql_native_filesystem_writer_cancelled"

///|
#borrow(writer)
extern "C" fn writer_close_for_cleanup_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_close_for_cleanup"

///|
#borrow(writer)
extern "C" fn writer_cleanup_name_pending_ffi(
  writer : Writer,
  final_name : Bool,
) -> Bool = "actql_native_filesystem_writer_cleanup_name_pending"

///|
#borrow(writer, observation)
extern "C" fn writer_stat_cleanup_name_once_ffi(
  writer : Writer,
  final_name : Bool,
  observation : FixedArray[UInt64],
) -> Int32 = "actql_native_filesystem_writer_stat_cleanup_name_once"

///|
#borrow(writer)
extern "C" fn writer_remove_cleanup_name_once_ffi(
  writer : Writer,
  final_name : Bool,
) -> Int32 = "actql_native_filesystem_writer_remove_cleanup_name_once"

///|
#borrow(writer)
extern "C" fn writer_ack_cleanup_name_ffi(
  writer : Writer,
  final_name : Bool,
) -> Unit = "actql_native_filesystem_writer_ack_cleanup_name"

///|
#borrow(writer)
extern "C" fn writer_sync_cleanup_root_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_sync_cleanup_root_once"

///|
#borrow(writer)
extern "C" fn writer_ack_cleanup_ffi(writer : Writer) -> Unit = "actql_native_filesystem_writer_ack_cleanup"

///|
extern "C" fn filesystem_missing_errno_ffi() -> Int32 = "actql_native_filesystem_missing_errno"

///|
#borrow(writer, operation)
extern "C" fn writer_record_cleanup_error_ffi(
  writer : Writer,
  operation : Bytes,
  error : Int32,
) -> Unit = "actql_native_filesystem_writer_record_cleanup_error"

///|
fn Writer::cleanup_failure(
  self : Writer,
  operation : Bytes,
  error : Int32,
) -> NativeFilesystemIssue {
  writer_record_cleanup_error_ffi(self, operation, error)
  Cleanup(writer_message(self))
}

///|
fn writer_file_observation(
  error : Int32,
  observation : FixedArray[UInt64],
) -> Result[(Bool, UInt64, UInt64, Int64), Int32] {
  if error == 0 {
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
}

///|
fn Writer::cancel_name(
  self : Writer,
  final_name : Bool,
  generation : (UInt64, UInt64, Int64),
  observation : FixedArray[UInt64],
) -> Result[Unit, NativeFilesystemIssue] {
  if !writer_cleanup_name_pending_ffi(self, final_name) {
    return Ok(())
  }
  @physical_operations.unlink_observed_file(
    () => {
      let error = writer_stat_cleanup_name_once_ffi(
        self, final_name, observation,
      )
      match
        @physical_operations.select_file_removal(
          generation,
          writer_file_observation(error, observation),
          error => error == filesystem_missing_errno_ffi(),
        ) {
        Ok(AlreadyAbsent) => Ok(false)
        Ok(RemoveOriginal) => Ok(true)
        Ok(DifferentGeneration) => Err(GenerationMismatch)
        Err(failure) =>
          Err(self.cleanup_failure(b"inspect owned file\x00", failure))
      }
    },
    () => {
      let failure = writer_remove_cleanup_name_once_ffi(self, final_name)
      if failure == 0 {
        Ok(())
      } else {
        Err(self.cleanup_failure(b"remove owned file\x00", failure))
      }
    },
  ).map(_ => writer_ack_cleanup_name_ffi(self, final_name))
}

///|
pub fn Writer::cancel(self : Writer) -> Result[Unit, NativeFilesystemIssue] {
  if writer_close_observation_ffi(self) < 0 {
    return Err(Cleanup(writer_message(self)))
  }
  if !writer_ready_ffi(self) || writer_cancelled_ffi(self) {
    return Ok(())
  }
  if writer_close_for_cleanup_ffi(self) != 0 {
    return Err(Cleanup(writer_message(self)))
  }
  let generation = (
    writer_device_ffi(self),
    writer_inode_ffi(self),
    writer_written_ffi(self),
  )
  let observation = FixedArray::make(4, 0UL)
  self
  .cancel_name(true, generation, observation)
  .bind(_ => self.cancel_name(false, generation, observation))
  .bind(_ => {
    let failure = writer_sync_cleanup_root_once_ffi(self)
    if failure != 0 {
      return Err(self.cleanup_failure(b"sync Store root\x00", failure))
    }
    writer_ack_cleanup_ffi(self)
    Ok(())
  })
}
