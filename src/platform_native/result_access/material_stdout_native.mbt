///|
#borrow(bytes)
extern "C" fn native_material_write_once_ffi(
  descriptor : Int32,
  bytes : Bytes,
  offset : Int32,
  length : Int32,
) -> Int32 = "actql_native_material_file_write_once"

///|
fn native_material_write_once(
  descriptor : Int32,
  bytes : Bytes,
  offset : Int32,
  length : Int32,
) -> Result[Int32, Int32] {
  let result = native_material_write_once_ffi(descriptor, bytes, offset, length)
  if result < 0 {
    Err(-result)
  } else {
    Ok(result)
  }
}

///|
fn write_material_table_with(
  bytes : BytesView,
  write : (Int32, Bytes, Int32, Int32) -> Result[Int32, Int32],
) -> Result[Unit, @physical.FileWriteFailure[Int32]] {
  @physical.write_all(1, bytes, write)
}

///|
fn material_write_table_bytes(
  bytes : Bytes,
) -> Result[Unit, @physical.FileWriteFailure[Int32]]? {
  Some(write_material_table_with(bytes[:], native_material_write_once))
}
