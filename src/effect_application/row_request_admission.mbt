///|
pub(all) enum EffectRowRequestField {
  RequestValue
  ApprovedAfter
  ApprovedIntended
  RequestTarget
  ApprovedTarget
}

///|
/// Compare the write's proposed value and target to its Preview row.
/// Deletion has no payload, a Command uses its intended changes, and the
/// other writes use the approved after value. The create locator is already
/// bound to the Preview, independently of a provider-supplied target.
pub fn effect_row_preview_matches(
  kind : String,
  has_value : () -> Bool,
  canonical_field : (EffectRowRequestField) -> String,
) -> Bool {
  let matches_value = match kind {
    "delete" => !has_value()
    "command" =>
      canonical_field(ApprovedIntended) == canonical_field(RequestValue)
    "create" | "update" | "upsert" =>
      canonical_field(ApprovedAfter) == canonical_field(RequestValue)
    _ => false
  }
  matches_value &&
  (
    kind == "create" ||
    canonical_field(ApprovedTarget) == canonical_field(RequestTarget)
  )
}

///|
/// On dispatch and recovery the exact sealed request is an additional check.
pub fn effect_row_request_matches(
  kind : String,
  request_cid : String,
  expected_request_cid : String?,
  has_value : () -> Bool,
  canonical_field : (EffectRowRequestField) -> String,
) -> Bool {
  expected_request_cid == Some(request_cid) &&
  effect_row_preview_matches(kind, has_value, canonical_field)
}
