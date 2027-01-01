///|
/// Only this Run can lend a permit. A read answered by the Host or a signed
/// Checkpoint remains distinct from both Source acquisition and Effect commit.
struct NativeLocalEffectReadPermits {
  request : @host.ClientRequestIdentity
  inventory : @host.ClientEffectReadInventory
  authority : String
  permits : Array[NativeTargetReadPermit]
  clock : () -> String
}

///|
fn NativeLocalRunPolicyBinding::effect_target_read_current(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  connection : String,
  resource : String,
  permits : NativeLocalEffectReadPermits?,
) -> Bool {
  guard self.effect_commit_account_in_original_read(capture, request)
    is Some(account) else {
    return false
  }
  let tuple : @authorization.AccessTuple = {
    principal: self.principal,
    connection,
    resource,
    operation: "read",
  }
  target_read_authorized(capture, request, account, tuple, permits)
}

///|
fn target_read_authorized(
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  permits : NativeLocalEffectReadPermits?,
) -> Bool {
  guard tuple.operation == "read" else { return false }
  match @authorization.evaluate_account(account, tuple) {
    Allow(_) => true
    Deny(_) => false
    Delegate(_) => {
      guard permits is Some(bound) &&
        bound.request == request &&
        capture.effect_decision_answerer(tuple.principal) ==
        Some(bound.authority) else {
        return false
      }
      bound.permits_target(account, tuple)
    }
  }
}

///|
fn NativeLocalEffectReadPermits::permits_target(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
) -> Bool {
  let at = (self.clock)()
  self.permits.any(item => {
    item.0.current(self.inventory, account, tuple, at) &&
    (item.1)() &&
    item.0.current(self.inventory, account, tuple, (self.clock)())
  })
}

///|
/// A later target can finish after an earlier approval has expired. Check
/// every original at one instant after all registration callbacks return.
fn NativeLocalEffectReadPermits::current_for_set(
  self : Self,
  request : @host.ClientRequestIdentity,
  account : @authorization.AdmittedAccountConfiguration,
  authority : String?,
) -> Bool {
  guard self.request == request &&
    authority == Some(self.authority) &&
    self.permits.all(item => (item.1)()) else {
    return false
  }
  let at = (self.clock)()
  self.permits.all(item => {
    item.0.current_for_original(self.inventory, account, at)
  })
}

///|
priv enum NativeLocalPreflightReviewerSubject {
  EffectTargetReviewer
  EffectSourceReviewer(String)
  RunPreparationReviewer
}

///|
priv struct NativeLocalPreflightReviewer {
  authority : @checkpoint.ReviewerAuthority
  original_current : () -> Bool
}

///|
/// Lend the selected original to the waiting Checkpoint's final guard. The
/// guard runs in the Journal Write and cannot reopen the signing original.
fn NativeLocalJournalCapture::borrow_preflight_reviewer(
  self : Self,
  principal : String,
  connection : String,
  subject : NativeLocalPreflightReviewerSubject,
) -> NativeLocalPreflightReviewer? {
  let kind = match subject {
    EffectTargetReviewer | EffectSourceReviewer(_) => @checkpoint.ReadAccess
    RunPreparationReviewer => @checkpoint.RunScope
  }
  guard self.original_host() is Some(host) &&
    self.retained_operator_settings() is Some((settings, _, _)) else {
    return None
  }
  if settings.reviewer_file is Some(file) {
    guard (
        kind != @checkpoint.RunScope ||
        host.session.preparation_signer is Some(_)
      ) &&
      self.selected_configuration_in_original_read(file) is Ok(bytes) &&
      host.selected_checkpoint_reviewer(kind, file, bytes) is Ok(installed) &&
      installed.reviewer.connection == connection else {
      return None
    }
    return Some({
      authority: {
        key_id: installed.reviewer.key_id,
        reviewer_id: installed.reviewer.reviewer_id,
      },
      original_current: () => {
        self.selected_configuration_in_original_read(file) is Ok(current) &&
        current == bytes
      },
    })
  }
  let current = match subject {
    EffectSourceReviewer(reference) =>
      self.installed_source_answering_authorities(
        principal, connection, reference,
      )
      is Some(allowed) &&
      allowed.contains(principal)
    EffectTargetReviewer | RunPreparationReviewer =>
      self.effect_decision_answerer(principal) == Some(principal)
  }
  guard current &&
    host.restore_initial_signing_original(capture=Some(self)) is Ok(original) &&
    original.require_current() is Ok(_) else {
    return None
  }
  Some({
    authority: { key_id: original.public_key.cid(), reviewer_id: principal, },
    original_current: () => original.require_current() is Ok(_),
  })
}

