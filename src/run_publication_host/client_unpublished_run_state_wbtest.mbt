///|
// Independent closed unpublished metadata. This is not a physical stop or
// journal ACK; the actual caller must establish those originals separately.
let client_unpublished_state : String =
  #|{"control":{"cancellation_requested":true,"physical_stop":"confirmed","revision":4},"next_action":{"kind":"none"},"result_availability":{"answer":{"observed_at":"2026-10-21T00:00:01.000Z","reason":"not_published","state":"unavailable"}},"result_available":false,"revision":0,"run_id":"saved-manifest-fixture","status":"cancelled","updated_at":"2026-10-21T00:00:01.000Z","version":"actql-run-state/0.1"}

///|
let client_unpublished_envelope : String =
  #|{"manifest":null,"run_definition_cid":"sha256:0a872d347ec29b6eb772d3d8421fe4e0daa6f1f1526d3762349461d374335945","state":"{\"control\":{\"cancellation_requested\":true,\"physical_stop\":\"confirmed\",\"revision\":4},\"next_action\":{\"kind\":\"none\"},\"result_availability\":{\"answer\":{\"observed_at\":\"2026-10-21T00:00:01.000Z\",\"reason\":\"not_published\",\"state\":\"unavailable\"}},\"result_available\":false,\"revision\":0,\"run_id\":\"saved-manifest-fixture\",\"status\":\"cancelled\",\"updated_at\":\"2026-10-21T00:00:01.000Z\",\"version\":\"actql-run-state/0.1\"}"}

///|
test "unpublished saved RunState restores exact no-Manifest metadata" {
  let (definition, _) = client_saved_manifest_fixture()
  let restored = restore_client_run_state_original(
    definition, client_unpublished_envelope,
  ).unwrap()
  assert_eq(restored.state_wire(), client_unpublished_state)
  assert_eq(restored.wire(), client_unpublished_envelope)
  assert_false(restored.needs_physical_reconciliation())
}

///|
test "unpublished original refuses foreign published malformed and missing metadata" {
  let (definition, _) = client_saved_manifest_fixture()
  assert_eq(
    @publication.validate_original_unpublished_run_state(
      definition, client_unpublished_state, 65536, 8192, 64,
    ),
    Ok(@publication.Cancelled),
  )
  let original = prepare_client_unpublished_run_state_original(
    definition, client_unpublished_state,
  ).unwrap()
  assert_true(original.original_manifest() is None)
  assert_eq(original.wire(), client_unpublished_envelope)
  for
    wire in [
      client_unpublished_state.replace(
        old="saved-manifest-fixture",
        new="foreign-run",
      ),
      client_unpublished_state.replace(
        old="\"status\":\"cancelled\"",
        new="\"status\":\"succeeded\"",
      ),
      client_unpublished_state.replace(
        old="\"state\":\"unavailable\"",
        new="\"state\":\"available\"",
      ),
      client_unpublished_state.replace(
        old="not_published",
        new="confirmed_present",
      ),
      client_unpublished_state.replace(old="\"revision\":0,", new=""),
      client_unpublished_state.replace(
        old="\"kind\":\"none\"",
        new="\"kind\":\"read_result\"",
      ),
      client_unpublished_state.replace(
        old="{\"control\"",
        new="{\"unknown\":true,\"control\"",
      ),
    ] {
    assert_true(
      prepare_client_unpublished_run_state_original(definition, wire)
      is Err(CustodyLost),
    )
  }
}

///|
fn client_unpublished_snapshot(
  body : Bytes,
  generation : Int64,
) -> ClientSavedSubmissionSnapshot {
  let (definition, _) = client_saved_manifest_fixture()
  let text = @utf8.decode(body) catch {
    _ => abort("Independent original fixture is not UTF-8")
  }
  let rows = saved_snapshot_rows(text)
  for index in 0..<rows.length() {
    let (table, row) = rows[index]
    if table == "client_submitted_intents" {
      rows[index] = (table, { ..row, revision: generation, })
    }
  }
  read_client_saved_submission(
    saved_snapshot_reference(),
    (table, key) => inventory_read(rows, table, key),
    _ => Ok({ ..saved_snapshot_run(), definition, }),
    "custody",
  )
  .unwrap()
  .unwrap()
}

