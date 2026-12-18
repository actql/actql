///|
#cfg(any(target="native", target="js"))
fn[E] visit_file_name_stream(
  maximum : Int64,
  next : () -> Result[BytesView?, NativeFilesystemIssue],
  visit : (String) -> Result[Unit, E],
) -> Result[Result[Unit, E], NativeFilesystemIssue] {
  for remaining = maximum; ; remaining = remaining - 1L {
    let name_bytes = match next() {
      Ok(None) => return Ok(Ok(()))
      Ok(Some(bytes)) => bytes
      Err(issue) => return Err(issue)
    }
    guard remaining > 0L else { return Err(CapacityExceeded) }
    guard name_bytes.length() <= 255 else { return Err(InvalidName) }
    let name = @utf8.decode(name_bytes) catch { _ => return Err(InvalidName) }
    guard valid_file_component(name) else { return Err(InvalidName) }
    if visit(name) is Err(issue) {
      return Ok(Err(issue))
    }
  }
}
