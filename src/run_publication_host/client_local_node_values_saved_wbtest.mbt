///|
fn verify_node_values_saved_originals(
  first : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  first_rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let (preparing, reference, request, definition, intent, source) = client_local_node_values_admission_originals(
    first,
  )
  let definition_cid = @publication.publication_contract_identity(definition)
  let scope = client_request_authority_scope_cid(request)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let points : Array[(String, Int64)] = []
  fn observe(rows) {
    points.clear()
    read_client_local_node_values_saved(
      namespace_id,
      scope,
      definition_cid,
      installed,
      (table, key, limit) => {
        points.push((table, limit))
        inventory_read(rows, table, key)
      },
      _ => Ok(()),
      _ => Ok(()),
      "foreign",
    )
  }

  // The internal exact first group still has Preparing and cannot disclose a
  // Saved snapshot before the independent outer owner settles the Submission.
  assert_true(observe(first_rows) is Err("foreign"))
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
  let observed = observe(settled).unwrap()
  assert_eq(points, [
    ("client_run_reference_index", 4096L),
    ("client_submitted_intents", 262144L),
    ("client_runs", 131072L),
  ])
  let (snapshot, policy, observation) = client_local_node_values_saved_originals(
    observed,
  )
  assert_eq(
    client_saved_submission_run_row(snapshot).unwrap().body,
    first_rows[1].1.body,
  )
  assert_eq(source.wire().unwrap(), observation.wire().unwrap())
  let held_row = client_saved_submission_run_row(snapshot).unwrap()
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
  assert_eq(points, [("client_run_reference_index", 4096L)])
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
  assert_true(observe(settled) is Ok(_))
  assert_eq(points, [
    ("client_run_reference_index", 4096L),
    ("client_submitted_intents", 262144L),
    ("client_runs", 131072L),
    ("client_cancellations", 262144L),
    ("client_cancel_originals", 64L),
  ])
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
  let quotes : Array[Int] = []
  let (decoded, policy_wire, observation_wire, _, _) = decode_native_client_run_journal_row_with_checkpoint_companion(
    body,
    Some((run.request, run.definition)),
    before_construction=Some(stage => {
      let extent = match stage {
        RunJournalParse(bytes)
        | RunJournalCanonical(bytes, _, _, _)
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
  assert_eq(observed.wire().unwrap(), observation_wire.unwrap())
  assert_true(
    client_saved_run_reference_matches_row(
      reference,
      decoded.request,
      row.key,
      row.revision,
      row.body.length(),
    ),
  )
  let admitted = admit_client_local_run_policy_original(
    @utf8.encode(policy_wire.unwrap()),
    installed.profile,
    reference,
    decoded.request,
    decoded.definition,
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
