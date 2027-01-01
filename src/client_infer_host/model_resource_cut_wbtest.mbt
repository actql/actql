///|
test "Model Resource cut advances only the same durable link and request" {
  let (active, prepared, _, prefix_work) = entry_gate_fixture(
    Ref(0),
    Ref(evidence_account(@authorization.Allow)),
    Ref("2026-10-02T00:00:00.000Z"),
    Ref(Some(egress_fixture_observation())),
  )
  let run = active.run_binding.unwrap()
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let (_, definition_cid, _) = @publication.model_invocation_scope_run(scope)
  let state_cid = "sha256:" + "a".repeat(64)
  let request = @publication_host.prepare_source_free_client_request_identity(
    active.prepared.unwrap(),
    state_cid,
    "resource-cut",
  ).unwrap()
  let body = @publication_host.client_run_journal_row_body({
    request,
    definition: run.definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: Some("retained-publisher-binding"),
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    source_progress: Some("[]"),
    checkpoint: None,
    debug_park: None,
  }).unwrap()
  let original = @publication_host.retain_client_run_journal_row_original(
    body,
    request,
    run.definition,
  ).unwrap()
  let run_row : @publication_host.ClientJournalPhysicalRow = {
    key: @publication_host.client_request_scope_cid(request),
    revision: 6L,
    body,
  }
  let slots = FixedArray::make(
    @publication.model_invocation_scope_slots(scope).length(),
    @publication.CutUnsent,
  )
  let cut = original
    .resource_cut_data(run_row, scope, state_cid, slots, _ => true)
    .unwrap()
  assert_true(cut.stringify().contains("\"run_version\":7"))
  assert_true(cut.stringify().contains("\"continuation\":null"))
  assert_true(
    original.resource_cut_data(
      { ..run_row, body: b"foreign Run", },
      scope,
      state_cid,
      slots,
      _ => true,
    )
    is None,
  )
  assert_true(
    original.resource_cut_data(
      { ..run_row, revision: 9007199254740991L, },
      scope,
      state_cid,
      slots,
      _ => true,
    )
    is None,
  )
  let operation_id = "78bf098c-f616-4f7f-94e0-2b24ddfa8a05"
  let cut_wire = "{\"resourceStateCid\":\"" + state_cid + "\"}"
  fn transition(
    phase : @publication_host.ClientModelResourceCutPhase,
    link : String,
  ) -> @publication_host.ClientModelResourceCutTransition {
    {
      phase,
      operation_id,
      linked_cut_wire: link,
      resource_state_cid: state_cid,
    }
  }
  let allowance = Ref(50000L)
  let scope_row : @publication_host.ClientJournalPhysicalRow = {
    key: definition_cid,
    revision: 0L,
    body: b"scope original",
  }
  let empty : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_ordinals",
    key: "empty ordinal",
  }
  fn advance(
    previous : @publication_host.ClientJournalPhysicalRow?,
    next : @publication_host.ClientModelResourceCutTransition,
  ) {
    @publication_host.prepare_client_model_resource_cut_write(
      run_row,
      original,
      scope,
      previous,
      next,
      None,
      requested => requested <= allowance.val,
      cut_originals=[
        { namespace_name: "client_model_call_scopes", row: scope_row, },
      ],
      cut_absences=[empty],
    )
  }
  let linked = transition(CutLinked, cut_wire)
  assert_true(
    advance(None, transition(CutConfirmed, cut_wire)) is Err(InvalidCutOriginal),
  )
  allowance.val = 0L
  assert_true(advance(None, linked) is Err(InvalidCutOriginal))
  allowance.val = 50000L
  let first = advance(None, linked).unwrap()
  assert_eq(first.guards[0].row.key, run_row.key)
  assert_eq(first.guards[0].row.revision, run_row.revision)
  assert_eq(first.guards[1].row.body, b"scope original")
  assert_eq(
    first.mutations[0].target.namespace_name,
    "client_model_resource_cut",
  )
  let first_row : @publication_host.ClientJournalPhysicalRow = {
    key: first.mutations[0].target.key,
    revision: 0L,
    body: first.mutations[0].body,
  }
  fn precommit(row, actual_scope, actual_empty) {
    @publication_host.client_model_resource_cut_precommit_current(
      row,
      target => {
        match target.namespace_name {
          "client_runs" => Ok(Some(run_row))
          "client_model_call_scopes" => Ok(Some(actual_scope))
          "client_model_call_ordinals" if target == empty => Ok(actual_empty)
          _ => Err(())
        }
      },
      _ => true,
    )
  }
  let changed_body = { ..scope_row, body: b"scope originaL", }
  let changed_revision = { ..scope_row, revision: 1L, }
  let entered : @publication_host.ClientJournalPhysicalRow = {
    key: empty.key,
    revision: 0L,
    body: b"new Entry",
  }
  assert_true(precommit(first_row, scope_row, None))
  assert_false(precommit(first_row, changed_body, None))
  assert_false(precommit(first_row, changed_revision, None))
  assert_false(precommit(first_row, scope_row, Some(entered)))
  let holding = "sha256:" + "b".repeat(64)
  let state = original.resource_state_target(scope, holding).unwrap()
  assert_eq(state.namespace_name, first.mutations[0].target.namespace_name)
  assert_eq(state.key, first_row.key + ":" + holding)
  assert_true(original.resource_state_target(scope, "../foreign") is None)
  assert_true(
    advance(Some(first_row), transition(CutAttempted, cut_wire))
    is Err(InvalidCutOriginal),
  )
  assert_true(
    advance(Some(first_row), transition(CutPrepared, cut_wire + " "))
    is Err(InvalidCutOriginal),
  )
  assert_true(
    advance(
      Some({ ..first_row, key: "foreign", }),
      transition(CutPrepared, cut_wire),
    )
    is Err(InvalidCutOriginal),
  )
  let mut row = first_row
  let phases : FixedArray[@publication_host.ClientModelResourceCutPhase] = [
    CutPrepared,
    CutAttempted,
    CutConfirmed,
  ]
  for phase in phases {
    let change = advance(Some(row), transition(phase, cut_wire)).unwrap()
    let replacement = change.exact_replacement.unwrap()
    assert_eq(replacement.original.row.body, row.body)
    row = { ..row, body: replacement.body, revision: replacement.revision, }
  }
  assert_eq(row.revision, 3L)
  assert_true(precommit(row, changed_revision, Some(entered)))
  assert_true(advance(Some(row), linked) is Err(InvalidCutOriginal))
  cancel(active) |> ignore
  assert_true(fixture_finish(active, initial_work=prefix_work) is Stopped(_))
  assert_true(cleanup(active).unwrap())
}
