///|
fn evidence_account(
  outcome : @authorization.ConfiguredOutcome,
  operations~ : Array[String] = ["infer"],
) -> @authorization.AdmittedAccountConfiguration {
  @authorization.admit_account_configuration({
    account_id: "infer-fixture",
    entries: [
      {
        entry_id: "model-policy",
        outcome,
        scope: {
          principal: @authorization.All,
          connection: @authorization.All,
          resource: @authorization.All,
          operation: @authorization.AnyOf(operations),
        },
        exclusions: [],
      },
    ],
    bootstrap: None,
  }).unwrap()
}

///|
fn prepare_attempt_evidence(
  active : Execution,
  calls : Ref[Int32],
  current : Ref[@authorization.AdmittedAccountConfiguration],
  now : Ref[String],
  slots~ : Int32 = 1,
) -> Int64 raise {
  let (_, prepared, admission, work) = entry_gate_fixture(
    calls,
    current,
    now,
    Ref(Some(egress_fixture_observation())),
    start_original=Some(() => active),
    slots~,
  )
  bind_model_dispatch(active, prepared, admission, entry => {
    @model.acknowledge_model_call_entry(entry, prepared) is Some(_)
  }).unwrap()
  work
}

///|
fn evidence_authorize(
  active : Execution,
  calls : Ref[Int32],
  slots~ : Int32 = 1,
) -> Int64 raise {
  prepare_attempt_evidence(
    active,
    calls,
    Ref(evidence_account(@authorization.Allow)),
    Ref("2026-10-02T00:00:00.000Z"),
    slots~,
  )
}

///|
fn finish_attempt_evidence(
  active : Execution,
  initial_work : Int64,
) -> Poll raise {
  let mut poll = fixture_finish(active, initial_work~)
  while poll is Settling(_, work~) {
    assert_true(
      @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
    )
    poll = fixture_finish(active, initial_work=work)
  }
  poll
}

///|
test "common model owner issues mixed slot attempt accounting and authority proofs" {
  let calls = Ref(0)
  let active = failed_outcome_start(
    @model.Timeout,
    calls,
    rows="[{\"id\":\"a\",\"text\":\"first\"},{\"id\":\"b\",\"text\":\"second\"}]",
    mixed=true,
  )
  let input_work = evidence_authorize(active, calls, slots=2)
  assert_true(finish_attempt_evidence(active, input_work) is Complete(_, ..))
  assert_eq(calls.val, 2)
  let model = active.model.unwrap()
  let read = acquire_capture(active).unwrap()
  let failed = @model.model_execution_issued_slot_capture(model, 0).unwrap()
  let success = @model.model_execution_issued_slot_capture(model, 1).unwrap()
  assert_true(@model.bind_verified_model_slot_capture(read, 0, failed) is Ok(_))
  assert_true(
    @model.bind_verified_model_slot_capture(read, 1, success) is Ok(_),
  )
  assert_true(
    @model.bind_verified_model_slot_capture(read, 0, success) is Err(_),
  )
  let first = @model.model_execution_attempt_evidence(model, 0).unwrap()
  let second = @model.model_execution_attempt_evidence(model, 1).unwrap()
  let a = @model.model_attempt_accounting(first)
  let b = @model.model_attempt_accounting(second)
  let wire_a = @publication.run_evidence_value_json(a)
  let wire_b = @publication.run_evidence_value_json(b)
  assert_true(wire_a.contains("\"input_tokens\":null"))
  assert_true(wire_a.contains("\"output_tokens\":null"))
  assert_true(wire_a.contains("\"uncertain_wire_bytes\":66536"))
  assert_true(wire_b.contains("\"input_tokens\":1"))
  assert_true(wire_b.contains("\"output_tokens\":2"))
  assert_true(wire_b.contains("\"cost_units\":null"))
  assert_true(wire_b.contains("\"duration_ms\":null"))
  for changed in 0..<3 {
    assert_true(
      @model.verify_model_execution_attempt_evidence(
        model,
        0,
        if changed == 0 {
          @model.model_attempt_identity(second)
        } else {
          @model.model_attempt_identity(first)
        },
        if changed == 1 {
          b
        } else {
          a
        },
        if changed == 2 {
          @model.model_attempt_outcome(second)
        } else {
          @model.model_attempt_outcome(first)
        },
        @model.model_attempt_authority(first),
      )
      is Err(@model.OutputIdentity),
    )
  }
  assert_true(
    @model.verify_model_execution_attempt_evidence(
      model,
      0,
      @model.model_attempt_identity(first),
      a,
      @model.model_attempt_outcome(first),
      @model.model_attempt_authority(first),
    )
    is Ok(_),
  )
  assert_true(@model.release_verified_model_capture(read))
  assert_true(cleanup(active).unwrap())
  assert_eq(
    @publication.run_evidence_value_identity(
      @model.model_attempt_accounting(
        @model.model_execution_attempt_evidence(model, 0).unwrap(),
      ),
    ),
    @publication.run_evidence_value_identity(a),
  )
  assert_eq(calls.val, 2)
}

