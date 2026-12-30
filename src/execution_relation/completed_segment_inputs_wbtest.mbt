///|
test "completed segment inventory keeps both original JOIN ports and rejects substitutions" {
  let (_, initial, reads) = bounded_join_fixture()
  let owner = reads[0].bound.receiver
  let sequence = prepare_generated_sequence(
    registered_relation_contracts(),
    prepared_sequence(owner),
    [],
    ["join_0"],
    100000,
    10000,
  ).unwrap()
  // The selected execution really consumes both reads retained below.
  let execution = start_bounded_join(
    @bounded.control(),
    sequence,
    trusted_output_relation_input(reads[0]),
    trusted_output_relation_input(reads[1]),
    100,
    run_limits().input_values,
    run_limits().output_values,
    100000,
    100,
    1000,
    10000,
  ).unwrap()
  let live = Ref(true)
  let output = restrict_completed_output(
    finish_bounded_join_test(execution).unwrap(),
    () => live.val,
  )
  let inputs = [(0, 0, reads[0]), (0, 1, reads[1])]
  let value = retain_completed_segment_inputs(output, sequence, inputs, 100).unwrap()
  let borrowed = completed_segment_inputs_output(value, sequence, inputs).unwrap()
  assert_true(physical_equal(borrowed, output))
  let original = producer_read_original_output(reads[0]).unwrap()
  let exact = completed_segment_inputs_has_exact_pipeline_input
  assert_true(exact(value, owner, 0, original))
  assert_false(exact(value, owner, 1, original))
  let other = producer_read_original_output(reads[1]).unwrap()
  let anchored = anchor_completed_output_fixed_inputs(
    borrowed,
    None,
    reads.map(fixed_completed_relation_read),
  ).unwrap()
  assert_true(
    completed_output_has_original_input_ancestor(anchored, original, 1, 32),
  )
  assert_true(
    completed_output_has_original_input_ancestor(anchored, other, 1, 32),
  )
  assert_false(
    completed_output_has_original_input_ancestor(anchored, original, 0, 32),
  )
  assert_false(
    completed_output_has_original_input_ancestor(anchored, other, 1, 1),
  )
  let different_borrow = restrict_completed_output(original, () => true)
  assert_true(
    completed_segment_inputs_has_original_pipeline_input(
      value, owner, 0, different_borrow,
    ),
  )
  assert_false(exact(value, owner, 0, different_borrow))
  let fixed_inputs = inputs.map(entry => {
    (entry.0, entry.1, fixed_completed_relation_read(entry.2))
  })
  let fixed = retain_completed_fixed_segment_inputs(
    output, sequence, fixed_inputs, 100,
  ).unwrap()
  assert_true(exact(fixed, owner, 0, original))
  assert_false(exact(fixed, owner, 0, different_borrow))
  assert_eq(completed_row_count(borrowed), 1)
  assert_true(completed_cell(borrowed, 0, 0) is Some(Number(1)))
  assert_true(completed_cell(borrowed, 0, 1) is Some(Number(10)))
  assert_true(completed_cell(borrowed, 0, 2) is Some(Number(20)))
  for
    invalid in [
      [],
      [inputs[0]],
      [inputs[1]],
      [inputs[1], inputs[0]],
      [inputs[0], inputs[0]],
      [(0, 0, reads[0]), (0, 1, reads[0])],
      [(1, 0, reads[0]), (1, 1, reads[1])],
    ] {
    assert_true(
      retain_completed_segment_inputs(output, sequence, invalid, 100) is None,
    )
    assert_true(
      completed_segment_inputs_output(value, sequence, invalid) is None,
    )
  }
  let rebound = prepare_producer_read(owner, reads[0].bound, 100, 10000).unwrap()
  assert_true(
    completed_segment_inputs_output(value, sequence, [
      (0, 0, rebound),
      inputs[1],
    ])
    is None,
  )
  let (_, foreign_execution, foreign_reads) = bounded_join_fixture()
  let foreign = producer_read_original_output(foreign_reads[0]).unwrap()
  let (original_receipt, original_rows) = export_relation_all(original)
  let (foreign_receipt, foreign_rows) = export_relation_all(foreign)
  assert_eq(original_rows, foreign_rows)
  assert_eq(
    logical_relation_cid(completed_relation_export_identity(original_receipt)),
    logical_relation_cid(completed_relation_export_identity(foreign_receipt)),
  )
  cancel_completed_relation_export_receipt(original_receipt)
  cancel_completed_relation_export_receipt(foreign_receipt)
  assert_false(
    completed_output_has_original_input_ancestor(anchored, foreign, 1, 32),
  )
  assert_true(
    retain_completed_segment_inputs(
      output,
      sequence,
      [(0, 0, foreign_reads[0]), (0, 1, foreign_reads[1])],
      100,
    )
    is None,
  )
  assert_true(
    retain_completed_segment_inputs(output, sequence, inputs, 0) is None,
  )
  assert_true(
    retain_completed_segment_inputs(output, sequence, inputs, 1) is None,
  )
  inputs.clear()
  assert_true(
    completed_segment_inputs_output(value, sequence, [
      (0, 0, reads[0]),
      (0, 1, reads[1]),
    ])
    is Some(_),
  )
  assert_true(cleanup_bounded_join(execution).unwrap())
  // The acknowledged output's owning scope, not provider cleanup alone,
  // determines its borrowed lifetime.
  live.val = false
  assert_true(
    completed_segment_inputs_output(value, sequence, [
      (0, 0, reads[0]),
      (0, 1, reads[1]),
    ])
    is None,
  )
  ignore(finish_bounded_join_test(initial).unwrap())
  assert_true(cleanup_bounded_join(initial).unwrap())
  ignore(finish_bounded_join_test(foreign_execution).unwrap())
  assert_true(cleanup_bounded_join(foreign_execution).unwrap())
}

