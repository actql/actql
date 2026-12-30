///|
/// Resolve has its own registration. Preview reader membership never selects it.
fn NativeLocalHostConnection::configured_https_effect_reviewer(
  self : Self,
  principal : String,
) -> (NativeLocalInstalledEffectReviewer, String)? {
  guard self.session.retained_product is Some(opening) &&
    opening.configured_https_operator is Some((owner, connection, scope)) &&
    opening.operator_settings is Some((settings, _, _)) &&
    principal != owner &&
    settings.reviewer_file is Some(file) &&
    self.session.selected_configuration(file) is Ok(bytes) &&
    bytes.length() <= 8192 &&
    self.selected_checkpoint_reviewer(@checkpoint.EffectSet, file, bytes)
    is Ok(reviewer) &&
    reviewer.reviewer.principal == principal &&
    reviewer.reviewer.connection == connection else {
    return None
  }
  Some((reviewer, scope))
}

///|
pub fn NativeLocalJournalCapture::accepts_configured_https_effect_resolver(
  self : Self,
  mode : String,
  principal : String,
) -> Bool {
  mode == "remote" &&
  self.opening is JournalAcquired(host) &&
  host.configured_https_effect_reviewer(principal) is Some(_)
}

///|
// Only the mounted adoption chooses a checkpoint audience. The configured
// Reviewer and the Preview reader list are independent selections.
fn NativeLocalHostConnection::configured_effect_checkpoint_audience(
  self : Self,
  principal : String,
  preview : Bool,
) -> (String, String)? {
  guard self.session.retained_product is Some(opening) &&
    opening.configured_https_operator is Some((owner, connection, scope)) &&
    opening.operator_settings is Some((settings, _, _)) &&
    principal != owner else {
    return None
  }
  if opening.effect_review_readers.contains(principal) {
    return Some((connection, scope))
  }
  guard !preview &&
    settings.reviewer_file is Some(file) &&
    self.session.selected_configuration(file) is Ok(bytes) &&
    bytes.length() <= 8192 else {
    return None
  }
  let wire = @utf8.decode(bytes) catch { _ => return None }
  guard admit_native_local_effect_reviewer_selection(wire) is Ok(reviewer) &&
    reviewer.enabled &&
    reviewer.principal == principal &&
    reviewer.connection == connection else {
    return None
  }
  Some((connection, scope))
}

///|
pub fn NativeLocalJournalCapture::accepts_configured_https_checkpoint_peer(
  self : Self,
  mode : String,
  principal : String,
  operation : String,
) -> Bool {
  mode == "remote" &&
  (
    operation == "connect" ||
    operation == "checkpoints" ||
    operation == "checkpoint-review"
  ) &&
  self.opening is JournalAcquired(host) &&
  host.configured_effect_checkpoint_audience(
    principal,
    operation == "checkpoint-review",
  )
  is Some(_)
}

///|
fn NativeLocalJournalCapture::admit_configured_effect_checkpoint_read(
  self : Self,
  principal : String,
  wire : Bytes,
) -> Result[NativeLocalPolicyAuthority, NativeLocalAdoptionIssue] {
  guard self.read_operation.may_reuse() &&
    self.opening is JournalAcquired(host) &&
    host.configured_effect_checkpoint_audience(principal, false)
    is Some((connection, scope)) else {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .check_current_in_original_read()
  .bind(_ => {
    self
    .configured_https_account_in_original_read(host, wire)
    .map_err(installed_run_read_admission_issue)
    .bind(account => {
      let memo = self.read_account_memo(account)
      guard observe_read_account_evaluations(memo, () => {
          memo.evaluate({
            principal,
            connection,
            resource: "run",
            operation: "read",
          })
        })
        is @authorization.Allow(_) else {
        return Err(Journal(AuthorizationDenied))
      }
      Ok({
        host,
        crypto: self.crypto,
        principal,
        connection,
        scope,
        purpose: ReadEffectCheckpointMetadata,
        capture: Some(self),
        material: None,
        transfer: None,
        configured_read_account: Some(memo),
      })
    })
  })
}

///|
/// A metadata connection uses the retained scope without issuing an epoch.
pub fn NativeLocalJournalCapture::configured_https_checkpoint_scope_in_original_read(
  self : Self,
  principal : String,
  wire : Bytes,
) -> Result[String, NativeLocalAdoptionIssue] {
  self
  .admit_configured_effect_checkpoint_read(principal, wire)
  .map(authority => authority.scope)
}

///|
fn NativeLocalPolicyAuthority::belongs_to_original_checkpoint_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  self.purpose is (ReadRunMaterials | ReadEffectCheckpointMetadata) &&
  self.belongs_to_original_read(capture)
}

///|
fn NativeLocalPolicyAuthority::current_for_checkpoint_review(
  self : Self,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  kind : @checkpoint.CheckpointKind,
) -> Bool {
  guard self.purpose is ReadEffectCheckpointMetadata else {
    return self.current_for(journal, request)
  }
  (kind == @checkpoint.EffectSet || kind == @checkpoint.ReadAccess) &&
  self.capture is Some(capture) &&
  physical_equal(self.host.journal, journal) &&
  @host.client_request_authority_scope_cid(request) == self.scope &&
  self.belongs_to_original_checkpoint_read(capture) &&
  capture.check_current_in_original_read() is Ok(_)
}

///|
fn NativeLocalJournalCapture::configured_effect_answer_reviewer(
  self : Self,
  principal : String,
  account : (String) -> Bytes?,
  scope : String,
) -> Result[NativeLocalInstalledEffectReviewer, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    host.session.retained_product is Some(opening) &&
    opening.configured_https_operator
    is Some((owner, connection, original_scope)) &&
    original_scope == scope else {
    return Err(Journal(AuthorizationDenied))
  }
  let reviewer = if principal == owner {
    guard host.uses_operator_signers() &&
      self.operator_effect_reviewer(@checkpoint.EffectSet, owner, connection)
      is Some(reviewer) else {
      return Err(Journal(AuthorizationDenied))
    }
    reviewer
  } else {
    guard host.configured_https_effect_reviewer(principal)
      is Some((reviewer, _)) else {
      return Err(Journal(AuthorizationDenied))
    }
    reviewer
  }
  let reviewer = {
    ..reviewer,
    https_account: Some((self, scope, () => account(principal))),
  }
  guard reviewer.current() else { return Err(Journal(AuthorizationDenied)) }
  Ok(reviewer)
}
