///|
/// Connection strings use their existing bounded header form, including when
/// a separate provider supplies the token after parsing.
pub fn valid_http_connection_credential(
  credential : String,
  connection_string : Bool,
) -> Bool {
  if credential.is_empty() {
    return false
  }
  if !connection_string {
    return !credential.contains_any(chars="\r\n")
  }
  if credential.length() > 8192 {
    return false
  }
  for character in credential {
    if character < '!' || character > '\u00ff' || character == '\u007f' {
      return false
    }
  }
  true
}