///|
test "completed segment view preserves readmission and the exact terminal representation" {
  let (_, execution, reads) = bounded_join_fixture()
  let live = Ref(true)
  let output = restrict_completed_output(
    finish_bounded_join_test(execution).unwrap(),
    () => live.val,
  )
  let sequence = prepare_generated_sequence(
    registered_relation_contracts(),
    output.completion.sequence,
    [],
    ["join_0"],
    100000,
    10000,
  ).unwrap()
  let readmitted = {
    ..output,
    completion: { ..output.completion, readmitted: true, },
  }
  let inputs = [(0, 0, reads[0]), (0, 1, reads[1])]
  let value = retain_completed_segment_inputs(readmitted, sequence, inputs, 100).unwrap()
  let borrowed = completed_segment_inputs_output(value, sequence, inputs).unwrap()
  assert_true(borrowed.completion.readmitted)
  let original = producer_read_original_output(reads[0]).unwrap()
  assert_false(
    completed_output_has_original_input_ancestor(borrowed, original, 2, 32),
  )
  assert_true(
    physical_equal(
      borrowed.completion.result_identity,
      output.completion.result_identity,
    ),
  )
  assert_true(
    physical_equal(
      borrowed.completion.input_bindings,
      output.completion.input_bindings,
    ),
  )
  assert_true(physical_equal(borrowed.table, output.table))
  assert_true(cleanup_bounded_join(execution).unwrap())
  live.val = false
  assert_true(completed_segment_inputs_output(value, sequence, inputs) is None)
  assert_true(completed_segment_inputs_construction_inventory(-1) is None)
  assert_eq(
    completed_segment_inputs_construction_inventory(2).unwrap().reference_slots,
    6L,
  )
}

///|
test "completed segment inventory includes pinned copied array backing" {
  let value = completed_segment_inputs_construction_inventory(2).unwrap()
  assert_eq(value.record_headers, 3L)
  assert_eq(value.reference_slots, 6L)
  assert_eq(value.scalar_words, 2L)
  assert_eq(value.owned_wire_bytes, 0L)
  assert_eq(value.owned_utf16_units, 0L)
}

///|
test "completed input lineage excludes a sibling output of the same completion" {
  let producer = row_owner("")
  let source_run = evaluate_sequence_components(
    registered_relation_contracts(),
    prepared_sequence(producer),
    [],
    ["values_0"],
    run_limits(),
    { remaining: 10000, max_frames: 100, },
  ).unwrap()
  let source = completed_output(source_run, Step(0)).unwrap()
  let interface = @pipeline.produced_input(
    @lower.pipeline(@lower.bound_preparation(producer)),
    Step(0),
  ).unwrap()
  let checked = @pipeline.check_with_evidence(
    input_cursor(
      (
        #|[{"values":{"schema":{"a":{"type":"number","nullable":false}},"rows":[{"a":1},{"a":0}]},"as":"independent"},{"from":"prior","select":["a"],"as":"dependent"}]
      ),
    ),
    [("prior", @pipeline.ProducedInput(interface))],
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
  ).unwrap()
  let receiver = @lower.bind_parameters(
    @lower.prepare(checked, {
      max_nodes: 100,
      max_references: 100,
      max_work: 1000,
      max_identifier_bytes: 1000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let bound = bind_completed_input(receiver, 0, producer, source).unwrap()
  let completed = evaluate_sequence_components(
    registered_relation_contracts(),
    prepared_sequence(receiver),
    [],
    ["values_0", "select_1"],
    run_limits(),
    { remaining: 10000, max_frames: 100, },
    produced=[bound],
  ).unwrap()
  let independent = completed_output(completed, Step(0)).unwrap()
  let dependent = completed_output(completed, Step(1)).unwrap()
  assert_true(physical_equal(independent.completion, dependent.completion))
  let (independent_receipt, independent_rows) = export_relation_all(independent)
  let (dependent_receipt, dependent_rows) = export_relation_all(dependent)
  assert_eq(independent_rows, dependent_rows)
  cancel_completed_relation_export_receipt(independent_receipt)
  cancel_completed_relation_export_receipt(dependent_receipt)
  assert_true(
    completed_output_has_original_input_ancestor(dependent, source, 1, 32),
  )
  assert_false(
    completed_output_has_original_input_ancestor(independent, source, 1, 32),
  )
}
