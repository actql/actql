///|
fn debug_park_from_wire(wire : String) -> ClientDebugPark? {
  let node = @source.parse_json(wire, {
    max_input_bytes: 131072,
    max_nodes: 32,
    max_depth: 4,
  }).unwrap()
  let cursor = @decode.admit(node, {
    max_nodes: 32,
    max_depth: 4,
    max_string_bytes: 131072,
    max_total_string_bytes: 131072,
  }).unwrap()
  decode_client_debug_park(cursor)
}

///|
// Exercise the storage plan with the reserved Run from the existing Saved
// Read fixture. The public fixture separately admits and owns its Debug Run.
fn verify_combined_debug_write_plan(
  reserved : ClientLocalSavedRunOriginal,
  dispatch : ClientLocalNodeValuesObservedStartStep,
  read_before_resume : (String, String, Int64) -> Result[
    ClientJournalPhysicalRow?,
    String,
  ],
) -> Unit raise {
  let (row, run) = reserved.run()
  let reference = reserved.snapshot.record.reference
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let (created, _) = @publication.run_definition_lifetime(run.definition).unwrap()
  let intent = prepare_client_submitted_intent(
    "{\"executionProfile\":\"debug\",\"input\":{\"text\":\"SELECT 1\"},\"kind\":\"aql\",\"parameters\":null}",
    4096, 64, 8,
  ).unwrap()
  let record = { ..reserved.snapshot.record, intent, }
  let submission = {
    ..reserved.snapshot.submission,
    body: client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
      run_admission=record.run_admission,
    ).unwrap(),
  }
  let saved = {
    ..reserved,
    snapshot: { ..reserved.snapshot, record, submission, },
  }
  assert_true(client_local_saved_values_resume(saved) is None)
  let deadline = prepare_client_request_lookup_deadline(
    reference,
    run.request,
    definition_cid,
    created,
    (_, _, _) => Ok(()),
  ).unwrap()
  let deadline = {
    key: deadline.target.key,
    revision: 0L,
    body: deadline.body,
  }
  let boundary : ClientCombinedDebugBoundary = {
    step_id: Some("sha256:" + "a".repeat(64)),
    logical_map_cid: Some("sha256:" + "b".repeat(64)),
    task: None,
  }
  fn park(current, original) {
    prepare_client_combined_debug_park(
      saved,
      original,
      boundary,
      created,
      row.revision.to_int(),
      current,
      (_, _, _) => Ok(()),
    )
  }
  assert_true(park(() => false, deadline) is Err(CombinedDebugResumeDenied))
  assert_true(
    park(() => true, { ..deadline, body: b"foreign", })
    is Err(CombinedDebugResumeChanged),
  )
  let (write, original_park) = park(() => true, deadline).unwrap()
  let observed_start = saved.debug_observation()
  assert_true(
    observed_start.select_park(reference, deadline, boundary, created) ==
    Ok(original_park),
  )
  assert_true(
    observed_start.select_park(
      reference,
      deadline,
      boundary,
      original_park.expires_at,
    )
    is Err(CombinedDebugResumeExpired),
  )
  assert_true(
    observed_start.select_park(
      reference,
      { ..deadline, key: "foreign", },
      boundary,
      created,
    )
    is Err(CombinedDebugResumeChanged),
  )
  let parked = write.exact_replacement.unwrap()
  assert_eq(parked.revision, row.revision + 1L)
  assert_true(parked.body.length() - row.body.length() <= 270)
  assert_eq(write.guards.map(guarded => guarded.row.body), [
    row.body,
    submission.body,
    deadline.body,
  ])
  assert_true(write.mutations.is_empty())
  let decoded = decode_client_run_journal_row_with_observation_originals(
      parked.body,
    ).unwrap().0
  let saved_park = {
    ..saved,
    original: { ..saved.original, run: decoded, },
    snapshot: {
      ..saved.snapshot,
      run: Some({ ..row, revision: parked.revision, body: parked.body, }),
    },
  }
  assert_true(
    read_client_combined_debug_park(saved_park, created, () => true).unwrap() ==
    Some((parked.revision.to_int(), original_park)),
  )
  assert_true(
    read_client_combined_debug_park(saved_park, original_park.expires_at, () => {
      true
    }).unwrap()
    is None,
  )
  assert_true(
    read_client_combined_debug_park(
      saved_park,
      original_park.expires_at,
      () => true,
      refuse_expired=true,
    )
    is Err(CombinedDebugResumeExpired),
  )
  assert_true(client_local_saved_values_resume(saved_park) is None)
  let clock_reads = Ref(0)
  let at = client_debug_park_timestamp(created).unwrap()
  let expires = client_debug_park_timestamp(original_park.expires_at).unwrap()
  let clock = () => {
    clock_reads.val += 1
    at
  }
  let fund = (_, _, _) => true
  assert_true(
    inspect_client_combined_debug_park(saved, clock, clock, () => true, fund).unwrap()
    is None,
  )
  assert_true(
    inspect_client_combined_debug_park(
      saved_park,
      clock,
      clock,
      () => false,
      fund,
    )
    is Err(CombinedDebugResumeDenied),
  )
  assert_eq(clock_reads.val, 0)
  let wire = inspect_client_combined_debug_park(
      saved_park,
      clock,
      () => at,
      () => true,
      fund,
    )
    .unwrap()
    .unwrap()
  assert_true(
    wire.contains("\"next_step_id\":\"" + boundary.step_id.unwrap() + "\""),
  )
  let observed = saved_park.debug_observation()
  assert_true(observed.unstarted_entry() == Some(original_park))
  assert_true(observed_start.unstarted_entry() is None)
  assert_true(
    { ..observed, run: { ..observed.run, physical_start_claimed: true, }, }.unstarted_entry()
    is None,
  )
  let inspect = (observation : ClientJournalDebugObservation, floor) => {
    observation.inspect_park(() => at, () => floor, () => true, fund, _ => false)
  }
  assert_eq(inspect(observed, at), Ok(Some(wire)))
  assert_eq(inspect(observed, expires), Ok(None))
  let started = { ..observed.run, physical_start_claimed: true, }
  assert_eq(
    inspect({ ..observed, run: started, }, at),
    Err(CombinedDebugResumeChanged),
  )
  let authorized = Ref(true)
  assert_true(
    inspect_client_combined_debug_park(
      saved_park,
      clock,
      () => at,
      () => authorized.val,
      (_, _, _) => {
        authorized.val = false
        true
      },
    )
    is Err(CombinedDebugResumeDenied),
  )
  assert_true(
    inspect_client_combined_debug_park(
      saved_park,
      clock,
      () => expires,
      () => true,
      fund,
    ).unwrap()
    is None,
  )
  let namespace_name = @publication.run_definition_namespace(run.definition).unwrap()
  let scope = client_request_authority_scope_cid(run.request)
  fn command_for(scope) {
    @publication.seal_run_evidence_value(
      "control_command",
      "{\"version\":\"actql-control-command/0.1\",\"operation\":\"resume\",\"operation_id\":\"one\",\"run_ref\":{\"namespaceId\":\"" +
      namespace_name +
      "\",\"authorityScopeCid\":\"" +
      scope +
      "\",\"runDefinitionCid\":\"" +
      definition_cid +
      "\"},\"expected_control_revision\":" +
      parked.revision.to_string() +
      ",\"interval\":{\"until\":\"terminal\",\"guards\":null}}",
      4096,
      64,
      8,
    ).unwrap()
  }
  let command = command_for(scope)
  let foreign_scope = if scope == "sha256:" + "f".repeat(64) {
    "sha256:" + "e".repeat(64)
  } else {
    "sha256:" + "f".repeat(64)
  }
  assert_false(observed.matches_resume(command_for(foreign_scope)))
  let (resume_plan, entry) = prepare_client_combined_debug_resume(
    saved_park,
    command,
    created,
    () => true,
    (_, _, _) => Ok(()),
  ).unwrap()
  let restored = resume_plan.exact_replacement.unwrap()
  let entry = entry.unwrap()
  assert_true(entry.matches_dispatch(row))
  assert_false(entry.matches_dispatch({ ..row, key: "another-run", }))
  assert_false(entry.matches_dispatch({ ..row, revision: row.revision + 1L, }))
  assert_false(entry.matches_dispatch({ ..row, body: parked.body, }))
  assert_eq(restored.original.row.body, parked.body)
  assert_eq(restored.body, row.body)
  guard resume_plan.mutations is [receipt] else {
    fail("the accepted resume must write exactly one receipt")
  }
  assert_eq(receipt.target.namespace_name, "client_run_control_receipts")
  assert_eq(receipt.target.key, row.key + "/" + parked.revision.to_string())
  assert_true(receipt.expected_revision is None)
  assert_true(observed.matches_resume(command))
  assert_false(
    { ..observed, revision: parked.revision + 1L, }.matches_resume(command),
  )
  let selected = observed.resume_receipt(command, created, () => true).unwrap()
  assert_eq(selected.target.key, receipt.target.key)
  assert_eq(selected.body, receipt.body)
  assert_true(
    observed.resume_receipt(command, original_park.expires_at, () => true)
    is Err(CombinedDebugResumeExpired),
  )
  assert_true(
    { ..observed, revision: parked.revision + 1L, }.resume_receipt(
      command,
      created,
      () => true,
    )
    is Err(CombinedDebugResumeChanged),
  )
  let checks = Ref(0)
  assert_true(
    observed.resume_receipt(command, created, () => {
      checks.val += 1
      checks.val == 1
    })
    is Err(CombinedDebugResumeDenied),
  )
  let matches_run = (table, key, revision, body) => {
    table == "client_runs" &&
    key == row.key &&
    revision == restored.revision &&
    body == restored.body
  }
  assert_false(resume_plan.matches_successor(matches_run))
  assert_true(
    resume_plan.matches_successor((table, key, revision, body) => {
      matches_run(table, key, revision, body) ||
      (
        table == receipt.target.namespace_name &&
        key == receipt.target.key &&
        revision == 0L &&
        body == receipt.body
      )
    }),
  )
  let pending = { ..dispatch.selected.pending, intent, }
  let dispatch = {
    ..dispatch,
    selected: { ..dispatch.selected, pending, },
    submission,
  }
  let observed_receipt = Ref(None)
  fn read_after_resume(table, key, limit) {
    let retained = if table == "client_runs" && key == row.key {
      Some({ ..row, revision: restored.revision, body: restored.body, })
    } else if table == "client_submitted_intents" && key == submission.key {
      Some(submission)
    } else if table == receipt.target.namespace_name &&
      key == receipt.target.key {
      observed_receipt.val
    } else {
      return read_before_resume(table, key, limit)
    }
    Ok(retained)
  }
  fn physical(entry) {
    prepare_client_local_node_values_start_step(
      pending,
      pending.request,
      true,
      pending.publication,
      read_after_resume,
      _ => Ok(()),
      _ => Ok(()),
      (_, _, _) => Ok(()),
      "foreign",
      dispatch=Some(dispatch),
      debug_entry=entry,
    )
  }
  assert_true(physical(None) is Err(ChangedOriginal))
  // Preparing the claim offers the receipt guard to the Write without re-reading it.
  let claimed = physical(Some(entry)).unwrap()
  let (guards, before, claimed_body) = client_local_node_values_start_step_rows(
    claimed,
  )
  assert_true(
    guards.any(guarded => {
      guarded.namespace_name == receipt.target.namespace_name &&
      guarded.row.key == receipt.target.key &&
      guarded.row.revision == 0L &&
      guarded.row.body == receipt.body
    }),
  )
  fn read_after_claim(table, key, limit) {
    if table == "client_runs" && key == before.key {
      Ok(
        Some({ ..before, revision: before.revision + 1L, body: claimed_body, }),
      )
    } else {
      read_after_resume(table, key, limit)
    }
  }
  fn observe_claim() {
    observe_client_local_node_values_start_step(
      claimed,
      reference,
      read_after_claim,
      _ => Ok(()),
      "foreign",
    )
  }
  assert_true(observe_claim() is Err("foreign"))
  observed_receipt.val = Some({ ..entry.receipt.row, body: b"another receipt", })
  assert_true(observe_claim() is Err("foreign"))
  observed_receipt.val = Some(entry.receipt.row)
  assert_true(observe_claim() is Ok(_))
  guard pending.companion is Compiled(compiled) else {
    fail("expected a compiled Run")
  }
  let sample = client_local_node_values_sample_start(
    claimed,
    compiled,
    boundary.step_id.unwrap(),
    boundary.logical_map_cid.unwrap(),
    (_, _, _) => true,
  ).unwrap()
  assert_eq(sample.target.namespace_name, CLIENT_RELATION_SAMPLE_STARTS)
  assert_eq(sample.target.key, row.key)
  let start = decode_client_relation_sample_start(sample.body).unwrap()
  assert_eq(start.start_revision.to_int64(), restored.revision + 1L)
  assert_eq(start.submitted_intent_cid, client_submitted_intent_cid(intent))
}

