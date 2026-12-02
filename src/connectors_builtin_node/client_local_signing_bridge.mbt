///|
#export_name("clientLocalCheckpointProofPrepare")
pub fn client_local_checkpoint_proof_prepare(
  checkpoint_wire : String,
  unsigned_resolution_wire : String,
) -> Result[
  @publication_host.ClientLocalCheckpointProof,
  @publication_host.ClientLocalCheckpointProofIssue,
] {
  @publication_host.prepare_client_local_checkpoint_proof(
    checkpoint_wire, unsigned_resolution_wire,
  )
}

///|
#export_name("clientLocalCheckpointProofPreimage")
pub fn client_local_checkpoint_proof_preimage(
  proof : @publication_host.ClientLocalCheckpointProof,
) -> String {
  proof.preimage()
}

///|
#export_name("clientLocalCheckpointProofActor")
pub fn client_local_checkpoint_proof_actor(
  proof : @publication_host.ClientLocalCheckpointProof,
) -> String {
  proof.actor()
}

///|
#export_name("clientLocalCheckpointProofSeal")
pub fn client_local_checkpoint_proof_seal(
  proof : @publication_host.ClientLocalCheckpointProof,
  key_id : String,
  signature : String,
) -> Result[String, @publication_host.ClientLocalCheckpointProofIssue] {
  proof.seal(key_id, signature)
}

///|
#export_name("clientLocalCheckpointProofEffectSubject")
pub fn client_local_checkpoint_proof_effect_subject(
  materials : @publication_host.ClientEffectRunMaterials,
  reference_wire : String,
  checkpoint_wire : String,
) -> Result[(String, String), @publication_host.ClientLocalCheckpointProofIssue] {
  @publication_host.client_local_checkpoint_effect_subject(
    materials, reference_wire, checkpoint_wire,
  )
}

///|
/// Project the same admitted Run's immutable lifetime. This is neither a new
/// admission nor a renewal; the Host retains current authority independently.
#export_name("clientLocalCheckpointRunLifetime")
pub fn client_local_checkpoint_run_lifetime(
  definition : @publication.PublicationContract,
  expected_cid : String,
) -> Result[(String, String), @publication_host.ClientLocalCheckpointProofIssue] {
  if @publication.publication_contract_identity(definition) != expected_cid {
    return Err(ForeignOriginal)
  }
  match @publication.run_definition_lifetime(definition) {
    Some(lifetime) => Ok(lifetime)
    None => Err(ForeignOriginal)
  }
}

///|
/// Canonical public-byte identity only. The Host must independently retain the
/// actual adopted private key, generation, purpose and current authority.
#export_name("clientLocalSigningPublicKeyOriginal")
pub fn client_local_signing_public_key_original(
  raw32 : Bytes,
) -> Result[(String, String), @credential.LocalSigningPublicKeyIssue] {
  match @credential.prepare_local_signing_public_key(raw32) {
    Ok(key) => Ok((key.json(), key.cid()))
    Err(issue) => Err(issue)
  }
}

///|
/// Packaged policy DATA for explicit first initialization only. The Host must
/// persist this original with its actual initialization intent; this getter
/// cannot backfill a missing adoption or authorize a physical key operation.
#export_name("clientLocalSigningBootstrapOriginal")
pub fn client_local_signing_bootstrap_original() -> (String, String) {
  let policy = @publication_host.client_local_default_signing_bootstrap_policy()
  (policy.original_wire(), policy.cid())
}

///|
/// Authenticate saved policy DATA and compute the first issue's finite
/// candidate. The actual clock sample, original intent, key custody, current
/// authority and durable one-shot claim remain the physical Host's duties.
#export_name("clientLocalSigningBootstrapIssue")
pub fn client_local_signing_bootstrap_issue(
  policy_wire : String,
  policy_cid : String,
  initialization_intent_cid : String,
  trusted_sample_ms : Int64,
  original_valid_until_ms : Int64,
) -> Result[
  (String, Int64, Int64, Int32),
  @publication_host.ClientLocalSigningBootstrapIssueError,
] {
  let policy = match
    @publication_host.admit_client_local_signing_bootstrap_policy(
      policy_wire, policy_cid,
    ) {
    Ok(policy) => policy
    Err(issue) => return Err(issue)
  }
  let issuer = match policy.issuer_identity(initialization_intent_cid) {
    Ok(issuer) => issuer
    Err(issue) => return Err(issue)
  }
  let issue = match
    policy.prepare_first_issue(trusted_sample_ms, Some(original_valid_until_ms)) {
    Ok(issue) => issue
    Err(issue) => return Err(issue)
  }
  Ok((issuer, issue.sampled_at(), issue.expires_at(), policy.max_uses()))
}

