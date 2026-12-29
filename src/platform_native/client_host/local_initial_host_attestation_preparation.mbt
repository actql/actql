///|
/// Internal reasons on the shared saved-row path. Public adapters retain
/// their existing apply-refusal projection.
pub(all) enum NativeLocalEffectRowIssue {
  Basis(@effect.InstalledEffectRowBasisIssue)
  BasisOriginalUnavailable
  BasisKeyUnavailable
  BasisRetentionUnavailable
  ContentAuthorityDenied
  ContentAuthorityRead(NativeLocalAdoptionIssue)
  ContentOriginalUnavailable
  ContentStoreChanged
  ContentReference(@publication.GeneratedContentReferenceIssue)
  ContentReferenceChanged
  ContentLayoutUnavailable
  ContentUnavailable
  WorkUnclaimed
  WorkExpired
  WorkClosed
  WorkStore(NativeLocalStoreOperationIssue)
  WorkStopped
  ProjectChanged
  ProjectRead(NativeLocalAdoptionIssue)
  AttemptInterrupted
}

///|
pub(all) enum NativeLocalInitialHostAttestationIssue {
  HostAttestationUnavailable
  HostAttestationOriginal(NativeLocalAdoptionIssue)
  HostAttestationAccount(NativeLocalSigningAccountIssue)
  HostAttestationReviewer(NativeLocalEffectReviewerBindingIssue)
  HostAttestationProof(NativeLocalInitialResolutionSigningIssue)
  HostAttestationBody(@checkpoint.ResolutionIssue)
  HostAttestationAuthorization(@authorization.DispatchBindingIssue)
  HostAttestationJournal(NativeClientRunJournalIssue)
  HostAttestationCredential(@credential_resource.NativeCredentialResourceIssue)
  HostAttestationPhysical(@crypto.NativeSignatureIssue)
  HostAttestationRow(NativeLocalEffectRowIssue)
}

///|
/// One durable unsigned preparation in the existing Host/Checkpoint assembly.
/// No use, physical signing attempt, signature or approval is issued here.
struct NativeLocalInitialHostAttestationPreparation {
  authenticated : NativeLocalAuthenticatedEffectReviewer
  account : NativeLocalInitialHostSigningAccount
  reviewer_current : NativeLocalInitialSigningCurrent
  original : NativeLocalGrantOriginal
  admitted : @checkpoint.AdmittedResolution
  wire : String
  scope : @credential.LocalSigningCredentialScope
}

///|
fn local_initial_host_attestation_current_locked(
  reviewer : NativeLocalInitialSigningCurrent,
  account : NativeLocalInitialHostSigningAccount,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match reviewer.require_locked(reads~) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match account.require_current_account() {
    Err(_) => return Err(AuthorizationDenied)
    Ok(_) => ()
  }
  // Account callbacks cannot retire the retained paired subject and leave a
  // stale successful tuple. This terminal read invokes no callbacks.
  guard reviewer.subject.original_subject_after_current() is Ok(signing_subject) &&
    signing_subject == reviewer.scope.subject else {
    return Err(AuthorizationDenied)
  }
  Ok(())
}

///|
/// Select the actual initialized Host Sign account explicitly. The complete
/// first unsigned wrapper and its trusted verification instant commit together
/// before any later signing use. Reopening reads that same instant/body; it
/// neither samples a replacement time nor repairs an absent preparation row.
pub fn NativeLocalAuthenticatedEffectReviewer::prepare_initial_host_attestation(
  self : NativeLocalAuthenticatedEffectReviewer,
  account : NativeLocalInitialHostSigningAccount,
  materials : NativeLocalReviewerProofMaterials,
  operation_id : String,
  approval_evidence_wire~ : String? = None,
  earlier_valid_until~ : Int64? = None,
) -> Result[
  NativeLocalInitialHostAttestationPreparation,
  NativeLocalInitialHostAttestationIssue,
] {
  // Reject mismatched originals before borrowing the Account's Read.
  let binding = self.binding
  let host = binding.host
  guard materials.proof is ResolutionOriginal(_) &&
    physical_equal(binding, materials.reviewer) &&
    physical_equal(host, account.original.reviewer.host) &&
    self.registration == materials.registration &&
    self.authentication.proof_preimage == materials.proof.preimage() &&
    account.matches_attestation_reviewer(materials) else {
    return Err(HostAttestationUnavailable)
  }
  match account.original.reviewer.original_read {
    None =>
      self.prepare_initial_host_attestation_with_operations(
        account,
        materials,
        operation_id,
        approval_evidence_wire~,
        earlier_valid_until~,
        operations=standalone_journal_access(host.database),
      )
    Some((capture, _)) => {
      if materials.reviewer.approval_scope is SavedApproval(saved) &&
        !physical_equal(saved.capture, capture) {
        return Err(HostAttestationUnavailable)
      }
      match capture.retain_initial_signing_journal_controls() {
        Err(issue) => return Err(HostAttestationOriginal(issue))
        Ok(_) => ()
      }
      capture.with_initial_host_signing_operations(self.binding.host, operations => {
        self.prepare_initial_host_attestation_with_operations(
          account,
          materials,
          operation_id,
          approval_evidence_wire~,
          earlier_valid_until~,
          operations~,
        )
      })
    }
  }
}

