///|
fn recovered_source_context_current(
  original : ClientEffectKeyedOriginal,
  owner : PreparedClientEffectComputation,
  request : ClientRequestIdentity,
) -> Bool {
  physical_equal(original.prepared, owner) &&
  physical_equal(original.request, request) &&
  client_effect_keyed_original_current(original)
}

///|
/// DATA from the exact original checked Source. An equal Request envelope is
/// insufficient; this is the managed parent's retained nominal occurrence.
pub fn client_effect_keyed_original_source_evidence_facts(
  original : ClientEffectKeyedOriginal,
  owner : PreparedClientEffectComputation,
  request : ClientRequestIdentity,
) -> Result[Array[String], ClientEffectCommandContentIssue] {
  client_effect_keyed_original_source_evidence_facts_into(
    original, owner, request, @planning.query_source_evidence_fact_values,
  )
}

///|
fn[A] client_effect_keyed_original_source_evidence_facts_into(
  original : ClientEffectKeyedOriginal,
  owner : PreparedClientEffectComputation,
  request : ClientRequestIdentity,
  project : (@planning.QuerySourceEvidenceFacts) -> A,
) -> Result[A, ClientEffectCommandContentIssue] {
  guard recovered_source_context_current(original, owner, request) &&
    client_keyed_acquisition_source_evidence_facts(original.keyed)
    is Some(facts) else {
    return Err(ForeignInput)
  }
  Ok(project(facts))
}

///|
/// Restore the Source candidate through the SAME compiled/definition/keyed
/// original. Authenticated row association and physical Store custody are
/// independently required before this candidate becomes a Command input.
pub fn prepare_client_recovered_source_content_candidate(
  original : ClientEffectKeyedOriginal,
  owner : PreparedClientEffectComputation,
  request : ClientRequestIdentity,
  reference_wire : String,
  binding_wire : String,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  if !recovered_source_context_current(original, owner, request) {
    return Err(InvalidBinding("source_original"))
  }
  prepare_client_stored_run_captured_content(
    original.compiled,
    original.definition,
    original.keyed,
    reference_wire,
    binding_wire,
    limits,
  )
}
