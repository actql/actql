///|
fn measured_text_payload_bytes(utf16_units : Int32) -> Int64 {
  utf16_units.to_int64() * 2L
}

///|
fn measured_text_payload_copies() -> Int32 {
  2
}
