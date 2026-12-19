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
