///|
// These are the same pinned runtime operations used by core/async/fs.realpath,
// run synchronously before the Site starts. Recheck their ABI on a Moon upgrade.
#cfg(not(platform="windows"))
extern "C" fn executable_path() -> Bytes = "moonbit_rt_get_current_exe"

///|
#cfg(not(platform="windows"))
#external
priv type RealPathJob

///|
#cfg(not(platform="windows"))
#external
priv type RealPathBuffer

///|
#cfg(not(platform="windows"))
#owned(path)
extern "C" fn real_path_job(path : Bytes) -> RealPathJob = "moonbit_rt_make_realpath_job"

///|
#cfg(not(platform="windows"))
extern "C" fn run_real_path(job : RealPathJob) = "moonbit_rt_run_job"

///|
#cfg(not(platform="windows"))
extern "C" fn real_path_status(job : RealPathJob) -> Int32 = "moonbit_rt_job_get_ret"

///|
#cfg(not(platform="windows"))
extern "C" fn free_real_path(job : RealPathJob) = "moonbit_rt_free_job"

///|
#cfg(not(platform="windows"))
extern "C" fn real_path_result(job : RealPathJob) -> RealPathBuffer = "moonbit_rt_get_realpath_result"

///|
#cfg(not(platform="windows"))
extern "C" fn real_path_length(
  buffer : RealPathBuffer,
  offset : Int32,
) -> Int32 = "moonbit_rt_strlen"

///|
#cfg(not(platform="windows"))
#borrow(output)
extern "C" fn copy_real_path(
  buffer : RealPathBuffer,
  source_offset : Int32,
  output : FixedArray[Byte],
  output_offset : Int32,
  length : Int32,
) = "moonbit_rt_blit_from_c"

///|
#cfg(not(platform="windows"))
fn executable_location() -> Result[(String, String), NativeProcessImageIssue] {
  let path = executable_path()
  guard !path.is_empty() else {
    return Err(Open("process image path unavailable"))
  }
  let job = real_path_job(path + b"\x00")
  defer free_real_path(job)
  run_real_path(job)
  guard real_path_status(job) == 0 else {
    return Err(Open("process image path unavailable"))
  }
  let resolved = real_path_result(job)
  let length = real_path_length(resolved, 0)
  let output = FixedArray::make(length, b'\x00')
  copy_real_path(resolved, 0, output, 0, length)
  let name = @utf8.decode(output.unsafe_reinterpret_as_bytes()) catch {
    _ => return Err(Open("process image path is not UTF-8"))
  }
  guard name.rev_find("/") is Some(separator) else {
    return Err(Open("process image filename unavailable"))
  }
  Ok((name[:separator + 1].to_owned(), name[separator + 1:].to_owned()))
}

///|
#cfg(platform="windows")
fn executable_location() -> Result[(String, String), NativeProcessImageIssue] {
  Err(Open("process image path unavailable"))
}

///|
fn hash_executable_image(
  reader : @filesystem.Reader,
  max_bytes : Int64,
  max_chunk_bytes : Int32,
) -> Result[String, NativeProcessImageIssue] {
  let hash = @sha.hasher()
  let mut total = 0L
  while true {
    guard reader.next(max_chunk_bytes) is Ok(chunk) else {
      return Err(Read("process image read failed"))
    }
    total += chunk.bytes.length().to_int64()
    if total > max_bytes {
      return Err(CapacityExceeded)
    }
    @sha.update(hash, chunk.bytes) catch {
      _ => return Err(Read("process image hash failed"))
    }
    if chunk.eof {
      break
    }
  }
  if total == 0L {
    return Err(EmptyImage)
  }
  Ok("sha256:" + @sha.finish_hex(hash)) catch {
    _ => Err(Read("process image hash failed"))
  }
}

///|
pub fn current_executable_cid(
  max_bytes : Int64,
  max_chunk_bytes : Int32,
) -> Result[String, NativeProcessImageIssue] {
  if max_bytes < 1L || max_chunk_bytes < 1 || max_chunk_bytes > 1048576 {
    return Err(InvalidLimit)
  }
  let (directory, name) = match executable_location() {
    Ok(location) => location
    Err(issue) => return Err(issue)
  }
  guard @filesystem.open_root(directory) is Ok(root) else {
    return Err(Open("process image directory unavailable"))
  }
  defer ignore(root.close())
  guard root.inspect_file_generation(name) is Ok(Some(generation)) else {
    return Err(Open("process image file unavailable"))
  }
  if generation.size < 1L || generation.size > max_bytes {
    return Err(CapacityExceeded)
  }
  guard root.open_file_reader_with_custody(name, generation) is Ok(reader) else {
    return Err(Open("process image reader unavailable"))
  }
  let result = hash_executable_image(reader, max_bytes, max_chunk_bytes)
  match (result, reader.close()) {
    (Ok(_), Err(_)) => Err(Close("process image close failed"))
    _ => result
  }
}
