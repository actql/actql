///|
#external
pub type JsEffectRequestRow

///|
#external
pub type JsEffectCommitRow

///|
#external
pub type JsEffectCommitRefusal

///|
extern "js" fn throw_effect_commit_error(
  cause : JsEffectCommitRefusal,
) -> JsEffectCommitRow = "(cause) => { throw cause; }"

///|
#export_name("clientAdmitEffectCommitRow")
pub fn client_admit_effect_commit_row(
  requirement : String,
  decision_basis : String,
  checkpoint_cid : String,
  resolution_cid : String,
  admit_original : () -> JsEffectCommitRow,
  approval_refusal : () -> JsEffectCommitRefusal,
) -> JsEffectCommitRow {
  // The synchronous JS port's exceptions cross with their original identity.
  let result : Result[JsEffectCommitRow, @effect.EffectCommitRowIssue[Unit]] = @effect.admit_effect_commit_row(
    requirement,
    decision_basis,
    checkpoint_cid,
    resolution_cid,
    () => Ok(admit_original()),
  )
  match result {
    Ok(row) => row
    Err(ApprovalRequired) => throw_effect_commit_error(approval_refusal())
    Err(PreviewRejected(_)) =>
      abort("Unreachable JS Effect commit admission result")
  }
}

///|
extern "js" fn JsEffectRequestRow::has_value(self : Self) -> Bool =
  #|({entry}) => entry.value !== undefined

///|
extern "js" fn JsEffectRequestRow::canonical_field(
  self : Self,
  field : String,
) -> String =
  #|({entry, row, encode}, field) => {
  #|  switch (field) {
  #|    case "request-value": return encode(entry.value);
  #|    case "approved-after": return encode(row.after?.value);
  #|    case "approved-intended": return encode(row.intended_changes?.value);
  #|    case "request-target": return encode(entry.target);
  #|    case "approved-target": return encode(row.target_row_identity);
  #|    default: throw new Error("UnknownEffectRequestRowField");
  #|  }
  #|}

///|
fn JsEffectRequestRow::encode_field(
  self : Self,
  field : @effect.EffectRowRequestField,
) -> String {
  self.canonical_field(
    match field {
      RequestValue => "request-value"
      ApprovedAfter => "approved-after"
      ApprovedIntended => "approved-intended"
      RequestTarget => "request-target"
      ApprovedTarget => "approved-target"
    },
  )
}

///|
#export_name("clientEffectRowPreviewMatches")
pub fn client_effect_row_preview_matches(
  kind : String,
  row : JsEffectRequestRow,
) -> Bool {
  @effect.effect_row_preview_matches(kind, () => row.has_value(), field => {
    row.encode_field(field)
  })
}

///|
#export_name("clientEffectRowRequestMatches")
pub fn client_effect_row_request_matches(
  kind : String,
  request_cid : String,
  expected_request_cid : String,
  has_expected_request : Bool,
  row : JsEffectRequestRow,
) -> Bool {
  @effect.effect_row_request_matches(
    kind,
    request_cid,
    if has_expected_request {
      Some(expected_request_cid)
    } else {
      None
    },
    () => row.has_value(),
    field => row.encode_field(field),
  )
}
