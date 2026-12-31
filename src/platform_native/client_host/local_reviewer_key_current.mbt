///|
// Pure correspondence only. Neither this comparison nor a copied registration
// supplies authorization, original key custody, a grant or a signing claim.
fn local_reviewer_signing_registration_matches(
  selection : @credential_resource.NativeLocalSigningKeySelection,
  scope : String,
  policy : String,
  selected : @effect_resolution.NativeEffectReviewerSelection,
  installed : NativeLocalEffectReviewerSelection,
  registration : @effect_resolution.NativeEffectReviewerRegistration,
  kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Bool {
  let (enabled, purpose, principal, connection, _, key_id, _, public_key) = @credential_resource.native_local_signing_key_selection_projection(
    selection,
  )
  enabled &&
  purpose == @credential.ReviewerProof &&
  @credential_resource.native_local_signing_key_selection_allows_kind(
    selection, kind,
  ) &&
  installed.enabled &&
  principal == installed.principal &&
  connection == installed.connection &&
  key_id == installed.key_id &&
  public_key == installed.public_key_pem &&
  selected.principal_id == installed.principal &&
  reviewer_registration_matches_key_originals(
    registration,
    selected,
    installed.key_id,
    installed.reviewer_id,
    installed.public_key_pem,
    scope,
    policy,
  )
}

///|
fn reviewer_registration_matches_key_originals(
  registration : @effect_resolution.NativeEffectReviewerRegistration,
  selected : @effect_resolution.NativeEffectReviewerSelection,
  key_id : String,
  reviewer_id : String,
  public_key : String,
  scope : String,
  policy : String,
) -> Bool {
  registration.selection == selected &&
  registration.key_id == key_id &&
  registration.reviewer_id == reviewer_id &&
  registration.public_key_pem == public_key &&
  registration.authority_context_cid == scope &&
  registration.policy_cid == policy
}

///|
/// Read the existing independent Reviewer registration while revalidating this
/// authenticated original key. The original Client's read/Approval scope is
/// still checked by the existing Reviewer binding; it is not the signer's
/// authority context. This returns metadata, never an approval, key body,
/// signing grant, use claim or signature. Exact Checkpoint-owned preimage and
/// issuer-selected original grant bindings remain separate prerequisites.
pub fn NativeLocalSigningKeyOriginal::read_current_reviewer(
  self : NativeLocalSigningKeyOriginal,
  binding : NativeLocalEffectReviewerBinding,
) -> Result[
  @effect_resolution.NativeEffectReviewerRegistration,
  NativeLocalSigningOriginalIssue,
] {
  let account = self.account
  guard physical_equal(account.host, binding.host) &&
    account.kind == binding.installed.checkpoint_kind &&
    account.reviewer is Some(installed) &&
    installed.initial_original is None &&
    binding.installed.initial_original is None &&
    physical_equal(installed.host, binding.host) &&
    installed.file == binding.installed.file &&
    installed.original_bytes == binding.installed.original_bytes &&
    installed.reviewer == binding.installed.reviewer else {
    return Err(SigningOriginalUnavailable)
  }
  if self.require_current_key() is Err(issue) {
    return Err(issue)
  }
  let selected = binding.selected()
  let registration = match
    binding.read_current(selected, installed.reviewer.key_id) {
    Some(value) => value
    None => return Err(SigningOriginalUnavailable)
  }
  if !local_reviewer_signing_registration_matches(
      account.selection,
      account.scope,
      account.account_configuration_cid,
      selected,
      installed.reviewer,
      registration,
      kind=account.kind,
    ) {
    return Err(SigningOriginalUnavailable)
  }
  // The Review returns through its Host fence. Recheck the retained key
  // generation after its clock callback without restoring the same key again.
  self.require_live_signing_projection().map(_ => registration)
}
