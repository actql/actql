///|
pub(all) enum NativeHttpIssue {
  UnsupportedTarget
  InvalidConfiguration
  LibraryLoad(String)
  ClientCreate(String)
  InvalidRequest
  CapacityExceeded
  Cancelled
  Closed
  DeadlineExpired
  /// The configured bearer credential file was unreadable, empty, oversized,
  /// malformed or not private to this user; nothing was sent.
  CredentialUnavailable
  Transport(String)
}

///|
pub(all) struct NativeHttpResponse {
  status : Int32
  body : Bytes
  headers : Array[@io.CredentialObservedHeader]
}

///|
pub fn NativeHttpResponse::decode_ok_body(
  self : NativeHttpResponse,
) -> Result[String, @io.HttpResponseIssue] {
  @io.decode_http_200_body(self.status, () => self.body[:])
}

///|
/// Methods required by bounded control and chunk exchanges. Redirect policy,
/// authentication and response limits remain properties of the client.
#derive(Eq, Debug)
pub(all) enum NativeHttpMethod {
  Get
  Post
  Put
  Patch
  Delete
}

///|
/// One bounded physical HTTP header. Header admission is deliberately narrow:
/// ActQL protocol meaning remains in the portable caller.
pub(all) struct NativeHttpHeader {
  name : String
  value : String
}

///|
pub fn native_credential_request_headers(
  declared : @io.CredentialRequestHeaders?,
  verb : NativeHttpMethod,
) -> Array[NativeHttpHeader] {
  let headers : Array[NativeHttpHeader] = declared
    .map(headers => headers.entries())
    .unwrap_or([])
    .map(entry => { name: entry.0, value: entry.1, })
  if !headers.any(header => header.name == "accept") {
    headers.push({ name: "accept", value: "application/json", })
  }
  if !(verb is (Get | Delete)) {
    headers.push({ name: "content-type", value: "application/json", })
  }
  headers
}

///|
/// Existing mTLS material lent for one synchronous request. The fingerprint
/// is the adopted leaf certificate SHA-256, in colon-separated uppercase hex.
pub(all) struct NativeHttpAdoptedMtls {
  ca_pem : Bytes
  certificate_pem : Bytes
  key_pem : Bytes
  peer_fingerprint : String
}

///|
/// How a client authenticates itself to the server. The server is always
/// verified against the configured CA. A bearer credential is read from the
/// named file for every request, so an atomic replacement of that file
/// (write a new file, then rename it over the old one) takes effect on the
/// next request; a missing or invalid file stops the request, and no earlier
/// credential is reused.
pub(all) enum NativeHttpAuthentication {
  /// Client certificate and key paths.
  MutualTls(String, String)
  /// Bearer credential file path.
  Bearer(String)
  /// Borrow the bearer credential from the current authorized request.
  RequestBearer
  /// Client certificate, key and bearer credential file paths.
  MutualTlsAndBearer(String, String, String)
}

///|
/// Refusal precedes the physical constructor. After entry, the actual rejected
/// Library remains nominal custody, even when diagnostic text was omitted.
pub(all) enum NativeHttpLibraryLoadError {
  RefusedBeforeAcquisition(NativeHttpIssue)
  CleanupRequired(NativeHttpLibraryLoadFailure)
}

///|
pub(all) enum NativeHttpClientCreateError {
  RefusedBeforeAcquisition(NativeHttpIssue)
  CleanupRequired(NativeHttpClientCreateFailure)
}

///|
/// The one request borrows either a private file or a secret resolved by its
/// configured owner. Both pass through the same destination and send checks.
pub(all) enum NativeHttpBearer {
  BearerFile(String)
  ResolvedBearer(Bytes)
  AcquiredHeaderValue(Bytes)
}
