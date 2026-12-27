///|
type NativeHttpLibraryLoadFailure

///|
pub fn NativeHttpLibraryLoadFailure::issue(
  _self : NativeHttpLibraryLoadFailure,
) -> NativeHttpIssue {
  UnsupportedTarget
}

///|
pub fn NativeHttpLibraryLoadFailure::retry_cleanup(
  _self : NativeHttpLibraryLoadFailure,
) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
type NativeHttpClientCreateFailure

///|
pub fn NativeHttpClientCreateFailure::issue(
  _self : NativeHttpClientCreateFailure,
) -> NativeHttpIssue {
  UnsupportedTarget
}

///|
pub fn NativeHttpClientCreateFailure::retry_cleanup(
  _self : NativeHttpClientCreateFailure,
) -> Result[Library, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
type Library

///|
type Client

///|
pub fn load_library(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeHttpIssue] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(InvalidConfiguration)
  }
  ignore(@utf8.encode(""))
  Err(UnsupportedTarget)
}

///|
pub fn Library::version(_self : Library) -> String {
  ""
}

///|
pub fn Library::decode_gzip(
  _self : Library,
  _input : Bytes,
  _max_decoded_bytes : Int32,
) -> Result[Bytes, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::incremental_bearer_post_supported(_self : Library) -> Bool {
  false
}

///|
pub fn Library::create_client(
  _self : Library,
  ca_path : String,
  certificate_path : String,
  key_path : String,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpIssue] {
  ignore(ca_path)
  ignore(certificate_path)
  ignore(key_path)
  ignore(max_response_bytes)
  ignore(connect_timeout_ms)
  ignore(operation_timeout_ms)
  Err(UnsupportedTarget)
}

///|
pub fn Library::create_authenticated_client(
  _self : Library,
  _ca_path : String,
  _authentication : NativeHttpAuthentication,
  _max_response_bytes : Int64,
  _connect_timeout_ms : Int32,
  _operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::post_json(
  _self : Client,
  url : String,
  body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  ignore(url)
  ignore(body)
  Err(UnsupportedTarget)
}

///|
pub fn Client::request(
  _self : Client,
  _verb : NativeHttpMethod,
  _url : String,
  _headers : Array[NativeHttpHeader],
  _body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::request_bearer_file(
  _self : Client,
  _verb : NativeHttpMethod,
  _url : String,
  _headers : Array[NativeHttpHeader],
  _body : Bytes,
  _secret_path : String,
  _expires_at_milliseconds : Int64,
  request_target~ : @io.CredentialRequestTarget? = None,
  response_headers~ : @io.CredentialResponseHeaderNames? = None,
  max_secret_bytes~ : Int32 = 8192,
  before_send~ : () -> Bool = () => true,
  adopted_ca~ : Bytes? = None,
  direct_origin~ : Bool = false,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  ignore(request_target)
  ignore(response_headers)
  ignore(max_secret_bytes)
  ignore(before_send)
  ignore(adopted_ca)
  ignore(direct_origin)
  Err(UnsupportedTarget)
}

///|
pub fn Client::request_with_bearer(
  _self : Client,
  _verb : NativeHttpMethod,
  _url : String,
  _headers : Array[NativeHttpHeader],
  _body : Bytes,
  _credential : NativeHttpBearer,
  _expires_at_milliseconds : Int64,
  request_target~ : @io.CredentialRequestTarget? = None,
  response_headers~ : @io.CredentialResponseHeaderNames? = None,
  max_secret_bytes~ : Int32 = 8192,
  max_response_bytes~ : Int32? = None,
  before_send~ : () -> Bool = () => true,
  adopted_ca~ : Bytes? = None,
  direct_origin~ : Bool = false,
  authentication~ : @io.RestAuth = @io.rest_bearer_auth(),
  keyed_deadline~ : Bool = false,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  ignore(request_target)
  ignore(response_headers)
  ignore(max_secret_bytes)
  ignore(max_response_bytes)
  ignore(before_send)
  ignore(adopted_ca)
  ignore(direct_origin)
  ignore(authentication)
  ignore(keyed_deadline)
  Err(UnsupportedTarget)
}

///|
pub fn Client::get_bearer_file(
  _self : Client,
  url : String,
  secret_path : String,
  expires_at_milliseconds : Int64,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  ignore(url)
  ignore(secret_path)
  ignore(expires_at_milliseconds)
  Err(UnsupportedTarget)
}

///|
pub fn Client::start_bearer_post(
  _self : Client,
  _url : String,
  _headers : Array[NativeHttpHeader],
  _body : Bytes,
  _secret_path : String,
  _expires_at_milliseconds : Int64,
) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
type ProjectedJsonPostHeaders

///|
pub fn projected_json_post_headers(
  _credential_name : String,
  _credential_prefix : String,
  _provider_header : (String, String)?,
) -> ProjectedJsonPostHeaders? {
  None
}

///|
pub fn Client::start_projected_json_post(
  _self : Client,
  _url : String,
  _headers : ProjectedJsonPostHeaders,
  _body : Bytes,
  _credential : @filesystem.PrivateFileProjection,
  _expires_at_milliseconds : Int64,
) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::close_bearer_post_in_original_scope(
  _self : Client,
) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::poll_bearer_post(
  _self : Client,
  wait_milliseconds~ : Int32 = 0,
) -> Result[NativeHttpResponse?, NativeHttpIssue] {
  ignore(wait_milliseconds)
  Err(UnsupportedTarget)
}

///|
pub fn Client::poll_measured_bearer_post(
  _self : Client,
  _sizes : FixedArray[Int64],
  wait_milliseconds~ : Int32 = 0,
) -> Result[NativeHttpResponse?, NativeHttpIssue] {
  ignore(wait_milliseconds)
  Err(UnsupportedTarget)
}

///|
pub fn Client::cancel(_self : Client) -> Bool {
  false
}

///|
pub fn Client::uses_library(_self : Client, _library : Library) -> Bool {
  false
}

///|
pub fn Client::response_limit(_self : Client) -> Result[Int64, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::close(_self : Client) -> Bool {
  false
}

///|
pub fn load_library_with_custody(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeHttpLibraryLoadError] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn load_command_model_library_with_custody(
  _member : @filesystem.NativeObservedComponentMember,
  _diagnostic_ceiling : Int32,
) -> Result[Library, NativeHttpLibraryLoadError] {
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Library::create_client_with_custody(
  _self : Library,
  _ca_path : String,
  _certificate_path : String,
  _key_path : String,
  _max_response_bytes : Int64,
  _connect_timeout_ms : Int32,
  _operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Library::create_authenticated_client_with_custody(
  _self : Library,
  _ca_path : String,
  _authentication : NativeHttpAuthentication,
  _max_response_bytes : Int64,
  _connect_timeout_ms : Int32,
  _operation_timeout_ms : Int32,
  system_roots~ : Bool = false,
) -> Result[Client, NativeHttpClientCreateError] {
  ignore(system_roots)
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Library::create_projected_bearer_client_with_custody(
  _self : Library,
  _ca_path : String,
  _max_response_bytes : Int64,
  _connect_timeout_ms : Int32,
  _operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Library::close_checked(_self : Library) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::close_checked(_self : Client) -> Result[Unit, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::create_adopted_mtls_client_with_custody(
  _self : Library,
  _max_response_bytes : Int64,
  _connect_timeout_ms : Int32,
  _operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  Err(RefusedBeforeAcquisition(UnsupportedTarget))
}

///|
pub fn Client::request_with_adopted_mtls(
  _self : Client,
  _original : NativeHttpAdoptedMtls,
  _verb : NativeHttpMethod,
  _url : String,
  _headers : Array[NativeHttpHeader],
  _body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Client::read_http_credential_file(
  _self : Self,
  _path : String,
  _maximum_bytes : Int32,
) -> Result[Bytes, NativeHttpIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn clear_native_http_credential(_bytes : Bytes) -> Unit {
  ()
}

///|
pub fn Client::credential_file_returned(_self : Self) -> Bool {
  false
}
