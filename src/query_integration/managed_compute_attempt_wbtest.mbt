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
