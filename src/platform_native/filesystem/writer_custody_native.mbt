///|
#borrow(writer)
extern "C" fn writer_close_retaining_files_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_writer_close_retaining_files"

///|
#borrow(root, name)
extern "C" fn create_file_writer_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
  max_bytes : Int64,
) -> Writer = "actql_native_filesystem_create_file_writer"

///|
/// Preserve partial names even on finalization. Ok acknowledges only this
/// original FD and directory sync, never complete contents or namespace cleanup.
/// Write/seal are fenced; explicit cancellation is a separate original operation.
pub fn Writer::close_retaining_files(
  self : Writer,
) -> Result[Unit, NativeFilesystemIssue] {
  if writer_close_retaining_files_ffi(self) == 0 {
    Ok(())
  } else {
    Err(Cleanup(writer_message(self)))
  }
}

///|
/// Same exclusive constructor, retaining its actual object on failure. The
/// primary issue and any later close refusal are independent observations.
pub fn Root::create_writer_with_custody(
  self : Root,
  staging_name : String,
  max_bytes : Int64,
) -> Result[Writer, NativeWriterOpenFailure] {
  check_writer_creation_input(staging_name, max_bytes, false).bind(_ => {
    let encoded = @utf8.encode(staging_name)
    writer_open_outcome(
      create_writer_ffi(self, encoded, encoded.length(), max_bytes),
    )
  })
}

///|
/// Exclusively create a staging file using an ordinary rooted filename.
pub fn Root::create_file_writer_with_custody(
  self : Root,
  staging_name : String,
  max_bytes : Int64,
) -> Result[Writer, NativeWriterOpenFailure] {
  check_writer_creation_input(staging_name, max_bytes, true).bind(_ => {
    let encoded = @utf8.encode(staging_name)
    writer_open_outcome(
      create_file_writer_ffi(self, encoded, encoded.length(), max_bytes),
    )
  })
}

///|
fn writer_open_outcome(
  writer : Writer,
) -> Result[Writer, NativeWriterOpenFailure] {
  if writer_ready_ffi(writer) {
    return Ok(writer)
  }
  let issue = if writer_conflict_ffi(writer) {
    Conflict
  } else {
    WriterCreate(writer_message(writer))
  }
  Err({ original_issue: issue, writer: Some(writer), })
}
