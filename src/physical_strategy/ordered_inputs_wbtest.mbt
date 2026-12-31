///|
fn data_edge(producer : Int32, consumer : Int32, input : Int32) -> DataEdge {
  {
    producer,
    target: @pipeline.Step(0),
    consumer,
    input,
    source_input: Some(input),
    operation_input: None,
  }
}

///|
fn local_input_slot(consumer : Int32, input : Int32) -> LocalInputSlot {
  { consumer, input, source_input: input, operation_input: None, }
}

///|
test "physical data edges distinguish pipeline and operation positions" {
  let pipeline = data_edge(0, 1, 0)
  let operation : DataEdge = {
    ..pipeline,
    input: 1,
    operation_input: Some((3, 1)),
  }
  assert_eq(data_edge_operation_input(pipeline), None)
  assert_eq(data_edge_operation_input(operation), Some((3, 1)))
}

///|
test "captured DAG accepts complete ordered multi-input edges" {
  assert_true(
    ordered_data_inputs_complete([0, 3].iter(), [
      data_edge(0, 1, 0),
      data_edge(0, 1, 1),
      data_edge(0, 1, 2),
    ]),
  )
}

///|
test "captured DAG preserves repeated producers at distinct positions" {
  assert_true(
    ordered_data_inputs_complete([0, 0, 3].iter(), [
      data_edge(0, 2, 0),
      data_edge(1, 2, 1),
      data_edge(0, 2, 2),
    ]),
  )
}

///|
test "captured DAG composes produced and supplied input positions" {
  assert_true(
    ordered_data_inputs_complete(
      [0, 3].iter(),
      [data_edge(0, 1, 1)],
      supplied_slots=[local_input_slot(1, 0), local_input_slot(1, 2)].iter(),
    ),
  )
  assert_false(
    ordered_data_inputs_complete(
      [0, 2].iter(),
      [data_edge(0, 1, 0)],
      supplied_slots=[local_input_slot(1, 0)].iter(),
    ),
  )
  assert_false(
    ordered_data_inputs_complete(
      [0, 1].iter(),
      [],
      supplied_slots=[local_input_slot(0, 0)].iter(),
    ),
  )
}

///|
test "captured DAG rejects missing duplicate and foreign input positions" {
  assert_false(
    ordered_data_inputs_complete([0, 3].iter(), [
      data_edge(0, 1, 0),
      data_edge(0, 1, 2),
    ]),
  )
  assert_false(
    ordered_data_inputs_complete([0, 2].iter(), [
      data_edge(0, 1, 0),
      data_edge(0, 1, 0),
    ]),
  )
  assert_false(
    ordered_data_inputs_complete([0, 2].iter(), [
      data_edge(0, 1, 0),
      data_edge(0, 1, 2),
    ]),
  )
  assert_false(
    ordered_data_inputs_complete([0, 1].iter(), [data_edge(0, 0, 0)]),
  )
  assert_false(
    ordered_data_inputs_complete([0, 1].iter(), [data_edge(0, 2, 0)]),
  )
}

///|
test "two captures consume only a complete independent acquisition prefix" {
  let inputs = [1, 1, 2]
  let edges = [data_edge(0, 2, 0), data_edge(1, 2, 1)]
  assert_true(
    ordered_data_inputs_complete(inputs.iter(), edges, captured_prefix=2),
  )
  assert_false(ordered_data_inputs_complete(inputs.iter(), edges))
  assert_false(
    ordered_data_inputs_complete(
      inputs.iter(),
      [data_edge(0, 2, 0)],
      captured_prefix=2,
    ),
  )
  assert_false(
    ordered_data_inputs_complete(
      inputs.iter(),
      [data_edge(0, 1, 0), data_edge(0, 2, 0), data_edge(1, 2, 1)],
      captured_prefix=2,
    ),
  )
  assert_false(
    ordered_data_inputs_complete(inputs.iter(), edges, captured_prefix=-1),
  )
  assert_false(
    ordered_data_inputs_complete(inputs.iter(), edges, captured_prefix=4),
  )
}

///|
test "source-free input completeness checks task zero too" {
  assert_true(
    ordered_data_inputs_complete(
      [0, 1].iter(),
      [data_edge(0, 1, 0)],
      captured_prefix=0,
    ),
  )
  assert_false(
    ordered_data_inputs_complete(
      [1, 1].iter(),
      [data_edge(0, 1, 0)],
      captured_prefix=0,
    ),
  )
}

///|
test "an ordered receipt needs its original supplying Task" {
  let output : CompletedSourcePort = {
    task: 2,
    target: @pipeline.Step(1),
    chain_index: 1,
  }
  let work = Ref(4)
  assert_true(
    ordered_source_output_stop(
      [local_input_slot(2, 0), local_input_slot(2, 1)],
      output,
      work,
    )
    is None,
  )
  assert_true(
    ordered_source_output_stop(
      [local_input_slot(1, 0), local_input_slot(2, 1)],
      output,
      work,
    )
    is Some(Residual(ImplementationUnavailable)),
  )
  assert_eq(work.val, 0)
  let exhausted = Ok(
    ordered_source_output_stop([local_input_slot(2, 0)], output, work),
  ) catch {
    issue => Err(issue)
  }
  assert_true(exhausted is Err(CarrierWorkStop))
}
