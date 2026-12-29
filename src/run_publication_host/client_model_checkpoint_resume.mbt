///|
/// A resolved Model Checkpoint and the exact retained Run row when it is
/// still active. An archived answer can be replayed but cannot claim work.
pub struct ClientClosedModelCheckpointOriginal {
  request : ClientRequestIdentity
  checkpoint : ClientCheckpointJournalRecord
  priv approval : @checkpoint.ResumedApproval?
  priv current : (
    ClientJournalPhysicalRow,
    (ClientRunJournalEncoding, String?, String?),
  )?
}

///|
/// Identify the journal's existing recoverable Model continuation. The time
/// selects when to consider the Run again. The original claim still owns
/// authorization, currentness, and any decision to enter an attempt.
pub fn ClientCheckpointJournalRecord::recoverable_model_resume(
  self : Self,
) -> (String, Int64)? {
  let artifact = self.artifact
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    self.state.status == @publication.Resuming &&
    self.resume_intent is Some(intent) &&
    intent.state != @checkpoint.ResumeCompleted &&
    artifact.checkpoint.subject is @checkpoint.RunUnit(run_definition_cid~, ..) else {
    return None
  }
  Some((run_definition_cid, intent.lease_expires_ms))
}

///|
/// Select Model state only for the same sealed Checkpoint and Run definition.
pub fn client_model_checkpoint_review_matches(
  original : ClientCheckpointReviewOriginal,
  checkpoint_id : String,
  checkpoint_cid : String,
  definition_cid : String,
) -> Bool {
  let artifact = match original {
    ModelReview(waiting) => waiting.checkpoint.artifact
    ClosedModelReview(closed) => closed.checkpoint.artifact
    _ => return false
  }
  artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
  artifact.checkpoint.checkpoint_id == checkpoint_id &&
  artifact.checkpoint_cid == checkpoint_cid &&
  artifact.checkpoint.subject
  is @checkpoint.RunUnit(run_definition_cid=retained, ..) &&
  retained == definition_cid
}

///|
/// Read the original Model input and rebind the persisted answer to the
/// selected Run and Checkpoint. The caller supplies the same authenticated
/// Journal/Store read that selected this original. The grant permits
/// preparation; send still requires a current lease and a confirmed Entry.
pub fn[E, Input] ClientClosedModelCheckpointOriginal::read_approved_input(
  self : Self,
  checkpoint_cid : String,
  run_definition_cid : String,
  at : String,
  read : (@checkpoint.SealedCheckpoint, @checkpoint.WireLimits) -> Result[
    (@checkpoint.ModelCheckpointBinding, Input),
    E,
  ],
  custody_lost : E,
  resolution_issue : (@checkpoint.ResolutionIssue) -> E,
) -> Result[(@checkpoint.ModelInvocationGrant, Input), E] {
  let record = self.checkpoint
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  guard record.state.status == @publication.Resuming &&
    record.artifact.checkpoint.kind is @checkpoint.ModelInvocation &&
    record.artifact.checkpoint_cid == checkpoint_cid &&
    record.artifact.checkpoint.subject
    is @checkpoint.RunUnit(run_definition_cid=original, ..) &&
    original == run_definition_cid &&
    record.verified_wire is Some(verified) &&
    @checkpoint.confirm_checkpoint_persisted(
      record.artifact,
      record.artifact.wire,
    )
    is Ok(persisted) else {
    return Err(custody_lost)
  }
  read(record.artifact, limits).bind(pair => {
    let (binding, input) = pair
    @checkpoint.confirm_model_invocation_grant_wire(
      binding, persisted, verified, at, limits,
    )
    .map_err(resolution_issue)
    .map(grant => (grant, input))
  })
}

///|
/// Preparation material selected from this Run, independent of its
/// installed compiler and permission to enter a Model call.
pub struct ClientModelResumePreparationOriginal {
  definition : @publication.PublicationContract
  request : ClientRequestIdentity
  intent : ClientSubmittedIntent
  materials_wire : String
  effect : ClientEffectResumeSubmission?
  effect_retained_input : ClientEffectRetainedSubmissionInput?
  priv effect_packet_wire : String?
  result_policy : @publication.CapturedEffectDependencyBody
  retention : @publication.PublicationContract?
  project_source_selection : String?
}

