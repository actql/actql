///|
#export_name("credentialHttpAuthorizationHeaders")
pub fn credential_http_authorization_headers(
  presentation : String,
  secret : String,
) -> FixedArray[FixedArray[String]] {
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

///|
#export_name("credentialTokenFits")
pub fn credential_token_fits(token : String, maximum : Double) -> Bool {
  @http.credential_token_fits(token, maximum)
}

///|
#export_name("modelHttpCredentialEnvironmentValid")
pub fn model_http_credential_environment_valid(name : String) -> Bool {
  @http.valid_model_http_credential_environment(name)
}

///|
#export_name("registeredSdkRequestHeaderCountValid")
pub fn registered_sdk_request_header_count_valid(count : Double) -> Bool {
  @http.registered_sdk_request_header_count_valid(count)
}

///|
#export_name("validCredentialGrantCid")
pub fn valid_credential_grant_cid(cid : String) -> Bool {
  @policy.wire_cid(cid)
}

///|
extern "js" fn effect_millisecond_is_safe_integer(value : Double) -> Bool = "Number.isSafeInteger"

///|
fn effect_authorization_remaining(
  expires_at : Double,
  observed : Double,
) -> Double {
  guard effect_millisecond_is_safe_integer(expires_at) &&
    effect_millisecond_is_safe_integer(observed) &&
    observed < expires_at else {
    return 0.0
  }
  let remaining = expires_at - observed
  if effect_millisecond_is_safe_integer(remaining) {
    remaining
  } else {
    0.0
  }
}

///|
pub struct EffectHttpOriginalBinding {
  credentialReference : String
  matchRequest : (
    String,
    String,
    String,
    FixedArray[String],
    FixedArray[String],
    String,
  ) -> String?
  authorizationHeader : (String, Double) -> FixedArray[String]?
  remainingAuthorizationMilliseconds : (Double, Double) -> Double
}

///|
#export_name("effectHttpOriginal")
pub fn effect_http_original(
  origin : String,
  resource_origin : String,
  path : String,
  verb_name : String,
  credential_environment : String?,
  site_key : String,
  body : String,
  limit : Double,
  headers : FixedArray[FixedArray[String]],
  authentication_name : String?,
  authentication_prefix : String?,
) -> EffectHttpOriginalBinding? {
  let credentialReference = credential_environment.unwrap_or(site_key)
  let authentication = match (authentication_name, authentication_prefix) {
    (Some(name), Some(prefix)) => @http.rest_auth(name, prefix)
    _ => Some(@http.rest_bearer_auth())
  }
  let declared = []
  for pair in headers {
    guard pair.length() == 2 else { return None }
    declared.push((pair[0], pair[1]))
  }
  guard authentication is Some(authentication) &&
    @http.effect_http_original(
      origin, resource_origin, path, verb_name, credentialReference, body, limit,
      declared,
    )
    is Some(original) &&
    original.bind_authentication(authentication) is Some(authorize) else {
    return None
  }
  Some({
    credentialReference,
    matchRequest: (url, secret, verb, names, values, wire) => {
      if original.matches(url, secret, verb, names, values, wire) {
        Some(verb)
      } else {
        None
      }
    },
    authorizationHeader: (token, maximum) => {
      authorize(token, maximum).map(header => [header.0, header.1])
    },
    remainingAuthorizationMilliseconds: effect_authorization_remaining,
  })
}
