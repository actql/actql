///|
// Two existing original read owners, not an authority issued from CID DATA.
// Public Resident entry signatures remain unchanged; saved Native review is
// selected only after its full original computation/Preview admission.
priv enum NativeLocalOriginalEffectApprovalScope {
  ResidentApproval(@resident.ResidentOriginalEffectApprovalScope)
  SavedApproval(NativeLocalSavedEffectReview)
  PreparationApproval(NativeLocalPreparationSigningOriginal)
  ModelApproval(NativeLocalModelSigningOriginal)
}

///|
priv enum NativeLocalOriginalEffectSigningSubjectRead {
  ResidentSigningSubject(@resident.ResidentOriginalEffectSigningSubjectRead)
  SavedSigningSubject(NativeLocalSavedEffectSigningSubjectRead)
  TargetSigningSubject(NativeLocalSavedEffectReview, NativeLocalSavedTargetRead)
  ModelSigningSubject(NativeLocalModelSigningOriginal)
  PreparationSigningSubject(NativeLocalPreparationSigningOriginal)
}

///|
priv struct NativeLocalModelSigningOriginal {
  capture : NativeLocalJournalCapture
  selection : NativeLocalCheckpointSelection
  binding : @checkpoint.ModelCheckpointBinding
}

///|
fn NativeLocalOriginalEffectApprovalScope::capture(
  self : Self,
) -> NativeLocalJournalCapture? {
  match self {
    ResidentApproval(_) => None
    SavedApproval(value) => Some(value.capture)
    ModelApproval(value) => Some(value.capture)
    PreparationApproval(value) => Some(value.capture)
  }
}

///|
priv struct NativeLocalSavedEffectSigningSubjectRead {
  owner : NativeLocalSavedEffectReview
  original : NativeLocalSavedEffectApprovalOriginal
}

///|
fn NativeLocalOriginalEffectApprovalScope::current_for(
  self : NativeLocalOriginalEffectApprovalScope,
  request : @host.ClientRequestIdentity,
  run_definition_cid : String?,
  checkpoint_cid : String,
) -> String? {
  match self {
    PreparationApproval(original) => {
      guard run_definition_cid is None &&
        original.context.request == request &&
        original.selection.checkpoint_cid == checkpoint_cid &&
        original.active(@env.now().to_double()) else {
        return None
      }
      Some(@host.client_request_authority_scope_cid(request))
    }
    ResidentApproval(original) =>
      run_definition_cid.bind(cid => {
        original.current_for(request, cid, checkpoint_cid)
      })
    SavedApproval(original) => {
      guard run_definition_cid is Some(run_definition_cid) else { return None }
      original.saved_approval_current_for(
        request,
        run_definition_cid,
        checkpoint_cid,
        @env.now().to_double(),
      )
    }
    ModelApproval(original) => {
      guard run_definition_cid is Some(run_definition_cid) else { return None }
      let admitted = original.binding.checkpoint()
      guard original.capture.original_host() is Some(_) &&
        original.selection.checkpoint_kind() == @checkpoint.ModelInvocation &&
        @host.client_request_identity_relation(
          original.selection.request(),
          request,
        ) ==
        @host.SameRequest &&
        original.selection.run_definition_cid() == run_definition_cid &&
        original.selection.checkpoint_cid() == checkpoint_cid &&
        admitted.checkpoint_cid == checkpoint_cid else {
        return None
      }
      Some(@host.client_request_authority_scope_cid(request))
    }
  }
}

///|
fn NativeLocalOriginalEffectApprovalScope::read_original_signing_subject_for(
  self : NativeLocalOriginalEffectApprovalScope,
  request : @host.ClientRequestIdentity,
  run_definition_cid : String?,
  checkpoint_cid : String,
) -> Result[
  NativeLocalOriginalEffectSigningSubjectRead,
  NativeLocalEffectReviewerBindingIssue,
] {
  match self {
    PreparationApproval(original) =>
      if self.current_for(request, run_definition_cid, checkpoint_cid)
        is Some(_) {
        Ok(PreparationSigningSubject(original))
      } else {
        Err(ReviewerUnavailable)
      }
    ResidentApproval(original) => {
      guard run_definition_cid is Some(run_definition_cid) else {
        return Err(ReviewerUnavailable)
      }
      original
      .read_original_signing_subject_for(
        request, run_definition_cid, checkpoint_cid,
      )
      .map(value => ResidentSigningSubject(value))
      .map_err(_ => ReviewerUnavailable)
    }
    SavedApproval(owner) => {
      let current = self.current_for(
        request, run_definition_cid, checkpoint_cid,
      )
      match (owner.approval_original, owner.target_original) {
        (Some(original), None) if current == Some(original.authority) &&
          owner.saved_approval_original_live(original) =>
          Ok(SavedSigningSubject({ owner, original, }))
        (None, Some(target)) if current == Some(target.review.context_cid) &&
          owner.target_original_live(target) =>
          Ok(TargetSigningSubject(owner, target))
        _ => Err(ReviewerUnavailable)
      }
    }
    ModelApproval(original) =>
      if self.current_for(request, run_definition_cid, checkpoint_cid)
        is Some(_) {
        Ok(ModelSigningSubject(original))
      } else {
        Err(ReviewerUnavailable)
      }
  }
}

