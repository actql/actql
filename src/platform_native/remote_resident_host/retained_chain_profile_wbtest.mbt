///|
let retained_chain_document : String =
  #|{"version":"actql/0.1","id":"retained-three-stage","stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},{"id":"middle","inputs":{"x":{"result":{"stage":"acquire","result":"r"}}},"steps":[{"derive":{"n":"id + 10"}},{"select":["n"],"as":"out"}],"results":{"r":{"from":"out","fields":["n"]}}},{"id":"final","inputs":{"x":{"result":{"stage":"middle","result":"r"}}},"steps":[{"derive":{"answer":"n * 2"}},{"select":["answer"],"as":"out"}],"results":{"r":{"from":"out","fields":["answer"]}}}],"results":{"answer":{"from":{"stage":"final","result":"r"}}}}

///|
test "retained projection preserves original consumer producer and control coordinates" {
  let (_, _, _, _, prepared) = resident_source_dispatch_fixture(
    document=retained_chain_document,
  )
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@host.prepared_client_checked_row_ceiling(prepared), None)
  assert_eq(@strategy.graph_task_count(graph), 3)
  assert_eq(resident_prepared_task_index(prepared, "task_2"), Some(2))
  for foreign in ["task_3", "task_-1", "task_02", "result_2"] {
    assert_eq(resident_prepared_task_index(prepared, foreign), None)
  }
  let projection = @strategy.prepare_retained_task_projection(graph, 2).unwrap()
  assert_eq(@strategy.retained_task_projection_producer(projection), 1)
  assert_eq(@strategy.retained_task_projection_consumer(projection), 2)
  let original = @strategy.checked_task_identity(
    @strategy.prepare_checked_task_reference(graph, 2, 32, 1000).unwrap(),
  )
  let projected = @strategy.checked_task_identity(
    @strategy.retained_task_projection_reference(projection, 32, 1000).unwrap(),
  )
  assert_eq(projected, original)
  assert_eq(projected.task, 2)
  assert_eq(projected.output_step, 1)
  assert_eq(projected.inputs.length(), 1)
  assert_eq(projected.inputs[0].input, 0)
  assert_eq(projected.inputs[0].producer, 1)
  assert_false(projected.inputs[0].producer_target_is_input)
  assert_eq(projected.inputs[0].producer_target_index, 1)
  assert_eq(projected.controls, [1])
  assert_eq(@strategy.graph_result_task(graph, 0), Some(2))
  assert_true(@strategy.prepare_retained_task_projection(graph, 0) is Err(_))
  assert_true(@strategy.prepare_retained_task_projection(graph, 3) is Err(_))
}

///|
test "resident source admits a checked three-stage single-input chain" {
  let (admission, request, body, binding, _) = resident_source_dispatch_fixture(
    document=retained_chain_document,
  )
  let materials = admit_materials(
    admission, request, body, binding, "2026-10-06T00:00:00.000Z",
  ).unwrap()
  assert_true(
    resident_source_dispatch_role(materials, request)
    is Ok(InternalSourceProducer),
  )
}

///|
let retained_fanout_document : String = retained_chain_document
  .replace(
    old="\"stage\":\"middle\",\"result\":\"r\"",
    new="\"stage\":\"acquire\",\"result\":\"r\"",
  )
  .replace(old="\"n * 2\"", new="\"id * 2\"")

///|
test "resident retained input admits the original branch only when its predecessors are supplied" {
  let (admission, request, body, binding, prepared) = resident_source_dispatch_fixture(
    document=retained_fanout_document,
  )
  assert_eq(
    @strategy.graph_task_count(@host.prepared_client_graph(prepared)),
    3,
  )
  let branch = resident_retained_task_selection(prepared, 1).unwrap().projection
  assert_eq(@strategy.retained_task_projection_producer(branch), 0)
  assert_eq(@strategy.retained_task_projection_consumer(branch), 1)
  // The second branch also has a control dependency on task 1, which the
  // Source output alone cannot establish.
  assert_true(resident_retained_task_selection(prepared, 2) is None)
  let materials = admit_materials(
    admission, request, body, binding, "2026-10-06T00:00:00.000Z",
  ).unwrap()
  assert_true(
    resident_source_dispatch_role(materials, request)
    is Ok(InternalSourceProducer),
  )
}

