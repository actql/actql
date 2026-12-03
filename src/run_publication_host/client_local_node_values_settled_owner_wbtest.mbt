///|
fn verify_node_values_settled_control(
  claim : ClientLocalNodeValuesStartStep,
  rows : Array[(String, ClientJournalPhysicalRow)],
) -> Unit raise {
  let original = claim.pending.first.original
  let selected = rows.copy()
  let execution = prepare_client_local_node_values_execution_owner_receipt(
    claim,
    {
      token: "00000000-0000-0000-0000-000000000001",
      anchor_identity: "00000000-0000-0000-0000-000000000002",
      anchor_device: "1",
      anchor_inode: "2",
    },
  ).unwrap()
  let (owner_key, owner_body) = client_local_node_values_execution_owner_row(
    execution,
  )
  let owner = inventory_row(owner_key.key, owner_body)
  selected.push((owner_key.namespace_name, owner))
  fn read(namespace_name, key, limit) {
    match inventory_read(selected, namespace_name, key) {
      Ok(Some(row)) if row.body.length().to_int64() > limit => Err("extent")
      result => result
    }
  }
  fn snapshot() {
    read_client_saved_submission(
      original.reference,
      (namespace_name, key) => inventory_read(selected, namespace_name, key),
      row => {
        inspect_client_saved_run_original(
          original.reference,
          row,
          "foreign",
          source_free=true,
        ).map(client_saved_source_free_run_inspection)
      },
      "foreign",
    )
    .unwrap()
    .unwrap()
  }
  let before = snapshot()
  let run = before.run.unwrap()
  let ready = before.submission
  assert_eq(run.revision, 2L)
  let control = read_client_local_node_values_settled_owner(
    claim, execution, before, read, "foreign",
  ).unwrap()
  let run_id = @publication.run_definition_run_id(original.definition).unwrap()
  let wire = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-10-21T00:00:01.000Z",
    ["main"],
    true,
    false,
    65536,
    8192,
    64,
    observed_terminal_outcome=Some(@publication.Failed),
  ).unwrap()
  let stop = prepare_client_run_state_storage_stop(
    before,
    control,
    None,
    wire,
    (_, _) => true,
  ).unwrap()
  let plan = client_run_state_storage_update_plan(stop)
  let guards = plan.guards
  let writes = plan.mutations
  assert_eq(guards.map(entry => entry.namespace_name), [
    "client_runs", "client_submitted_intents", "client_local_execution_owners",
  ])
  assert_eq(writes.map(write => write.target.namespace_name), [
    "client_runs", "client_submitted_intents",
  ])
  assert_eq(writes[0].expected_revision, Some(run.revision))
  assert_eq(writes[0].body, run.body)
  assert_eq(writes[1].expected_revision, Some(ready.revision))
  fn confirm() {
    confirm_client_run_state_storage_update(
      stop,
      snapshot,
      confirm_owner=Some(entry => {
        entry.namespace_name == owner_key.namespace_name &&
        entry.row.key == owner.key &&
        entry.row.revision == 0L &&
        entry.row.body == owner.body
      }),
    )
  }
  assert_true(confirm() is Err(OriginalUnavailable))
  selected[1] = ("client_runs", { ..run, revision: 3L, })
  assert_true(confirm() is Err(OriginalUnavailable))
  selected[3] = (
    "client_submitted_intents",
    { ..ready, revision: ready.revision + 1L, body: writes[1].body, },
  )
  let confirmed = confirm().unwrap()
  let public = @publication.prepare_run_state_observation(
    confirmed, run_id, 0L, 65536, 8192, 64,
  ).unwrap()
  assert_eq(public.control_revision_and_stop(), Some((3L, true)))
  let after = snapshot()
  let same = read_client_local_node_values_settled_owner(
    claim, execution, after, read, "foreign",
  ).unwrap()
  let retained = prepare_client_run_state_storage_stop(
    after,
    same,
    None,
    wire,
    (_, _) => true,
  ).unwrap()
  assert_eq(
    client_run_state_storage_update_plan(retained).mutations.length(),
    0,
  )
  selected[selected.length() - 1] = (
    owner_key.namespace_name,
    { ..owner, revision: 1L, },
  )
  assert_true(
    read_client_local_node_values_settled_owner(
      claim, execution, after, read, "foreign",
    )
    is Err("foreign"),
  )
  selected[selected.length() - 1] = (owner_key.namespace_name, owner)
  selected[3] = ("client_submitted_intents", ready)
  let (record, _, _) = decode_client_run_journal_row_with_observation_originals(
    run.body,
  ).unwrap()
  let candidate : Result[
    ClientCancellationJournalAppendPlan[ClientJournalPhysicalRow],
    ClientCancellationJournalOperationIssue[String],
  ] = prepare_client_cancellation_journal_append(
    record.request,
    @publication.run_definition_namespace(record.definition).unwrap(),
    "first-original-cancel",
    2,
    1024,
    record.publication_binding,
    () => Ok((0, 0L)),
    () => Ok(Some(run)),
    _ => cancellation_operation_facts(record, run.revision),
    _ => Ok(None),
    _ => Ok(false),
    () => true,
  )
  let cancelled = candidate.unwrap()
  guard cancelled is AppendCancellation(plan) else {
    fail("Expected an accepted cancellation")
  }
  let (before, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    run.body,
  ).unwrap()
  let cancellations = cancellation_append_physical_mutations(
    plan,
    run,
    before,
    policy,
    observation,
    (_, _, _) => Ok(()),
  ).unwrap()
  assert_eq(cancellations.length(), 4)
  selected[1] = (
    "client_runs",
    { ..run, revision: 3L, body: cancellations[0].body, },
  )
  selected.push(
    (
      "client_cancellations",
      inventory_row(cancellations[1].target.key, cancellations[1].body),
    ),
  )
  fn observe_cancelled() {
    read_client_local_node_values_settled_owner(
      claim,
      execution,
      snapshot(),
      read,
      "foreign",
      fund_run=Some(_ => Ok(())),
      fund_encode=Some((_, _, _) => Ok(())),
    )
  }
  assert_true(observe_cancelled() is Err("foreign"))
  selected.push(
    (
      "client_cancel_originals",
      inventory_row(cancellations[2].target.key, cancellations[2].body),
    ),
  )
  let original_stop = observe_cancelled().unwrap()
  assert_true(original_stop.advance)
  assert_eq(original_stop.run.revision, 3L)
  selected[1] = (
    "client_runs",
    { ..run, revision: 4L, body: cancellations[0].body, },
  )
  assert_true(observe_cancelled() is Err("foreign"))
}
