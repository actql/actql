///|
// Actual original managed Resource callbacks/capacity, with explicit input
// DATA. No filesystem, Native frame, transport, Account or normal claim.
test "Native intake grows one original Request debit and observes current once per boundary" {
  let input = [1]
  let calls = Ref(0)
  let parent = begin_request_preparation(
    request_parent_fixture(input, current=() => {
      calls.val += 1
      true
    }),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let capacity = parent.capacity
  let before_calls = calls.val
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  assert_eq(calls.val - before_calls, 1)
  let base = parent.native_intake_base.unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(before.reserved_retention_bytes > base.0)
  assert_true(before.reserved_execution_bytes > base.1)
  assert_true(parent.submitted_intent is None && !parent.intent_attempted)
  let before_calls = calls.val
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  assert_eq(calls.val - before_calls, 1)
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  reserve_request_native_intake_wire(parent, input, 131072).unwrap()
  assert_true(physical_equal(parent.capacity, capacity))
  assert_eq(parent.native_intake_base, Some(base))
  assert_eq(parent.native_intake_wire_bytes, 131072)
  assert_eq(
    @resources.ledger_usage(parent.ledger).live_reservations,
    before.live_reservations,
  )
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Native intake refuses foreign decreasing and retired inputs without another constructor debit" {
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    reserve_request_native_intake_wire(parent, [1], 65536)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    reserve_request_native_intake_wire(parent, input, 32768) is Err(WrongPhase),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(
    reserve_request_native_intake_wire(parent, input, 65536) is Err(WrongPhase),
  )
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Native intake current reentry and later denial preserve the same pending parent" {
  let input = [1]
  let selected : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let armed = Ref(false)
  let allowed = Ref(true)
  let attempted = Ref(false)
  let refused = Ref(false)
  let parent = begin_request_preparation(
    request_parent_fixture(input, current=() => {
      if armed.val && !attempted.val {
        attempted.val = true
        let parent = selected.val.unwrap()
        refused.val = reserve_request_native_intake_wire(parent, input, 131072)
          is Err(WrongPhase) &&
          abort_request_preparation_after_cleanup(parent) is Err(WrongPhase)
      }
      allowed.val
    }),
    input,
    client_local_resource_policy(),
  ).unwrap()
  selected.val = Some(parent)
  armed.val = true
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  assert_true(attempted.val && refused.val)
  let before = @resources.ledger_usage(parent.ledger)
  allowed.val = false
  assert_true(
    reserve_request_native_intake_wire(parent, input, 65536) is Err(Capacity(_)),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  assert_true(parent.phase == Open && parent.input is Some(_))
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "installed submission prices the observed wire structure through retained Program intake" {
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let values = Array::make(9000, "0").join(",")
  let wire = "{\"kind\":\"program\",\"input\":{\"values\":[" +
    values +
    "]},\"parameters\":null}"
  let limits = reserve_request_installed_submission_intake(parent, input, wire).unwrap()
  assert_eq(limits.max_nodes, 9005)
  let intent = @publication_host.prepare_client_submitted_intent(
    wire,
    limits.max_input_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  finish_request_native_intake_wire(parent, input, intent).unwrap()
  retain_request_submitted_intent(parent, input, intent).unwrap()
  let retained = reserve_request_retained_intent_source(parent, input).unwrap()
  assert_eq(retained.max_nodes, limits.max_nodes)
  let selected = request_default_program_preparation_limits(
    parent,
    input,
    structural_nodes=Some(retained.max_nodes),
  )
  assert_eq(selected.checking.input.source.max_nodes, limits.max_nodes)
  assert_eq(selected.checking.input.tree.max_nodes, limits.max_nodes)
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, 0)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "installed submission refuses the original execution budget before retaining an Intent" {
  let input = [1]
  let policy = client_local_resource_policy()
  let limits = client_local_preparation_initial_limits(
    policy,
    retained_bytes=Some(16777216L),
    execution_bytes=Some(1048576L),
  ).unwrap()
  let parent = begin_request_preparation_original(
    NodeRequestInitial(
      request_parent_fixture(input, initial_limits=Some(limits)),
    ),
    input,
    policy,
    memory=Some((limits.retained_bytes, limits.execution_bytes)),
  ).unwrap()
  let values = Array::make(9000, "0").join(",")
  let wire = "{\"kind\":\"program\",\"input\":{\"values\":[" +
    values +
    "]},\"parameters\":null}"
  match reserve_request_installed_submission_intake(parent, input, wire) {
    Err(SnapshotCapacityExceeded(Resource(ExecutionLimit), evidence)) => {
      assert_eq(evidence.phase, "request_snapshot")
      assert_eq(evidence.dimension, "execution")
      assert_eq(evidence.available_retention, limits.retained_bytes)
      assert_eq(evidence.available_execution, limits.execution_bytes)
      assert_true(evidence.required_retention <= evidence.available_retention)
      assert_true(evidence.required_execution > evidence.available_execution)
    }
    _ =>
      fail("the original execution budget did not return its snapshot evidence")
  }
  assert_true(parent.submitted_intent is None)
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, 0)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
