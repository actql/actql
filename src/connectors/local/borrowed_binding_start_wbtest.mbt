///|
test "singleton bindings meter bounded output DATA without admitting unbounded constructors or injected providers" {
  for
    (expression, metered_output) in [
      ("{\"literal\":\"ÿ\"}", true),
      ("\"1 + 2\"", true),
      ("\"1 = 2\"", true),
      ("{\"field\":\"payload\"}", true),
      ("{\"literal\":[1,2]}", true),
      ("{\"literal\":{\"x\":1}}", true),
      ("{\"object\":{\"x\":{\"field\":\"payload\"}}}", false),
      ("{\"array\":[{\"field\":\"payload\"}]}", false),
      (
        "{\"cast\":{\"value\":{\"field\":\"payload\"},\"target\":{\"type\":\"string\"}}}",
        false,
      ),
      (
        "{\"cast\":{\"value\":{\"literal\":null},\"target\":{\"type\":\"string\"}}}",
        true,
      ),
      (
        "{\"cast\":{\"value\":{\"literal\":null},\"target\":{\"type\":\"int64\"}}}",
        true,
      ),
      (
        "{\"cast\":{\"value\":{\"literal\":\"-1.25\"},\"target\":{\"type\":\"decimal\",\"precision\":38,\"scale\":2}}}",
        true,
      ),
      (
        "{\"cast\":{\"value\":{\"literal\":\"-9223372036854775808\"},\"target\":{\"type\":\"int64\"}}}",
        true,
      ),
    ] {
    let (chain, _, _) = chain_lifetime_fixture(
      "[{\"values\":{\"schema\":{\"payload\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"payload\":\"é\"}]},\"as\":\"value\"},{\"from\":\"value\",\"derive\":{\"result\":" +
      expression +
      "}}]",
    )
    let selected = @execution.select_generated_sequence_step(
      chain,
      @execution.generated_sequence_step_index_at(chain, 1).unwrap(),
    ).unwrap()
    guard @execution.generated_sequence_step_at(selected, 0)
      is Some(@lower.RowStep(kernel)) else {
      fail("original binding kernel")
    }
    assert_eq(selected_binding_outputs_meterable(kernel), metered_output)
    let registry = @connector.prepare_capability_registry(
      [
        {
          name: "local",
          acquisition: false,
          fixed_compute: true,
          effect: false,
        },
      ],
      1,
      100,
    ).unwrap()
    let registration = @connector.capability_registration_at(registry, 0).unwrap()
    let original = prepare_local_compute_module(
      registry,
      registration,
      [selected],
      chain_lifetime_limits(),
      chain_lifetime_measurement(),
      100000,
      1,
    ).unwrap()
    let full = local_module_capacity_for_sequence(original, 0, selected).unwrap()
    let metered = local_module_metered_output_start_capacity(
      original, 0, selected,
    ).unwrap()
    if metered_output {
      assert_true(metered.retained_bytes < full.retained_bytes)
    } else {
      assert_eq(metered.retained_bytes, full.retained_bytes)
    }
    // The logical constructor and traversal recipe itself stays unchanged;
    // this selection defers only persistent output to the existing growth link.
    let more_output = @execution.generated_bounded_sequence_capacity(
      selected,
      {
        ..chain_lifetime_limits(),
        rows: {
          ..chain_lifetime_limits().rows,
          output_values: {
            ..chain_lifetime_limits().rows.output_values,
            max_nodes: chain_lifetime_limits().rows.output_values.max_nodes + 1,
          },
        },
      },
      chain_lifetime_measurement(),
    ).unwrap()
    assert_eq(more_output.retained_bytes - full.retained_bytes, 256L)
    assert_eq(more_output.execution_bytes - full.execution_bytes, 256L)
    let replacement = managed_provider(_ => true, _ => Some(full), (
      _,
      _,
      _,
      _,
      _,
    ) => Err(@connector.InvalidLimits))
    let injected = prepare_local_compute_module(
      registry,
      registration,
      [selected],
      chain_lifetime_limits(),
      chain_lifetime_measurement(),
      100000,
      1,
      managed_providers=[replacement],
    ).unwrap()
    assert_true(
      local_module_metered_output_start_capacity(injected, 0, selected) is None,
    )
    assert_eq(
      local_module_capacity_for_sequence(injected, 0, selected).map(value => {
        (value.retained_bytes, value.execution_bytes)
      }),
      Some((full.retained_bytes, full.execution_bytes)),
    )
    @connector.close_capability_registry(registry)
  }
}

