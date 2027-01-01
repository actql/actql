///|
test "original Model holds all eligible preflight plans until every cleanup succeeds" {
  // Synthetic 100/5 tests SAME original Ledger lifetime, not a physical Node
  // upper bound. The real Owner prepares all M plans before any dispatch;
  // no active transport/Slot limit is substituted for this prepared count.
  for
    (mask, eligible) in [
      ([true, true], 2),
      ([true, false], 1),
      ([false, false], 0),
    ] {
    let quantity : ModelQuantityCapacity = {
      limits: { tokens: 64L, cost_units: 0L, duration_ms: 2L, },
      per_attempt: { tokens: 32L, cost_units: 0L, duration_ms: 1L, },
    }
    let original = original_preflight_fixture(eligible, quantity)
    let rows = original.rows
    let grant = original.grant
    let sends = Ref(0)
    let starts = Ref(0)
    let advances = [0, 0]
    let cleanups = [0, 0]
    let released = [false, false]
    let provider = install_model_provider("models/fixture", _ => {
      sends.val += 1
      Err(ProviderError)
    }).unwrap()
    let preflight : ModelPhysicalPreflight = request => {
      starts.val += 1
      let slot = request.slot
      let plan = match
        model_physical_request_plan(request, 1L, quantity.per_attempt, () => {
          sends.val += 1
          Err(ProviderError)
        }) {
        Ok(plan) => plan
        Err(issue) => return Err(issue)
      }
      Ok({
        advance: () => {
          advances[slot] += 1
          Ok(PreflightPrepared(plan))
        },
        cleanup: () => {
          cleanups[slot] += 1
          released[slot]
        },
      })
    }
    let active = original.start(provider, mask, quantity, preflight)
    assert_true(physical_equal(active.state.ledger, grant.ledger))
    for _ in 0..<1000 {
      if active.state.progress.phase is DispatchSlot {
        break
      }
      assert_true(advance_model_execution(active, 1).unwrap() is Continue(_, _))
      assert_true(@resources.capacity_reservation_open(grant.capacity))
    }
    assert_true(active.state.progress.phase is DispatchSlot)
    assert_eq(active.state.requests.length(), 2)
    assert_eq(starts.val, eligible)
    assert_eq(active.state.physical_cursors.length(), eligible)
    assert_eq(active.state.physical_plans.length(), eligible)
    assert_eq(advances, [
      if eligible > 0 {
        1
      } else {
        0
      },
      if eligible == 2 {
        1
      } else {
        0
      },
    ])
    assert_eq(sends.val, 0)
    assert_eq(
      model_execution_quantity_usage(active).reserved.tokens,
      eligible.to_int64() * 32L,
    )
    let before = model_execution_resource_usage(active)
    let quantities = model_execution_quantity_usage(active)
    assert_eq(
      before.reserved_retention_bytes,
      original.limits.ledger.retained_bytes,
    )
    assert_eq(
      before.reserved_execution_bytes,
      original.limits.ledger.execution_bytes,
    )
    assert_true(request_model_cancel(active))
    assert_true(advance_model_execution(active, 1).unwrap() is Stopped(_, _, _))
    active.state.output_uses = 1
    assert_false(cleanup_model_execution(active).unwrap())
    assert_eq(cleanups, [0, 0])
    assert_true(@resources.capacity_reservation_open(grant.capacity))
    active.state.output_uses = 0
    if eligible > 0 {
      assert_false(cleanup_model_execution(active).unwrap())
      assert_eq(cleanups, [1, 0])
      assert_eq(active.state.physical_cleanup_index, 0)
      assert_eq(active.state.physical_plans.length(), eligible)
      assert_eq(model_execution_resource_usage(active), before)
      assert_eq(model_execution_quantity_usage(active), quantities)
      assert_false(@relation.cleanup_prepared_infer_rows(rows))
      released[0] = true
      if eligible == 2 {
        // First cursor has physically acknowledged, but the second and all
        // retained plans/requests STILL hold the original capacity/quantities.
        assert_false(cleanup_model_execution(active).unwrap())
        assert_eq(active.state.physical_cleanup_index, 1)
        assert_eq(cleanups, [2, 0])
        assert_false(cleanup_model_execution(active).unwrap())
        assert_eq(cleanups, [2, 1])
        assert_eq(active.state.physical_plans.length(), 2)
        assert_eq(active.state.physical_cursors.length(), 2)
        assert_eq(model_execution_resource_usage(active), before)
        assert_eq(model_execution_quantity_usage(active), quantities)
        assert_true(@resources.capacity_reservation_open(grant.capacity))
        released[1] = true
      }
    }
    assert_true(cleanup_model_execution(active).unwrap())
    assert_true(active.state.reclaimed)
    assert_eq(active.state.requests.length(), 0)
    assert_eq(active.state.requests.capacity(), 0)
    assert_eq(active.state.physical_cursors.length(), 0)
    assert_eq(active.state.physical_cursors.capacity(), 0)
    assert_eq(active.state.physical_plans.length(), 0)
    assert_false(@resources.capacity_reservation_open(grant.capacity))
    assert_eq(
      model_execution_resource_usage(active).reserved_retention_bytes,
      10L, // Original Read and bootstrap return separately from the Model.
    )
    assert_eq(
      model_execution_resource_usage(active).reserved_execution_bytes,
      7L,
    )
    assert_eq(model_execution_quantity_usage(active).reserved.tokens, 0L)
    assert_true(@relation.cleanup_prepared_infer_rows(rows))
    let completed = cleanups.copy()
    assert_true(cleanup_model_execution(active).unwrap())
    assert_eq(cleanups, completed)
    assert_eq(sends.val, 0)
    original.return_read()
  }
}

