///|
test "Infer boundary preserves checked suffix coordinates without becoming Compute" {
  let source = infer_fixture_program
    .replace(
      old="\"as\":\"captured\"}],",
      new="\"as\":\"captured\"},{\"select\":[\"id\",\"outcome\",\"value\"],\"as\":\"projected\"}],",
    )
    .replace(old="\"from\":\"captured\"", new="\"from\":\"projected\"")
  assert_true(source != infer_fixture_program)
  let prepared = fixture_prepared(source~)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let owner = @publication_host.client_infer_occurrence_preparation(occurrence)
  let limits = @publication_host.client_standard_values_sequence_limits()
  assert_true(
    @lower.prepare_sequence(owner, limits)
    is Err(@lower.KernelFailure(2, @lower.MissingKernelNode)),
  )
  let sequence = @lower.prepare_sequence_with_infer_boundary(owner, 2, limits).unwrap()
  assert_true(physical_equal(@lower.sequence_owner(sequence), owner))
  assert_eq(@lower.sequence_count(sequence), 4)
  assert_true(
    @lower.sequence_step(sequence, 2) is Some(@lower.InferBoundary(2)),
  )
  assert_true(@lower.sequence_step(sequence, 3) is Some(@lower.RowStep(_)))
  assert_true(
    @lower.prepare_sequence_with_infer_boundary(owner, 1, limits)
    is Err(@lower.KernelFailure(1, @lower.MissingKernelNode)),
  )
  let writer = @encode.writer(100000, 10000, 100)
  let rejected = try {
    @lower.emit_sequence_steps(sequence, writer)
    false
  } catch {
    @encode.InvalidStructure => true
    _ => false
  }
  assert_true(rejected)
}

///|
fn checked_compute_boundary_program() -> @publication_host.PreparedClientProgram {
  let source = infer_fixture_program
    .replace(
      old="\"as\":\"captured\"}],",
      new="\"as\":\"captured\"},{\"select\":[\"id\",\"outcome\",\"value\"]},{\"select\":[\"id\",\"outcome\"],\"as\":\"projected\"}],",
    )
    .replace(
      old="\"from\":\"captured\",\"fields\":[\"id\",\"outcome\",\"value\"]",
      new="\"from\":\"projected\",\"fields\":[\"id\",\"outcome\"]",
    )
  fixture_prepared(source~)
}

