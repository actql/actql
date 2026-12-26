///|
// Actual original Model/Read/Resource, with the existing synthetic provider.
// This establishes common ordering/custody, not physical Sink or normal I/O.
test "usage continuation holds same publication through record and pending child cleanup" {
  for
    (typed, result, expected) in [
      (false, @model.CaptureComplete, @model.Complete),
      (true, @model.CaptureComplete, @model.Complete),
      (true, @model.Unavailable, @model.RequiredUnavailable),
      (true, @model.CaptureIncomplete, @model.SinkFailure),
      (true, @model.Denied, @model.ReadDenied),
      (false, @model.CaptureIncomplete, @model.SinkFailure),
      (false, @model.Denied, @model.ReadDenied),
    ] {
    let (active, ledger, _) = original_observation_test_start()
    assert_true(fixture_finish(active) is Complete(_, ..))
    let capture = acquire_capture(active).unwrap()
    let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
    let usage = begin_original_infer_usage_publication(
      active, capacity, capture, 9L, 9L, 4096,
    ).unwrap()
    let quantities = @resources.quantity_usage(ledger)
    let retain = next_original_infer_usage_action(usage).unwrap().unwrap()
    assert_eq(@model.original_model_usage_action_kind(retain), Some("retain"))
    assert_false(release_original_infer_publication_capacity(capacity).unwrap())
    assert_true(
      next_original_infer_usage_action(usage)
      is Err(Model(@model.OutputIdentity)),
    )
    assert_true(
      observe_original_infer_usage_action(usage, retain, @model.Recorded)
      is Err(Model(@model.OutputIdentity)),
    )
    observe_original_infer_usage_action(usage, retain, @model.CopyRetained).unwrap()
    assert_true(
      observe_original_infer_usage_action(usage, retain, @model.CopyRetained)
      is Err(Model(@model.OutputIdentity)),
    )
    let authorize = next_original_infer_usage_action(usage).unwrap().unwrap()
    let slot_cid = @publication.run_evidence_value_identity(
      @model.verified_model_capture_call_at(capture, 0).unwrap(),
    )
    let attempt = @model.model_execution_attempt_evidence(
      active.model.unwrap(),
      0,
    ).unwrap()
    let attempt_cid = @publication.run_evidence_value_identity(
      @model.model_attempt_identity(attempt),
    )
    assert_false(
      original_infer_usage_binding_matches(
        usage, authorize, slot_cid, "foreign",
      ),
    )
    assert_true(
      observe_original_infer_usage_action(usage, authorize, @model.Authorized)
      is Err(Model(@model.OutputIdentity)),
    )
    assert_true(
      original_infer_usage_binding_matches(
        usage, authorize, slot_cid, attempt_cid,
      ),
    )
    observe_original_infer_usage_action(usage, authorize, @model.Authorized).unwrap()
    let borrow_input = if typed {
      Some((slot : Int32, remaining : Int32) => {
        if slot == 0 &&
          remaining == 4096 &&
          expected != @model.RequiredUnavailable {
          Some("入力")
        } else {
          None
        }
      })
    } else {
      None
    }
    let capture_action = next_original_infer_usage_action(usage, borrow_input?)
      .unwrap()
      .unwrap()
    let record = if expected == @model.RequiredUnavailable {
      // A missing original goes straight to one receipt with no sink handoff.
      capture_action
    } else {
      assert_eq(
        @model.original_model_usage_action_kind(capture_action),
        Some("capture"),
      )
      assert_true(
        @model.original_model_usage_action_wire(capture_action)
        .unwrap()
        .contains(if typed { "入力" } else { "input_tokens" }),
      )
      observe_original_infer_usage_action(usage, capture_action, result).unwrap()
      next_original_infer_usage_action(usage).unwrap().unwrap()
    }
    assert_eq(@model.original_model_usage_action_kind(record), Some("record"))
    assert_eq(original_infer_usage_completion(usage), expected)
    assert_eq(original_infer_usage_item_count(usage), 1)
    assert_eq(original_infer_usage_item(usage, 0), Some((0, expected)))
    assert_eq(original_infer_usage_item_attempt(usage, 0), Some(attempt_cid))
    assert_false(release_original_infer_publication_capacity(capacity).unwrap())
    observe_original_infer_usage_action(usage, record, @model.Recorded).unwrap()
    let retire = next_original_infer_usage_action(usage).unwrap().unwrap()
    let before = @resources.ledger_usage(ledger)
    observe_original_infer_usage_action(usage, retire, @model.CleanupPending).unwrap()
    assert_false(release_original_infer_publication_capacity(capacity).unwrap())
    assert_eq(@resources.ledger_usage(ledger), before)
    observe_original_infer_usage_action(usage, retire, @model.CleanupComplete).unwrap()
    assert_true(next_original_infer_usage_action(usage).unwrap() is None)
    assert_eq(@resources.quantity_usage(ledger), quantities)
    assert_true(@model.release_verified_model_capture(capture))
    assert_true(release_original_infer_publication_capacity(capacity).unwrap())
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "usage refusal and stop preserve same child without a capture or resend" {
  for adopted in [false, true] {
    let (active, ledger, _) = original_observation_test_start()
    assert_true(fixture_finish(active) is Complete(_, ..))
    let capture = acquire_capture(active).unwrap()
    let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
    let usage = begin_original_infer_usage_publication(
      active, capacity, capture, 9L, 9L, 4096,
    ).unwrap()
    let before = @resources.quantity_usage(ledger)
    let retain = next_original_infer_usage_action(usage).unwrap().unwrap()
    if adopted {
      observe_original_infer_usage_action(usage, retain, @model.CopyRetained).unwrap()
      let authorize = next_original_infer_usage_action(usage).unwrap().unwrap()
      stop_original_infer_usage_publication(usage)
      // Cancel is a request. It does not consume an outstanding callback.
      assert_false(
        release_original_infer_publication_capacity(capacity).unwrap(),
      )
      assert_true(
        next_original_infer_usage_action(usage)
        is Err(Model(@model.OutputIdentity)),
      )
      observe_original_infer_usage_action(
        usage,
        authorize,
        @model.CallbackFailed,
      ).unwrap()
    } else {
      observe_original_infer_usage_action(usage, retain, @model.CopyRefused).unwrap()
    }
    let retire = next_original_infer_usage_action(usage).unwrap().unwrap()
    assert_eq(@model.original_model_usage_action_kind(retire), Some("retire"))
    assert_eq(
      original_infer_usage_completion(usage),
      @model.RequiredUnavailable,
    )
    observe_original_infer_usage_action(usage, retire, @model.CleanupPending).unwrap()
    assert_false(release_original_infer_publication_capacity(capacity).unwrap())
    observe_original_infer_usage_action(usage, retire, @model.CleanupComplete).unwrap()
    assert_eq(@resources.quantity_usage(ledger), before)
    assert_true(@model.release_verified_model_capture(capture))
    assert_true(release_original_infer_publication_capacity(capacity).unwrap())
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "usage None carrier reserves its structural reference before construction exact and one short" {
  // Independently: the added optional reference is 8 bytes on both existing
  // retained/execution axes. The supplied payload remains 1/1, hence 9/9.
  for
    (remaining_retained, remaining_execution) in [(9L, 9L), (8L, 9L), (9L, 8L)] {
    let (active, _, _, _, _, _, ledger) = model_resource_park_test_start(
      max_reservations=5,
    )
    assert_true(fixture_finish(active) is Complete(_, ..))
    let limits = @resources.ledger_limits(ledger)
    let before = @resources.ledger_usage(ledger)
    let filler = @resources.reserve_capacity(
      ledger,
      limits.retained_bytes -
      before.held_bytes -
      before.reserved_retention_bytes -
      remaining_retained,
      limits.execution_bytes -
      before.reserved_execution_bytes -
      remaining_execution,
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let result = reserve_original_infer_publication_capacity(active, 1L, 1L)
    if remaining_retained == 9L && remaining_execution == 9L {
      let capacity = result.unwrap()
      assert_eq(@model.original_model_publication_retained_bytes(capacity), 9L)
      assert_eq(@model.original_model_publication_execution_bytes(capacity), 9L)
      assert_eq(
        @resources.ledger_usage(ledger).reserved_retention_bytes,
        before.reserved_retention_bytes + 9L,
      )
      assert_true(
        release_original_infer_publication_capacity(capacity).unwrap(),
      )
    } else {
      assert_true(result is Err(Model(@model.Ledger(_))))
      assert_eq(@resources.ledger_usage(ledger), before)
    }
    @resources.settle_capacity(ledger, filler).unwrap()
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "installed Model publication refuses a short parent after the original call settles" {
  // The installed Run contributes 1,000,000 bytes on each axis. Its existing
  // optional publication carrier owns one additional 8-byte reference.
  let payload_bytes = 1000000L
  let required = payload_bytes + 8L
  for
    (retained, execution) in [
      (required, required),
      (required - 1L, required),
      (required, required - 1L),
      (payload_bytes - 1L, required),
      (required, payload_bytes - 1L),
    ] {
    let completed_calls = Ref(0)
    let (active, ledger, _) = original_observation_test_start(
      provider=original_funded_start_provider(completed_calls),
      spare_publication_slot=true,
    )
    assert_true(fixture_finish(active) is Complete(_, ..))
    assert_eq(completed_calls.val, 1)
    let limits = @resources.ledger_limits(ledger)
    let used = @resources.ledger_usage(ledger)
    let occupied = @resources.reserve_capacity(
      ledger,
      limits.retained_bytes -
      used.held_bytes -
      used.reserved_retention_bytes -
      retained,
      limits.execution_bytes - used.reserved_execution_bytes - execution,
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let result = reserve_original_infer_publication_capacity(
      active, payload_bytes, payload_bytes,
    )
    if retained < required {
      assert_true(
        result is Err(Model(@model.Ledger(@resources.RetentionLimit))),
      )
    } else if execution < required {
      assert_true(
        result is Err(Model(@model.Ledger(@resources.ExecutionLimit))),
      )
    } else {
      let admitted = result.unwrap()
      assert_eq(
        @model.original_model_publication_retained_bytes(admitted),
        required,
      )
      assert_eq(
        @model.original_model_publication_execution_bytes(admitted),
        required,
      )
      assert_true(
        release_original_infer_publication_capacity(admitted).unwrap(),
      )
    }
    let after = @resources.ledger_usage(ledger)
    assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
    assert_eq(after.reserved_execution_bytes, before.reserved_execution_bytes)
    assert_eq(after.live_reservations, before.live_reservations)
    assert_eq(completed_calls.val, 1)
    @resources.settle_capacity(ledger, occupied).unwrap()
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "usage continuation admission exact and one short precedes its action construction" {
  // Independent one-call census: original Host window 28H/136R/28W;
  // continuation/action/array/items/selection frames yield 42H/181R/56W.
  // Measuring retains its three scalars and one tuple. Use the existing
  // measuring-writer recipe, never a measured product return as the oracle.
  let writer = @encode.measuring_writer_construction_extent(7, 1).unwrap()
  let required = @relation.preparation_execution_capacity({
    retained: {
      record_headers: 43L,
      reference_slots: 181L,
      scalar_words: 59L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: writer.record_headers + 6L,
      reference_slots: writer.reference_slots + 8L,
      scalar_words: writer.scalar_words + 8L,
      owned_utf16_units: 40L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  }).unwrap()
  let retained = @relation.execution_capacity_retained_bytes(required)
  let execution = @relation.execution_capacity_execution_bytes(required)
  for trial in [0, 1, 2] {
    let (active, ledger, _) = original_observation_test_start(
      spare_publication_slot=true,
    )
    assert_true(fixture_finish(active) is Complete(_, ..))
    let capture = acquire_capture(active).unwrap()
    let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
    let limits = @resources.ledger_limits(ledger)
    let before = @resources.ledger_usage(ledger)
    let filler = @resources.reserve_capacity(
      ledger,
      limits.retained_bytes -
      before.held_bytes -
      before.reserved_retention_bytes -
      retained +
      (if trial == 1 { 1L } else { 0L }),
      limits.execution_bytes -
      before.reserved_execution_bytes -
      execution +
      (if trial == 2 { 1L } else { 0L }),
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let result = begin_original_infer_usage_publication(
      active, capacity, capture, 9L, 9L, 4096,
    )
    if trial == 0 {
      let value = result.unwrap()
      let action = next_original_infer_usage_action(value).unwrap().unwrap()
      observe_original_infer_usage_action(value, action, @model.CopyRefused).unwrap()
      let retire = next_original_infer_usage_action(value).unwrap().unwrap()
      observe_original_infer_usage_action(value, retire, @model.CleanupComplete).unwrap()
    } else {
      assert_true(result is Err(Model(@model.Ledger(_))))
      assert_eq(@resources.ledger_usage(ledger), before)
    }
    assert_true(@model.release_verified_model_capture(capture))
    assert_true(release_original_infer_publication_capacity(capacity).unwrap())
    @resources.settle_capacity(ledger, filler).unwrap()
    assert_true(cleanup(active).unwrap())
  }
}

///|
test "usage retirement returns original capacity after original Read revocation without a new grant" {
  let (active, ledger, consumer) = original_observation_test_start()
  assert_true(fixture_finish(active) is Complete(_, ..))
  let capture = acquire_capture(active).unwrap()
  let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
  let value = begin_original_infer_usage_publication(
    active, capacity, capture, 9L, 9L, 4096,
  ).unwrap()
  let retain = next_original_infer_usage_action(value).unwrap().unwrap()
  observe_original_infer_usage_action(value, retain, @model.CopyRetained).unwrap()
  let authorize = next_original_infer_usage_action(value).unwrap().unwrap()
  let before = @resources.quantity_usage(ledger)
  @publication_host.stop_client_model_read_consumer(consumer).unwrap()
  observe_original_infer_usage_action(value, authorize, @model.CallbackFailed).unwrap()
  let retire = next_original_infer_usage_action(value).unwrap().unwrap()
  assert_eq(@model.original_model_usage_action_kind(retire), Some("retire"))
  assert_eq(original_infer_usage_completion(value), @model.RequiredUnavailable)
  assert_false(release_original_infer_publication_capacity(capacity).unwrap())
  observe_original_infer_usage_action(value, retire, @model.CleanupComplete).unwrap()
  assert_true(@model.release_verified_model_capture(capture))
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_eq(@resources.quantity_usage(ledger), before)
  assert_true(cleanup(active).unwrap())
}

///|
test "usage observation rejects a foreign original INFER child without retiring either owner" {
  let (first, ledger, _) = original_observation_test_start()
  let (second, other_ledger, _) = original_observation_test_start()
  assert_true(fixture_finish(first) is Complete(_, ..))
  assert_true(fixture_finish(second) is Complete(_, ..))
  let capture = acquire_capture(first).unwrap()
  let other_capture = acquire_capture(second).unwrap()
  let capacity = reserve_original_infer_publication_capacity(first, 1L, 1L).unwrap()
  let other_capacity = reserve_original_infer_publication_capacity(
    second, 1L, 1L,
  ).unwrap()
  let value = begin_original_infer_usage_publication(
    first, capacity, capture, 9L, 9L, 4096,
  ).unwrap()
  let other = begin_original_infer_usage_publication(
    second, other_capacity, other_capture, 9L, 9L, 4096,
  ).unwrap()
  let action = next_original_infer_usage_action(value).unwrap().unwrap()
  let before = @resources.ledger_usage(ledger)
  let before_other = @resources.ledger_usage(other_ledger)
  assert_true(
    observe_original_infer_usage_action(other, action, @model.CopyRetained)
    is Err(Model(@model.OutputIdentity)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_eq(@resources.ledger_usage(other_ledger), before_other)
  observe_original_infer_usage_action(value, action, @model.CopyRefused).unwrap()
  let action = next_original_infer_usage_action(other).unwrap().unwrap()
  observe_original_infer_usage_action(other, action, @model.CopyRefused).unwrap()
  for original in [value, other] {
    let retire = next_original_infer_usage_action(original).unwrap().unwrap()
    observe_original_infer_usage_action(
      original,
      retire,
      @model.CleanupComplete,
    ).unwrap()
  }
  assert_true(@model.release_verified_model_capture(capture))
  assert_true(@model.release_verified_model_capture(other_capture))
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(
    release_original_infer_publication_capacity(other_capacity).unwrap(),
  )
  assert_true(cleanup(first).unwrap())
  assert_true(cleanup(second).unwrap())
}

///|
test "usage stop during actual writer growth cannot expose its wire through the retirement action" {
  let original : Ref[OriginalInferUsagePublication?] = Ref(None)
  let backing : Ref[@model.OriginalModelPublicationCapacity?] = Ref(None)
  let control = Ref(0L)
  let stopped = Ref(false)
  let calls = Ref(0)
  let (active, _, _) = original_observation_test_start(
    provider=original_funded_start_provider(calls),
    restored_input=true,
    restored_custody=() => {
      if original.val is Some(value) &&
        backing.val is Some(capacity) &&
        @model.original_model_publication_retained_bytes(capacity) > control.val {
        // Trigger from the existing original physical-current port only
        // AFTER actual writer backing grew beyond the admitted control frame.
        // No callback count, arbitrary delay or forged capacity is selected.
        stopped.val = true
        stop_original_infer_usage_publication(value)
      }
      true
    },
  )
  let (same, prepared, admission, prefix_work) = entry_gate_fixture(
    calls,
    Ref(evidence_account(@authorization.Allow)),
    Ref("2026-10-12T00:00:00.000Z"),
    Ref(Some(egress_fixture_observation())),
    start_original=Some(() => active),
    slots=1,
  )
  assert_true(physical_equal(same, active))
  bind_model_entry_persistence(active, prepared, admission, entry => {
    @model.model_call_entry_persistence(entry, prepared, () => {
      @model.Saved(
        @model.acknowledge_saved_model_call_entry(entry, prepared).unwrap(),
      )
    })
  }).unwrap()
  let mut poll = fixture_finish(active, initial_work=prefix_work)
  for _ in 0..<4 {
    if poll is AwaitIo(work~) {
      poll = fixture_finish(active, initial_work=work)
    }
  }
  let work = match poll {
    Settling(_, work~) => work
    _ => abort("same original settlement required")
  }
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  assert_true(fixture_finish(active, initial_work=work) is Complete(_, ..))
  let capture = acquire_capture(active).unwrap()
  let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
  let value = begin_original_infer_usage_publication(
    active, capacity, capture, 9L, 9L, 4096,
  ).unwrap()
  let retain = next_original_infer_usage_action(value).unwrap().unwrap()
  observe_original_infer_usage_action(value, retain, @model.CopyRetained).unwrap()
  let authorize = next_original_infer_usage_action(value).unwrap().unwrap()
  let slot = @publication.run_evidence_value_identity(
    @model.verified_model_capture_call_at(capture, 0).unwrap(),
  )
  let attempt = @publication.run_evidence_value_identity(
    @model.model_attempt_identity(
      @model.model_execution_attempt_evidence(active.model.unwrap(), 0).unwrap(),
    ),
  )
  assert_true(
    original_infer_usage_binding_matches(value, authorize, slot, attempt),
  )
  observe_original_infer_usage_action(value, authorize, @model.Authorized).unwrap()
  control.val = @model.original_model_publication_retained_bytes(capacity)
  backing.val = Some(capacity)
  original.val = Some(value)
  let retire = next_original_infer_usage_action(value).unwrap().unwrap()
  assert_true(stopped.val)
  assert_eq(@model.original_model_usage_action_kind(retire), Some("retire"))
  assert_eq(@model.original_model_usage_action_wire(retire), None)
  assert_false(release_original_infer_publication_capacity(capacity).unwrap())
  observe_original_infer_usage_action(value, retire, @model.CleanupComplete).unwrap()
  original.val = None
  backing.val = None
  assert_true(@model.release_verified_model_capture(capture))
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
}

///|
// Execute the actual Node bridge codec on the existing original Resource.
// This is JS-backend component coverage, not normal Node/Wasm/Python acceptance.
test "Node usage action codec preserves original identity order and pending cleanup" {
  let calls = Ref(0)
  let (active, ledger, _) = original_observation_test_start(
    provider=original_funded_start_provider(calls),
  )
  assert_true(fixture_finish(active) is Complete(_, ..))
  let entered = calls.val
  let capture = acquire_capture(active).unwrap()
  let capacity = @node_fixture.client_program_reserve_original_infer_publication_capacity(
    active, 1L, 1L,
  ).unwrap()
  assert_eq(
    @node_fixture.client_program_original_infer_publication_retained_bytes(
      capacity,
    ),
    9L,
  )
  assert_eq(
    @node_fixture.client_program_original_infer_publication_execution_bytes(
      capacity,
    ),
    9L,
  )
  let value = @node_fixture.client_program_begin_original_infer_usage_publication(
    active, capacity, capture, 9L, 9L, 4096,
  ).unwrap()
  let quantities = @resources.quantity_usage(ledger)
  let retain = @node_fixture.client_program_next_original_infer_usage_action(
      value,
    )
    .unwrap()
    .unwrap()
  assert_eq(
    @node_fixture.client_program_original_infer_usage_action_kind(retain),
    Some("retain"),
  )
  // A receipt status is not an observation discriminant, and an actual but
  // out-of-order capture observation cannot consume the retained action.
  assert_true(
    @node_fixture.client_program_observe_original_infer_usage_action(
      value, retain, "complete",
    )
    is Err(Model(@model.OutputIdentity)),
  )
  assert_true(
    @node_fixture.client_program_observe_original_infer_usage_action(
      value, retain, "captured",
    )
    is Err(Model(@model.OutputIdentity)),
  )
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, retain, "retained",
  ).unwrap()
  let authorize = @node_fixture.client_program_next_original_infer_usage_action(
      value,
    )
    .unwrap()
    .unwrap()
  let slot = @publication.run_evidence_value_identity(
    @model.verified_model_capture_call_at(capture, 0).unwrap(),
  )
  let attempt = @publication.run_evidence_value_identity(
    @model.model_attempt_identity(
      @model.model_execution_attempt_evidence(active.model.unwrap(), 0).unwrap(),
    ),
  )
  assert_true(
    @node_fixture.client_program_original_infer_usage_binding_matches(
      value, authorize, slot, attempt,
    ),
  )
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, authorize, "authorized",
  ).unwrap()
  let copying = @node_fixture.client_program_next_original_infer_usage_action(
      value,
    )
    .unwrap()
    .unwrap()
  assert_eq(
    @node_fixture.client_program_original_infer_usage_action_kind(copying),
    Some("capture"),
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_action_slot(copying),
    Some(0),
  )
  let wire = @node_fixture.client_program_original_infer_usage_action_wire(
    copying,
  ).unwrap()
  assert_true(wire.contains(slot))
  assert_true(wire.length() <= 4096)
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, copying, "captured",
  ).unwrap()
  let record = @node_fixture.client_program_next_original_infer_usage_action(
      value,
    )
    .unwrap()
    .unwrap()
  assert_eq(
    @node_fixture.client_program_original_infer_usage_action_kind(record),
    Some("record"),
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_completion(value),
    "complete",
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_item_count(value),
    1,
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_item(value, 0),
    Some((0, "complete")),
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_item_attempt(value, 0),
    Some(attempt),
  )
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, record, "recorded",
  ).unwrap()
  let retire = @node_fixture.client_program_next_original_infer_usage_action(
      value,
    )
    .unwrap()
    .unwrap()
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, retire, "pending",
  ).unwrap()
  assert_false(
    @node_fixture.client_program_release_original_infer_publication_capacity(
      capacity,
    ).unwrap(),
  )
  @node_fixture.client_program_observe_original_infer_usage_action(
    value, retire, "cleaned",
  ).unwrap()
  assert_true(
    @node_fixture.client_program_next_original_infer_usage_action(value).unwrap()
    is None,
  )
  assert_eq(
    @node_fixture.client_program_original_infer_usage_action_kind(retire),
    None,
  )
  assert_true(@model.release_verified_model_capture(capture))
  assert_true(
    @node_fixture.client_program_release_original_infer_publication_capacity(
      capacity,
    ).unwrap(),
  )
  assert_eq(calls.val, entered)
  assert_eq(@resources.quantity_usage(ledger), quantities)
  assert_true(cleanup(active).unwrap())
}

///|
test "usage publication distinguishes exact bytes from one short and zero remaining" {
  let source = infer_fixture_program.replace(
    old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
    new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"b\",\"text\":\"hello\"}]",
  )
  for trial in ["exact", "short", "empty"] {
    let (active, ledger, _) = original_observation_test_start(
      source~,
      spare_publication_slot=true,
    )
    assert_true(fixture_finish(active) is Complete(_, ..))
    let capture = acquire_capture(active).unwrap()
    let capacity = reserve_original_infer_publication_capacity(active, 1L, 1L).unwrap()
    let measured = [0, 1].map(slot => {
      project_original_infer_capture_usage(
        active, capacity, capture, slot, 9L, 9L, 4096,
      ).unwrap().0
    })
    let second = measured[1].length()
    assert_true(second > 1)
    let remaining = match trial {
      "exact" => second
      "short" => second - 1
      _ => 0
    }
    let usage = begin_original_infer_usage_publication(
      active,
      capacity,
      capture,
      9L,
      9L,
      measured[0].length() + remaining,
    ).unwrap()
    let quantities = @resources.quantity_usage(ledger)
    let next = () => next_original_infer_usage_action(usage).unwrap().unwrap()
    observe_original_infer_usage_action(usage, next(), @model.CopyRetained).unwrap()
    for slot in 0..<2 {
      let authorize = next()
      let slot_cid = @publication.run_evidence_value_identity(
        @model.verified_model_capture_call_at(capture, slot).unwrap(),
      )
      let attempt = @model.model_execution_attempt_evidence(
        active.model.unwrap(),
        slot,
      ).unwrap()
      let attempt_cid = @publication.run_evidence_value_identity(
        @model.model_attempt_identity(attempt),
      )
      assert_true(
        original_infer_usage_binding_matches(
          usage, authorize, slot_cid, attempt_cid,
        ),
      )
      observe_original_infer_usage_action(usage, authorize, @model.Authorized).unwrap()
      if slot == 0 || trial == "exact" {
        let action = next()
        assert_eq(
          @model.original_model_usage_action_wire(action),
          Some(measured[slot]),
        )
        observe_original_infer_usage_action(
          usage,
          action,
          @model.CaptureComplete,
        ).unwrap()
      }
    }
    let record = next()
    assert_eq(@model.original_model_usage_action_kind(record), Some("record"))
    let expected = if trial == "exact" {
      @model.Complete
    } else {
      @model.BudgetExceeded
    }
    assert_eq(original_infer_usage_completion(usage), expected)
    assert_eq(original_infer_usage_item_count(usage), 2)
    assert_eq(original_infer_usage_item(usage, 0), Some((0, @model.Complete)))
    assert_eq(original_infer_usage_item(usage, 1), Some((1, expected)))
    observe_original_infer_usage_action(usage, record, @model.Recorded).unwrap()
    observe_original_infer_usage_action(usage, next(), @model.CleanupComplete).unwrap()
    assert_true(next_original_infer_usage_action(usage).unwrap() is None)
    assert_eq(@resources.quantity_usage(ledger), quantities)
    assert_true(@model.release_verified_model_capture(capture))
    assert_true(release_original_infer_publication_capacity(capacity).unwrap())
    assert_true(cleanup(active).unwrap())
  }
}