///|
test "model dispatch evidence cannot override deny or adopt late execution" {
  let calls = Ref(0)
  let at = Ref("2026-10-02T00:00:00.000Z")
  let (active, prepared, permit, work) = entry_gate_fixture(
    calls,
    Ref(evidence_account(@authorization.Allow)),
    at,
    Ref(Some(egress_fixture_observation())),
    start_original=Some(() => failed_outcome_start(@model.Timeout, calls)),
    slots=1,
  )
  let { compiled, definition, } = active.run_binding.unwrap()
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let denied = evidence_account(@authorization.Deny)
  assert_true(
    @publication_host.issue_client_infer_dispatch_admission(
      compiled,
      definition,
      denied,
      "fixture-principal",
      at.val,
      model_scope=Some(scope),
      observe_clock=() => at.val,
      observe_current=() => Ok((denied, at.val)),
    )
    is Err(@publication_host.Authorization(@authorization.Denied)),
  )
  assert_true(work > 0L)
  assert_eq(calls.val, 0)
  assert_true(
    bind_dispatch_admission(active, permit) is Err(IncompleteExecution),
  )
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=work) is Stopped(_))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 0)
}

///|
test "model dispatch rechecks current account and lifetime after prefix progress" {
  for expired in [false, true] {
    let calls = Ref(0)
    let active = failed_outcome_start(@model.Timeout, calls)
    let current = Ref(evidence_account(@authorization.Allow))
    let at = Ref("2026-10-02T00:00:00.000Z")
    let prefix_work = prepare_attempt_evidence(active, calls, current, at)
    if expired {
      at.val = "2100-01-01T00:00:00.000Z"
    } else {
      current.val = evidence_account(@authorization.Deny)
    }
    let terminal = finish_attempt_evidence(active, prefix_work)
    if expired {
      assert_true(
        terminal
        is Failed(Model(@model.Authorization(@publication_host.Expired)), ..),
      )
    } else {
      assert_true(
        terminal
        is Failed(
          Model(
            @model.Authorization(
              @publication_host.Authorization(@authorization.ForeignDecision),
            ),
          ),
          ..
        ),
      )
    }
    assert_eq(calls.val, 0)
    assert_eq(stopped_attempt_count(active), Some(0))
    assert_true(acquire_capture(active) is None)
    assert_true(cleanup(active).unwrap())
    assert_eq(calls.val, 0)
  }
}

///|
test "cancelled dispatched attempt retains proof without adopting a slot" {
  let calls = Ref(0)
  // The call has already entered. Exercise a transport that acknowledges
  // cancellation, since a returned timeout remains its own observed failure.
  let active = failed_outcome_start(
    @model.Cancelled,
    calls,
    cancel_after_failure=true,
  )
  let input_work = evidence_authorize(active, calls)
  assert_eq(stopped_attempt_count(active), None)
  assert_true(finish_attempt_evidence(active, input_work) is Stopped(_))
  assert_eq(stopped_attempt_count(active), Some(1))
  assert_eq(calls.val, 1)
  let model = active.model.unwrap()
  let proof = @model.model_execution_attempt_evidence(model, 0).unwrap()
  assert_true(
    @publication.run_evidence_value_json(@model.model_attempt_outcome(proof)).contains(
      "\"category\":\"cancelled\"",
    ),
  )
  assert_true(
    @publication.run_evidence_value_json(@model.model_attempt_accounting(proof)).contains(
      "\"uncertain_wire_bytes\":66536",
    ),
  )
  assert_true(@model.model_execution_issued_slot_capture(model, 0) is Err(_))
  assert_true(acquire_capture(active) is None)
  assert_true(cleanup(active).unwrap())
  assert_eq(stopped_attempt_count(active), None)
  assert_true(@model.model_execution_attempt_evidence(model, 0) is Ok(_))
  assert_eq(calls.val, 1)
}

