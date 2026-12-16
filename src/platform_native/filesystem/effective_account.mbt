///|
/// Read the effective account from the installed host's OS capability.
/// Reject truncated and malformed UTF-8 names before account authorization.
pub fn read_effective_account_name(
  capacity : Int32,
  read : (Bytes) -> Int32,
) -> String? {
  if capacity <= 0 {
    return None
  }
  let name = Bytes::make(capacity, 0)
  let size = read(name)
  guard size > 0 && size <= capacity else { return None }
  Some(@utf8.decode(name[0:size])) catch {
    _ => None
  }
}