///|
fn NativeLocalJournalCapture::preflight_reviewer(
  self : Self,
  principal : String,
  connection : String,
  subject : NativeLocalPreflightReviewerSubject,
) -> @checkpoint.ReviewerAuthority? {
  self
  .borrow_preflight_reviewer(principal, connection, subject)
  .map(value => value.authority)
}

///|
fn NativeLocalFileEffectWork::save_waiting_read_review(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  start : NativeClientWorkFirstStart,
  store : @publication_store.Store,
  namespace_id : String,
  review : @host.ClientEffectReadReview,
  account : @authorization.AdmittedAccountConfiguration,
  current : () -> Bool,
  clock : () -> String,
  source_bodies~ : NativeEffectSourceReviewBodies?,
) -> Unit raise NativeLocalDirectFileEffectIssue {
  let (principal, connection) = policy.subjects()
  let definition = self.first.definition
  let at = clock()
  let subject = match review.source_reference() {
    Some(reference) => EffectSourceReviewer(reference)
    None => EffectTargetReviewer
  }
  guard @publication.run_definition_lifetime(definition) is Some((_, until)) &&
    current() &&
    capture.borrow_preflight_reviewer(principal, connection, subject)
    is Some({ authority: reviewer, original_current, }) &&
    capture.read_review_answerer_current(connection, review, reviewer) &&
    review.seal(account, reviewer, at, until) is Ok(waiting) else {
    raise Authority(AuthorizationDenied)
  }
  let continuation = review.continuation()
  let metadata = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: continuation.length().to_int64() +
    waiting.artifact.wire.length().to_int64() +
    review.wire.length().to_int64(),
    owned_wire_bytes: 0L,
  }).unwrap()
  let still_current = () => {
    current() &&
    policy.effect_commit_account_in_original_read(capture, start.request)
    is Some(fresh) &&
    fresh.configuration_cid() == review.configuration_cid &&
    capture.read_review_answerer_current(connection, review, reviewer) &&
    original_current() &&
    review.decision(fresh, reviewer.reviewer_id) is Ok(_)
  }
  match
    capture.save_effect_review_original_in_scope(
      StartedEffectReview(start),
      definition,
      namespace_id,
      principal,
      clock,
      still_current,
      saved => self.source_review = Some(saved),
      store,
      self.first.allowed,
      BeforeRead(waiting, source_bodies),
      waiting.artifact,
      continuation,
      review.resume_binding(),
      connection,
      metadata,
      https_write=policy.configured_https_write().map(pair => pair.1),
    ) {
    Ok(_) => ()
    Err(issue) => raise Review(Persistence(issue))
  }
}

///|
/// A locator for reopening the original Answer. No submission, approval
/// bytes, signing key or claim can be supplied by this selector.
pub(all) struct NativeLocalTargetReadRecovery {
  selected : NativeLocalCheckpointSelection
  answer_origin : NativeLocalCheckpointAnswerOrigin
}

///|
priv struct NativeLocalTargetReadPlan {
  inventory : @host.ClientEffectReadInventory
  account : @authorization.AdmittedAccountConfiguration
  authority : String
}

///|
/// Select all target reads before opening a Source or provider. A negative
/// tuple refuses the entire plan even if an earlier tuple would defer.
fn NativeLocalFileEffectWork::target_read_plan(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  submission : NativeLocalFileEffectSubmission,
  installations : Array[LocalProjectMockWriteInstallation],
  registered : NativeLocalRegisteredEffectPorts?,
  current : () -> Bool,
) -> NativeLocalTargetReadPlan? raise NativeLocalDirectFileEffectIssue {
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  let request = self.first.request
  guard current() &&
    capture.effect_read_members(
      self._retained_prepared,
      match registered {
        Some(value) => LiveReadPlan(value.target)
        None => FileReadPlan(installations)
      },
    )
    is Ok(members) else {
    raise denied
  }
  if members.all(item => item.resources.is_empty()) {
    return None
  }
  guard policy.effect_commit_account_in_original_read(capture, request)
    is Some(account) else {
    raise denied
  }
  let mut delegated = false
  for item in members {
    for resource in item.resources {
      match
        @authorization.evaluate_account(account, {
          principal: policy.principal,
          connection: item.connection,
          resource,
          operation: "read",
        }) {
        Allow(_) => ()
        Deny(_) => raise denied
        Delegate(_) => delegated = true
      }
    }
  }
  if !delegated {
    return None
  }
  let inventory = match
    capture.effect_target_inventory(
      policy.principal,
      request,
      submission.preparation.intent_cid,
      self.first.materials,
      members,
    ) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  guard capture.effect_decision_answerer(policy.principal) is Some(authority) else {
    raise denied
  }
  Some({ inventory, account, authority, })
}

