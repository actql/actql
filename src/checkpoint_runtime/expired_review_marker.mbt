///|
pub const EXPIRED_CHECKPOINT_REVIEW_NAMESPACE : String = "expired_checkpoint_review"

///|
pub fn expired_checkpoint_review_marker(checkpoint : SealedCheckpoint) -> Bytes {
  @utf8.encode("expired\n" + checkpoint.checkpoint.checkpoint_id)
}

///|
/// Read the original locator after the Journal confirms the marker revision.
pub fn admit_expired_checkpoint_review_marker_id(body : Bytes) -> String? {
  let wire = @utf8.decode(body) catch { _ => return None }
  guard wire.has_prefix("expired\n") else { return None }
  let checkpoint_id = wire[8:].to_owned()
  guard !checkpoint_id.is_empty() && !checkpoint_id.contains("\n") else {
    return None
  }
  Some(checkpoint_id)
}