///|
test "ordered borrowed bindings retain repeated original prior-slot occurrences" {
  let owner = chain_lifetime_bind(
    @pipeline.check(
      chain_lifetime_cursor(
        "[{\"values\":{\"schema\":{\"payload\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"payload\":\"é\"}]},\"as\":\"value\"},{\"derive\":[{\"first\":\"payload\"},{\"second\":\"first\"},{\"again\":\"first\"}]}]",
      ),
      [],
      None,
      None,
      {
        max_steps: 100,
        max_work: 10000,
        max_text_bytes: 10000,
        max_nodes: 1000,
        max_tokens: 1000,
        max_depth: 100,
      },
    ).unwrap(),
  )
  let kernel = @lower.prepare_kernel(
    owner,
    1,
    max_bindings=100,
    max_name_bytes=10000,
    {
      max_nodes: 10000,
      max_work: 100000,
      max_depth: 100,
      max_literal_nodes: 10000,
      max_literal_text_bytes: 10000,
    },
  ).unwrap()
  guard @lower.kernel_bindings(kernel) is Some(bindings) else {
    fail("original ordered binding kernel")
  }
  assert_true(@lower.bindings_ordered(bindings))
  assert_eq(@lower.bindings_count(bindings), 3)
  for index in 1..<3 {
    guard @lower.binding_at(bindings, index) is Some((_, expression)) else {
      fail("original prior-slot binding")
    }
    assert_true(
      @lower.expression_body(expression)
      is @lower.Field(_, @relation.PriorSlot(0)),
    )
  }
  assert_true(selected_binding_outputs_meterable(kernel))
}

///|
test "constructed Text row chain keeps final holding prepaid and reclaims child scratch" {
  let check : @pipeline.Limits = {
    max_steps: 100,
    max_work: 10000,
    max_text_bytes: 10000,
    max_nodes: 1000,
    max_tokens: 1000,
    max_depth: 100,
  }
  let source_owner = chain_lifetime_bind(
    @pipeline.check(
      chain_lifetime_cursor(
        (
          #|[{"values":{"schema":{"id":{"type":"string","nullable":false},"key":{"type":"string","nullable":false}},"rows":[{"id":"second","key":"é😀"},{"id":"first","key":"key-1"}]},"as":"seed"}]
        ),
      ),
      [],
      None,
      None,
      check,
    ).unwrap(),
  )
  let source = @execution.completed_output(
    @execution.execute_generated_sequence(
      chain_lifetime_generated(source_owner),
      [],
      chain_lifetime_limits(),
    ).unwrap(),
    @pipeline.Step(0),
  ).unwrap()
  let producer = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(source_owner)),
    @pipeline.Step(0),
  ).unwrap()
  let receiver = chain_lifetime_bind(
    @pipeline.check_with_evidence(
      chain_lifetime_cursor(
        (
          #|[{"from":"source","derive":{"next_name":{"concat":[{"field":"key"},{"literal":"-processed"}]}},"as":"derived"},{"from":"derived","select":["id","next_name"]}]
        ),
      ),
      [("source", @pipeline.ProducedInput(producer))],
      None,
      None,
      check,
    ).unwrap(),
  )
  let sequence = chain_lifetime_generated(receiver, fragment_work=20000000L)
  assert_eq(@execution.generated_sequence_step_count(sequence), 2)
  guard @execution.generated_sequence_step_at(sequence, 0)
    is Some(@lower.RowStep(kernel)) else {
    fail("original constructed binding kernel")
  }
  assert_false(selected_binding_outputs_meterable(kernel))
  let values : @execution.ValueLimits = {
    max_nodes: 20000,
    max_text_bytes: 20000000,
    max_depth: 100,
    max_work: 20000000,
  }
  let limits = {
    ..chain_lifetime_limits(),
    rows: {
      ..chain_lifetime_limits().rows,
      input_values: values,
      output_values: values,
    },
    max_work: 20000000,
  }
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let installed = prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [sequence],
    limits,
    chain_lifetime_measurement(),
    100000,
    1,
  ).unwrap()
  let full = local_module_capacity_for_sequence(installed, 0, sequence).unwrap()
  let startup = local_module_metered_output_start_capacity(
    installed, 0, sequence,
  ).unwrap()
  // New Text remains owned DATA. Only the legacy whole-sequence scratch
  // floor is absent: complete child Fragment/workspace and intermediate
  // output growth still belong to this same bounded chain.
  assert_eq(startup.retained_bytes, full.retained_bytes)
  assert_true(startup.execution_bytes < full.execution_bytes)
  assert_true(startup.retained_bytes + startup.execution_bytes < 536870912L)
  let read = @execution.prepare_producer_read(
    receiver,
    @execution.bind_completed_input(receiver, 0, source_owner, source).unwrap(),
    1000,
    10000,
  ).unwrap()
  for small in [false, true] {
    let selected_limits = if small {
      { ..limits, max_work: 1, }
    } else {
      limits
    }
    let (active, state) = bounded_relation_chain_execution_state(
      sequence,
      [managed_provider_relation_input(read)],
      selected_limits,
      chain_lifetime_measurement(),
      10000,
      None,
      [],
    ).unwrap()
    let mut output : @execution.CompletedOutput? = None
    let mut failed = false
    for _ in 0..<10000 {
      if output is Some(_) || failed {
        break
      }
      match advance_managed_provider(active, 1).unwrap() {
        Continue(..) => ()
        Complete(value, ..) => output = Some(value)
        Failed(issue, ..) => {
          assert_true(small)
          // The original shared chain refuses exhausted work before opening
          // another child, rather than reporting a row evaluator failure.
          assert_true(issue is @connector.Execution(@execution.InputLimit))
          failed = true
        }
        _ => fail("unexpected constructed Text chain outcome")
      }
    }
    if small {
      assert_true(failed)
      assert_true(output is None)
    } else {
      let output = output.unwrap()
      assert_eq(@execution.completed_row_count(output), 2)
      for
        row, (id, text) in [
          ("second", "é😀-processed"),
          ("first", "key-1-processed"),
        ] {
        assert_true(
          @execution.completed_cell(output, row, 0)
          is Some(@execution.Text(actual)) &&
          actual == id,
        )
        assert_true(
          @execution.completed_cell(output, row, 1)
          is Some(@execution.Text(actual)) &&
          actual == text,
        )
      }
    }
    assert_true(cleanup_managed_provider(active).unwrap())
    assert_true(state.current is None)
    assert_true(state.children.is_empty())
    assert_true(state.completed.is_empty())
    assert_true(@execution.producer_read_available(read))
    assert_true(@execution.completed_output_available(source))
  }
  @connector.close_capability_registry(registry)
}