///|
fn NativeLocalFileEffectWork::claim_file_effect_start(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
  namespace_id : String,
  submission : NativeLocalFileEffectSubmission,
  installations : Array[LocalProjectMockWriteInstallation],
  registered : NativeLocalRegisteredEffectPorts?,
  current : () -> Bool,
  retain : (NativeClientWorkFirstStart) -> Unit,
  recovery : NativeLocalTargetReadRecovery?,
) -> (NativeClientWorkFirstStart, NativeLocalTargetReadPlan?) raise NativeLocalDirectFileEffectIssue {
  let plan = self.target_read_plan(
    capture, policy, submission, installations, registered, current,
  )
  let request = self.first.request
  let start = match recovery {
    Some(original) => {
      guard original.selected.request == request &&
        native_client_submission_reference_wire(original.selected.reference) ==
        native_client_submission_reference_wire(submission.reference) &&
        original.selected.run_definition_cid ==
        @publication.publication_contract_identity(self.first.definition) else {
        raise Authority(NeedsOriginalReconciliation)
      }
      capture.claim_preflight_start(
        policy,
        original.selected,
        request,
        store,
        namespace_id,
        (closed, wire, _, account) => {
          let artifact = closed.checkpoint.artifact
          if @host.client_effect_source_read_checkpoint(artifact) {
            guard closed.current is Some((_, (run, _, _))) &&
              @local.prepared_installed_effect_source_decisions(
                self._retained_plan,
                self._retained_prepared,
                request,
              )
              is Ok(Some(decisions)) &&
              read_effect_source_progress(
                capture,
                run.source_progress,
                decisions,
              )
              is Ok(progress) &&
              @host.restore_client_effect_source_read_continuation(
                slot => {
                  self.prepare_source_read_occurrence(policy, slot).to_option()
                },
                submission.preparation.intent_cid,
                progress,
                artifact,
                wire,
              )
              is Ok(continuation) else {
              return None
            }
            return continuation
              .occurrence()
              .review(account.configuration_cid(), continuation)
              .to_option()
          }
          plan.bind(active => {
            active.inventory
            .select(original.selected.checkpoint_id, account)
            .to_option()
          })
        },
        current,
        retain,
        original.answer_origin,
      )
    }
    None => {
      let sources = match
        @local.prepared_installed_effect_source_decisions(
          self._retained_plan,
          self._retained_prepared,
          request,
        ) {
        Ok(Some(decisions)) =>
          FirstStartSourceInventory(request, self.first.definition, decisions)
        Ok(None) => NoPendingSourceInventory
        Err(issue) => raise Host(issue)
      }
      capture.claim_effect_start_in_original_read(
        request,
        policy.principal,
        policy.connection,
        current,
        retain,
        sources,
        https_write=policy.configured_https_write().map(value => value.1),
      )
    }
  }
  (require_direct_file_effect_authority(start), plan)
}

///|
type NativeTargetReadPermit = (@host.ClientEffectReadPermit, () -> Bool)

///|
/// A decision belongs to one current owner and acquisition tuple. Recheck
/// the Account and responder after the application returns, including on a
/// later application of a previously approved Effect.
async fn NativeLocalSourceDecision::decide_target_read(
  self : Self,
  request : @host.ClientRequestIdentity,
  review : @host.ClientEffectReadReview,
  account : @authorization.AdmittedAccountConfiguration,
  authority : String,
  current : () -> Bool,
  lend : async (async () -> @authorization.HostAnswer noraise) -> Result[
    @authorization.HostAnswer,
    NativeLocalDirectFileEffectIssue,
  ] noraise,
) -> NativeTargetReadPermit? raise NativeLocalDirectFileEffectIssue {
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  guard review.context_cid == self.scope &&
    review.decision(account, authority) is Ok(decision) &&
    self.matches(request, decision) &&
    current() else {
    raise denied
  }
  let answer = match lend(() => (self.answer)(decision)) {
    Ok(answer) => answer
    Err(issue) => raise issue
  }
  guard current() &&
    self.matches(request, decision) &&
    @authorization.admit_host_answer(decision, answer) is Ok(action) else {
    raise denied
  }
  match action {
    AuthorizedForDispatch(_) => {
      guard review.authorize(account, authority, action) is Ok(permit) else {
        raise denied
      }
      Some((permit, () => self.matches(request, decision)))
    }
    Checkpoint(_) => None
    _ => raise denied
  }
}