///|
pub fn[E] ClientClosedModelCheckpointOriginal::read_preparation(
  self : Self,
  namespace_id : String,
  authority_scope_cid : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int64) -> Result[Unit, E],
) -> Result[ClientModelResumePreparationOriginal, E] {
  guard self.current is Some((row, (run, saved_policy, _))) &&
    run.publication_policy_originals is Some(policy_wire) else {
    return Err(custody_lost)
  }
  read_model_checkpoint_submission(
    namespace_id,
    authority_scope_cid,
    row,
    run,
    self.checkpoint,
    read,
    () => true,
    custody_lost,
    Some(fund),
  ).bind(tuple => {
    let (original, material) = tuple
    let materials_wire = match (original.task_materials, material) {
      (Some(wire), None) => wire
      (None, Some(packet)) => packet.materials_wire
      _ => return Err(custody_lost)
    }
    let effect_retained_input = if material is Some(packet) &&
      client_request_input_cid(run.request) !=
      source_free_caller_input_intent_cid() {
      match
        prepare_client_effect_retained_submission_input(
          original.record.reference,
          original.record.intent,
          run.request,
          packet.run_definition_cid,
        ) {
        Ok(input) => Some(input)
        Err(_) => return Err(custody_lost)
      }
    } else {
      None
    }
    let original_policy = match saved_policy {
      None => None
      Some(wire) => {
        match fund(3L * wire.length().to_int64()) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        match
          client_saved_run_policy_details(
            @utf8.encode(wire),
            run.request,
            run.definition,
          ) {
          Ok(details) => Some(details)
          Err(_) => return Err(custody_lost)
        }
      }
    }
    read_client_run_result_policy(policy_wire, fund, custody_lost).map(result_policy => {
      let effect = material.map(packet => {
        request: run.request,
        definition: run.definition,
        intent: original.record.intent,
        materials: packet,
        result_policy: Some(client_effect_resume_result_policy(result_policy)),
      })
      {
        definition: run.definition,
        request: run.request,
        intent: original.record.intent,
        materials_wire,
        effect,
        effect_retained_input,
        effect_packet_wire: run.effect_material_originals,
        result_policy,
        retention: original_policy.map(details => details.retention),
        project_source_selection: original_policy.bind(details => {
          details.project_source_selection
        }),
      }
    })
  })
}

///|
pub struct ClientModelResumeLease {
  claim : @checkpoint.ResumeClaim
  intent_id : String
  lease_expires_ms : Int64
  binding : @checkpoint.ResumeBinding
  priv run_revision : Int64
  priv checkpoint_cid : String
  priv scope_cid : String
  priv resolution_cid : String
  priv verified_resolution_cid : String
  priv grant_expires_ms : Int64
}

///|
/// The Run row advances across Checkpoints, while claim generations are local
/// to each Checkpoint. Attempt one remains the original first start.
pub fn ClientModelResumeLease::execution_attempt(self : Self) -> Int32? {
  let revision = self.run_revision
  guard revision >= 1L && revision < 2147483647L else { return None }
  Some(1 + revision.to_int())
}

///|
pub fn ClientModelResumeLease::identifies(
  self : Self,
  claim : @checkpoint.ResumeClaim,
  intent_id : String,
  checkpoint_cid : String,
  resolution_cid : String,
) -> Bool {
  self.claim == claim &&
  self.intent_id == intent_id &&
  self.checkpoint_cid == checkpoint_cid &&
  self.resolution_cid == resolution_cid
}

///|
/// Check the claim against the Run already selected inside the Entry Write.
/// The original approval and its scope must still name this exact resume.
pub fn ClientModelResumeLease::permits_entry(
  self : Self,
  run : ClientRunJournalEncoding,
  scope_cid : String,
  at_ms : Int64,
) -> Bool {
  self.checked_entry_claim(run, scope_cid, at_ms) is Some(_)
}

///|
fn ClientModelResumeLease::checked_entry_claim(
  self : Self,
  run : ClientRunJournalEncoding,
  scope_cid : String,
  at_ms : Int64,
) -> (ClientCheckpointJournalRecord, @checkpoint.ResumedApproval)? {
  guard !run.cancellation_requested() &&
    run.checkpoint is Some(wire) &&
    decode_client_checkpoint_journal_row_and_approval(
      wire,
      run.definition,
      client_checkpoint_journal_limits(),
    )
    is Ok((checkpoint, Some(approval))) &&
    self.matches_current_claim(checkpoint, approval, scope_cid, at_ms) else {
    return None
  }
  Some((checkpoint, approval))
}

