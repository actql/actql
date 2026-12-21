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

///|
extern "js" fn public_http_error_wire(
  status : Int32,
  code : String,
) -> WireValue = "(status, code) => ({status, code})"

///|
#export_name("clientPublicHttpError")
pub fn client_public_http_error(code : String) -> WireValue {
  let (status, public_code) = @policy.client_public_http_error(code)
  public_http_error_wire(status, public_code)
}
