///|
fn verify_node_values_submission_completion(
  first : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let (preparing, reference, _, definition, intent, _) = client_local_node_values_admission_originals(
    first,
  )
  let epoch = client_submission_reference_record_epoch(reference)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let intent_cid = client_submitted_intent_cid(intent)
  let current_authority = Ref(
    inventory_row(
      "authority",
      epoch_authority_fixture_body("1200"),
      revision=5L,
    ),
  )
  let points : Array[(String, String, Int64)] = []
  fn read_with_mode(data, requested_namespace, read_issue, lookup_only, fund) {
    points.clear()
    let authority = current_authority.val
    let clock = select_client_node_submission_epoch_clock(
      admit_client_submission_epoch_custody(authority.body).unwrap(),
      epoch,
      2000L,
      None,
    ).unwrap()
    read_client_local_node_values_submission(
      requested_namespace,
      reference,
      clock,
      authority,
      (table, key, bound) => {
        points.push((table, key, bound))
        if read_issue && table == "client_runs" {
          Err("physical")
        } else {
          inventory_read(data, table, key)
        }
      },
      _ => if fund { Ok(()) } else { Err(CustodyLost) },
      _ => Ok(()),
      "custody",
      lookup_only~,
      retained=Some((installed, (_, _, _) => Ok(()), _ => Ok(()))),
    )
  }
  fn read_original(data, requested_namespace, read_issue) {
    read_with_mode(data, requested_namespace, read_issue, false, true)
  }
  let only_preparing = read_original([rows[3]], namespace_id, false)
    .unwrap()
    .unwrap()
  let (outer, missing) = client_local_node_values_submission_originals(
    only_preparing,
  )
  assert_eq(missing, None)
  assert_true(
    client_saved_submission_admission_wire(outer, durability=Durable)
    is Err(NotAdmitted),
  )
  assert_true(read_original([rows[3]], namespace_id, true) is Err("physical"))
  assert_true(read_original(rows, "other", false) is Err("custody"))
  assert_true(
    read_original([rows[3], rows[1]], namespace_id, false) is Err("custody"),
  )
  let advanced = rows.copy()
  advanced[1] = (rows[1].0, { ..rows[1].1, revision: 2L, })
  let accepted = read_original(advanced, namespace_id, false).unwrap().unwrap()
  let (still_preparing, internal_run) = client_local_node_values_submission_originals(
    accepted,
  )
  assert_true(
    client_saved_submission_admission_wire(still_preparing, durability=Durable)
    is Err(NotAdmitted),
  )
  assert_eq(internal_run, Some((definition_cid, 2L)))
  assert_eq(points.map(p => p.0), [
    "client_submitted_intents", "client_runs", "client_run_reference_index",
  ])
  assert_eq(points[1].1, rows[1].1.key)
  assert_eq(points[2].2, rows[2].1.body.length().to_int64())
  assert_true(
    prepare_client_local_node_values_ready_write(
      accepted,
      preparing,
      intent_cid,
      definition_cid,
      3L,
      (_, _, _) => Ok(()),
    )
    is Err(ChangedOutcome),
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      accepted,
      { ..preparing, revision: preparing.revision + 1L, },
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => Ok(()),
    )
    is Err(ChangedOriginal),
  )
  let changed_preparing = @utf8.encode(
    "{\"version\":\"actql-client-submitted-journal/0.1\"}",
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      accepted,
      { ..preparing, body: changed_preparing, },
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => abort("no stale write"),
    )
    is Err(ChangedOriginal),
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      accepted,
      preparing,
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => Err(CapacityExceeded),
    )
    is Err(Encoding(CapacityExceeded)),
  )
  let ready = prepare_client_local_node_values_ready_write(
      accepted,
      preparing,
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => Ok(()),
    )
    .unwrap()
    .unwrap()
  let other_nonce = prepare_client_submission_reference_record(
    epoch, "foreign-ready",
  ).unwrap()
  assert_true(
    client_local_node_values_ready_write_matches_reference(ready, reference),
  )
  assert_false(
    client_local_node_values_ready_write_matches_reference(ready, other_nonce),
  )
  let guards = client_local_node_values_ready_write_guards(ready)
  assert_eq(guards.map(g => (g.namespace_name, g.row.revision)), [
    ("client_submission_epoch", 5L),
    ("client_submitted_intents", preparing.revision),
    ("client_runs", 2L),
    ("client_run_reference_index", 0L),
  ])
  let writes = []
  assert_true(
    visit_client_local_node_values_ready_writes(ready, (
      namespace_name,
      key,
      revision,
      body,
    ) => {
      writes.push((namespace_name, key, revision, body))
      true
    }),
  )
  assert_eq(writes.length(), 2)
  assert_eq(
    writes[0],
    (
      "client_submission_epoch",
      "authority",
      Some(5L),
      epoch_authority_fixture_body("2000"),
    ),
  )
  let (table, key, revision, body) = writes[1]
  let generation = revision.unwrap()
  assert_eq(table, "client_submitted_intents")
  assert_eq(key, preparing.key)
  assert_eq(generation, preparing.revision)
  let ready_record = decode_client_submitted_journal_row(body).unwrap()
  assert_eq(ready_record.run_state_observation, Some((0L, None)))
  assert_eq(ready_record.run_state_original, None)
  assert_true(
    confirm_client_local_node_values_ready_write(ready, accepted) is None,
  )
  let successor = client_local_node_values_ready_write_successor(ready)
  assert_eq(
    client_saved_submission_record(successor).run_state_observation,
    Some((0L, None)),
  )
  let ready_wire = client_saved_submission_admission_wire(
    successor,
    durability=Durable,
  ).unwrap()
  assert_true(ready_wire.has_suffix("\"revision\":0}"))
  advanced[3] = (table, { key, revision: generation + 1L, body, })
  let missing_floor = read_original(advanced, namespace_id, false)
    .unwrap()
    .unwrap()
  assert_true(
    confirm_client_local_node_values_ready_write(ready, missing_floor) is None,
  )
  current_authority.val = {
    ..current_authority.val,
    revision: 6L,
    body: writes[0].3,
  }
  let absent_run = [advanced[3], advanced[2]]
  assert_true(read_original(absent_run, namespace_id, false) is Err("custody"))
  assert_true(
    read_with_mode(absent_run, namespace_id, false, true, true) is Ok(None),
  )
  assert_true(
    read_with_mode(absent_run, namespace_id, true, true, true)
    is Err("physical"),
  )
  let malformed = advanced.copy()
  malformed[3] = (table, { ..advanced[3].1, body: b"{}", })
  assert_true(read_original(malformed, namespace_id, false) is Err("custody"))
  assert_true(
    read_with_mode(malformed, namespace_id, false, true, true) is Ok(None),
  )
  assert_eq(points.map(point => point.0), ["client_submitted_intents"])
  assert_true(
    read_with_mode(malformed, namespace_id, false, true, false)
    is Err("custody"),
  )
  let original_row = advanced[1].1
  let (record, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    original_row.body,
  ).unwrap()
  let foreign_request = derive_client_request_identity(
    {
      program_definition_cid: client_request_program_cid(record.request),
      parameter_values_cid: client_request_parameters_cid(record.request),
    },
    client_request_authority_scope_cid(record.request),
    "another-submission",
    client_request_input_cid(record.request),
  ).unwrap()
  let foreign_body = client_run_journal_row_body(
    { ..record, request: foreign_request, },
    local_run_policy_originals=policy,
    run_observation_originals=observation,
  ).unwrap()
  let foreign_run = advanced.copy()
  foreign_run[1] = (advanced[1].0, { ..original_row, body: foreign_body, })
  assert_true(
    read_with_mode(foreign_run, namespace_id, false, true, true)
    is Err("custody"),
  )
  let stored = read_original(advanced, namespace_id, false).unwrap().unwrap()
  let confirmed = confirm_client_local_node_values_ready_write(ready, stored).unwrap()
  assert_eq(
    client_saved_submission_admission_wire(confirmed, durability=Durable),
    Ok(ready_wire),
  )
  let observed_at = "2026-11-30T07:05:30.559Z"
  let lookup_ready = prepare_client_local_node_values_ready_write(
      accepted,
      preparing,
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => Ok(()),
      request_observed_at=Some(observed_at),
    )
    .unwrap()
    .unwrap()
  let lookup_writes = []
  assert_true(
    visit_client_local_node_values_ready_writes(lookup_ready, (
      table,
      key,
      revision,
      body,
    ) => {
      lookup_writes.push((table, key, revision, body))
      true
    }),
  )
  assert_eq(lookup_writes.length(), 3)
  assert_eq(lookup_writes[0], writes[0])
  assert_eq(lookup_writes[2], writes[1])
  let (deadline_table, deadline_key, deadline_revision, deadline_body) = lookup_writes[1]
  assert_eq(deadline_table, CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE)
  assert_eq(deadline_key, rows[1].1.key)
  assert_eq(deadline_revision, None)
  assert_eq(deadline_body.length(), CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES)
  let original_deadline = {
    key: deadline_key,
    revision: 0L,
    body: deadline_body,
  }
  assert_true(
    confirm_client_local_node_values_ready_write(lookup_ready, stored) is None,
  )
  assert_true(
    confirm_client_local_node_values_ready_write(
      lookup_ready,
      stored,
      read_deadline=Some((table, key, max) => {
        if (table, key, max) == (deadline_table, deadline_key, 168L) {
          Some(original_deadline)
        } else {
          None
        }
      }),
    )
    is Some(_),
  )
  let scope_cid = client_submission_epoch_token_authority_scope_cid(epoch)
  let caller_id = client_submission_reference_record_request_id(reference)
  fn lookup(data) {
    read_client_request_lookup_deadline(
      namespace_id,
      scope_cid,
      caller_id,
      (table, key, _) => inventory_read(data, table, key),
      _ => Ok(()),
      _ => Ok(()),
      "custody",
    )
  }
  assert_eq(lookup([]), Ok(None))
  assert_eq(
    read_client_request_lookup_deadline(
      namespace_id,
      scope_cid,
      "界".repeat(100),
      (_, _, _) => abort("impossible admitted caller ID"),
      _ => Ok(()),
      _ => Ok(()),
      "custody",
    ),
    Ok(None),
  )
  assert_eq(lookup(advanced), Err("custody"))
  let found = advanced.copy()
  found.push((deadline_table, original_deadline))
  assert_eq(
    lookup(found),
    Ok(Some((definition_cid, "2026-12-07T07:05:30.559Z"))),
  )
  found[found.length() - 1] = (
    deadline_table,
    { ..original_deadline, revision: 1L, },
  )
  assert_eq(lookup(found), Err("custody"))
  let wrong_reference = client_request_lookup_deadline_body(
    other_nonce, definition_cid, "2026-12-07T07:05:30.559Z",
  )
  found[found.length() - 1] = (
    deadline_table,
    { ..original_deadline, body: wrong_reference, },
  )
  assert_eq(lookup(found), Err("custody"))
  assert_true(
    confirm_client_local_node_values_ready_write(
      lookup_ready,
      stored,
      read_deadline=Some((_, _, _) => {
        Some({ ..original_deadline, body: wrong_reference, })
      }),
    )
    is None,
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      accepted,
      preparing,
      intent_cid,
      definition_cid,
      0L,
      (bytes, _, _) => {
        if bytes == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES {
          Err(CapacityExceeded)
        } else {
          Ok(())
        }
      },
      request_observed_at=Some(observed_at),
    )
    is Err(Encoding(CapacityExceeded)),
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      stored,
      preparing,
      intent_cid,
      definition_cid,
      2L,
      (_, _, _) => abort("no write"),
    )
    is Ok(None),
  )
  current_authority.val = inventory_row(
    "authority",
    epoch_authority_fixture_body("2010"),
    revision=7L,
  )
  let later = read_original(advanced, namespace_id, false).unwrap().unwrap()
  assert_true(
    confirm_client_local_node_values_ready_write(ready, later) is Some(_),
  )
  let historical_body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    ready_record.intent,
    run_admission=ready_record.run_admission,
  ).unwrap()
  advanced[3] = (
    table,
    { key, revision: generation + 1L, body: historical_body, },
  )
  let historical = read_original(advanced, namespace_id, false)
    .unwrap()
    .unwrap()
  let (historical_snapshot, _) = client_local_node_values_submission_originals(
    historical,
  )
  assert_eq(
    client_saved_submission_record(historical_snapshot).run_state_observation,
    None,
  )
  assert_eq(
    client_saved_submission_row(historical_snapshot).body,
    historical_body,
  )
  assert_true(
    prepare_client_local_node_values_ready_write(
      historical,
      preparing,
      intent_cid,
      definition_cid,
      2L,
      (_, _, _) => abort("no historical observation seed"),
    )
    is Ok(None),
  )
  let already_floored = read_original(rows, namespace_id, false)
    .unwrap()
    .unwrap()
  let single_write = prepare_client_local_node_values_ready_write(
      already_floored,
      preparing,
      intent_cid,
      definition_cid,
      0L,
      (_, _, _) => Ok(()),
    )
    .unwrap()
    .unwrap()
  writes.clear()
  assert_true(
    visit_client_local_node_values_ready_writes(single_write, (
      namespace_name,
      key,
      revision,
      body,
    ) => {
      writes.push((namespace_name, key, revision, body))
      true
    }),
  )
  assert_eq(writes.length(), 1)
  assert_eq(writes[0].0, "client_submitted_intents")
  advanced[3] = (table, { ..advanced[3].1, revision: generation + 2L, })
  let changed = read_original(advanced, namespace_id, false).unwrap().unwrap()
  assert_true(
    confirm_client_local_node_values_ready_write(ready, changed) is None,
  )
}
