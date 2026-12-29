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
// Exercise the same selectors the Native Journal uses for the reserved Run.
fn verify_original_debug_observation(
  reserved : ClientLocalSavedRunOriginal,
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
  let observed_start : ClientJournalDebugObservation = {
    run,
    revision: row.revision,
    intent,
    state: None,
  }
  let original_park = observed_start
    .select_park(reference, deadline, boundary, created)
    .unwrap()
  assert_true(
    observed_start.select_park(
      reference,
      { ..deadline, body: b"foreign", },
      boundary,
      created,
    )
    is Err(CombinedDebugResumeChanged),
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
  let parked = { ..run, debug_park: Some(original_park), }
  let (_, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    row.body,
  ).unwrap()
  let body = client_run_journal_row_body(
    parked,
    local_run_policy_originals=policy,
    run_observation_originals=observation,
  ).unwrap()
  assert_true(body.length() - row.body.length() <= 270)
  let parked = decode_client_run_journal_row_with_observation_originals(body).unwrap().0
  let parked_revision = row.revision + 1L
  let observed = { ..observed_start, run: parked, revision: parked_revision, }
  assert_true(
    observed.read_park(created, () => true).unwrap() ==
    Some((parked_revision.to_int(), original_park)),
  )
  assert_true(
    observed.read_park(original_park.expires_at, () => true) is Ok(None),
  )
  assert_true(
    observed.read_park(
      original_park.expires_at,
      () => true,
      refuse_expired=true,
    )
    is Err(CombinedDebugResumeExpired),
  )
  let saved_park = {
    ..saved,
    original: { ..saved.original, run: parked, },
    snapshot: {
      ..saved.snapshot,
      run: Some({ ..row, revision: parked_revision, body, }),
    },
  }
  assert_true(client_local_saved_values_resume(saved_park) is None)
  let clock_reads = Ref(0)
  let at = client_debug_park_timestamp(created).unwrap()
  let expires = client_debug_park_timestamp(original_park.expires_at).unwrap()
  let clock = () => {
    clock_reads.val += 1
    at
  }
  let fund = (_, _, _) => true
  assert_eq(
    observed_start.inspect_park(clock, clock, () => true, fund, _ => false),
    Ok(None),
  )
  assert_eq(
    observed.inspect_park(clock, clock, () => false, fund, _ => false),
    Err(CombinedDebugResumeDenied),
  )
  assert_eq(clock_reads.val, 0)
  let wire = observed
    .inspect_park(clock, () => at, () => true, fund, _ => false)
    .unwrap()
    .unwrap()
  assert_true(
    wire.contains("\"next_step_id\":\"" + boundary.step_id.unwrap() + "\""),
  )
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
    observed.inspect_park(
      clock,
      () => at,
      () => authorized.val,
      (_, _, _) => {
        authorized.val = false
        true
      },
      _ => false,
    )
    is Err(CombinedDebugResumeDenied),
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
      parked_revision.to_string() +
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
  let receipt = observed.resume_receipt(command, created, () => true).unwrap()
  assert_eq(receipt.target.namespace_name, "client_run_control_receipts")
  assert_eq(receipt.target.key, row.key + "/" + parked_revision.to_string())
  assert_true(receipt.expected_revision is None)
  assert_true(observed.matches_resume(command))
  assert_false(
    { ..observed, revision: parked_revision + 1L, }.matches_resume(command),
  )
  assert_true(
    observed.resume_receipt(command, original_park.expires_at, () => true)
    is Err(CombinedDebugResumeExpired),
  )
  assert_true(
    { ..observed, revision: parked_revision + 1L, }.resume_receipt(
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
  let control = boundary.step_id.unwrap()
  let profile = boundary.logical_map_cid.unwrap()
  let start_revision = parked_revision + 2L
  let sample = client_relation_sample_start_write(
    run.request,
    run.definition,
    intent,
    start_revision,
    control,
    profile,
    fund,
  ).unwrap()
  assert_eq(sample.target.namespace_name, CLIENT_RELATION_SAMPLE_STARTS)
  assert_eq(sample.target.key, row.key)
  assert_true(sample.expected_revision is None)
  assert_true(
    decode_client_relation_sample_start(sample.body) ==
    Some({
      run_definition_cid: definition_cid,
      authority_scope_cid: scope,
      submitted_intent_cid: client_submitted_intent_cid(intent),
      control_admission_cid: control,
      resolved_profile_cid: profile,
      namespace_id: namespace_name,
      start_revision: start_revision.to_int(),
    }),
  )
  assert_true(
    client_relation_sample_start_write(
      run.request,
      run.definition,
      intent,
      start_revision,
      control,
      profile,
      (bytes, _, _) => bytes < sample.body.length(),
    )
    is None,
  )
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
