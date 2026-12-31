///|
// Pure refusal arithmetic within the existing Model owner. These scalar
// counts issue no original startup, physical Ledger, grant or restore proof.
test "shared Mock cap counts authenticated saved and Unknown attempts as spent" {
  let bound : @resources.LedgerLimits = {
    planning_work: 0,
    attempts: 4,
    holdings: 0,
    transfer_bytes: 4000L,
    retained_bytes: 0L,
    execution_bytes: 0L,
  }
  assert_true(
    check_original_mock_attempt_budget(bound, 1, 1, 1, 1000L) is Ok(_),
  )
  assert_true(
    check_original_mock_attempt_budget(
      { ..bound, attempts: 3, },
      1,
      1,
      1,
      1000L,
    )
    is Err(Ledger(@resources.AttemptLimit)),
  )
  assert_true(
    check_original_mock_attempt_budget(
      { ..bound, transfer_bytes: 3999L, },
      1,
      1,
      1,
      1000L,
    )
    is Err(Ledger(@resources.TransferLimit)),
  )
  // Even one slot can retain both an entered Unknown and a reconciliation
  // read reservation. Closing another token cannot erase either history.
  assert_true(
    check_original_mock_attempt_budget(
      { ..bound, attempts: 2, },
      1,
      0,
      1,
      1000L,
    )
    is Err(Ledger(@resources.AttemptLimit)),
  )
  assert_true(
    check_original_mock_attempt_budget(bound, 2147483647, 2147483647, 0, 0L)
    is Err(Ledger(@resources.AttemptLimit)),
  )
}

///|
// Synthetic original startup/trace ports isolate component accounting. They
// are not an SDK grant, authenticated saved call or normal physical recipe.
fn shared_quantity_test_execution(
  capacity : ModelQuantityCapacity,
  retained~ : Int64 = 100L,
) -> ModelExecution raise {
  let rows = prepared_capacity_test_rows()
  let base = prepared_capacity_test_limits(retained)
  let limits = {
    ..base,
    ledger: { ..base.ledger, attempts: 10, transfer_bytes: 20000L, },
  }
  let original = original_startup_test_grant(
    rows,
    limits,
    Some({ tokens: 1320L, cost_units: 20L, duration_ms: 20000L, }),
  )
  let provider = install_model_provider("models/fixture", _ => {
    abort("quantity control never invokes a provider")
  }).unwrap()
  let startup = {
    ..original,
    shared_mock: Some({
      provider,
      limits,
      publication_retained: 0L,
      publication_execution: 0L,
      publication_planning: 0,
      outcome: None,
    }),
  }
  start_model_owned(
    rows,
    Provider(provider),
    "sha256:" + "a".repeat(64),
    limits,
    None,
    durable_calls=true,
    send_mask=Some([false, false]),
    quantity_capacity=Some(capacity),
    original_startup=Some(startup),
  ).unwrap()
}

///|
fn shared_quantity_test_observed_attempt(
  active : ModelExecution,
  slot : Int32,
  tokens : Int64,
) -> Unit {
  let state = active.state
  let reservation = @resources.reserve_attempt(
    state.ledger,
    0L,
    0L,
    0L,
    quantities=Some(state.quantity_capacity.unwrap().per_attempt),
  ).unwrap()
  state.reservations[slot] = reservation
  @resources.mark_quantities_uncertain(state.ledger, reservation).unwrap()
  @resources.observe_quantities(state.ledger, reservation, tokens=Some(tokens)).unwrap()
  let (authority, _, _, _) = restored_attachment_test_originals()
  state.attempts[slot] = {
    attempt: authority,
    call: authority,
    authority,
    reservation: Some(state.quantity_capacity.unwrap().per_attempt),
    input_tokens: Some(tokens),
    output_tokens: Some(0L),
    category: "ok",
    failure: None,
    work: 0,
    response_cid: None,
    output_cid: None,
    response_issuer: None,
    evidence: None,
  }
  @resources.settle_reservation(state.ledger, reservation).unwrap()
}

