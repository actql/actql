///|
fn verify_local_saved_run_original(
  first : SavedValuesJournalTestOriginal,
  installed : ClientLocalNodeValuesInstalledPolicy,
  first_rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let {
    preparing,
    reference,
    request,
    definition,
    intent,
    observation: source,
  } = first
  let definition_cid = @publication.publication_contract_identity(definition)
  let scope = client_request_authority_scope_cid(request)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let points : Array[(String, String, Int64)] = []
  let locator_point = ("client_run_reference_index", first_rows[2].1.key, 4096L)
  // The point selector exposes the codec ceiling. Funding uses the exact
  // observed row length and the adopted retained-intent budget.
  let submission_point = (
    "client_submitted_intents",
    preparing.key,
    2147483518L,
  )
  let run_point = ("client_runs", first_rows[1].1.key, 131072L)
  let submitted_decode : Array[ClientSubmittedJournalConstruction] = []
  let task_funding : Array[Int64] = []
  let task_decode_funding : Array[(Int32, Int32, Int32)] = []
  let refuse_task_decode = Ref(false)
  fn observe_with(rows, selected_namespace : String, fund_tasks : Bool) {
    points.clear()
    submitted_decode.clear()
    task_funding.clear()
    task_decode_funding.clear()
    fn read(table, key) {
      guard client_saved_run_reference_point_extent(
          table,
          CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Some(limit) else {
        return Err("foreign")
      }
      points.push((table, key, limit))
      match inventory_read(rows, table, key) {
        Ok(Some(row)) if row.body.length().to_int64() > limit => Err("foreign")
        observed => observed
      }
    }
    read_client_saved_run_reference_for_original(
      selected_namespace,
      scope,
      definition_cid,
      read,
      (reference, row, intent) => {
        inspect_client_local_saved_run_reference(
          reference,
          row,
          intent,
          installed.saved_policy(),
          read,
          _ => Ok(()),
          "foreign",
          fund_nested=Some((bytes, nodes, depth) => {
            task_decode_funding.push((bytes, nodes, depth))
            if refuse_task_decode.val {
              Err("no task decode workspace")
            } else {
              Ok(())
            }
          }),
        )
      },
      "foreign",
      before_construction=Some(stage => {
        submitted_decode.push(stage)
        Ok(())
      }),
      fund_task_read=Some(bytes => {
        task_funding.push(bytes)
        if fund_tasks {
          Ok(())
        } else {
          Err("no task workspace")
        }
      }),
    )
  }

  let observe = rows => observe_with(rows, namespace_id, true)
  fn verify_submitted_decode(body : Bytes) raise {
    assert_submitted_decode_handoffs(submitted_decode, 1)
    guard submitted_decode[0] is SubmittedJournalParse(bytes) &&
      submitted_decode[1] is SubmittedJournalIntent(_, intent_bytes, _, _) else {
      fail("expected original Submitted row and intent extents")
    }
    assert_eq(bytes, body.length())
    assert_eq(intent_bytes, intent.wire_bytes)
  }
  verify_saved_submitted_append_budget(reference, intent, preparing)

  // The internal exact first group still has Preparing and cannot disclose a
  // Saved snapshot before the independent outer owner settles the Submission.
  assert_true(observe(first_rows) is Err("foreign"))
  assert_eq(points, [locator_point, submission_point])
  verify_submitted_decode(preparing.body)
  let ready = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some((request, definition_cid, 0L)),
  ).unwrap()
  let settled = first_rows.copy()
  settled[3] = (
    "client_submitted_intents",
    { ..preparing, revision: preparing.revision + 1L, body: ready, },
  )
  let same_revision_preparing = settled.copy()
  same_revision_preparing[3] = (
    "client_submitted_intents",
    { ..preparing, revision: settled[3].1.revision, },
  )
  assert_true(observe(same_revision_preparing) is Err("foreign"))
  assert_eq(points, [locator_point, submission_point])
  verify_submitted_decode(preparing.body)

  let observed = observe(settled).unwrap()
  assert_eq(points, [locator_point, submission_point, run_point])
  verify_submitted_decode(ready)
  let (snapshot, policy, observation) = observed.originals()
  let submitted = client_saved_submission_row(snapshot)
  assert_eq(
    (submitted.key, submitted.revision, submitted.body),
    (preparing.key, preparing.revision + 1L, ready),
  )
  // Seed the persisted reservation for the cold Debug and historical
  // cancellation readers. The first physical start is tested by the Journal.
  let (row, _) = observed.run()
  let (unstarted, run_policy, run_observation) = decode_client_run_journal_row_with_observation_originals(
    row.body,
  ).unwrap()
  let body = client_run_journal_row_body(
    { ..unstarted, dispatch_reserved: true, },
    local_run_policy_originals=run_policy,
    run_observation_originals=run_observation,
  ).unwrap()
  let reserved_rows = settled.copy()
  reserved_rows[1] = (
    "client_runs",
    { ..row, revision: row.revision + 1L, body, },
  )
  verify_original_debug_observation(observe(reserved_rows).unwrap())
  let accepted = prepare_client_first_run_ready_mutation(
    reference,
    intent,
    (request, definition_cid, row.revision),
    preparing.revision,
    InitializeSavedObservation,
  ).unwrap()
  reserved_rows[3] = (
    accepted.target.namespace_name,
    inventory_row(
      accepted.target.key,
      accepted.body,
      revision=accepted.successor_revision(),
    ),
  )
  verify_saved_request_cancellation_transfer(first, reserved_rows)
  verify_original_request_lookup_deadline(
    reference, request, definition, intent, reserved_rows,
  )
  assert_true(observed.support() is None)
  assert_true(observed.model_original_retirement_preimage() is None)
  assert_true(task_funding.is_empty())
  assert_eq(points, [locator_point, submission_point, run_point])
  verify_submitted_decode(ready)
  assert_eq(
    client_saved_submission_run_row(snapshot).unwrap().body,
    first_rows[1].1.body,
  )
  assert_eq(source.wire().unwrap(), observation.wire().unwrap())
  let (held_row, held_run) = observed.run()
  let restored : Result[
    ClientSavedRunState?,
    ClientSavedRunStateRestoreIssue[Unit],
  ] = observed.restore_state()
  assert_true(restored is Ok(None))
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let terminal_wire = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-10-12T00:00:01.000Z",
    ["main"],
    true,
    false,
    65536,
    8192,
    64,
    observed_terminal_outcome=Some(@publication.Failed),
  ).unwrap()
  let prepared_state = @publication.prepare_run_state_observation(
    terminal_wire, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  let state_wire = prepared_state.wire(0L).unwrap()
  let state_original = prepare_client_unpublished_run_state_original(
    definition, state_wire,
  ).unwrap()
  let state_rows = settled.copy()
  let state_row = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some((request, definition_cid, 0L)),
    run_state_original=Some(state_original.wire()),
    run_state_observation=Some((0L, Some(prepared_state.key()))),
  ).unwrap()
  state_rows[1] = ("client_runs", { ..held_row, revision: 9L, })
  state_rows[3] = (
    "client_submitted_intents",
    { ..settled[3].1, body: state_row, },
  )
  let terminal = observe(state_rows).unwrap()
  let retiring = terminal.model_original_retirement_preimage().unwrap()
  assert_eq(retiring.run.key, held_row.key)
  assert_eq(retiring.run.body, held_row.body)
  assert_eq(retiring.run.revision, 9L)
  assert_eq(retiring.submission.body, state_row)
  assert_eq(
    client_local_run_policy_original_body(retiring.policy),
    client_local_run_policy_original_body(policy),
  )
  assert_false(retiring.deletion_due("2026-10-13T23:59:59.999Z"))
  assert_true(retiring.deletion_due("2026-10-14T00:00:00.000Z"))
  assert_true(retiring.deletion_due("2026-10-14T00:00:00.001Z"))
  assert_false(retiring.deletion_due("2026-99-01T00:00:00.000Z"))

  // Exercise the retirement decision with a zero payload interval. The
  // installed profile still issues its existing finite defaults.
  let start = policy.issued_at
  let profile = client_local_run_policy_profile(product_common_test_originals()).unwrap()
  let zero_policy_wire = product_wire(
    product_object([
      ("version", Json::string("actql-result-retention-policy/0.1")),
      ("retention_contract_cid", Json::string(profile.retention_contract_cid)),
      ("effective_data_policy_cid", Json::string(profile.result_policy_cid)),
      ("available_until", Json::string(start)),
      ("delete_by", Json::string(start)),
      ("extension_ceiling_at", Json::string(start)),
      (
        "metadata_retention_policy_cid",
        Json::string(profile.metadata_retention_policy_cid),
      ),
      ("metadata_delete_by", Json::string("2026-10-19T00:00:00.000Z")),
      ("clock_contract_cid", Json::string(profile.clock_contract_cid)),
    ]),
  ).unwrap()
  let zero_policy = @publication.seal_publication_contract(
    "result_retention_policy", zero_policy_wire, 8192, 512, 8,
  ).unwrap()
  let zero_retirement = {
    ..retiring,
    policy: { ..policy, retention: zero_policy, },
  }
  assert_false(zero_retirement.deletion_due("2026-10-11T23:59:59.999Z"))
  assert_true(zero_retirement.deletion_due(start))
  for
    outcome in [
      (@publication.WaitingCheckpoint, None),
      (@publication.NeedsReconciliation, None),
      (@publication.Failed, Some(@checkpoint.ResumePending)),
      (@publication.Failed, Some(@checkpoint.ResumeClaimed)),
    ] {
    let unresolved = {
      ..terminal,
      checkpoint_outcome: Some(
        (outcome.0, outcome.1, @checkpoint.ModelInvocation),
      ),
    }
    assert_true(unresolved.model_original_retirement_preimage() is None)
  }
  // After restart the latest observation can be the saved Checkpoint. Missing
  // transient execution state never makes an unresolved Model original due.
  let checkpoint_only = {
    ..terminal,
    snapshot: { ..terminal.snapshot, state_original: None, },
  }
  let nonterminal : Array[@publication.RunOutcomeStatus] = [
    Preparing,
    Running,
    WaitingCheckpoint,
    Resuming,
    NeedsReconciliation,
  ]
  for outcome in nonterminal {
    let unresolved = {
      ..checkpoint_only,
      checkpoint_outcome: Some((outcome, None, @checkpoint.ModelInvocation)),
    }
    assert_true(unresolved.model_original_retirement_preimage() is None)
    assert_true(
      unresolved.model_original_retirement_preimage(source_capture=true) is None,
    )
  }
  assert_true(checkpoint_only.model_original_retirement_preimage() is None)
  assert_true(
    checkpoint_only.model_original_retirement_preimage(source_capture=true)
    is None,
  )
  let terminal_outcomes : Array[@publication.RunOutcomeStatus] = [
    Succeeded,
    Failed,
    Cancelled,
  ]
  for outcome in terminal_outcomes {
    let closed = {
      ..checkpoint_only,
      checkpoint_outcome: Some(
        (
          outcome,
          Some(@checkpoint.ResumeCompleted),
          @checkpoint.ModelInvocation,
        ),
      ),
    }
    let retirement = closed.model_original_retirement_preimage().unwrap()
    assert_eq(retirement.run.key, retiring.run.key)
    assert_eq(retirement.run.revision, retiring.run.revision)
    assert_eq(retirement.run.body, retiring.run.body)
    assert_eq(retirement.submission.key, retiring.submission.key)
    assert_eq(retirement.submission.revision, retiring.submission.revision)
    assert_eq(retirement.submission.body, retiring.submission.body)
    assert_false(retirement.deletion_due("2026-10-13T23:59:59.999Z"))
    assert_true(retirement.deletion_due("2026-10-14T00:00:00.000Z"))
    let source = closed
      .model_original_retirement_preimage(source_capture=true)
      .unwrap()
    assert_eq(source.run.body, retiring.run.body)
    assert_eq(source.submission.body, retiring.submission.body)
  }
  let state : Result[
    ClientSavedRunState?,
    ClientSavedRunStateRestoreIssue[Unit],
  ] = observe(state_rows).unwrap().restore_state()
  let state = state.unwrap().unwrap()
  assert_eq(state.control_revision, 9L)
  assert_eq(state.state_wire, state_wire)
  assert_true(state.original.unwrap().is_unpublished_terminal())
  let unknown_wire = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-10-12T00:00:01.000Z",
    ["main"],
    true,
    false,
    65536,
    8192,
    64,
    execution_unknown=true,
  ).unwrap()
  let prepared_unknown = @publication.prepare_run_state_observation(
    unknown_wire, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  let model_state = prepare_client_dependent_model_unknown_run_state_original(
    definition,
    prepared_unknown.wire(0L).unwrap(),
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let model_row = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some((request, definition_cid, 0L)),
    run_state_original=Some(model_state.wire()),
    run_state_observation=Some((0L, Some(prepared_unknown.key()))),
  ).unwrap()
  state_rows[3] = (
    "client_submitted_intents",
    { ..state_rows[3].1, body: model_row, },
  )
  let model = observe(state_rows).unwrap()
  assert_true(model.support() is Some(SavedModelOwnerRequired))
  assert_true(model.model_original_retirement_preimage() is None)
  let deferred : Result[
    ClientSavedRunState?,
    ClientSavedRunStateRestoreIssue[Unit],
  ] = model.restore_state()
  assert_true(deferred is Err(SavedModelProofRequired))
  assert_true(
    model.restore_state(
      model=Some(((_, _) => Err("unselected"), (_, _) => Err("read lost"))),
    )
    is Err(SavedModelObservation("read lost")),
  )
  let original = inspect_client_saved_run_original(
    reference,
    held_row,
    "foreign",
    retained_identity=Some((request, definition)),
  ).unwrap()
  let (original_run, revision, original_observation) = client_saved_run_originals(
    original,
  )
  assert_eq(revision, held_row.revision)
  assert_eq(client_request_scope_cid(held_run.request), held_row.key)
  assert_eq(client_request_scope_cid(original_run.request), held_row.key)
  assert_eq(original_observation.wire().unwrap(), observation.wire().unwrap())
  assert_eq(validate_client_saved_run_original_policy(original), Ok(()))
  let constructed = Ref(false)
  assert_true(
    inspect_client_saved_run_original(
      reference,
      { ..held_row, revision: -1L, },
      "foreign",
      before_construction=Some(_ => {
        constructed.val = true
        Ok(())
      }),
    )
    is Err("foreign"),
  )
  assert_false(constructed.val)
  assert_true(
    inspect_client_saved_run_original(
      reference,
      { ..held_row, key: scope, },
      "foreign",
    )
    is Err("foreign"),
  )
  let (decoded, policy_wire, _) = decode_client_run_journal_row_with_observation_originals(
    held_row.body,
  ).unwrap()
  verify_funded_saved_policy_evidence(
    reference,
    held_row,
    decoded,
    policy_wire.unwrap(),
    observation.wire().unwrap(),
    installed,
    policy,
  )
  let read_cid = @publication.local_sdk_result_read_selection_cid(
    installed.read,
  )
  let borrowed = inspect_client_saved_run_policy_evidence(
    reference,
    held_row,
    decoded.request,
    decoded.definition,
    policy_wire.unwrap(),
    () => Ok(original_observation),
    "foreign",
  ).unwrap()
  let borrowed_policy = admit_client_saved_run_original_policy(
    borrowed,
    installed.profile,
    installed.adoption_cid,
    read_cid,
  ).unwrap()
  assert_eq(
    client_local_run_policy_original_body(borrowed_policy),
    client_local_run_policy_original_body(policy),
  )
  assert_true(
    inspect_client_saved_run_policy_evidence(
      reference,
      held_row,
      decoded.request,
      decoded.definition,
      policy_wire.unwrap(),
      () => Ok({ ..original_observation, definition_cid: scope, }),
      "foreign",
    )
    is Err("foreign"),
  )
  let incomplete = client_run_journal_row_body(
    decoded,
    local_run_policy_originals=policy_wire,
  ).unwrap()
  let invalid_observation = client_run_journal_row_body(
    decoded,
    local_run_policy_originals=policy_wire,
    run_observation_originals=Some("invalid"),
  ).unwrap()
  assert_true(
    inspect_client_saved_run_original(
      reference,
      { ..held_row, body: incomplete, },
      "row",
      invalid_observation=Some("observation"),
    )
    is Err("row"),
  )
  assert_true(
    inspect_client_saved_run_original(
      reference,
      { ..held_row, body: invalid_observation, },
      "row",
      invalid_observation=Some("observation"),
    )
    is Err("observation"),
  )
  assert_true(
    inspect_client_saved_run_original(
      reference,
      { ..held_row, body: invalid_observation, },
      "row",
    )
    is Err("row"),
  )
  let original_retention = client_local_run_policy_original_retention(policy)
  assert_eq(
    @publication.result_retention_available_until(original_retention),
    Ok("2026-10-13T00:00:00.000Z"),
  )
  let locator = settled[2]
  settled[2] = (locator.0, { ..locator.1, revision: 1L, })
  assert_true(observe(settled) is Err("foreign"))
  settled[2] = (locator.0, { ..locator.1, body: Bytes::makei(4097, _ => 65), })
  assert_true(observe(settled) is Err("foreign"))
  assert_eq(points, [locator_point])
  settled[2] = locator
  let run = settled[1]
  let (record, _, wire) = decode_client_run_journal_row_with_observation_originals(
    run.1.body,
  ).unwrap()
  let malformed = client_run_journal_row_body(
    record,
    local_run_policy_originals=Some("invalid"),
    run_observation_originals=wire,
  ).unwrap()
  settled[1] = (run.0, { ..run.1, body: malformed, })
  assert_true(observe(settled) is Err("foreign"))

  let material = "original task material"
  let material_cid = client_task_material_original_cid(material).unwrap()
  let material_keys = client_task_material_read_keys(run.1.key)
  let (_, _, original_wire) = decode_client_run_journal_row_with_observation_originals(
    run.1.body,
  ).unwrap()
  let with_material = client_run_journal_row_body(
    { ..record, task_materials_cid: Some(material_cid), },
    local_run_policy_originals=policy_wire,
    run_observation_originals=original_wire,
  ).unwrap()
  let task_rows = settled.copy()
  task_rows[1] = (run.0, { ..run.1, body: with_material, })
  assert_true(observe(task_rows) is Err("foreign"))

  let task_table = "client_task_run_materials"
  let first_slot = inventory_row(material_keys[0], @utf8.encode(material))
  let task_slot_index = task_rows.length()
  task_rows.push((task_table, first_slot))
  let original = observe(task_rows).unwrap()
  let (task_snapshot, _, _) = original.originals()
  assert_eq(
    client_saved_submission_task_materials_original(task_snapshot),
    Some(material),
  )
  assert_eq(
    points.filter(point => point.0 == task_table),
    material_keys.map(key => (task_table, key, 131072L)),
  )
  assert_eq(task_funding.length(), 3)
  assert_true(
    task_funding[0] < task_funding[1] && task_funding[1] < task_funding[2],
  )

  assert_true(
    observe_with(task_rows, namespace_id, false) is Err("no task workspace"),
  )
  assert_false(points.any(point => point.0 == task_table))

  task_rows[task_slot_index] = (
    task_table,
    { ..first_slot, body: b"altered  task material", },
  )
  assert_true(observe(task_rows) is Err("foreign"))
  task_rows[task_slot_index] = (task_table, first_slot)
  let excess = task_rows.copy()
  excess.push((task_table, inventory_row(material_keys[3], b"unexpected")))
  assert_true(observe(excess) is Err("foreign"))

  task_rows[2] = (locator.0, { ..locator.1, revision: 1L, })
  assert_true(observe(task_rows) is Err("foreign"))
  assert_false(points.any(point => point.0 == task_table))

  let foreign_locator = client_saved_run_reference_locator_key(
    "foreign", scope, definition_cid,
  )
  task_rows[2] = (locator.0, { ..locator.1, key: foreign_locator, })
  assert_true(observe_with(task_rows, "foreign", true) is Err("foreign"))
  assert_false(points.any(point => point.0 == task_table))
  assert_true(task_funding.is_empty())

  let foreign_input = derive_client_request_identity(
    {
      program_definition_cid: client_request_program_cid(request),
      parameter_values_cid: client_request_parameters_cid(request),
    },
    scope,
    client_request_caller_id(request),
    client_submitted_intent_cid(intent),
  ).unwrap()
  assert_true(
    client_request_input_cid(foreign_input) !=
    source_free_caller_input_intent_cid(),
  )
  assert_eq(client_request_scope_cid(foreign_input), run.1.key)
  let foreign_policy = bind_client_local_run_policy_original(
    installed.profile,
    reference,
    foreign_input,
    definition,
    original_retention,
    client_local_run_policy_original_issued_at(policy),
    installed.adoption_cid,
    read_cid,
  ).unwrap()
  let foreign_policy_wire = @utf8.decode(
    client_local_run_policy_original_body(foreign_policy),
  )
  let foreign_body = client_run_journal_row_body(
    {
      ..record,
      request: foreign_input,
      task_materials_cid: Some(material_cid),
    },
    local_run_policy_originals=Some(foreign_policy_wire),
    run_observation_originals=original_wire,
  ).unwrap()
  let foreign_run = { ..run.1, body: foreign_body, }
  let valid_foreign = inspect_client_saved_run_original(
    reference, foreign_run, "foreign",
  ).unwrap()
  assert_true(
    admit_client_saved_run_original_policy(
      valid_foreign.policy_evidence(),
      installed.profile,
      installed.adoption_cid,
      read_cid,
    )
    is Ok(_),
  )
  let other_intent = prepare_client_submitted_intent(
    (
      #|{"kind":"aql","input":{"format":"sql","text":"SELECT 2 AS n"},"parameters":null}
    ),
    65536,
    8192,
    64,
  ).unwrap()
  assert_false(
    captured_task_input_matches_submission(foreign_input, other_intent),
  )
  fn replace_submitted_intent(selected : ClientSubmittedIntent) {
    let body = client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      selected,
      run_admission=Some((foreign_input, definition_cid, 0L)),
    ).unwrap()
    task_rows[3] = (settled[3].0, { ..settled[3].1, body, })
  }
  task_rows[2] = locator
  task_rows[1] = (run.0, foreign_run)
  replace_submitted_intent(other_intent)
  assert_true(observe(task_rows) is Err("foreign"))
  assert_false(points.any(point => point.0 == task_table))
  assert_true(task_funding.is_empty())
  assert_true(task_decode_funding.is_empty())

  // The matching intent can acquire its own Task slots, but a byte-authentic
  // non-codec body must still fail instead of becoming an unsupported Run.
  replace_submitted_intent(intent)
  assert_true(observe(task_rows) is Err("foreign"))
  assert_eq(points.filter(point => point.0 == task_table).length(), 4)
  assert_eq(task_decode_funding, [(material.length(), 32, 2)])
  refuse_task_decode.val = true
  assert_true(observe(task_rows) is Err("no task decode workspace"))
  assert_eq(task_decode_funding, [(material.length(), 32, 2)])
  refuse_task_decode.val = false

  let cancel_id = "values-cancel"
  let cancellation_key = client_cancellation_journal_index(
    namespace_id, scope, cancel_id,
  ).unwrap()
  let cancellation = client_cancellation_journal_row_body({
    namespace_id,
    cancel_id,
    expected_revision: 0,
    request,
    definition,
    identity: prepare_client_cancellation_identity(
      namespace_id, scope, cancel_id, definition, 0,
    ).unwrap(),
    action: AcceptCancellation,
    observed_revision: 1L,
  }).unwrap()
  let (record, policy, wire) = decode_client_run_journal_row_with_observation_originals(
    run.1.body,
  ).unwrap()
  let cancelled = client_run_journal_row_body(
    {
      ..record,
      cancellation_head: Some({
        record_key: cancellation_key,
        observed_revision: 1L,
      }),
    },
    local_run_policy_originals=policy,
    run_observation_originals=wire,
  ).unwrap()
  settled[1] = (run.0, { ..run.1, revision: 1L, body: cancelled, })
  settled.push(
    ("client_cancellations", inventory_row(cancellation_key, cancellation)),
  )
  settled.push(
    (
      "client_cancel_originals",
      inventory_row(cancellation_key, @utf8.encode(@sha.hex(cancellation))),
    ),
  )
  let (unclaimed, _, _) = observe(settled).unwrap().originals()
  assert_true(unclaimed.physical_start_unclaimed)
  assert_eq(points, [
    locator_point,
    submission_point,
    run_point,
    ("client_cancellations", cancellation_key, 262144L),
    ("client_cancel_originals", cancellation_key, 64L),
  ])
  let claimed = client_run_journal_row_body(
    {
      ..record,
      dispatch_reserved: true,
      physical_start_claimed: true,
      source_progress: Some("[]"),
      cancellation_head: Some({
        record_key: cancellation_key,
        observed_revision: 1L,
      }),
    },
    local_run_policy_originals=policy,
    run_observation_originals=wire,
  ).unwrap()
  settled[1] = (run.0, { ..run.1, revision: 1L, body: claimed, })
  let (claimed, _, _) = observe(settled).unwrap().originals()
  assert_false(claimed.physical_start_unclaimed)
}