///|
test "Model preparation spends its work quantum and returns before waiting or dispatch" {
  let mut single_step_turns = 0
  let mut single_step_work = 0L
  for quantum in [1, @bounded.current_work_interval()] {
    let quantities : ModelQuantityCapacity = {
      limits: { tokens: 64L, cost_units: 0L, duration_ms: 2L, },
      per_attempt: { tokens: 32L, cost_units: 0L, duration_ms: 1L, },
    }
    let original = original_preflight_fixture(2, quantities)
    let sends = Ref(0)
    let polls = [0, 0]
    let ready = [false, false]
    let provider = install_model_provider("models/fixture", _ => {
      sends.val += 1
      Err(ProviderError)
    }).unwrap()
    let active = original.start(provider, [true, true], quantities, request => {
      let slot = request.slot
      Ok({
        advance: () => {
          polls[slot] += 1
          if !ready[slot] {
            return Ok(PreflightWait)
          }
          model_physical_request_plan(request, 1L, quantities.per_attempt, () => {
            sends.val += 1
            Err(ProviderError)
          }).map(plan => PreflightPrepared(plan))
        },
        cleanup: () => true,
      })
    })
    let mut turns = 0
    let mut work = 0L
    while !(active.state.progress.phase is DispatchSlot) &&
          turns < original.limits.max_work {
      guard advance_model_execution(active, quantum).unwrap()
        is Continue(_, next_work) else {
        abort("Expected bounded preparation")
      }
      assert_true(next_work > work && next_work - work <= quantum.to_int64())
      turns += 1
      work = next_work
      if active.state.progress.phase is AwaitPhysicalPreparation {
        let slot = active.state.physical_next_slot
        assert_eq(polls[slot], 1)
        ready[slot] = true
      }
    }
    assert_true(active.state.progress.phase is DispatchSlot)
    assert_eq(polls, [2, 2])
    assert_eq(sends.val, 0)
    if quantum == 1 {
      single_step_turns = turns
      single_step_work = work
    } else {
      assert_true(turns < single_step_turns)
      assert_eq(work, single_step_work)
    }
    assert_true(request_model_cancel(active))
    assert_true(
      advance_model_execution(active, quantum).unwrap() is Stopped(_, _, _),
    )
    assert_eq(sends.val, 0)
    assert_false(cleanup_model_execution(active).unwrap())
    assert_eq(active.state.physical_cleanup_index, 1)
    assert_true(@resources.capacity_reservation_open(original.grant.capacity))
    assert_true(cleanup_model_execution(active).unwrap())
    assert_false(@resources.capacity_reservation_open(original.grant.capacity))
    assert_true(@relation.cleanup_prepared_infer_rows(original.rows))
    original.return_read()
  }
}