///|
test "shared Model quantities preserve dedicated observed-use admission and retain Unknown without refund" {
  let capacity : ModelQuantityCapacity = {
    limits: { tokens: 66L, cost_units: 0L, duration_ms: 2000L, },
    per_attempt: { tokens: 33L, cost_units: 0L, duration_ms: 500L, },
  }
  let active = shared_quantity_test_execution(capacity)
  let dedicated = @resources.create_ledger(active.state.limits.ledger).unwrap()
  @resources.configure_quantities(dedicated, capacity.limits).unwrap()
  for slot in 0..<2 {
    assert_true(
      check_original_mock_capacity(
        active.state,
        0L,
        0L,
        reserve_quantities=true,
      )
      is Ok(_),
    )
    shared_quantity_test_observed_attempt(active, slot, 3L)
    let attempt = @resources.reserve_attempt(
      dedicated,
      0L,
      0L,
      0L,
      quantities=Some(capacity.per_attempt),
    ).unwrap()
    @resources.mark_quantities_uncertain(dedicated, attempt).unwrap()
    @resources.observe_quantities(dedicated, attempt, tokens=Some(3L)).unwrap()
    @resources.settle_reservation(dedicated, attempt).unwrap()
  }
  let before = @resources.quantity_usage(active.state.ledger)
  assert_eq(before, @resources.quantity_usage(dedicated))
  assert_eq(before.consumed.tokens, 6L)
  assert_eq(before.uncertain.duration_ms, 1000L)
  // A third envelope fits after two actual three-token observations. Counting
  // three worst-case envelopes would incorrectly reject this original case.
  assert_true(
    check_original_mock_capacity(active.state, 0L, 0L, reserve_quantities=true)
    is Ok(_),
  )
  assert_eq(@resources.quantity_usage(active.state.ledger), before)
  let third = @resources.reserve_attempt(
    active.state.ledger,
    0L,
    0L,
    0L,
    quantities=Some(capacity.per_attempt),
  ).unwrap()
  active.state.reservations[2] = third
  let original_third = @resources.reserve_attempt(
    dedicated,
    0L,
    0L,
    0L,
    quantities=Some(capacity.per_attempt),
  ).unwrap()
  assert_true(
    check_original_mock_capacity(active.state, 0L, 0L, reserve_quantities=true)
    is Err(Ledger(@resources.TokenLimit)),
  )
  assert_true(
    @resources.reserve_attempt(
      dedicated,
      0L,
      0L,
      0L,
      quantities=Some(capacity.per_attempt),
    )
    is Err(@resources.TokenLimit),
  )
  // Unknown consumption stays charged even after physical reservation close.
  @resources.mark_quantities_uncertain(active.state.ledger, third).unwrap()
  @resources.settle_reservation(active.state.ledger, third).unwrap()
  assert_true(
    check_original_mock_capacity(active.state, 0L, 0L, reserve_quantities=true)
    is Err(Ledger(@resources.TokenLimit)),
  )
  @resources.settle_reservation(dedicated, original_third).unwrap()
  assert_true(request_model_cancel(active))
  advance_model_execution(active, 1).unwrap() |> ignore
  assert_true(cleanup_model_execution(active).unwrap())
  assert_eq(@resources.quantity_usage(active.state.ledger).consumed.tokens, 6L)
  assert_eq(
    @resources.quantity_usage(active.state.ledger).uncertain.tokens,
    33L,
  )
}

