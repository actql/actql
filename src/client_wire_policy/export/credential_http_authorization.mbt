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
#export_name("modelHttpRequestLimitsFit")
pub fn model_http_request_limits_fit(
  body_bytes : Double,
  header_bytes : Double,
  header_count : Double,
) -> Bool {
  @http.model_http_request_limits_fit(body_bytes, header_bytes, header_count)
}

///|
#export_name("modelHttpRequestBoundedTotal")
pub fn model_http_request_bounded_total(
  limit : Double,
  previous : Double,
  incoming : Double,
) -> Double {
  @http.model_http_request_bounded_total(limit, previous, incoming)
}

///|
#export_name("registeredSdkCredentialWirePositionValid")
pub fn registered_sdk_credential_wire_position_valid(
  header : String,
  prefix : String,
  placeholder : String,
  maximum : Double,
) -> Bool {
  @http.registered_sdk_credential_wire_position_valid(
    header, prefix, placeholder, maximum,
  )
}

///|
#export_name("registeredSdkCredentialHeaderPosition")
pub fn registered_sdk_credential_header_position(
  selected : Int32,
  position : Int32,
  header : String,
  marker : String,
  name : String,
  value : String,
) -> Int32 {
  @http.registered_sdk_credential_header_position(
    selected, position, header, marker, name, value,
  )
}

///|
#export_name("registeredSdkCredentialReplacement")
pub fn registered_sdk_credential_replacement(
  token : String,
  token_maximum : Double,
  marker : String,
  prefix : String,
  header_bytes : Double,
  header_maximum : Double,
) -> String? {
  @http.registered_sdk_credential_replacement(
    token, token_maximum, marker, prefix, header_bytes, header_maximum,
  )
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
extern "js" fn effect_resolve_secret(
  secret : WireValue,
  finalize : (WireValue) -> FixedArray[String],
) -> WireValue = "(secret, finalize) => Promise.resolve(secret).then(finalize)"

///|
fn[T] refuse_effect_http(refuse : (String) -> Unit, code : String) -> T {
  refuse(code)
  abort("Effect HTTP refusal callback returned")
}

///|
pub struct EffectHttpPreparedBinding {
  verb : String
  remaining : Double
  physical : WireValue
  assertCurrent : (() -> Unit) -> Unit
  authorize : (() -> Double, (String, Double) -> WireValue, () -> Unit) -> WireValue
}

///|
pub struct EffectHttpOriginalBinding {
  credentialReference : String
  prepareRequest : (
    String,
    String,
    String,
    FixedArray[String],
    FixedArray[String],
    String,
    Double,
    () -> Double,
    () -> WireValue,
    (String) -> Unit,
  ) -> EffectHttpPreparedBinding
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
    prepareRequest: (
      url,
      secret,
      verb,
      names,
      values,
      wire,
      expires_at,
      now,
      prepare_physical,
      refuse,
    ) => {
      guard original.matches(url, secret, verb, names, values, wire) else {
        return refuse_effect_http(refuse, "ForeignInstalledEffectTransport")
      }
      let physical = prepare_physical()
      let require_remaining = () => {
        let remaining = effect_authorization_remaining(expires_at, now())
        if remaining == 0.0 {
          refuse_effect_http(refuse, "InstalledEffectCredentialExpired")
        } else {
          remaining
        }
      }
      let remaining = require_remaining()
      let assert_current = before_clock => {
        before_clock()
        ignore(require_remaining())
      }
      {
        verb,
        physical,
        remaining,
        assertCurrent: assert_current,
        authorize: (maximum, borrow_secret, before_clock) => {
          let secret = borrow_secret(credentialReference, expires_at)
          effect_resolve_secret(secret, token => {
            assert_current(before_clock)
            guard wire_is_text(token) &&
              authorize(wire_string(token), maximum()) is Some(header) else {
              return refuse_effect_http(
                refuse, "RemoteCredentialSecretUnavailable",
              )
            }
            [header.0, header.1]
          })
        },
      }
    },
  })
}
