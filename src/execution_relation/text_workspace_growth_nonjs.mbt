///|
fn measured_text_payload_bytes(utf16_units : Int32) -> Int64 {
  Int32::max(1, utf16_units).to_int64() * 2L
}

///|
fn measured_text_payload_copies() -> Int32 {
  1
}
