///|
/// Re-evaluate the actual target's Effect tuple and bind only this claim's
/// original authenticated approval to its sealed Set/member. This is not a
/// Provider capability: the caller still checks the SAME live row/claim fence
/// immediately before IO. A claim or an unresolved Delegate alone cannot pass.
pub fn NativeLocalEffectResumeOriginal::authorize_saved_file_effect_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  member_index : Int32,
  declaration : @rows.RowDeclaration,
  mapping : @rows.RowMapping,
  installation_binding_cid : String,
  operation : String,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  guard self.prepared &&
    !self.retired &&
    !self.settlement_only() &&
    self.action is Some(Claimed(claim)) &&
    physical_equal(claim.journal, self.host.journal) &&
    claim.request == self.request &&
    self.subject is Some(SavedSigningSubject(read)) &&
    physical_equal(read.owner.capture, capture) &&
    read.owner.saved_approval_original_live(read.original) &&
    self.record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet &&
    claim.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
    checkpoint.resolution_cid == Some(claim.resolution_cid) &&
    claim.approval.checkpoint_cid == claim.checkpoint_cid &&
    claim.approval.resolution_cid == claim.resolution_cid &&
    claim.approval.reviewer_id == self.registration.reviewer_id else {
    return Err(HostAttestationUnavailable)
  }
  let original = read.original
  let preview = original.preview
  let members = @publication.effect_preview_member_count(preview)
  if member_index < 0 || member_index >= members {
    return Err(HostAttestationUnavailable)
  }
  // Decision subject/request/answer/binding and their Result/Option/closure
  // frames; one authority and at most the two sealed Effect claims. Bounded
  // descriptor walks keep their temporary wrappers until this call returns.
  // Account, original Strings, Mapping and Preview are borrowed, not reparsed.
  match
    capture.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        record_headers: 64L + 16L * members.to_int64(),
        reference_slots: 128L + 32L * members.to_int64(),
        scalar_words: 32L + 8L * members.to_int64(),
        // All intermediate canonical target concatenations overlap the final
        // comparison; neither borrowed identifier is encoded or reparsed.
        owned_utf16_units: 64L +
        6L * declaration.connector_id.length().to_int64() +
        2L * mapping.resource.length().to_int64(),
        owned_wire_bytes: 0L,
      }),
    ) {
    Err(issue) => return Err(HostAttestationOriginal(issue))
    Ok(_) => ()
  }
  guard !self.retired &&
    self.action is Some(Claimed(actual_claim)) &&
    physical_equal(actual_claim, claim) &&
    read.owner.saved_approval_original_live(original) &&
    @publication.effect_preview_semantic_identity(preview) ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    @publication.effect_preview_member_source_binding_cid(preview, member_index) ==
    Some(installation_binding_cid) &&
    @publication.effect_preview_member_resolved_contract(preview, member_index)
    is Some(@publication.Mapping(reference, mapping_cid)) &&
    reference == mapping.mapping_ref &&
    mapping_cid == mapping.mapping_cid else {
    return Err(HostAttestationUnavailable)
  }
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(
      original.materials.prepared,
    ),
  )
  guard @syntax.effect_header_at(headers, member_index) is Some(header) &&
    @host.client_effect_member_descriptor(
      original.materials.prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(descriptor) &&
    descriptor.0 == member_index &&
    descriptor.2 == operation &&
    (match operation {
      "delete" => mapping.write_fields.is_empty()
      "create" | "update" | "upsert" => !mapping.write_fields.is_empty()
      _ => false
    }) &&
    @publication.effect_preview_member_kind(preview, member_index) ==
    Some(descriptor.2) &&
    descriptor.3 ==
    "connector://" + declaration.connector_id + "/" + mapping.resource &&
    descriptor.4 == mapping.mapping_ref &&
    descriptor.5 == mapping.mapping_cid else {
    return Err(HostAttestationUnavailable)
  }
  let decision_issue : Ref[@authorization.DispatchBindingIssue?] = Ref(None)
  let result = capture.with_current_adoption_material_in_original_read((
    host,
    material,
    _operations,
  ) => {
    guard !self.retired &&
      self.action is Some(Claimed(current_claim)) &&
      physical_equal(current_claim, claim) &&
      read.owner.saved_approval_original_live(original) &&
      physical_equal(host, self.host) &&
      @host.client_local_adopted_current_account(material, host.database)
      is Ok(configuration) &&
      configuration.configuration_cid() == self.authentication.policy_cid else {
      return Err(CustodyLost)
    }
    let tuple : @authorization.AccessTuple = {
      principal: self.principal,
      connection: declaration.connector_id,
      resource: mapping.resource,
      operation: "effect",
    }
    let bound = @host.bind_client_saved_effect_target_authorization(
      configuration,
      tuple,
      checkpoint.artifact.checkpoint.required_artifact_cid,
      self.authentication.authority_context_cid,
      claim.approval,
      self.registration.reviewer_id,
      checkpoint.artifact.checkpoint.requirements,
    )
    if bound is Err(issue) {
      // Keep the first decision refusal before returning the SAME original
      // Read. Its separate return/cleanup issue remains on that owner.
      decision_issue.val = Some(issue)
    }
    Ok(bound.map(_ => ()))
  })
  if decision_issue.val is Some(issue) {
    return Err(HostAttestationAuthorization(issue))
  }
  match result {
    Ok(Ok(_)) =>
      if !self.retired &&
        self.action is Some(Claimed(current_claim)) &&
        physical_equal(current_claim, claim) &&
        read.owner.saved_approval_original_live(original) {
        Ok(())
      } else {
        Err(HostAttestationUnavailable)
      }
    Ok(Err(issue)) => Err(HostAttestationAuthorization(issue))
    Err(issue) => Err(HostAttestationOriginal(issue))
  }
}

