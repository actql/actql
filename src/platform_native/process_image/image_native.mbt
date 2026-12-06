///|
extern "C" fn executable_path() -> Bytes = "moonbit_rt_get_current_exe"

///|
#borrow(path, output)
extern "C" fn canonical_executable_path(
  path : Bytes,
  output : FixedArray[Byte],
) -> UInt64 = "realpath"

///|
fn executable_location() -> Result[(String, String), NativeProcessImageIssue] {
  let path = executable_path()
  guard !path.is_empty() else {
    return Err(Open("process image path unavailable"))
  }
  // PATH_MAX on the supported macOS and Linux targets is at most 4096.
  let output = FixedArray::make(4096, b'\x00')
  guard canonical_executable_path(path + b"\x00", output) != 0UL else {
    return Err(Open("process image path unavailable"))
  }
  let bytes = Bytes::from_iter(
    output.iter().take_while(byte => byte != b'\x00'),
  )
  let name = @utf8.decode(bytes) catch {
    _ => return Err(Open("process image path is not UTF-8"))
  }
  guard name.rev_find("/") is Some(separator) else {
    return Err(Open("process image filename unavailable"))
  }
  Ok((name[:separator + 1].to_owned(), name[separator + 1:].to_owned()))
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
