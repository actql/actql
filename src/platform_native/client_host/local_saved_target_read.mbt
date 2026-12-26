///|
/// The same SavedEffectReview owns this alias and the restored compilation.
/// This preflight has no execution receipt, RunInvocation or Effect Preview.
priv struct NativeLocalSavedTargetRead {
  materials : @host.ClientEffectRunMaterials
  run : NativeClientRunRecord
  record : @host.ClientCheckpointJournalRecord
  review : @host.ClientEffectReadReview
  reviewer : @checkpoint.ReviewerAuthority
  subject : @credential.LocalSigningCredentialSubject
}

///|
fn NativeLocalSavedEffectReview::read_preflight_review_original(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
  entry : @publication_store.NativePublicationReadEntry,
) -> Result[String, NativeLocalAdoptionIssue] {
  let key = match native_content_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let result = entry.with_read(self.store, read => {
    read.read_checkpoint_review_holding(
      artifact.checkpoint_cid,
      self.capture.crypto,
      key,
      bytes => self.capture.fund_saved_result_read_metadata(bytes, bytes),
    )
  })
  let body = match result {
    Ok(Some(value)) => value
    Ok(None) => return Err(Journal(CustodyLost))
    Err(issue) => return Err(Journal(PublicationObservation(issue)))
  }
  guard @host.client_checkpoint_review_parts(body) is Some((id, wire)) &&
    id == artifact.checkpoint.checkpoint_id &&
    wire.length() <= native_checkpoint_limits().max_wire_bytes else {
    return Err(Journal(CustodyLost))
  }
  let text = @utf8.decode(wire) catch { _ => return Err(Journal(CustodyLost)) }
  Ok(text)
}

///|
fn NativeLocalSavedEffectReview::read_target_account(
  self : Self,
) -> @authorization.AdmittedAccountConfiguration? {
  guard self.target_inputs is Some((original, _)) &&
    original.subjects == (self.principal, self.connection) else {
    return None
  }
  match original.policy {
    Some(policy) =>
      policy.effect_commit_account_in_original_read(
        self.capture,
        self.selected.request,
      )
    None => self.capture.configuration_in_original_read().to_option()
  }
}

///|
fn NativeLocalSavedEffectReview::complete_target_read_original(
  self : Self,
  restoration : NativeLocalSavedEffectRestoration,
  materials : @host.ClientEffectRunMaterials,
  metadata : NativeClientOriginalCheckpointMetadata,
  now : Double,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self._retained_continuation is Some(continuation) &&
    self.retained_persisted is Some(persisted) &&
    self.selected.kind == @checkpoint.ReadAccess &&
    self.approval_original is None &&
    self.target_original is None &&
    materials.request == Some(self.selected.request) &&
    self.read_target_account() is Some(account) else {
    return Err(Journal(CustodyLost))
  }
  let inventory = match self.restore_target_inventory(materials, restoration) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard inventory.select(self.selected.checkpoint_id, account) is Ok(review) &&
    review.continuation() == continuation &&
    review.wire == restoration.original_review_wire else {
    return Err(Journal(CustodyLost))
  }
  let selected = self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    self
    .require_saved_capture_current(host, material, operations, now)
    .bind(_ => {
      guard host.journal.retained(
          self.selected.request,
          reads=Some(operations.reads),
        )
        is Ok(Some(run)) &&
        run.revision == metadata.revision &&
        !run.cancellation_requested() &&
        run.checkpoint is Some(record) &&
        record.artifact == persisted.artifact &&
        record.effect_authorization is Some({ authorities: [reviewer], .. }) &&
        review.decision(account, reviewer.reviewer_id) is Ok(_) &&
        review.signing_subject(
          record,
          reviewer,
          continuation,
          restoration.original_review_wire,
        )
        is Ok(subject) else {
        return Err(Journal(CustodyLost))
      }
      Ok(NativeLocalSavedTargetRead::{
        materials,
        run,
        record,
        review,
        reviewer,
        subject,
      })
    })
  })
  let target = match selected {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.target_original = Some(target)
  if self.saved_approval_current_for(
      self.selected.request,
      metadata.run_definition_cid,
      metadata.checkpoint_cid,
      now,
    )
    is None {
    self.target_original = None
    return Err(Journal(AuthorizationDenied))
  }
  Ok(())
}

///|
fn NativeLocalSavedEffectReview::target_original_live(
  self : Self,
  target : NativeLocalSavedTargetRead,
) -> Bool {
  self.approval_alias_live() &&
  self.approval_original is None &&
  self.target_original is Some(actual) &&
  physical_equal(target, actual) &&
  self.retained_persisted is Some(persisted) &&
  persisted.artifact == target.record.artifact &&
  self._retained_restoration is Some({ materials: Some(materials), .. }) &&
  physical_equal(materials, target.materials)
}

