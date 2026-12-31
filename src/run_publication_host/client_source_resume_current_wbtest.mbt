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
    0,
    source,
    physical,
    binding,
    Json::null(),
    tuple,
  ).unwrap()
  let submission_cid = "sha256:" + "6".repeat(64)
  let saved_prefix = issue_client_effect_source_read_continuation(
    [occurrence],
    submission_cid,
    [],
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
      [occurrence],
      submission_cid,
      waiting.artifact,
      continuation,
    )
    is Ok(_),
  )
  assert_true(
    restore_client_effect_source_read_continuation(
      [occurrence],
      "sha256:" + "7".repeat(64),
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
  // Source approval must name a pending Direct occurrence. A saved Whole
  // capture can be lent to Lookup, but it cannot mint another Source approval
  // after the Run's only Direct occurrence has already been captured.
  assert_true(
    issue_client_effect_source_read_continuation(
      prepared_scopes[:1].to_owned(),
      submission,
      [prior],
      Some(interval),
    )
    is Err(InvalidMaterial),
  )
  let continuation = issue_client_effect_source_read_continuation(
    prepared_scopes,
    submission,
    [prior],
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
    prepared_scopes,
    submission,
    waiting.artifact,
    continuation.wire,
  ).unwrap()
  assert_eq(restored.captures().length(), 1)
  assert_eq(restored.captures()[0], prior)
  assert_eq(restored.interval, Some(interval))
  assert_eq(restored.active.source_ref(), "connector://crm/right/r#v")
  assert_true(
    prepared_scopes[0].review(account.configuration_cid(), restored)
    is Err(InvalidMaterial),
  )
  let changed = prepared_scopes.copy()
  changed[0] = { ..changed[0], descriptor: { "physicalBinding": "different" }, }
  assert_true(
    restore_client_effect_source_read_continuation(
      changed,
      submission,
      waiting.artifact,
      continuation.wire,
    )
    is Err(InvalidMaterial),
  )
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
    prepared_scopes,
    submission,
    [],
    None,
  ).unwrap()
  let source = prepared_scopes[0]
    .review(account.configuration_cid(), first_prefix)
    .unwrap()
  let repeat_prefix = issue_client_effect_source_read_continuation(
    prepared_scopes,
    submission,
    [prior, "sha256:" + "8".repeat(64)],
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
  let substituted_prefix = issue_client_effect_source_read_continuation(
    prepared_scopes,
    submission,
    ["sha256:" + "0".repeat(64), "sha256:" + "8".repeat(64)],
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
