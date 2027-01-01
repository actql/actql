///|
// Distinct checked producer originals exercise the same bounded JOIN and
// borrowed binding chain as installed multi-Source UPDATE computation. This
// qualifies the constructor, not provider authentication or public approval.
fn borrowed_join_fixture(
  count : Int32,
  ordered_signed : Bool,
  guarded_text~ : Bool = false,
  kind~ : String = "inner",
) -> (
  @execution.GeneratedSequence,
  Array[@execution.ProducerRead],
  Array[@execution.CompletedOutput],
) raise {
  let check : @pipeline.Limits = {
    max_steps: 100,
    max_work: 10000,
    max_text_bytes: 10000,
    max_nodes: 1000,
    max_tokens: 1000,
    max_depth: 100,
  }
  let (schema, rows) = if ordered_signed {
    (
      (
        #|{"id":{"type":"int64","nullable":false},"name":{"type":"int64","nullable":false}}
      ),
      (
        #|[{"id":"9007199254740993","name":"11"},{"id":"9007199254740992","name":"22"}]
      ),
    )
  } else {
    let key = "é😀".repeat(64)
    let schema = "{\"id\":{\"type\":\"string\",\"nullable\":false},\"name\":{\"type\":\"string\",\"nullable\":false}}"
    let rows = "[{\"id\":" +
      Json::string(key).stringify() +
      ",\"name\":\"selected\"},{\"id\":\"control\",\"name\":\"unchanged\"}]"
    (schema, rows)
  }
  let owners = []
  let outputs = []
  let inputs = []
  for index in 0..<count {
    let owner = chain_lifetime_bind(
      @pipeline.check(
        chain_lifetime_cursor(
          "[{\"values\":{\"schema\":" +
          schema +
          ",\"rows\":" +
          rows +
          "},\"as\":\"seed\"}]",
        ),
        [],
        None,
        None,
        check,
      ).unwrap(),
    )
    let output = @execution.completed_output(
      @execution.execute_generated_sequence(
        chain_lifetime_generated(owner),
        [],
        chain_lifetime_limits(),
      ).unwrap(),
      @pipeline.Step(0),
    ).unwrap()
    let producer = @pipeline.produced_input(
      @lower.pipeline(@lower.bound_preparation(owner)),
      @pipeline.Step(0),
    ).unwrap()
    inputs.push(("s" + index.to_string(), @pipeline.ProducedInput(producer)))
    owners.push(owner)
    outputs.push(output)
  }
  assert_false(physical_equal(owners[0], owners[1]))
  assert_false(physical_equal(outputs[0], outputs[1]))
  let steps = []
  let mut from = "s0"
  for index in 1..<count {
    let name = "joined" + index.to_string()
    let guard_field = if guarded_text { ",\"max_output_rows\":2" } else { "" }
    steps.push(
      "{\"from\":\"" +
      from +
      "\",\"join\":{\"with\":\"s" +
      index.to_string() +
      "\",\"kind\":\"" +
      kind +
      "\",\"on\":[{\"left\":\"id\",\"right\":\"id\"}],\"select\":{\"id\":\"left.id\",\"name\":\"left.name\"}" +
      guard_field +
      "},\"as\":\"" +
      name +
      "\"}",
    )
    from = name
  }
  if ordered_signed {
    steps.push(
      (
        #|{"from":"joined1","sort":[{"field":"id","dir":"asc","nulls":"last"}]}
      ),
    )
  } else {
    let binding = if guarded_text {
      (
        #|{"concat":[{"field":"name"},{"case":{"when":[{"when":{"eq":[{"field":"id"},{"literal":"one"}]},"then":{"literal":"短"}}],"else":{"literal":"-checked"}}}]}
      )
    } else {
      (
        #|{"literal":"updated"}
      )
    }
    steps.push(
      "{\"from\":\"" +
      from +
      "\",\"derive\":{\"next_name\":" +
      binding +
      "},\"as\":\"updated\"}",
    )
    steps.push(
      "{\"from\":\"updated\",\"select\":[\"id\",\"name\",\"next_name\"]}",
    )
  }
  let receiver = chain_lifetime_bind(
    @pipeline.check_with_evidence(
      chain_lifetime_cursor("[" + steps.join(",") + "]"),
      inputs,
      None,
      None,
      check,
    ).unwrap(),
  )
  let reads = Array::makei(count, index => {
    @execution.prepare_producer_read(
      receiver,
      @execution.bind_completed_input(
        receiver,
        index,
        owners[index],
        outputs[index],
      ).unwrap(),
      1000,
      10000,
    ).unwrap()
  })
  (chain_lifetime_generated(receiver, fragment_work=20000000L), reads, outputs)
}

