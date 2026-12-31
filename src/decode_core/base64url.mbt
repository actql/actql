///|
/// Check the canonical unpadded Base64url spelling of exactly 64 bytes.
pub fn canonical_base64url_64_bytes(value : String) -> Bool {
  if value.length() != 86 {
    return false
  }
  for character in value.iter() {
    if !((character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9') ||
      character == '-' ||
      character == '_') {
      return false
    }
  }
  let terminal = value[value.length() - 1]
  terminal == 'A' || terminal == 'Q' || terminal == 'g' || terminal == 'w'
}
