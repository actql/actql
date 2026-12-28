///|
struct NativeHttpLibraryLoadFailure {
  original_issue : NativeHttpIssue
  mut library : Library?
}

///|
pub fn NativeHttpLibraryLoadFailure::issue(
  self : NativeHttpLibraryLoadFailure,
) -> NativeHttpIssue {
  self.original_issue
}

///|
/// A failed init or unconfirmed unload remains pending on the same Library.
/// There is no load retry, replacement handle or successful-runtime close here.
pub fn NativeHttpLibraryLoadFailure::retry_cleanup(
  self : NativeHttpLibraryLoadFailure,
) -> Result[Unit, NativeHttpIssue] {
  guard self.library is Some(original) else { return Ok(()) }
  match retire_failed_http_library(original) {
    Ok(_) => {
      self.library = None
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
struct NativeHttpClientCreateFailure {
  original_issue : NativeHttpIssue
  original_library : Library
  mut client : Client?
}

///|
pub fn NativeHttpClientCreateFailure::issue(
  self : NativeHttpClientCreateFailure,
) -> NativeHttpIssue {
  self.original_issue
}

///|
/// Retire only the rejected Client's owned paths/response/diagnostic storage.
/// The original Library reference remains in this carrier through its caller
/// lifetime and is returned explicitly as residual custody, not a cleanup ACK
/// for global libcurl or runtime retirement. No new Library is loaded.
pub fn NativeHttpClientCreateFailure::retry_cleanup(
  self : NativeHttpClientCreateFailure,
) -> Result[Library, NativeHttpIssue] {
  guard self.client is Some(original) else { return Ok(self.original_library) }
  match retire_failed_http_client(self.original_library, original) {
    Ok(_) => {
      self.client = None
      Ok(self.original_library)
    }
    Err(issue) => Err(issue)
  }
}

///|
type Library

///|
type Client

///|
#external
priv type NativeBearerBytes

///|
extern "C" fn native_bearer_byte(
  bytes : NativeBearerBytes,
  index : Int32,
) -> Int32 = "actql_native_http_bearer_byte"

///|
/// Read the bounded native secret in place. The C reader owns its erasure.
let native_bearer_length : FuncRef[(NativeBearerBytes, Int32, Bool) -> Int32] = fn(
  bytes,
  length,
  from_file,
) {
  @io.strict_bearer_length(
    bytes,
    length,
    (bytes, index) => native_bearer_byte(bytes, index).to_byte(),
    from_file~,
  ).unwrap_or(-1)
}

///|
#borrow(path)
extern "C" fn load_library_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
  bearer_length : FuncRef[(NativeBearerBytes, Int32, Bool) -> Int32],
) -> Library = "actql_native_http_load_library"

///|
#borrow(path)
extern "C" fn load_library_with_custody_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
  bearer_length : FuncRef[(NativeBearerBytes, Int32, Bool) -> Int32],
) -> Library = "actql_native_http_load_library_with_custody"

///|
#borrow(library)
extern "C" fn retire_failed_library_ffi(library : Library) -> Int32 = "actql_native_http_retire_failed_library"

///|
#borrow(library, client)
extern "C" fn retire_failed_client_ffi(
  library : Library,
  client : Client,
) -> Int32 = "actql_native_http_retire_failed_client"

///|
fn retire_failed_http_library(
  library : Library,
) -> Result[Unit, NativeHttpIssue] {
  match retire_failed_library_ffi(library) {
    0 => Ok(())
    _ => Err(Transport("HTTP library retirement unconfirmed"))
  }
}

///|
fn retire_failed_http_client(
  library : Library,
  client : Client,
) -> Result[Unit, NativeHttpIssue] {
  match retire_failed_client_ffi(library, client) {
    0 => Ok(())
    _ => Err(Transport("HTTP constructor metadata retirement unconfirmed"))
  }
}

///|
#borrow(library)
extern "C" fn library_ready_ffi(library : Library) -> Bool = "actql_native_http_library_ready"

///|
#borrow(library)
extern "C" fn library_error_ffi(library : Library) -> Bytes = "actql_native_http_library_error"

///|
#borrow(library)
extern "C" fn library_version_ffi(library : Library) -> Bytes = "actql_native_http_library_version"

///|
#borrow(library, ca_path, certificate_path, key_path)
extern "C" fn create_client_ffi(
  library : Library,
  ca_path : Bytes,
  ca_path_length : Int32,
  certificate_path : Bytes,
  certificate_path_length : Int32,
  key_path : Bytes,
  key_path_length : Int32,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Client = "actql_native_http_create_client"

///|
#borrow(library)
extern "C" fn adopted_mtls_supported_ffi(library : Library) -> Bool = "actql_native_http_adopted_mtls_supported"

///|
#borrow(library)
extern "C" fn create_adopted_mtls_client_ffi(
  library : Library,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Client = "actql_native_http_create_adopted_mtls_client"

///|
#borrow(library, ca_path, certificate_path, key_path, bearer_path)
extern "C" fn create_authenticated_client_ffi(
  library : Library,
  ca_path : Bytes,
  ca_path_length : Int32,
  certificate_path : Bytes,
  certificate_path_length : Int32,
  key_path : Bytes,
  key_path_length : Int32,
  bearer_path : Bytes,
  bearer_path_length : Int32,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
  request_bearer : Bool,
) -> Client = "actql_native_http_create_authenticated_client"

///|
#borrow(library, ca_path)
extern "C" fn create_projected_bearer_client_ffi(
  library : Library,
  ca_path : Bytes,
  ca_path_length : Int32,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Client = "actql_native_http_create_projected_bearer_client"

///|
#borrow(client)
extern "C" fn client_ready_ffi(client : Client) -> Bool = "actql_native_http_client_ready"

///|
#borrow(client)
extern "C" fn client_error_ffi(client : Client) -> Bytes = "actql_native_http_client_error"

///|
#borrow(client, url, body, credential_line)
extern "C" fn client_post_json_ffi(
  client : Client,
  url : Bytes,
  url_length : Int32,
  body : Bytes,
  body_length : Int32,
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
) -> Int32 = "actql_native_http_client_post_json"

///|
#borrow(client, verb, url, headers, body, credential_line)
extern "C" fn client_request_ffi(
  client : Client,
  verb : Bytes,
  verb_length : Int32,
  url : Bytes,
  url_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  body : Bytes,
  body_length : Int32,
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
) -> Int32 = "actql_native_http_client_request"

///|
#borrow(client, verb_bytes, url, headers, body, ca, certificate, key, pin)
extern "C" fn client_request_adopted_mtls_ffi(
  client : Client,
  verb_bytes : Bytes,
  method_length : Int32,
  url : Bytes,
  url_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  body : Bytes,
  body_length : Int32,
  ca : Bytes,
  ca_length : Int32,
  certificate : Bytes,
  certificate_length : Int32,
  key : Bytes,
  key_length : Int32,
  pin : Bytes,
  pin_length : Int32,
) -> Int32 = "actql_native_http_client_request_adopted_mtls"

///|
#borrow(client, verb, url, target, headers, body, operand, capture, credential_line, before_send, ca)
extern "C" fn client_request_with_bearer_ffi(
  client : Client,
  verb : Bytes,
  verb_length : Int32,
  url : Bytes,
  url_length : Int32,
  target : Bytes,
  target_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  body : Bytes,
  body_length : Int32,
  operand : Bytes,
  operand_length : Int32,
  material : Int32,
  max_secret_bytes : Int32,
  max_response_bytes : Int32,
  ca : Bytes,
  ca_length : Int32,
  direct_origin : Int32,
  expires_at_milliseconds : Int64,
  keyed_deadline : Int32,
  capture_headers : Int32,
  capture : @io.CredentialResponseHeaderCapture,
  feed : FuncRef[(@io.CredentialResponseHeaderCapture, Bytes) -> Unit],
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
  before_send : () -> Bool,
  authorize : FuncRef[(() -> Bool) -> Bool],
) -> Int32 = "actql_native_http_client_request_with_bearer"

///|
#borrow(client, verb, url, headers, body, secret_path, credential_line)
extern "C" fn client_start_bearer_post_ffi(
  client : Client,
  verb : Bytes,
  verb_length : Int32,
  url : Bytes,
  url_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  body : Bytes,
  body_length : Int32,
  secret_path : Bytes,
  secret_path_length : Int32,
  expires_at_milliseconds : Int64,
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
) -> Int32 = "actql_native_http_client_start_bearer_post"

///|
#borrow(client, url, headers, credential_line, body, credential)
extern "C" fn client_start_projected_json_post_ffi(
  client : Client,
  url : Bytes,
  url_length : Int32,
  headers : Bytes,
  headers_length : Int32,
  credential_line : Bytes,
  credential_name_length : Int32,
  credential_line_length : Int32,
  body : Bytes,
  body_length : Int32,
  credential : @filesystem.PrivateFileProjection,
  expires_at_milliseconds : Int64,
) -> Int32 = "actql_native_http_client_start_projected_json_post"

///|
#borrow(client)
extern "C" fn client_poll_bearer_post_ffi(
  client : Client,
  wait_milliseconds : Int32,
) -> Int32 = "actql_native_http_client_poll_bearer_post"

///|
#borrow(client, sizes)
extern "C" fn client_poll_measured_bearer_post_ffi(
  client : Client,
  wait_milliseconds : Int32,
  sizes : FixedArray[Int64],
) -> Int32 = "actql_native_http_client_poll_measured_bearer_post"

///|
#borrow(client)
extern "C" fn client_status_ffi(client : Client) -> Int32 = "actql_native_http_client_status"

///|
/// Compare physical originals before retaining this client in the Runtime.
#borrow(client, library)
pub extern "C" fn Client::uses_library(
  client : Client,
  library : Library,
) -> Bool = "actql_native_http_client_uses_library"

///|
#borrow(client)
extern "C" fn client_response_limit_ffi(client : Client) -> Int64 = "actql_native_http_client_response_limit"

///|
/// Project the actual immutable ceiling adopted by this HTTP Owner. This is
/// for prefunding existing response/Store custody before physical entry; it
/// neither reserves capacity nor grants send, disclosure or retry authority.
pub fn Client::response_limit(self : Client) -> Result[Int64, NativeHttpIssue] {
  match client_response_limit_ffi(self) {
    -1L => Err(Closed)
    -2L => Err(InvalidConfiguration)
    -3L => Err(Cancelled)
    value if value >= 0L && value <= 2147483647L => Ok(value)
    _ => Err(InvalidConfiguration)
  }
}

///|
#borrow(client)
extern "C" fn client_body_ffi(client : Client) -> Bytes = "actql_native_http_client_body"

///|
#borrow(client)
extern "C" fn client_cancel_ffi(client : Client) -> Bool = "actql_native_http_client_cancel"

///|
#borrow(client)
extern "C" fn client_close_ffi(client : Client) -> Bool = "actql_native_http_client_close"

///|
fn decode_message(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes)
}

///|
fn decode_diagnostic(bytes : Bytes) -> String {
  if bytes.is_empty() {
    "HTTP diagnostic detail omitted"
  } else {
    @utf8.decode_lossy(bytes)
  }
}

///|
fn valid_path(path : String) -> Bool {
  !path.is_empty() && path.length() <= 4096 && !path.contains("\u{0}")
}

///|
/// Select from trusted installer configuration bound to its source/ABI.
/// Omission preserves legacy behavior; this bound issues no funding/authority.
pub fn load_library(
  path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeHttpIssue] {
  if diagnostic_ceiling is Some(value) && value <= 0 {
    return Err(InvalidConfiguration)
  }
  if !valid_path(path) {
    return Err(InvalidConfiguration)
  }
  let encoded = @utf8.encode(path)
  let library = load_library_ffi(
    encoded,
    encoded.length(),
    diagnostic_ceiling.unwrap_or(0),
    native_bearer_length,
  )
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(LibraryLoad(decode_diagnostic(library_error_ffi(library))))
  }
}

///|
pub fn load_library_with_custody(
  path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Library, NativeHttpLibraryLoadError] {
  if (diagnostic_ceiling is Some(value) && value <= 0) || !valid_path(path) {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  let encoded = @utf8.encode(path)
  let library = load_library_with_custody_ffi(
    encoded,
    encoded.length(),
    diagnostic_ceiling.unwrap_or(0),
    native_bearer_length,
  )
  http_library_load_result(library)
}

///|
/// Open only the exact member bound to the existing Native command. The
/// caller holds the Runtime's current Read and retains the returned original.
pub fn load_command_model_library_with_custody(
  component : @filesystem.NativeObservedComponentMember,
  diagnostic_ceiling : Int32,
) -> Result[Library, NativeHttpLibraryLoadError] {
  if diagnostic_ceiling <= 0 {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  http_library_load_result(
    load_command_model_library_with_custody_ffi(
      component, diagnostic_ceiling, native_bearer_length,
    ),
  )
}

///|
#borrow(component)
extern "C" fn load_command_model_library_with_custody_ffi(
  component : @filesystem.NativeObservedComponentMember,
  diagnostic_ceiling : Int32,
  bearer_length : FuncRef[(NativeBearerBytes, Int32, Bool) -> Int32],
) -> Library = "actql_native_http_load_command_model_library_with_custody"

///|
fn http_library_load_result(
  library : Library,
) -> Result[Library, NativeHttpLibraryLoadError] {
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(
      CleanupRequired({
        original_issue: LibraryLoad(
          decode_diagnostic(library_error_ffi(library)),
        ),
        library: Some(library),
      }),
    )
  }
}

///|
fn http_client_create_result_with_custody(
  library : Library,
  client : Client,
) -> Result[Client, NativeHttpClientCreateError] {
  if client_ready_ffi(client) {
    Ok(client)
  } else {
    Err(
      CleanupRequired({
        original_issue: ClientCreate(
          decode_diagnostic(client_error_ffi(client)),
        ),
        original_library: library,
        client: Some(client),
      }),
    )
  }
}

///|
pub fn Library::version(self : Library) -> String {
  decode_message(library_version_ffi(self))
}

///|
#borrow(library, input, status)
extern "C" fn decode_gzip_ffi(
  library : Library,
  input : Bytes,
  input_bytes : Int32,
  max_decoded_bytes : Int32,
  status : FixedArray[Int32],
) -> Bytes = "actql_native_http_decode_gzip"

///|
pub fn Library::decode_gzip(
  self : Library,
  input : Bytes,
  max_decoded_bytes : Int32,
) -> Result[Bytes, NativeHttpIssue] {
  guard max_decoded_bytes > 0 && !input.is_empty() else {
    return Err(InvalidRequest)
  }
  let status : FixedArray[Int32] = [0]
  let output = decode_gzip_ffi(
    self,
    input,
    input.length(),
    max_decoded_bytes,
    status,
  )
  match status[0] {
    1 => Ok(output)
    2 => Err(CapacityExceeded)
    3 => Err(InvalidRequest)
    _ => Err(Closed)
  }
}

///|
/// Feature check on the same current libcurl image, before any Model Entry
/// or credential acquisition. Physical start repeats the image check.
pub fn Library::incremental_bearer_post_supported(self : Library) -> Bool {
  library_has_incremental_post_ffi(self)
}

///|
#borrow(library)
extern "C" fn library_has_incremental_post_ffi(library : Library) -> Bool = "actql_native_http_library_has_incremental_post"

///|
pub fn Library::create_client(
  self : Library,
  ca_path : String,
  certificate_path : String,
  key_path : String,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpIssue] {
  match
    self.create_client_with_custody(
      ca_path, certificate_path, key_path, max_response_bytes, connect_timeout_ms,
      operation_timeout_ms,
    ) {
    Ok(client) => Ok(client)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only caller cannot retain a pending constructor carrier.
      // Its best-effort cleanup is not an upper-holder funding/retirement proof.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn Library::create_client_with_custody(
  self : Library,
  ca_path : String,
  certificate_path : String,
  key_path : String,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  if !valid_path(ca_path) ||
    !valid_path(certificate_path) ||
    !valid_path(key_path) ||
    max_response_bytes < 0L ||
    max_response_bytes > 2147483647L ||
    connect_timeout_ms <= 0 ||
    operation_timeout_ms <= 0 ||
    operation_timeout_ms < connect_timeout_ms {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  if !library_ready_ffi(self) {
    return Err(RefusedBeforeAcquisition(Closed))
  }
  let ca = @utf8.encode(ca_path)
  let certificate = @utf8.encode(certificate_path)
  let key = @utf8.encode(key_path)
  let client = create_client_ffi(
    self,
    ca,
    ca.length(),
    certificate,
    certificate.length(),
    key,
    key.length(),
    max_response_bytes,
    connect_timeout_ms,
    operation_timeout_ms,
  )
  http_client_create_result_with_custody(self, client)
}

///|
/// Opens a bounded client on the original Library. Only requests with an
/// adopted in-memory mTLS loan may use this client.
pub fn Library::create_adopted_mtls_client_with_custody(
  self : Library,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  if max_response_bytes < 0L ||
    max_response_bytes > 2147483647L ||
    connect_timeout_ms <= 0 ||
    operation_timeout_ms < connect_timeout_ms {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  if !library_ready_ffi(self) {
    return Err(RefusedBeforeAcquisition(Closed))
  }
  if !adopted_mtls_supported_ffi(self) {
    return Err(RefusedBeforeAcquisition(UnsupportedTarget))
  }
  let client = create_adopted_mtls_client_ffi(
    self, max_response_bytes, connect_timeout_ms, operation_timeout_ms,
  )
  http_client_create_result_with_custody(self, client)
}

///|
/// Create a client that authenticates by client certificate, by a bearer
/// credential file read for every request, both, or a bearer lent at send time.
pub fn Library::create_authenticated_client(
  self : Library,
  ca_path : String,
  authentication : NativeHttpAuthentication,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpIssue] {
  match
    self.create_authenticated_client_with_custody(
      ca_path, authentication, max_response_bytes, connect_timeout_ms, operation_timeout_ms,
    ) {
    Ok(client) => Ok(client)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only caller cannot retain a pending constructor carrier.
      // Its best-effort cleanup is not an upper-holder funding/retirement proof.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn Library::create_authenticated_client_with_custody(
  self : Library,
  ca_path : String,
  authentication : NativeHttpAuthentication,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
  system_roots~ : Bool = false,
) -> Result[Client, NativeHttpClientCreateError] {
  let (certificate_path, key_path, bearer_path, configured) = match
    authentication {
    MutualTls(certificate, key) =>
      (certificate, key, "", valid_path(certificate) && valid_path(key))
    Bearer(bearer) => ("", "", bearer, valid_path(bearer))
    RequestBearer => ("", "", "", true)
    MutualTlsAndBearer(certificate, key, bearer) =>
      (
        certificate,
        key,
        bearer,
        valid_path(certificate) && valid_path(key) && valid_path(bearer),
      )
  }
  if !(if system_roots { ca_path.is_empty() } else { valid_path(ca_path) }) ||
    !configured ||
    max_response_bytes < 0L ||
    max_response_bytes > 2147483647L ||
    connect_timeout_ms <= 0 ||
    operation_timeout_ms <= 0 ||
    operation_timeout_ms < connect_timeout_ms {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  if !library_ready_ffi(self) {
    return Err(RefusedBeforeAcquisition(Closed))
  }
  let ca = @utf8.encode(ca_path)
  let certificate = @utf8.encode(certificate_path)
  let key = @utf8.encode(key_path)
  let bearer = @utf8.encode(bearer_path)
  let client = create_authenticated_client_ffi(
    self,
    ca,
    ca.length(),
    certificate,
    certificate.length(),
    key,
    key.length(),
    bearer,
    bearer.length(),
    max_response_bytes,
    connect_timeout_ms,
    operation_timeout_ms,
    authentication is RequestBearer,
  )
  http_client_create_result_with_custody(self, client)
}

///|
/// Prepare the one-shot POST client on this original Library. Only the
/// server trust path is needed at construction; start requires a retained
/// private-file projection.
pub fn Library::create_projected_bearer_client_with_custody(
  self : Library,
  ca_path : String,
  max_response_bytes : Int64,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
) -> Result[Client, NativeHttpClientCreateError] {
  if !valid_path(ca_path) ||
    max_response_bytes < 0L ||
    max_response_bytes > 2147483647L ||
    connect_timeout_ms <= 0 ||
    operation_timeout_ms < connect_timeout_ms {
    return Err(RefusedBeforeAcquisition(InvalidConfiguration))
  }
  if !library_ready_ffi(self) {
    return Err(RefusedBeforeAcquisition(Closed))
  }
  if !self.incremental_bearer_post_supported() {
    return Err(RefusedBeforeAcquisition(UnsupportedTarget))
  }
  let ca = @utf8.encode(ca_path)
  let client = create_projected_bearer_client_ffi(
    self,
    ca,
    ca.length(),
    max_response_bytes,
    connect_timeout_ms,
    operation_timeout_ms,
  )
  http_client_create_result_with_custody(self, client)
}

///|
let native_bearer_header_line : Bytes = b"Authorization: Bearer "

///|
let native_bearer_header_name_length : Int32 = "authorization".length()

///|
pub fn Client::post_json(
  self : Client,
  url : String,
  body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  if !url.has_prefix("https://") || url.length() > 8192 || url.contains("\u{0}") {
    return Err(InvalidRequest)
  }
  let encoded_url = @utf8.encode(url)
  match
    client_post_json_ffi(
      self,
      encoded_url,
      encoded_url.length(),
      body,
      body.length(),
      native_bearer_header_line,
      native_bearer_header_name_length,
      native_bearer_header_line.length(),
    ) {
    0 =>
      Ok({
        status: client_status_ffi(self),
        body: client_body_ffi(self),
        headers: [],
      })
    1 => Err(CapacityExceeded)
    2 => Err(Cancelled)
    3 => Err(Closed)
    5 => Err(CredentialUnavailable)
    6 => Err(InvalidRequest)
    _ => Err(Transport(decode_diagnostic(client_error_ffi(self))))
  }
}

///|
fn method_name(verb : NativeHttpMethod) -> String? {
  match verb {
    Get => Some("GET")
    Post => Some("POST")
    Put => Some("PUT")
    Patch => Some("PATCH")
    // DELETE is lent only to the installed Local credential exchange.
    Delete => None
  }
}

///|
/// Prepared public request metadata. The credential line ends at its fixed
/// prefix. The physical send reads the original secret and appends its value.
struct ProjectedJsonPostHeaders {
  public_headers : Bytes
  credential_line : Bytes
  credential_name_length : Int32
}

///|
/// Prepare this JSON POST layout once for the selected provider declaration.
/// `credential_prefix` is fixed metadata and contains no credential value.
pub fn projected_json_post_headers(
  credential_name : String,
  credential_prefix : String,
  provider_header : (String, String)?,
) -> ProjectedJsonPostHeaders? {
  if credential_name == "content-type" {
    return None
  }
  let headers : Array[NativeHttpHeader] = [
    { name: "content-type", value: "application/json", },
  ]
  if provider_header is Some((name, value)) {
    if name == credential_name ||
      name == "authorization" ||
      name == "content-type" {
      return None
    }
    headers.push({ name, value, })
  }
  guard encode_headers(headers) is Some(public_headers) &&
    encode_headers([{ name: credential_name, value: credential_prefix, }])
    is Some(credential_line) else {
    return None
  }
  Some({
    public_headers,
    credential_line,
    credential_name_length: credential_name.length(),
  })
}

///|
fn valid_header_name_byte(byte : Byte) -> Bool {
  let value = byte.to_int()
  (value >= 97 && value <= 122) || (value >= 48 && value <= 57) || value == 45
}

///|
fn encode_headers(headers : Array[NativeHttpHeader]) -> Bytes? {
  if headers.length() > 32 {
    return None
  }
  let output : Array[Byte] = []
  for header in headers {
    let name = @utf8.encode(header.name)
    let value = @utf8.encode(header.value)
    if name.length() == 0 ||
      name.length() > 128 ||
      value.length() > 8192 ||
      output.length() + name.length() + value.length() + 3 > 32768 {
      return None
    }
    for byte in name {
      if !valid_header_name_byte(byte) {
        return None
      }
      output.push(byte)
    }
    output.push((58 : Byte))
    output.push((32 : Byte))
    for byte in value {
      let number = byte.to_int()
      if number < 32 || number > 126 {
        return None
      }
      output.push(byte)
    }
    output.push((10 : Byte))
  }
  Some(Bytes::from_array(output))
}

///|
/// Perform one bounded HTTPS request with the client's authentication. The entire response is bounded by the
/// client configuration. Callers use this for control bodies and one admitted
/// data chunk at a time, not for an unbounded whole-result materialization.
pub fn Client::request(
  self : Client,
  verb : NativeHttpMethod,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  self.request_bounded(verb, url, headers, body, (verb_bytes, url, headers) => {
    client_request_ffi(
      self,
      verb_bytes,
      verb_bytes.length(),
      url,
      url.length(),
      headers,
      headers.length(),
      body,
      body.length(),
      native_bearer_header_line,
      native_bearer_header_name_length,
      native_bearer_header_line.length(),
    )
  })
}

///|
/// The existing mTLS loan is borrowed until this easy handle is closed.
/// Chain, hostname and exact leaf verification precede the HTTP request.
pub fn Client::request_with_adopted_mtls(
  self : Client,
  original : NativeHttpAdoptedMtls,
  verb : NativeHttpMethod,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  let pin = @utf8.encode(original.peer_fingerprint)
  self.request_bounded(verb, url, headers, body, (verb_bytes, url, headers) => {
    client_request_adopted_mtls_ffi(
      self,
      verb_bytes,
      verb_bytes.length(),
      url,
      url.length(),
      headers,
      headers.length(),
      body,
      body.length(),
      original.ca_pem,
      original.ca_pem.length(),
      original.certificate_pem,
      original.certificate_pem.length(),
      original.key_pem,
      original.key_pem.length(),
      pin,
      pin.length(),
    )
  })
}

///|
fn Client::request_bounded(
  self : Client,
  verb : NativeHttpMethod,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
  exchange : (Bytes, Bytes, Bytes) -> Int32,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  if !url.has_prefix("https://") ||
    url.length() > 8192 ||
    url.contains("\u{0}") ||
    (verb == Get && body.length() != 0) {
    return Err(InvalidRequest)
  }
  guard method_name(verb) is Some(wire_verb) &&
    encode_headers(headers) is Some(encoded_headers) else {
    return Err(InvalidRequest)
  }
  let encoded_method = @utf8.encode(wire_verb)
  let encoded_url = @utf8.encode(url)
  match exchange(encoded_method, encoded_url, encoded_headers) {
    0 =>
      Ok({
        status: client_status_ffi(self),
        body: client_body_ffi(self),
        headers: [],
      })
    1 => Err(CapacityExceeded)
    2 => Err(Cancelled)
    3 => Err(Closed)
    5 => Err(CredentialUnavailable)
    6 => Err(InvalidRequest)
    _ => Err(Transport(decode_diagnostic(client_error_ffi(self))))
  }
}

///|
/// Performs one bounded HTTPS GET while resolving the bearer credential from
/// an exact local file inside the physical adapter. The secret never crosses
/// the MoonBit boundary and redirects remain disabled.
pub fn Client::get_bearer_file(
  self : Client,
  url : String,
  secret_path : String,
  expires_at_milliseconds : Int64,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  self.request_bearer_file(
    Get,
    url,
    [{ name: "accept", value: "application/json", }],
    b"",
    secret_path,
    expires_at_milliseconds,
  )
}

///|
/// Perform one bounded request with an exact operation credential. Resolve the
/// secret only inside the physical adapter and recheck its deadline after that
/// resolution, before any send. Caller-supplied Authorization is forbidden.
pub fn Client::request_bearer_file(
  self : Client,
  verb : NativeHttpMethod,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
  secret_path : String,
  expires_at_milliseconds : Int64,
  request_target~ : @io.CredentialRequestTarget? = None,
  response_headers~ : @io.CredentialResponseHeaderNames? = None,
  max_secret_bytes~ : Int32 = 8192,
  before_send~ : () -> Bool = () => true,
  adopted_ca~ : Bytes? = None,
  direct_origin~ : Bool = false,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  self.request_with_bearer(
    verb,
    url,
    headers,
    body,
    BearerFile(secret_path),
    expires_at_milliseconds,
    request_target~,
    response_headers~,
    max_secret_bytes~,
    before_send~,
    adopted_ca~,
    direct_origin~,
  )
}

///|
pub fn Client::request_with_bearer(
  self : Client,
  verb : NativeHttpMethod,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
  credential : NativeHttpBearer,
  expires_at_milliseconds : Int64,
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
  if !url.has_prefix("https://") ||
    url.length() > 8192 ||
    url.contains("\u{0}") ||
    max_secret_bytes <= 0 ||
    (max_response_bytes is Some(maximum) && maximum <= 0) ||
    (credential is BearerFile(_) && max_secret_bytes > 8192) ||
    expires_at_milliseconds < 1L ||
    (verb == Get && body.length() != 0) {
    return Err(InvalidRequest)
  }
  guard method_name(verb) is Some(wire_verb) &&
    encode_headers(headers) is Some(encoded_headers) else {
    return Err(InvalidRequest)
  }
  let encoded_method = @utf8.encode(wire_verb)
  let encoded_url = @utf8.encode(url)
  let encoded_target = request_target
    .map(target => @utf8.encode(target.text()))
    .unwrap_or(b"")
  let (operand, material) = match credential {
    BearerFile(path) => {
      guard valid_path(path) else { return Err(InvalidRequest) }
      (@utf8.encode(path), 0)
    }
    ResolvedBearer(secret) => (secret, 1)
    AcquiredHeaderValue(secret) => (secret, 2)
  }
  let declaration = response_headers.unwrap_or(
    @io.credential_response_header_names([]).unwrap(),
  )
  let ca = adopted_ca.unwrap_or(b"")
  let (credential_name, prefix) = authentication.header()
  let credential_line = @utf8.encode(credential_name + ": " + prefix)
  let capture = declaration.capture()
  match
    client_request_with_bearer_ffi(
      self,
      encoded_method,
      encoded_method.length(),
      encoded_url,
      encoded_url.length(),
      encoded_target,
      encoded_target.length(),
      encoded_headers,
      encoded_headers.length(),
      body,
      body.length(),
      operand,
      operand.length(),
      material,
      max_secret_bytes,
      max_response_bytes.unwrap_or(0),
      ca,
      ca.length(),
      if direct_origin {
        1
      } else {
        0
      },
      expires_at_milliseconds,
      if keyed_deadline {
        1
      } else {
        0
      },
      if declaration.names().is_empty() {
        0
      } else {
        1
      },
      capture,
      fn(state, line) { state.accept(line) },
      credential_line,
      credential_name.length(),
      credential_line.length(),
      before_send,
      fn(check) { check() },
    ) {
    0 => receive_native_response(self, capture)
    status => Err(bearer_request_issue(self, status))
  }
}

///|
#borrow(client, path)
extern "C" fn read_http_credential_file_ffi(
  client : Client,
  path : Bytes,
  length : Int32,
  max_secret_bytes : Int32,
) -> Bytes = "actql_native_http_read_credential_file"

///|
#borrow(bytes)
extern "C" fn clear_http_credential_ffi(bytes : Bytes, length : Int32) -> Unit = "actql_native_http_clear_credential"

///|
#borrow(client)
extern "C" fn credential_file_returned_ffi(client : Client) -> Bool = "actql_native_http_credential_file_returned"

///|
/// Read a private credential file within the caller’s funded bound.
pub fn Client::read_http_credential_file(
  self : Self,
  path : String,
  maximum_bytes : Int32,
) -> Result[Bytes, NativeHttpIssue] {
  guard valid_path(path) && maximum_bytes > 0 else {
    return Err(CredentialUnavailable)
  }
  let path = @utf8.encode(path)
  let bytes = read_http_credential_file_ffi(
    self,
    path,
    path.length(),
    maximum_bytes,
  )
  if bytes.is_empty() {
    Err(CredentialUnavailable)
  } else {
    Ok(bytes)
  }
}

///|
pub fn clear_native_http_credential(bytes : Bytes) -> Unit {
  clear_http_credential_ffi(bytes, bytes.length())
}

///|
pub fn Client::credential_file_returned(self : Self) -> Bool {
  credential_file_returned_ffi(self)
}

///|
fn receive_native_response(
  client : Client,
  capture : @io.CredentialResponseHeaderCapture,
) -> Result[NativeHttpResponse, NativeHttpIssue] {
  guard capture.observed() is Some(headers) else {
    return Err(CapacityExceeded)
  }
  Ok({
    status: client_status_ffi(client),
    body: client_body_ffi(client),
    headers,
  })
}

///|
fn bearer_request_issue(client : Client, status : Int32) -> NativeHttpIssue {
  match status {
    1 => CapacityExceeded
    2 => Cancelled
    3 => Closed
    4 => DeadlineExpired
    5 => CredentialUnavailable
    6 => InvalidRequest
    7 => UnsupportedTarget
    8 => KeyedRequestDeadline
    _ => Transport(decode_diagnostic(client_error_ffi(client)))
  }
}

///|
/// A dedicated Client admits at most one incremental POST. The original
/// caller must retain it through every poll and the checked close. This
/// physical port does not establish Model Entry, Account or egress authority.
pub fn Client::start_bearer_post(
  self : Client,
  url : String,
  headers : Array[NativeHttpHeader],
  body : Bytes,
  secret_path : String,
  expires_at_milliseconds : Int64,
) -> Result[Unit, NativeHttpIssue] {
  if !url.has_prefix("https://") ||
    url.length() > 8192 ||
    url.contains("\u{0}") ||
    !valid_path(secret_path) ||
    expires_at_milliseconds < 1L {
    return Err(InvalidRequest)
  }
  guard encode_headers(headers) is Some(encoded_headers) else {
    return Err(InvalidRequest)
  }
  let encoded_url = @utf8.encode(url)
  let encoded_secret_path = @utf8.encode(secret_path)
  match
    client_start_bearer_post_ffi(
      self,
      b"POST",
      4,
      encoded_url,
      encoded_url.length(),
      encoded_headers,
      encoded_headers.length(),
      body,
      body.length(),
      encoded_secret_path,
      encoded_secret_path.length(),
      expires_at_milliseconds,
      native_bearer_header_line,
      native_bearer_header_name_length,
      native_bearer_header_line.length(),
    ) {
    0 => Ok(())
    status => Err(bearer_request_issue(self, status))
  }
}

///|
/// Start one JSON POST using the retained private-file projection. The native
/// transport checks the file generation and reads it only during this start.
pub fn Client::start_projected_json_post(
  self : Client,
  url : String,
  headers : ProjectedJsonPostHeaders,
  body : Bytes,
  credential : @filesystem.PrivateFileProjection,
  expires_at_milliseconds : Int64,
) -> Result[Unit, NativeHttpIssue] {
  if !url.has_prefix("https://") ||
    url.length() > 8192 ||
    url.contains("\u{0}") ||
    expires_at_milliseconds < 1L {
    return Err(InvalidRequest)
  }
  let encoded_url = @utf8.encode(url)
  match
    client_start_projected_json_post_ffi(
      self,
      encoded_url,
      encoded_url.length(),
      headers.public_headers,
      headers.public_headers.length(),
      headers.credential_line,
      headers.credential_name_length,
      headers.credential_line.length() - 1,
      body,
      body.length(),
      credential,
      expires_at_milliseconds,
    ) {
    0 => Ok(())
    status => Err(bearer_request_issue(self, status))
  }
}

///|
/// A zero wait steps the transport without waiting for socket readiness.
/// Only the outer physical driver may wait here, for at most 50 ms per poll.
/// A result is projected once, after the same transfer's actual cleanup.
pub fn Client::poll_bearer_post(
  self : Client,
  wait_milliseconds~ : Int32 = 0,
) -> Result[NativeHttpResponse?, NativeHttpIssue] {
  self.project_bearer_poll(client_poll_bearer_post_ffi(self, wait_milliseconds))
}

///|
/// The original caller supplies two funded slots. A completed observation
/// writes upload then download bytes. A missing observation leaves both -1.
pub fn Client::poll_measured_bearer_post(
  self : Client,
  sizes : FixedArray[Int64],
  wait_milliseconds~ : Int32 = 0,
) -> Result[NativeHttpResponse?, NativeHttpIssue] {
  guard sizes.length() == 2 else { return Err(InvalidRequest) }
  let result = self.project_bearer_poll(
    client_poll_measured_bearer_post_ffi(self, wait_milliseconds, sizes),
  )
  match result {
    Ok(Some(response)) if @io.http_transfer_sizes_are_complete(
        response.status,
        response.body.length().to_int64(),
        sizes[0],
        sizes[1],
      ) => ()
    _ => {
      sizes[0] = -1L
      sizes[1] = -1L
    }
  }
  result
}

///|
// The poll stub publishes the original libcurl code (or local event) only
// after physical retirement. The other bits carry independent observations.
fn Client::project_bearer_poll(
  self : Client,
  status : Int32,
) -> Result[NativeHttpResponse?, NativeHttpIssue] {
  if (status & 0x10000) == 0 {
    return if status == 8 {
      Ok(None)
    } else {
      Err(bearer_request_issue(self, status))
    }
  }
  let code = status & 0xffff
  let completion : @io.HttpCompletion = match code {
    0 => Complete
    42 | 0x101 => Interrupted // CURLE_ABORTED_BY_CALLBACK or local interruption
    28 | 0x102 => Expired // CURLE_OPERATION_TIMEDOUT or local deadline
    _ => Failed
  }
  match
    @io.classify_http_completion(
      completion,
      code < 0x100 && (status & 0x20000) != 0,
    ) {
    Ok(_) =>
      Ok(
        Some({
          status: client_status_ffi(self),
          body: client_body_ffi(self),
          headers: [],
        }),
      )
    Err(CapacityExceeded) => Err(CapacityExceeded)
    Err(Cancelled) => Err(Cancelled)
    Err(DeadlineExpired) => Err(DeadlineExpired)
    Err(_) => Err(bearer_request_issue(self, -1))
  }
}

///|
pub fn Client::cancel(self : Client) -> Bool {
  client_cancel_ffi(self)
}

///|
pub fn Client::close(self : Client) -> Bool {
  client_close_ffi(self)
}

///|
#borrow(library)
extern "C" fn close_http_library_ffi(library : Library) -> Int32 = "actql_native_http_library_close_checked"

///|
/// Complete this original Library's init/loader retirement only after all
/// actual Client metadata holders and original easy-handle cleanup calls have
/// completed. Requests require ordinary resolver cleanup (QUICK_EXIT disabled),
/// not detached workers. TLS backend retirement is a separate obligation; it
/// uses the same component's per-thread cleanup and last-Library release,
/// and remains pending when the selected image has no such physical result.
/// Init/loader references retire only after both obligations; global cleanup
/// alone is not a thread acknowledgement.
/// A selected backed runtime also retains its same original Read through
/// construction, failed children and native buffer retirement. The enclosing
/// Read/domain's physical closure is separate from this reference return.
/// Neither this result nor Client close is a whole Host stop.
pub fn Library::close_checked(self : Library) -> Result[Unit, NativeHttpIssue] {
  match close_http_library_ffi(self) {
    0 => Ok(())
    _ => Err(Transport("original HTTP Library retirement unconfirmed"))
  }
}

///|
#borrow(client)
extern "C" fn stop_http_client_bearer_post_ffi(client : Client) -> Int32 = "actql_native_http_client_stop_bearer_post"

///|
/// Cancel and close this original Client in its owning Read cleanup frame.
/// The transport is discarded without a response poll, even if it was ready.
pub fn Client::close_bearer_post_in_original_scope(
  self : Client,
) -> Result[Unit, NativeHttpIssue] {
  if stop_http_client_bearer_post_ffi(self) != 0 {
    return Err(Transport("original HTTP transfer retirement unconfirmed"))
  }
  self.close_checked()
}

///|
#borrow(client)
extern "C" fn close_http_client_checked_ffi(client : Client) -> Int32 = "actql_native_http_client_close_checked"

///|
/// Checked same-original metadata close. An in-flight request keeps its paths,
/// response and Library holder until the actual request has unwound; cancel is
/// only a request and cannot substitute that acknowledgement.
pub fn Client::close_checked(self : Client) -> Result[Unit, NativeHttpIssue] {
  match close_http_client_checked_ffi(self) {
    0 => Ok(())
    _ => Err(Transport("original HTTP Client retirement unconfirmed"))
  }
}