///|
/// Project the public data preimage while the original Entry Write still
/// holds the checked claim. The saved sealed identity and its CID describe
/// the historical claim for response lookup.
pub fn ClientModelResumeLease::entry_identity_admission(
  self : Self,
  run : ClientRunJournalEncoding,
  scope_cid : String,
  at_ms : Int64,
) -> (String, String, @publication.ModelJournalEntryAdmissionIdentity)? {
  guard self.checked_entry_claim(run, scope_cid, at_ms)
    is Some((checkpoint, approval)) &&
    checkpoint.artifact.checkpoint.kind is @checkpoint.ModelInvocation &&
    checkpoint.artifact.checkpoint.required_artifact_cid == scope_cid &&
    approval.resolution_cid == self.resolution_cid &&
    checkpoint.effect_authorization is Some(authorization) &&
    checkpoint.resume_intent is Some(intent) &&
    approval.expires_at is Some(approval_expires_at) &&
    @values.epoch_milliseconds_timestamp(at_ms) is Some(admitted_at) &&
    @values.epoch_milliseconds_timestamp(self.grant_expires_ms)
    is Some(grant_expires_at) else {
    return None
  }
  Some(
    (
      admitted_at,
      grant_expires_at,
      @publication.Deferred(
        Json::object({
          "checkpoint_cid": Json::string(self.checkpoint_cid),
          "intent_id": Json::string(self.intent_id),
          "claimant": Json::string(intent.claimant),
          "generation": Json::number(intent.generation.to_double()),
          "resolution_cid": Json::string(self.resolution_cid),
          "verified_resolution_cid": Json::string(
            approval.verified_resolution_cid,
          ),
          "lease_expires_ms": Json::number(intent.lease_expires_ms.to_double()),
          "prepare_attempt_id": Json::null(),
          "kind": Json::string("model_invocation"),
          "required_artifact_cid": Json::string(scope_cid),
          "decision_subject_cid": Json::string(
            authorization.decision_subject_cid,
          ),
          "requested_claims": Json::array(
            authorization.requested_claims.map(claim => {
              Json::string(@checkpoint.checkpoint_requirement_token(claim))
            }),
          ),
          "configuration_cid": authorization.configuration_cid
          .map(Json::string)
          .unwrap_or(Json::null()),
          "observed_claims": Json::array(approval.claims.map(Json::string)),
          "authority": Json::string(approval.reviewer_id),
          "approval_expires_at": Json::string(approval_expires_at),
        }),
      ),
    ),
  )
}

///|
/// Reuse the original Model journal proof bounds for the public Entry CID.
pub fn client_seal_model_journal_entry_identity(
  scope : @publication.BoundModelInvocationScope,
  facts : @publication.ModelJournalEntryIdentityFacts,
) -> Result[@publication.RunEvidenceValue, @publication.RunEvidenceValueIssue] {
  let bounds = @checkpoint.installed_checkpoint_wire_limits()
  @publication.seal_model_journal_entry_identity(
    scope,
    facts,
    bounds.max_wire_bytes,
    bounds.max_nodes,
    bounds.max_depth,
  )
}

///|
pub fn client_seal_model_journal_settlement_identity(
  facts : @publication.ModelJournalSettlementIdentityFacts,
) -> Result[@publication.RunEvidenceValue, @publication.RunEvidenceValueIssue] {
  let bounds = @checkpoint.installed_checkpoint_wire_limits()
  @publication.seal_model_journal_settlement_identity(
    facts,
    bounds.max_wire_bytes,
    bounds.max_nodes,
    bounds.max_depth,
  )
}

///|
fn ClientModelResumeLease::matches_current_claim(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  approval : @checkpoint.ResumedApproval,
  scope_cid : String,
  at_ms : Int64,
) -> Bool {
  scope_cid == self.scope_cid &&
  at_ms >= 0L &&
  at_ms < self.grant_expires_ms &&
  self.matches_resume_fence(checkpoint, approval, at_ms)
}

///|
fn ClientModelResumeLease::matches_resume_fence(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  approval : @checkpoint.ResumedApproval,
  at_ms : Int64,
) -> Bool {
  guard checkpoint.state.status == @publication.Resuming &&
    checkpoint.artifact.checkpoint_cid == self.checkpoint_cid &&
    approval.verified_resolution_cid == self.verified_resolution_cid &&
    checkpoint.resume_intent_id == Some(self.intent_id) &&
    checkpoint.resume_intent is Some(intent) else {
    return false
  }
  @checkpoint.decide_resume_fence(intent, self.claim, at_ms) ==
  @checkpoint.FenceCurrent
}

///|
/// The authorization inputs preserved with this Checkpoint and its verified
/// answer. The returned observation does not enter any Model call.
pub fn ClientClosedModelCheckpointOriginal::observe_resume_authorization(
  self : Self,
  lease : ClientModelResumeLease,
  scope_cid : String,
  at_ms : Int64,
) -> (ClientEffectCheckpointAuthorization, @checkpoint.ResumedApproval)? {
  guard self.current is Some((_, (run, _, _))) &&
    self.approval is Some(approval) &&
    self.checkpoint.effect_authorization is Some(authorization) &&
    !run.cancellation_requested() &&
    lease.matches_current_claim(self.checkpoint, approval, scope_cid, at_ms) else {
    return None
  }
  Some((authorization, approval))
}

