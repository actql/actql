///|
/// Return the RFC 6750 b64token length. File material may have one final LF.
/// The caller owns the bounded bytes and their retirement.
pub fn[Buffer] strict_bearer_length(
  bytes : Buffer,
  length : Int32,
  byte_at : (Buffer, Int32) -> Byte,
  from_file~ : Bool,
) -> Int32? {
  let extent = if from_file && length > 0 && byte_at(bytes, length - 1) == b'\n' {
    length - 1
  } else {
    length
  }
  let mut index = 0
  while index < extent && bearer_content_byte(byte_at(bytes, index)) {
    index += 1
  }
  guard index > 0 else { return None }
  while index < extent {
    if byte_at(bytes, index) != b'=' {
      return None
    }
    index += 1
  }
  Some(extent)
}

///|
fn bearer_content_byte(value : Byte) -> Bool {
  (value >= b'A' && value <= b'Z') ||
  (value >= b'a' && value <= b'z') ||
  (value >= b'0' && value <= b'9') ||
  value is (b'-' | b'.' | b'_' | b'~' | b'+' | b'/')
}
