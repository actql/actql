///|
#export_name("credentialHttpAuthorizationHeaders")
pub fn credential_http_authorization_headers(
  authentication_form : Bool,
  presentation : String,
  secret : String,
) -> FixedArray[FixedArray[String]] {
  if authentication_form {
    return []
  }
  let selection : @http.RestAuth = match presentation {
    "bearer" => @http.rest_bearer_auth()
    "kintone-api-token" => @http.rest_auth("x-cybozu-api-token", "").unwrap()
    _ => abort("invalid admitted credential presentation")
  }
  let (name, prefix) = selection.header()
  [[name, prefix + secret]]
}

///|
#export_name("credentialHttpBearerPrefix")
pub fn credential_http_bearer_prefix() -> String {
  @http.rest_bearer_auth().header().1
}
