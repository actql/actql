///|
pub const CANCELLABLE_SAVE_NAMESPACE = "client_cancellable_save"

///|
// One CID, one separator and the existing canonical Run binding.
pub const CANCELLABLE_SAVE_MAX_BYTES = 4168L

///|
/// Serialize the link from an original Run's save to its publication attempt.
/// This is record data. The original Journal still owns the transaction.
pub fn cancellable_save_entry_body(
  attempt_cid : String,
  binding : String,
) -> Bytes? {
  guard valid_sha256_cid(attempt_cid) &&
    !binding.is_empty() &&
    !binding.contains("\n") else {
    return None
  }
  let body = @utf8.encode(attempt_cid + "\n" + binding)
  if body.length().to_int64() <= CANCELLABLE_SAVE_MAX_BYTES {
    Some(body)
  } else {
    None
  }
}

///|
/// Select the exact attempt from a bounded entry and the original binding.
/// The caller still has to load the attempt and check its Run definition.
pub fn cancellable_save_entry_attempt(
  body : Bytes,
  binding : String,
) -> String? {
  guard body.length().to_int64() <= CANCELLABLE_SAVE_MAX_BYTES &&
    !binding.is_empty() &&
    !binding.contains("\n") else {
    return None
  }
  let text = @utf8.decode(body) catch { _ => return None }
  guard text.find("\n") == Some(71) else { return None }
  let attempt = text.unsafe_substring(start=0, end=71)
  if valid_sha256_cid(attempt) &&
    text.unsafe_substring(start=72, end=text.length()) == binding {
    Some(attempt)
  } else {
    None
  }
}
