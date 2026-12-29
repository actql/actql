///|
priv enum NativeLocalCheckpointSigningStep {
  ApprovalStep
  ReviewerStep
  AttestationStep
}

///|
priv enum NativeLocalCheckpointSignedResult {
  IssuedApproval(String)
  IssuedResolution(String, String)
  IssuedAttestation
}

///|
// Borrow only the clock value from the exact signed operation. The existing
// emitters and signing admission still own the decision, paired evidence,
// current Account and use, and the preimage comparison.
fn NativeLocalJournalCapture::initial_checkpoint_signing_time(
  self : Self,
  request : @host.ClientRequestIdentity,
  artifact : @checkpoint.SealedCheckpoint,
  subject : @credential.LocalSigningCredentialSubject,
  approved : Bool,
) -> Result[String?, NativeLocalSavedEffectResolutionIssue] {
  self
  .with_original_journal_queries((host, queries) => {
    let operations = queries.operation_access()
    queries.with_original_journal_snapshot(operations.reads, () => {
      let original = operations.reads
      let scope = @host.client_request_scope_cid(request)
      let balance = match
        host.read_scoped_local_grant_reservation(scope, operations) {
        Ok(value) => value
        Err(issue) => return Err(Journal(issue))
      }
      let wire_max = native_checkpoint_limits().max_wire_bytes.to_int64()
      let maximum = match balance {
        Some((_, saved)) => Int64::min(saved.charged_bytes, wire_max)
        None => wire_max
      }
      let reads : NativeClientJournalReadAccess = {
        ..original,
        read: (table, key) => {
          match table {
            "client_local_grant_originals"
            | "client_local_signing_result_originals"
            | "client_local_signing_candidate_originals"
            | "client_local_host_attestation_prepared_originals" => {
              let row = (original.read_bounded)(table, key, maximum)
              if balance is None && row is Ok(_) {
                Err(@sqlite.Collision)
              } else {
                row
              }
            }
            _ => (original.read)(table, key)
          }
        },
      }
      let operations = { ..operations, reads, }
      let read = fn(step) {
        host.read_initial_checkpoint_signing_step_locked(
          request, artifact, subject, step, operations,
        )
      }
      read(ReviewerStep)
      .bind(reviewer => {
        read(ApprovalStep).bind(approval => {
          read(AttestationStep).bind(attested => {
            initial_checkpoint_replay_time(
              approved, approval, reviewer, attested,
            )
          })
        })
      })
      .map_err(issue => Journal(issue))
    })
  })
  .map_err(issue => SavedResolutionOriginal(issue))
}

///|
// Do not issue an earlier step from an inconsistent or orphaned later
// success. Only the original approval may precede a missing reviewer proof.
fn initial_checkpoint_replay_time(
  approved : Bool,
  approval : NativeLocalCheckpointSignedResult?,
  reviewer : NativeLocalCheckpointSignedResult?,
  attested : NativeLocalCheckpointSignedResult?,
) -> Result[String?, NativeClientRunJournalIssue] {
  match (approved, approval, reviewer, attested) {
    (_, None, None, None) => Ok(None)
    (true, Some(IssuedApproval(at)), None, None) => Ok(Some(at))
    (
      true,
      Some(IssuedApproval(at)),
      Some(IssuedResolution("approved", decided)),
      None
      | Some(IssuedAttestation),
    ) if at == decided => Ok(Some(at))
    (
      false,
      None,
      Some(IssuedResolution("rejected", at)),
      None
      | Some(IssuedAttestation),
    ) => Ok(Some(at))
    _ => Err(ChangedIntent)
  }
}

