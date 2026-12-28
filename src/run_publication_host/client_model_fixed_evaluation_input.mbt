///|
/// The audience of the existing full Evidence opt-in. The fixed input's
/// authenticated scope supplies the Run, original input, Account and slots.
pub(all) struct ClientModelEvaluationAudience {
  authority_scope_cid : String
  target : String
  destination : String
  policy_cid : String
  max_bytes : Int32
}

///|
/// Optional original rendering attached to an authenticated fixed input.
/// Keeping the parsed object avoids copying each string out of the snapshot.
pub struct ClientSavedModelEvaluationInput {
  priv scope : @publication.BoundModelInvocationScope
  priv authority_scope_cid : String
  priv target : String
  priv destination : String
  priv policy_cid : String
  priv inputs : Array[Json]
}

///|
fn read_client_saved_model_evaluation_input(
  snapshot : Json,
  scope : @publication.BoundModelInvocationScope,
) -> ClientSavedModelEvaluationInput? {
  try {
    let value = @checkpoint.model_original_field(snapshot, "evaluation")
    let authority_scope_cid = @checkpoint.model_original_text(
      value, "authorityScopeCid",
    )
    let policy_cid = @checkpoint.model_original_text(value, "policyCid")
    guard @publication.valid_contract_cid(authority_scope_cid) &&
      @publication.valid_contract_cid(policy_cid) &&
      @checkpoint.model_original_field(value, "inputs") is Array(inputs) &&
      !inputs.is_empty() &&
      inputs.length() == @publication.model_invocation_scope_slot_count(scope) else {
      return None
    }
    Some({
      scope,
      authority_scope_cid,
      target: @checkpoint.model_original_text(value, "target"),
      destination: @checkpoint.model_original_text(value, "destination"),
      policy_cid,
      inputs,
    })
  } catch {
    _ => None
  }
}

///|
/// The caller must still check current custody and match the settled Attempt.
pub fn ClientSavedModelEvaluationInput::original_at(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  audience : ClientModelEvaluationAudience,
  ordinal : Int32,
) -> (String, String)? {
  guard @publication.model_invocation_scope_cid(self.scope) ==
    @publication.model_invocation_scope_cid(scope) &&
    self.authority_scope_cid == audience.authority_scope_cid &&
    self.target == audience.target &&
    self.destination == audience.destination &&
    self.policy_cid == audience.policy_cid &&
    self.inputs.get(ordinal) is Some(entry) &&
    @publication.model_invocation_scope_slot(scope, ordinal)
    is Some((slot, _, semantic)) else {
    return None
  }
  try {
    guard @checkpoint.model_original_text(entry, "modelCallSlotCid") == slot &&
      @checkpoint.model_original_text(entry, "fixedRequestCid") == semantic else {
      return None
    }
    let rendered_input = @checkpoint.model_original_text(entry, "renderedInput")
    let context_manifest = @checkpoint.model_original_text(
      entry, "contextManifest",
    )
    guard audience.max_bytes > 0 &&
      @scalar.utf8_length_within(rendered_input, audience.max_bytes)
      is Some(bytes) &&
      @scalar.utf8_length_within(context_manifest, audience.max_bytes - bytes)
      is Some(_) else {
      return None
    }
    Some((rendered_input, context_manifest))
  } catch {
    _ => None
  }
}
