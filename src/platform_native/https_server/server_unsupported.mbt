///|
type Server

///|
type Request

///|
fn supported_ffi() -> Bool {
  false
}

///|
fn open_ffi(
  _host : Bytes,
  _host_length : Int32,
  _port : Int32,
  _certificate_path : Bytes,
  _certificate_path_length : Int32,
  _key_path : Bytes,
  _key_path_length : Int32,
  _client_ca_path : Bytes,
  _client_ca_path_length : Int32,
  _max_request_bytes : Int32,
  _max_pending_requests : Int32,
  _statuses : Bytes,
  _statuses_length : Int32,
  _unavailable : Bytes,
  _unavailable_length : Int32,
  _stopped : Bytes,
  _stopped_length : Int32,
) -> Server {
  abort("native HTTPS server is unavailable")
}

///|
fn ready_ffi(_server : Server) -> Bool {
  false
}

///|
fn error_ffi(_server : Server) -> Bytes {
  b""
}

///|
fn port_ffi(_server : Server) -> Int32 {
  0
}

///|
fn closed_ffi(_server : Server) -> Bool {
  true
}

///|
fn poll_ffi(_server : Server, _timeout_milliseconds : Int32) -> Request {
  abort("native HTTPS server is unavailable")
}

///|
fn request_available_ffi(_request : Request) -> Bool {
  false
}

///|
fn method_ffi(_request : Request) -> Bytes {
  b""
}

///|
fn path_ffi(_request : Request) -> Bytes {
  b""
}

///|
fn body_ffi(_request : Request) -> Bytes {
  b""
}

///|
fn peer_fingerprint_ffi(_request : Request) -> Bytes {
  b""
}

///|
fn header_ffi(_request : Request, _name : Bytes, _name_length : Int32) -> Bytes {
  b""
}

///|
fn header_present_ffi(_request : Request) -> Bool {
  false
}

///|
fn respond_ffi(
  _request : Request,
  _status : Int32,
  _content_type : Bytes,
  _content_type_length : Int32,
  _body : Bytes,
  _body_length : Int32,
) -> Bool {
  false
}

///|
fn close_ffi(_server : Server) -> Bool {
  false
}
