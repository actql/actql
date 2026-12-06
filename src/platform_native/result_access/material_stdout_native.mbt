///|
#borrow(bytes)
extern "C" fn stdout_write(
  descriptor : Int32,
  bytes : Bytes,
  length : UInt64,
) -> Int64 = "write"

///|
fn write_material_table_with(
  bytes : Bytes,
  length : Int32,
  write : (Bytes, UInt64) -> Int64,
) -> Int32 {
  guard length >= 0 && length <= bytes.length() else { return -3 }
  let mut offset = 0
  while offset < length {
    let remaining = length - offset
    let suffix = if offset == 0 {
      bytes
    } else {
      bytes[offset:length].to_owned()
    }
    let wrote = write(suffix, remaining.to_uint64())
    guard wrote > 0L && wrote <= remaining.to_int64() else { return -1 }
    offset += wrote.to_int()
  }
  0
}

///|
fn material_write_table_bytes(bytes : Bytes, length : Int32) -> Int32 {
  write_material_table_with(bytes, length, (suffix, count) => {
    stdout_write(1, suffix, count)
  })
}
