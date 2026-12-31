///|
fn captured_managed_compute_input() -> (@execution.ProducerRead, () -> Unit) raise {
  duckdb_captured_input_lifetime(filter="id > 2")
}

///|
test "managed DuckDB output uses selected attempt guards and exact retained receipt" {
  for mode in 0..<5 {
    let (input, close_input) = captured_managed_compute_input()
    let transport : FixedComputeTestTransport = { settled: None, }
    let (attempt, _) = fixed_compute_attempt_fixture(
      transport,
      fixed_compute_attempt_limits(),
      supplied_input=Some(input),
      ceiling=if mode == 1 { 4 } else { 5 },
    )
    let output = @duckdb_compute.begin_managed_duckdb_compute_output(attempt, [
      ("id", @duckdb.Float64),
    ]).unwrap()
    // Output mode is exclusive even before any values are received.
    assert_true(
      @duckdb_compute.begin_duckdb_compute_result(attempt, [
        ("id", @duckdb.Float64),
      ])
      is Err(InvalidState),
    )
    assert_true(
      @duckdb_compute.begin_managed_duckdb_compute_output(attempt, [
        ("id", @duckdb.Float64),
      ])
      is Err(InvalidState),
    )
    let live = Ref(true)
    let port = @execution.prepare_managed_output_retention_port(
      @duckdb_compute.managed_duckdb_compute_output_values(output),
      (receipt : @execution.ManagedOutputValueReceipt) => {
        Some((receipt, 7, 8L, fn() { live.val }))
      },
    ).unwrap()
    @duckdb_compute.receive_managed_duckdb_compute_output(output, 1, [
      input_cursor("[\"4008000000000000\"]"),
    ]).unwrap()
    let receipt = if mode == 0 {
      @duckdb_compute.finish_managed_duckdb_compute_output(output).unwrap()
    } else {
      let mut receipt = None
      let mut polls = 0
      while receipt is None {
        let poll = @duckdb_compute.advance_managed_duckdb_compute_output_finish(
          output, 1,
        ).unwrap()
        assert_eq(poll.steps, 1)
        polls += 1
        assert_true(polls <= 20)
        if poll.receipt is None {
          assert_true(
            @duckdb_compute.finish_managed_duckdb_compute_output(output)
            is Err(InvalidState),
          )
        }
        receipt = poll.receipt
      }
      receipt.unwrap()
    }
    let material = @execution.retain_managed_output(port, receipt).unwrap()
    assert_true(
      @duckdb_compute.verified_managed_duckdb_compute_material(output, material)
      is None,
    )
    if mode != 0 {
      transport.settled = Some(attempt)
    }
    if mode == 2 {
      close_input()
    }
    let verified = @duckdb_compute.verify_managed_duckdb_compute_output(output)
    if mode == 0 {
      assert_true(verified is Err(UnverifiedTransport))
    } else if mode == 1 {
      assert_true(verified is Err(Demand(Predicate(ValueBytes))))
    } else if mode == 2 {
      assert_true(verified is Err(Guard(ForeignInput)))
    } else {
      verified.unwrap()
      assert_true(
        @duckdb_compute.verified_managed_duckdb_compute_material(
          output, material,
        )
        is Some(_),
      )
      assert_eq(
        @execution.managed_output_value_fixed_measurement_usage(receipt),
        Some((6, 3, 3)),
      )
      if mode == 3 {
        live.val = false
      } else {
        close_input()
      }
      assert_true(
        @duckdb_compute.verified_managed_duckdb_compute_material(
          output, material,
        )
        is None,
      )
    }
    assert_true(
      @duckdb_compute.complete_duckdb_compute_attempt(attempt)
      is Err(InvalidState),
    )
    @duckdb_compute.cancel_managed_duckdb_compute_output(output)
    assert_true(
      @duckdb_compute.verified_managed_duckdb_compute_material(output, material)
      is None,
    )
    assert_true(
      @duckdb_compute.verify_managed_duckdb_compute_output(output)
      is Err(InvalidState),
    )
  }
}

