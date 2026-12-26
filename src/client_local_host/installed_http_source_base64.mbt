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
  decode_funded_installed_http_base64(encoded, maximum_bytes, quote, self.fund)
}

///|
pub fn decode_funded_installed_http_base64(
  encoded : String,
  maximum_bytes : Int32,
  quote : (Int32, Int32) -> @execution.ExecutionCapacity?,
  fund : (Int64, Int64) -> Bool,
) -> Result[Bytes, InstalledHttpSourceBase64Issue] {
  let size = match installed_http_base64_extent(encoded, maximum_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard quote(size, encoded.length()) is Some(capacity) &&
    fund(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(Capacity)
  }
  decode_canonical_installed_http_base64(encoded)
}

///|
/// Fund the simultaneous retention of all selected bodies before decoding the
/// first one. The connector supplies the declaration quote for their extents.
pub fn InstalledHttpSourceAdoption::decode_base64_bodies(
  self : Self,
  encoded : Array[String],
  maximum_bytes : Int32,
  quote : (Array[Int32], Int32) -> @execution.ExecutionCapacity?,
) -> Result[Array[Bytes], InstalledHttpSourceBase64Issue] {
  let sizes = []
  let mut units = 0
  for body in encoded {
    guard body.length() <= 2147483647 - units else { return Err(BodyLimit) }
    match installed_http_base64_extent(body, maximum_bytes) {
      Ok(size) => sizes.push(size)
      Err(issue) => return Err(issue)
    }
    units += body.length()
  }
  guard quote(sizes, units) is Some(capacity) &&
    (self.fund)(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(Capacity)
  }
  let bodies = []
  for body in encoded {
    match decode_canonical_installed_http_base64(body) {
      Ok(value) => bodies.push(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok(bodies)
}

///|
fn installed_http_base64_extent(
  encoded : String,
  maximum_bytes : Int32,
) -> Result[Int32, InstalledHttpSourceBase64Issue] {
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
  Ok(size)
}

///|
fn decode_canonical_installed_http_base64(
  encoded : String,
) -> Result[Bytes, InstalledHttpSourceBase64Issue] {
  let body = @base64.decode(encoded[:]) catch {
    _ => return Err(InvalidEncoding)
  }
  guard @base64.encode(body.exact_view()) == encoded else {
    return Err(InvalidEncoding)
  }
  Ok(body)
}