///|
test "Debug park fits the approved entry and task bounds and round-trips" {
  let entry : ClientDebugPark = {
    paused_at: "2099-12-31T23:59:59.998Z",
    expires_at: "2099-12-31T23:59:59.999Z",
    step_id: Some("sha256:" + "a".repeat(64)),
    logical_map_cid: Some("sha256:" + "b".repeat(64)),
    task: None,
  }
  let task : ClientDebugTaskPark = {
    start_revision: 2147483644,
    control_revision: 2147483644,
    committed_generation: 2147483647,
    next_step_id: Some("sha256:" + "c".repeat(64)),
  }
  let run = journal_encoding_original()
  let unparked = client_run_journal_row_body(run).unwrap()
  assert_eq(
    client_run_journal_row_body({ ..run, debug_park: None, }).unwrap(),
    unparked,
  )
  for
    park in [
      entry,
      { ..entry, step_id: None, logical_map_cid: None, },
      { ..entry, task: Some(task), },
      { ..entry, task: Some({ ..task, next_step_id: None, }), },
    ] {
    assert_true(park.valid())
    let writer = @encode.writer(131072, 32, 4)
    write_client_debug_park(writer, park)
    assert_true(debug_park_from_wire(@encode.finish(writer)) == Some(park))
    let body = client_run_journal_row_body({ ..run, debug_park: Some(park), }).unwrap()
    let maximum_added_bytes = if park.task is None { 270 } else { 460 }
    assert_true(body.length() - unparked.length() <= maximum_added_bytes)
    let retained = decode_client_run_journal_row(body).unwrap()
    assert_true(retained.debug_park == Some(park))
    assert_eq(
      client_run_journal_row_body({ ..retained, debug_park: None, }).unwrap(),
      unparked,
    )
  }
}

///|
test "Debug park refuses mismatched map and step, reversed times and extra fields" {
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.999Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.998Z\",\"step_id\":\"sha256:" +
      "a".repeat(64) +
      "\"}",
    )
    is None,
  )
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.998Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.999Z\",\"step_id\":null}",
    )
    is None,
  )
  assert_true(
    debug_park_from_wire(
      "{\"expires_at\":\"2099-12-31T23:59:59.999Z\",\"logical_map_cid\":null,\"paused_at\":\"2099-12-31T23:59:59.998Z\",\"step_id\":null,\"unknown\":null}",
    )
    is None,
  )
}