///|
fn NativeLocalInitialHostSigningAccount::matches_attestation_reviewer(
  self : Self,
  materials : NativeLocalReviewerProofMaterials,
) -> Bool {
  let binding = materials.reviewer
  match (self.installed, materials.key) {
    (Some(installed), InitialReviewerKey(key)) =>
      physical_equal(installed.host, binding.host) &&
      installed.file == binding.installed.file &&
      installed.original_bytes == binding.installed.original_bytes &&
      key.original.exported == self.original.reviewer.exported &&
      key.original.control_body == self.original.reviewer.control_body
    (None, ConfiguredReviewerKey(key)) =>
      binding.approval_scope is PreparationApproval(held) &&
      key.account.capture is Some(capture) &&
      physical_equal(capture, held.capture) &&
      self.original.reviewer.original_read is Some((owner, _)) &&
      physical_equal(owner, capture) &&
      key.public_key.raw32() is Ok(reviewer_key) &&
      self.original.public_key.raw32() is Ok(host_key) &&
      reviewer_key != host_key
    (None, ExternalEffectReviewerKey(installed)) =>
      physical_equal(installed, binding.installed) &&
      (
        installed.https_account is Some(_) ||
        installed.operator_effect_selection(
          materials.original.artifact.checkpoint.kind,
          None,
        )
        is Some(_)
      ) &&
      binding.crypto.ed25519_public_key_raw32(installed.reviewer.public_key_pem)
      is Ok(reviewer_key) &&
      self.original.public_key.raw32() is Ok(host_key) &&
      reviewer_key != host_key
    _ => false
  }
}