///|
test "literal JOIN guard bounds prepaid scalar nodes without deferring constructed Text" {
  let (sequence, reads, _) = borrowed_join_fixture(2, false, guarded_text=true)
  let (unguarded, _, _) = borrowed_join_fixture(2, false)
  let owner = @execution.generated_sequence_owner(sequence)
  let limits = chain_lifetime_limits()
  let output_limits = limits.rows.output_values
  let output_demand = fn(sequence, text) {
    local_prepaid_relation_demand(sequence, output_limits, text, (_, _, _) => {
      None
    }).map(value => (value.nodes, value.text_bytes))
  }
  assert_eq(
    output_demand(sequence, () => None),
    Some((9L, output_limits.max_text_bytes)),
  )
  assert_eq(output_demand(unguarded, () => Some(77)), None)
  // The two-row guard bounds three Text columns (id, name and next_name).
  // A carried field is at most 77 UTF-8 bytes. Concat adds the largest CASE
  // branch, the eight-byte literal.
  assert_eq(
    output_demand(sequence, () => Some(77)),
    Some((9L, 2 * 3 * (77 + 8))),
  )
  let measurement = chain_lifetime_measurement()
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
    measurement,
    100000,
    1,
  ).unwrap()
  let obligations = @execution.prepare_managed_obligations(
    owner,
    [],
    ManagedUse,
    MaterialBinding,
    1,
  ).unwrap()
  let request : @connector.ManagedFixedComputeRequest[Int32] = @connector.prepare_managed_fixed_compute_request_for_bindings(
    owner,
    Array::makei(reads.length(), port => @execution.DeclaredInput(port))[:],
    reads.map(@execution.ordinary_relation_input_binding),
    local_module_managed_capacity(installed),
    obligations,
  ).unwrap()
  let full = local_module_capacity_for_sequence(installed, 0, sequence).unwrap()
  let (selected, _) = local_module_prepaid_capacity(
    installed,
    0,
    sequence,
    request,
    None,
  ).unwrap()
  let rows = limits.rows
  let output = rows.output_values
  let quote = {
    ..limits,
    rows: { ..rows, output_values: { ..output, max_nodes: 9, }, },
  }
  let expected = bounded_relation_chain_capacity(sequence, quote, measurement, []).unwrap()
  assert_eq(selected.retained_bytes, expected.retained_bytes)
  assert_eq(selected.execution_bytes, expected.execution_bytes)
  assert_true(selected.retained_bytes < full.retained_bytes)
  assert_true(selected.execution_bytes < full.execution_bytes)
  let (with_original, _) = local_module_prepaid_capacity(
    installed,
    0,
    sequence,
    request,
    None,
    original_input_text=() => Some(77),
  ).unwrap()
  let bounded_text = bounded_relation_chain_capacity(
    sequence,
    {
      ..quote,
      rows: {
        ..quote.rows,
        output_values: { ..quote.rows.output_values, max_text_bytes: 510, },
      },
    },
    measurement,
    [],
  ).unwrap()
  assert_eq(with_original.retained_bytes, bounded_text.retained_bytes)
  assert_eq(with_original.execution_bytes, bounded_text.execution_bytes)
  let stripped_text = bounded_relation_chain_capacity(
    sequence,
    {
      ..quote,
      rows: {
        ..quote.rows,
        output_values: { ..quote.rows.output_values, max_text_bytes: 0, },
      },
    },
    measurement,
    [],
  ).unwrap()
  assert_true(selected.retained_bytes > stripped_text.retained_bytes)
  let execution = local_module_execution_limits(installed)
  assert_eq(execution.rows.output_values.max_text_bytes, output.max_text_bytes)
  assert_eq(execution.rows.output_values.max_nodes, output.max_nodes)
  assert_eq(execution.rows.max_rows, limits.rows.max_rows)
  assert_eq(execution.rows.operation_entries, limits.rows.operation_entries)
  assert_eq(execution.max_frames, limits.max_frames)
  assert_eq(execution.max_work, limits.max_work)
  assert_eq(
    local_module_measurement_limits(installed).max_bytes,
    measurement.max_bytes,
  )
}

