///|
#derive(Debug)
pub(all) enum ReviewReplyIssue {
  InvalidHostCheckpointReview
  ReviewIntegrityFailed
}

///|
pub(all) struct VerifiedReviewReply {
  artifact_cid : String
  bytes : Bytes
}

///|
/// The response envelope names the requested Checkpoint and the bounded
/// artifact. Only the verified bytes can leave the common reader.
pub fn verify_review_reply(
  value : Json,
  checkpoint_cid : String,
  max_bytes : Int32,
  expected_projection : String?,
) -> Result[VerifiedReviewReply, ReviewReplyIssue] {
  guard value is Object(fields) &&
    fields.length() == 5 &&
    fields.get("kind") == Some(Json::string("review")) &&
    fields.get("checkpointCid") == Some(Json::string(checkpoint_cid)) &&
    valid_cid(checkpoint_cid) &&
    fields.get("artifactCid") is Some(String(artifact_cid)) &&
    valid_cid(artifact_cid) &&
    fields.get("byteLength") is Some(Number(length, ..)) &&
    length >= 1.0 &&
    length <= max_bytes.to_double() &&
    fields.get("contentBase64") is Some(String(content)) &&
    !content.is_empty() &&
    content.length() % 4 == 0 else {
    return Err(InvalidHostCheckpointReview)
  }
  let padding = if content.has_suffix("==") {
    2
  } else if content.has_suffix("=") {
    1
  } else {
    0
  }
  guard (content.length() / 4 * 3 - padding).to_double() == length else {
    return Err(InvalidHostCheckpointReview)
  }
  let bytes = @base64.decode(content[:]) catch {
    _ =>
      // Structurally valid Base64 with unused low bits set is a noncanonical
      // spelling of the same bytes, distinct from a malformed envelope.
      return Err(
        if valid_base64(content) {
          ReviewIntegrityFailed
        } else {
          InvalidHostCheckpointReview
        },
      )
  }
  guard (
      expected_projection is None || expected_projection == Some(artifact_cid)
    ) &&
    review_bytes_match_at_extent(bytes, artifact_cid) else {
    return Err(ReviewIntegrityFailed)
  }
  Ok({ artifact_cid, bytes, })
}

///|
pub fn read_review_reply_wire(
  wire : String,
  checkpoint_cid : String,
  max_bytes : Int32,
  response_max : Int32,
) -> Result[VerifiedReviewReply, ReviewReplyIssue] {
  guard @source.parse_json(wire, {
      max_input_bytes: response_max,
      max_nodes: 32,
      max_depth: 6,
    })
    is Ok({ value: @source.Object(original), .. }) else {
    return Err(InvalidHostCheckpointReview)
  }
  let fields : Map[String, Json] = Map([])
  for field in original {
    fields[field.key] = match field.value.value {
      @source.String(text) => Json::string(text)
      @source.Number(number) => Json::number(number)
      _ => return Err(InvalidHostCheckpointReview)
    }
  }
  verify_review_reply(Json::object(fields), checkpoint_cid, max_bytes, None)
}

///|
/// The admitted byte count also bounds the possible JSON nodes and depth.
pub fn review_bytes_match_at_extent(raw : Bytes, cid : String) -> Bool {
  let extent = if raw.length() < 2 { 2 } else { raw.length() }
  review_bytes_match_cid(raw, cid, {
    max_wire_bytes: extent,
    max_nodes: extent,
    max_depth: extent,
  })
}
