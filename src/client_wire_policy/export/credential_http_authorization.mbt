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
    "bearer" => Bearer
    "kintone-api-token" => KintoneApiToken
    _ => abort("invalid admitted credential presentation")
  }
  let (name, prefix) = selection.header()
  [[name, prefix + secret]]
}

///|
#export_name("credentialHttpBearerPrefix")
pub fn credential_http_bearer_prefix() -> String {
  let auth : @http.RestAuth = Bearer
  auth.header().1
}
