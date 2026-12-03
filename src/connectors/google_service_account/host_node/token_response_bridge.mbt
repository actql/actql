///|
#export_name("googleServiceAccountReadTokenResponse")
pub fn google_service_account_read_token_response(
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_token_bytes : Int32,
  max_lifetime_seconds : Int32,
  max_scopes : Int32,
  max_scope_bytes : Int32,
) -> Result[@catalog.TokenResponse, @catalog.TokenResponseIssue] {
  @catalog.read_service_account_token_response(status, body, {
    max_bytes,
    max_nodes,
    max_depth,
    max_token_bytes,
    max_lifetime_seconds,
    max_scopes,
    max_scope_bytes,
  })
}

///|
#export_name("googleServiceAccountTokenResponseAccessToken")
pub fn google_service_account_token_response_access_token(
  response : @catalog.TokenResponse,
) -> String {
  @catalog.token_response_access_token(response)
}

///|
#export_name("googleServiceAccountTokenResponseLifetimeSeconds")
pub fn google_service_account_token_response_lifetime_seconds(
  response : @catalog.TokenResponse,
) -> Int32 {
  @catalog.token_response_lifetime_seconds(response)
}

///|
pub fn google_service_account_token_response_scopes(
  response : @catalog.TokenResponse,
) -> Array[String]? {
  @catalog.token_response_scopes(response)
}

///|
#export_name("googleServiceAccountTokenResponseScopes")
pub fn google_service_account_token_response_scopes__js(
  js_arg_0 : @catalog.TokenResponse,
) -> FixedArray[String]? {
  let js_boundary_export_result = google_service_account_token_response_scopes(
    js_arg_0,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