///|
test "attempt evidence storage is reserved before physical dispatch" {
  // One request/response envelope plus five bounded evidence documents.
  let exact = 66536L + 5L * 16384L
  for retained in [exact, exact - 1L] {
    let calls = Ref(0)
    let base = standard_limits()
    let limits = {
      ..base,
      model: {
        ..base.model,
        ledger: { ..base.model.ledger, retained_bytes: retained, },
      },
    }
    let active = failed_outcome_start(@model.Timeout, calls, limits~)
    let terminal = if retained == exact {
      let work = evidence_authorize(active, calls)
      finish_attempt_evidence(active, work)
    } else {
      // The live gate reserves its durable evidence before it asks for a Scope.
      prepare_fixture_model_call_gate(active, () => {
        Some(egress_fixture_observation())
      })
      fixture_finish(active)
    }
    if retained == exact {
      assert_true(terminal is Complete(_, ..))
      assert_eq(calls.val, 1)
    } else {
      assert_true(
        terminal is Failed(Model(@model.Ledger(@resources.RetentionLimit)), ..),
      )
      assert_eq(calls.val, 0)
    }
    let model = active.model.unwrap()
    assert_true(cleanup(active).unwrap())
    assert_eq(
      @model.model_execution_resource_usage(model).reserved_retention_bytes,
      0L,
    )
  }
}

///|
test "cleanup cannot issue previously unencoded attempt evidence" {
  let calls = Ref(0)
  let active = failed_outcome_start(@model.Timeout, calls)
  let input_work = evidence_authorize(active, calls)
  assert_true(finish_attempt_evidence(active, input_work) is Complete(_, ..))
  let model = active.model.unwrap()
  assert_true(cleanup(active).unwrap())
  assert_true(
    @model.model_execution_attempt_evidence(model, 0)
    is Err(@model.OutputIdentity),
  )
  assert_true(@model.model_execution_issued_slot_capture(model, 0) is Err(_))
  assert_eq(calls.val, 1)
}

///|
test "stored attempt leaves replay without a provider and reject proof substitution" {
  let document = infer_fixture_program.replace(
    old="[{\"id\":\"a\",\"text\":\"hello\"}]",
    new="[{\"id\":\"b\",\"text\":\"second\"},{\"id\":\"a\",\"text\":\"first\"}]",
  )
  for success_slot in [0, 1] {
    let success_key = if success_slot == 0 { "a" } else { "b" }
    let answers : Map[String, Json] = Map([])
    answers[success_key] = Json::object({
      "reason": Json::null(),
      "risk": Json::string("low"),
    })
    let answer_document = fixture_canonical(
      Json::object({
        "task": Json::string("model-task:mock.v1"),
        "answers": Json::object({ "by_key": Json::object(answers) }),
      }),
    )
    let sent = Ref(0)
    let (original, installation, profile, read, ledger, _, _) = original_mock_fixture(
      sent,
      document~,
      answer_document~,
      slots=2,
    )
    guard finish_attempt_evidence(original, original.work)
      is Complete(expected, ..) else {
      abort("the original Model must settle both keys")
    }
    assert_eq(@relation.completed_row_count(expected), 2)
    assert_eq(sent.val, 2)
    let model = original.model.unwrap()
    let slots = Array::makei(2, slot => {
      @model.model_execution_issued_slot_capture(model, slot).unwrap()
    })
    let proofs = Array::makei(2, slot => saved_model_fixture_proof(model, slot))
    let saved = acquire_capture(original).unwrap()
    let (bundle, _) = read_exported_model_fixture_capture(saved)
    assert_eq(@publication.model_capture_bundle_count(bundle), 1)
    assert_true(@model.release_verified_model_capture(saved))
    restored_host_output_fixture_close(
      original, ledger, read, installation, profile,
    )

    let inventory = @model.model_call_recovery_inventory(2, Some((24L, 4L)), _ => {
      Ok((Some(true), 12L))
    }).unwrap()
    let resent = Ref(0)
    let (active, installation, profile, read, ledger, _, _) = original_mock_fixture(
      resent,
      document~,
      answer_document~,
      slots=2,
      restored_input=true,
      deferred_answers=true,
      saved_inventory=inventory,
    )
    let prepared = prepared_call_set(active).unwrap()
    assert_true(
      @model.restore_prepared_model_call(
        prepared,
        success_slot,
        slots[success_slot],
        proofs[success_slot],
        None,
        None,
        settlement=@model.ConfirmedSettlement,
      )
      is Err(@model.OutputIdentity),
    )
    let failed_slot = 1 - success_slot
    let stored = slots[failed_slot]
    let original = proofs[failed_slot]
    let before_refusals = @resources.ledger_usage(ledger)
    assert_true(
      @model.restore_prepared_model_call(
        prepared,
        failed_slot,
        stored,
        { ..original, outcome: proofs[success_slot].outcome, },
        None,
        None,
        settlement=@model.ConfirmedSettlement,
      )
      is Err(
        @model.InvocationEvidence(
          @publication.RunEvidenceReferenceMismatch("model_attempt_evidence"),
        ),
      ),
    )
    assert_true(
      @model.restore_prepared_model_call(
        prepared,
        failed_slot,
        stored,
        original,
        Some(bundle),
        None,
        settlement=@model.ConfirmedSettlement,
      )
      is Err(@model.OutputIdentity),
    )
    guard @json.parse(@publication.run_evidence_value_json(stored))
      is Object(fields) else {
      abort("the issued failure slot must be an object")
    }
    fields.remove("self_cid") |> ignore
    let foreign_policy = Json::string("sha256:" + "d".repeat(64))
    assert_true(fields["policy_cid"] != foreign_policy)
    fields["policy_cid"] = foreign_policy
    let changed = slot_binding_seal(Json::object(fields))
    assert_true(
      @model.restore_prepared_model_call(
        prepared,
        failed_slot,
        changed,
        original,
        None,
        None,
        settlement=@model.ConfirmedSettlement,
      )
      is Err(@model.RequestIdentity),
    )
    assert_eq(@resources.ledger_usage(ledger), before_refusals)
    assert_eq(resent.val, 0)
    for slot in 0..<2 {
      let response = if slot == success_slot { Some(bundle) } else { None }
      @model.restore_prepared_model_call(
        prepared,
        slot,
        slots[slot],
        proofs[slot],
        response,
        None,
        settlement=@model.ConfirmedSettlement,
      ).unwrap()
    }
    assert_true(@publication.release_model_capture_bundle_read(bundle))
    guard fixture_finish(active, initial_work=active.work)
      is Complete(output, ..) else {
      abort("both original settlements must restore without dispatch")
    }
    assert_eq(@relation.completed_row_count(output), 2)
    let model = active.model.unwrap()
    for (slot, key) in [(0, "a"), (1, "b")] {
      assert_true(
        @relation.completed_cell(output, slot, 0) is Some(@relation.Text(value)) &&
        value == key,
      )
      assert_eq(
        @publication.run_evidence_value_identity(
          @model.model_execution_issued_slot_capture(model, slot).unwrap(),
        ),
        @publication.run_evidence_value_identity(slots[slot]),
      )
      if slot == success_slot {
        assert_true(
          @relation.completed_cell(output, slot, 1)
          is Some(@relation.Text("ok")),
        )
        guard @relation.completed_cell(output, slot, 2)
          is Some(@relation.Captured(@admitted.Object(fields))) else {
          abort("the saved success must retain the original typed answer")
        }
        assert_true(
          @admitted.element_at(fields, 1)
          is Some(("risk", @admitted.Text("low"))),
        )
      } else {
        assert_true(
          @relation.completed_cell(output, slot, 1)
          is Some(@relation.Text("failed:refusal")),
        )
        assert_true(
          @relation.completed_cell(output, slot, 2) is Some(@relation.Null),
        )
      }
    }
    let resource_use = @model.model_execution_resource_usage(model)
    assert_eq(resource_use.attempts, 0)
    assert_eq(resource_use.transferred_bytes, 0L)
    restored_host_output_fixture_close(
      active, ledger, read, installation, profile,
    )
    assert_eq(resent.val, 0)
  }
}

