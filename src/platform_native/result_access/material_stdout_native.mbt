///|
#borrow(bytes)
extern "C" fn material_write_table_bytes(
  bytes : Bytes,
  length : Int32,
) -> Int32 = "actql_native_result_material_write_table"
