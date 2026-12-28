///|
/// A borrow of the prepared physical frames. The installed Host may select
/// it only after the original call set's capture decision.
pub struct ClientPreparedModelEvaluationInput {
  priv prepared : @model.ModelPreparedCallSet
  priv scope : @publication.BoundModelInvocationScope
  priv audience : @publication_host.ClientModelEvaluationAudience
}

///|
pub fn prepare_client_model_evaluation_input(
  prepared : @model.ModelPreparedCallSet,
  audience : @publication_host.ClientModelEvaluationAudience,
) -> ClientPreparedModelEvaluationInput? {
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    @model.prepared_model_call_count(prepared) is Some(count) &&
    count > 0 &&
    count == @publication.model_invocation_scope_slot_count(scope) &&
    audience.max_bytes > 0 &&
    @publication.valid_contract_cid(audience.authority_scope_cid) &&
    @publication.valid_contract_cid(audience.policy_cid) else {
    return None
  }
  let input = { prepared, scope, audience, }
  try {
    let meter = @encode.measuring_writer(audience.max_bytes, 100000, 64)
    input.emit(scope, meter)
    Some(input)
  } catch {
    _ => None
  }
}

///|
/// The same fixed-input writer measures this before materializing a copy.
pub fn ClientPreparedModelEvaluationInput::emit(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  guard physical_equal(self.scope, scope) &&
    @model.prepared_model_scope(self.prepared) is Some(bound) &&
    physical_equal(bound, scope) else {
    raise @encode.InvalidStructure
  }
  @encode.begin_object(writer)
  emit_deferred_model_text(
    writer,
    "authorityScopeCid",
    self.audience.authority_scope_cid,
  )
  emit_deferred_model_text(writer, "destination", self.audience.destination)
  @encode.key(writer, "inputs")
  @encode.begin_array(writer)
  for ordinal in 0..<@publication.model_invocation_scope_slot_count(scope) {
    guard @publication.model_invocation_scope_slot(scope, ordinal)
      is Some((slot, _, semantic)) &&
      @model.prepared_model_physical_request(self.prepared, ordinal)
      is Some((request, evidence)) &&
      request.slot == ordinal &&
      request.slot_cid == slot &&
      request.fixed_request_cid == semantic else {
      raise @encode.InvalidStructure
    }
    @encode.begin_object(writer)
    emit_deferred_model_text(
      writer,
      "contextManifest",
      evidence.context_manifest,
    )
    emit_deferred_model_text(writer, "fixedRequestCid", semantic)
    emit_deferred_model_text(writer, "modelCallSlotCid", slot)
    emit_deferred_model_text(writer, "renderedInput", evidence.rendered_input)
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "maxBytes")
  @encode.number_value(writer, self.audience.max_bytes.to_double())
  emit_deferred_model_text(writer, "policyCid", self.audience.policy_cid)
  emit_deferred_model_text(writer, "target", self.audience.target)
  @encode.end_object(writer)
}
