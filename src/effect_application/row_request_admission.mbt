///|
pub(all) enum EffectRowRequestField {
  RequestValue
  ApprovedAfter
  ApprovedIntended
  RequestTarget
  ApprovedTarget
  MappedValue
  MappedTarget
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
  let expected = match kind {
    "delete" => None
    "command" => Some(ApprovedIntended)
    "create" | "update" | "upsert" => Some(ApprovedAfter)
    _ => return false
  }
  effect_row_value_target_matches(
    kind,
    expected,
    ApprovedTarget,
    has_value,
    canonical_field,
  )
}

///|
pub fn effect_row_targets_existing(kind : String) -> Bool {
  match kind {
    "update" | "upsert" | "delete" | "command" => true
    _ => false
  }
}

///|
pub fn effect_row_mapped_request_matches(
  kind : String,
  has_value : () -> Bool,
  mapped_has_value : () -> Bool,
  canonical_field : (EffectRowRequestField) -> String,
) -> Bool {
  let expected = match kind {
    "delete" if !mapped_has_value() => None
    "create" | "update" | "upsert" | "command" => Some(MappedValue)
    _ => return false
  }
  effect_row_value_target_matches(
    kind,
    expected,
    MappedTarget,
    has_value,
    canonical_field,
  )
}

///|
/// Compare values already encoded in the Host's canonical data format.
pub fn effect_row_data_matches(left : String, right : String) -> Bool {
  left == right
}

///|
fn effect_row_value_target_matches(
  kind : String,
  expected_value : EffectRowRequestField?,
  expected_target : EffectRowRequestField,
  has_value : () -> Bool,
  canonical_field : (EffectRowRequestField) -> String,
) -> Bool {
  let matches_value = match expected_value {
    None => !has_value()
    Some(field) =>
      effect_row_data_matches(
        canonical_field(field),
        canonical_field(RequestValue),
      )
  }
  matches_value &&
  (
    !effect_row_targets_existing(kind) ||
    effect_row_data_matches(
      canonical_field(expected_target),
      canonical_field(RequestTarget),
    )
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