///|
/// Renew the same live generation. The original approval and its deadline
/// stay in force, including while a resumed provider call is outstanding.
pub fn ClientClosedModelCheckpointOriginal::renew_resume(
  self : Self,
  lease : ClientModelResumeLease,
  now_ms : Int64,
  lease_ms : Int64,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard self.current is Some((row, (run, policy, observation))) &&
    self.approval is Some(approval) &&
    !run.cancellation_requested() &&
    lease.matches_resume_fence(self.checkpoint, approval, now_ms) else {
    return Err(InvalidOriginal)
  }
  let expires = match @checkpoint.resume_lease_deadline(now_ms, lease_ms) {
    Ok(value) => value
    Err(issue) => return Err(Resume(issue))
  }
  let next = effect_resume_claimed_checkpoint(
    self.checkpoint,
    lease.claim,
    expires,
    self.checkpoint.settlement_only,
  )
  encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
      effect_run_checkpoint_plan(row, body, [
        { namespace_name: "client_runs", row, },
      ])
    },
  )
}

///|
/// Recover the publisher's accepted identity from the still-current Run.
/// The old first Write is not recreated or issued again.
pub fn ClientClosedModelCheckpointOriginal::publication_original(
  self : Self,
  lease : ClientModelResumeLease,
  installed : ClientLocalNodeValuesInstalledPolicy,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  now : Int64,
  fund : (Int32, Int32, Int32) -> Bool,
) -> (
  ClientLocalNodeValuesPublicationOriginal,
  @publication.PublicationContract,
  String,
)? {
  guard self.current is Some((_, (run, Some(policy), _))) &&
    self.approval is Some(approval) &&
    !run.cancellation_requested() &&
    lease.matches_current_claim(self.checkpoint, approval, lease.scope_cid, now) &&
    installed.authority_scope_cid ==
    client_request_authority_scope_cid(run.request) &&
    run.publication_binding is Some(binding) &&
    @publication.publication_contract_identity(run.definition) ==
    @publication.publication_contract_identity(definition) &&
    client_compiled_run_has_infers(compiled) &&
    validate_client_run_binding(
      run.request,
      compiled.owner,
      compiled,
      definition,
    )
    is Ok(_) &&
    @sha.text_hex(policy) is Ok(policy_digest) &&
    client_saved_run_retention(@utf8.encode(policy), run.request, definition)
    is Ok(retention) &&
    client_compiled_run_infer_observation_policy(compiled) is Some(policy_cid) &&
    @publication.result_retention_policy_construction_geometry(
      retention, policy_cid, 8192, 512, 8,
    )
    is Ok(geometry) &&
    geometry
    .map(value => fund(value.bytes, value.nodes, value.depth))
    .unwrap_or(true) &&
    @publication.issue_result_retention_for_data_policy(
      retention, policy_cid, 8192, 512, 8,
    )
    is Ok(retention) else {
    return None
  }
  let retained_source = if prepared_client_has_checked_sources(compiled.owner) {
    Some(compiled.owner)
  } else {
    None
  }
  Some(
    (
      {
        request: run.request,
        definition,
        binding,
        account: installed.account,
        policy_digest,
        retained_source,
        model_compiled: Some(compiled),
      },
      retention,
      policy_cid,
    ),
  )
}

///|
fn client_resume_reconciliation_wire(
  run_id : String,
  at : String,
  results : Array[String],
  limits : @checkpoint.WireLimits,
) -> Result[String, @publication.RunStateIssue] {
  @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    at,
    results,
    true,
    false,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
    execution_unknown=true,
  )
}

///|
pub(all) enum ClientModelResumeStopEvidence {
  PhysicalStopAcknowledged
  RecoveredWithoutStopAcknowledgement
}

///|
/// Close the stopped claim with its durable cancellation or unresolved Entry.
pub fn[E] ClientClosedModelCheckpointOriginal::prepare_resume_stop(
  self : Self,
  lease : ClientModelResumeLease,
  at : String,
  unresolved : Bool,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  evidence~ : ClientModelResumeStopEvidence = PhysicalStopAcknowledged,
) -> Result[
  ClientJournalPhysicalWritePlan?,
  ClientEffectResolutionOriginalIssue,
] {
  self
  .prepare_resume_stop_observation(
    lease,
    at,
    unresolved,
    read,
    custody_lost,
    fund,
    evidence~,
  )
  .map(value => value.map(plan => plan.0))
}