///|
test "managed DuckDB output rejects malformed values and preserves input plus output budget" {
  for malformed in [true, false] {
    let transport : FixedComputeTestTransport = { settled: None, }
    let limits = fixed_compute_attempt_limits()
    let (attempt, _) = fixed_compute_attempt_fixture(transport, {
      ..limits,
      values: { ..limits.values, max_work: if malformed { 100 } else { 5 }, },
    })
    let output = @duckdb_compute.begin_managed_duckdb_compute_output(attempt, [
      ("id", @duckdb.Float64),
    ]).unwrap()
    let received = @duckdb_compute.receive_managed_duckdb_compute_output(
      output,
      1,
      [
        input_cursor(
          if malformed {
            "[\"7ff0000000000000\"]"
          } else {
            "[\"4008000000000000\"]"
          },
        ),
      ],
    )
    if malformed {
      assert_true(received is Err(ManagedValues(_)))
      assert_true(
        @duckdb_compute.finish_managed_duckdb_compute_output(output)
        is Err(InvalidState),
      )
    } else {
      received.unwrap()
      assert_true(
        @duckdb_compute.finish_managed_duckdb_compute_output(output)
        is Err(ManagedValues(Values(Guard(_)))),
      )
    }
    transport.settled = Some(attempt)
    assert_true(
      @duckdb_compute.verify_managed_duckdb_compute_output(output)
      is Err(InvalidState),
    )
  }
}

///|
test "managed fixed Compute selection uses complete estimates or explicit Host priority" {
  let registry = @connector.prepare_capability_registry(
    [
      {
        name: "compute_z",
        acquisition: false,
        fixed_compute: true,
        effect: false,
      },
      {
        name: "compute_a",
        acquisition: true,
        fixed_compute: true,
        effect: false,
      },
    ],
    2,
    100,
  ).unwrap()
  let (input, close_input) = captured_managed_compute_input()
  defer close_input()
  let owner = @execution.producer_read_receiver(input)
  let request : @connector.ManagedFixedComputeRequest[Int32] = @connector.prepare_managed_fixed_compute_request_for_bindings(
    owner,
    [@execution.DeclaredInput(0)][:],
    [@execution.ordinary_relation_input_binding(input)],
    {
      contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
      max_rows: 100,
      max_value_bytes: 10000,
      common_fragment: None,
    },
    @execution.process_managed_obligations(owner),
  ).unwrap()
  let prepared = (index, milliseconds) => {
    @connector.bind_managed_compute_candidate(
      @connector.capability_registration_at(registry, index).unwrap(),
      request,
      index,
      1,
      [{ work_slots: [0], milliseconds, }],
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      100,
    ).unwrap()
  }
  let candidates = [prepared(0, Some(2L)), prepared(1, None)]
  let mixed = candidates.map(@connector.prepared_managed_compute_candidate)
  let choose = (candidates, priority) => {
    @connector.choose_managed_fixed_compute_candidate(
      registry, request, candidates, priority, 100,
    )
  }
  assert_true(choose(mixed, None) is Ok(Deferred))
  for order in [[0, 1], [1, 0]] {
    guard choose(mixed, Some(order)) is Ok(Proposed(choice)) else {
      fail("explicit managed Compute selection")
    }
    guard @connector.managed_fixed_compute_choice_reason(choice)
      is HostPreferred(index) else {
      fail("managed Compute Host priority")
    }
    assert_eq(index, order[0])
    assert_eq(
      @connector.managed_fixed_compute_choice_payload(choice, candidates[index]),
      Some(index),
    )
  }
  let tied = [
    mixed[0],
    @connector.prepared_managed_compute_candidate(prepared(1, Some(2L))),
  ]
  guard choose(tied, None) is Ok(Proposed(choice)) else {
    fail("complete managed Compute selection")
  }
  assert_true(
    @connector.managed_fixed_compute_choice_reason(choice)
    is EstimatedFastest(0, 2L),
  )
  assert_eq(
    @connector.managed_fixed_compute_choice_payload(choice, candidates[0]),
    Some(0),
  )
}

