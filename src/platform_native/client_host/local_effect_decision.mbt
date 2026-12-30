///|
fn NativeLocalJournalCapture::effect_decision_answerer(
  self : Self,
  principal : String,
) -> String? {
  guard self.retained_operator_settings() is Some((settings, _, _)) else {
    return None
  }
  if settings.reviewer_file is Some(file) {
    guard self.selected_configuration_in_original_read(file) is Ok(bytes) else {
      return None
    }
    let wire = @utf8.decode(bytes) catch { _ => return None }
    guard admit_native_local_effect_reviewer_selection(wire) is Ok(reviewer) &&
      reviewer.enabled else {
      return None
    }
    return Some(reviewer.reviewer_id)
  }
  guard self.selected_configuration_in_original_read("host.json") is Ok(bytes) &&
    initial_reviewer_host_configuration(bytes) else {
    return None
  }
  Some(principal)
}

///|
priv enum NativeLocalEffectCommitRoute {
  ApplyWithCurrentAccount(String)
  WaitForEffectReview
}

///|
/// The original Account or its authenticated decision refused application
/// before a writer was entered.
priv suberror NativeLocalEffectCommitRefusal {
  EffectAccountRefused
}

///|
fn NativeLocalRunPolicyBinding::effect_commit_account_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
) -> @authorization.AdmittedAccountConfiguration? {
  match self.https_write {
    Some({ authority, .. }) if authority.belongs_to_original_read_owner(capture) &&
      authority.principal == self.principal &&
      authority.connection == self.connection &&
      authority.scope == @host.client_request_authority_scope_cid(request) =>
      // Physical target work returns the Read and retires its Account memo.
      authority.configured_https_write_account()
    Some(_) => None
    None =>
      self.current_local_account_in_original_read(capture, Some(request), true)
  }
}

///|
/// Evaluate the entire checked Set before admitting any application. A
/// delegated answer can refuse entry, and cannot replace signed Review.
async fn NativeLocalFileEffectWork::effect_commit_route_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  preview : NativeLocalEffectPreview,
  installations : Array[LocalProjectMockWriteInstallation],
  registered : Array[NativeLocalRegisteredEffectPreviewTarget]?,
) -> NativeLocalEffectCommitRoute raise Error {
  let request = self.first.request
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  let prepared = self._retained_prepared
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  let subject_cid = @publication.effect_preview_semantic_identity(identity)
  let context_cid = @host.client_request_authority_scope_cid(request)
  guard policy.effect_commit_account_in_original_read(journal, request)
    is Some(account) else {
    raise denied
  }
  let reads_current = () => {
    self.target_reads.map_or(true, bound => {
      bound.current_for_set(
        request,
        account,
        journal.effect_decision_answerer(policy.principal),
      )
    })
  }
  guard reads_current() else { raise denied }
  let count = @syntax.effect_header_count(headers)
  guard count > 0 &&
    @publication.effect_preview_member_count(identity) == count &&
    registered.map(targets => targets.length() == count).unwrap_or(true) else {
    raise denied
  }
  let mut route = ApplyWithCurrentAccount(account.configuration_cid())
  for index in 0..<count {
    let (connection, resource, commit_policy) = match registered {
      Some(targets) => {
        let target = targets[index]
        guard @publication.effect_preview_member_source_binding_cid(
            identity, index,
          ) ==
          Some(target.binding) else {
          raise denied
        }
        (target.connection, target.resource, target.commit_policy)
      }
      None => {
        guard @syntax.effect_header_at(headers, index) is Some(header) &&
          @host.client_effect_member_descriptor(
            prepared,
            @syntax.effect_header_stage(header),
            @syntax.effect_header_id(header),
            @host.client_standard_effect_computation_limits().effects.max_work,
          )
          is Ok(descriptor) &&
          select_native_local_file_effect_installation(
            installations,
            descriptor.2,
            descriptor.3,
            descriptor.4,
            descriptor.5,
            binding_cid=@publication.effect_preview_member_source_binding_cid(
              identity, index,
            ),
          )
          is Some(selected) else {
          raise denied
        }
        (
          selected._retained_source._retained_connection,
          selected.write.mapping.resource,
          @installed_effect.AccountDecision,
        )
      }
    }
    let tuple : @authorization.AccessTuple = {
      principal: policy.principal,
      connection,
      resource,
      operation: "effect",
    }
    let matched = match @authorization.evaluate_account(account, tuple) {
      // A required signed review must cover this exact member. Neither
      // another member's delegation nor an immediate permit can supply it.
      Allow(_) if commit_policy is SignedReview => raise EffectAccountRefused
      Allow(_) => continue
      Deny(_) => raise EffectAccountRefused
      Delegate(matched) => {
        match policy.operator_effect_policy() {
          Some(RejectEffect) => raise EffectAccountRefused
          Some(PermitEffect(_)) if commit_policy is SignedReview =>
            raise EffectAccountRefused
          Some(PermitEffect(_)) => {
            guard policy.allow_direct_effect_in_original_read(
                journal,
                request,
                subject_cid,
                account.configuration_cid(),
                connection,
                resource,
              )
              is Ok(_) else {
              raise denied
            }
          }
          Some(ReviewEffect) | None => route = WaitForEffectReview
        }
        matched
      }
    }
    guard policy.source_decision(journal, request) is Some(owner) else {
      continue
    }
    guard journal.effect_decision_answerer(owner.principal) is Some(authority) &&
      @authorization.prepare_decision_request(
        matched,
        configuration_cid=account.configuration_cid(),
        boundary=EffectCommit,
        subject_cid~,
        context_cid~,
        answering_authorities=[authority],
        required_claims=["effect_scope_approved"],
      )
      is Ok(decision) else {
      raise denied
    }
    let result = operation.with_original_controlled_work(
      namespace_id,
      context_cid,
      @publication.effect_preview_run_identity(identity),
      async fn() noraise { Ok((owner.answer)(decision)) },
      issue => NativeLocalDirectFileEffectIssue::Store(issue),
    )
    let answer = match result {
      Ok(answer) => answer
      Err(issue) => raise issue
    }
    // The Host callback can return after its selected reviewer was revoked.
    guard owner.matches(request, decision) &&
      reads_current() &&
      journal.effect_decision_answerer(owner.principal) == Some(authority) &&
      @authorization.admit_host_answer(decision, answer) is Ok(action) else {
      raise denied
    }
    match action {
      AuthorizedForDispatch(_) => ()
      Checkpoint(_) => route = WaitForEffectReview
      Deny(_) => raise EffectAccountRefused
      DecisionFailure(_) => raise denied
    }
  }
  route
}
