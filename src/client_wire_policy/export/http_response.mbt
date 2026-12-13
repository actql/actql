///|
#export_name("acceptedCredentialHttpStatus")
pub fn accepted_credential_http_status(
  accepted : Bool,
  status : () -> Double,
  requested_range : Bool,
) -> Bool {
  @http.accepted_credential_http_status(accepted, status, requested_range)
}
