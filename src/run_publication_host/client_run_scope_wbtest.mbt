///|
fn run_scope_fixture(
  fixed_limits~ : Bool = false,
  document~ : String = run_materials_document,
) -> (
  ClientPreparationContext,
  ClientPreparationMaterial,
  ClientCompiledRun,
  @publication.PublicationContract,
) {
  let (prepared, fixture, _) = local_values_invocation_fixture(
    fixed_limits,
    document~,
  )
  let reference = prepare_client_submission_reference_record(
    admit_client_submission_epoch_token(original_submission_token).unwrap(),
    "start",
  ).unwrap()
  let scope = client_submission_epoch_token_authority_scope_cid(
    client_submission_reference_record_epoch(reference),
  )
  let request = prepare_source_free_client_request_identity(
    prepared,
    scope,
    client_submission_reference_record_request_id(reference),
  ).unwrap()
  let intent = prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"json\",\"text\":" +
    Json::string(document).stringify() +
    "},\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"fixture","entries":[{"entry_id":"start","outcome":"delegate","principal":{"any_of":["owner"]},"connection":{"any_of":["here"]},"resource":{"any_of":["source-free-values"]},"operation":{"any_of":["write"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let context : ClientPreparationContext = {
    namespace_id: "local-values",
    request,
    reference,
    intent,
    attempt_id: "first",
    principal: "owner",
    connection: "here",
    account,
    reviewer: { reviewer_id: "approver", key_id: "reviewer-key", },
  }
  let started = "2026-10-12T00:00:00.000Z"
  let until = "2026-10-13T00:00:00.000Z"
  let compiled = with_client_source_free_result_policy(
    issue_client_local_compiled_run(
      prepared,
      fixture.compilation,
      scope,
      account.configuration_cid(),
      until,
    ).unwrap(),
    local_values_original_policy_cid,
    local_values_original_policy_wire,
    65536,
    8192,
    64,
  ).unwrap()
  let authoring = @publication.seal_run_evidence_value(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\",\"program_definition_cid\":\"" +
    client_request_program_cid(request) +
    "\",\"annotations\":[]}",
    65536,
    8192,
    64,
  ).unwrap()
  let profile = client_local_run_policy_profile(product_common_test_originals()).unwrap()
  let retention = issue_client_local_run_retention_policy(profile, started).unwrap()
  let material = context
    .prepare(compiled, retention, authoring, started, 65536, (_, _, _) => true)
    .unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled,
    context.namespace_id,
    client_submission_reference_record_request_id(reference),
    started,
    until,
  ).unwrap()
  (context, material, compiled, definition)
}

///|
test "run scope binds the original attempt, prepared bytes, submitted document and current reviewer before any Run" {
  for fixed_limits in [false, true] {
    let (context, material, compiled, _) = run_scope_fixture(fixed_limits~)
    let artifact = material.artifact
    let prepared = @publication.run_evidence_value_identity(compiled.prepared)
    assert_true(artifact.checkpoint.run_definition_cid() is None)
    assert_true(artifact.checkpoint.run_id() is None)
    assert_eq(artifact.checkpoint.prepare_attempt_id(), Some("first"))
    assert_eq(artifact.checkpoint.required_artifact_cid, prepared)
    let capture = material.continuation
    let review = @utf8.encode(
      @publication.run_evidence_value_json(material.review),
    )
    let reopen = (who : ClientPreparationContext, body, projection) => {
      who.reopen(artifact, body, projection, 65536, (_, _, _) => true)
    }
    let restored = reopen(context, capture, review).unwrap()
    assert_true(
      restored.signing_subject() ==
      @credential.RunScopeSigningSubject(
        prepare_attempt_id="first",
        prepared_invocation_cid=prepared,
      ),
    )
    assert_true(reopen(context, b"[]", review) is None)
    assert_true(reopen(context, capture, b"{}") is None)
    assert_true(
      context.reopen(artifact, capture, review, 65536, (_, _, _) => false)
      is None,
    )
    for
      other in [
        { ..context, principal: "other", },
        { ..context, namespace_id: "other", },
        { ..context, reference: named_original_reference(), },
        { ..context, attempt_id: "later", },
        { ..context, reviewer: { ..context.reviewer, key_id: "other", }, },
        { ..context, intent: named_original_intent(), },
      ] {
      assert_true(reopen(other, capture, review) is None)
    }
  }
}

