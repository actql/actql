///|
pub fn valid_listen(host : String, port : Int32) -> Bool {
  !host.is_empty() && port >= 0 && port <= 65535
}

///|
pub fn valid_native_text(value : String) -> Bool {
  !value.is_empty() && value.length() <= 4096 && !value.contains("\u{0}")
}

///|
pub fn valid_header_name(name : String) -> Bool {
  !name.is_empty() && name.length() <= 128 && !name.contains("\u{0}")
}

///|
pub fn exact_route(
  received_method : String,
  path : String,
  expected_method : String,
  expected_path : String,
) -> Bool {
  received_method == expected_method && path == expected_path
}

///|
pub fn route_prefix(
  received_method : String,
  path : String,
  expected_method : String,
  expected_prefix : String,
) -> Bool {
  received_method == expected_method && path.has_prefix(expected_prefix)
}

///|
pub fn native_ingress_status(
  closing : Bool,
  full : Bool,
  has_peer : Bool,
) -> Int32 {
  if closing {
    503
  } else if full || !has_peer {
    429
  } else {
    0
  }
}

///|
/// Native workers look up the decision while holding the physical queue lock.
/// Each status is big endian, indexed by closing, full and peer-presence bits.
pub fn native_ingress_statuses() -> Bytes {
  let output = FixedArray::make(16, b'\x00')
  for index in 0..<8 {
    let status = native_ingress_status(
      (index & 4) != 0,
      (index & 2) != 0,
      (index & 1) != 0,
    )
    output[index * 2] = (status >> 8).to_byte()
    output[index * 2 + 1] = (status & 255).to_byte()
  }
  Bytes::from_array(output[:])
}

///|
pub fn native_request_unavailable() -> Bytes {
  b"{\"error\":\"request_unavailable\"}"
}

///|
pub fn native_server_closed() -> Bytes {
  b"{\"error\":\"server_closed\"}"
}