///|
test "captured row roots price only the matching non-expanding fragment" {
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let original = chain_lifetime_limits()
  let limits = { ..original, rows: { ..original.rows, max_rows: 2097152, }, }
  for
    (body, seed) in [
      (
        (
          #|[{"from":"source","filter":"id >= 0"},{"select":["id"]}]
        ),
        [1],
      ),
      (
        (
          #|[{"from":"source","derive":{"n":{"literal":1}}},{"select":["id","n"]}]
        ),
        [2, 1],
      ),
    ] {
    let (sequence, read, _) = chain_lifetime_fixture(body, seed~)
    let (_, other, _) = chain_lifetime_fixture(body, seed~)
    let installed = prepare_local_compute_module(
      registry,
      registration,
      [sequence],
      limits,
      chain_lifetime_measurement(),
      100000,
      1,
    ).unwrap()
    let original = local_module_managed_start_capacity(installed, 0, sequence).unwrap()
    let price = read => {
      local_module_managed_start_capacity(
        installed,
        0,
        sequence,
        input=@execution.ordinary_relation_input_binding(read),
      ).unwrap()
    }
    let (priced, slots) = price(read)
    assert_eq(slots, original.1)
    assert_eq(priced.retained_bytes, original.0.retained_bytes)
    assert_true(priced.execution_bytes < original.0.execution_bytes)
    assert_eq(price(other).0.execution_bytes, original.0.execution_bytes)
    assert_eq(
      local_module_execution_limits(installed).rows.max_rows,
      limits.rows.max_rows,
    )
    assert_eq(@execution.producer_read_row_count(read), seed.length())
    assert_true(original.0.execution_bytes > 536870912L)
    assert_true(priced.execution_bytes < 536870912L)
  }
  let (expanded, read, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","derive":{"n":{"literal":1}}},{"unpivot":{"columns":["id","n"],"keep":[],"name_column":"label","value_column":"value"}}]
    ),
  )
  assert_true(
    local_bound_fragment_rows(
      expanded,
      @execution.ordinary_relation_input_binding(read),
    )
    is None,
  )
}

