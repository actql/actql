///|
pub(all) enum InstalledHttpSourceBase64Issue {
  InvalidEncoding
  BodyLimit
  Capacity
}

///|
/// The original Read funds the construction quote before allocating the
/// decoded body and the canonical encoding used to check the adopted text.
pub fn InstalledHttpSourceAdoption::decode_base64_body(
  self : Self,
  encoded : String,
  maximum_bytes : Int32,
  quote : (Int32, Int32) -> @execution.ExecutionCapacity?,
) -> Result[Bytes, InstalledHttpSourceBase64Issue] {
  let units = encoded.length()
  guard units % 4 == 0 else { return Err(InvalidEncoding) }
  let padding = if encoded.has_suffix("==") {
    2
  } else if encoded.has_suffix("=") {
    1
  } else {
    0
  }
  let size = units / 4 * 3 - padding
  guard size <= maximum_bytes else { return Err(BodyLimit) }
  guard quote(size, units) is Some(capacity) &&
    (self.fund)(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(Capacity)
  }
  let body = @base64.decode(encoded[:]) catch {
    _ => return Err(InvalidEncoding)
  }
  guard @base64.encode(body.exact_view()) == encoded else {
    return Err(InvalidEncoding)
  }
  Ok(body)
}