///|
test "reported Model token overrun preserves the original attempt proof without output" {
  let calls = Ref(0)
  let original = async_response_observation(None)
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    Ref(0),
    [],
    Ref(true),
    Ref(true),
    @model.PhysicalResponse({
      ..original,
      observation: {
        ..original.observation,
        input_tokens: Some(1L),
        output_tokens: Some(1000L),
      },
    }),
  )
  let poll = fixture_finish(active, initial_work=prefix)
  let terminal = match poll {
    Settling(0, work~) => {
      assert_true(
        @model.acknowledge_model_call_settlement(
          call_settlement(active).unwrap(),
        ),
      )
      fixture_finish(active, initial_work=work)
    }
    _ => poll
  }
  assert_true(
    terminal is Failed(Model(@model.Ledger(@resources.TokenLimit)), ..),
  )
  assert_eq(calls.val, 1)
  assert_true(acquire_output(active) is None)
  assert_true(acquire_capture(active) is None)
  let model = active.model.unwrap()
  let proof = @model.model_execution_attempt_evidence(model, 0).unwrap()
  let accounting = @publication.run_evidence_value_json(
    @model.model_attempt_accounting(proof),
  )
  assert_true(accounting.contains("\"input_tokens\":1,"))
  assert_true(accounting.contains("\"output_tokens\":1000,"))
  assert_true(accounting.contains("\"cost_units\":null,"))
  assert_true(accounting.contains("\"cumulative_work\":"))
  assert_false(accounting.contains("\"cumulative_work\":0,"))
  let outcome = @publication.run_evidence_value_json(
    @model.model_attempt_outcome(proof),
  )
  assert_true(outcome.contains("\"category\":\"contract_violation\""))
  assert_true(outcome.contains("\"failure\":\"budget_exceeded\""))
}