///|
fn start_checked_compute_boundary(
  prepared : @publication_host.PreparedClientProgram,
  calls : Ref[Int32],
  limits : Limits,
) -> (Execution, @relation.GeneratedSequence) raise {
  let graph = @publication_host.prepared_client_graph(prepared)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let (model, unit, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let successor = @strategy.graph_stage_operation_task(graph, unit, step + 1).unwrap()
  assert_true(model != successor)
  assert_eq(
    @strategy.graph_stage_operation_task(graph, unit, step + 2),
    Some(successor),
  )
  let mut edges = 0
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if @strategy.data_edge_consumer(edge) == successor &&
      @strategy.data_edge_input_origin(edge) ==
      @relation.OperationOperand(step + 1, 0) {
      assert_eq(@strategy.data_edge_producer(edge), model)
      edges += 1
    }
  }
  assert_eq(edges, 1)
  let sequences = @input.prepare_client_local_sequences(
    prepared,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  let (model_input, in_task_suffix) = @input.select_installed_model_component(
    sequences[model],
    occurrence,
  ).unwrap()
  assert_true(in_task_suffix is None)
  let projection = sequences[successor]
  assert_eq(@relation.generated_sequence_step_count(projection), 2)
  assert_eq(
    @relation.generated_sequence_step_index_at(projection, 0),
    Some(step + 1),
  )
  assert_eq(
    @relation.generated_sequence_step_index_at(projection, 1),
    Some(step + 2),
  )
  let active = start_composed(
    occurrence,
    fixture_checked_model_plan(occurrence),
    model_input,
    fixture_checked_model_input(prepared, occurrence, limits),
    original_funded_start_provider(calls),
    limits,
  ).unwrap()
  (active, projection)
}

///|
fn finish_checked_compute_boundary(
  child : @local.ManagedProviderExecution,
) -> @relation.CompletedOutput raise {
  for _ in 0..<2000 {
    match @local.advance_managed_provider(child, 1).unwrap() {
      @local.Continue(work~, ..) => assert_true(work >= 0L && work <= 1L)
      @local.Complete(result, work~, ..) => {
        assert_true(work >= 0L && work <= 1L)
        return result
      }
      _ => abort("expected bounded successor completion")
    }
  }
  abort("bounded successor did not complete")
}

///|
test "bounded Compute suffix consumes exact Infer output without redispatch" {
  let prepared = checked_compute_boundary_program()
  let calls = Ref(0)
  let limits = standard_limits()
  let (active, projection) = start_checked_compute_boundary(
    prepared, calls, limits,
  )
  assert_true(
    @input.start_client_infer_suffix(
      projection,
      [],
      limits.input,
      limits.measurement,
    )
    is Err(@input.UnsupportedProgram),
  )
  assert_eq(calls.val, 0)
  guard fixture_finish(active) is Complete(inferred, ..) else {
    abort("expected model output")
  }
  let loan = acquire_output(active).unwrap()
  let borrowed = output(loan).unwrap()
  assert_true(physical_equal(borrowed, inferred))
  let child = @input.start_client_infer_suffix(
    projection,
    [borrowed],
    limits.input,
    limits.measurement,
  ).unwrap()
  let result = finish_checked_compute_boundary(child)
  assert_eq(@relation.completed_row_count(result), 1)
  assert_eq(@relation.completed_column_count(result), 2)
  assert_true(
    @relation.completed_cell(result, 0, 0) is Some(@relation.Text("a")),
  )
  assert_true(
    @relation.completed_cell(result, 0, 1) is Some(@relation.Text("ok")),
  )
  assert_eq(calls.val, 1)
  assert_true(!cleanup(active).unwrap())
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_true(release_output(loan))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
}

///|
test "the checked successor owns completion and cancellation after Model output" {
  for cancelled in [false, true] {
    let prepared = checked_compute_boundary_program()
    let calls = Ref(0)
    let limits = standard_limits()
    let (active, projection) = start_checked_compute_boundary(
      prepared, calls, limits,
    )
    guard fixture_finish(active) is Complete(_, ..) else {
      abort("expected the original Model Task to complete")
    }
    let loan = acquire_output(active).unwrap()
    let borrowed = output(loan).unwrap()
    let child = @input.start_client_infer_suffix(
      projection,
      [borrowed],
      limits.input,
      limits.measurement,
    ).unwrap()
    assert_true(!cleanup(active).unwrap())
    guard @local.advance_managed_provider(child, 1).unwrap()
      is @local.Continue(work~, ..) else {
      abort("the checked successor must begin bounded work before the stop")
    }
    assert_true(work > 0L && work <= 1L)
    if cancelled {
      assert_true(@local.cancel_managed_provider(child))
      assert_true(
        @local.advance_managed_provider(child, 1).unwrap() is @local.Stopped(..),
      )
    } else {
      let result = finish_checked_compute_boundary(child)
      assert_eq(@relation.completed_row_count(result), 1)
      assert_eq(@relation.completed_column_count(result), 2)
      assert_true(
        @relation.completed_cell(result, 0, 0) is Some(@relation.Text("a")),
      )
      assert_true(
        @relation.completed_cell(result, 0, 1) is Some(@relation.Text("ok")),
      )
    }
    assert_true(execution_stopped(active))
    assert_true(@local.cleanup_managed_provider(child).unwrap())
    assert_true(!cleanup(active).unwrap())
    assert_true(release_output(loan))
    assert_true(cleanup(active).unwrap())
    assert_true(cleanup(active).unwrap())
    assert_eq(calls.val, 1)
  }
}

///|
test "original Result selection refuses raw Model output and accepts its same checked suffix completion" {
  let prepared = checked_compute_boundary_program()
  let selected = @publication_host.prepare_client_result_transformation(
    prepared, 0, 10000, 1000, 64,
  ).unwrap()
  let calls = Ref(0)
  let limits = standard_limits()
  let (active, projection) = start_checked_compute_boundary(
    prepared, calls, limits,
  )
  guard fixture_finish(active) is Complete(raw, ..) else {
    abort("the original Model Task must complete")
  }
  let loan = acquire_output(active).unwrap()
  let borrowed = output(loan).unwrap()
  assert_true(physical_equal(raw, borrowed))
  assert_eq(@relation.completed_column_count(raw), 3)
  assert_true(
    @publication_host.start_client_result_transformation(
      selected,
      raw,
      publication_result_limits(),
    )
    is Err(@publication_host.Output(_)),
  )
  let child = @input.start_client_infer_suffix(
    projection,
    [borrowed],
    limits.input,
    limits.measurement,
  ).unwrap()
  let result = finish_checked_compute_boundary(child)
  assert_eq(@relation.completed_column_count(result), 2)
  let publication = @publication_host.start_client_result_transformation(
    selected,
    result,
    publication_result_limits(),
  ).unwrap()
  assert_true(publication.cancel())
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_true(!cleanup(active).unwrap())
  assert_true(release_output(loan))
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
}