///|
fn NativeLocalHostConnection::read_initial_checkpoint_signing_step_locked(
  self : NativeLocalHostConnection,
  request : @host.ClientRequestIdentity,
  artifact : @checkpoint.SealedCheckpoint,
  subject : @credential.LocalSigningCredentialSubject,
  step : NativeLocalCheckpointSigningStep,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeLocalCheckpointSignedResult?, NativeClientRunJournalIssue] {
  let (prefix, purpose) = match step {
    ApprovalStep => ("approval/", @credential.ReviewerProof)
    ReviewerStep => ("reviewer/", @credential.ReviewerProof)
    AttestationStep => ("host/", @credential.HostAttestation)
  }
  let operation_id = prefix + artifact.checkpoint_cid
  let key = match
    local_grant_original_key(self.epoch.crypto, request, operation_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let reads = Some(operations.reads)
  let row = match
    read_client_journal_value(
      self.database,
      "client_local_grant_originals",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Physical(issue))
  }
  let original = match
    read_local_grant_original(self.epoch.crypto, {
      key,
      body: row.body,
      revision: row.revision,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard original.grant is SigningGrant(grant) &&
    original.operation_id == operation_id &&
    (
      original.initial_issue is Some(_) ||
      (
        purpose == @credential.ReviewerProof &&
        self.uses_operator_signers() &&
        registered_signing_scope_supported(
          @credential.local_signing_credential_grant_scope(grant),
        )
      )
    ) &&
    @host.client_request_identity_relation(original.request, request)
    is @host.SameRequest &&
    local_signing_grant_matches_request(grant, request) else {
    return Err(ChangedIntent)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  guard checkpoint_replay_scope_matches(scope, artifact, subject, purpose) else {
    return Err(ChangedIntent)
  }
  let history = match
    local_initial_signing_original_history_locked(self, original, operations~) {
    Ok(value) if value.observed_outcome() == @credential_resource.Succeeded =>
      value
    _ => return Err(CustodyLost)
  }
  let (_, candidate) = match
    read_local_signing_result_in_original_snapshot(
      self,
      original,
      history.original_use(),
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard candidate is Some(wire) else { return Err(CustodyLost) }
  if step is AttestationStep {
    return Ok(Some(IssuedAttestation))
  }
  let units = wire.length()
  let limits = native_checkpoint_limits()
  guard units > 0 &&
    units <= limits.max_wire_bytes &&
    native_effect_ledger_entry_admission_quote(
      Int32::min(limits.max_wire_bytes, units * 3),
      { ..limits, max_nodes: Int32::min(units, limits.max_nodes), },
    )
    is Some((retained, execution, raw)) &&
    operations.reads.before_metadata_construction is Some(fund) else {
    return Err(CapacityExceeded)
  }
  fund(retained, execution, raw).bind(_ => {
    match step {
      ApprovalStep =>
        read_saved_effect_signing_time(
          wire,
          Some("compatibility_approval"),
          "approved_at",
        ).map(at => Some(IssuedApproval(at)))
      ReviewerStep =>
        read_saved_effect_signing_time(wire, None, "decided_at").bind(at => {
          read_saved_effect_signing_time(wire, None, "decision").map(decision => {
            Some(IssuedResolution(decision, at))
          })
        })
      AttestationStep => Err(CustodyLost)
    }
  })
}

///|
fn checkpoint_replay_scope_matches(
  scope : @credential.LocalSigningCredentialScope,
  artifact : @checkpoint.SealedCheckpoint,
  subject : @credential.LocalSigningCredentialSubject,
  purpose : @credential.LocalSigningPurpose,
) -> Bool {
  initial_checkpoint_subject(scope) &&
  scope.checkpoint_cid == artifact.checkpoint_cid &&
  scope.checkpoint_id == artifact.checkpoint.checkpoint_id &&
  scope.checkpoint_kind == artifact.checkpoint.kind &&
  scope.run_definition_cid == artifact.checkpoint.run_definition_cid() &&
  subject == scope.subject &&
  scope.purpose == purpose
}

///|
fn read_saved_effect_signing_time(
  wire : String,
  parent : String?,
  field : String,
) -> Result[String, NativeClientRunJournalIssue] {
  guard checkpoint_cursor(wire) is Some(cursor) &&
    @decode.open_object(cursor) is Ok(object) else {
    return Err(CustodyLost)
  }
  let body = match parent {
    None => object
    Some(name) => {
      guard @decode.lookup(object, name) is Some(nested) &&
        @decode.open_object(nested) is Ok(nested) else {
        return Err(CustodyLost)
      }
      nested
    }
  }
  guard @decode.lookup(body, field) is Some(value) &&
    @decode.text(value) is Ok(value) else {
    return Err(CustodyLost)
  }
  Ok(value)
}