///|
test "prepaid Relation demand counts a forwarded closed object without discounting text" {
  let (sequence, read, _) = chain_lifetime_fixture(
    (
      #|[{"from":"source","sort":[{"field":"id","dir":"asc","nulls":"first"}]},{"select":["neighbor"]}]
    ),
    source_steps=(
      #|[{"values":{"schema":{"id":{"type":"number","nullable":false},"neighbor":{"type":"object","nullable":false,"additional_properties":false,"fields":{"rank":{"type":"number","nullable":false},"label":{"type":"string","nullable":true}}}},"rows":[{"id":2,"neighbor":{"rank":2,"label":"b"}},{"id":1,"neighbor":{"rank":1,"label":null}}]},"as":"seed"}]
    ),
  )
  let original = chain_lifetime_limits().rows.output_values
  let owner = @execution.generated_sequence_owner(sequence)
  let bindings = [@execution.ordinary_relation_input_binding(read)]
  let quote = local_prepaid_relation_demand(sequence, original, () => None, (
    step,
    port,
    target,
  ) => local_received_rows(bindings, owner, step, port, target)).unwrap()
  // The row and neighbor objects, id, rank and label are five nodes per row.
  assert_eq(quote.nodes, 11L)
  assert_eq(quote.text_bytes, original.max_text_bytes)
  assert_true(
    local_prepaid_relation_demand(sequence, original, () => None, (_, _, _) => {
      None
    })
    is None,
  )
}

///|
test "prepaid literal JOIN still rejects a row beyond the original guard" {
  let (sequence, reads, _) = borrowed_join_fixture(2, false, guarded_text=true)
  let capped = @execution.constrain_generated_join_output(sequence, 0, 1L).unwrap()
  let (active, _) = bounded_relation_chain_execution_state(
    capped,
    reads.map(managed_provider_relation_input),
    chain_lifetime_limits(),
    chain_lifetime_measurement(),
    10000,
    None,
    [],
  ).unwrap()
  let mut refused = false
  for _ in 0..<10000 {
    match advance_managed_provider(active, 64).unwrap() {
      Continue(..) => ()
      Failed(@connector.Execution(@execution.Rows(0, RowLimit)), ..) => {
        refused = true
        break
      }
      _ => fail("the original guarded JOIN must refuse instead of truncating")
    }
  }
  assert_true(refused)
}

///|
test "required Text-key multi-input Join borrows originals under bounded startup and preserves work refusal" {
  for count in [2, 3] {
    check_borrowed_join(count, false)
  }
}

///|
test "ordered Signed64 Inner Join meters original rows and keeps adjacent wide keys exact" {
  check_borrowed_join(2, true)
}

///|
test "flat outer Text joins borrow inputs and preserve the original work limit" {
  for kind in ["left", "right"] {
    for count in [2, 3] {
      check_borrowed_join(count, false, kind~)
    }
  }
}

///|
fn check_borrowed_join(
  count : Int32,
  ordered_signed : Bool,
  kind~ : String = "inner",
) -> Unit raise {
  let (sequence, reads, parents) = borrowed_join_fixture(
    count,
    ordered_signed,
    kind~,
  )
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
  assert_true(startup.retained_bytes < full.retained_bytes)
  assert_true(startup.execution_bytes < full.execution_bytes)
  assert_true(startup.retained_bytes + startup.execution_bytes < 536870912L)
  for small in [false, true] {
    let selected = if small { { ..limits, max_work: 1, } } else { limits }
    let requests = []
    let funded = @execution.bind_generated_workspace_growth(
      sequence,
      selected,
      536870912L,
      bytes => {
        requests.push(bytes)
        Ok(())
      },
      meter_retained_outputs=true,
    ).unwrap()
    let (active, state) = bounded_relation_chain_execution_state(
      funded,
      reads.map(managed_provider_relation_input),
      selected,
      chain_lifetime_measurement(),
      10000,
      None,
      [],
    ).unwrap()
    let mut output = None
    let mut failed = false
    for _ in 0..<100000 {
      if output is Some(_) || failed {
        break
      }
      match advance_managed_provider(active, 1).unwrap() {
        Continue(..) | Waiting(..) => ()
        Complete(value, ..) => output = Some(value)
        Failed(issue, ..) => {
          assert_true(small)
          assert_true(issue is @connector.Execution(@execution.InputLimit))
          failed = true
        }
        _ => fail("unexpected original JOIN outcome")
      }
    }
    if small {
      assert_true(failed)
      assert_true(output is None)
    } else {
      let output = output.unwrap()
      assert_eq(@execution.completed_row_count(output), 2)
      if ordered_signed {
        for row, pair in [[9007199254740992L, 22L], [9007199254740993L, 11L]] {
          for field, expected in pair {
            assert_true(
              @execution.completed_cell(output, row, field)
              is Some(Captured(Signed64(actual))) &&
              actual == expected,
            )
          }
        }
      } else {
        for
          row, (id, name) in [
            ("é😀".repeat(64), "selected"),
            ("control", "unchanged"),
          ] {
          for field, expected in [id, name, "updated"] {
            assert_true(
              @execution.completed_cell(output, row, field)
              is Some(@execution.Text(actual)) &&
              actual == expected,
            )
          }
        }
      }
      assert_false(requests.is_empty())
      assert_true(requests.all(bytes => bytes >= 0L && bytes < 536870912L))
    }
    let mut clean = false
    for _ in 0..<10000 {
      if cleanup_managed_provider(active).unwrap() {
        clean = true
        break
      }
    }
    assert_true(clean)
    assert_true(state.current is None)
    assert_true(state.children.is_empty())
    assert_true(state.completed.is_empty())
    assert_true(reads.all(@execution.producer_read_available))
    assert_true(parents.all(@execution.completed_output_available))
  }
  @connector.close_capability_registry(registry)
}

