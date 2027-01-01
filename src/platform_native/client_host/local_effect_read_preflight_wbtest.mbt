///|
priv struct TargetReadTestOriginal {
  database : @sqlite.Database
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  allowed : @host.ClientEffectAllowedRun
  definition : @publication.PublicationContract
  before : NativeClientRunRecord
  reference : NativeClientSubmissionReference
  account : @authorization.AdmittedAccountConfiguration
  inventory : @host.ClientEffectReadInventory
  reviewer : @checkpoint.ReviewerAuthority
  created : String
  deadline : String
  seal : (Int32) -> @host.ClientEffectReadWaiting
  target : @host.ClientEffectReadWaiting
  persisted : @checkpoint.PersistedCheckpoint
}

///|
fn target_read_test_original(name : String) -> TargetReadTestOriginal raise {
  let (database, journal, authority, reference) = submitted_test_setup(name)
  let scope = "sha256:" + "a".repeat(64)
  let (intent, preparation, request, allowed, definition) = native_client_effect_fixture_input(
    reference, "original-effect-run",
  )
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  let issued = @host.issue_prepared_client_effect_normalization_materials(
    allowed,
    definition,
    @host.issue_prepared_client_effect_normalization(
      @host.client_effect_compilation_owner(allowed.compilation),
    ).unwrap(),
    request=Some(request),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let materials = @host.bind_prepared_client_effect_original_materials(
    allowed,
    definition,
    issued,
    request=Some(request),
  ).unwrap()
  let (packet, chunks) = prepare_effect_material_original_packet({
    intent_cid: preparation.intent_cid,
    materials_cid: @host.client_effect_normalization_materials_cid(materials).unwrap(),
    materials_wire: @host.client_effect_issued_normalization_materials_wire(
      issued,
    ),
    request_scope_cid: @host.client_request_scope_cid(request),
    run_definition_cid: @publication.publication_contract_identity(definition),
    submission_reference: reference.wire,
  }).unwrap()
  let prepared = @host.client_effect_compilation_owner(allowed.compilation)
  let observation = @host.capture_client_effect_run_observation_originals(
    prepared, allowed, definition,
  ).unwrap()
  let plan = capture_native_effect_run_plan_original(
    prepared, allowed, definition, observation,
  ).unwrap()
  let operations = standalone_journal_access(database)
  let accepted = journal
    .accept_original_submitted_run(
      authority,
      reference,
      preparation.intent_cid,
      request,
      definition,
      scope,
      true,
      request_observed_at=Some(1002.0),
      run_observation_originals=Some(observation),
      run_plan_original=Some(plan),
      effect_material_originals=Some(packet),
      effect_material_chunks=chunks,
      operations~,
    )
    .unwrap()
  let unclaimed = journal.retained(request).unwrap().unwrap()
  assert_false(unclaimed.dispatch_reserved)
  assert_false(unclaimed.physical_start_claimed)
  let admission = accepted.run_admission.unwrap()
  assert_eq(admission.revision, unclaimed.revision)
  let definition_cid = @publication.publication_contract_identity(definition)
  assert_eq(admission.run_definition_cid, definition_cid)
  let deadline = @host.prepare_client_request_lookup_deadline(
    reference.original,
    request,
    definition_cid,
    @values.epoch_milliseconds_timestamp(1002L).unwrap(),
    (_, _, _) => Ok(()),
  ).unwrap()
  let retained = database
    .read(deadline.target.namespace_name, deadline.target.key)
    .unwrap()
  assert_eq((retained.revision, retained.body), (0L, deadline.body))
  let authority_checks = Ref(0)
  assert_true(
    claim_native_client_retained_work_first_start_with_operations(
      journal,
      request,
      () => {
        authority_checks.val += 1
        if authority_checks.val == 1 {
          Ok(())
        } else {
          Err(AuthorizationDenied)
        }
      },
      NoPendingSourceInventory,
      operations~,
    )
    is Err(AuthorizationDenied),
  )
  let reserved = journal.retained(request).unwrap().unwrap()
  assert_eq(reserved.revision, unclaimed.revision + 1L)
  assert_true(reserved.dispatch_reserved)
  assert_false(reserved.physical_start_claimed)
  let start = claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => Ok(()),
    NoPendingSourceInventory,
    operations~,
  ).unwrap()
  let before = start
    .observe_original_claim(
      journal,
      request,
      () => Ok(()),
      reads=Some(operations.reads),
    )
    .unwrap()
  assert_eq(
    start.first_physical_start_revision(),
    Some(unclaimed.revision + 2L),
  )
  assert_eq(start.first_physical_start_revision(), Some(before.revision))
  let physical = database
    .read("client_runs", @host.client_request_scope_cid(request))
    .unwrap()
  assert_eq(physical.revision, before.revision)
  assert_eq(
    read_run_record(physical).unwrap().effect_material_originals,
    Some(packet),
  )
  let foreign = @host.prepare_client_original_effect_request_identity(
    prepared, scope, "another-request",
  ).unwrap()
  assert_true(
    start.observe_original_claim(journal, foreign, () => Ok(()))
    is Err(Journal(ForeignRun)),
  )
  assert_true(
    start.require_current(journal, request, () => false)
    is Err(AuthorizationDenied),
  )
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"review","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["metadata","row"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let inventory = @host.prepare_client_effect_read_inventory(
    request,
    preparation.intent_cid,
    "owner",
    allowed,
    definition,
    [
      {
        connection: "site",
        binding_cid: "sha256:" + "b".repeat(64),
        resources: ["metadata", "row"],
      },
    ],
  ).unwrap()
  let reviewer : @checkpoint.ReviewerAuthority = {
    reviewer_id: "reviewer",
    key_id: "key",
  }
  let created = "2026-10-10T00:00:00.000Z"
  let deadline = "2026-10-11T00:00:00.000Z"
  let seal = index => {
    inventory
    .review(index, account)
    .unwrap()
    .seal(account, reviewer, created, deadline)
    .unwrap()
  }
  let target = seal(0)
  let original = target.artifact
  let key = original.checkpoint_cid
  database
  .insert("test_checkpoint_artifacts", key, @utf8.encode(original.wire))
  .unwrap()
  |> ignore
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    original,
    @utf8.decode(database.read("test_checkpoint_artifacts", key).unwrap().body),
  ).unwrap()
  {
    database,
    journal,
    request,
    allowed,
    definition,
    before,
    reference,
    account,
    inventory,
    reviewer,
    created,
    deadline,
    seal,
    target,
    persisted,
  }
}

