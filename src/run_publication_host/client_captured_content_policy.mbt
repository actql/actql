///|
/// Compute the existing installed-local Content policy identities. Actual
/// availability is proved later by the original Store custody.
pub fn local_captured_content_storage_policy(
  store_authority_cid : String,
  workspace_scope_cid : String,
  definition_cid : String,
  expires_at : String,
) -> (String, String) raise @encode.EncodeFailure {
  let availability = @encode.hashing_writer(1024, 16, 4)
  @encode.begin_object(availability)
  @encode.key(availability, "expiresAt")
  @encode.string_value(availability, expires_at)
  @encode.key(availability, "name")
  @encode.string_value(availability, "content-availability")
  @encode.key(availability, "runDefinitionCid")
  @encode.string_value(availability, definition_cid)
  @encode.key(availability, "storeAuthorityCid")
  @encode.string_value(availability, store_authority_cid)
  @encode.key(availability, "version")
  @encode.string_value(availability, "actql-installed-local-policy/0.1")
  @encode.end_object(availability)
  let availability_cid = "sha256:" + @encode.finish_hash(availability)
  let issuer = @encode.hashing_writer(1024, 16, 4)
  @encode.begin_object(issuer)
  @encode.key(issuer, "authorityScopeCid")
  @encode.string_value(issuer, workspace_scope_cid)
  @encode.key(issuer, "name")
  @encode.string_value(issuer, "content-issuer")
  @encode.key(issuer, "storeAuthorityCid")
  @encode.string_value(issuer, store_authority_cid)
  @encode.key(issuer, "version")
  @encode.string_value(issuer, "actql-installed-local-policy/0.1")
  @encode.end_object(issuer)
  (availability_cid, "sha256:" + @encode.finish_hash(issuer))
}

///|
/// Select the existing ContentRef binding from the admitted Run and keyed
/// Source. Capture authority belongs to the particular physical read.
pub fn local_keyed_captured_content_binding(
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  namespace_id : String,
  store : String,
  scope : String,
  read_subject : String,
) -> Result[
  @publication.GeneratedContentBinding,
  @publication.GeneratedContentReferenceIssue,
] {
  guard @publication.run_definition_lifetime(definition) is Some((_, expires)) else {
    return Err(InvalidBinding("source_run_lifetime"))
  }
  guard client_keyed_acquisition_source_evidence_facts(keyed) is Some(facts) else {
    return Err(InvalidBinding("source_facts"))
  }
  let (availability, issuer) = local_captured_content_storage_policy(
    store,
    scope,
    @publication.publication_contract_identity(definition),
    expires,
  ) catch {
    _ => return Err(Encoding)
  }
  Ok({
    content_store_id: namespace_id,
    content_store_cid: store,
    workspace_scope_cid: scope,
    storage_scope: "workspace",
    retention_class: "local-content",
    expires_at: Some(expires),
    availability_evidence_cid: availability,
    effective_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    issuer_contract_cid: issuer,
    capture_authority_cid: read_subject,
  })
}
