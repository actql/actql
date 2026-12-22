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
/// The current Account must permit review of each checked Effect. A
/// delegated answer may refuse review; signed approval remains separate.
async fn NativeLocalFileEffectWork::require_effect_review_authority(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  preview : NativeLocalEffectPreview,
  installations : Array[LocalProjectMockWriteInstallation],
  registered : Array[NativeLocalRegisteredEffectPreviewTarget]?,
) -> Unit raise Error {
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
  for index in 0..<@syntax.effect_header_count(headers) {
    let (connection, resource) = match registered {
      Some(targets) => {
        guard targets.get(index) is Some(target) else { raise denied }
        (target.connection, target.resource)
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
        )
      }
    }
    let tuple : @authorization.AccessTuple = {
      principal: policy.principal,
      connection,
      resource,
      operation: "effect",
    }
    let current = match policy.https_write {
      Some(write) => write.authority.configured_https_write_account()
      None =>
        policy.current_local_account_in_original_read(
          journal,
          Some(request),
          true,
        )
    }
    guard current is Some(account) else { raise denied }
    let matched = match @authorization.evaluate_account(account, tuple) {
      Allow(_) => continue
      Deny(_) => raise denied
      Delegate(matched) => matched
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
    guard owner.matches(request, decision) &&
      journal.effect_decision_answerer(owner.principal) == Some(authority) &&
      @authorization.admit_host_answer(decision, answer)
      is Ok(AuthorizedForDispatch(_) | Checkpoint(_)) else {
      raise denied
    }
  }
}