///|
test "shared Model component ceilings refuse below the parent for reserved and Unknown original slots" {
  for
    (tokens, cost_units, duration_ms, issue) in [
      (65L, 2L, 1000L, @resources.TokenLimit),
      (66L, 1L, 1000L, @resources.CostLimit),
      (66L, 2L, 999L, @resources.DurationLimit),
    ] {
    for unknown in [false, true] {
      let capacity : ModelQuantityCapacity = {
        limits: { tokens, cost_units, duration_ms, },
        per_attempt: { tokens: 33L, cost_units: 1L, duration_ms: 500L, },
      }
      let active = shared_quantity_test_execution(capacity)
      assert_true(
        check_original_mock_capacity(
          active.state,
          0L,
          0L,
          reserve_quantities=true,
        )
        is Ok(_),
      )
      let attempt = @resources.reserve_attempt(
        active.state.ledger,
        0L,
        0L,
        0L,
        quantities=Some(capacity.per_attempt),
      ).unwrap()
      active.state.reservations[0] = attempt
      if unknown {
        @resources.mark_quantities_uncertain(active.state.ledger, attempt).unwrap()
        @resources.settle_reservation(active.state.ledger, attempt).unwrap()
      }
      let before = @resources.quantity_usage(active.state.ledger)
      assert_true(
        check_original_mock_capacity(
          active.state,
          0L,
          0L,
          reserve_quantities=true,
        )
        is Err(Ledger(actual)) &&
        actual == issue,
      )
      assert_eq(@resources.quantity_usage(active.state.ledger), before)
      // The aggregate has room; refusal really came from this component.
      let parent = @resources.reserve_attempt(
        active.state.ledger,
        0L,
        0L,
        0L,
        quantities=Some(capacity.per_attempt),
      ).unwrap()
      @resources.settle_reservation(active.state.ledger, parent).unwrap()
      assert_true(request_model_cancel(active))
      advance_model_execution(active, 1).unwrap() |> ignore
      assert_true(cleanup_model_execution(active).unwrap())
    }
  }
}

///|
// Actual Resource tokens on the same original Model's ledger isolate the
// read-versus-dispatch dimension. Historical evidence is an explicit fixture;
// this does not issue a Model reconciliation token or qualify public recovery.
test "original response lookup retains Unknown without another invocation budget" {
  let quantities : ModelQuantityCapacity = {
    limits: { tokens: 66L, cost_units: 0L, duration_ms: 1000L, },
    per_attempt: { tokens: 33L, cost_units: 0L, duration_ms: 500L, },
  }
  let active = shared_quantity_test_execution(
    quantities,
    retained=100L + 2L * 83920L,
  )
  let state = active.state
  let original = state.original_startup.unwrap()
  let purpose = original.shared_mock.unwrap()
  let limits = {
    ..purpose.limits,
    ledger: { ..purpose.limits.ledger, attempts: 2, },
  }
  state.original_startup = Some({
    ..original,
    shared_mock: Some({ ..purpose, limits, }),
  })
  let unsent = @resources.reserve_attempt(
    state.ledger,
    2000L,
    83920L,
    0L,
    quantities=Some(quantities.per_attempt),
  ).unwrap()
  state.reservations[1] = unsent
  restore_model_unknown_quantities(state, 0).unwrap()
  state.unknown_calls.insert(0)
  let lookup = state.reservations[0]
  let before = @resources.ledger_usage(state.ledger)
  let quantities_before = @resources.quantity_usage(state.ledger)
  assert_eq(before.attempts, 1)
  assert_eq(before.reserved_attempts, 1)
  assert_eq(quantities_before.uncertain, quantities.per_attempt)
  // Another INVOCATION is still refused: the original Unknown and the
  // unsent slot already occupy this selected two-attempt Model contract.
  assert_true(
    check_original_mock_attempt_capacity(state, 2000L, 83920L, 0L)
    is Err(Ledger(@resources.AttemptLimit)),
  )
  check_original_mock_capacity(state, 83920L, 0L).unwrap()
  assert_eq(@resources.ledger_usage(state.ledger), before)
  // Lookup funds its finite bytes on the original reservation. It leaves
  // both the spent attempt and the uncertain quantity charge in place.
  @resources.ensure_transfer_reservation_capacity(state.ledger, lookup, 2000L).unwrap()
  @resources.grow_execution_reservation_capacity(
    state.ledger,
    lookup,
    83920L,
    0L,
  ).unwrap()
  @resources.consume_reserved_attempt(state.ledger, lookup).unwrap()
  let after = @resources.ledger_usage(state.ledger)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.reserved_attempts, before.reserved_attempts)
  assert_eq(
    after.reserved_transfer_bytes,
    before.reserved_transfer_bytes + 2000L,
  )
  assert_eq(
    after.reserved_retention_bytes,
    before.reserved_retention_bytes + 83920L,
  )
  assert_eq(@resources.quantity_usage(state.ledger), quantities_before)
  assert_true(
    state.reservations.get(0) is Some(same) && physical_equal(same, lookup),
  )
  assert_true(state.unknown_calls.contains(0))
  assert_true(
    state.reservations.get(1) is Some(same) && physical_equal(same, unsent),
  )
  let (_, uncertain, _) = @resources.reservation_quantity_state(
    state.ledger,
    lookup,
  ).unwrap()
  assert_eq(uncertain, Some(quantities.per_attempt))
  assert_true(
    check_original_mock_attempt_capacity(state, 2000L, 83920L, 0L)
    is Err(Ledger(@resources.AttemptLimit)),
  )
  request_model_cancel(active) |> ignore
  advance_model_execution(active, 1).unwrap() |> ignore
  assert_true(cleanup_model_execution(active).unwrap())
  assert_eq(@resources.ledger_usage(state.ledger).attempts, 1)
  // Cleanup retires physical custody without erasing historical Unknown.
  assert_true(state.unknown_calls.contains(0))
  assert_eq(
    @resources.reservation_quantity_state(state.ledger, lookup).unwrap().1,
    Some(quantities.per_attempt),
  )
}

