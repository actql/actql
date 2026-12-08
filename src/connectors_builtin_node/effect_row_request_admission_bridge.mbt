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
#external
pub type JsEffectCommitMember

///|
#external
pub type JsEffectCommitDecision

///|
#external
pub type JsEffectCommitScopes

///|
extern "js" fn JsEffectCommitMember::kind(self : Self) -> String = "(member) => member.kind"

///|
extern "js" fn JsEffectCommitMember::approval(self : Self) -> String = "(member) => member.mapping.approval ?? ''"

///|
extern "js" fn JsEffectCommitDecision::approval_fields(
  self : Self,
) -> FixedArray[String] =
  #|(decision) => [decision?.basis, decision?.checkpointCid, decision?.resolutionCid]
  #|  .map(value => typeof value === 'string' ? value : '')

///|
extern "js" fn JsEffectCommitDecision::scope_fields(
  self : Self,
) -> FixedArray[String] =
  #|(decision) => {
  #|  const tuple = decision?.tuple;
  #|  const fields = [tuple?.connection, tuple?.resource, decision?.action,
  #|    decision?.boundary, decision?.subjectCid, tuple?.operation];
  #|  return fields.every(value => typeof value === 'string') ? fields : [];
  #|}

///|
extern "js" fn effect_decisions_by_scope(
  decisions : FixedArray[JsEffectCommitDecision],
  scopes : FixedArray[FixedArray[String]],
) -> JsEffectCommitScopes =
  #|(decisions, scopes) => new Map(decisions.map((decision, index) =>
  #|  [JSON.stringify(scopes[index]), decision]))

///|
#export_name("clientAdmitEffectCommitRow")
pub fn client_admit_effect_commit_row(
  original_member : JsEffectCommitMember,
  decision : JsEffectCommitDecision,
  admit_original : () -> JsEffectCommitRow,
  approval_refusal : () -> JsEffectCommitRefusal,
) -> JsEffectCommitRow {
  let fields = decision.approval_fields()
  let result : Result[JsEffectCommitRow, @effect.EffectCommitRowIssue[Unit]] = @effect.admit_effect_commit_row(
    original_member.kind(),
    () => original_member.approval(),
    fields[0],
    fields[1],
    fields[2],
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
#export_name("clientAdmitEffectCommitScopes")
pub fn client_admit_effect_commit_scopes(
  members : FixedArray[FixedArray[String]],
  decisions : FixedArray[JsEffectCommitDecision],
  subject_cid : String,
  reject : () -> JsEffectCommitScopes,
) -> JsEffectCommitScopes {
  let scopes = []
  for scope in members {
    guard scope is [connection, resource] else { return reject() }
    scopes.push((connection, resource))
  }
  let facts : Array[@effect.EffectCommitDecisionFacts] = []
  for decision in decisions {
    guard decision.scope_fields()
      is [connection, resource, action, boundary, subject_cid, operation] &&
      connection != "" &&
      resource != "" else {
      return reject()
    }
    facts.push({
      connection,
      resource,
      action,
      boundary,
      subject_cid,
      operation,
    })
  }
  if !@effect.effect_commit_decisions_admit(scopes, facts, subject_cid) {
    return reject()
  }
  let scope_keys : Array[FixedArray[String]] = facts.map(fact => {
    [fact.connection, fact.resource]
  })
  effect_decisions_by_scope(decisions, FixedArray::from_array(scope_keys[:]))
}

///|
#external
pub type JsEffectPreviewOrder

///|
extern "js" fn JsEffectPreviewOrder::change_cids(
  self : Self,
) -> FixedArray[String] = "(member) => member.changes.map(row => row.row_preview_cid)"

///|
extern "js" fn JsEffectPreviewOrder::row_order(
  self : Self,
) -> FixedArray[String] = "(member) => member.row_order"

///|
extern "js" fn freeze_effect_source_indexes(
  indexes : FixedArray[Int32],
) -> FixedArray[Int32] = "(indexes) => Object.freeze(indexes)"

///|
#export_name("clientEffectPreviewSourceIndexes")
pub fn client_effect_preview_source_indexes(
  original_member : JsEffectPreviewOrder,
  reject : () -> FixedArray[Int32],
) -> FixedArray[Int32] {
  match
    @effect.effect_preview_source_indexes(
      Array::from_fixed_array(original_member.change_cids()),
      Array::from_fixed_array(original_member.row_order()),
    ) {
    Some(indexes) =>
      freeze_effect_source_indexes(FixedArray::from_array(indexes[:]))
    None => reject()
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
  #|    case "mapped-value": return encode(row.value);
  #|    case "mapped-target": return encode(row.selector);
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
      MappedValue => "mapped-value"
      MappedTarget => "mapped-target"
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
extern "js" fn JsEffectRequestRow::expected_cid(self : Self) -> String = "({expectedRequestCid}) => typeof expectedRequestCid === 'string' ? expectedRequestCid : ''"

///|
#export_name("clientEffectRowRequestMatches")
pub fn client_effect_row_request_matches(
  kind : String,
  request_cid : String,
  row : JsEffectRequestRow,
) -> Bool {
  let expected = row.expected_cid()
  expected != "" &&
  @effect.effect_row_request_matches(
    kind,
    request_cid,
    Some(expected),
    () => row.has_value(),
    field => row.encode_field(field),
  )
}

///|
extern "js" fn JsEffectRequestRow::has_mapped_value(self : Self) -> Bool = "({row}) => row.value !== undefined"

///|
#export_name("clientEffectMappedRowMatches")
pub fn client_effect_mapped_row_matches(
  kind : String,
  row : JsEffectRequestRow,
) -> Bool {
  @effect.effect_row_mapped_request_matches(
    kind,
    () => row.has_value(),
    () => row.has_mapped_value(),
    field => row.encode_field(field),
  )
}

///|
#export_name("clientEffectRowTargetsExisting")
pub fn client_effect_row_targets_existing(kind : String) -> Bool {
  @effect.effect_row_targets_existing(kind)
}

///|
#external
pub type JsEffectRequestFacts

///|
extern "js" fn JsEffectRequestFacts::is_record(self : Self) -> Bool = "(facts) => facts != null && typeof facts === 'object'"

///|
extern "js" fn JsEffectRequestFacts::has_value(self : Self) -> Bool = "(facts) => facts.value !== undefined"

///|
extern "js" fn JsEffectRequestFacts::has_object_value(self : Self) -> Bool = "(facts) => facts.value != null && typeof facts.value === 'object'"

///|
extern "js" fn JsEffectRequestFacts::has_target(self : Self) -> Bool = "(facts) => facts.target !== undefined"

///|
#export_name("clientEffectRequestFactsAdmit")
pub fn client_effect_request_facts_admit(
  kind : String,
  facts : JsEffectRequestFacts,
) -> Bool {
  facts.is_record() &&
  (if kind == "delete" { !facts.has_value() } else { facts.has_object_value() }) &&
  facts.has_target() == @effect.effect_row_targets_existing(kind)
}