///|
fn NativeLocalAuthenticatedEffectReviewer::prepare_initial_host_attestation_with_operations(
  self : NativeLocalAuthenticatedEffectReviewer,
  account : NativeLocalInitialHostSigningAccount,
  materials : NativeLocalReviewerProofMaterials,
  operation_id : String,
  approval_evidence_wire~ : String? = None,
  earlier_valid_until~ : Int64? = None,
  operations~ : NativeClientJournalOperationAccess,
) -> Result[
  NativeLocalInitialHostAttestationPreparation,
  NativeLocalInitialHostAttestationIssue,
] {
  let reads = Some(operations.reads)
  let binding = self.binding
  let host = binding.host
  match account.require_current_account() {
    Err(issue) => return Err(HostAttestationAccount(issue))
    Ok(_) => ()
  }
  if binding.read_current(self.registration.selection, self.registration.key_id) !=
    Some(self.registration) {
    return Err(HostAttestationUnavailable)
  }
  let key_configuration_cid = match
    local_adoption_digest(
      host.epoch.crypto,
      account.original.reviewer.control_body,
    ) {
    Ok(value) => value
    Err(_) => return Err(HostAttestationUnavailable)
  }
  let key_generation_cid = match
    local_adoption_digest(host.epoch.crypto, account.original.exported) {
    Ok(value) => value
    Err(_) => return Err(HostAttestationUnavailable)
  }
  let host_key = if materials.key
    is (ExternalEffectReviewerKey(_) | ConfiguredReviewerKey(_)) {
    let public_key = account.original.public_key.cid()
    Some(NativeLocalReviewerKeyScopeFields::{
      account_configuration_cid: host.session.configuration.configuration_cid(),
      account_id: host.session.configuration.account_id(),
      authority_scope_cid: account.authority_scope_cid,
      host_adoption_cid: host.adoption_cid,
      key_configuration_cid,
      key_generation_cid,
      key_id: public_key,
      key_public_key_cid: public_key,
      principal: account.principal,
    })
  } else {
    None
  }
  let reviewer_current = match
    materials.prepare_initial_signing_current(operation_id, host_key~) {
    Ok(value) => value
    Err(issue) => return Err(HostAttestationProof(issue))
  }
  let reviewer_scope = reviewer_current.scope
  let body_failure : Ref[@checkpoint.ResolutionIssue?] = Ref(None)
  let prepared = host.journal.transaction_with_reads(
    () => {
      match
        local_initial_host_attestation_current_locked(
          reviewer_current,
          account,
          reads~,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let custody = match
        host.local_grant_custody(
          host.epoch.crypto,
          capture=account.original.reviewer.original_read.map(value => value.0),
          operations~,
        ) {
        Err(issue) => return Err(issue)
        Ok(value) => value
      }
      let row_key = match
        local_grant_original_key(
          host.epoch.crypto,
          binding.request,
          operation_id,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let retained = match
        read_client_journal_value(
          host.database,
          "client_local_grant_originals",
          row_key,
          reads,
        ) {
        Err(@sqlite.NotFound) => None
        Err(issue) => return Err(Physical(issue))
        Ok(row) =>
          match
            read_local_grant_original(host.epoch.crypto, {
              key: row_key,
              body: row.body,
              revision: row.revision,
            }) {
            Ok(value) => Some(value)
            Err(issue) => return Err(issue)
          }
      }
      // The retained original is selected before the only clock sample. A
      // claimed/Unknown/failed operation cannot refresh its preparation/expiry.
      let sampled_at = match retained {
        None => @env.now().reinterpret_as_int64()
        Some(original) => {
          guard original.grant is SigningGrant(grant) &&
            original.initial_issue is Some(_) &&
            @credential.local_signing_credential_grant_scope(grant).purpose ==
            @credential.HostAttestation &&
            original.operation_id == operation_id &&
            @host.client_request_identity_relation(
              original.request,
              binding.request,
            )
            is @host.SameRequest else {
            return Err(ChangedIntent)
          }
          let fields = match
            read_local_initial_host_signing_control(
              host,
              account.original.reviewer.control_body,
            ) {
            Ok(value) => value
            Err(_) => return Err(CustodyLost)
          }
          let metadata = match
            read_local_initial_signing_issue_record(host, original, fields) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if metadata.connection != account.connection ||
            metadata.signing_resource != Some(account.resource) ||
            metadata.host_configuration_file != account.configuration.0 ||
            metadata.earlier_valid_until != earlier_valid_until {
            return Err(ChangedIntent)
          }
          metadata.sampled_at
        }
      }
      guard @values.epoch_milliseconds_timestamp(sampled_at)
        is Some(verified_at) else {
        return Err(Encoding)
      }
      let admitted = match
        @checkpoint.admit_checkpoint_resolution(
          materials.original.artifact,
          self.resolution_wire,
          approval_evidence_wire,
          self.authentication,
          [
            {
              key_id: self.registration.key_id,
              reviewer_id: self.registration.reviewer_id,
            },
          ],
          verified_at,
          self.limits,
        ) {
        Ok(value) => value
        Err(issue) => {
          body_failure.val = Some(issue)
          return Err(Encoding)
        }
      }
      if preflight_approval_scope(reviewer_scope.subject) is Some(scope) &&
        !admitted.matches_preflight_scope(materials.original.artifact, scope) {
        return Err(ChangedIntent)
      }
      match self.require_approval_signature_locked(admitted) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      match
        local_initial_host_attestation_current_locked(
          reviewer_current,
          account,
          reads~,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      if materials.original.cancellation_requested &&
        admitted.decision == @checkpoint.Approved {
        return Err(Checkpoint(NeedsOriginalContinuation))
      }
      let wire = match admitted.prepared_wire(self.limits) {
        Ok(value) => value
        Err(issue) => {
          body_failure.val = Some(issue)
          return Err(Encoding)
        }
      }
      let scope = {
        ..reviewer_scope,
        authority_scope_cid: account.authority_scope_cid,
        principal: account.principal,
        key_configuration_cid,
        key_generation_cid,
        key_id: account.original.public_key.cid(),
        key_public_key_cid: account.original.public_key.cid(),
        preimage: admitted.attestation_preimage,
        purpose: @credential.HostAttestation,
      }
      match account.require_signing_scope(scope) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let original = match retained {
        Some(value) => {
          guard value.grant is SigningGrant(grant) &&
            @credential.local_signing_credential_grant_scope(grant) == scope else {
            return Err(ChangedIntent)
          }
          match local_initial_host_prepared_locked(host, value, reads~) {
            Ok(saved) if saved == @utf8.encode(wire) => value
            Ok(_) => return Err(ChangedIntent)
            Err(issue) => return Err(issue)
          }
        }
        None => {
          let value = match
            local_initial_host_signing_grant_original_locked(
              account,
              binding.request,
              scope,
              operation_id,
              sampled_at,
              earlier_valid_until,
              reads~,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          match
            append_local_owned_grant_original_locked(
              host,
              host.epoch.crypto,
              value,
              () => {
                local_initial_host_attestation_current_locked(
                  reviewer_current,
                  account,
                  reads~,
                )
              },
              host_prepared=Some(InitializedHostAnswer(wire)),
              capture=account.original.reviewer.original_read.map(value => {
                value.0
              }),
              audited_initial_signing=Some(custody),
              operations~,
            ) {
            Err(issue) => return Err(issue)
            Ok(_) => value
          }
        }
      }
      match
        local_initial_host_attestation_current_locked(
          reviewer_current,
          account,
          reads~,
        ) {
        Err(issue) => Err(issue)
        Ok(_) => Ok((original, admitted, wire, scope))
      }
    },
    reads~,
  )
  let (original, admitted, wire, scope) = match prepared {
    Ok(value) => value
    Err(Encoding) if body_failure.val is Some(issue) =>
      return Err(HostAttestationBody(issue))
    Err(issue) => return Err(HostAttestationJournal(issue))
  }
  Ok({
    authenticated: self,
    account,
    reviewer_current,
    original,
    admitted,
    wire,
    scope,
  })
}
