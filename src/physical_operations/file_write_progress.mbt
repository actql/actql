///|
/// Write the admitted span and return the confirmed prefix length on failure.
/// Interrupted calls repeat the same byte range only when the caller supplies
/// an interruption predicate.
pub fn[File, Failure] write_all_with_progress(
  file : File,
  bytes : BytesView,
  write : (File, Bytes, Int32, Int32) -> Result[Int32, Failure],
  interrupted~ : ((Failure) -> Bool)? = None,
) -> Result[Unit, (Int32, FileWriteFailure[Failure])] {
  let body = bytes.data()
  let start = bytes.start_offset()
  let end = start + bytes.length()
  for offset = start; offset < end; {
    let remaining = end - offset
    match write(file, body, offset, remaining) {
      Ok(written) if written > 0 && written <= remaining =>
        continue offset + written
      Ok(_) => return Err((offset - start, NoProgress))
      Err(error) if interrupted is Some(retry) && retry(error) =>
        continue offset
      Err(error) => return Err((offset - start, System(error)))
    }
  }
  Ok(())
}
