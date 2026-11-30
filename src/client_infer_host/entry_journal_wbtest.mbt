///|
test "pending Model Entry uses the exact started Run and observes only its own saved row" {
  let sends = Ref(0)
  let account = Ref(evidence_account(@authorization.Allow))
  let now = Ref("2026-10-02T00:00:00.000Z")
  let egress = Ref(Some(egress_fixture_observation()))
  let (active, prepared, admission, prefix_work) = entry_gate_fixture(
    sends, account, now, egress,
  )
  let run = active.run_binding.unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    active.prepared.unwrap(),
    "sha256:" + "a".repeat(64),
    "original-request",
  ).unwrap()
  let key = @publication_host.client_request_scope_cid(request)
  let original : @publication_host.ClientRunJournalEncoding = {
    request,
    definition: run.definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: None,
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    checkpoint: None,
  }
  let body = @publication_host.client_run_journal_row_body(original).unwrap()
  let waiting_body = @publication_host.client_run_journal_row_body({
    ..original,
    physical_start_claimed: false,
  }).unwrap()
  let checks : Array[Bool] = []
  bind_model_dispatch(active, prepared, admission, entry => {
    let predecessor : @publication_host.ClientJournalPhysicalRow = {
      key,
      revision: 2L,
      body,
    }
    let absent = Ref(0)
    let prepare = (
      row : @publication_host.ClientJournalPhysicalRow,
      is_absent : Bool,
    ) => {
      @model.prepare_model_call_entry_journal_write(
        entry,
        prepared,
        run.compiled,
        request,
        run.definition,
        row,
        _ => Ok(()),
        _ => {
          absent.val += 1
          is_absent
        },
        _ => true,
      )
    }
    checks.push(prepare({ ..predecessor, body: waiting_body, }, true) is Err(_))
    checks.push(absent.val == 0)
    checks.push(prepare(predecessor, false) is Ok(None))
    let plan = prepare(predecessor, true).unwrap().unwrap()
    let (run_guard, write) = @model.model_call_entry_journal_write_rows(plan)
    checks.push(
      run_guard.namespace_name == "client_runs" &&
      run_guard.row.body == body &&
      run_guard.row.revision == 2L &&
      run_guard.row.key == key,
    )
    checks.push(
      write.target.namespace_name == "client_model_call_originals" &&
      write.expected_revision is None,
    )
    let (_, _, attempt, _) = @model.model_call_entry_originals(entry).unwrap()
    let attempt = @publication.admit_run_evidence_value(
      "model_call_attempt", attempt, 16384, 1024, 20,
    ).unwrap()
    checks.push(
      write.target.key == @publication.run_evidence_value_identity(attempt),
    )
    let target = @model.model_call_entry_journal_capacity_target(plan)
    checks.push(
      target.namespace_name == write.target.namespace_name &&
      target.key != write.target.key,
    )
    let amount = write.body.length().to_int64()
    let charged = @model.model_call_entry_journal_capacity_successor(
      plan,
      None,
      (0L, 0L, 0L),
      0L,
      amount,
      1L,
    ).unwrap()
    checks.push(
      charged.scope == (amount, 1L) &&
      charged.namespace_totals == (1L, amount, 1L) &&
      charged.store_reservations == 1L,
    )
    checks.push(
      @model.model_call_entry_journal_capacity_successor(
        plan,
        None,
        (0L, 0L, 0L),
        1L,
        amount,
        1L,
      )
      is Err(@model.Limit),
    )
    checks.push(
      @model.model_call_entry_journal_capacity_successor(
        plan,
        Some((amount, 1L)),
        (1L, amount, 1L),
        1L,
        amount,
        2L,
      )
      is Err(@model.ForeignOriginal),
    )
    let saved : @publication_host.ClientJournalPhysicalRow = {
      key: write.target.key,
      revision: 0L,
      body: write.body,
    }
    checks.push(
      @model.model_call_entry_journal_write_matches_saved(plan, prepared, saved),
    )
    checks.push(
      !@model.model_call_entry_journal_write_matches_saved(plan, prepared, {
        ..saved,
        revision: 1L,
      }),
    )
    checks.push(
      !@model.model_call_entry_journal_write_matches_saved(plan, prepared, {
        ..saved,
        body: b"foreign",
      }),
    )
    cancel(active) |> ignore
    true
  }).unwrap()
  assert_true(fixture_finish(active, initial_work=prefix_work) is Stopped(_))
  assert_eq(sends.val, 0)
  assert_eq(checks.length(), 13)
  for check in checks {
    assert_true(check)
  }
  assert_true(cleanup(active).unwrap())
}
