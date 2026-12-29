///|
test "the registered SDK uses the original Entry and same saved response once" {
  let active = raw_save_fixture(registered=true)
  let foreign = raw_save_fixture(registered=true)
  let physical = @model.prepare_model_original_registered_sdk_dispatch(
    active.call,
    active.registration,
  ).unwrap()
  assert_true(
    @model.prepare_model_original_registered_sdk_dispatch(
      active.call,
      active.registration,
    )
    is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_true(
    @model.prepare_model_original_registered_sdk_dispatch(
      foreign.call,
      active.registration,
    )
    is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  let bytes = @utf8.encode(structured_raw_wire)
  let response : @io.Response = {
    accepted: true,
    status: 200,
    headers: [],
    body: bytes,
  }
  let receipt : @io.Receipt = { use_cid: physical.use_cid, response, }
  assert_true(
    physical.observe_raw_receipt(receipt, active.now.val, @sha.digest)
    is Err(@model.ForeignCall),
  )
  physical.authorize_invoke().unwrap()
  assert_true(
    physical.authorize_invoke() is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_true(
    physical.observe_raw_receipt(
      { ..receipt, use_cid: "sha256:" + "f".repeat(64), },
      active.now.val,
      @sha.digest,
    )
    is Err(@model.ForeignCall),
  )
  let (original, raw) = physical
    .observe_raw_receipt(receipt, active.now.val, @sha.digest)
    .unwrap()
  assert_true(
    physical.observe_raw_receipt(receipt, active.now.val, @sha.digest)
    is Err(@model.ForeignCall),
  )
  let saved = @model.acknowledge_saved_model_raw_capture(raw).unwrap()
  assert_true(
    @model.model_physical_saved_structured_response(foreign.call, saved, bytes)
    is Err(@model.RequestIdentity),
  )
  active.response.val = @model.model_physical_saved_structured_response(
    original, saved, bytes,
  ).unwrap()
  active.ready.val = true
  guard fixture_finish(active.active, initial_work=active.work)
    is Settling(0, work~) else {
    abort("the confirmed original must reach settlement")
  }
  let original_raw = @model.model_call_settlement_success_raw(
    call_settlement(active.active).unwrap(),
  )
  assert_true(
    original_raw is Some(value) &&
    physical_equal(value, @model.model_raw_capture_save_binding(raw)),
  )
  assert_eq(
    @model.model_execution_quantity_usage(active.active.model.unwrap()).consumed.tokens,
    3L,
  )
  let settlement = call_settlement(active.active).unwrap()
  assert_true(@model.acknowledge_model_call_settlement(settlement))
  assert_true(
    fixture_finish(active.active, initial_work=work) is Complete(_, ..),
  )
  assert_true(cleanup(active.active).unwrap())
  assert_eq(active.calls.val, 1)
  assert_true(cancel(foreign.active))
  retire_registered_fixture(foreign)
}

///|
test "the registered SDK refuses a stopped or denied Entry and does not reopen a lost response" {
  let denied = raw_save_fixture(registered=true)
  let check = @model.prepare_model_original_registered_sdk_dispatch(
    denied.call,
    denied.registration,
  ).unwrap()
  let invoked = Ref(0)
  let gate = (physical : @model.ModelOriginalHttpDispatch, allowed : Bool) => {
    physical
    .authorize_invoke(final_gate=() => allowed)
    .map(_ => invoked.val += 1)
  }
  assert_true(
    gate(check, false) is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_true(
    gate(check, true) is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_true(check.observe_missing_response(true) is Err(@model.ForeignCall))
  assert_true(cancel(denied.active))
  retire_registered_fixture(denied)

  let stopped = raw_save_fixture(registered=true)
  let check = @model.prepare_model_original_registered_sdk_dispatch(
    stopped.call,
    stopped.registration,
  ).unwrap()
  assert_true(cancel(stopped.active))
  assert_true(
    gate(check, true) is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  retire_registered_fixture(stopped)
  assert_eq(invoked.val, 0)

  let stopped_confirmed = Ref(false)
  let lost = raw_save_fixture(registered=true, release=stopped_confirmed)
  let check = @model.prepare_model_original_registered_sdk_dispatch(
    lost.call,
    lost.registration,
  ).unwrap()
  let entry = lost.call.entry.unwrap()
  gate(check, true).unwrap()
  assert_true(
    prepare_stopped_unknown_model_original(lost.active, entry) is Err(_),
  )
  assert_true(check.observe_missing_response(false) is Err(@model.ForeignCall))
  lost.response.val = check.observe_missing_response(true).unwrap()
  assert_true(lost.response.val is @model.PhysicalUnknown(_))
  lost.ready.val = true
  assert_true(check.observe_missing_response(true) is Err(@model.ForeignCall))
  assert_true(
    @model.prepare_model_original_registered_sdk_dispatch(
      lost.call,
      lost.registration,
    )
    is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_true(
    gate(check, true) is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_eq(invoked.val, 1)
  assert_true(
    fixture_finish(lost.active, initial_work=lost.work)
    is Failed(Model(@model.UnknownCalls), ..),
  )
  let original = prepare_stopped_unknown_model_original(lost.active, entry).unwrap()
  let proof = attempt_evidence(lost.active, entry.slot).unwrap()
  let definition = lost.active.run_binding.unwrap().definition
  let authority = "sha256:" + "a".repeat(64)
  let select = (slot, attempt) => {
    prepare_stopped_unknown_model_holdings(
      original,
      definition,
      authority,
      lost.scope,
      slot,
      attempt,
      @model.model_attempt_authority(proof),
    )
  }
  let attempt = @model.model_attempt_identity(proof)
  let first = select(entry.slot, attempt).unwrap()
  assert_eq(first.length(), 4)
  let scope_cid = @publication.model_invocation_scope_cid(lost.scope)
  let (slot_cid, _, _) = @publication.model_invocation_scope_slot(
    lost.scope,
    entry.slot,
  ).unwrap()
  let attempt_cid = @publication.run_evidence_value_identity(attempt)
  let outcomes = first.filter(holding => {
    @publication.run_evidence_value_name(holding.1) == "model_attempt_outcome"
  })
  guard outcomes is [(address, outcome)] else {
    abort("the original entered Call must retain one outcome")
  }
  assert_eq(
    Some(address),
    @publication.model_scoped_private_holding_cid(
      definition, authority, scope_cid, slot_cid, attempt_cid, 1, "entered", "model_attempt_outcome",
    ),
  )
  guard @json.parse(@publication.run_evidence_value_json(outcome))
    is {
      "category": String(category),
      "failure": String(failure),
      "slot_cid": String(saved_slot),
      "attempt_cid": String(saved_attempt),
      ..
    } else {
    abort("the retained outcome must reference the entered Call")
  }
  assert_eq((category, failure), ("result_unknown", "result_unknown"))
  assert_eq((saved_slot, saved_attempt), (slot_cid, attempt_cid))
  assert_true(call_settlement(lost.active) is None)
  assert_true(acquire_output(lost.active) is None)
  assert_true(!cleanup(lost.active).unwrap())
  stopped_confirmed.val = true
  assert_true(cleanup(lost.active).unwrap())
  assert_true(
    prepare_stopped_unknown_model_original(lost.active, entry) is Err(_),
  )
  // The returned File writer can use the bound evidence even though the
  // original Work cannot supply a new observation after cleanup.
  assert_true(select(entry.slot + 1, attempt) is None)
  assert_true(select(entry.slot, denied.slot_original) is None)
  let second = select(entry.slot, attempt).unwrap()
  for index, holding in first {
    assert_true(
      @publication.run_evidence_value_wire_usage(holding.1) is Some(_),
    )
    assert_eq(second[index].0, holding.0)
    assert_eq(
      @publication.run_evidence_value_json(second[index].1),
      @publication.run_evidence_value_json(holding.1),
    )
  }
  assert_eq(lost.calls.val, 1)
}

///|
fn retire_registered_fixture(value : RawSaveFixture) -> Unit raise {
  value.ready.val = true
  assert_true(
    fixture_finish(value.active, initial_work=value.work)
    is Failed(Model(@model.UnknownCalls), ..),
  )
  assert_true(cleanup(value.active).unwrap())
  assert_eq(value.calls.val, 1)
}

///|
test "a saved registered SDK HTTP refusal retains the original body without inventing usage" {
  let active = raw_save_fixture(registered=true)
  let physical = @model.prepare_model_original_registered_sdk_dispatch(
    active.call,
    active.registration,
  ).unwrap()
  physical.authorize_invoke().unwrap()
  let bytes = b"not a structured answer"
  let (call, raw) = physical
    .observe_raw_receipt(
      {
        use_cid: physical.use_cid,
        response: { accepted: false, status: 429, headers: [], body: bytes, },
      },
      active.now.val,
      @sha.digest,
    )
    .unwrap()
  let saved = @model.acknowledge_saved_model_raw_capture(raw).unwrap()
  active.response.val = @model.model_physical_saved_structured_response(
    call, saved, bytes,
  ).unwrap()
  active.ready.val = true
  assert_true(
    fixture_finish(active.active, initial_work=active.work) is Settling(0, ..),
  )
  let settlement = call_settlement(active.active).unwrap()
  assert_true(@model.model_call_settlement_success_raw(settlement) is None)
  assert_true(
    @model.model_call_settlement_failure_raw(settlement) is Some(original) &&
    physical_equal(original, @model.model_raw_capture_save_binding(raw)),
  )
  assert_eq(
    @model.model_execution_quantity_usage(active.active.model.unwrap()).consumed.tokens,
    0L,
  )
  assert_true(
    physical.authorize_invoke() is Err(@model.Dispatch(@model.CallEntryRefused)),
  )
  assert_eq(active.calls.val, 1)
}