///|
test "startup finds declared JOIN inputs by owner and input number" {
  let (_, foreign_reads, _) = borrowed_join_fixture(2, false)
  let foreign = @execution.ordinary_relation_input_binding(foreign_reads[0])
  for count in [2, 3] {
    let (sequence, reads, _) = borrowed_join_fixture(count, false)
    let inputs = reads.map(@execution.ordinary_relation_input_binding)
    let expected = Some(if count == 2 { 4 } else { 8 })
    assert_eq(
      local_received_row_bound(sequence, inputs).map(geometry => geometry.0),
      expected,
    )
    let reordered = Array::makei(count, index => inputs[count - 1 - index])
    assert_eq(
      local_received_row_bound(sequence, reordered).map(geometry => geometry.0),
      expected,
    )
    assert_true(local_received_row_bound(sequence, [inputs[0]]) is None)
    let duplicated = Array::makei(count + 1, index => {
      if index < count {
        inputs[index]
      } else {
        inputs[0]
      }
    })
    assert_true(local_received_row_bound(sequence, duplicated) is None)
    let changed = Array::makei(count, index => {
      if index == 0 {
        foreign
      } else {
        inputs[index]
      }
    })
    assert_true(local_received_row_bound(sequence, changed) is None)
  }
  let (limited, reads, _) = borrowed_join_fixture(2, false, guarded_text=true)
  assert_eq(
    local_received_row_bound(
      limited,
      reads.map(@execution.ordinary_relation_input_binding),
    ).map(geometry => geometry.0),
    Some(2),
  )
}

///|
test "startup finds operation inputs by checked edge across two JOINs" {
  for second_right in ["r1", "r2"] {
    let values =
      #|{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1},{"id":2}]}
    let joins =
      #|{"from":"l","join":{"with":"r1","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}},"as":"joined"},
    let right_prefix =
      #|{"from":"joined","join":{"with":"
    let right_suffix =
      #|","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}}
    let program = "[{\"values\":" +
      values +
      ",\"as\":\"l\"}," +
      "{\"values\":" +
      values +
      ",\"as\":\"r1\"}," +
      "{\"values\":" +
      values +
      ",\"as\":\"r2\"}," +
      joins +
      right_prefix +
      second_right +
      right_suffix +
      "]"
    let owner = chain_lifetime_bind(
      @pipeline.check(chain_lifetime_cursor(program), [], None, None, {
        max_steps: 10,
        max_work: 10000,
        max_text_bytes: 10000,
        max_nodes: 1000,
        max_tokens: 1000,
        max_depth: 100,
      }).unwrap(),
    )
    let prepared = @lower.bound_preparation(owner)
    let full = @execution.prepare_generated_sequence(
      chain_lifetime_contracts(),
      @execution.generated_prepared_sequence(chain_lifetime_generated(owner)),
      [],
      Array::makei(3, step => {
        @lower.node_id(@lower.node_at(prepared, step).unwrap())
      }),
      100000,
      10000,
    ).unwrap()
    let completed = @execution.execute_generated_sequence(
      full,
      [],
      chain_lifetime_limits(),
    ).unwrap()
    let sequence = @execution.select_generated_sequence_range(full, 3, 4).unwrap()
    let second_original = if second_right == "r1" { 1 } else { 2 }
    let inputs = [(3, 0, 0), (3, 1, 1), (4, 1, second_original)].map(edge => {
      let (step, port, producer) = edge
      let output = @execution.completed_output(
        completed,
        @pipeline.Step(producer),
      ).unwrap()
      @execution.ordinary_relation_input_binding(
        @execution.prepare_producer_read(
          owner,
          @execution.bind_completed_operation_input(
            owner, step, port, owner, output,
          ).unwrap(),
          100,
          10000,
        ).unwrap(),
      )
    })
    assert_eq(
      local_received_row_bound(sequence, inputs).map(geometry => geometry.0),
      Some(8),
    )
    assert_true(
      local_received_row_bound(sequence, [inputs[0], inputs[1]]) is None,
    )
    assert_true(
      local_received_row_bound(sequence, [inputs[0], inputs[1], inputs[1]])
      is None,
    )
    assert_true(
      local_received_row_bound(sequence, [
        inputs[0],
        inputs[1],
        inputs[2],
        inputs[2],
      ])
      is None,
    )
  }
}
