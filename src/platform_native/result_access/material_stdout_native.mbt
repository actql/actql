///|
#borrow(bytes)
extern "C" fn stdout_write(
  descriptor : Int32,
  bytes : Bytes,
  length : UInt64,
) -> Int64 = "write"

///|
fn material_write_table_bytes(bytes : Bytes, length : Int32) -> Int32 {
  guard length >= 0 && length <= bytes.length() else { return -3 }
  if stdout_write(1, bytes, length.to_uint64()) == length.to_int64() {
    0
  } else {
    -1
  }
}
