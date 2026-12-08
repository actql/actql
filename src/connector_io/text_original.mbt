///|
/// Compare the physical request with the authorized read before disclosure.
/// The caller separately establishes the original response and invocation.
pub fn credential_http_text_original_matches(
  projection : FixedArray[String],
  use_cid : String,
  grant_cid : String,
  use_id : String,
  observed_verb : String,
  expected_verb : String,
  observed_target : String,
  expected_target : String,
  observed_bytes : Double,
  expected_bytes : Double,
  observed_body : String,
  expected_body : String,
) -> Bool {
  projection.length() >= 3 &&
  projection[0] == use_cid &&
  projection[1] == grant_cid &&
  projection[2] == use_id &&
  observed_verb == expected_verb &&
  observed_target == expected_target &&
  observed_bytes == expected_bytes &&
  observed_body == expected_body
}
