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
    active.occurrence.owner,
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
    source_progress: Some("[]"),
    checkpoint: None,
    debug_park: None,
  }
  let body = @publication_host.client_run_journal_row_body(original).unwrap()
  let waiting_body = @publication_host.client_run_journal_row_body({
    ..original,
    physical_start_claimed: false,
    source_progress: None,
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
    let (run_guard, write, ordinal) = @model.model_call_entry_journal_write_rows(
      plan,
    )
    checks.push(
      run_guard.namespace_name == "client_runs" &&
      run_guard.row.body == body &&
      run_guard.row.revision == 2L &&
      run_guard.row.key == key,
    )
    checks.push(
      write.target.namespace_name == "client_model_call_originals" &&
      write.expected_revision is None &&
      ordinal.target.namespace_name == "client_model_call_ordinals" &&
      ordinal.expected_revision is None &&
      ordinal.body == @utf8.encode(write.target.key),
    )
    let (_, _, attempt, authority) = @model.model_call_entry_originals(entry).unwrap()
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
    let amount = (write.body.length() + ordinal.body.length()).to_int64()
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
    let scope = @model.prepared_model_scope(prepared).unwrap()
    let until = @publication.model_invocation_scope_valid_until(scope)
    let expected_identity = @publication_host.client_seal_model_journal_entry_identity(
      scope,
      {
        ordinal: 0,
        attempt_index: 1L,
        attempt_cid: saved.key,
        dispatch_authority_cid: @publication.run_evidence_value_identity(
          @publication.admit_run_evidence_value(
            "model_dispatch_authority", authority, 16384, 1024, 20,
          ).unwrap(),
        ),
        admitted_at: now.val,
        model_grant_expires_at: until,
        admission: @publication.Immediate(
          Json::object({
            "run_valid_until": Json::string(until),
            "dispatch_valid_until": Json::string(until),
            "parent_resume_fence": Json::null(),
          }),
        ),
      },
    ).unwrap()
    let cid = @publication.run_evidence_value_identity(expected_identity)
    checks.push(
      @model.read_saved_model_call_entry(scope, 0, request, saved, _ => true)
      is Ok(restored) &&
      @publication.run_evidence_value_identity(restored.attempt) == saved.key &&
      restored.identity_cid == cid &&
      @model.read_saved_model_response_admission(restored, scope, 0, _ => true)
      is Ok(@model.ImmediateResponseLookup) &&
      @model.read_saved_model_call_entry(scope, 1, request, saved, _ => true)
      is Err(@model.ForeignOriginal),
    )
    let field = "\"entry_identity_cid\":\"" + cid + "\","
    let saved_wire = @utf8.decode(saved.body) catch {
      _ => abort("Saved Model Entry must be UTF-8")
    }
    let without_identity = @utf8.encode(saved_wire.replace(old=field, new=""))
    checks.push(
      saved.body.length() - without_identity.length() == field.length() &&
      @model.read_saved_model_call_entry(
        scope,
        0,
        request,
        { ..saved, body: without_identity, },
        _ => true,
      )
      is Err(@model.ForeignOriginal),
    )
    let identity_wire = @publication.run_evidence_value_json(expected_identity)
    let quoted_identity = Json::string(identity_wire).stringify()
    let wire_field = "\"entry_identity_wire\":" + quoted_identity + ","
    let without_wire = saved_wire.replace(old=wire_field, new="")
    checks.push(
      without_wire != saved_wire &&
      @model.read_saved_model_call_entry(
        scope,
        0,
        request,
        { ..saved, body: @utf8.encode(without_wire), },
        _ => true,
      )
      is Err(@model.ForeignOriginal),
    )
    let mismatched_wire = @publication_host.client_seal_model_journal_entry_identity(
      scope,
      {
        ordinal: 0,
        attempt_index: 1L,
        attempt_cid: saved.key,
        dispatch_authority_cid: @publication.run_evidence_value_identity(
          @publication.admit_run_evidence_value(
            "model_dispatch_authority", authority, 16384, 1024, 20,
          ).unwrap(),
        ),
        admitted_at: "2026-10-02T00:00:00.001Z",
        model_grant_expires_at: until,
        admission: @publication.Immediate(
          Json::object({
            "run_valid_until": Json::string(until),
            "dispatch_valid_until": Json::string(until),
            "parent_resume_fence": Json::null(),
          }),
        ),
      },
    ).unwrap()
    let different = saved_wire.replace(
      old=quoted_identity,
      new=Json::string(@publication.run_evidence_value_json(mismatched_wire)).stringify(),
    )
    checks.push(
      different != saved_wire &&
      @model.read_saved_model_call_entry(
        scope,
        0,
        request,
        { ..saved, body: @utf8.encode(different), },
        _ => true,
      )
      is Ok(restored) &&
      @model.read_saved_model_response_admission(restored, scope, 0, _ => true)
      is Err(@model.ForeignOriginal),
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
  assert_eq(checks.length(), 17)
  for check in checks {
    assert_true(check)
  }
  assert_true(cleanup(active).unwrap())
}

///|
test "settled original Model grows the same reserved scope and guards its Entry ordinal" {
  let sends = Ref(0)
  let (active, prepared, admission, work) = entry_gate_fixture(
    sends,
    Ref(evidence_account(@authorization.Allow)),
    Ref("2026-10-02T00:00:00.000Z"),
    Ref(Some(egress_fixture_observation())),
  )
  let run = active.run_binding.unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    active.occurrence.owner,
    "sha256:" + "a".repeat(64),
    "settlement-request",
  ).unwrap()
  let namespace_id = @publication.run_definition_namespace(run.definition).unwrap()
  let authority = "sha256:" + "b".repeat(64)
  let publisher = @publication_host.select_client_local_node_values_publication_binding(
    run.definition,
    namespace_id,
    authority,
    7UL,
    9UL,
  ).unwrap()
  let foreign_publisher = @publication_host.select_client_local_node_values_publication_binding(
    run.definition,
    namespace_id,
    authority,
    7UL,
    10UL,
  ).unwrap()
  let (_, binding) = @publication_host.client_local_node_values_publication_binding_originals(
    publisher,
    run.definition,
  ).unwrap()
  let original : @publication_host.ClientRunJournalEncoding = {
    request,
    definition: run.definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: Some(binding),
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    source_progress: Some("[]"),
    checkpoint: None,
    debug_park: None,
  }
  let run_row : @publication_host.ClientJournalPhysicalRow = {
    key: @publication_host.client_request_scope_cid(request),
    revision: 2L,
    body: @publication_host.client_run_journal_row_body(original).unwrap(),
  }
  let observed = Ref(None)
  bind_model_entry_persistence(active, prepared, admission, entry => {
    let written = @model.prepare_model_call_entry_journal_write(
      entry,
      prepared,
      run.compiled,
      request,
      run.definition,
      run_row,
      _ => Ok(()),
      _ => true,
      _ => true,
    )
    if written is Ok(Some(plan)) {
      observed.val = Some(plan)
      @model.model_call_entry_persistence(entry, prepared, () => {
        guard @model.acknowledge_saved_model_call_entry(entry, prepared)
          is Some(ack) else {
          return @model.Unknown
        }
        @model.Saved(ack)
      })
    } else {
      None
    }
  }).unwrap()
  guard fixture_finish(active, initial_work=work) is Settling(0, work=settled) else {
    abort("original provider response did not reach settlement")
  }
  assert_eq(sends.val, 1)
  let entry = observed.val.unwrap()
  let (_, entry_write, ordinal) = @model.model_call_entry_journal_write_rows(
    entry,
  )
  let entry_row : @publication_host.ClientJournalPhysicalRow = {
    key: entry_write.target.key,
    revision: 0L,
    body: entry_write.body,
  }
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let proof = prepare_call_settlement_original(active, prepared).unwrap()
  assert_true(physical_equal(proof.scope, scope))
  let settled_at = "2026-10-12T00:00:05.123Z"
  let at = @admitted.timestamp_epoch_milliseconds(settled_at).unwrap()
  let funds = Ref(0)
  let clock_reads = Ref(0)
  fn select(run_row, entry_row, selected_publisher, available, permitted) {
    prepare_call_settlement_journal_write(
      active,
      proof,
      entry,
      request,
      selected_publisher,
      run_row,
      entry_row,
      _ => Ok(()),
      size => {
        funds.val += 1
        size <= 4096 && permitted
      },
      _ => available,
      () => {
        clock_reads.val += 1
        Some(at)
      },
    )
  }
  assert_true(
    select(run_row, { ..entry_row, revision: 1L, }, publisher, true, true)
    is Err(@model.ForeignOriginal),
  )
  assert_true(
    select(run_row, { ..entry_row, body: b"foreign", }, publisher, true, true)
    is Err(@model.ForeignOriginal),
  )
  assert_true(
    select(run_row, entry_row, foreign_publisher, true, true)
    is Err(@model.ForeignOriginal),
  )
  assert_true(select(run_row, entry_row, publisher, false, true) is Ok(None))
  assert_eq(funds.val, 0)
  assert_true(
    select(run_row, entry_row, publisher, true, false) is Err(@model.Limit),
  )
  assert_eq(clock_reads.val, 0)
  let plan = select(run_row, entry_row, publisher, true, true).unwrap().unwrap()
  assert_eq(clock_reads.val, 1)
  let (guards, mutation) = call_settlement_journal_write_rows(plan)
  assert_eq(guards.length(), 3)
  assert_eq(guards[0].namespace_name, "client_runs")
  assert_eq(guards[0].row.body, run_row.body)
  assert_eq(guards[1].namespace_name, "client_model_call_originals")
  assert_eq(guards[1].row.body, entry_row.body)
  assert_eq(guards[2].namespace_name, ordinal.target.namespace_name)
  assert_eq(guards[2].row.key, ordinal.target.key)
  assert_eq(guards[2].row.body, ordinal.body)
  assert_eq(mutation.target.namespace_name, "client_model_call_settlements")
  assert_eq(mutation.target.key, entry_row.key)
  assert_true(mutation.expected_revision is None)
  assert_eq(
    mutation.body,
    @model.encode_model_call_settlement_journal(
      request,
      run.definition,
      proof.slot,
      proof.scope_cid,
      proof.slot_cid,
      proof.attempt_cid,
      authority,
      binding,
      "sha256:" + @sha.hex(entry_row.body),
      proof.leaves,
      at,
      4096,
    ).unwrap().body,
  )
  let initial = (entry_write.body.length() + ordinal.body.length()).to_int64()
  let charged_bytes = initial + mutation.body.length().to_int64()
  assert_eq(call_settlement_journal_capacity_target(plan).key, proof.scope_cid)
  assert_true(
    call_settlement_journal_capacity_successor(
      plan,
      None,
      (1L, initial, 1L),
      1L,
      charged_bytes,
      1L,
    )
    is Err(@model.ForeignOriginal),
  )
  assert_true(
    call_settlement_journal_capacity_successor(
      plan,
      Some((initial, 1L)),
      (1L, initial, 1L),
      1L,
      charged_bytes - 1L,
      1L,
    )
    is Err(@model.Limit),
  )
  let growth = call_settlement_journal_capacity_successor(
    plan,
    Some((initial, 1L)),
    (1L, initial, 1L),
    1L,
    charged_bytes,
    1L,
  ).unwrap()
  assert_eq(growth.scope, (charged_bytes, 2L))
  assert_eq(growth.namespace_totals, (1L, charged_bytes, 2L))
  assert_eq(growth.store_reservations, 1L)
  let saved : @publication_host.ClientJournalPhysicalRow = {
    key: mutation.target.key,
    revision: 0L,
    body: mutation.body,
  }
  let original = @model.read_model_call_settlement_original(
    request,
    run.definition,
    publisher,
    scope,
    proof.slot,
    entry_row,
    saved,
    _ => true,
  ).unwrap()
  assert_eq(original.settled_at, settled_at)
  assert_eq(original.locations.length(), proof.leaves.length())
  assert_eq(original.locations[0].cid, entry_row.key)
  let saved_entry = @model.read_saved_model_call_entry(
    scope,
    proof.slot,
    request,
    entry_row,
    _ => true,
  ).unwrap()
  let identity_facts = original
    .identity_facts(saved_entry, Some(proof.outcome))
    .unwrap()
  assert_eq(identity_facts.entry_identity_cid, saved_entry.identity_cid)
  assert_eq(identity_facts.settled_at, settled_at)
  let seal = @publication_host.client_seal_model_journal_settlement_identity
  let identity = seal(identity_facts).unwrap()
  let later_identity = seal({
    ..identity_facts,
    settled_at: "2026-10-12T00:00:05.124Z",
  }).unwrap()
  assert_true(
    @publication.run_evidence_value_identity(identity) !=
    @publication.run_evidence_value_identity(later_identity),
  )
  let saved_text = @utf8.decode(saved.body)
  for replacement in ["", "\"settled_at\":\"2026-02-30T00:00:00.000Z\","] {
    let body = @utf8.encode(
      saved_text.replace(
        old="\"settled_at\":\"" + settled_at + "\",",
        new=replacement,
      ),
    )
    assert_true(body != saved.body)
    assert_true(
      @model.read_model_call_settlement_original(
        request,
        run.definition,
        publisher,
        scope,
        proof.slot,
        entry_row,
        { ..saved, body, },
        _ => true,
      )
      is Err(@model.ForeignOriginal),
    )
  }
  assert_true(
    @model.read_model_call_settlement_original(
      request,
      run.definition,
      foreign_publisher,
      scope,
      proof.slot,
      entry_row,
      saved,
      _ => true,
    )
    is Err(@model.ForeignOriginal),
  )
  assert_true(
    @model.read_model_call_settlement_original(
      request,
      run.definition,
      publisher,
      scope,
      proof.slot,
      { ..entry_row, body: b"foreign", },
      saved,
      _ => true,
    )
    is Err(@model.ForeignOriginal),
  )
  assert_true(call_settlement_journal_matches_saved(plan, saved))
  assert_false(
    call_settlement_journal_matches_saved(plan, { ..saved, revision: 1L, }),
  )
  assert_true(
    @model.acknowledge_model_call_settlement(proof.settlement.unwrap()),
  )
  cancel(active) |> ignore
  assert_true(fixture_finish(active, initial_work=settled) is Stopped(_))
  assert_true(cleanup(active).unwrap())
}