///|
test "a held Submission requires the original attempt and has one live start lease and committed Run" {
  let (context, material, compiled, definition) = run_scope_fixture()
  let at = material.artifact.checkpoint.created_at
  let now = @values.timestamp_epoch_milliseconds(at).unwrap()
  let reviewer = context.reviewer
  let waiting = context.waiting(material, 0L).unwrap()
  let scope = client_request_authority_scope_cid(context.request)
  let attempt = prepare_client_submission_preparing_attempt(
    context.namespace_id,
    context.reference,
    client_submitted_intent_cid(context.intent),
    context.attempt_id,
    (_, _, _) => Ok(()),
  ).unwrap()
  let held = waiting
    .held_submission(context.reference, context.intent, None, None)
    .unwrap()
  let read_submitted = (
    checkpoint : ClientPreparationCheckpoint,
    receipt : String,
    submitted : ClientJournalPhysicalRow,
  ) => {
    let change = checkpoint.mutation((_, _, _) => true).unwrap()
    let row : ClientJournalPhysicalRow = {
      key: change.target.key,
      revision: change.successor_revision(),
      body: change.body,
    }
    decode_client_checkpoint_locator(row)
    .unwrap()
    .read_preparation_original(
      context.namespace_id,
      scope,
      row,
      (table, key) => {
        if table == held.target.namespace_name && key == held.target.key {
          Ok(Some(submitted))
        } else if table == attempt.target.namespace_name &&
          key == attempt.target.key {
          match receipt {
            "none" => Ok(None)
            "wrong" => Ok(Some({ key, revision: 0L, body: b"substitute", }))
            _ => Ok(Some({ key, revision: 0L, body: attempt.body, }))
          }
        } else {
          Ok(None)
        }
      },
      ClientCheckpointJournalIssue::InvalidMaterial,
      (_, _, _) => Ok(()),
    )
  }
  let held_row : ClientJournalPhysicalRow = {
    key: held.target.key,
    revision: held.successor_revision(),
    body: held.body,
  }
  let read = (checkpoint, receipt) => {
    read_submitted(checkpoint, receipt, held_row)
  }
  assert_true(read(waiting, "none") is Err(_))
  assert_true(read(waiting, "wrong") is Err(_))
  let original = read(waiting, "current").unwrap().unwrap()
  assert_true(original.submission.run_admission is None)
  assert_eq(
    original.submission.preparation_checkpoint_cid,
    Some(material.artifact.checkpoint_cid),
  )
  let answer = fn(approved) raise {
    let cid = material.artifact.checkpoint.required_artifact_cid
    checked_preflight_answer(
      material.artifact,
      cid,
      scope,
      context.account.configuration_cid(),
      reviewer,
      approved,
      cid,
    ).0
  }
  let rejected = waiting.answer(answer(false), at, false).unwrap().unwrap()
  assert_true(
    read(rejected, "current").unwrap().unwrap().record.resume_intent is None,
  )
  let yes = answer(true)
  assert_true(waiting.claim(material, yes, "before", now, 1000L) is None)
  assert_true(
    rejected.answer(yes, at, false) is Err(ConflictingCheckpointAnswer),
  )
  assert_true(waiting.answer(yes, at, true) is Err(CancelledCheckpointApproval))
  assert_true(
    waiting.answer(yes, material.artifact.checkpoint.expires_at, false)
    is Err(ExpiredCheckpointAnswer),
  )
  let confirmed = waiting.answer(yes, at, false).unwrap().unwrap()
  let cold = read(confirmed, "current").unwrap().unwrap().record
  assert_true(cold.answer(yes, at, false) is Ok(None))
  let held_snapshot = read_client_saved_submission(
      context.reference,
      (table, key) => {
        Ok(
          if table == held.target.namespace_name && key == held.target.key {
            Some(held_row)
          } else {
            None
          },
        )
      },
      _ => Err("unexpected Run"),
      "custody",
    )
    .unwrap()
    .unwrap()
  let problem = ("ACTQL_E_EXECUTION_LIMIT", "implementation_limit")
  let prepare_refusal = approved_checkpoint => {
    client_saved_submission_preparation_failure_body(
      held_snapshot,
      context.intent,
      problem,
      approved_checkpoint~,
    )
  }
  assert_true(prepare_refusal(None) is Err(CustodyLost))
  assert_true(prepare_refusal(Some("foreign-checkpoint")) is Err(CustodyLost))
  let refusal = {
    ..held_row,
    revision: held_row.revision + 1L,
    body: prepare_refusal(Some(material.artifact.checkpoint_cid)).unwrap(),
  }
  let retained = read_submitted(confirmed, "current", refusal).unwrap().unwrap()
  assert_true(retained.submission.run_admission is None)
  assert_true(retained.submission.preparation_checkpoint_cid is None)
  assert_eq(retained.submission.preparation_problem, Some(problem))
  assert_true(retained.record.answer(yes, at, false) is Ok(None))
  assert_true(read_submitted(waiting, "current", refusal) is Err(_))
  assert_true(read_submitted(rejected, "current", refusal) is Err(_))
  assert_true(read_submitted(confirmed, "wrong", refusal) is Err(_))
  assert_true(
    read_submitted(confirmed, "current", {
      ..refusal,
      revision: refusal.revision + 1L,
    })
    is Err(_),
  )
  let claim = cold.claim(material, yes, "worker", now, 1000L).unwrap()
  let claimed = read(claim.record, "current").unwrap().unwrap().record
  let retained_after_claim = read_submitted(claimed, "current", refusal)
    .unwrap()
    .unwrap()
  assert_true(retained_after_claim.submission.run_admission is None)
  assert_eq(retained_after_claim.submission.preparation_problem, Some(problem))
  assert_true(retained_after_claim.record.answer(yes, at, false) is Ok(None))
  assert_true(claim.current(now))
  assert_false(claim.current(now + 1000L))
  assert_true(claimed.claim(material, yes, "other", now, 1000L) is None)
  let next = claimed
    .claim(material, yes, "reopened", now + 1000L, 1000L)
    .unwrap()
  assert_true(
    claim.complete(next.record, material, compiled, definition, now + 1001L)
    is None,
  )
  assert_true(
    next.complete(next.record, material, compiled, definition, now + 2000L)
    is None,
  )
  let ready = next
    .complete(next.record, material, compiled, definition, now + 1001L)
    .unwrap()
  assert_true(ready.claim(material, yes, "again", now + 2001L, 1000L) is None)
  assert_true(ready.answer(yes, at, false) is Ok(None))
  assert_eq(
    ready.admitted_definition,
    Some(@publication.publication_contract_identity(definition)),
  )
}

