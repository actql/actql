///|
/// Read the current effective account without accepting a truncated or
/// malformed UTF-8 name. The caller applies its own account authorization.
pub fn read_effective_account_name(capacity : Int32) -> String? {
  if capacity <= 0 {
    return None
  }
  let name = Bytes::make(capacity, 0)
  let size = read_effective_account_ffi(name, capacity)
  guard size > 0 && size <= capacity else { return None }
  Some(@utf8.decode(name[0:size])) catch {
    _ => None
  }
}