///|
fn NativeLocalSavedEffectReview::target_original_current(
  self : Self,
  target : NativeLocalSavedTargetRead,
) -> Bool {
  self.target_original_live(target) &&
  self.read_target_account() is Some(account) &&
  account.configuration_cid() == target.review.configuration_cid &&
  target.review.decision(account, target.reviewer.reviewer_id) is Ok(_) &&
  self.capture.effect_decision_answerer(self.principal) ==
  Some(target.reviewer.reviewer_id)
}

///|
fn NativeLocalSavedEffectReview::live_signing_artifact(
  self : Self,
) -> (@checkpoint.SealedCheckpoint, String)? {
  match (self.approval_original, self.target_original) {
    (Some(original), None) if self.saved_approval_original_live(original) =>
      Some((original.checkpoint.artifact, original.authority))
    (None, Some(target)) if self.target_original_current(target) =>
      Some((target.record.artifact, target.review.context_cid))
    _ => None
  }
}

///|
/// Reconciliation may only discover the original acknowledged read. The
/// later execution must independently reopen and claim that same intent.
fn NativeLocalSavedEffectReview::reopen_target_answer(
  self : Self,
  target : NativeLocalSavedTargetRead,
  now : Double,
  effect_current_account : ((String) -> Bytes?)?,
) -> Result[NativeClientRunRecord, NativeLocalSavedEffectResolutionIssue] {
  let record = target.record
  guard record.state.status == @publication.Resuming &&
    !record.settlement_only &&
    record.resume_intent_id is Some(intent) &&
    record.resume_intent is Some(stored) &&
    stored.state != @checkpoint.ResumeCompleted &&
    record.resolution_cid is Some(resolution) &&
    record.verified_wire is Some(wire) &&
    target.subject is @credential.ReadAccessSigningSubject(read_scope_cid~, ..) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(at) &&
    self.read_target_account() is Some(account) &&
    target.review.restore_permit(account, target.reviewer, record, at) is Ok(_) else {
    return Err(SavedResolutionUnavailable)
  }
  let current = () => {
    self.target_original_current(target) &&
    self.capture.lookup_submitted_checkpoint_metadata_in_original_read(
      self.principal,
      self.connection,
      self.selected.reference,
      self.selected.request,
      now,
    )
    is Ok(Some(metadata)) &&
    metadata.revision == target.run.revision &&
    metadata.checkpoint_cid == record.artifact.checkpoint_cid &&
    !metadata.cancellation_requested
  }
  let verified = self.capture
    .preflight_verification(
      self.principal,
      self.connection,
      self.selected.request,
      record.artifact,
      read_scope_cid,
      resolution,
      wire,
      target.reviewer,
      current,
      effect_current_account~,
    )
    .bind(value => value.verified())
  match verified {
    Ok(value) if value.resume_intent_id == Some(intent) &&
      value.decision == @checkpoint.Approved &&
      current() => Ok(target.run)
    Ok(_) => Err(SavedResolutionUnavailable)
    Err(issue) => Err(SavedResolutionOriginal(issue))
  }
}

///|
fn NativeLocalSavedEffectReview::restore_target_inventory(
  self : Self,
  materials : @host.ClientEffectRunMaterials,
  restoration : NativeLocalSavedEffectRestoration,
) -> Result[@host.ClientEffectReadInventory, NativeLocalAdoptionIssue] {
  guard self.target_inputs is Some((original, file)) &&
    materials.request == Some(self.selected.request) else {
    return Err(Journal(CustodyLost))
  }
  let installations = match original.file_writes {
    Some((values, _)) => values
    None =>
      file.declared_sources().map(source => source.effect_writes).unwrap_or([])
  }
  let members = match
    self.capture.restore_effect_read_members(materials.prepared, installations) {
    Ok(items) => items
    Err(issue) => return Err(issue)
  }
  self.capture.effect_target_inventory(
    self.principal,
    self.selected.request,
    restoration.submission_cid,
    materials,
    members,
  )
}

///|
/// An Effect approval can authorize a write but never the target reads used
/// for revalidation or confirmation. Reopen signed read gates from their own
/// locators on the original store, checking every delegated tuple separately.
fn NativeLocalSavedEffectReview::restore_target_read_permits(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[
  (NativeLocalEffectReadPermits, Array[@host.ClientEffectReadReview]),
  NativeLocalAdoptionIssue,
] {
  guard self.approval_original is Some(original) &&
    self.saved_approval_original_live(original) &&
    self._retained_restoration is Some(restoration) &&
    self.capture.effect_decision_answerer(self.principal) is Some(authority) else {
    return Err(Journal(AuthorizationDenied))
  }
  let inventory = match
    self.restore_target_inventory(original.materials, restoration) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let request = self.selected.request
  let permits = []
  let missing = []
  let clock = () => {
    @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64()).unwrap_or(
      "",
    )
  }
  let current = () => {
    self.saved_approval_original_live(original) &&
    self.capture.effect_decision_answerer(self.principal) == Some(authority) &&
    self.capture.configuration_in_original_read() is Ok(actual) &&
    actual.configuration_cid() == account.configuration_cid()
  }
  for index in 0..<inventory.length() {
    guard inventory.review(index, account) is Ok(review) else {
      return Err(Journal(AuthorizationDenied))
    }
    match @authorization.evaluate_account(account, review.tuple) {
      Allow(_) => continue
      Deny(_) => return Err(Journal(AuthorizationDenied))
      Delegate(_) => ()
    }
    let (closed, verified, permit) = match
      self.capture.authenticate_target_answer(
        self.store,
        self.namespace_id,
        request,
        review,
        self.connection,
        account,
        clock(),
        current,
        effect_current_account=self.target_account,
      ) {
      Ok(Some(value)) => value
      Ok(None) => {
        // Immediate decisions have no checkpoint. A present but invalid
        // signed record is an error and can never enter this branch.
        missing.push(review)
        continue
      }
      Err(issue) => return Err(issue)
    }
    guard closed.current is None &&
      verified.verified() is Ok(answer) &&
      answer.decision == @checkpoint.Approved &&
      permit.current(inventory, account, review.tuple, clock()) else {
      return Err(Journal(AuthorizationDenied))
    }
    permits.push((permit, verified.current))
  }
  guard current() else { return Err(Journal(AuthorizationDenied)) }
  let reads : NativeLocalEffectReadPermits = {
    request,
    inventory,
    authority,
    permits,
    clock,
  }
  Ok((reads, missing))
}

