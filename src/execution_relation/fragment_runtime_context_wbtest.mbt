///|
test "fragment runtime bounds are explicit request-bounded owner-bound and fresh" {
  let fragment = check_generated_fragment(
    admission_candidate("7"),
    material_demands(),
    registry_limits(),
  ).unwrap()
  let limits : LogicalLimits = {
    max_input_rows: 10L,
    max_value_bytes: 1000L,
    max_live_value_bytes: 10000L,
    max_work: 100000L,
  }
  let context = prepare_fragment_runtime_context(
    fragment,
    limits,
    registry_limits(),
  ).unwrap()
  assert_true(physical_equal(context.fragment, fragment))
  assert_true(
    prepare_fragment_runtime_context(
      fragment,
      { ..limits, max_input_rows: 11L, },
      registry_limits(),
    )
    is Err(ExceedsRequest),
  )
  assert_true(
    prepare_fragment_runtime_context(
      fragment,
      { ..limits, max_value_bytes: 1001L, },
      registry_limits(),
    )
    is Err(ExceedsRequest),
  )
  assert_true(
    prepare_fragment_runtime_context(
      fragment,
      { ..limits, max_work: -1L, },
      registry_limits(),
    )
    is Err(InvalidLimits),
  )
  let first = fragment_runtime_for_kernel(context, context.kernel).unwrap()
  charge_logical_work(first, 1L).unwrap()
  let second = fragment_runtime_for_kernel(context, context.kernel).unwrap()
  assert_eq(first.work, 1L)
  assert_eq(second.work, 0L)
  let other = prepare_fragment_runtime_context(
    check_generated_fragment(
      admission_candidate("7"),
      material_demands(),
      registry_limits(),
    ).unwrap(),
    limits,
    registry_limits(),
  ).unwrap()
  assert_true(
    fragment_runtime_for_kernel(context, other.kernel) is Err(KernelMismatch),
  )
}

///|
test "checked fragment runtime budget reaches the shared evaluator without resetting work" {
  let fragment = check_generated_fragment(
    admission_candidate("7"),
    material_demands(),
    registry_limits(),
  ).unwrap()
  let context = prepare_fragment_runtime_context(
    fragment,
    {
      max_input_rows: 2L,
      max_value_bytes: 1000L,
      max_live_value_bytes: 10000L,
      max_work: 100000L,
    },
    registry_limits(),
  ).unwrap()
  let budget = fragment_runtime_for_kernel(context, context.kernel).unwrap()
  let input = row_capture(@lower.kernel_owner(context.kernel))
  let output = evaluate_rows_with_workspace(
    context.kernel,
    input,
    2,
    { remaining: 100000, max_frames: 100, },
    row_output(),
    row_workspace(100000),
    ordered_budget=Some(budget),
  ).unwrap()
  assert_eq(output.rows.length(), 2)
  assert_true(budget.work > 0L)
  assert_eq(budget.rows, 2L)
  assert_eq(budget.live, 0L)
  let denied = prepare_fragment_runtime_context(
    context.fragment,
    {
      max_input_rows: 1L,
      max_value_bytes: 1000L,
      max_live_value_bytes: 10000L,
      max_work: 100000L,
    },
    registry_limits(),
  ).unwrap()
  let limited = fragment_runtime_for_kernel(denied, denied.kernel).unwrap()
  assert_true(
    evaluate_rows_with_workspace(
      denied.kernel,
      input,
      2,
      { remaining: 100000, max_frames: 100, },
      row_output(),
      row_workspace(100000),
      ordered_budget=Some(limited),
    )
    is Err(LogicalRows(InputRowLimit)),
  )
}

///|
test "logical work policy reads the same original context and never an equal kernel copy" {
  let sequence = prepared_sequence(row_owner(",{\"derive\":{\"c\":\"a\"}}"))
  let original = sequence_fragment_context(sequence, 1, 2L)
  let context = {
    ..original,
    limits: { ..original.limits, max_work: 10000000L, },
  }
  let generated = prepare_generated_sequence(
    registered_relation_contracts(),
    sequence,
    [context],
    ["derive_1"],
    100000,
    10000,
  ).unwrap()
  assert_eq(
    generated_sequence_logical_work_limit(generated, 1),
    Some(10000000L),
  )
  assert_eq(generated_sequence_logical_work_limit(generated, 0), None)
  assert_eq(generated_sequence_logical_work_limit(generated, -1), None)
  let selected = select_generated_sequence_step(generated, 1).unwrap()
  assert_eq(generated_sequence_logical_work_limit(selected, 1), Some(10000000L))
  let other_step = select_generated_sequence_step(generated, 0).unwrap()
  assert_eq(generated_sequence_logical_work_limit(other_step, 1), None)
  assert_eq(
    generated_sequence_logical_work_limit(
      { ..generated, contexts: [context, context], },
      1,
    ),
    None,
  )
  let foreign = sequence_fragment_context(
    prepared_sequence(row_owner(",{\"derive\":{\"c\":\"a\"}}")),
    1,
    2L,
  )
  assert_eq(
    generated_sequence_logical_work_limit(
      { ..generated, contexts: [foreign], },
      1,
    ),
    None,
  )
  assert_true(
    retain_generated_sequence_refinement(generated, {
      ..generated,
      contexts: [context],
    })
    is None,
  )
  let budget = fragment_runtime_for_kernel(context, context.kernel).unwrap()
  charge_logical_work(budget, 10000000L).unwrap()
  assert_true(charge_logical_work(budget, 1L) is Err(WorkLimit))
  assert_eq(
    generated_sequence_logical_work_limit(generated, 1),
    Some(10000000L),
  )
}

