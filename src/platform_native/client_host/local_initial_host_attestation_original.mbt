///|
// Historical issuer/key correspondence in the same Journal TX, not Account
// authority or a signing permit. ReviewerProof retains its separate validator.
fn NativeLocalHostConnection::check_initial_host_attestation_grant_original_locked(
  self : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  expected_run : String?,
  capture~ : NativeLocalJournalCapture? = None,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard original.grant is SigningGrant(grant) &&
    original.initial_issue is Some(_) else {
    return Err(CustodyLost)
  }
  match
    self.check_signing_grant_submission_locked(
      grant,
      original.request,
      expected_run,
      reads~,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  self.check_initial_host_attestation_grant_after_submission_locked(
    original,
    capture~,
    reads~,
  )
}

///|
// Private continuation of the SAME grant/Request's just-checked Submission.
// Only pure purpose selection may separate that check from this historical
// control read. Independent callers keep the complete entry above.
fn NativeLocalHostConnection::check_initial_host_attestation_grant_after_submission_locked(
  self : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  capture~ : NativeLocalJournalCapture? = None,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard original.grant is SigningGrant(grant) &&
    original.initial_issue is Some(_) else {
    return Err(CustodyLost)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  let control = match
    read_client_journal_value(
      self.database,
      "client_local_installation_custody",
      "host",
      reads,
    ) {
    Ok(value) if value.revision == 0L => value
    _ => return Err(CustodyLost)
  }
  // One authenticated control admission already contains both original roles
  // and the optional Host subject. Do not discard and admit the Reviewer again.
  guard read_local_initial_signing_control_with_host_key(self, control.body)
    is Ok(Some((reviewer, Some((fields, _))))) &&
    fields.policy.cid() == reviewer.policy.cid() &&
    fields.issuer == reviewer.issuer else {
    return Err(CustodyLost)
  }
  let metadata = match
    read_local_initial_signing_issue_record(self, original, fields) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard scope.purpose == @credential.HostAttestation &&
    initial_checkpoint_subject(scope) &&
    local_adoption_digest(self.epoch.crypto, control.body) is Ok(configuration) &&
    configuration == scope.key_configuration_cid &&
    original.issuer_selection_cid == configuration &&
    local_adoption_digest(self.epoch.crypto, fields.exported) is Ok(generation) &&
    generation == scope.key_generation_cid &&
    scope.key_public_key_cid == fields.public_key.cid() &&
    scope.key_id == fields.public_key.cid() &&
    self.session.configuration.configuration_cid() ==
    scope.account_configuration_cid &&
    self.session.configuration.account_id() == scope.account_id &&
    self.adoption_cid == scope.host_adoption_cid &&
    self.authority_scope_cid(
      scope.principal,
      metadata.connection,
      self.epoch.crypto,
      capture~,
    )
    is Ok(authority) &&
    authority == scope.authority_scope_cid else {
    return Err(CustodyLost)
  }
  guard self.session.settings.files
    .iter()
    .find_first(file => file.name == metadata.host_configuration_file)
    is Some(file) &&
    file.content_cid == metadata.host_configuration_cid else {
    return Err(CustodyLost)
  }
  // The scope check above already joined this SAME Host/Library/Read. Select
  // its admitted bytes without another full Source/package walk; the final
  // physical/current fence after key-generation checks remains below.
  let body = match capture {
    Some(owner) => owner.selected_configuration_in_original_read(file.name)
    None => self.selected_configuration(file.name)
  }
  guard body is Ok(body) &&
    body == file.body &&
    self.attestation_configuration_matches(file, scope.checkpoint_kind) else {
    return Err(CustodyLost)
  }
  // Compare actual raw keys and file identities. The Reviewer separation
  // reader already checks its paired Host and configured generations; passing
  // Host fields to that Reviewer-only check would compare the Host to itself.
  guard fields.public_key.raw32() is Ok(host_key) &&
    reviewer.public_key.raw32() is Ok(reviewer_key) &&
    host_key != reviewer_key &&
    @filesystem.private_file_projection_same_file(
      fields.exported,
      reviewer.exported,
    ) ==
    Some(false) else {
    return Err(CustodyLost)
  }
  if self.require_initial_signing_separation(reviewer) is Err(_) ||
    self.session.root.restore_private_file_projection(fields.exported) is Err(_) {
    return Err(CustodyLost)
  }
  self.check_binding().map_err(_ => CustodyLost)
}

///|
// The initialized Host also attests answers signed by an adopted operator.
// Historical custody checks the registered key and kind without granting
// Resolve. The live answer still verifies the proof and both current Accounts.
fn NativeLocalHostConnection::attestation_configuration_matches(
  self : Self,
  file : NativeLocalSelectedFile,
  kind : @checkpoint.CheckpointKind,
) -> Bool {
  if file.name != "host.json" || !self.uses_operator_signers() {
    return initial_reviewer_host_configuration(file.body)
  }
  guard self.session.operator_settings is Some((settings, _, _)) &&
    settings.reviewer_file is Some(name) &&
    self.session.selected_configuration(name) is Ok(bytes) &&
    self.selected_checkpoint_reviewer(kind, name, bytes) is Ok(registered) else {
    return false
  }
  registered.operator_effect_selection(kind, None) is Some(_)
}

///|
fn local_initial_host_prepared_key(
  original : NativeLocalGrantOriginal,
) -> String {
  // A private storage discriminator, not a new identity domain or grant key.
  original.operation_cid + "/host-prepared"
}

///|
priv enum NativeLocalHostPreparationKind {
  InitializedHostPreparation
  RegisteredModelHostPreparation
}

///|
fn local_host_preparation_kind(
  original : NativeLocalGrantOriginal,
) -> NativeLocalHostPreparationKind? {
  guard original.grant is SigningGrant(grant) else { return None }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  if scope.purpose != @credential.HostAttestation {
    return None
  }
  if original.initial_issue is Some(_) {
    return Some(InitializedHostPreparation)
  }
  if scope.checkpoint_kind == @checkpoint.ModelInvocation &&
    scope.subject is @credential.ModelApprovalSigningSubject(..) {
    return Some(RegisteredModelHostPreparation)
  }
  None
}

///|
priv enum NativeLocalPreparedHostAnswer {
  InitializedHostAnswer(String)
  RegisteredModelHostAnswer(@host.ClientConfiguredModelHostAnswerOriginal)
}

///|
fn local_host_prepared_packet(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  prepared : NativeLocalPreparedHostAnswer,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  match (local_host_preparation_kind(original), prepared) {
    (Some(InitializedHostPreparation), InitializedHostAnswer(wire)) =>
      local_initial_host_prepared_body(host, original, wire)
    (Some(RegisteredModelHostPreparation), RegisteredModelHostAnswer(prepared)) => {
      let admitted = prepared.admitted
      let (prepared_invocation_cid, model_invocation_scope_cid) = prepared.signing_target()
      guard original.grant is SigningGrant(grant) else {
        return Err(ChangedIntent)
      }
      let scope = @credential.local_signing_credential_grant_scope(grant)
      guard scope.subject ==
        @credential.ModelApprovalSigningSubject(
          prepared_invocation_cid~,
          model_invocation_scope_cid~,
        ) &&
        admitted.checkpoint_cid == scope.checkpoint_cid &&
        admitted.attestation_preimage == scope.preimage &&
        admitted.prepared_wire(native_checkpoint_limits()) is Ok(wire) else {
        return Err(ChangedIntent)
      }
      local_initial_host_prepared_body(
        host,
        original,
        wire,
        registered_verified_at=Some(admitted.prepared_verified_at()),
      )
    }
    _ => Err(ChangedIntent)
  }
}

///|
// Validate exact canonical body/time correspondence only. The original Core
// admission and actual current role gate remain the enclosing caller's duty.
fn local_initial_host_prepared_body(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  wire : String,
  registered_verified_at~ : String? = None,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  guard original.grant is SigningGrant(grant) &&
    local_host_preparation_kind(original) is Some(kind) else {
    return Err(CustodyLost)
  }
  let scope = @credential.local_signing_credential_grant_scope(grant)
  if scope.purpose != @credential.HostAttestation {
    return Err(ChangedIntent)
  }
  let body = @utf8.encode(wire)
  if body.length() > 65536 {
    return Err(CapacityExceeded)
  }
  let expected_at = match kind {
    RegisteredModelHostPreparation => registered_verified_at
    InitializedHostPreparation => {
      let control = match
        host.database.read("client_local_installation_custody", "host") {
        Ok(value) if value.revision == 0L => value
        _ => return Err(CustodyLost)
      }
      let fields = match
        read_local_initial_host_signing_control(host, control.body) {
        Ok(value) => value
        _ => return Err(CustodyLost)
      }
      let metadata = match
        read_local_initial_signing_issue_record(host, original, fields) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @values.epoch_milliseconds_timestamp(metadata.sampled_at)
        is Some(at) else {
        return Err(CustodyLost)
      }
      Some(at)
    }
  }
  let limits = native_checkpoint_limits()
  let node = match
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  try {
    let value = @canonical.from_source(
      node,
      limits.max_nodes,
      limits.max_depth,
      limits.max_wire_bytes,
      data_keys=true,
    )
    guard @canonical.object_field(value, "verified_at")
      is Some(String(verified_at)) &&
      @values.timestamp_epoch_milliseconds(verified_at) is Some(_) &&
      (expected_at is None || expected_at == Some(verified_at)) &&
      @canonical.stringify_value(
        value,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) ==
      wire &&
      local_adoption_digest(host.epoch.crypto, body) is Ok(digest) &&
      digest == scope.preimage else {
      return Err(CustodyLost)
    }
    Ok(body)
  } catch {
    _ => Err(CustodyLost)
  }
}

///|
fn local_initial_host_prepared_locked(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  if !host.journal.transaction_active || host.journal.fenced {
    return Err(Fenced)
  }
  read_local_host_prepared_in_original_snapshot(host, original, reads)
}

///|
// The caller already owns the same physical Journal snapshot.
fn read_local_host_prepared_in_original_snapshot(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  reads : NativeClientJournalReadAccess?,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  let row = match
    read_client_journal_value(
      host.database,
      "client_local_host_attestation_prepared_originals",
      local_initial_host_prepared_key(original),
      reads,
    ) {
    Ok(value) if value.revision == 0L && value.body.length() <= 65536 => value
    _ => return Err(CustodyLost)
  }
  let wire = @utf8.decode(row.body) catch { _ => return Err(CustodyLost) }
  local_initial_host_prepared_body(host, original, wire)
}