///|
test "initial Model resume refusal retains the terminal on its exact Run successor" {
  let (definition, _) = client_saved_manifest_fixture()
  let retained = decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_ready),
  ).unwrap()
  let admission = retained.run_admission.unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(retained.reference),
    retained.intent,
    run_admission=Some(
      (
        admission.0,
        @publication.publication_contract_identity(definition),
        admission.2,
      ),
    ),
    run_state_observation=Some((0L, None)),
  ).unwrap()
  let original = client_unpublished_snapshot(body, 6L)
  let row = { ..original.run.unwrap(), revision: 6L, }
  let snapshot = { ..original, run: Some(row), }
  let successor = @utf8.encode("fixture terminal Checkpoint body")
  let planned = effect_run_checkpoint_plan(row, successor, [
    { namespace_name: "client_runs", row, },
  ])
  let terminal = @checkpoint.issue_revalidation_failed_run_state(
    "saved-manifest-fixture",
    "2026-10-21T00:00:01.000Z",
    ["answer"],
    [],
    client_checkpoint_journal_limits(),
  ).unwrap()
  let funded = (retained, working) => retained > 0L && retained < working
  let plan = retain_model_resume_pre_dispatch_refusal(
    planned, row, snapshot, terminal, funded,
  ).unwrap()
  assert_eq(plan.guards.length(), 2)
  assert_eq(plan.guards[0].row.revision, row.revision)
  assert_eq(plan.guards[1].row.revision, snapshot.submission.revision)
  assert_eq(plan.mutations.length(), 2)
  assert_eq(plan.mutations[0].body, successor)
  let saved = client_unpublished_snapshot(plan.mutations[1].body, 7L)
  let original = saved.state_original.unwrap()
  assert_eq(original.control, Some((row.revision + 1L, true)))
  assert_true(original.resolve().unwrap().original_manifest() is None)
  assert_true(
    original
    .resolve()
    .unwrap()
    .state_wire()
    .contains("ACTQL_E_RESUME_REVALIDATION_FAILED"),
  )
  assert_true(
    retain_model_resume_pre_dispatch_refusal(
      planned,
      { ..row, revision: row.revision + 1L, },
      snapshot,
      terminal,
      (_, _) => abort("a stale predecessor must refuse before funding"),
    )
    is Err(InvalidOriginal),
  )
}