///|
/// Real journal transitions, with an explicit persisted artifact. Private
/// payload encryption and provider transport are separate Store boundaries.
test "a target preflight persists one original gate with the accepted Effect and no ledger" {
  let name = "client-checked-target-read"
  let {
    database,
    journal,
    request,
    allowed,
    definition,
    before,
    account,
    reviewer,
    created,
    deadline,
    seal,
    target,
    persisted,
    ..
  } = target_read_test_original(name)
  let original = target.artifact
  let calls = []
  let access = journal_test_operation_access(database, calls)
  let mut staged = 0
  let wait = (value, fail_review, current) => {
    journal.wait_effect_checkpoint_with_operations(
      request,
      allowed,
      persisted,
      before.revision,
      target.review.resume_binding(),
      [],
      "2026-10-10T00:00:30.000Z",
      () => current,
      operations=access,
      target=Some(value),
      stage_review=Some(() => {
        staged += 1
        if fail_review {
          Err(CustodyLost)
        } else {
          Ok(())
        }
      }),
      source_update=None,
    )
  }
  assert_true(wait(seal(1), false, true) is Err(Checkpoint(InvalidMaterial)))
  assert_true(wait(target, false, false) is Err(AuthorizationDenied))
  assert_eq(staged, 0)
  assert_true(wait(target, true, true) is Err(CustodyLost))
  assert_true(database.scan_after("client_effect_custody", "") is Err(NotFound))
  assert_true(
    database.scan_after("client_checkpoint_id_index", "") is Err(NotFound),
  )
  let waiting = wait(target, false, true).unwrap()
  assert_eq(staged, 2)
  assert_true(database.scan_after("client_effect_custody", "") is Err(NotFound))
  assert_eq(waiting.revision, before.revision + 1L)
  assert_true(waiting.checkpoint.unwrap().effect_ledger.is_empty())
  let (locator, pending) = @host.client_waiting_checkpoint_indexes(
    request,
    definition,
    original,
    waiting.revision,
    waiting.checkpoint.unwrap().updated_at,
  ).unwrap()
  assert_eq(
    database.read("client_checkpoint_id_index", locator.key).unwrap().body,
    locator.body,
  )
  assert_eq(
    database.read(pending.target.namespace_name, pending.target.key).unwrap().body,
    pending.body,
  )
  assert_true(wait(target, false, true) is Err(Checkpoint(StaleRevision)))
  assert_eq(staged, 2)
  database.close_checked().unwrap()
  let database = epoch_test_database(name)
  let journal = open_native_client_run_journal(database, 8).unwrap()
  guard journal.lookup(request, true)
    is Ok(Retained({ checkpoint: Some(saved), .. })) else {
    fail("missing original target read")
  }
  assert_eq(saved.artifact, original)
  assert_eq(saved.effect_authorization, Some(target.gate))
  assert_eq(saved.state.status, @publication.WaitingCheckpoint)
  assert_true(saved.effect_ledger.is_empty())
  assert_false(journal.claim_physical_start(request, true).unwrap())
  let subject = target.review
    .signing_subject(
      saved,
      reviewer,
      target.review.continuation(),
      target.review.wire,
    )
    .unwrap()
  guard subject
    is @credential.ReadAccessSigningSubject(
      prepared_invocation_cid~,
      read_scope_cid~,
      unit_definition_cid~,
    ) else {
    fail("missing read access scope")
  }
  let (proof, evidence, signature, resolution) = target_read_test_proofs(
    original, prepared_invocation_cid, reviewer, created, deadline,
  )
  let other = "sha256:" + "3".repeat(64)
  let scope : @credential.LocalSigningCredentialScope = {
    account_configuration_cid: account.configuration_cid(),
    account_id: account.account_id(),
    attempt_id: "approval/" + original.checkpoint_cid,
    authority_scope_cid: @host.client_request_authority_scope_cid(request),
    checkpoint_cid: original.checkpoint_cid,
    checkpoint_id: original.checkpoint.checkpoint_id,
    checkpoint_kind: @checkpoint.ReadAccess,
    host_adoption_cid: other,
    key_configuration_cid: other,
    key_generation_cid: other,
    key_id: reviewer.key_id,
    key_public_key_cid: other,
    preimage: proof.preimage(),
    principal: reviewer.reviewer_id,
    request_cid: @host.client_request_intent_cid(request),
    request_scope_cid: @host.client_request_scope_cid(request),
    run_definition_cid: original.checkpoint.run_definition_cid(),
    submission_scope_cid: @host.client_request_caller_id(request),
    subject,
    purpose: @credential.ReviewerProof,
  }
  assert_true(registered_signing_scope_supported(scope))
  assert_false(
    registered_signing_scope_supported({
      ..scope,
      purpose: @credential.HostAttestation,
    }),
  )
  assert_false(
    registered_signing_scope_supported({
      ..scope,
      checkpoint_kind: @checkpoint.EffectSet,
    }),
  )
  assert_false(
    registered_signing_scope_supported({
      ..scope,
      checkpoint_kind: @checkpoint.RunScope,
    }),
  )
  let effect : @credential.LocalSigningCredentialScope = {
    ..scope,
    checkpoint_kind: @checkpoint.EffectSet,
    subject: @credential.RunInvocationSigningSubject(
      run_invocation_cid=other,
      unit_definition_cid~,
    ),
  }
  assert_true(registered_signing_scope_supported(effect))
  assert_false(
    registered_signing_scope_supported({
      ..effect,
      checkpoint_kind: @checkpoint.ReadAccess,
    }),
  )
  assert_true(invocation_proof_matches_original(scope, proof))
  assert_eq(
    resolution.approval_proof_materials(
      evidence,
      scope.authority_scope_cid,
      preflight_scope=Some(read_scope_cid),
    ),
    Ok((reviewer.key_id, proof.preimage(), signature)),
  )
  for mismatch in [None, Some(other), Some(prepared_invocation_cid)] {
    assert_true(
      resolution.approval_proof_materials(
        evidence,
        scope.authority_scope_cid,
        preflight_scope=mismatch,
      )
      is Err(_),
    )
  }
  assert_true(
    checkpoint_replay_scope_matches(
      scope,
      original,
      subject,
      @credential.ReviewerProof,
    ),
  )
  for
    changed in [
      @credential.ReadAccessSigningSubject(
        prepared_invocation_cid=other,
        read_scope_cid~,
        unit_definition_cid~,
      ),
      @credential.ReadAccessSigningSubject(
        prepared_invocation_cid~,
        read_scope_cid=other,
        unit_definition_cid~,
      ),
      @credential.ReadAccessSigningSubject(
        prepared_invocation_cid~,
        read_scope_cid~,
        unit_definition_cid=other,
      ),
      @credential.RunScopeSigningSubject(
        prepare_attempt_id="elsewhere",
        prepared_invocation_cid~,
      ),
    ] {
    assert_false(
      checkpoint_replay_scope_matches(
        { ..scope, subject: changed, },
        original,
        subject,
        @credential.ReviewerProof,
      ),
    )
  }
  for
    changed in [
      { ..scope, checkpoint_id: seal(1).artifact.checkpoint.checkpoint_id, },
      { ..scope, checkpoint_cid: seal(1).artifact.checkpoint_cid, },
      { ..scope, run_definition_cid: Some(other), },
      { ..scope, run_definition_cid: None, },
      { ..scope, purpose: @credential.HostAttestation, },
    ] {
    assert_false(invocation_proof_matches_original(changed, proof))
    assert_false(
      checkpoint_replay_scope_matches(
        changed,
        original,
        subject,
        @credential.ReviewerProof,
      ),
    )
  }
  database.close_checked().unwrap()
}

