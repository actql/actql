///|
fn verify_node_values_pending_start(
  original : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  first : ClientLocalNodeValuesFirstWrite,
  committed : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let (_, reference, request, definition, _, _) = client_local_node_values_admission_originals(
    original,
  )
  let accesses : Array[String] = []
  let rows = committed.copy()
  let cancelled : Ref[ClientJournalPhysicalRow?] = Ref(None)
  fn read(table, key, limit) {
    accesses.push(table)
    if table == CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE &&
      key == client_request_scope_cid(request) &&
      limit == CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64() {
      return Ok(Some(request_cancellation_fixture_attempt(original)))
    }
    if table == CLIENT_REQUEST_CANCELLATION_NAMESPACE {
      if key != client_request_scope_cid(request) ||
        limit != CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64() {
        return Err("invalid cancellation point")
      }
      return Ok(cancelled.val)
    }
    match inventory_read(rows, table, key) {
      Ok(Some(row)) if row.body.length().to_int64() > limit => Err("extent")
      value => value
    }
  }
  let pending = read_client_local_node_values_pending_start(
    first,
    reference,
    request,
    read,
    _ => Ok(()),
    "foreign",
  ).unwrap()
  let (selected_reference, selected_request, selected_definition) = client_local_node_values_pending_start_originals(
    pending,
  )
  assert_true(physical_equal(selected_reference, reference))
  assert_true(physical_equal(selected_request, request))
  assert_true(physical_equal(selected_definition, definition))
  let duplicate = read_client_local_node_values_pending_start(
    first,
    reference,
    request,
    read,
    _ => Ok(()),
    "foreign",
  ).unwrap()
  fn select_with_publication(pending, authorized, dispatch, publication) {
    prepare_client_local_node_values_start_step(
      pending,
      request,
      authorized,
      publication,
      read,
      _ => Ok(()),
      _ => Ok(()),
      (_, _, _) => Ok(()),
      "foreign",
      dispatch~,
    )
  }
  fn select(pending, authorized, dispatch) {
    select_with_publication(pending, authorized, dispatch, first.publication)
  }
  accesses.clear()
  assert_true(select(pending, false, None) is Err(Start(AuthorizationDenied)))
  assert_eq(accesses.length(), 0)
  let foreign_store = select_client_local_node_values_publication_binding(
    definition,
    "local-results",
    "sha256:" + "d".repeat(64),
    9007199254740993UL,
    18446744073709551614UL,
  ).unwrap()
  assert_true(
    select_with_publication(pending, true, None, foreign_store)
    is Err(ChangedOriginal),
  )
  assert_eq(accesses.length(), 0)
  let receipt = request_cancellation_fixture_row(original)
  cancelled.val = Some(receipt)
  assert_true(select(pending, true, None) is Err(RequestCancelled))
  assert_eq(accesses, [
    CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
  ])
  cancelled.val = None
  accesses.clear()
  let step = select(pending, true, None).unwrap()
  assert_eq(accesses, [
    CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    "client_submitted_intents",
    "client_run_reference_index",
    "client_runs",
  ])
  let (guards, before, reserved) = client_local_node_values_start_step_rows(
    step,
  )
  assert_eq(guards.map(original => original.namespace_name), [
    "client_submitted_intents", "client_run_reference_index",
  ])
  assert_eq(before.revision, 0L)
  assert_eq(before.body, rows[1].1.body)
  assert_true(
    observe_client_local_node_values_start_step(
      step,
      reference,
      read,
      _ => Ok(()),
      "foreign",
    )
    is Err(_),
  )
  rows[1] = ("client_runs", { ..before, revision: 1L, body: reserved, })
  let dispatch = observe_client_local_node_values_start_step(
    step,
    reference,
    read,
    _ => Ok(()),
    "foreign",
  ).unwrap()
  let other = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "another-values-nonce",
  ).unwrap()
  accesses.clear()
  assert_true(
    observe_client_local_node_values_start_step(
      step,
      other,
      read,
      _ => Ok(()),
      "foreign",
    )
    is Err("foreign"),
  )
  assert_eq(accesses.length(), 0)
  assert_true(select(duplicate, true, Some(dispatch)) is Err(ChangedOriginal))
  assert_eq(accesses.length(), 0)
  assert_true(select(pending, true, None) is Err(_))
  accesses.clear()
  assert_true(
    select_with_publication(pending, true, Some(dispatch), foreign_store)
    is Err(ChangedOriginal),
  )
  assert_eq(accesses.length(), 0)
  cancelled.val = Some(receipt)
  assert_true(select(pending, true, Some(dispatch)) is Err(RequestCancelled))
  assert_eq(accesses, [
    CLIENT_REQUEST_CANCELLATION_NAMESPACE,
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
  ])
  cancelled.val = Some({ ..receipt, body: b"changed", })
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  cancelled.val = None
  accesses.clear()
  // The caller acknowledges admission independently of the physical claim.
  // Switch the exact already accepted Preparing to its canonical Ready
  // while preserving the same Run and exact locator.
  let preparing = original.preparing
  fn ready_for(intent, admitted_revision, observation, state) {
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
      run_admission=Some(
        (
          request,
          @publication.publication_contract_identity(definition),
          admitted_revision,
        ),
      ),
      run_state_observation=observation,
      run_state_original=state,
    ).unwrap()
  }
  fn ready(admitted_revision, observation, state) {
    ready_for(original.intent, admitted_revision, observation, state)
  }
  rows[3] = (
    "client_submitted_intents",
    {
      ..preparing,
      revision: preparing.revision + 1L,
      body: ready(1L, Some((0L, None)), None),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  rows[3] = (
    "client_submitted_intents",
    {
      ..preparing,
      revision: preparing.revision + 1L,
      body: ready(2L, Some((0L, None)), None),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  rows[3] = (
    "client_submitted_intents",
    {
      ..preparing,
      revision: preparing.revision + 1L,
      body: ready(0L, None, None),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  let confirmed_ready = {
    ..preparing,
    revision: preparing.revision + 1L,
    body: ready(0L, Some((0L, None)), None),
  }
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let running_wire = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-12-11T00:00:00.000Z",
    [],
    true,
    false,
    65536,
    8192,
    64,
  ).unwrap()
  let observed = @publication.prepare_run_state_observation(
    running_wire, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  let state = prepare_client_unpublished_run_state_original(
      definition,
      observed.wire(0L).unwrap(),
    )
    .unwrap()
    .wire()
  let observed_ready = {
    ..confirmed_ready,
    revision: confirmed_ready.revision + 1L,
    body: ready(0L, Some((0L, Some(observed.key()))), Some(state)),
  }
  let foreign_state = encode_client_run_state_original_body(
    "sha256:" + "f".repeat(64),
    None,
    observed.wire(0L).unwrap(),
    None,
  ).unwrap()
  rows[3] = (
    "client_submitted_intents",
    {
      ..observed_ready,
      body: ready(0L, Some((0L, Some(observed.key()))), Some(foreign_state)),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  let changed_intent = prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 2 AS n\"},\"parameters\":null}",
    65536, 8192, 64,
  ).unwrap()
  rows[3] = (
    "client_submitted_intents",
    {
      ..observed_ready,
      body: ready_for(
        changed_intent,
        0L,
        Some((0L, Some(observed.key()))),
        Some(state),
      ),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  rows[3] = ("client_submitted_intents", observed_ready)
  let observed_claim = select(pending, true, Some(dispatch)).unwrap()
  let (observed_guards, _, _) = client_local_node_values_start_step_rows(
    observed_claim,
  )
  assert_eq(observed_guards[0].row.key, observed_ready.key)
  assert_eq(observed_guards[0].row.revision, observed_ready.revision)
  assert_eq(observed_guards[0].row.body, observed_ready.body)
  rows[3] = (
    "client_submitted_intents",
    { ..observed_ready, revision: observed_ready.revision + 1L, },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  rows[3] = (
    "client_submitted_intents",
    {
      ..observed_ready,
      body: ready(0L, Some((0L, Some("foreign"))), Some(state)),
    },
  )
  assert_true(
    select(pending, true, Some(dispatch)) is Err(Observation("foreign")),
  )
  rows[3] = ("client_submitted_intents", confirmed_ready)
  verify_request_cancellation_run_transfer(original, installed, rows)
  let claim = select(pending, true, Some(dispatch)).unwrap()
  let (claim_guards, _, _) = client_local_node_values_start_step_rows(claim)
  assert_eq(claim_guards[0].row.key, confirmed_ready.key)
  assert_eq(claim_guards[0].row.revision, confirmed_ready.revision)
  assert_eq(claim_guards[0].row.body, confirmed_ready.body)
  verify_node_values_execution_owner(step, claim, request, definition)
  let (_, reserved_before, claimed) = client_local_node_values_start_step_rows(
    claim,
  )
  assert_eq(reserved_before.revision, 1L)
  let (initial, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    before.body,
  ).unwrap()
  let (record, reserved_policy, reserved_observation) = decode_client_run_journal_row_with_observation_originals(
    reserved,
  ).unwrap()
  let (physical, claimed_policy, claimed_observation) = decode_client_run_journal_row_with_observation_originals(
    claimed,
  ).unwrap()
  assert_eq(initial.publication_binding, Some(first.publication.body))
  assert_eq(record.publication_binding, initial.publication_binding)
  assert_eq(physical.publication_binding, initial.publication_binding)
  assert_eq(policy, reserved_policy)
  assert_eq(policy, claimed_policy)
  assert_eq(observation, reserved_observation)
  assert_eq(observation, claimed_observation)
  assert_false(initial.dispatch_reserved)
  assert_false(initial.physical_start_claimed)
  assert_true(record.dispatch_reserved)
  assert_false(record.physical_start_claimed)
  assert_true(physical.dispatch_reserved)
  assert_true(physical.physical_start_claimed)
  rows[1] = ("client_runs", { ..reserved_before, revision: 2L, body: claimed, })
  verify_node_values_settled_control(claim, rows)
  let claimed_observed = observe_client_local_node_values_start_step(
    claim,
    reference,
    read,
    _ => Ok(()),
    "foreign",
  ).unwrap()
  assert_true(select(pending, true, Some(dispatch)) is Err(_))
  assert_true(
    select(pending, true, Some(claimed_observed)) is Err(ChangedOriginal),
  )
  rows[3] = (
    "client_submitted_intents",
    { ..rows[3].1, revision: rows[3].1.revision + 1L, },
  )
  assert_true(
    observe_client_local_node_values_start_step(
      claim,
      reference,
      read,
      _ => Ok(()),
      "foreign",
    )
    is Err("foreign"),
  )
}
