///|
// This is the stored approval projection consumed by the common resume fence.
// Signature verification and the physical transaction are Native tests.
fn source_resume_projection() -> (
  ClientCheckpointJournalRecord,
  @checkpoint.ResumedApproval,
  Int64,
) raise {
  let (base, _) = checkpoint_journal_test_original()
  let limits = client_checkpoint_journal_limits()
  let start = @values.timestamp_epoch_milliseconds(base.updated_at).unwrap()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..base.artifact.checkpoint,
      checkpoint_id: @checkpoint.effect_source_read_checkpoint_id(
        base.state.run_id,
        base.artifact.checkpoint.required_artifact_cid,
      ).unwrap(),
      phase: Preflight,
      kind: ReadAccess,
      requirements: [InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let expires = @values.epoch_milliseconds_timestamp(start + 75000L).unwrap()
  let (verified, approval) = preflight_resume_test_approval(
    artifact,
    "read_access",
    artifact.checkpoint.required_artifact_cid,
    expires,
    limits,
  )
  let state = @checkpoint.admit_run_state_wire(
    @checkpoint.issue_lifecycle_run_state(
      base.state.run_id,
      Resuming,
      base.updated_at,
      base.declared_results,
      limits,
    ).unwrap(),
    limits,
  ).unwrap()
  let checkpoint = {
    ..base,
    artifact,
    state,
    effect_authorization: Some({
      authorities: [{ key_id: "source-key", reviewer_id: "reviewer", }],
      decision_subject_cid: artifact.checkpoint.required_artifact_cid,
      requested_claims: [InvocationScopeApproved],
      configuration_cid: None,
    }),
    resolution_cid: Some(approval.resolution_cid),
    verified_wire: Some(verified),
    resume_intent_id: Some("sha256:" + "6".repeat(64)),
    resume_intent: Some({
      state: ResumeClaimed,
      claimant: "source-host",
      generation: 3L,
      lease_expires_ms: start + 60000L,
    }),
  }
  (checkpoint, approval, start)
}

///|
test "Source resume rechecks the retained decision and guards entry on the same uncancelled claim" {
  let (checkpoint, approval, start) = source_resume_projection()
  let intent_id = checkpoint.resume_intent_id.unwrap()
  let claim : @checkpoint.ResumeClaim = {
    claimant: "source-host",
    generation: 3L,
  }
  let binding = checkpoint.binding
  fn opened(
    record : ClientCheckpointJournalRecord,
    cancelled : Bool,
  ) -> ClientEffectClosedOriginal {
    let run = {
      ..journal_encoding_original(),
      dispatch_reserved: true,
      physical_start_claimed: true,
      source_progress: Some("[]"),
      cancellation_head: if cancelled {
        Some(cancellation_journal_head_fixture)
      } else {
        None
      },
      checkpoint: Some(client_checkpoint_journal_row_body(record).unwrap()),
    }
    let before = inventory_row(
      client_request_scope_cid(run.request),
      client_run_journal_row_body(run).unwrap(),
      revision=7L,
    )
    {
      request: run.request,
      current: Some((before, (run, None, None))),
      checkpoint: record,
      companion: false,
      approval: Some(approval),
    }
  }
  let original = opened(checkpoint, false)
  for now in [start, start + 1L, start + 59999L] {
    let admitted = original
      .admit_resume(intent_id, claim, binding, now)
      .unwrap()
    assert_true(physical_equal(admitted.approval, approval))
    assert_eq(admitted.checkpoint, checkpoint.artifact)
    assert_eq(admitted.claim, claim)
    assert_eq(
      admitted.admitted_at,
      @values.epoch_milliseconds_timestamp(now).unwrap(),
    )
  }
  let entry = checkpoint
    .enter_approved_read(intent_id, claim, binding, approval, start + 59999L)
    .unwrap()
  assert_eq(entry.source_read_entered_generation, Some(3L))
  let (_, foreign_approval) = preflight_resume_test_approval(
    checkpoint.artifact,
    "read_access",
    "sha256:" + "c".repeat(64),
    approval.expires_at.unwrap(),
    client_checkpoint_journal_limits(),
  )
  assert_true(
    checkpoint.enter_approved_read(
      intent_id, claim, binding, foreign_approval, start,
    )
    is None,
  )
  assert_eq(
    client_checkpoint_journal_row_body(entry),
    client_checkpoint_journal_row_body({
      ..checkpoint,
      source_read_entered_generation: Some(3L),
    }),
  )
  assert_true(
    entry.enter_approved_read(
      intent_id,
      claim,
      binding,
      approval,
      start + 59999L,
    )
    is None,
  )
  let foreign = {
    ..binding,
    environment_binding_cid: "sha256:" + "e".repeat(64),
  }
  for
    (current, who, scope, now) in [
      (opened(checkpoint, true), claim, binding, start),
      (original, { ..claim, claimant: "other-host", }, binding, start),
      (original, { ..claim, generation: 4L, }, binding, start),
      (original, claim, foreign, start),
      (original, claim, binding, start + 60000L),
    ] {
    assert_true(
      current.admit_resume(intent_id, who, scope, now) is Err(ResumeClaimStale),
    )
  }
  let extended = opened(
    {
      ..checkpoint,
      resume_intent: Some({
        ..checkpoint.resume_intent.unwrap(),
        lease_expires_ms: start + 90000L,
      }),
    },
    false,
  )
  assert_true(
    extended.admit_resume(intent_id, claim, binding, start + 74999L) is Ok(_),
  )
  assert_true(
    extended.admit_resume(intent_id, claim, binding, start + 75000L)
    is Err(ResumeApprovalExpired),
  )
  assert_true(
    extended.checkpoint.enter_approved_read(
      intent_id,
      claim,
      binding,
      approval,
      start + 75000L,
    )
    is None,
  )
}

///|
test "Source Review authenticates the existing scope and its framed question" {
  let (allowed, definition, original) = checkpoint_binding_fixture()
  let request = prepare_client_original_effect_request_identity(
    allowed.compilation.owner,
    "sha256:" + "a".repeat(64),
    "source-review",
  ).unwrap()
  let unit_id = client_effect_compilation_unit_id(allowed.compilation) +
    "-source-1"
  let definition_cid = @publication.publication_contract_identity(definition)
  let context = client_request_authority_scope_cid(request)
  let configuration = "sha256:" + "d".repeat(64)
  let limits = client_checkpoint_journal_limits()
  let scope : Json = {
    "version": "actql-effect-source-read-scope/0.1",
    "run_definition_cid": definition_cid,
    "unit_id": unit_id,
    "authority_scope_cid": context,
    "principal_id": "owner",
    "occurrence": {
      "stage": 1,
      "input": 0,
      "task": 1,
      "checkedSource": { "sourceRef": "connector://fixture/right/rows#all" },
      "readTuple": {
        "connection": "local-database",
        "resource": "/fixture/right.db",
        "operation": "read",
      },
    },
  }
  let scope_cid = client_effect_read_cid(scope).unwrap()
  let body = client_effect_read_value({
    "scope": scope,
    "configuration_cid": configuration,
    "context_cid": context,
  }).unwrap()
  let wire = @canonical.stringify_value(
    body,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..original,
      checkpoint_id: @checkpoint.effect_source_read_checkpoint_id(
        "original-run", scope_cid,
      ).unwrap(),
      subject: @checkpoint.RunUnit(
        run_id="original-run",
        unit_id~,
        run_definition_cid=definition_cid,
      ),
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ReadAccess,
      required_artifact_cid: scope_cid,
      review_projection_cid: "sha256:" + @sha.text_hex(wire).unwrap(),
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let gate : ClientEffectCheckpointAuthorization = {
    authorities: [{ reviewer_id: "reviewer", key_id: "review-key", }],
    configuration_cid: Some(configuration),
    decision_subject_cid: scope_cid,
    requested_claims: [@checkpoint.InvocationScopeApproved],
  }
  assert_true(
    admit_client_effect_source_read_scope(request, artifact, gate, wire, limits)
    is Some({ ordinal: 1, .. }),
  )
  assert_true(
    admit_client_effect_source_read_scope(
      request,
      artifact,
      gate,
      wire + " ",
      limits,
    )
    is None,
  )
  assert_true(
    admit_client_effect_source_read_scope(
      request,
      artifact,
      { ..gate, configuration_cid: Some("sha256:" + "e".repeat(64)), },
      wire,
      limits,
    )
    is None,
  )
  let other = prepare_client_original_effect_request_identity(
    allowed.compilation.owner,
    "sha256:" + "b".repeat(64),
    "source-review",
  ).unwrap()
  assert_true(
    admit_client_effect_source_read_scope(other, artifact, gate, wire, limits)
    is None,
  )
}

///|
test "A signed read scope grants only the original Effect Source acquisition" {
  let (compiled, _, _, request, foreign) = bound_effect_source_fixture()
  let context = client_request_authority_scope_cid(request)
  let allowed = issue_client_effect_allowed_run(
    compiled,
    context,
    "sha256:" + "b".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "scope", "source-request-run", "2026-10-09T00:00:00.000Z", "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let occurrences = select_client_effect_direct_acquisition_occurrences(
    compiled.owner,
    1000000,
  ).unwrap()
  let decisions = test_bound_source_receivers(occurrences, _ => None)
  let selected = client_direct_acquisition_occurrence_subject(occurrences, 0).unwrap()
  let facts = @planning.selected_source_evidence_facts(selected.source).unwrap()
  let tuple : @authorization.AccessTuple = {
    principal: "operator",
    connection: "cli",
    resource: facts.source_ref,
    operation: "read",
  }
  let physical = {
    ..tuple,
    connection: "local-database",
    resource: "/fixture/main.db",
  }
  let binding : Json = {
    "database": "/fixture/main.db",
    "schema": "main",
    "table": "records",
  }
  let source : ClientSourceAcquisitionOriginal = {
    coordinates: [0, 0, 0],
    source_ref: facts.source_ref,
    source_contract_cid: facts.source_contract_cid,
    carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
    source_data_policy_cid: facts.source_data_policy_cid,
    data_classification: facts.data_classification,
    source_view_contract_cid: facts.source_view_contract_cid,
    whole_input: false,
    selection_cids: [
      "sha256:" + "2".repeat(64),
      "sha256:" + "3".repeat(64),
      "sha256:" + "4".repeat(64),
    ],
    read_tuple_cid: client_source_acquisition_read_tuple_cid(physical).unwrap(),
    physical_binding_cid: client_effect_read_cid(binding).unwrap(),
    connector_id: "fixture-db",
    connector_registration: "main",
    connector_revision: "fixture/1",
    binding_cid: "sha256:" + "5".repeat(64),
  }
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"acquisition","outcome":"delegate","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/main/r#v"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let configuration = account.configuration_cid()
  let occurrence = prepare_client_effect_source_read_occurrence(
    request,
    allowed,
    definition,
    occurrences,
    decisions.direct(0).unwrap(),
    0,
    source,
    physical,
    binding,
    Json::null(),
    tuple,
  ).unwrap()
  let submission_cid = "sha256:" + "6".repeat(64)
  let progress = saved_source_progress_for_review({
    positions: Map([(occurrence.address, UnopenedSource)]),
  })
  let saved_prefix = issue_client_effect_source_read_continuation(
    occurrence,
    submission_cid,
    progress,
    None,
  ).unwrap()
  let continuation = saved_prefix.wire
  let review = occurrence.review(configuration, saved_prefix).unwrap()
  assert_true(
    prepare_client_effect_source_read_occurrence(
      request,
      allowed,
      definition,
      occurrences,
      decisions.direct(0).unwrap(),
      0,
      source,
      { ..physical, resource: "/fixture/another.db", },
      binding,
      Json::null(),
      tuple,
    )
    is Err(InvalidMaterial),
  )
  let reviewer : @checkpoint.ReviewerAuthority = {
    reviewer_id: "operator",
    key_id: "fixture-reviewer",
  }
  let created = "2026-10-09T01:00:00.000Z"
  let expires = "2026-10-09T02:00:00.000Z"
  let waiting = review.seal(account, reviewer, created, expires).unwrap()
  assert_true(
    restore_client_effect_source_read_continuation(
      ordinal => if ordinal == 0 { Some(occurrence) } else { None },
      submission_cid,
      progress,
      waiting.artifact,
      continuation,
    )
    is Ok(_),
  )
  assert_true(
    restore_client_effect_source_read_continuation(
      _ => Some(occurrence),
      "sha256:" + "7".repeat(64),
      progress,
      waiting.artifact,
      continuation,
    )
    is Err(InvalidMaterial),
  )
  let limits = client_checkpoint_journal_limits()
  let (record, _) = stage_client_waiting_checkpoint_record(
    definition,
    waiting.artifact,
    ["published"],
    [],
    review.resume_binding(),
    created,
    limits,
    effect_authorization=Some(waiting.gate),
  ).unwrap()
  let materials : ClientEffectRunMaterials = {
    normalization: None,
    original_materials_cid: None,
    prepared: compiled.owner,
    compilation: compiled,
    allowed,
    run_definition: definition,
    request: Some(request),
  }
  let signing_only = restore_client_effect_source_signing_review(
    request,
    materials,
    record,
    continuation,
    review.wire,
    supplied => {
      if supplied.source_ref == tuple.resource &&
        supplied.physical_connection == physical.connection &&
        supplied.physical_resource == physical.resource &&
        supplied.binding_cid == source.binding_cid {
        Some(tuple)
      } else {
        None
      }
    },
  ).unwrap()
  assert_true(
    restore_client_effect_source_signing_review(
      request,
      materials,
      record,
      continuation,
      review.wire,
      _ => None,
    )
    is Err(InvalidMaterial),
  )
  let subject = review
    .signing_subject(record, reviewer, continuation, review.wire)
    .unwrap()
  guard subject
    is ReadAccessSigningSubject(prepared_invocation_cid~, read_scope_cid~, ..) else {
    fail("Source Review did not select the existing signing purpose")
  }
  assert_eq(read_scope_cid, review.scope_cid)
  let decision = review.decision(account, reviewer.reviewer_id).unwrap()
  let immediate = @authorization.admit_host_answer(
    decision,
    Permit({ subject: decision.subject(), authority: reviewer.reviewer_id, }, [
      "invocation_scope_approved",
    ]),
  ).unwrap()
  assert_true(
    review.authorize(account, reviewer.reviewer_id, immediate)
    is Err(AuthorizationDenied),
  )
  let (answer, _, _, _) = checked_preflight_answer(
    waiting.artifact,
    prepared_invocation_cid,
    review.context_cid,
    configuration,
    reviewer,
    true,
    review.scope_cid,
  )
  guard record.prepare_verified_answer(
      answer,
      created,
      limits,
      check_commit_deadline=true,
      cancellation_requested=false,
    )
    is Ok(WriteCheckpointAnswer(saved)) else {
    fail("the original Source answer did not enter the journal")
  }
  let restored = decode_client_checkpoint_journal_row(
    client_checkpoint_journal_row_body(saved).unwrap(),
    definition,
    limits,
  ).unwrap()
  assert_true(
    signing_only.check_committed_answer(account, reviewer, restored, created)
    is Ok(_),
  )
  let (approval, _) = review
    .check_committed_action(account, reviewer, restored, created)
    .unwrap()
  let disclosed = ClosedEffect({
    request,
    current: None,
    checkpoint: restored,
    companion: false,
    approval: Some(approval),
  })
  let admission = client_standard_effect_computation_limits().effects
  let reader : @checkpoint.WireLimits = {
    max_wire_bytes: @utf8.encode(review.wire).length(),
    max_nodes: admission.max_admission_nodes,
    max_depth: admission.max_admission_depth,
  }
  let checkpoint_cid = waiting.artifact.checkpoint_cid
  assert_eq(
    disclosed.confirm_review_original(checkpoint_cid, review.wire, reader),
    Ok(waiting.artifact.checkpoint.review_projection_cid),
  )
  for
    restriction in [
      { ..reader, max_wire_bytes: reader.max_wire_bytes - 1, },
      { ..reader, max_nodes: 1, },
      { ..reader, max_depth: 1, },
    ] {
    assert_true(
      disclosed.confirm_review_original(
        checkpoint_cid,
        review.wire,
        restriction,
      )
      is Err(InvalidMaterial),
    )
  }
  assert_true(
    disclosed.confirm_review_original(checkpoint_cid, review.wire + " ", {
      ..reader,
      max_wire_bytes: reader.max_wire_bytes + 1,
    })
    is Err(InvalidMaterial),
  )
  assert_true(
    signing_only.restore_permit(account, reviewer, restored, created)
    is Err(InvalidMaterial),
  )
  let permit = review
    .restore_permit(account, reviewer, restored, created)
    .unwrap()
  assert_true(permit.current_for_source(occurrence, account, tuple, created))
  for
    changed in [
      { ..occurrence, request: foreign, },
      { ..occurrence, ordinal: 1, },
      { ..occurrence, account_tuple: physical, },
    ] {
    assert_false(permit.current_for_source(changed, account, tuple, created))
  }
  assert_false(permit.current_for_source(occurrence, account, tuple, expires))
  let expected : ClientRunSourceReadApproval = {
    checkpoint_id: waiting.artifact.checkpoint.checkpoint_id,
    checkpoint_cid: waiting.artifact.checkpoint_cid,
  }
  guard disclosed is ClosedEffect(archive) else {
    fail("expected the original closed Source approval")
  }
  let archived_review = occurrence
    .restore_parked_review(
      expected,
      materials,
      archive,
      continuation,
      review.wire,
    )
    .unwrap()
  let archived_permit = archived_review
    .restore_permit(account, reviewer, restored, created)
    .unwrap()
  assert_true(
    archived_permit.current_for_parked_source(account, tuple, created),
  )
  assert_false(
    archived_permit.current_for_parked_source(account, physical, created),
  )
  assert_false(
    archived_permit.current_for_parked_source(account, tuple, expires),
  )
  let revoked = @authorization.admit_account_configuration_json(
    wire.replace(old="delegate", new="deny"),
  ).unwrap()
  assert_false(
    archived_permit.current_for_parked_source(revoked, tuple, created),
  )
  assert_true(
    occurrence.restore_parked_review(
      { ..expected, checkpoint_cid: "sha256:" + "f".repeat(64), },
      materials,
      archive,
      continuation,
      review.wire,
    )
    is Err(InvalidMaterial),
  )
}

///|
test "A mixed acquisition prefix resumes only the same held Whole and pending Query" {
  let (compiled, allowed, definition) = effect_mixed_three_fixture()
  let prepared = compiled.owner
  let request = prepare_client_original_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "mixed-source-review",
  ).unwrap()
  let occurrences = select_client_effect_direct_acquisition_occurrences(
    prepared,
    client_standard_effect_computation_limits().effects.max_work,
  ).unwrap()
  let decisions = test_bound_source_receivers(occurrences, _ => None)
  assert_eq(client_direct_acquisition_occurrence_count(occurrences), 3)
  let prepared_scopes = []
  for index in 0..<3 {
    let (stage, input, task) = client_direct_acquisition_occurrence_at(
      occurrences, index,
    ).unwrap()
    let selected = client_direct_acquisition_occurrence_subject(
      occurrences, index,
    ).unwrap()
    let facts = @planning.selected_source_evidence_facts(selected.source).unwrap()
    let whole = client_direct_acquisition_binding_at(occurrences, index)
      is Some(SupplyPort(_, _))
    let physical : Json = { "resource": Json(facts.source_ref) }
    let tuple : @authorization.AccessTuple = {
      principal: "operator",
      connection: "cli",
      resource: facts.source_ref,
      operation: "read",
    }
    let original : ClientSourceAcquisitionOriginal = {
      coordinates: [stage, input, task],
      source_ref: facts.source_ref,
      source_contract_cid: facts.source_contract_cid,
      carrier_schema_contract_cid: facts.carrier_schema_contract_cid,
      source_data_policy_cid: facts.source_data_policy_cid,
      data_classification: facts.data_classification,
      source_view_contract_cid: facts.source_view_contract_cid,
      whole_input: whole,
      selection_cids: if whole {
        ["sha256:" + "1".repeat(64), "sha256:" + "2".repeat(64)]
      } else {
        [
          "sha256:" + "1".repeat(64),
          "sha256:" + "2".repeat(64),
          "sha256:" + "3".repeat(64),
        ]
      },
      read_tuple_cid: client_source_acquisition_read_tuple_cid(tuple).unwrap(),
      physical_binding_cid: client_effect_read_cid(physical).unwrap(),
      connector_id: "fixture",
      connector_registration: "installed",
      connector_revision: "fixture/1",
      binding_cid: "sha256:" + "9".repeat(64),
    }
    prepared_scopes.push(
      prepare_client_effect_source_read_occurrence(
        request,
        allowed,
        definition,
        occurrences,
        decisions.direct(index).unwrap(),
        index,
        original,
        tuple,
        physical,
        {
          "transportLimits": { "maxRows": 8 },
          "acquisitionPlanning": Json::null(),
        },
        tuple,
      ).unwrap(),
    )
  }
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"acquisition","outcome":"delegate","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["connector://crm/main/r#v","connector://crm/right/r#v","fixture-target"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let prior = "sha256:" + "6".repeat(64)
  let submission = "sha256:" + "7".repeat(64)
  let interval = ("2026-11-12T01:00:00.000Z", "2026-11-12T01:00:01.000Z")
  let first_address = prepared_scopes[0].address
  let waiting_address = prepared_scopes[1].address
  let repeated_address = prepared_scopes[2].address
  let unopened = saved_source_progress_for_review({
    positions: Map(
      prepared_scopes.map(scope => (scope.address, UnopenedSource)),
    ),
  })
  let entered = unopened.inventory.start(first_address, 7L).unwrap()
  let received = saved_source_progress_for_review(
    entered.receive(first_address, 7L, Some(prior), 8L).unwrap(),
  )
  assert_true(
    issue_client_effect_source_read_continuation(
      prepared_scopes[0],
      submission,
      received,
      Some(interval),
    )
    is Err(InvalidMaterial),
  )
  let continuation = issue_client_effect_source_read_continuation(
    prepared_scopes[1],
    submission,
    received,
    Some(interval),
  ).unwrap()
  let review = prepared_scopes[1]
    .review(account.configuration_cid(), continuation)
    .unwrap()
  let waiting = review
    .seal(
      account,
      { reviewer_id: "operator", key_id: "fixture-reviewer", },
      interval.1,
      "2026-11-12T02:00:00.000Z",
    )
    .unwrap()
  let restored = restore_client_effect_source_read_continuation(
    ordinal => prepared_scopes.get(ordinal),
    submission,
    received,
    waiting.artifact,
    continuation.wire,
  ).unwrap()
  assert_eq(restored.interval, Some(interval))
  assert_eq(restored.active.source_ref(), "connector://crm/right/r#v")
  assert_true(restored.matches_source_progress(received.inventory))
  assert_false(restored.matches_source_progress(unopened.inventory))
  assert_false(restored.matches_source_progress(entered))
  let foreign = saved_source_progress_for_review(
    entered.receive(first_address, 7L, Some(submission), 8L).unwrap(),
  )
  assert_false(restored.matches_source_progress(foreign.inventory))
  assert_false(
    restored.matches_source_progress(
      received.inventory.start(waiting_address, 9L).unwrap(),
    ),
  )
  assert_true(
    prepared_scopes[0].review(account.configuration_cid(), restored)
    is Err(InvalidMaterial),
  )
  let changed = prepared_scopes.copy()
  changed[1] = { ..changed[1], descriptor: { "physicalBinding": "different" }, }
  assert_true(
    restore_client_effect_source_read_continuation(
      ordinal => changed.get(ordinal),
      submission,
      received,
      waiting.artifact,
      continuation.wire,
    )
    is Err(InvalidMaterial),
  )
  assert_true(
    restore_client_effect_source_read_continuation(
      ordinal => prepared_scopes.get(ordinal),
      submission,
      foreign,
      waiting.artifact,
      continuation.wire,
    )
    is Err(InvalidMaterial),
  )
  // Ordered task readiness can leave an earlier ordinal unopened.
  let later_received = saved_source_progress_for_review(
    unopened.inventory
    .start(repeated_address, 11L)
    .unwrap()
    .receive(repeated_address, 11L, Some(prior), 12L)
    .unwrap(),
  )
  let sparse = issue_client_effect_source_read_continuation(
    prepared_scopes[1],
    submission,
    later_received,
    Some(interval),
  ).unwrap()
  let sparse_wait = prepared_scopes[1]
    .review(account.configuration_cid(), sparse)
    .unwrap()
    .seal(
      account,
      { reviewer_id: "operator", key_id: "fixture-reviewer", },
      interval.1,
      "2026-11-12T02:00:00.000Z",
    )
    .unwrap()
  let selected = []
  let sparse_restored = restore_client_effect_source_read_continuation(
    ordinal => {
      selected.push(ordinal)
      prepared_scopes.get(ordinal)
    },
    submission,
    later_received,
    sparse_wait.artifact,
    sparse.wire,
  ).unwrap()
  assert_eq(selected, [1])
  assert_true(sparse_restored.matches_source_progress(later_received.inventory))
  assert_false(sparse_restored.matches_source_progress(received.inventory))
  let previous = issue_client_effect_source_read_continuation(
    prepared_scopes[2],
    submission,
    unopened,
    None,
  ).unwrap()
  assert_true(sparse_restored.advances(Some(previous)))
  assert_false(restored.advances(Some(previous)))
  let reviewer : @checkpoint.ReviewerAuthority = {
    reviewer_id: "operator",
    key_id: "fixture-reviewer",
  }
  let inventory = prepare_client_effect_read_inventory(
    request,
    submission,
    "operator",
    allowed,
    definition,
    [{ connection: "cli", binding_cid: prior, resources: ["fixture-target"], }],
  ).unwrap()
  let target = inventory.review(0, account).unwrap()
  let first_prefix = issue_client_effect_source_read_continuation(
    prepared_scopes[0],
    submission,
    unopened,
    None,
  ).unwrap()
  let source = prepared_scopes[0]
    .review(account.configuration_cid(), first_prefix)
    .unwrap()
  let unopened_a = source
    .seal(account, reviewer, interval.1, "2026-11-12T02:00:00.000Z")
    .unwrap()
  let (parked, update) = unopened
    .retain_pending_review_answer(
      source,
      unopened_a.artifact.checkpoint_cid,
      65536,
      65536,
      (_, _, _) => true,
    )
    .unwrap()
  let permit = parked.inventory.pending_read_approval(first_address).unwrap()
  assert_eq(permit.checkpoint_cid, unopened_a.artifact.checkpoint_cid)
  assert_true(parked.inventory.observe(first_address) is Ok(NotStarted))
  assert_true(parked.inventory.observe(waiting_address) is Ok(NotStarted))
  assert_true(parked.inventory.start(first_address, 9L) is Err(ForeignStart))
  assert_true(
    parked.inventory.start_bound(waiting_address, 9L, Some(permit))
    is Err(ForeignStart),
  )
  let opened_a = parked.inventory
    .start_bound(first_address, 9L, Some(permit))
    .unwrap()
  assert_true(opened_a.observe(first_address) is Ok(StartedUnconfirmed(9L)))
  assert_true(opened_a.pending_read_approval(first_address) is None)
  assert_true(
    opened_a.start_bound(first_address, 10L, Some(permit)) is Err(ForeignStart),
  )
  assert_true(
    issue_client_effect_source_read_continuation(
      prepared_scopes[0],
      submission,
      parked,
      None,
    )
    is Err(InvalidMaterial),
  )
  let second = issue_client_effect_source_read_continuation(
    prepared_scopes[1],
    submission,
    parked,
    None,
  ).unwrap()
  let unopened_b = prepared_scopes[1]
    .review(account.configuration_cid(), second)
    .unwrap()
    .seal(account, reviewer, interval.1, "2026-11-12T02:00:00.000Z")
    .unwrap()
  assert_true(second.advances(Some(first_prefix)))
  assert_true(second.matches_body_update(update))
  assert_true(update.retains_pending_answer(unopened_a.artifact))
  assert_false(update.retains_pending_answer(waiting.artifact))
  let reread = decode_authenticated_run_source_progress(
    update.wire,
    65536,
    65536,
    (_, _, _) => true,
  ).unwrap()
  assert_true(reread.pending_read_approval(first_address) == Some(permit))
  let next_receipt = "sha256:" + "8".repeat(64)
  let next_progress = saved_source_progress_for_review(
    received.inventory
    .start(waiting_address, 9L)
    .unwrap()
    .receive(waiting_address, 9L, Some(next_receipt), 10L)
    .unwrap(),
  )
  let repeat_prefix = issue_client_effect_source_read_continuation(
    prepared_scopes[2],
    submission,
    next_progress,
    Some(interval),
  ).unwrap()
  let repeated_source = prepared_scopes[2]
    .review(account.configuration_cid(), repeat_prefix)
    .unwrap()
  let repeated_wait = repeated_source
    .seal(account, reviewer, interval.1, "2026-11-12T02:00:00.000Z")
    .unwrap()
  assert_eq(source.tuple, repeated_source.tuple)
  assert_true(source.scope_cid != repeated_source.scope_cid)
  let substituted_progress = saved_source_progress_for_review(
    foreign.inventory
    .start(waiting_address, 9L)
    .unwrap()
    .receive(waiting_address, 9L, Some(next_receipt), 10L)
    .unwrap(),
  )
  let substituted_prefix = issue_client_effect_source_read_continuation(
    prepared_scopes[2],
    submission,
    substituted_progress,
    Some(interval),
  ).unwrap()
  let substituted_wait = prepared_scopes[2]
    .review(account.configuration_cid(), substituted_prefix)
    .unwrap()
    .seal(account, reviewer, interval.1, "2026-11-12T02:00:00.000Z")
    .unwrap()
  for
    (previous, following) in [
      (target, waiting),
      (source, waiting),
      (review, repeated_wait),
    ] {
    let dates = waiting.artifact.checkpoint
    let (record, answer) = target_read_answer(
      inventory, previous, account, reviewer, dates, true,
    )
    let at = interval.1
    let now = @values.timestamp_epoch_milliseconds(at).unwrap()
    guard record.prepare_verified_answer(
        answer,
        at,
        client_checkpoint_journal_limits(),
        check_commit_deadline=true,
        cancellation_requested=false,
      )
      is Ok(WriteCheckpointAnswer(saved)) else {
      fail("the earlier answer did not enter the same journal")
    }
    let claim : @checkpoint.ResumeClaim = {
      generation: 1L,
      claimant: "reader",
    }
    let claimed = {
      ..saved,
      resume_intent: Some({
        state: @checkpoint.ResumeClaimed,
        generation: claim.generation,
        claimant: claim.claimant,
        lease_expires_ms: now + 1000L,
      }),
    }
    let permit = previous
      .restore_permit(account, reviewer, claimed, at)
      .unwrap()
    assert_false(
      permit.current_for_source(
        following.review.source_occurrence().unwrap(),
        account,
        following.review.tuple,
        at,
      ),
    )
    let approval = permit.approval.unwrap()
    let intent = claimed.resume_intent_id.unwrap()
    let entered = claimed
      .enter_approved_read(
        intent,
        claim,
        previous.resume_binding(),
        approval,
        now,
      )
      .unwrap()
    let store_binding = "original-store"
    let (locator, _) = client_waiting_checkpoint_indexes(
      request,
      definition,
      record.artifact,
      2L,
      at,
    ).unwrap()
    for candidate in [claimed, entered] {
      let journal : ClientRunJournalEncoding = {
        request,
        definition,
        dispatch_reserved: true,
        physical_start_claimed: true,
        cancellation_head: None,
        publication_binding: Some(store_binding),
        publication_policy_originals: None,
        effect_material_originals: Some("accepted"),
        task_materials_cid: None,
        source_progress: Some(
          unopened.inventory
          .journal_wire(65536, 65536, (_, _, _) => true)
          .unwrap(),
        ),
        checkpoint: Some(client_checkpoint_journal_row_body(candidate).unwrap()),
        debug_park: None,
      }
      let before : ClientJournalPhysicalRow = {
        key: client_request_scope_cid(request),
        revision: 4L,
        body: client_run_journal_row_body(journal).unwrap(),
      }
      let original : ClientEffectClosedOriginal = {
        request,
        current: Some((before, (journal, None, None))),
        checkpoint: candidate,
        companion: false,
        approval: Some(approval),
      }
      let predecessor = original
        .admit_target_resume(request, permit, intent, claim, store_binding, now)
        .unwrap()
      let replacement = (next : ClientEffectReadWaiting) => {
        predecessor.prepare_waiting(
          locator,
          next.artifact,
          next.review.resume_binding(),
          Some(next),
          at,
          (_, _, _) => true,
          _ => Ok(()),
          source_update=None,
        )
      }
      let result = replacement(following)
      if following.artifact == repeated_wait.artifact {
        assert_true(
          replacement(substituted_wait) is Err(ReplacementOriginalChanged),
        )
        assert_true(replacement(waiting) is Err(ReplacementOriginalChanged))
      }
      if candidate.source_read_entered_generation is None {
        assert_true(result is Err(ReplacementOriginalChanged))
        if previous.checkpoint_id == source.checkpoint_id {
          let next = predecessor
            .prepare_waiting(
              locator,
              unopened_b.artifact,
              unopened_b.review.resume_binding(),
              Some(unopened_b),
              at,
              (_, _, _) => true,
              _ => Ok(()),
              source_update=Some(update),
            )
            .unwrap()
          let staged = next.write_plan(now).unwrap()
          guard staged.mutations
            .iter()
            .find_first(mutation => {
              mutation.target.namespace_name == "client_runs"
            })
            is Some(run) &&
            decode_client_run_journal_row_with_observation_originals(run.body)
            is Ok((saved, _, _)) else {
            fail("parking A must replace the original Run while asking about B")
          }
          assert_eq(saved.source_progress, Some(update.wire))
          assert_true(next.next.source_read_entered_generation is None)
          let last = predecessor
            .prepare_source_handoff(locator, update, FirstModelEntry, at, (
              _,
              _,
              _,
            ) => true)
            .unwrap()
          guard last.exact_replacement is Some(saved) &&
            decode_client_run_journal_row_with_observation_originals(saved.body)
            is Ok((approval_ready, _, _)) else {
            fail(
              "Model Entry must retain the unconsumed Source approval in the original Run",
            )
          }
          assert_true(approval_ready.checkpoint is None)
          assert_eq(approval_ready.source_progress, Some(update.wire))
          let approved = update.after.inventory
            .pending_read_approval(first_address)
            .unwrap()
          let entry = predecessor
          .prepare_source_handoff(
            locator,
            update,
            FirstSourceEntry(first_address, Some(approved)),
            at,
            (_, _, _) => true,
          )
          .unwrap().exact_replacement.unwrap()
          let (started, _, _) = decode_client_run_journal_row_with_observation_originals(
            entry.body,
          ).unwrap()
          let progress = decode_authenticated_run_source_progress(
            started.source_progress.unwrap(),
            65536,
            65536,
            (_, _, _) => true,
          ).unwrap()
          assert_eq(entry.revision, before.revision + 1L)
          assert_true(started.checkpoint is None)
          assert_true(
            progress.observe(first_address) is Ok(StartedUnconfirmed(_)),
          )
          assert_true(progress.pending_read_approval(first_address) is None)
          assert_true(progress.observe(waiting_address) is Ok(NotStarted))
          assert_true(
            predecessor.prepare_source_handoff(
              locator,
              update,
              FirstSourceEntry(waiting_address, Some(approved)),
              at,
              (_, _, _) => true,
            )
            is Err(ReplacementOriginalChanged),
          )
          assert_true(
            predecessor.prepare_source_handoff(
              locator,
              update,
              FirstModelEntry,
              "2026-11-12T03:00:00.000Z",
              (_, _, _) => true,
            )
            is Err(ReplacementLeaseEnded),
          )
        }
      } else {
        let next = match result {
          Ok(next) => next
          Err(ReplacementOriginalChanged) =>
            fail("entered read replacement: ReplacementOriginalChanged")
          Err(_) => fail("entered read replacement failed before the next wait")
        }
        assert_eq(next.next.artifact, following.artifact)
        assert_eq(next.next.effect_authorization, Some(following.gate))
      }
    }
  }
}

///|
fn saved_source_progress_for_review(
  progress : ClientRunSourceProgress,
) -> ClientEffectSourceReadProgress {
  let wire = progress.journal_wire(65536, 65536, (_, _, _) => true).unwrap()
  effect_source_read_progress(wire, progress).unwrap()
}