///|
test "typed source bindings grow persistent DATA at row commit through projection and sort" {
  let source_steps =
    #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"left_vector":{"type":"vector","dimensions":2,"nullable":false},"right_vector":{"type":"vector","dimensions":2,"nullable":true}},"rows":[{"id":1,"left_vector":[3,4],"right_vector":[0,0]},{"id":2,"left_vector":[1,0],"right_vector":[0,1]},{"id":3,"left_vector":[1,1],"right_vector":null}]},"as":"seed"}]
  let body =
    #|[{"from":"source","derive":{"value":{"vector_concat":[{"field":"left_vector"},{"field":"right_vector"}]}}},{"select":["id","value"]},{"sort":[{"field":"id","dir":"asc","nulls":"first"}]}]
  let (sequence, read, source) = chain_lifetime_fixture(
    body,
    source_steps~,
    veca=true,
  )
  let registry = @connector.prepare_capability_registry(
    [{ name: "local", acquisition: false, fixed_compute: true, effect: false, }],
    1,
    100,
  ).unwrap()
  let original = chain_lifetime_limits()
  let limits = {
    ..original,
    rows: {
      ..original.rows,
      output_values: { ..original.rows.output_values, max_nodes: 2097152, },
    },
  }
  let installed = prepare_local_compute_module(
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    [sequence],
    limits,
    chain_lifetime_measurement(),
    100000,
    1,
  ).unwrap()
  let full = local_module_capacity_for_sequence(installed, 0, sequence).unwrap()
  let (start, _) = local_module_managed_start_capacity(
    installed,
    0,
    sequence,
    input=@execution.ordinary_relation_input_binding(read),
  ).unwrap()
  assert_true(full.retained_bytes > 536870912L)
  assert_true(start.execution_bytes < 536870912L)
  assert_true(start.retained_bytes < full.retained_bytes)
  let first_row = Ref(0L)
  for refuse in [false, true] {
    let requests : Array[Int64] = []
    let metered = @execution.bind_generated_workspace_growth(
      sequence,
      limits,
      536870912L,
      _ => Ok(()),
      meter_retained_outputs=true,
      reserve_retained=Some((_, retained) => {
        if retained > 0L {
          requests.push(retained)
        }
        // Decline speculative headroom so the next request is the measured row.
        if retained > 0L &&
          (requests.length() == 1 || (refuse && retained > first_row.val - 1L)) {
          Err(@execution.WorkspaceBudgetUnavailable)
        } else {
          Ok(())
        }
      }),
    ).unwrap()
    let (active, state) = bounded_relation_chain_execution_state(
      metered,
      [managed_provider_relation_input(read)],
      limits,
      chain_lifetime_measurement(),
      10000,
      None,
      [],
    ).unwrap()
    let mut result = None
    let mut failed = false
    for _ in 0..<10000 {
      match advance_managed_provider(active, 1).unwrap() {
        Continue(..) => continue
        Complete(output, ..) => result = Some(output)
        Failed(issue, ..) => {
          assert_true(
            issue
            is @connector.Execution(
              @execution.Capture(0, @execution.CaptureLimit),
            ),
          )
          failed = true
        }
        _ => fail("unexpected binding outcome")
      }
      break
    }
    assert_eq(failed, refuse)
    if refuse {
      // Refuse both the preferred chunk and the exact first row.
      assert_eq(requests.length(), 2)
      assert_eq(requests[1], first_row.val)
      assert_true(result is None)
    } else {
      assert_true(requests.length() >= 2)
      first_row.val = requests[1]
      assert_true(first_row.val > 0L && first_row.val < requests[0])
      let output = result.unwrap()
      assert_eq(@execution.completed_row_count(output), 3)
      for row in 0..<3 {
        assert_true(
          @execution.completed_cell(output, row, 0)
          is Some(@execution.Number(id)) &&
          id == (row + 1).to_double(),
        )
      }
      for row, components in [[3.0, 4.0, 0.0, 0.0], [1.0, 0.0, 0.0, 1.0]] {
        guard @execution.completed_cell(output, row, 1)
          is Some(@execution.Captured(@admitted.Vector(value))) else {
          fail("missing concatenated vector")
        }
        assert_eq(@admitted.elements(value), components)
      }
      assert_true(
        @execution.completed_cell(output, 2, 1) is Some(@execution.Null),
      )
    }
    assert_true(cleanup_managed_provider(active).unwrap())
    assert_true(state.children.is_empty())
    assert_true(@execution.producer_read_available(read))
  }
  assert_true(@execution.completed_output_available(source))
  @connector.close_capability_registry(registry)
}