///|
test "fixed and managed candidates charge the same work and reject the same foreign originals" {
  let (input, close) = captured_managed_compute_input()
  defer close()
  let owner = @execution.producer_read_receiver(input)
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 100,
    max_value_bytes: 10000,
    common_fragment: None,
  }
  let fixed = () => {
    @connector.prepare_fixed_compute_request([input], capacity).unwrap()
  }
  let managed = () => {
    let request : @connector.ManagedFixedComputeRequest[Int32] = @connector.prepare_managed_fixed_compute_request_for_bindings(
      owner,
      [@execution.DeclaredInput(0)][:],
      [@execution.ordinary_relation_input_binding(input)],
      capacity,
      @execution.process_managed_obligations(owner),
    ).unwrap()
    request
  }
  let registry = () => {
    @connector.prepare_capability_registry(
      [
        {
          name: "first",
          acquisition: false,
          fixed_compute: true,
          effect: false,
        },
        {
          name: "second",
          acquisition: true,
          fixed_compute: true,
          effect: false,
        },
        {
          name: "source",
          acquisition: true,
          fixed_compute: false,
          effect: false,
        },
      ],
      3,
      17,
    ).unwrap()
  }
  let live = registry()
  let other = registry()
  defer @connector.close_capability_registry(other)
  let compute_only = @connector.capability_registration_at(live, 0).unwrap()
  let dual = @connector.capability_registration_at(live, 1).unwrap()
  let source = @connector.capability_registration_at(live, 2).unwrap()
  let profile = @numeric.builtin_profile()
  let reductions = [
    @connector.numeric_reduction_support(
      @numeric.cid(profile),
      @numeric.member_cid_at(profile, 0).unwrap(),
    ).unwrap(),
  ]
  let a = fixed()
  let b = managed()
  let bind = (registration, limit, transfer) => {
    let estimates : Array[@cost.SerialEstimateLine] = [
      { work_slots: [0], milliseconds: None, },
    ]
    let q : @connector.QueryQuantities = {
      transfer_bytes: transfer,
      retained_bytes: None,
      money_units: None,
    }
    (
      @connector.bind_compute_candidate(
        registration,
        a,
        1,
        1,
        estimates,
        q,
        limit,
        numeric_reductions=reductions,
      ),
      @connector.bind_managed_compute_candidate(
        registration,
        b,
        1,
        1,
        estimates,
        q,
        limit,
        numeric_reductions=reductions,
      ),
    )
  }
  // One reduction, one work slot, one estimate and one covered position.
  assert_true(
    bind(compute_only, -1, None) is (Err(InvalidLimits), Err(InvalidLimits)),
  )
  assert_true(
    bind(source, 4, None) is (Err(ComputeUnsupported), Err(ComputeUnsupported)),
  )
  assert_true(
    bind(dual, 4, Some(-1L)) is (Err(NegativeQuantity), Err(NegativeQuantity)),
  )
  assert_true(
    bind(compute_only, 0, None) is (Err(PlanningLimit), Err(PlanningLimit)),
  )
  assert_true(
    bind(dual, 3, None) is (Err(Cost(PlanningLimit)), Err(Cost(PlanningLimit))),
  )
  let candidates = [compute_only, dual].map(registration => {
    let (x, y) = bind(registration, 4, None)
    (
      @connector.prepared_compute_candidate(x.unwrap()),
      @connector.prepared_managed_compute_candidate(y.unwrap()),
    )
  })
  let choose = (registry, one, two, priority, limit) => {
    (
      @connector.choose_fixed_compute_candidate(
        registry,
        one,
        candidates.map(c => c.0),
        priority,
        limit,
      ),
      @connector.choose_managed_fixed_compute_candidate(
        registry,
        two,
        candidates.map(c => c.1),
        priority,
        limit,
      ),
    )
  }
  let order = Some([1, 0])
  assert_true(
    choose(live, a, b, order, 1) is (Err(PlanningLimit), Err(PlanningLimit)),
  )
  assert_true(
    choose(live, a, b, order, 5)
    is (Err(Cost(PlanningLimit)), Err(Cost(PlanningLimit))),
  )
  assert_true(
    choose(live, a, b, Some([1, 1]), 6)
    is (Err(Cost(InvalidPreference)), Err(Cost(InvalidPreference))),
  )
  assert_true(choose(live, a, b, None, 4) is (Ok(Deferred), Ok(Deferred)))
  guard choose(live, a, b, order, 6) is (Ok(Proposed(x)), Ok(Proposed(y))) else {
    fail("exact priority budget")
  }
  assert_true(@connector.fixed_compute_choice_reason(x) is HostPreferred(1))
  assert_true(
    @connector.managed_fixed_compute_choice_reason(y) is HostPreferred(1),
  )
  assert_true(
    choose(other, fixed(), managed(), order, 6)
    is (Err(ForeignRequest(0)), Err(ForeignRequest(0))),
  )
  assert_true(
    choose(other, a, b, order, 6)
    is (Err(ForeignCapability(0)), Err(ForeignCapability(0))),
  )
  @connector.close_capability_registry(live)
  assert_true(
    bind(compute_only, 4, None)
    is (Err(CapabilityClosed), Err(CapabilityClosed)),
  )
  assert_true(
    choose(live, a, b, order, 6)
    is (Err(ForeignCapability(0)), Err(ForeignCapability(0))),
  )
}