///|
/// DATA metadata only. The physical Host must independently retain original
/// key/issuer/current authority and the durable claim before signing. An admitted
/// grant/use here is not an adoption, permission, signature or cleanup ACK.
#export_name("clientLocalSigningGrantAdmit")
pub fn client_local_signing_grant_admit(
  wire : String,
  cid : String,
) -> @credential.LocalSigningCredentialGrant raise NodeHostFailure {
  match @credential.admit_local_signing_credential_grant_json(wire, cid) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("clientLocalSigningGrantWire")
pub fn client_local_signing_grant_wire(
  grant : @credential.LocalSigningCredentialGrant,
) -> String raise NodeHostFailure {
  match @credential.local_signing_credential_grant_json(grant) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("clientLocalSigningGrantCid")
pub fn client_local_signing_grant_cid(
  grant : @credential.LocalSigningCredentialGrant,
) -> String {
  @credential.local_signing_credential_grant_cid(grant)
}

///|
#export_name("clientLocalSigningGrantScope")
pub fn client_local_signing_grant_scope(
  grant : @credential.LocalSigningCredentialGrant,
) -> @credential.LocalSigningCredentialScope {
  @credential.local_signing_credential_grant_scope(grant)
}

///|
#export_name("clientLocalSigningGrantMaxUses")
pub fn client_local_signing_grant_max_uses(
  grant : @credential.LocalSigningCredentialGrant,
) -> Int32 {
  let (maximum, _) = @credential.local_signing_credential_grant_limits(grant)
  maximum
}

///|
#export_name("clientLocalSigningGrantExpires")
pub fn client_local_signing_grant_expires(
  grant : @credential.LocalSigningCredentialGrant,
) -> Int64 {
  let (_, expires) = @credential.local_signing_credential_grant_limits(grant)
  expires
}

///|
/// Prepare a candidate using an explicitly retained scope. Never infer current
/// authority from the candidate's own saved grant or claim an ordinal here.
#export_name("clientLocalSigningUsePrepare")
pub fn client_local_signing_use_prepare(
  grant : @credential.LocalSigningCredentialGrant,
  use_id : String,
  now : Int64,
  used_count : Int32,
  revoked : Bool,
  expected_scope : @credential.LocalSigningCredentialScope,
) -> @credential.LocalSigningCredentialUse raise NodeHostFailure {
  match
    @credential.prepare_local_signing_credential_use(
      grant, use_id, now, used_count, revoked, expected_scope,
    ) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("clientLocalSigningUseAdmit")
pub fn client_local_signing_use_admit(
  grant : @credential.LocalSigningCredentialGrant,
  wire : String,
  cid : String,
) -> @credential.LocalSigningCredentialUse raise NodeHostFailure {
  match @credential.admit_local_signing_credential_use_json(grant, wire, cid) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("clientLocalSigningUseWire")
pub fn client_local_signing_use_wire(
  value : @credential.LocalSigningCredentialUse,
) -> String raise NodeHostFailure {
  match @credential.local_signing_credential_use_json(value) {
    Ok(value) => value
    Err(issue) => raise RemoteCredential(issue)
  }
}

///|
#export_name("clientLocalSigningUseCid")
pub fn client_local_signing_use_cid(
  value : @credential.LocalSigningCredentialUse,
) -> String {
  @credential.local_signing_credential_use_cid(value)
}

///|
#export_name("clientLocalSigningUseGrantCid")
pub fn client_local_signing_use_grant_cid(
  value : @credential.LocalSigningCredentialUse,
) -> String {
  let (cid, _, _) = @credential.local_signing_credential_use_projection(value)
  cid
}

///|
#export_name("clientLocalSigningUseId")
pub fn client_local_signing_use_id(
  value : @credential.LocalSigningCredentialUse,
) -> String {
  let (_, id, _) = @credential.local_signing_credential_use_projection(value)
  id
}

///|
#export_name("clientLocalSigningUseOrdinal")
pub fn client_local_signing_use_ordinal(
  value : @credential.LocalSigningCredentialUse,
) -> Int32 {
  let (_, _, ordinal) = @credential.local_signing_credential_use_projection(
    value,
  )
  ordinal
}

///|
#export_name("clientLocalSigningUseCheck")
pub fn client_local_signing_use_check(
  value : @credential.LocalSigningCredentialUse,
  now : Int64,
  revoked : Bool,
  expected_scope : @credential.LocalSigningCredentialScope,
) -> Unit raise NodeHostFailure {
  match
    @credential.validate_local_signing_credential_use_binding(
      value, now, revoked, expected_scope,
    ) {
    Ok(_) => ()
    Err(issue) => raise RemoteCredential(issue)
  }
}