///|
fn verify_saved_submitted_append_budget(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  preparing : ClientJournalPhysicalRow,
) -> Unit raise {
  let intent_bytes = intent.wire_bytes.to_int64()
  let issued = inventory_row("issued", b"0")
  let usage = inventory_row("retained", b"0:0")
  let quotes : Array[Int32] = []
  fn append(adopted_bytes : Int64) {
    prepare_client_submitted_journal_append(
      reference,
      intent,
      @request_scope.Admissible,
      8,
      (_, _) => Err("unexpected inventory scan"),
      (table, key) => {
        match (table, key) {
          ("client_submitted_intent_custody", "issued") => Ok(Some(issued))
          ("client_submitted_intents", id) if id == preparing.key => Ok(None)
          _ => Err("unexpected point")
        }
      },
      _ => Err("unexpected retained intent"),
      _ => Err("unexpected Run"),
      "foreign",
      usage=Some(() => Ok(Some(usage))),
      before_construction=Some((bytes, _, _) => {
        quotes.push(bytes)
        Ok(())
      }),
      max_retained_intent_bytes=adopted_bytes,
    )
  }
  assert_true(append(intent_bytes - 1L) is Err(CapacityExceeded))
  assert_true(quotes.is_empty())
  guard append(intent_bytes) is Ok(Append(plan)) else {
    fail("adopted capacity must fund the exact original intent")
  }
  let (key, body, _, _) = client_submitted_journal_append_rows(plan)
  assert_eq((key, body), (preparing.key, preparing.body))
  assert_true(quotes.any(bytes => bytes >= preparing.body.length()))
  assert_true(quotes.all(bytes => bytes < CLIENT_SUBMITTED_JOURNAL_BODY_BYTES))
  let (revision, charged) = client_submitted_journal_append_usage(plan).unwrap()
  assert_eq(revision, usage.revision)
  assert_eq(
    client_submitted_journal_usage(inventory_row("retained", charged), 1, 8).unwrap(),
    intent_bytes,
  )
}

