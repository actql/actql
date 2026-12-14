///|
#borrow(writer)
extern "C" fn writer_write_state_ffi(writer : Writer) -> UInt32 = "actql_native_filesystem_writer_write_state"

///|
#borrow(writer)
extern "C" fn writer_write_limit_ffi(writer : Writer) -> Int64 = "actql_native_filesystem_writer_write_limit"

///|
#borrow(writer)
extern "C" fn writer_clear_write_diagnostic_ffi(writer : Writer) -> Unit = "actql_native_filesystem_writer_clear_write_diagnostic"

///|
#borrow(writer, bytes)
extern "C" fn writer_write_once_ffi(
  writer : Writer,
  bytes : Bytes,
  offset : Int32,
  length : Int32,
) -> Int32 = "actql_native_filesystem_write_staging_once"

///|
extern "C" fn filesystem_io_errno_ffi() -> Int32 = "actql_native_filesystem_io_errno"

///|
#borrow(writer)
extern "C" fn writer_record_written_ffi(
  writer : Writer,
  position : Int64,
) -> Unit = "actql_native_filesystem_writer_record_written"

///|
#borrow(writer)
extern "C" fn writer_record_write_failure_ffi(
  writer : Writer,
  position : Int64,
  error : Int32,
) -> Unit = "actql_native_filesystem_writer_record_write_failure"

///|
fn write_native_staging_once(
  writer : Writer,
  bytes : Bytes,
  offset : Int32,
  length : Int32,
) -> Result[Int32, Int32] {
  let count = writer_write_once_ffi(writer, bytes, offset, length)
  if count < 0 {
    Err(-count)
  } else {
    Ok(count)
  }
}

///|
pub fn Writer::append(
  self : Writer,
  chunk : Bytes,
  length? : Int32,
) -> Result[Unit, NativeFilesystemIssue] {
  self.append_with(
    chunk,
    length.unwrap_or(chunk.length()),
    write_native_staging_once,
  )
}

///|
fn Writer::append_with(
  self : Writer,
  chunk : Bytes,
  count : Int32,
  write : (Writer, Bytes, Int32, Int32) -> Result[Int32, Int32],
) -> Result[Unit, NativeFilesystemIssue] {
  guard count >= 0 && count <= chunk.length() else { return Err(InvalidLimit) }
  // The original Writer is ready and has its FD. Binding a final name,
  // requesting cleanup or acknowledging cancellation forbids further writes.
  guard writer_write_state_ffi(self) == 3U else { return Err(WriterClosed) }
  let written = writer_written_ffi(self)
  let limit = writer_write_limit_ffi(self)
  guard written <= limit && count.to_int64() <= limit - written else {
    return Err(CapacityExceeded)
  }
  writer_clear_write_diagnostic_ffi(self)
  match
    @physical_operations.write_all_with_progress(
      self,
      chunk[:count],
      write,
      interrupted=Some(error => error == filesystem_interrupted_errno_ffi()),
    ) {
    Ok(_) => {
      writer_record_written_ffi(self, written + count.to_int64())
      Ok(())
    }
    Err((confirmed, failure)) => {
      let error = match failure {
        NoProgress => filesystem_io_errno_ffi()
        System(error) => error
      }
      writer_record_write_failure_ffi(
        self,
        written + confirmed.to_int64(),
        error,
      )
      Err(Write(writer_message(self)))
    }
  }
}
