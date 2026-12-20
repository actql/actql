///|
#export_name("acceptedCredentialHttpStatus")
pub fn accepted_credential_http_status(
  accepted : Bool,
  status : () -> Double,
  requested_range : Bool,
) -> Bool {
  @http.accepted_credential_http_status(accepted, status, requested_range)
}

///|
#export_name("clientErrorHttpStatus")
pub fn client_error_http_status(code : String) -> Int32 {
  @policy.client_error_http_status(code)
}