///|
test "a submitted Mapping can reach read preflight without exposing delegated Check metadata" {
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[
    #|{"entry_id":"a","outcome":"allow","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["open"]},"operation":{"any_of":["read"]},"exclusions":[]},
    #|{"entry_id":"b","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["direct","held","hidden","missing"]},"operation":{"any_of":["read"]},"exclusions":[]},
    #|{"entry_id":"c","outcome":"allow","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["blocked","direct","no-read"]},"operation":{"any_of":["effect"]},"exclusions":[]},
    #|{"entry_id":"d","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["held"]},"operation":{"any_of":["effect"]},"exclusions":[]},
    #|{"entry_id":"e","outcome":"deny","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["hidden"]},"operation":{"any_of":["effect"]},"exclusions":[]},
    #|{"entry_id":"f","outcome":"deny","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["blocked"]},"operation":{"any_of":["read"]},"exclusions":[]}
    #|]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let memo = Some(@authorization.AccountDecisionMemo::new(account))
  let check = original_read_resource_visibility(memo, "owner")
  let submit = original_read_resource_visibility(
    memo,
    "owner",
    preparing_effect=true,
  )
  for target in ["open", "held", "direct"] {
    assert_true(submit("site", target))
    assert_eq(check("site", target), target == "open")
    assert_false(submit("other", target))
  }
  for target in ["hidden", "no-read", "missing", "blocked", "unknown"] {
    assert_false(submit("site", target))
    assert_false(check("site", target))
  }
  assert_false(
    original_read_resource_visibility(memo, "other", preparing_effect=true)(
      "site", "held",
    ),
  )
  assert_false(
    original_read_resource_visibility(None, "owner", preparing_effect=true)(
      "site", "held",
    ),
  )
}

///|
fn target_read_test_proofs(
  original : @checkpoint.SealedCheckpoint,
  prepared_invocation_cid : String,
  reviewer : @checkpoint.ReviewerAuthority,
  created : String,
  deadline : String,
) -> (
  @checkpoint.PreparedInvocationApprovalProof,
  String,
  String,
  @checkpoint.PreparedResolutionProof,
) raise {
  let limits = native_checkpoint_limits()
  let writer = @encode.writer(
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  emit_invocation_scope_approval(
    writer,
    original,
    prepared_invocation_cid,
    reviewer.reviewer_id,
    created,
    deadline,
  )
  let proof = @checkpoint.prepare_preflight_approval_proof(
    original,
    prepared_invocation_cid,
    @encode.finish(writer),
    limits,
  ).unwrap()
  // The second signature may consume only the preceding signed evidence
  // for this scope. The dummy bytes check framing, not authentication.
  let signature = "A".repeat(86) + "=="
  let (evidence, evidence_cid) = @checkpoint.seal_prepared_invocation_approval_proof(
    proof,
    reviewer.key_id,
    signature,
  ).unwrap()
  let answer = @encode.writer(
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  emit_saved_effect_resolution(
    answer,
    original,
    reviewer.reviewer_id,
    "approved",
    created,
    approval_evidence_cid=Some(evidence_cid),
  )
  let resolution = @checkpoint.prepare_resolution_proof(
    original,
    @encode.finish(answer),
    limits,
  ).unwrap()
  (proof, evidence, signature, resolution)
}

///|
async test "immediate target decisions are requested again at application and follow the live Account" {
  let fixture = target_read_test_original("target-read-immediate-decision")
  let { database, request, inventory, reviewer, created, account, .. } = fixture
  let target = inventory.review(0, account).unwrap()
  let other = inventory.review(1, account).unwrap()
  let authority = reviewer.reviewer_id
  let revoked = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"review","outcome":"deny","principal":{"any_of":["owner"]},"connection":{"any_of":["site"]},"resource":{"any_of":["metadata","row"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let live = Ref(account)
  let phase = Ref("permit")
  let decisions = []
  let owner : NativeLocalSourceDecision = {
    principal: "owner",
    connection: "site",
    scope: @host.client_request_authority_scope_cid(request),
    current_account: () => Some(live.val),
    answer: decision => {
      decisions.push(decision.subject().subject_cid)
      let binding : @authorization.AnswerBinding = {
        subject: decision.subject(),
        authority,
      }
      match phase.val {
        "reject" => @authorization.Reject(binding)
        "defer" => @authorization.Defer(binding.subject)
        "wrong" => @authorization.Permit(binding, ["effect_scope_approved"])
        _ => {
          if phase.val == "change" {
            live.val = revoked
          }
          @authorization.Permit(binding, ["invocation_scope_approved"])
        }
      }
    },
  }
  let answer = async fn(owner : NativeLocalSourceDecision, target) noraise {
    owner.decide_target_read(request, target, account, authority, () => true, async fn(
      ask,
    ) noraise {
      Ok(ask())
    }) catch {
      _ => None
    }
  }
  let initial = answer(owner, target).unwrap()
  let held : NativeLocalEffectReadPermits = {
    request,
    inventory,
    authority,
    permits: [initial],
    clock: () => created,
  }
  assert_true(held.permits_target(account, target.tuple))
  assert_false(held.permits_target(account, other.tuple))
  assert_false(
    held.permits_target(account, { ..target.tuple, operation: "effect", }),
  )
  let mut observations = 0
  let apply = async fn() noraise {
    guard answer(owner, target) is Some(current) else { return }
    let fresh = { ..held, permits: [current], }
    if fresh.permits_target(account, target.tuple) {
      observations += 1
    }
  }
  for scenario in ["reject", "defer", "wrong", "change"] {
    phase.val = scenario
    apply()
    assert_eq(observations, 0)
  }
  assert_false(held.permits_target(account, target.tuple))
  assert_false(held.permits_target(revoked, target.tuple))
  let count = decisions.length()
  phase.val = "permit"
  apply()
  assert_eq(decisions.length(), count)
  assert_eq(observations, 0)
  live.val = account
  apply()
  assert_eq(decisions.length(), count + 1)
  assert_eq(observations, 1)
  assert_true(decisions.all(cid => cid == target.scope_cid))
  // The last target is still readable when the earlier permit is lost.
  let independent = { ..owner, current_account: () => Some(account), }
  let last = answer(independent, other).unwrap()
  let both = { ..held, permits: [initial, last], }
  assert_true(both.current_for_set(request, account, Some(authority)))
  assert_false(both.current_for_set(request, account, Some("different")))
  assert_false(both.current_for_set(request, revoked, Some(authority)))
  live.val = revoked
  assert_true(both.permits_target(account, other.tuple))
  assert_false(both.current_for_set(request, account, Some(authority)))
  assert_true(database.scan_after("client_effect_custody", "") is Err(NotFound))
  database.close_checked().unwrap()
}
