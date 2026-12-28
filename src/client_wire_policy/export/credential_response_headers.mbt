///|
extern "js" fn response_header_name_at(
  names : WireValue,
  index : Int32,
) -> WireValue = "(names, index) => names[index]"

///|
extern "js" fn response_header_names_validated(
  validate : WireValue,
  names : FixedArray[String],
) -> Bool = "(validate, names) => !!validate(names)"

///|
/// Snapshot the bounded declaration before calling its installed validator.
#export_name("ownCredentialResponseHeaderNames")
pub fn own_credential_response_header_names(
  names : WireValue,
  validate : WireValue,
  reject : () -> FixedArray[String],
) -> FixedArray[String] {
  guard wire_is_array(names) else { return reject() }
  let size = wire_number(wire_field(names, "length"))
  let count = size.to_int()
  guard count.to_double() == size &&
    @http.credential_http_header_counts(0, count) is Ok(_) else {
    return reject()
  }
  let owned = FixedArray::make(count, "")
  for index in 0..<count {
    let name = response_header_name_at(names, index)
    guard wire_is_text(name) else { return reject() }
    owned[index] = wire_string(name)
  }
  if count > 0 &&
    (
      wire_undefined(validate) ||
      !response_header_names_validated(validate, owned)
    ) {
    return reject()
  }
  owned
}

///|
#export_name("credentialHttpRequestHeaderLimit")
pub fn credential_http_request_header_limit() -> Int32 {
  @http.CREDENTIAL_MAX_REQUEST_HEADER_COUNT
}

///|
pub struct EffectHttpReadLimits {
  response_read_quantum : Int32
  max_reads : Int32
}

///|
extern "js" fn freeze_effect_http_read_limits(
  limits : EffectHttpReadLimits,
) -> EffectHttpReadLimits = "Object.freeze"

///|
/// Shared response pull limits for the installed Effect ports.
#export_name("effectHttpReadLimits")
pub fn effect_http_read_limits() -> EffectHttpReadLimits {
  freeze_effect_http_read_limits({
    response_read_quantum: 16384,
    max_reads: 256,
  })
}
