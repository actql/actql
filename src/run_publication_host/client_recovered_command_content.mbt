///|
/// The already authenticated, saved Command input provides the original policy
/// and capture subject. Restore the issuer binding against the same Run's
/// scope and lifetime, then derive the original holding, without reopening
/// acquisition or treating the row as proof that the holding is still present.
pub fn prepare_recovered_client_effect_command_capture(
  definition : @publication.PublicationContract,
  namespace_id : String,
  store : String,
  scope : String,
  original_wire : String,
  limits : @values.ReferenceLimits,
) -> Result[
  (@publication.CapturedContentReference, String)?,
  @publication.GeneratedContentReferenceIssue,
] {
  guard @publication.run_definition_lifetime(definition) is Some((_, expires)) else {
    return Err(InvalidBinding("source_run_lifetime"))
  }
  let (availability, issuer) = local_captured_content_storage_policy(
    store,
    scope,
    @publication.publication_contract_identity(definition),
    expires,
  ) catch {
    _ => return Err(Encoding)
  }
  @publication.prepare_recovered_captured_content_reference(
    original_wire, namespace_id, store, scope, expires, availability, issuer, limits,
  ).bind(value => {
    guard value is Some((candidate, authority)) else { return Ok(None) }
    guard captured_content_byte_holding_cid(definition, candidate, authority)
      is Some(holding) else {
      return Err(Encoding)
    }
    Ok(Some((candidate, holding)))
  })
}
