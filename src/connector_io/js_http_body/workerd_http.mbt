///|
/// Fetch cannot enforce a caller-selected trust store, socket address or
/// separate connection deadline. Never substitute platform defaults for them.
pub fn workerd_http_admission(
  custom_ca : Bool,
  pinned_address : Bool,
  connect_deadline : Bool,
) -> Result[Unit, JsOriginalHttpIssue] {
  if custom_ca || pinned_address || connect_deadline {
    Err(InvalidOriginalHttpRequest)
  } else {
    Ok(())
  }
}

///|
pub fn source_http_chunk_extent(max_response_bytes : Int32) -> Int32 {
  Int32::min(4096, max_response_bytes)
}