///|
test "fragment initial quote stays fixed while a borrowed task enforces the admitted live ceiling" {
  let fragment = check_generated_fragment(
    admission_candidate("7"),
    material_demands(),
    registry_limits(),
  ).unwrap()
  let initial = prepare_fragment_runtime_context(
    fragment,
    {
      max_input_rows: 2L,
      max_value_bytes: 1000L,
      max_live_value_bytes: 100000L,
      max_work: 100000L,
    },
    registry_limits(),
  ).unwrap()
  let context = constrain_fragment_funded_live_bytes(initial, 100601L).unwrap()
  let amount = 99822L
  let additional = 779L
  let fixed = fragment_runtime_for_kernel(context, context.kernel).unwrap()
  reserve_borrowed_input_logical_bytes(fixed, amount).unwrap() |> ignore
  assert_true(
    reserve_borrowed_input_logical_bytes(fixed, additional)
    is Err(LiveValueLimit),
  )
  for maximum in [100601L, 100600L] {
    let requests = Ref(0)
    let growth = {
      ..working_growth_fixture(_ => {
        requests.val += 1
        Err(WorkspaceBudgetUnavailable)
      }),
      live_ceiling: maximum,
    }
    let budget = fragment_runtime_for_kernel(
      context,
      context.kernel,
      growth=Some(growth),
    ).unwrap()
    let first = reserve_borrowed_input_logical_bytes(budget, amount).unwrap()
    let last = reserve_borrowed_input_logical_bytes(budget, additional)
    assert_eq(context.limits.max_live_value_bytes, 100000L)
    assert_eq(last is Ok(_), maximum == 100601L)
    if last is Ok(root) {
      assert_eq(budget.live, 100601L)
      release_logical_root(budget, root).unwrap()
    }
    release_logical_root(budget, first).unwrap()
    assert_eq((budget.live, requests.val), (0L, 0))
  }
}

///|
test "fragment workspace grows the same ledger reservation and returns it after exact or one-byte-short admission" {
  let context = prepare_fragment_runtime_context(
    check_generated_fragment(
      admission_candidate("7"),
      material_demands(),
      registry_limits(),
    ).unwrap(),
    {
      max_input_rows: 2L,
      max_value_bytes: 1000L,
      max_live_value_bytes: 8L,
      max_work: 100000L,
    },
    registry_limits(),
  ).unwrap()
  let context = constrain_fragment_funded_live_bytes(context, 1000L).unwrap()
  let amount = 37L
  let sibling_bytes = 7L
  let original_bytes = 13L
  let additional = amount * execution_capacity_unit_bytes(CanonicalWireBytes)
  for short in [0L, 1L] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 2,
      holdings: 2,
      transfer_bytes: 0L,
      retained_bytes: 0L,
      execution_bytes: sibling_bytes + original_bytes + additional - short,
    }).unwrap()
    let sibling = @resources.reserve_capacity(ledger, 0L, sibling_bytes).unwrap()
    let reservation = @resources.reserve_capacity(ledger, 0L, original_bytes).unwrap()
    let growth = {
      ..working_growth_fixture(bytes => {
        @resources.grow_capacity_reservation(
          ledger,
          reservation,
          0L,
          original_bytes + bytes,
        ).map_err(issue => {
          match issue {
            @resources.ExecutionLimit => WorkspaceBudgetUnavailable
            _ => WorkspaceUnavailable
          }
        })
      }),
      initial_live: 0L,
    }
    let budget = fragment_runtime_for_kernel(
      context,
      context.kernel,
      growth=Some(growth),
    ).unwrap()
    let root = reserve_logical_bytes(budget, amount, nodes=Some(0L))
    assert_eq(root is Ok(_), short == 0L)
    assert_eq(growth.budget_refused, short == 1L)
    if root is Ok(value) {
      release_logical_root(budget, value).unwrap()
    }
    let held = if short == 0L { additional } else { 0L }
    let usage = @resources.ledger_usage(ledger)
    assert_eq(usage.live_reservations, 2)
    assert_eq(
      usage.reserved_execution_bytes,
      sibling_bytes + original_bytes + held,
    )
    assert_eq(usage.transferred_bytes, 0L)
    @resources.settle_capacity(ledger, reservation).unwrap()
    assert_eq(
      @resources.ledger_usage(ledger).reserved_execution_bytes,
      sibling_bytes,
    )
    @resources.settle_capacity(ledger, sibling).unwrap()
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  }
}