///|
/// The configured transport's already supplied Account can narrow the adopted
/// approval. A current Delegate must still match the original delegated tuple.
fn NativeLocalEffectResumeOriginal::configured_effect_target_account(
  self : Self,
  principal : String,
  observe : (String) -> Bytes?,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalInitialHostAttestationIssue,
] {
  guard principal == self.principal &&
    self.saved_effect_application_subject() is Some(read) &&
    observe(principal) is Some(wire) else {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  read.owner.capture.configured_effect_original_account(
    self.host,
    principal,
    @host.client_request_authority_scope_cid(self.request),
    wire,
  )
}

///|
fn NativeLocalJournalCapture::configured_effect_original_account(
  self : Self,
  original : NativeLocalHostConnection,
  principal : String,
  scope : String,
  wire : Bytes,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  NativeLocalInitialHostAttestationIssue,
] {
  let (host, (_, _, actual_scope), account) = match
    self.observe_configured_https_subject(principal, wire) {
    Ok(value) => value
    Err(RunReadScope(issue)) => return Err(HostAttestationOriginal(issue))
    Err(_) => return Err(HostAttestationJournal(AuthorizationDenied))
  }
  guard physical_equal(host, original) && actual_scope == scope else {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  Ok(account)
}

///|
fn NativeLocalEffectResumeOriginal::configured_effect_target_current(
  self : Self,
  tuple : @authorization.AccessTuple,
  read_resource~ : String? = None,
) -> Result[Bool, NativeLocalInitialHostAttestationIssue] {
  guard self.answer_origin is ConfiguredHttpsCheckpointAnswer(_, observe, _) else {
    return Ok(true)
  }
  let principal = self.principal
  guard tuple.principal == principal &&
    (tuple.operation == "effect" || tuple.operation == "read") &&
    self.saved_effect_application_subject() is Some(read) else {
    return Err(HostAttestationJournal(AuthorizationDenied))
  }
  let capture = read.owner.capture
  let account = match
    self.configured_effect_target_account(principal, observe) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if read_resource is Some(resource) &&
    !self.target_read_current(account, { ..tuple, resource, operation: "read", }) {
    return Ok(false)
  }
  match @authorization.evaluate_account(account, tuple) {
    @authorization.Allow(_) => Ok(true)
    @authorization.Deny(_) => Ok(false)
    @authorization.Delegate(_) if tuple.operation == "read" =>
      Ok(self.target_read_current(account, tuple))
    @authorization.Delegate(current) =>
      match capture.configuration_in_original_read() {
        Ok(adopted) =>
          Ok(
            @authorization.evaluate_account(adopted, tuple)
            is @authorization.Delegate(original) &&
            original == current,
          )
        Err(issue) => Err(HostAttestationOriginal(issue))
      }
  }
}
