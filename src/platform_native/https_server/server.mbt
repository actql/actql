///|
pub(all) enum NativeHttpsServerIssue {
  UnsupportedTarget
  InvalidConfiguration
  Start(String)
  Closed
  InvalidRequest
  ResponseFailed
}

///|
pub struct NativeHttpsRequest {
  request : Request
  priv response : @https_operation.ResponseProgress
}

///|
pub struct NativeHttpsServer {
  server : Server
  priv progress : @https_operation.ListenerProgress
  max_response_bytes : Int32
}

///|
fn decode(bytes : Bytes) -> String {
  @utf8.decode(bytes) catch {
    _ => ""
  }
}

///|
pub fn open(
  host : String,
  port : Int32,
  certificate_path : String,
  key_path : String,
  client_ca_path : String,
  max_request_bytes : Int32,
  max_response_bytes : Int32,
  max_pending_requests : Int32,
) -> Result[NativeHttpsServer, NativeHttpsServerIssue] {
  if !supported_ffi() {
    return Err(UnsupportedTarget)
  }
  if !@https_operation.valid_listen(host, port) ||
    !@https_operation.valid_native_text(host) ||
    !@https_operation.valid_native_text(certificate_path) ||
    !@https_operation.valid_native_text(key_path) ||
    !@https_operation.valid_native_text(client_ca_path) ||
    max_request_bytes < 1 ||
    max_response_bytes < 1 ||
    max_pending_requests < 1 {
    return Err(InvalidConfiguration)
  }
  let host_bytes = @utf8.encode(host)
  let certificate_bytes = @utf8.encode(certificate_path)
  let key_bytes = @utf8.encode(key_path)
  let client_ca_bytes = @utf8.encode(client_ca_path)
  let statuses = @https_operation.native_ingress_statuses()
  let unavailable = @https_operation.native_request_unavailable()
  let stopped = @https_operation.native_server_closed()
  let server = open_ffi(
    host_bytes,
    host_bytes.length(),
    port,
    certificate_bytes,
    certificate_bytes.length(),
    key_bytes,
    key_bytes.length(),
    client_ca_bytes,
    client_ca_bytes.length(),
    max_request_bytes,
    max_pending_requests,
    statuses,
    statuses.length(),
    unavailable,
    unavailable.length(),
    stopped,
    stopped.length(),
  )
  if !ready_ffi(server) {
    return Err(Start(decode(error_ffi(server))))
  }
  Ok({
    server,
    progress: @https_operation.ListenerProgress::new(),
    max_response_bytes,
  })
}

///|
pub fn NativeHttpsServer::port(self : NativeHttpsServer) -> Int32 {
  port_ffi(self.server)
}

///|
pub fn NativeHttpsServer::poll(
  self : NativeHttpsServer,
  timeout_milliseconds : Int32,
) -> Result[NativeHttpsRequest?, NativeHttpsServerIssue] {
  if timeout_milliseconds < 0 {
    return Err(InvalidRequest)
  }
  if self.progress.finished() {
    return Err(Closed)
  }
  let request = poll_ffi(self.server, timeout_milliseconds)
  if request_available_ffi(request) {
    Ok(
      Some({ request, response: @https_operation.ResponseProgress::new(None), }),
    )
  } else if closed_ffi(self.server) {
    self.progress.record_listener_closed()
    Err(Closed)
  } else {
    Ok(None)
  }
}

///|
pub fn NativeHttpsRequest::request_method(self : NativeHttpsRequest) -> String {
  decode(method_ffi(self.request))
}

///|
pub fn NativeHttpsRequest::path(self : NativeHttpsRequest) -> String {
  decode(path_ffi(self.request))
}

///|
pub fn NativeHttpsRequest::matches(
  self : NativeHttpsRequest,
  expected_method : String,
  expected_path : String,
) -> Bool {
  @https_operation.exact_route(
    self.request_method(),
    self.path(),
    expected_method,
    expected_path,
  )
}

///|
pub fn NativeHttpsRequest::body(self : NativeHttpsRequest) -> Bytes {
  body_ffi(self.request)
}

///|
pub fn NativeHttpsRequest::peer_fingerprint(
  self : NativeHttpsRequest,
) -> String {
  decode(peer_fingerprint_ffi(self.request))
}

///|
pub fn NativeHttpsRequest::header(
  self : NativeHttpsRequest,
  name : String,
) -> String? {
  if !@https_operation.valid_header_name(name) {
    return None
  }
  let encoded = @utf8.encode(name)
  let value = header_ffi(self.request, encoded, encoded.length())
  if header_present_ffi(self.request) {
    Some(decode(value))
  } else {
    None
  }
}

///|
pub fn NativeHttpsRequest::declared_body_matches(
  self : NativeHttpsRequest,
  actual_bytes : Int32,
) -> Bool {
  match self.header("content-length") {
    Some(declared) =>
      @https_operation.declared_body_matches(declared, actual_bytes.to_int64())
    None => false
  }
}

///|
pub fn NativeHttpsServer::respond(
  self : NativeHttpsServer,
  request : NativeHttpsRequest,
  status : Int32,
  content_type : String,
  body : Bytes,
) -> Result[Unit, NativeHttpsServerIssue] {
  if !@https_operation.valid_buffered_response(
      status,
      content_type,
      body.length().to_int64(),
      self.max_response_bytes.to_int64(),
    ) {
    return Err(InvalidRequest)
  }
  if !request.response.buffered(body.length().to_int64()) {
    return Err(ResponseFailed)
  }
  let encoded_type = @utf8.encode(content_type)
  if respond_ffi(
      request.request,
      status,
      encoded_type,
      encoded_type.length(),
      body,
      body.length(),
    ) {
    Ok(())
  } else {
    Err(ResponseFailed)
  }
}

///|
pub fn NativeHttpsServer::close(self : NativeHttpsServer) -> Bool {
  self.progress.stop_admission() |> ignore
  if self.progress.finished() {
    return true
  }
  let closed = close_ffi(self.server)
  if closed {
    self.progress.record_listener_closed()
    self.progress.finish()
  }
  closed
}
