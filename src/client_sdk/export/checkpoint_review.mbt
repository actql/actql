///|
#external
type CheckpointReviewReply

///|
extern "js" fn review_success(
  artifact_cid : String,
  bytes : Bytes,
) -> CheckpointReviewReply = "(artifactCid, bytes) => ({artifactCid, bytes})"

///|
extern "js" fn review_failure(code : String) -> CheckpointReviewReply = "code => ({code})"

///|
extern "js" fn JsonData::is_undefined(self : JsonData) -> Bool = "value => value === undefined"

///|
#export_name("verifyCheckpointReview")
pub fn verify_checkpoint_review(
  reply : JsonData,
  checkpoint_cid : String,
  max_bytes : Int32,
  expected_projection : JsonData,
) -> CheckpointReviewReply {
  let projection = if expected_projection.is_undefined() {
    None
  } else if expected_projection.is_string() {
    Some(expected_projection.as_text())
  } else {
    Some("")
  }
  match
    @checkpoint.verify_review_reply(
      reply.read(1),
      checkpoint_cid,
      max_bytes,
      projection,
    ) {
    Ok(review) => review_success(review.artifact_cid, review.bytes)
    Err(InvalidHostCheckpointReview) =>
      review_failure("InvalidHostCheckpointReview")
    Err(ReviewIntegrityFailed) => review_failure("ReviewIntegrityFailed")
  }
}

///|
#export_name("reviewContentMatchesCid")
pub fn review_content_matches_cid(bytes : Bytes, cid : String) -> Bool {
  @checkpoint.review_bytes_match_at_extent(bytes, cid)
}