///|
fn NativeLocalSavedEffectReview::target_read_authorizations(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[NativeLocalEffectReadPermits, NativeLocalAdoptionIssue] {
  if self.target_reads is Some(bound) {
    return Ok(bound)
  }
  self
  .restore_target_read_permits(account)
  .bind(pair => {
    guard pair.1.is_empty() else { return Err(Journal(AuthorizationDenied)) }
    self.target_reads = Some(pair.0)
    Ok(pair.0)
  })
}

///|
/// Only the current application can borrow an immediate decision. The
/// signing read has already returned and there is no callback in custody.
async fn NativeLocalEffectResumeOriginal::decide_saved_target_reads(
  self : Self,
  operation : NativeLocalStoreOperation,
  answer : NativeLocalSourceHostAnswer,
) -> Result[Unit, NativeLocalSavedEffectAnswerIssue] noraise {
  let denied = NativeLocalSavedEffectAnswerIssue::SavedEffectAnswerAdoption(
    Journal(AuthorizationDenied),
  )
  guard self.saved_effect_application_subject() is Some(read) &&
    self.same_saved_effect_application_record(read) &&
    read.owner.capture.configuration_in_original_read() is Ok(account) &&
    account.configuration_cid() == self.authentication.policy_cid else {
    return Err(denied)
  }
  let review = read.owner
  let (bound, missing) = match review.restore_target_read_permits(account) {
    Ok(value) => value
    Err(issue) => return Err(SavedEffectAnswerAdoption(issue))
  }
  let owner : NativeLocalSourceDecision = {
    principal: self.principal,
    connection: self.connection,
    scope: @host.client_request_authority_scope_cid(self.request),
    answer,
    current_account: () => {
      guard self.same_saved_effect_application_record(read) else { return None }
      match self.configured_effect_account {
        Some((actor, observe)) =>
          self.configured_effect_target_account(actor, observe).to_option()
        None => review.read_target_account()
      }
    },
  }
  let current = () => {
    self.same_saved_effect_application_record(read) &&
    review.capture.configuration_in_original_read() is Ok(live) &&
    live.configuration_cid() == self.authentication.policy_cid
  }
  for target in missing {
    let permit = operation.decide_target_read(
      owner,
      review.capture,
      self.request,
      target,
      account,
      bound.authority,
      review.namespace_id,
      review.selected.run_definition_cid,
      current,
    ) catch {
      Store(issue) => return Err(SavedEffectAnswerStoreOperation(issue))
      _ => return Err(denied)
    }
    guard permit is Some(permit) else { return Err(denied) }
    bound.permits.push(permit)
  }
  guard current() &&
    bound.permits.all(item => {
      item.0.current_for_original(bound.inventory, account, (bound.clock)()) &&
      (item.1)()
    }) else {
    return Err(denied)
  }
  review.target_reads = Some(bound)
  Ok(())
}

///|
fn NativeLocalEffectResumeOriginal::target_read_current(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> Bool {
  guard tuple.operation == "read" &&
    tuple.principal == self.principal &&
    self.saved_effect_application_subject() is Some(read) &&
    read.owner.saved_approval_original_live(read.original) else {
    return false
  }
  match @authorization.evaluate_account(account, tuple) {
    Allow(_) => true
    Deny(_) => false
    Delegate(entry) => {
      let capture = read.owner.capture
      guard capture.configuration_in_original_read() is Ok(adopted) &&
        adopted.configuration_cid() == self.authentication.policy_cid &&
        @authorization.evaluate_account(adopted, tuple) is Delegate(original) &&
        original == entry &&
        read.owner.target_read_authorizations(adopted) is Ok(permits) else {
        return false
      }
      target_read_authorized(
        capture,
        self.request,
        adopted,
        tuple,
        Some(permits),
      )
    }
  }
}
