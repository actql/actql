///|
#borrow(destination)
extern "C" fn read_effective_account_ffi(
  destination : Bytes,
  capacity : Int32,
) -> Int32 = "actql_native_filesystem_effective_account_name"

///|
pub fn read_native_effective_account(destination : Bytes) -> Int32 {
  read_effective_account_ffi(destination, destination.length())
}