///|
/// Retain the exact terminal wire with its Write. The Host returns the wire
/// only after that Write and the borrower have acknowledged completion.
pub fn[E] ClientClosedModelCheckpointOriginal::prepare_resume_stop_observation(
  self : Self,
  lease : ClientModelResumeLease,
  at : String,
  unresolved : Bool,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  evidence~ : ClientModelResumeStopEvidence,
) -> Result[
  (ClientJournalPhysicalWritePlan, String)?,
  ClientEffectResolutionOriginalIssue,
] {
  if evidence is RecoveredWithoutStopAcknowledgement && !unresolved {
    return Ok(None)
  }
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, policy, observation))) &&
    self.approval is Some(approval) &&
    checkpoint.resume_intent is Some(intent) &&
    @values.timestamp_epoch_milliseconds(at) is Some(now_ms) else {
    return Err(InvalidOriginal)
  }
  if intent.state == @checkpoint.ResumeCompleted &&
    intent.generation == lease.claim.generation &&
    intent.claimant == lease.claim.claimant &&
    checkpoint.resume_intent_id == Some(lease.intent_id) &&
    approval.verified_resolution_cid == lease.verified_resolution_cid {
    return Ok(None)
  }
  guard lease.matches_resume_fence(checkpoint, approval, now_ms) else {
    return Err(InvalidOriginal)
  }
  let guards = [{ namespace_name: "client_runs", row, }]
  let cancelled = if run.cancellation_head is Some(head) {
    guard @publication.run_definition_namespace(run.definition)
      is Some(namespace_id) &&
      observe_client_accepted_cancellation_head(
        head,
        namespace_id,
        {
          request: run.request,
          definition: run.definition,
          revision: row.revision,
          cancellation_requested: true,
          publication_binding: run.publication_binding,
        },
        (namespace_name, key) => {
          let original = read(namespace_name, key)
          if original is Ok(Some(row)) {
            guards.push({ namespace_name, row, })
          }
          original
        },
        custody_lost,
      )
      is Ok(_) else {
      return Err(InvalidOriginal)
    }
    true
  } else {
    false
  }
  let limits = client_checkpoint_journal_limits()
  let state = if unresolved {
    guard client_resume_reconciliation_wire(
        checkpoint.state.run_id,
        at,
        checkpoint.declared_results,
        limits,
      )
      is Ok(wire) else {
      return Err(InvalidOriginal)
    }
    @checkpoint.admit_run_state_wire(wire, limits)
  } else if cancelled {
    guard @checkpoint.issue_waiting_exit_run_state(
        checkpoint.state.run_id,
        at,
        checkpoint.declared_results,
        [],
        limits,
      )
      is Ok(wire) else {
      return Err(InvalidOriginal)
    }
    @checkpoint.admit_run_state_wire(wire, limits)
  } else {
    return Ok(None)
  }
  guard state is Ok(state) else { return Err(InvalidOriginal) }
  let next = {
    ..checkpoint,
    state,
    updated_at: at,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  }
  encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
      Some(
        (
          effect_run_checkpoint_plan(row, body, FixedArray::from_array(guards)),
          state.wire,
        ),
      )
    },
  )
}

///|
/// Publication consumes an already recorded response. Verify the exact
/// approval and live claim without authorizing another provider entry.
pub fn ClientModelResumeLease::complete_recorded_model_publication(
  self : Self,
  checkpoint : ClientCheckpointJournalRecord,
  grant : @checkpoint.ModelInvocationGrant,
  wire : String,
  at : String,
) -> ClientCheckpointJournalRecord? {
  guard self.observes_saved_model_response(checkpoint, grant, at) else {
    return None
  }
  checkpoint.published_model_checkpoint(wire, at)
}

///|
fn ClientCheckpointJournalRecord::published_model_checkpoint(
  self : Self,
  wire : String,
  at : String,
) -> ClientCheckpointJournalRecord? {
  guard self.resume_intent is Some(intent) &&
    @checkpoint.admit_run_state_wire(wire, client_checkpoint_journal_limits())
    is Ok(state) &&
    state.status == @publication.Succeeded &&
    state.run_id == self.state.run_id else {
    return None
  }
  Some({
    ..self,
    state,
    updated_at: at,
    resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
  })
}

