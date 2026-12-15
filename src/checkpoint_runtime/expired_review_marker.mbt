///|
pub const EXPIRED_CHECKPOINT_REVIEW_NAMESPACE : String = "expired_checkpoint_review"

///|
pub fn expired_checkpoint_review_marker(checkpoint : SealedCheckpoint) -> Bytes {
  @utf8.encode("expired\n" + checkpoint.checkpoint.checkpoint_id)
}
