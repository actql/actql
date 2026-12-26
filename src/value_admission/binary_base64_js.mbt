///|
const CANONICAL_BASE64_ALPHABET : Bytes = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/="

///|
/// Write ASCII digits into one fixed-size buffer, so conversion can produce
/// one string without retaining a chain of concatenated strings.
fn encode_canonical_base64_ascii(bytes : BytesView) -> Bytes? {
  let length = bytes.length()
  guard canonical_base64_wire_length(length) is Some(wire_length) &&
    wire_length <= 2147483647L else {
    return None
  }
  let wire = Bytes::makei(wire_length.to_int(), index => {
    let first = index / 4 * 3
    let digit = match index % 4 {
      0 => bytes[first].to_int() >> 2
      1 => {
        let following = if first + 1 < length {
          bytes[first + 1].to_int()
        } else {
          0
        }
        ((bytes[first].to_int() & 3) << 4) | (following >> 4)
      }
      2 =>
        if first + 1 < length {
          let following = if first + 2 < length {
            bytes[first + 2].to_int()
          } else {
            0
          }
          ((bytes[first + 1].to_int() & 15) << 2) | (following >> 6)
        } else {
          64
        }
      _ => if first + 2 < length { bytes[first + 2].to_int() & 63 } else { 64 }
    }
    CANONICAL_BASE64_ALPHABET[digit]
  })
  Some(wire)
}
