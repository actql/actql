///|
/// A command, environment entry or Host callback supplies the same visible
/// ASCII credential. Whitespace stripping belongs to the file reader.
pub fn credential_token_fits(token : String, maximum : Double) -> Bool {
  !token.is_empty() &&
  token.length().to_double() <= maximum &&
  token.iter().all(unit => unit >= '!' && unit <= '~')
}

///|
/// The registered SDK's existing bound on captured request header fields.
pub const MODEL_REGISTERED_SDK_REQUEST_HEADER_COUNT : Int32 = 64

///|
pub fn registered_sdk_request_header_count_valid(count : Double) -> Bool {
  count > 0.0 &&
  count <= MODEL_REGISTERED_SDK_REQUEST_HEADER_COUNT.to_double() &&
  count == count.floor()
}

///|
/// The original HTTP request uses the same installation limits before the
/// SDK captures it and again when the physical backend binds it.
pub fn model_http_request_limits_fit(
  body_bytes : Double,
  header_bytes : Double,
  header_count : Double,
) -> Bool {
  model_http_request_limit(body_bytes) &&
  model_http_request_limit(header_bytes) &&
  registered_sdk_request_header_count_valid(header_count)
}

///|
fn model_http_request_limit(value : Double) -> Bool {
  value > 0.0 && value <= 2147483647.0 && value == value.floor()
}

///|
/// Count wire bytes or header fields measured by the adapter. A negative result
/// refuses the same request before it can enter the physical transport.
pub fn model_http_request_bounded_total(
  limit : Double,
  previous : Double,
  incoming : Double,
) -> Double {
  let total = previous + incoming
  if total <= limit {
    total
  } else {
    -1.0
  }
}

///|
/// Validate the name of a Model HTTP installation's environment reference.
/// The reference is configuration data. Its value is read at the physical port.
pub fn valid_model_http_credential_environment(name : String) -> Bool {
  if name.is_empty() || name.length() > 256 {
    return false
  }
  for index, c in name {
    if !((c >= 'A' && c <= 'Z') ||
      c == '_' ||
      (index > 0 && c >= '0' && c <= '9')) {
      return false
    }
  }
  true
}

///|
/// Validate the registered SDK's original credential position. Ordinary
/// captured request headers have a different policy for authorization.
pub fn registered_sdk_credential_wire_position_valid(
  header : String,
  prefix : String,
  placeholder : String,
  maximum : Double,
) -> Bool {
  guard !header.is_empty() && header.length() <= 64 else { return false }
  for index, c in header {
    if !(c >= 'a' && c <= 'z') &&
      !(index > 0 && ((c >= '0' && c <= '9') || c == '-')) {
      return false
    }
  }
  match header {
    "connection"
    | "content-length"
    | "expect"
    | "host"
    | "proxy-authorization"
    | "proxy-connection"
    | "te"
    | "trailer"
    | "transfer-encoding"
    | "upgrade" => return false
    _ => ()
  }
  if !prefix.is_empty() {
    guard prefix.length() >= 2 &&
      prefix.length() <= 17 &&
      prefix.has_suffix(" ") else {
      return false
    }
    for index, c in prefix {
      let letter = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
      if index < prefix.length() - 1 &&
        !letter &&
        !(index > 0 && ((c >= '0' && c <= '9') || c == '_' || c == '-')) {
        return false
      }
    }
  }
  credential_token_fits(placeholder, 64.0) &&
  maximum > 0.0 &&
  maximum <= 4096.0 &&
  maximum == maximum.floor()
}

///|
/// Fold the original request header into the selected placeholder position.
/// A negative one is unselected. A negative two is a foreign or duplicate
/// placeholder, after which the transport must refuse the original request.
pub fn registered_sdk_credential_header_position(
  selected : Int32,
  position : Int32,
  header : String,
  marker : String,
  name : String,
  value : String,
) -> Int32 {
  if name.to_lower() != header {
    selected
  } else if selected == -1 && value == marker {
    position
  } else {
    -2
  }
}

///|
/// The original marker and replacement are ASCII. The transport measures
/// the other headers in wire bytes before lending this one credential.
pub fn registered_sdk_credential_replacement(
  token : String,
  token_maximum : Double,
  marker : String,
  prefix : String,
  header_bytes : Double,
  header_maximum : Double,
) -> String? {
  guard credential_token_fits(token, token_maximum) &&
    header_bytes -
    marker.length().to_double() +
    prefix.length().to_double() +
    token.length().to_double() <=
    header_maximum else {
    return None
  }
  Some(prefix + token)
}

///|
/// Preserve declared order. An explicit Accept replaces the default. The
/// installed operation owns the JSON media type for methods with a body.
pub fn credential_exchange_headers(
  declared : Array[(String, String)],
  verb : Method,
) -> Array[(String, String)] {
  let fields = declared.copy()
  if !fields.any(header => header.0 == "accept") {
    fields.push(("accept", "application/json"))
  }
  if !(verb is (Get | Delete)) {
    fields.push(("content-type", "application/json"))
  }
  fields
}

///|
/// The grant and its original use are held by the Credential owner. This
/// projection binds the physical prepare call before any secret is borrowed.
pub struct EffectHttpOriginal {
  priv endpoint : String
  priv verb : Method
  priv secret_path : String
  priv body : String
  priv headers : Array[(String, String)]
}

///|
pub fn effect_http_original(
  origin : String,
  resource_origin : String,
  path : String,
  verb_name : String,
  secret_path : String,
  body : String,
  max_request_bytes : Double,
  declared : Array[(String, String)],
) -> EffectHttpOriginal? {
  guard origin.has_prefix("https://") &&
    origin == resource_origin &&
    credential_method(verb_name) is Some(verb) &&
    max_request_bytes >= body.length().to_double() &&
    max_request_bytes <= 2147483647.0 &&
    max_request_bytes == max_request_bytes.floor() &&
    @utf8.encode(body).length().to_double() <= max_request_bytes else {
    return None
  }
  if verb is Delete && (!body.is_empty() || max_request_bytes != 0.0) {
    return None
  }
  Some({
    endpoint: origin + path,
    verb,
    secret_path,
    body,
    headers: credential_exchange_headers(declared, verb),
  })
}

///|
/// The same original selects the credential or refuses it before any secret
/// is borrowed. Header order and the provider's authentication stay bound.
pub fn EffectHttpOriginal::bind_authentication(
  self : Self,
  authentication : RestAuth,
) -> ((String, Double) -> (String, String)?)? {
  let (name, prefix) = authentication.header()
  let normalized = name.to_lower()
  guard !self.headers.any(header => header.0.to_lower() == normalized) else {
    return None
  }
  Some((token, maximum) => {
    if credential_token_fits(token, maximum) {
      Some((name, prefix + token))
    } else {
      None
    }
  })
}

///|
pub fn EffectHttpOriginal::matches(
  self : Self,
  url : String,
  selection : String,
  verb_name : String,
  names : FixedArray[String],
  values : FixedArray[String],
  body : String,
) -> Bool {
  guard self.endpoint == url &&
    self.secret_path == selection &&
    self.verb.name() == verb_name &&
    self.body == body &&
    names.length() == self.headers.length() &&
    values.length() == names.length() else {
    return false
  }
  for index, pair in self.headers {
    if pair.0 != names[index] || pair.1 != values[index] {
      return false
    }
  }
  true
}
