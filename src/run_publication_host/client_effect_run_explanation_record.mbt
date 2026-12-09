///|
/// The same aggregate limit as the original Effect Explanation capture.
pub const CLIENT_EFFECT_RUN_EXPLANATION_BYTES : Int32 = 65536

///|
/// The digest, Definition CID and separators are outside the facet budget.
pub const CLIENT_EFFECT_RUN_EXPLANATION_RECORD_BYTES : Int32 = 65677

///|
pub(all) struct ClientEffectRunExplanationWires {
  compiled_plan : String
  plan : String
  facts : String
  context : String
  invocation_template : String
}

///|
pub fn client_effect_run_explanation_point(
  request : ClientRequestIdentity,
) -> ClientJournalPhysicalKey {
  {
    namespace_name: CLIENT_EFFECT_RUN_EXPLANATION_NAMESPACE,
    key: client_request_scope_cid(request),
  }
}

///|
pub fn prepare_client_effect_run_explanation_record(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wires : ClientEffectRunExplanationWires,
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  let mut remaining = CLIENT_EFFECT_RUN_EXPLANATION_BYTES
  let facets = [
    wires.compiled_plan,
    wires.plan,
    wires.facts,
    wires.context,
    wires.invocation_template,
  ]
  for wire in facets {
    guard @scalar.admit_utf8_length(wire, remaining) is Ok(bytes) else {
      return Err(CapacityExceeded)
    }
    if bytes == 0 || wire.contains("\n") {
      return Err(Encoding)
    }
    remaining -= bytes
  }
  let payload = @publication.publication_contract_identity(definition) +
    "\n" +
    facets.join("\n")
  guard @sha.text_hex(payload) is Ok(digest) else { return Err(Encoding) }
  Ok({
    target: client_effect_run_explanation_point(request),
    expected_revision: None,
    body: @utf8.encode(digest + "\n" + payload),
  })
}

///|
pub fn read_client_effect_run_explanation_record(
  row : ClientJournalPhysicalRow,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[ClientEffectRunExplanationWires, ClientLocalOriginalCodecIssue] {
  if row.body.length() > CLIENT_EFFECT_RUN_EXPLANATION_RECORD_BYTES {
    return Err(ConfigurationLimit)
  }
  guard row.key == client_request_scope_cid(request) && row.revision == 0L else {
    return Err(InvalidOriginal)
  }
  let text = @utf8.decode(row.body) catch { _ => return Err(InvalidOriginal) }
  guard text.split("\n").to_array()
    is [digest, cid, compiled_plan, plan, facts, context, invocation_template] &&
    digest.length() == 64 &&
    cid == @publication.publication_contract_identity(definition) &&
    @sha.text_hex(text.unsafe_substring(start=65, end=text.length()))
    is Ok(expected) &&
    digest == expected else {
    return Err(InvalidOriginal)
  }
  Ok({
    compiled_plan: compiled_plan.to_owned(),
    plan: plan.to_owned(),
    facts: facts.to_owned(),
    context: context.to_owned(),
    invocation_template: invocation_template.to_owned(),
  })
}
