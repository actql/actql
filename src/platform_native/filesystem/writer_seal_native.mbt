///|
#borrow(writer)
extern "C" fn writer_seal_state_ffi(writer : Writer) -> UInt32 = "actql_native_filesystem_writer_seal_state"

///|
#borrow(writer, name)
extern "C" fn writer_compare_seal_name_ffi(
  writer : Writer,
  name : Bytes,
) -> Int32 = "actql_native_filesystem_writer_compare_seal_name"

///|
#borrow(writer, name)
extern "C" fn writer_bind_seal_name_ffi(
  writer : Writer,
  name : Bytes,
  length : Int32,
) -> Bool = "actql_native_filesystem_writer_bind_seal_name"

///|
#borrow(writer, message)
extern "C" fn writer_seal_message_ffi(writer : Writer, message : Bytes) -> Unit = "actql_native_filesystem_writer_seal_message"

///|
#borrow(writer)
extern "C" fn writer_clear_seal_message_ffi(writer : Writer) -> Unit = "actql_native_filesystem_writer_clear_seal_message"

///|
#borrow(writer)
extern "C" fn writer_sync_staging_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_sync_staging_once"

///|
#borrow(writer, observation)
extern "C" fn writer_stat_staging_once_ffi(
  writer : Writer,
  observation : FixedArray[UInt64],
) -> Int32 = "actql_native_filesystem_writer_stat_staging_once"

///|
#borrow(writer)
extern "C" fn writer_close_staging_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_close_staging_once"

///|
#borrow(writer)
extern "C" fn writer_link_final_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_link_final_once"

///|
extern "C" fn filesystem_existing_errno_ffi() -> Int32 = "actql_native_filesystem_existing_errno"

///|
#borrow(writer)
extern "C" fn writer_ack_final_link_ffi(writer : Writer) -> Unit = "actql_native_filesystem_writer_ack_final_link"

///|
#borrow(writer)
extern "C" fn writer_ack_seal_ffi(writer : Writer) -> Unit = "actql_native_filesystem_writer_ack_seal"

///|
fn Writer::seal_os_result(
  self : Writer,
  operation : Bytes,
  error : Int32,
) -> Result[Unit, NativeFilesystemIssue] {
  if error == 0 {
    Ok(())
  } else {
    writer_record_cleanup_error_ffi(self, operation, error)
    Err(Seal(writer_message(self)))
  }
}

///|
fn Writer::check_seal_generation(
  self : Writer,
  generation : (UInt64, UInt64, Int64),
  observation : FixedArray[UInt64],
  error : Int32,
  operation : Bytes,
  mismatch : Bytes,
) -> Result[Unit, NativeFilesystemIssue] {
  match
    @physical_operations.select_file_removal(
      generation,
      writer_file_observation(error, observation),
      _ => false,
    ) {
    Ok(RemoveOriginal) => Ok(())
    Ok(_) => {
      writer_seal_message_ffi(self, mismatch)
      Err(GenerationMismatch)
    }
    Err(error) => self.seal_os_result(operation, error)
  }
}

///|
fn Writer::seal_named_file(
  self : Writer,
  final_name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  if writer_close_observation_ffi(self) < 0 {
    return Err(Seal(writer_message(self)))
  }
  guard writer_ready_ffi(self) && !writer_cancelled_ffi(self) else {
    return Err(WriterClosed)
  }
  let state = writer_seal_state_ffi(self)
  guard (state & 1U) == 0U else { return Err(WriterClosed) }
  let encoded = @utf8.encode(final_name + "\u{0000}")
  if (state & 4U) != 0U {
    guard writer_compare_seal_name_ffi(self, encoded) == 0 else {
      return Err(WriterClosed)
    }
  } else {
    guard writer_bind_seal_name_ffi(self, encoded, encoded.length() - 1) else {
      writer_seal_message_ffi(self, b"final name allocation failed\x00")
      return Err(Seal(writer_message(self)))
    }
  }
  writer_clear_seal_message_ffi(self)
  let generation : NativeFileGeneration = {
    device: writer_device_ffi(self),
    inode: writer_inode_ffi(self),
    size: writer_written_ffi(self),
  }
  if writer_sealed_ffi(self) {
    return Ok(generation)
  }
  let original = (generation.device, generation.inode, generation.size)
  let observation = FixedArray::make(4, 0UL)
  let check_final = (operation, mismatch) => {
    let error = writer_stat_cleanup_name_once_ffi(self, true, observation)
    self.check_seal_generation(
      original, observation, error, operation, mismatch,
    )
  }
  let outcome = @file_seal.seal_admitted_file(
    {
      staging_open: (state & 2U) != 0U,
      staging_present: writer_cleanup_name_pending_ffi(self, false),
      final_present: writer_cleanup_name_pending_ffi(self, true),
    },
    () => {
      writer_seal_message_ffi(self, b"staging file is unavailable\x00")
      GenerationMismatch
    },
    {
      sync_staging: () => {
        self.seal_os_result(
          b"sync staging file\x00",
          writer_sync_staging_once_ffi(self),
        )
      },
      check_staging_generation: () => {
        let error = writer_stat_staging_once_ffi(self, observation)
        self.check_seal_generation(
          original, observation, error, b"inspect staging writer\x00", b"staging writer generation changed\x00",
        )
      },
      close_staging: () => {
        if writer_close_staging_once_ffi(self) == 0 {
          Ok(())
        } else {
          Err(Seal(writer_message(self)))
        }
      },
      link_final_exclusive: () => {
        let error = writer_link_final_once_ffi(self)
        if error == filesystem_existing_errno_ffi() {
          Err(Conflict)
        } else {
          self
          .seal_os_result(b"link committed file\x00", error)
          .map(_ => writer_ack_final_link_ffi(self))
        }
      },
      check_final_generation: () => {
        check_final(
          b"inspect committed file\x00", b"committed file generation changed\x00",
        )
      },
      remove_owned_staging: () => {
        self
        .cancel_name(false, original, observation)
        .map_err(issue => {
          match issue {
            Cleanup(message) => Seal(message)
            GenerationMismatch => {
              writer_seal_message_ffi(
                self, b"owned file generation changed\x00",
              )
              issue
            }
            _ => issue
          }
        })
      },
      sync_parent: () => {
        self.seal_os_result(
          b"sync Store root\x00",
          writer_sync_cleanup_root_once_ffi(self),
        )
      },
      recheck_final_generation: () => {
        check_final(
          b"recheck committed file\x00", b"committed generation was not retained\x00",
        )
      },
    },
  )
  outcome.map(_ => {
    writer_ack_seal_ffi(self)
    generation
  })
}