///|
test "original proof growth fits the Plan quote at every count and rejects either byte axis one byte short" {
  let rows = prepared_capacity_test_rows()
  let task = @infer.model_task(@relation.prepared_infer_rows_owner(rows))
  let (base_proof, base_workspace) = model_attempt_proof_construction(
    task,
    BaseProof,
  ).unwrap()
  let (reported_proof, reported_workspace) = model_attempt_proof_construction(
    task,
    WithProviderReport,
  ).unwrap()
  let attempt_execution = physical_preflight_metadata_bytes
  for count in [0, 1, 128, 129, 1000] {
    let (proof_retained, proof_execution) = durable_model_attempt_proof_bounds(
      task, count,
    ).unwrap()
    assert_eq(proof_retained, reported_proof * count.to_int64())
    if count == 0 {
      assert_eq(proof_execution, 0L)
      continue
    }
    assert_eq(proof_execution, proof_retained + reported_workspace)
    let exact_execution = 5L + attempt_execution + proof_execution
    let base = prepared_capacity_test_limits(100L + proof_retained)
    for
      (component_r, component_e, parent_r, parent_e) in [
        (0L, 0L, 0L, 0L),
        (1L, 0L, 0L, 0L),
        (0L, 1L, 0L, 0L),
        (0L, 0L, 1L, 0L),
        (0L, 0L, 0L, 1L),
      ] {
      let component = {
        ..base,
        ledger: {
          ..base.ledger,
          retained_bytes: 100L + proof_retained - component_r,
          execution_bytes: exact_execution - component_e,
        },
      }
      let parent = {
        ..base,
        ledger: {
          ..base.ledger,
          retained_bytes: 100L + proof_retained - parent_r,
          execution_bytes: exact_execution - parent_e,
        },
      }
      let original = original_startup_test_grant(rows, parent, None)
      let provider = install_model_provider("models/fixture", _ => {
        abort("accounting for closed proof growth must not dispatch")
      }).unwrap()
      let startup = {
        ..original,
        shared_mock: Some({
          provider,
          limits: component,
          publication_retained: 0L,
          publication_execution: 0L,
          publication_planning: 0,
          outcome: None,
        }),
      }
      let active = start_model_owned(
        rows,
        Provider(provider),
        "sha256:" + "a".repeat(64),
        component,
        None,
        durable_calls=true,
        send_mask=Some([false, false]),
        original_startup=Some(startup),
      ).unwrap()
      let state = active.state
      state.reservations[0] = @resources.reserve_attempt(
        state.ledger,
        0L,
        0L,
        attempt_execution,
      ).unwrap()
      for _ in 0..<count {
        grow_original_model_attempt_proof(state, base_proof, base_workspace).unwrap()
      }
      for _ in 0..<(count - 1) {
        grow_original_model_attempt_proof(
          state,
          reported_proof - base_proof,
          reported_workspace,
        ).unwrap()
      }
      let before = @resources.ledger_usage(state.ledger)
      let admitted = grow_original_model_attempt_proof(
        state,
        reported_proof - base_proof,
        reported_workspace,
      )
      if component_r == 0L &&
        component_e == 0L &&
        parent_r == 0L &&
        parent_e == 0L {
        admitted.unwrap()
        assert_eq(
          @resources.ledger_usage(state.ledger).reserved_execution_bytes,
          exact_execution,
        )
      } else {
        let issue = if component_r > 0L || parent_r > 0L {
          @resources.RetentionLimit
        } else {
          @resources.ExecutionLimit
        }
        assert_eq(admitted, Err(Ledger(issue)))
        assert_eq(@resources.ledger_usage(state.ledger), before)
      }
      assert_true(request_model_cancel(active))
      advance_model_execution(active, 1).unwrap() |> ignore
      assert_true(cleanup_model_execution(active).unwrap())
      assert_eq(@resources.ledger_usage(state.ledger).live_reservations, 0)
      assert_eq(
        @resources.ledger_usage(state.ledger).reserved_execution_bytes,
        0L,
      )
    }
  }
}

