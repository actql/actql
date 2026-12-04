///|
/// Join one funded physical offer. A single chunk keeps its original bytes.
pub fn join_result_delivery_chunks(
  parts : ArrayView[Bytes],
  count : Int32,
) -> Bytes {
  match parts {
    [] => b""
    [one] => one
    _ => {
      let joined = FixedArray::make(count, (0 : Byte))
      let mut offset = 0
      for part in parts {
        joined.blit_from_bytes(offset, part, 0, part.length())
        offset += part.length()
      }
      joined.unsafe_reinterpret_as_bytes()
    }
  }
}