///|
test "Run scope recovery accepts only the exact signed pair and original compilation" {
  let (context, material, compiled, definition) = run_scope_fixture()
  let limits = client_checkpoint_journal_limits()
  let cid = material.artifact.checkpoint.required_artifact_cid
  let scope = client_request_authority_scope_cid(context.request)
  let answer = fn(approve) raise {
    checked_preflight_answer(
      material.artifact,
      cid,
      scope,
      context.account.configuration_cid(),
      context.reviewer,
      approve,
      cid,
    )
  }
  let (verified, wire, evidence, _) = answer(true)
  let (reject, rejected, _, _) = answer(false)
  assert_true(verified.matches_signed_answer(wire, evidence, limits))
  assert_true(reject.matches_signed_answer(rejected, None, limits))
  assert_false(verified.matches_signed_answer(rejected, evidence, limits))
  assert_false(reject.matches_signed_answer(rejected, evidence, limits))
  assert_false(verified.matches_signed_answer(wire, None, limits))
  let altered = wire.replace_all(old="first", new="later")
  assert_false(verified.matches_signed_answer(altered, evidence, limits))
  assert_false(
    verified.matches_signed_answer(
      wire,
      Some(evidence.unwrap().replace_all(old="approver", new="foreign")),
      limits,
    ),
  )
  assert_false(
    verified.matches_signed_answer(wire, evidence, {
      ..limits,
      max_wire_bytes: 16,
    }),
  )
  let at = material.artifact.checkpoint.created_at
  // A different task budget can produce the same prepared original.
  let (other, _, different, _) = run_scope_fixture(
    document=run_materials_document.replace(old="{\"id\":2}", new="{\"id\":3}"),
  )
  assert_not_eq(
    @publication.run_evidence_value_identity(compiled.prepared),
    @publication.run_evidence_value_identity(different.prepared),
  )
  let profile = client_local_run_policy_profile(product_common_test_originals()).unwrap()
  let policy = issue_client_local_run_retention_policy(profile, at).unwrap()
  assert_true(material.matches_compilation(compiled, policy, at))
  assert_false(material.matches_compilation(different, policy, at))
  assert_false(
    material.matches_compilation(
      compiled,
      policy,
      material.artifact.checkpoint.expires_at,
    ),
  )
  assert_false(material.matches_compilation(compiled, definition, at))
  let waiting = context.waiting(material, 0L).unwrap()
  let confirmed = waiting.answer(verified, at, false).unwrap().unwrap()
  let now = @values.timestamp_epoch_milliseconds(at).unwrap()
  let claim = confirmed.claim(material, verified, "first", now, 30000L).unwrap()
  let completed = claim
    .complete(claim.record, material, compiled, definition, now)
    .unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  assert_true(
    completed.matches_submission(
      context.reference,
      None,
      2L,
      Some((context.request, definition_cid)),
    ),
  )
  assert_false(
    completed.matches_submission(
      context.reference,
      Some(material.artifact.checkpoint_cid),
      2L,
      Some((context.request, definition_cid)),
    ),
  )
  assert_false(
    completed.matches_submission(
      context.reference,
      None,
      2L,
      Some((other.request, definition_cid)),
    ),
  )
  assert_false(
    completed.matches_submission(
      context.reference,
      None,
      2L,
      Some((context.request, cid)),
    ),
  )
  assert_false(
    completed.matches_submission(
      context.reference,
      None,
      1L,
      Some((context.request, definition_cid)),
    ),
  )
}