///|
// No callback follows this final same-original alias check. It does not
// restore, reread, recapture or renew any retired backing or physical owner.
fn NativeLocalOriginalEffectSigningSubjectRead::original_subject_after_current(
  self : NativeLocalOriginalEffectSigningSubjectRead,
) -> Result[
  @credential.LocalSigningCredentialSubject,
  NativeLocalEffectReviewerBindingIssue,
] {
  match self {
    PreparationSigningSubject(original) =>
      if original.active(@env.now().to_double()) {
        Ok(original.material.signing_subject())
      } else {
        Err(ReviewerUnavailable)
      }
    ResidentSigningSubject(original) =>
      original
      .original_subject_after_current()
      .map(pair => {
        let (invocation, unit) = pair
        @credential.RunInvocationSigningSubject(
          run_invocation_cid=invocation,
          unit_definition_cid=unit,
        )
      })
      .map_err(_ => ReviewerUnavailable)
    SavedSigningSubject(read) => {
      if !read.owner.saved_approval_original_live(read.original) {
        return Err(ReviewerUnavailable)
      }
      Ok(
        @credential.RunInvocationSigningSubject(
          run_invocation_cid=@publication.publication_contract_identity(
            read.original.invocation,
          ),
          unit_definition_cid=read.original.unit_definition_cid,
        ),
      )
    }
    TargetSigningSubject(owner, target) =>
      if owner.target_original_live(target) {
        Ok(target.subject)
      } else {
        Err(ReviewerUnavailable)
      }
    ModelSigningSubject(original) => {
      guard original.capture.original_host() is Some(_) else {
        return Err(ReviewerUnavailable)
      }
      let (prepared_invocation_cid, model_invocation_scope_cid) = original.binding.signing_target()
      Ok(
        @credential.ModelApprovalSigningSubject(
          prepared_invocation_cid~,
          model_invocation_scope_cid~,
        ),
      )
    }
  }
}

///|
/// Same adopted initial Reviewer and independent Client Run-read authority.
/// Saved review supplies an authenticated original subject, never a new
/// Resident owner, configured key, credential issue right or signing use.
pub fn NativeLocalSavedEffectReview::bind_initial_effect_reviewer(
  self : NativeLocalSavedEffectReview,
  initial_original : NativeLocalInitialSigningOriginal,
  host_configuration_file : String,
  now : () -> Double,
) -> Result[
  (NativeLocalEffectReviewerBinding, NativeLocalInstalledEffectReviewer),
  NativeLocalEffectReviewerBindingIssue,
] {
  guard self.capture.opening is JournalAcquired(host) &&
    self.live_signing_artifact() is Some(_) &&
    self._retained_original is Some(metadata) &&
    self.saved_approval_current_for(
      self.selected.request,
      metadata.run_definition_cid,
      metadata.checkpoint_cid,
      now(),
    )
    is Some(_) else {
    return Err(ReviewerUnavailable)
  }
  self.capture.bind_initial_checkpoint_reviewer(
    host,
    initial_original,
    host_configuration_file,
    self.principal,
    self.connection,
    self.selected.reference,
    self.selected.request,
    SavedApproval(self),
    now,
  )
}

///|
fn NativeLocalJournalCapture::bind_initial_checkpoint_reviewer(
  self : Self,
  host : NativeLocalHostConnection,
  initial_original : NativeLocalInitialSigningOriginal,
  host_configuration_file : String,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  scope : NativeLocalOriginalEffectApprovalScope,
  now : () -> Double,
) -> Result[
  (NativeLocalEffectReviewerBinding, NativeLocalInstalledEffectReviewer),
  NativeLocalEffectReviewerBindingIssue,
] {
  let installed = match
    host.install_initial_effect_reviewer(
      initial_original, principal, connection, host_configuration_file,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  host
  .bind_selected_effect_reviewer(
    self.crypto,
    principal,
    connection,
    reference,
    request,
    scope,
    now,
    installed,
  )
  .map(binding => (binding, binding.installed))
}

///|
/// Only the original captured Effect is lent to the configured public key.
fn NativeLocalSavedEffectReview::bind_configured_effect_answer_reviewer(
  self : Self,
  reviewer : NativeLocalInstalledEffectReviewer,
  now : () -> Double,
) -> Result[
  NativeLocalEffectReviewerBinding,
  NativeLocalEffectReviewerBindingIssue,
] {
  guard self._retained_original is Some(metadata) &&
    self.saved_approval_current_for(
      self.selected.request,
      metadata.run_definition_cid,
      metadata.checkpoint_cid,
      now(),
    )
    is Some(_) else {
    return Err(ReviewerUnavailable)
  }
  reviewer.host.bind_selected_effect_reviewer(
    self.capture.crypto,
    self.principal,
    self.connection,
    self.selected.reference,
    self.selected.request,
    SavedApproval(self),
    now,
    reviewer,
  )
}