///|
fn verify_funded_saved_policy_evidence(
  reference : ClientSubmissionReferenceRecord,
  original_row : ClientJournalPhysicalRow,
  original_run : ClientRunJournalEncoding,
  policy_wire : String,
  observation_wire : String,
  installed : ClientLocalNodeValuesInstalledPolicy,
  policy : ClientLocalRunPolicyOriginal,
) -> Unit raise {
  // Fill the opaque publication field just below the legacy aggregate bound.
  // The independently valid observation takes the full canonical row over it.
  let run = { ..original_run, publication_policy_originals: Some(""), }
  let legacy = client_run_journal_row_body(
    run,
    local_run_policy_originals=Some(policy_wire),
  ).unwrap()
  let companion = "x".repeat(
    CLIENT_RUN_JOURNAL_BODY_BYTES - legacy.length() - 64,
  )
  let body = client_run_journal_row_body(
    { ..run, publication_policy_originals: Some(companion), },
    local_run_policy_originals=Some(policy_wire),
    run_observation_originals=Some(observation_wire),
    measure_construction=true,
    before_construction=Some((extent, _, _) => {
      if extent <= 2 * CLIENT_RUN_JOURNAL_BODY_BYTES {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    }),
  ).unwrap()
  assert_true(body.length() > CLIENT_RUN_JOURNAL_BODY_BYTES)
  let row = { ..original_row, body, }
  let quotes : Array[Int32] = []
  let (decoded, policy_wire, observation_wire, _, _) = decode_native_client_run_journal_row_with_checkpoint_companion(
    body,
    Some((run.request, run.definition)),
    before_construction=Some(stage => {
      let extent = match stage {
        RunJournalParse(bytes)
        | RunJournalCanonical(bytes, _, _, _)
        | RunJournalDefinition(bytes, _, _, _, _)
        | RunJournalRetained(bytes, _, _, _) => bytes
      }
      quotes.push(extent)
      if extent == body.length() {
        Ok(())
      } else {
        Err(CustodyLost)
      }
    }),
  ).unwrap()
  assert_true(!quotes.is_empty())
  let observed = restore_client_run_observation_originals_wire(
    decoded.definition,
    observation_wire.unwrap(),
    CLIENT_RUN_JOURNAL_BODY_BYTES,
    8192,
    64,
    program=Some(client_request_program_cid(decoded.request)),
  ).unwrap()
  let evidence = inspect_client_saved_run_policy_evidence(
    reference,
    row,
    decoded.request,
    decoded.definition,
    policy_wire.unwrap(),
    () => Ok(observed),
    "foreign",
  ).unwrap()
  let admitted = admit_client_saved_run_original_policy(
    evidence,
    installed.profile,
    installed.adoption_cid,
    @publication.local_sdk_result_read_selection_cid(installed.read),
  ).unwrap()
  assert_eq(
    client_local_run_policy_original_body(admitted),
    client_local_run_policy_original_body(policy),
  )
  let cold_constructed = Ref(false)
  assert_true(
    inspect_client_saved_run_original(
      reference,
      row,
      "cold",
      before_construction=Some(_ => {
        cold_constructed.val = true
        Ok(())
      }),
    )
    is Err("cold"),
  )
  assert_false(cold_constructed.val)
}

///|
fn verify_original_request_lookup_deadline(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  intent : ClientSubmittedIntent,
  rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let scope = client_request_authority_scope_cid(request)
  let caller = client_request_caller_id(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let intent_cid = client_submitted_intent_cid(intent)
  let observed_at = "2026-11-30T07:05:30.559Z"
  let expiry = "2026-12-07T07:05:30.559Z"
  let requested = []
  let deadline = prepare_client_request_lookup_deadline(
    reference,
    request,
    definition_cid,
    observed_at,
    (bytes, nodes, depth) => {
      requested.push((bytes, nodes, depth))
      Ok(())
    },
  ).unwrap()
  assert_eq(requested, [(168, 1, 0)])
  assert_eq(deadline.target.key, client_request_scope_cid(request))
  assert_eq(deadline.expected_revision, None)
  assert_eq(deadline.body.length(), 168)
  assert_true(
    prepare_client_request_lookup_deadline(
      reference,
      request,
      definition_cid,
      observed_at,
      (_, _, _) => Err(CapacityExceeded),
    )
    is Err(CapacityExceeded),
  )
  let points : Array[(String, String, Int64)] = []
  fn lookup(data, selected_namespace, selected_intent) {
    points.clear()
    read_client_request_lookup_deadline(
      selected_namespace,
      scope,
      caller,
      (table, key, bound) => {
        points.push((table, key, bound))
        inventory_read(data, table, key)
      },
      _ => Ok(()),
      _ => Ok(()),
      "custody",
      expected_intent=Some(selected_intent),
    )
  }
  assert_eq(lookup([], namespace_id, intent_cid), Ok(None))
  assert_eq(
    read_client_request_lookup_deadline(
      namespace_id,
      scope,
      "界".repeat(100),
      (_, _, _) => abort("invalid caller ID must not read"),
      _ => Ok(()),
      _ => Ok(()),
      "custody",
    ),
    Ok(None),
  )
  assert_eq(lookup(rows, namespace_id, intent_cid), Err("custody"))
  let found = rows.copy()
  let original = inventory_row(deadline.target.key, deadline.body)
  let table = deadline.target.namespace_name
  found.push((table, original))
  assert_eq(
    lookup(found, namespace_id, intent_cid),
    Ok(Some((definition_cid, expiry))),
  )
  assert_eq(points, [
    (table, original.key, 168L),
    ("client_runs", original.key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()),
    (
      "client_submitted_intents",
      caller,
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
    ),
  ])
  assert_eq(
    read_client_request_lookup_deadline(
      namespace_id,
      scope,
      caller,
      (table, key, _) => {
        if table == "client_runs" {
          Err("physical")
        } else {
          inventory_read(found, table, key)
        }
      },
      _ => Ok(()),
      _ => Ok(()),
      "custody",
    ),
    Err("physical"),
  )
  assert_eq(lookup(found, "other", intent_cid), Ok(None))
  assert_eq(
    lookup(found, namespace_id, "sha256:" + "f".repeat(64)),
    Err("custody"),
  )
  found[found.length() - 1] = (table, { ..original, revision: 1L, })
  assert_eq(lookup(found, namespace_id, intent_cid), Err("custody"))
  let foreign = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "foreign-ready",
  ).unwrap()
  let foreign_body = client_request_lookup_deadline_body(
    foreign, definition_cid, expiry,
  )
  assert_eq(foreign_body.length(), original.body.length())
  found[found.length() - 1] = (table, { ..original, body: foreign_body, })
  assert_eq(lookup(found, namespace_id, intent_cid), Err("custody"))
}