///|
let retained_two_sources_chain_document : String = retained_chain_document.replace(
  old="\"stages\":[",
  new=(
    #|"stages":[{"id":"unrelated","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id < 2","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},
  ),
)

///|
test "resident retained input keeps the exact Source ancestor in a multi-Source Run" {
  let (admission, _, _, _, prepared) = resident_source_dispatch_fixture(
    document=retained_two_sources_chain_document,
  )
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 2)
  let first_compute = resident_retained_task_selection(prepared, 2).unwrap()
  let final_compute = resident_retained_task_selection(prepared, 3).unwrap()
  assert_eq(
    @strategy.retained_task_projection_producer(first_compute.projection),
    1,
  )
  assert_eq(
    @strategy.retained_task_projection_producer(final_compute.projection),
    2,
  )
  for selection in [first_compute, final_compute] {
    assert_eq(selection.source.stage, 1)
    assert_eq(selection.source.source_index, 0)
    assert_true(
      resident_retained_source_matches(selection, admission.source.unwrap()),
    )
    assert_false(
      resident_retained_source_matches(
        selection,
        ("connector://crm/main/foreign#v", selection.source.source_contract_cid),
      ),
    )
  }
}

///|
test "resident publication picks the selected task's original result across branches" {
  let document = retained_fanout_document.replace(
    old="\"answer\":{\"from\":{\"stage\":\"final\",\"result\":\"r\"}}",
    new="\"a_right\":{\"from\":{\"stage\":\"final\",\"result\":\"r\"}},\"z_left\":{\"from\":{\"stage\":\"middle\",\"result\":\"r\"}}",
  )
  let (_, _, _, _, prepared) = resident_source_dispatch_fixture(document~)
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_result_task(graph, 0), Some(2))
  assert_eq(@strategy.graph_result_task(graph, 1), Some(1))
  let program = @host.prepared_client_identity(prepared).program_definition_cid
  let definition = name => {
    @publication.result_definition_cid(
      @publication.prepare_result_definition(program, name).unwrap(),
    )
  }
  assert_eq(resident_single_task_result_definition(prepared, 0).unwrap(), None)
  assert_eq(
    resident_single_task_result_definition(prepared, 1).unwrap(),
    Some(definition("z_left")),
  )
  assert_eq(
    resident_single_task_result_definition(prepared, 2).unwrap(),
    Some(definition("a_right")),
  )
}

///|
test "placed File admits the exact decoder alongside the receiver engine before start" {
  let decoder = @output.native_remote_standard_transfer_source_capacity(
    @output.native_remote_placed_file_decoder_limits(101, 1201),
  ).unwrap()
  let engine = 67108864L
  let ledger : @resources.LedgerLimits = {
    planning_work: 1000,
    attempts: 2,
    holdings: 2,
    transfer_bytes: 4096L,
    retained_bytes: decoder.retained_bytes,
    execution_bytes: engine + decoder.execution_bytes + 1L,
  }
  assert_true(resident_retained_engine_fits(ledger, engine, decoder))
  assert_false(
    resident_retained_engine_fits(
      { ..ledger, execution_bytes: ledger.execution_bytes - 1L, },
      engine,
      decoder,
    ),
  )
  assert_false(
    resident_retained_engine_fits(
      { ..ledger, retained_bytes: ledger.retained_bytes - 1L, },
      engine,
      decoder,
    ),
  )
}