///|
test "unpublished state metadata confirms exact saved successor and keeps terminal immutable" {
  let (definition, _) = client_saved_manifest_fixture()
  let retained = decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_ready),
  ).unwrap()
  let admission = retained.run_admission.unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(retained.reference),
    retained.intent,
    run_admission=Some(
      (
        admission.0,
        @publication.publication_contract_identity(definition),
        admission.2,
      ),
    ),
    run_state_observation=Some((0L, None)),
  ).unwrap()
  let original = client_unpublished_snapshot(body, 6L)
  let storage = prepare_client_run_state_storage_update(
      original,
      original,
      definition,
      None,
      client_unpublished_state,
      (retained, working) => retained > 0L && retained < working,
    )
    .unwrap()
    .unwrap()
  let plan = client_run_state_storage_update_plan(storage)
  let guards = plan.guards
  let mutation = plan.mutations
  assert_eq(mutation.length(), 1)
  let write = mutation[0]
  assert_eq(guards.length(), 2)
  assert_eq(guards[0].namespace_name, "client_runs")
  let run = original.run.unwrap()
  assert_eq(
    (guards[0].row.key, guards[0].row.revision, guards[0].row.body),
    (run.key, run.revision, run.body),
  )
  assert_eq(
    (guards[1].row.key, guards[1].row.revision, guards[1].row.body),
    (
      original.submission.key,
      original.submission.revision,
      original.submission.body,
    ),
  )
  assert_eq(write.target.namespace_name, "client_submitted_intents")
  assert_eq(write.target.key, original.submission.key)
  assert_eq(write.expected_revision, Some(6L))
  assert_true(
    confirm_client_run_state_storage_update(storage, () => original)
    is Err(OriginalUnavailable),
  )
  let actual = client_unpublished_snapshot(write.body, 7L)
  assert_eq(
    confirm_client_run_state_storage_update(storage, () => actual).unwrap(),
    client_unpublished_state,
  )
  assert_true(
    prepare_client_run_state_storage_update(
      original,
      actual,
      definition,
      None,
      client_unpublished_state,
      (_, _) => abort("forward progress must reobserve before funding"),
    )
    is Ok(None),
  )
  assert_true(
    prepare_client_run_state_storage_update(
      original,
      { ..actual, submission: { ..actual.submission, revision: 6L, }, },
      definition,
      None,
      client_unpublished_state,
      (_, _) => abort("changed predecessor must refuse before funding"),
    )
    is Err(OriginalUnavailable),
  )
  let retained_storage = prepare_client_run_state_storage_update(
      actual,
      actual,
      definition,
      None,
      client_unpublished_state.replace(old="00:00:01.000Z", new="00:00:02.000Z"),
      (_, _) => true,
    )
    .unwrap()
    .unwrap()
  assert_true(
    client_run_state_storage_update_plan(retained_storage).mutations.is_empty(),
  )
  assert_eq(
    confirm_client_run_state_storage_update(retained_storage, () => actual).unwrap(),
    client_unpublished_state,
  )
  let update = prepare_client_unpublished_run_state_update(
    original,
    original.inspection.unwrap().request,
    definition,
    client_unpublished_state,
  ).unwrap()
  let (_, before, after, next) = client_saved_run_state_update_row(update)
  assert_eq((before, after), (6L, 7L))
  assert_true(
    confirm_client_saved_run_state_update(update, original)
    is Err(OriginalUnavailable),
  )
  let saved = client_unpublished_snapshot(next, after)
  assert_eq(
    confirm_client_saved_run_state_update(update, saved).unwrap(),
    client_unpublished_state,
  )
  let saved_run = client_saved_submission_run_row(saved).unwrap()
  let original_run = client_saved_submission_run_row(original).unwrap()
  assert_eq(
    (saved_run.key, saved_run.revision, saved_run.body),
    (original_run.key, original_run.revision, original_run.body),
  )
  let same = prepare_client_unpublished_run_state_update(
    saved,
    saved.inspection.unwrap().request,
    definition,
    client_unpublished_state.replace(old="00:00:01.000Z", new="00:00:02.000Z"),
  ).unwrap()
  assert_eq(
    client_saved_run_state_update_row(same),
    client_saved_run_state_update_row(
      prepare_client_unpublished_run_state_update(
        saved,
        saved.inspection.unwrap().request,
        definition,
        client_unpublished_state,
      ).unwrap(),
    ),
  )
  assert_eq(
    client_saved_run_state_update_candidate_wire(same),
    client_unpublished_state,
  )
  assert_true(
    prepare_client_unpublished_run_state_update(
      saved,
      saved.inspection.unwrap().request,
      definition,
      client_unpublished_state.replace(
        old="\"status\":\"cancelled\"",
        new="\"status\":\"running\"",
      ),
    )
    is Err(ForeignRun),
  )
}