///|
/// Close the exact claimed Model Run in the same Write that publishes its
/// result. The predecessor row prevents cancellation or a newer claim from
/// racing publication even if the payload was staged earlier.
pub fn ClientClosedModelCheckpointOriginal::prepare_published_run(
  self : Self,
  lease : ClientModelResumeLease,
  publication : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  now : Int64,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  let checkpoint = self.checkpoint
  let limits = client_checkpoint_journal_limits()
  guard self.current is Some((row, (run, policy, observation))) &&
    self.approval is Some(approval) &&
    !run.cancellation_requested() &&
    lease.matches_current_claim(checkpoint, approval, lease.scope_cid, now) &&
    publication.view_contract(view, 0) is Ok(definition) &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(run.definition) &&
    @values.epoch_milliseconds_timestamp(now) is Some(at) &&
    publication.prepare_committed_run_state_wire(
      view,
      at,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(state_wire) &&
    checkpoint.published_model_checkpoint(state_wire, at) is Some(next) else {
    return Err(InvalidOriginal)
  }
  encode_effect_checkpoint_on_run(
    run,
    policy,
    observation,
    next,
    Some(before_encode),
  ).map(body => {
    effect_run_checkpoint_plan(row, body, [
      { namespace_name: "client_runs", row, },
    ])
  })
}

///|
pub(all) struct ClientModelProviderSelection {
  task_index : Int64
  provider_cid : String?
}

///|
/// Preserve every restored occurrence, including a missing saved selector.
/// A different task with the same provider cannot fill its position.
pub fn[Provider] prepare_client_model_resume_provider_candidates(
  graphs : Array[ClientInferPlanGraph],
  install : (ClientInferPlanGraph) -> (Provider, @publication.RunEvidenceValue?) raise?,
) -> (Array[Provider], FixedArray[ClientModelProviderSelection]) raise? {
  let providers = Array(capacity=graphs.length())
  let selected : FixedArray[ClientModelProviderSelection] = FixedArray::makei(
    graphs.length(),
    index => {
      let graph = graphs[index]
      let (provider, binding) = install(graph)
      providers.push(provider)
      {
        task_index: client_infer_occurrence_coordinates(graph.occurrence).0.to_int64(),
        provider_cid: binding.map(@publication.run_evidence_value_identity),
      }
    },
  )
  (providers, selected)
}

///|
pub(all) enum ClientModelProviderReplay {
  ProviderUnchanged
  ProviderChanged
  ProviderUnavailable
}

///|
pub fn client_model_provider_selection(
  scope : @publication.BoundModelInvocationScope,
) -> ClientModelProviderSelection {
  {
    task_index: @publication.model_invocation_scope_boundary(scope).task_index,
    provider_cid: Some(@publication.model_invocation_scope_provider_cid(scope)),
  }
}

///|
pub fn client_model_provider_replay(
  expected : ClientModelProviderSelection,
  selected : FixedArray[ClientModelProviderSelection],
) -> ClientModelProviderReplay {
  model_provider_occurrence_replay(expected, selected).unwrap_or(
    ProviderUnavailable,
  )
}

///|
/// A restored occurrence with no binding proves a missing selection. An
/// ambiguous or incomplete inventory cannot supply initial stop evidence.
fn model_provider_occurrence_replay(
  expected : ClientModelProviderSelection,
  selected : FixedArray[ClientModelProviderSelection],
) -> ClientModelProviderReplay? {
  guard expected.provider_cid is Some(original) else { return None }
  let mut provider = None
  for candidate in selected {
    if candidate.task_index == expected.task_index {
      guard provider is None else { return None }
      provider = Some(
        match candidate.provider_cid {
          Some(cid) if cid == original => ProviderUnchanged
          Some(_) => ProviderChanged
          None => ProviderUnavailable
        },
      )
    }
  }
  provider
}

///|
pub(all) enum ClientModelResumeClaim {
  ModelClaimed(ClientModelResumeLease)
  ModelClaimedForStop(ClientModelResumeLease)
  ModelClaimBusy
  ModelClaimCompleted
  ModelClaimInvalidated
  ModelClaimProviderInvalidated
  ModelClaimProviderUnavailable
  ModelClaimNeedsObservation
}

///|
pub struct ClientModelResumeTransition {
  claim : ClientModelResumeClaim
  write : ClientJournalPhysicalWritePlan?
}

///|
/// A stop-only lease cannot enter a new slot. Only a new dispatch needs
/// all the other occurrences in the executable plan to have a provider.
fn ClientModelResumeLease::select_claim(
  self : Self,
  cancelled : Bool,
  providers : FixedArray[ClientModelProviderSelection],
) -> Result[ClientModelResumeClaim, ClientEffectResolutionOriginalIssue] {
  if cancelled {
    return Ok(ModelClaimedForStop(self))
  }
  if providers.iter().any(item => item.provider_cid is None) {
    return Err(InvalidOriginal)
  }
  Ok(ModelClaimed(self))
}

///|
fn model_resume_binding_refused(
  provider : ClientModelProviderReplay,
  authority_current : Bool,
) -> Bool {
  !authority_current || !(provider is ProviderUnchanged)
}

///|
/// Called only after ruling out cancellation and any durable Model Entry.
/// Only a unique occurrence can attest to the current provider selection.
fn initial_model_pre_dispatch_refusal(
  intent : @checkpoint.ResumeIntentView,
  source_generation : Int64?,
  provider : ClientModelProviderReplay,
  authority_current : Bool,
  unresolved : Bool,
) -> Bool {
  guard intent
    is {
      state: ResumePending,
      generation: 0L,
      claimant: "",
      lease_expires_ms: 0L,
    } &&
    source_generation is None &&
    !unresolved else {
    return false
  }
  model_resume_binding_refused(provider, authority_current)
}

///|
/// Stage a claim on the approved Run. A refused binding may terminate work
/// only before the first durable Model Entry. Claiming is not a send permit.
pub fn ClientClosedModelCheckpointOriginal::prepare_resume(
  self : Self,
  grant : @checkpoint.ModelInvocationGrant,
  installed : @checkpoint.ResumeBinding,
  claimant : String,
  lease_ms : Int64,
  at : String,
  has_entered : () -> Bool,
  has_unresolved : () -> Bool,
  providers : FixedArray[ClientModelProviderSelection],
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
  current_account~ : @authorization.AdmittedAccountConfiguration? = None,
  terminal_storage~ : (
    () -> Result[
      ClientSavedSubmissionSnapshot,
      ClientEffectResolutionOriginalIssue,
    ],
    (Int64, Int64) -> Bool,
  ),
) -> Result[ClientModelResumeTransition, ClientEffectResolutionOriginalIssue] {
  let checkpoint = self.checkpoint
  guard self.current is Some((row, (run, policy, observation))) else {
    return Ok({ claim: ModelClaimCompleted, write: None, })
  }
  guard checkpoint.resume_intent_id is Some(intent_id) &&
    checkpoint.resume_intent is Some(intent) &&
    self.approval is Some(approval) &&
    approval.checkpoint_cid ==
    @checkpoint.model_invocation_grant_checkpoint_cid(grant) &&
    approval.verified_resolution_cid ==
    @checkpoint.model_invocation_grant_verified_resolution_cid(grant) &&
    @checkpoint.model_invocation_grant_current(grant, at) &&
    @values.timestamp_epoch_milliseconds(
      @checkpoint.model_invocation_grant_expires_at(grant),
    )
    is Some(grant_expires_ms) &&
    @values.timestamp_epoch_milliseconds(at) is Some(now_ms) else {
    return Err(InvalidOriginal)
  }
  let cancelled = run.cancellation_requested()
  let current = model_checkpoint_resume_binding(
    @publication.model_invocation_scope_execution_context(
      @checkpoint.model_invocation_grant_scope(grant),
    ),
    installed,
  )
  let stage = next => {
    encode_effect_checkpoint_on_run(run, policy, observation, next, Some(fund)).map(body => {
        effect_run_checkpoint_plan(row, body, [
          { namespace_name: "client_runs", row, },
        ])
      },
    )
  }
  let scope = @checkpoint.model_invocation_grant_scope(grant)
  let replay = model_provider_occurrence_replay(
    client_model_provider_selection(scope),
    providers,
  )
  let provider = replay.unwrap_or(ProviderUnavailable)
  let authority_current = match current_account {
    None => true
    Some(account) => {
      guard checkpoint.effect_authorization is Some(stored) else {
        return Err(InvalidOriginal)
      }
      authorize_model_activation(scope, stored, approval, account) is Ok(_)
    }
  }
  let action = @checkpoint.decide_resume_claim(
    intent,
    claimant,
    now_ms,
    lease_ms,
    checkpoint.binding,
    current,
  )
  let action = match action {
    Ok(@checkpoint.ClaimIntent(generation, _)) if model_resume_binding_refused(
        provider, authority_current,
      ) &&
      !cancelled => Ok(@checkpoint.ClaimInvalidated(generation))
    _ => action
  }
  match action {
    Ok(@checkpoint.ClaimBusy) => Ok({ claim: ModelClaimBusy, write: None, })
    Ok(@checkpoint.ClaimCompleted) =>
      Ok({ claim: ModelClaimCompleted, write: None, })
    Ok(@checkpoint.ClaimIntent(generation, lease_expires_ms)) => {
      if cancelled && !has_unresolved() {
        return Ok({ claim: ModelClaimNeedsObservation, write: None, })
      }
      guard checkpoint.state.status == @publication.Resuming else {
        return Err(InvalidOriginal)
      }
      let claim : @checkpoint.ResumeClaim = { claimant, generation, }
      let lease : ClientModelResumeLease = {
        claim,
        intent_id,
        lease_expires_ms,
        binding: checkpoint.binding,
        run_revision: row.revision + 1L,
        checkpoint_cid: checkpoint.artifact.checkpoint_cid,
        scope_cid: checkpoint.artifact.checkpoint.required_artifact_cid,
        resolution_cid: approval.resolution_cid,
        verified_resolution_cid: approval.verified_resolution_cid,
        grant_expires_ms,
      }
      let selected = match lease.select_claim(cancelled, providers) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      stage(
        effect_resume_claimed_checkpoint(
          checkpoint, claim, lease_expires_ms, false,
        ),
      ).map(write => { claim: selected, write: Some(write), })
    }
    Ok(@checkpoint.ClaimInvalidated(generation)) => {
      if cancelled || has_entered() {
        return Ok({ claim: ModelClaimNeedsObservation, write: None, })
      }
      guard checkpoint.state.status == @publication.Resuming else {
        return Err(InvalidOriginal)
      }
      let limits = client_checkpoint_journal_limits()
      @checkpoint.issue_revalidation_failed_run_state(
        checkpoint.state.run_id,
        at,
        checkpoint.declared_results,
        [],
        limits,
      )
      .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
      .map_err(issue => ClientEffectResolutionOriginalIssue::State(issue))
      .bind(state => {
        stage({
          ..checkpoint,
          state,
          updated_at: at,
          resume_intent: Some({
            state: @checkpoint.ResumeCompleted,
            generation,
            claimant,
            lease_expires_ms: now_ms + lease_ms,
          }),
        }).bind(write => {
          // This CAS closes the original pending approval without ever issuing
          // a resume lease. An expired/replaced claim cannot prove the same.
          if replay is Some(_) &&
            initial_model_pre_dispatch_refusal(
              intent,
              checkpoint.source_read_entered_generation,
              provider,
              authority_current,
              has_unresolved(),
            ) {
            let (read, fund_state) = terminal_storage
            read().bind(snapshot => {
              retain_model_resume_pre_dispatch_refusal(
                write,
                row,
                snapshot,
                state.wire,
                fund_state,
              )
            })
          } else {
            Ok(write)
          }
        })
      })
      .map(write => {
        claim: match provider {
          ProviderChanged => ModelClaimProviderInvalidated
          ProviderUnavailable => ModelClaimProviderUnavailable
          ProviderUnchanged => ModelClaimInvalidated
        },
        write: Some(write),
      })
    }
    Ok(@checkpoint.ClaimSettlement(_, _)) => Err(InvalidOriginal)
    Err(issue) => Err(Resume(issue))
  }
}

///|
fn retain_model_resume_pre_dispatch_refusal(
  write : ClientJournalPhysicalWritePlan,
  row : ClientJournalPhysicalRow,
  snapshot : ClientSavedSubmissionSnapshot,
  state_wire : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan, ClientEffectResolutionOriginalIssue] {
  guard snapshot.run is Some(selected) &&
    selected.key == row.key &&
    selected.revision == row.revision &&
    selected.body == row.body &&
    snapshot.inspection is Some(run) &&
    row.revision < 2147483647L else {
    return Err(InvalidOriginal)
  }
  guard client_saved_status_update_construction_capacity(snapshot, state_wire)
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding)
  }
  let revision = row.revision + 1L
  let control : @publication.RunControlFacts = {
    revision: revision.to_int(),
    cancellation_requested: false,
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: true,
    physical_close_confirmed: false,
  }
  prepare_client_run_state_update_body(
    snapshot,
    run.request,
    run.definition,
    None,
    state_wire,
    fund_submitted_row=Some(fund_saved_run_state_row(snapshot, fund)),
    control=Some(control),
  )
  .map_err(_ => ClientEffectResolutionOriginalIssue::InvalidOriginal)
  .bind(update => {
    guard update.revision != update.prior_revision else {
      return Err(InvalidOriginal)
    }
    let plan = client_run_state_storage_update_plan({
      update,
      run: row,
      run_revision: revision,
      owner: None,
    })
    guard write.mutations is [checkpoint] && plan.mutations is [_, terminal] else {
      return Err(InvalidOriginal)
    }
    Ok({ ..plan, mutations: [checkpoint, terminal], })
  })
}

///|
/// Load the original compiler material from an admitted Submission snapshot.
/// The caller still has to prove custody of a settled Model response.
pub fn[E] read_client_settled_model_preparation(
  snapshot : ClientSavedSubmissionSnapshot,
  result_policy_wire : String,
  retention_wire : String,
  custody_lost : E,
  fund : (Int64) -> Result[Unit, E],
) -> Result[ClientModelResumePreparationOriginal?, E] {
  guard snapshot.state_original is None &&
    client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) &&
    snapshot.task_materials is Some(materials_wire) else {
    return Ok(None)
  }
  fund(3L * retention_wire.length().to_int64()).bind(_ => {
    guard client_saved_run_policy_details(
        @utf8.encode(retention_wire),
        request,
        definition,
      )
      is Ok(details) else {
      return Err(custody_lost)
    }
    read_client_run_result_policy(result_policy_wire, fund, custody_lost).map(result_policy => {
      Some({
        definition,
        request,
        intent: snapshot.record.intent,
        materials_wire,
        effect: None,
        effect_retained_input: None,
        effect_packet_wire: None,
        result_policy,
        retention: Some(details.retention),
        project_source_selection: details.project_source_selection,
      })
    })
  })
}
