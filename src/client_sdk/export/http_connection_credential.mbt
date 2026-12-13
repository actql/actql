///|
#export_name("validHttpConnectionCredential")
pub fn valid_http_connection_credential(
  credential : JsonData,
  connection_string : Bool,
) -> Bool {
  credential.is_string() &&
  @client.valid_http_connection_credential(
    credential.as_text(),
    connection_string,
  )
}