///|
test "dependent Unknown requires the exact selected Entry proof" {
  let (definition, _) = client_saved_manifest_fixture()
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let unknown = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-10-21T00:00:01.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    execution_unknown=true,
  ).unwrap()
  let observation = @publication.prepare_run_state_observation(
    unknown, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  let state = observation.wire(0L).unwrap()
  let plain = prepare_client_unpublished_run_state_original(definition, state).unwrap()
  let restored = restore_client_run_state_original(definition, plain.wire()).unwrap()
  assert_eq(restored.state_wire(), state)
  assert_true(restored.needs_physical_reconciliation())
  let attempt = "sha256:" + "a".repeat(64)
  let digest = "sha256:" + "b".repeat(64)
  let original = prepare_client_dependent_model_unknown_run_state_original(
    definition, state, attempt, digest,
  ).unwrap()
  let retained = admit_client_retained_run_state_original(
    definition,
    original.wire(),
    0L,
    observation.key(),
  ).unwrap()
  let wire = Some(original.wire())
  let coordinates = Some((0L, Some(observation.key())))
  let observe_failure = (_, _) => Err("wrong Model operation")
  let untouched = Ref(0)
  let read_unknown = (actual_attempt, actual_digest) => {
    untouched.val += 1
    if (actual_attempt, actual_digest) == (attempt, digest) {
      Ok(())
    } else {
      Err("changed Model locator")
    }
  }
  let no_proof : Result[
    ClientSavedRunState?,
    ClientSavedRunStateRestoreIssue[Unit],
  ] = restore_client_saved_run_state(
    definition,
    9L,
    None,
    wire,
    coordinates,
    Some(retained),
  )
  assert_true(no_proof is Err(SavedModelProofRequired))
  assert_true(
    restore_client_saved_run_state(
      definition,
      9L,
      None,
      wire,
      Some((0L, Some("changed"))),
      Some(retained),
      model=Some((observe_failure, read_unknown)),
    )
    is Err(InvalidSavedState),
  )
  assert_eq(untouched.val, 0)
  assert_true(
    restore_client_saved_run_state(
      definition,
      9L,
      None,
      wire,
      coordinates,
      Some(retained),
      model=Some((observe_failure, (_, _) => Err("lost original Read"))),
    )
    is Err(SavedModelObservation("lost original Read")),
  )
  let restored = restore_client_saved_run_state(
      definition,
      9L,
      None,
      wire,
      coordinates,
      Some(retained),
      model=Some((observe_failure, read_unknown)),
    )
    .unwrap()
    .unwrap()
  assert_eq(untouched.val, 1)
  assert_eq(
    retained
    .model_terminal_for_cancellation(
      (_, _) => Err("wrong Model operation"),
      read_unknown,
    )
    .unwrap(),
    false,
  )
  assert_true(
    retained.model_terminal_for_cancellation(
      (_, _) => Err("wrong Model operation"),
      (_, _) => Err("lost original Entry"),
    )
    is Err(SavedModelObservation("lost original Entry")),
  )
  assert_eq(untouched.val, 2)
  assert_eq(restored.control_revision, 9L)
  assert_eq(restored.state_wire, state)
  assert_true(retained.resolve() is Err(CustodyLost))
  assert_true(
    restore_client_run_state_original(definition, original.wire())
    is Err(CustodyLost),
  )
  let bare = decode_client_run_state_original_body(
    definition,
    original.wire(),
    false,
  ).unwrap()
  assert_true(
    bare.resolve(resolve_dependent_model_unknown=Some((_, _) => true))
    is Err(CustodyLost),
  )
  assert_true(
    retained.resolve(
      resolve_dependent_model_unknown=Some((actual_attempt, actual_digest) => {
        (actual_attempt, actual_digest) == (attempt, attempt)
      }),
    )
    is Err(CustodyLost),
  )
  let selected = retained
    .resolve(
      resolve_dependent_model_unknown=Some((actual_attempt, actual_digest) => {
        (actual_attempt, actual_digest) == (attempt, digest)
      }),
    )
    .unwrap()
  assert_eq(selected.state_wire(), state)
  assert_eq(selected.wire(), original.wire())
  assert_true(
    admit_client_retained_run_state_original(
      definition,
      original.wire(),
      0L,
      "foreign-observation",
    )
    is Err(CustodyLost),
  )
  assert_true(
    prepare_client_dependent_model_unknown_run_state_original(
      definition, client_unpublished_state, attempt, digest,
    )
    is Err(CustodyLost),
  )
  assert_true(
    validate_client_historical_run_state_original(definition, original.wire())
    is Err(CustodyLost),
  )
  let partial = original
    .wire()
    .replace(old=",\"model_unknown_entry_digest\":\"" + digest + "\"", new="")
  assert_true(
    restore_client_run_state_original(definition, partial) is Err(CustodyLost),
  )
}