///|
async fn NativeLocalStoreOperation::decide_target_read(
  self : Self,
  owner : NativeLocalSourceDecision,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  review : @host.ClientEffectReadReview,
  account : @authorization.AdmittedAccountConfiguration,
  authority : String,
  namespace_id : String,
  definition_cid : String,
  current : () -> Bool,
) -> NativeTargetReadPermit? raise NativeLocalDirectFileEffectIssue {
  owner.decide_target_read(
    request,
    review,
    account,
    authority,
    () => {
      current() &&
      capture.effect_decision_answerer(owner.principal) == Some(authority)
    },
    ask => {
      self.with_original_controlled_work(
        namespace_id,
        review.context_cid,
        definition_cid,
        async fn() noraise { Ok(ask()) },
        issue => NativeLocalDirectFileEffectIssue::Store(issue),
      )
    },
  )
}

///|
async fn NativeLocalFileEffectWork::require_target_reads(
  self : Self,
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  start : NativeClientWorkFirstStart,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  namespace_id : String,
  plan : NativeLocalTargetReadPlan?,
  recovery : NativeLocalTargetReadRecovery?,
  current : () -> Bool,
  clock : () -> String,
) -> Bool raise Error {
  let denied = NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
  let request = self.first.request
  guard current() && start.request == request else { raise denied }
  let target_claim = start
    .target_claim()
    .filter(claim => claim.review.source_reference() is None)
  guard plan is Some({ inventory, account, authority, }) else {
    if target_claim is Some(_) {
      raise denied
    }
    return true
  }
  let mut active_seen = target_claim is None
  let resuming_source = start
    .target_claim()
    .map_or(false, active => active.review.source_reference() is Some(_))
  let permits = []
  for index in 0..<inventory.length() {
    guard inventory.review(index, account) is Ok(review) else { raise denied }
    if @authorization.evaluate_account(account, review.tuple) is Allow(_) {
      continue
    }
    if !active_seen && target_claim is Some(claim) {
      if claim.review.checkpoint_id == review.checkpoint_id {
        guard claim.permit.current(inventory, account, review.tuple, clock()) else {
          raise denied
        }
        permits.push((claim.permit, claim.current))
        active_seen = true
        continue
      }
    }
    // A Source wait can follow the previously completed target reads. Their
    // own archived answers still authorize only their original target tuples.
    if !active_seen || resuming_source {
      guard recovery is Some(original) else { raise denied }
      // Missing rows can represent an immediate Host permit.
      match
        capture.archived_target_permit(
          store,
          namespace_id,
          request,
          inventory,
          review,
          policy.connection,
          account,
          clock,
          () => {
            current() &&
            policy.effect_commit_account_in_original_read(capture, request)
            is Some(actual) &&
            actual.configuration_cid() == review.configuration_cid
          },
          answer_origin=original.answer_origin,
        ) {
        Ok(Some(permit)) => {
          permits.push(permit)
          continue
        }
        Ok(None) => ()
        Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
      }
    }
    if policy.source_decision(capture, request) is Some(owner) {
      match
        operation.decide_target_read(
          owner,
          capture,
          request,
          review,
          account,
          authority,
          namespace_id,
          start.definition_cid,
          current,
        ) {
        Some(permit) => {
          permits.push(permit)
          continue
        }
        None => ()
      }
    }
    if !active_seen {
      raise denied
    }
    self.save_waiting_read_review(
      capture,
      policy,
      start,
      store,
      namespace_id,
      review,
      account,
      current,
      clock,
      source_bodies=None,
    )
    return false
  }
  guard active_seen &&
    current() &&
    policy.effect_commit_account_in_original_read(capture, request)
    is Some(observed) &&
    observed.configuration_cid() == account.configuration_cid() &&
    capture.effect_decision_answerer(policy.principal) == Some(authority) else {
    raise denied
  }
  self.target_reads = Some({ request, inventory, authority, permits, clock, })
  start.target_reads = self.target_reads
  if target_claim is Some(claim) {
    let authorized = () => {
      current() &&
      permits.all(item => (item.1)()) &&
      policy.effect_commit_account_in_original_read(capture, request)
      is Some(live) &&
      live.configuration_cid() == account.configuration_cid() &&
      permits.all(item => item.0.current_for_original(inventory, live, clock()))
    }
    match
      capture.enter_approved_read_acquisition(policy, start, claim, authorized) {
      Ok(_) => ()
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
    }
  }
  true
}