///|
test "sealed Model proofs fit the retained quote and preserve their wire on readback" {
  let rows = prepared_capacity_test_rows()
  let task = @infer.model_task(@relation.prepared_infer_rows_owner(rows))
  let pin = restored_attachment_test_pin
  let (authority, call, _, _) = restored_attachment_test_originals()
  let attempt = seal_model_call_attempt(
    @publication.run_evidence_value_identity(call),
    pin("a"),
    pin("b"),
    pin("c"),
    @publication.run_evidence_value_identity(authority),
    @environment.model_task_connector(task),
  ).unwrap()
  let escaped = "\u0001".repeat(256)
  let metadata : Map[String, Json] = Map([])
  metadata["m".repeat(64)] = Json::string(escaped)
  let report : @publication.ModelCaptureObservation = {
    origin: @publication.Reported,
    provider_model: Some(escaped),
    provider_revision: None,
    provider_request_id: Some(escaped),
    gateway_request_id: None,
    input_tokens: None,
    output_tokens: None,
    provider_finish_reason: Some(escaped),
    historical_finish_reason: None,
    response_profile_cid: Some(pin("d")),
    response_complete: Some(false),
    raw_response_artifact_cid: Some(pin("e")),
    provider_metadata: Some(
      @canonical.from_json(Json::object(metadata), 256, 8, 16384),
    ),
    observed_at: "2026-12-31T00:00:00.000Z",
  }
  for
    (category, failure, observation) in [
      ("ok", None, None),
      ("provider_failure", Some("truncated"), Some(report)),
      (
        "provider_failure",
        Some("refusal"),
        Some({ ..report, raw_response_artifact_cid: Some(pin("f")), }),
      ),
      ("result_unknown", Some("result_unknown"), None),
      ("cancelled", Some("cancelled"), None),
    ] {
    let trace : ModelAttemptTrace = {
      attempt,
      call,
      authority,
      reservation: Some({ tokens: 19000L, cost_units: 0L, duration_ms: 30000L, }),
      input_tokens: if category == "ok" {
        Some(150L)
      } else {
        None
      },
      output_tokens: if category == "ok" {
        Some(25L)
      } else {
        None
      },
      category,
      failure,
      work: 17,
      response_cid: None,
      output_cid: None,
      response_issuer: None,
      evidence: None,
    }
    let proof = seal_model_attempt_proof(
      trace,
      prepared_capacity_test_limits(100L),
      observation,
    ).unwrap()
    let (retained, _) = model_attempt_proof_construction(
      task,
      if observation is Some(_) {
        WithProviderReport
      } else {
        BaseProof
      },
    ).unwrap()
    assert_true(
      settled_model_attempt_proof_retained_bytes(proof).unwrap() <= retained,
    )
    for leaf in [proof.attempt, proof.accounting, proof.outcome] {
      let wire = @publication.run_evidence_value_json(leaf)
      let restored = @publication.admit_run_evidence_value(
        @publication.run_evidence_value_name(leaf),
        wire,
        model_attempt_proof_codec_bytes,
        256,
        8,
      ).unwrap()
      assert_eq(@publication.run_evidence_value_json(restored), wire)
      assert_eq(
        @publication.run_evidence_value_identity(restored),
        @publication.run_evidence_value_identity(leaf),
      )
    }
  }
}