///|
fn verify_unpublished_preclaim_stop(
  cancellation_requested : Bool,
  claim_exists : Bool,
  expected : String,
) -> Unit raise {
  let (definition, _) = client_saved_manifest_fixture()
  let retained = decode_client_submitted_journal_row(
    @utf8.encode(saved_submission_ready),
  ).unwrap()
  let (request, _, revision) = retained.run_admission.unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(retained.reference),
    retained.intent,
    run_admission=Some(
      (
        request,
        @publication.publication_contract_identity(definition),
        revision,
      ),
    ),
    run_state_observation=Some((0L, None)),
  ).unwrap()
  let saved = client_unpublished_snapshot(body, 6L)
  let cancellation_head = if cancellation_requested {
    Some({ record_key: "a".repeat(64), observed_revision: 1L, })
  } else {
    None
  }
  let saved = {
    ..saved,
    run: Some({ ..saved.run.unwrap(), revision: 1L, }),
    physical_start_unclaimed: !claim_exists,
    effect_start_without_checkpoint: false,
    inspection: Some({ ..saved.inspection.unwrap(), cancellation_head, }),
  }
  let observed = @publication.issue_effect_free_unpublished_run_state_wire(
    @publication.run_definition_run_id(definition).unwrap(),
    "2026-10-21T00:00:01.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    cancelled_before_start=cancellation_requested && !claim_exists,
    execution_unknown=claim_exists,
  ).unwrap()
  let prepared = prepare_client_run_state_storage_update(
    saved,
    saved,
    definition,
    None,
    observed,
    (_, _) => true,
    project_control=true,
    confirm_unclaimed_start=true,
  )
  let storage = match prepared {
    Ok(Some(value)) => value
    Ok(None) => fail("The saved Run remained current")
    Err(issue) => fail(@debug.to_string(issue))
  }
  let wire = client_saved_run_state_update_candidate_wire(storage.update)
  assert_true(wire.contains("\"physical_stop\":\"" + expected + "\""))
  if cancellation_requested && !claim_exists {
    let ordinary = prepare_client_run_state_storage_update(
        saved,
        saved,
        definition,
        None,
        observed,
        (_, _) => true,
        project_control=true,
      )
      .unwrap()
      .unwrap()
    assert_true(
      client_saved_run_state_update_candidate_wire(ordinary.update).contains(
        "\"physical_stop\":\"unknown\"",
      ),
    )
  }
}

///|
test "signed unpublished state confirms accepted cancellation before a physical claim" {
  verify_unpublished_preclaim_stop(true, false, "confirmed")
}

///|
test "signed unpublished state requires an accepted cancellation before confirming stop" {
  verify_unpublished_preclaim_stop(false, false, "unknown")
}

///|
test "signed unpublished state requires the original execution after a physical claim" {
  verify_unpublished_preclaim_stop(true, true, "unknown")
}

///|
test "Model terminal cancellation depends on the exact saved failure settlement" {
  let (definition, _) = client_saved_manifest_fixture()
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let wire = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-10-21T00:00:01.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    observed_terminal_outcome=Some(@publication.Failed),
  ).unwrap()
  let observation = @publication.prepare_run_state_observation(
    wire, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  let attempt = "sha256:" + "c".repeat(64)
  let raw = "sha256:" + "d".repeat(64)
  let state = encode_client_run_state_original(
    definition,
    None,
    observation.wire(0L).unwrap(),
    @publication.Failed,
    locator=Some(ModelFailure(attempt, raw)),
  ).unwrap()
  let original = admit_client_retained_run_state_original(
    definition,
    state.wire(),
    0L,
    observation.key(),
  ).unwrap()
  let verify_unknown = (_, _) => Err("wrong Model disposition")
  assert_true(
    original
    .model_terminal_for_cancellation(
      (candidate, evidence) => {
        if (candidate, evidence) == (attempt, raw) {
          Ok(())
        } else {
          Err("wrong Model locator")
        }
      },
      verify_unknown,
    )
    .unwrap(),
  )
  assert_true(
    original.model_terminal_for_cancellation(
      (_, _) => Err("missing settlement"),
      verify_unknown,
    )
    is Err(SavedModelObservation("missing settlement")),
  )
}