///|
test "placed File lends the admitted row ceiling to the original consumer Filter" {
  let (admission, request, wire, _, separately_prepared) = resident_source_dispatch_fixture()
  let prepared = rebuild_materials(admission, request, wire).unwrap().prepared
  let task = resident_prepared_task_index(prepared, "task_1").unwrap()
  let projection = resident_retained_task_selection(prepared, task).unwrap().projection
  let contracts = resident_effect_installed_contracts()
  let sequences = (program, rows) => {
    @local.prepare_client_local_sequences(
      program,
      contracts,
      resident_effect_source_values,
      Some(resident_effect_source_fragment),
      None,
      retained_input_rows=rows,
    )
  }
  let original = sequences(prepared, None).unwrap()
  let rows = Array::makei(101, index => {
    "{\"id\":" + (10 + index / 17).to_string() + "}"
  })
  let bytes = 2 + rows.join(",").length()
  assert_eq(bytes, 1011)
  let budget = @remote.prepare_remote_dispatch_budget(16777216L, 134217728L).unwrap()
  let limits = @output.native_remote_retained_compute_limits(
    @host.prepared_client_checked_row_ceiling(prepared),
    rows.length(),
    budget,
  ).unwrap()
  assert_true(limits.accepts_input(bytes.to_int64(), bytes.to_int64()))
  let maximum = limits.compute.capacity.max_rows
  assert_eq(maximum, 101)
  let placed = sequences(prepared, Some((projection, maximum))).unwrap()
  assert_true(
    sequences(separately_prepared, Some((projection, maximum))) is None,
  )
  let producer = @strategy.retained_task_projection_producer(projection)
  let producer_owner = @execution.generated_sequence_owner(original[producer])
  let consumer_owner = @execution.generated_sequence_owner(original[task])
  assert_true(
    physical_equal(
      producer_owner,
      @execution.generated_sequence_owner(placed[producer]),
    ),
  )
  assert_true(
    physical_equal(
      consumer_owner,
      @execution.generated_sequence_owner(placed[task]),
    ),
  )
  assert_eq(
    @execution.generated_sequence_logical_work_limit(placed[task], 0),
    @execution.generated_sequence_logical_work_limit(original[task], 0),
  )

  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 10,
    max_work: 100000,
  }
  let execution : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: maximum,
      metadata_entries: 10000,
      retained_entries: 10000,
      operation_entries: 10000,
      input_values: values,
      output_values: values,
    },
    max_work: 100000,
    max_frames: 100,
  }
  let received = @execution.prepare_admitted_output(
    producer_owner,
    Step(1),
    maximum,
    limits.decoder.values,
  ).unwrap()
  for row in rows {
    @execution.append_admitted_output_wire(received, row, limits.decoder.wire).unwrap()
  }
  let received_rows = @execution.finish_admitted_output(received).unwrap()
  let port = @execution.prepare_trusted_output_port(
    @execution.generated_completion_preparation(placed[producer]),
    Step(1),
    100,
    10000,
    evidence => {
      if physical_equal(evidence, received_rows) {
        Some(evidence)
      } else {
        None
      }
    },
  ).unwrap()
  let produced = @execution.complete_trusted_output(port, received_rows).unwrap()
  let input = @execution.prepare_producer_read(
    consumer_owner,
    @execution.bind_completed_input(consumer_owner, 0, producer_owner, produced).unwrap(),
    100,
    10000,
  ).unwrap()
  assert_true(
    @execution.execute_fixed_producer_input(
      @execution.select_generated_sequence_step(original[task], 0).unwrap(),
      input,
      execution,
    )
    is Err(Rows(_, LogicalRows(InputRowLimit))),
  )
  let result = @execution.completed_output(
    @execution.execute_fixed_producer_input(
      @execution.select_generated_sequence_step(placed[task], 0).unwrap(),
      input,
      execution,
    ).unwrap(),
    Step(0),
  ).unwrap()
  assert_eq(@execution.completed_row_count(result), maximum)
  for index, row in rows {
    assert_eq(
      @execution.completed_output_row_wire(result, index, 100, 20, 4).unwrap(),
      row,
    )
  }
}
