///|
#borrow(client, encoded_method, url, target, headers, body, installation, capture, credential_line)
extern "C" fn get_local_preparation_ffi(
  client : Client,
  encoded_method : Bytes,
  method_length : Int32,
  url : Bytes,
  url_length : Int32,
  target : Bytes,
  target_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  body : Bytes,
  body_length : Int32,
  installation : @filesystem.PrivateFileProjection,
  expires_at_milliseconds : Int64,
  capture_headers : Bool,
  capture : @io.CredentialResponseHeaderCapture,
  feed : FuncRef[(@io.CredentialResponseHeaderCapture, Bytes) -> Unit],
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
) -> Int32 = "actql_native_http_client_get_local_preparation"

///|
/// Read-only Local preparation uses the original private-root installation,
/// never a newly resolved path or caller-authored generation. Ordinary bearer
/// requests retain their existing rotation behavior. Host authorization,
/// durable use claims and cancellation remain the credential Owner's duties.
pub fn Client::get_local_preparation(
  self : Client,
  url : String,
  installation : @filesystem.PrivateFileProjection,
  expires_at_milliseconds : Int64,
  request_target~ : @io.CredentialRequestTarget? = None,
  request_headers~ : @io.CredentialRequestHeaders? = None,
  response_headers~ : @io.CredentialResponseHeaderNames? = None,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  if !url.has_prefix("https://") ||
    url.length() > 8192 ||
    url.contains("\u{0}") ||
    expires_at_milliseconds < 1L {
    return Err(InvalidRequest)
  }
  let encoded_method = b"GET"
  guard encode_headers(native_credential_request_headers(request_headers, Get))
    is Some(headers) else {
    return Err(InvalidRequest)
  }
  let body = b""
  let encoded_url = @utf8.encode(url)
  let encoded_target = request_target
    .map(target => @utf8.encode(target.text()))
    .unwrap_or(b"")
  let declaration = response_headers.unwrap_or(
    @io.credential_response_header_names([]).unwrap(),
  )
  let capture = declaration.capture()
  match
    get_local_preparation_ffi(
      self,
      encoded_method,
      encoded_method.length(),
      encoded_url,
      encoded_url.length(),
      encoded_target,
      encoded_target.length(),
      headers,
      headers.length(),
      body,
      body.length(),
      installation,
      expires_at_milliseconds,
      !declaration.names().is_empty(),
      capture,
      fn(state, line) { state.accept(line) },
      native_bearer_header_line,
      native_bearer_header_name_length,
      native_bearer_header_line.length(),
    ) {
    0 => receive_native_response(self, capture)
    1 => Err(CapacityExceeded)
    2 => Err(Cancelled)
    3 => Err(Closed)
    4 => Err(DeadlineExpired)
    5 => Err(CredentialUnavailable)
    6 => Err(InvalidRequest)
    _ => Err(Transport(decode_message(client_error_ffi(self))))
  }
}
