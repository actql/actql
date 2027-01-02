///|
test "Local component keeps composed INFER work deltas and output custody" {
  let source = infer_fixture_program
    .replace(
      old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
      new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"b\",\"text\":\"second\"}]",
    )
    .replace(
      old="\"as\":\"captured\"}],",
      new="\"as\":\"captured\"},{\"select\":[\"id\",\"outcome\"],\"as\":\"projected\"}],",
    )
    .replace(
      old="\"from\":\"captured\",\"fields\":[\"id\",\"outcome\",\"value\"]",
      new="\"from\":\"projected\",\"fields\":[\"id\",\"outcome\"]",
    )
  let prepared = fixture_prepared(source~)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  let (model_task, unit, model_step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let select_step = model_step + 1
  let select_task = @strategy.graph_stage_operation_task(
    graph, unit, select_step,
  ).unwrap()
  assert_true(model_task != select_task)
  assert_eq(
    @strategy.graph_task_target(graph, model_task),
    Some(@pipeline.Step(model_step)),
  )
  assert_eq(
    @strategy.graph_task_target(graph, select_task),
    Some(@pipeline.Step(select_step)),
  )
  let mut edges = 0
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if @strategy.data_edge_consumer(edge) == select_task &&
      @strategy.data_edge_input_origin(edge) ==
      @relation.OperationOperand(select_step, 0) {
      assert_eq(@strategy.data_edge_producer(edge), model_task)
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
  let (model_sequence, suffix) = @input.select_installed_model_component(
    sequences[model_task],
    occurrence,
  ).unwrap()
  assert_true(suffix is None)
  let projection = sequences[select_task]
  assert_eq(
    @relation.generated_sequence_step_index_at(projection, 0),
    Some(select_step),
  )
  let limits = standard_limits()
  let inputs = fixture_checked_model_input(prepared, occurrence, limits)
  let calls = Ref(0)
  let provider = @model.install_model_provider("models/fixture", _ => {
    calls.val += 1
    Ok({
      value: @admitted.object_value([
        ("reason", @admitted.null_value()),
        ("risk", @admitted.text_value("high", 100).unwrap()),
      ]).unwrap(),
      provider_model: "fixture",
      provider_request_id: calls.val.to_string(),
      input_tokens: 1L,
      output_tokens: 2L,
      observed_at: "2026-10-03T00:00:00.000Z",
    })
  }).unwrap()
  let active = start_composed(
    occurrence,
    fixture_checked_model_plan(occurrence),
    model_sequence,
    inputs,
    provider,
    limits,
  ).unwrap()
  let issues : Ref[Issue?] = Ref(None)
  let project = issue => {
    issues.val = Some(issue)
    @connector.ComputeUnsupported
  }
  let observed = Ref(false)
  let entered = Ref(0)
  let returned = Ref(0)
  let child = local_component(
    active,
    project,
    original_step=Some(
      (
        original => {
          if !physical_equal(original, active) || observed.val {
            return Err(@connector.ComputeUnsupported)
          }
          entered.val += 1
          observed.val = true
          Ok(())
        },
        (original, advanced) => {
          if !physical_equal(original, active) || !observed.val || !advanced {
            return Err(@connector.ComputeUnsupported)
          }
          returned.val += 1
          observed.val = false
          Ok(())
        },
      ),
    ),
  ).unwrap()
  assert_eq(active.entry_work, 0L)
  assert_true(local_component(active, project) is Err(InvalidAdvance))
  assert_true(advance_root(active, 1) is Err(InvalidAdvance))
  assert_true(!@local.cleanup_managed_provider(child).unwrap())
  let mut completed_model = None
  let mut charged = 0L
  for _ in 0..<5000 {
    let poll = @local.advance_managed_provider(child, 1).unwrap()
    match poll {
      @local.Continue(progress~, work~) => {
        assert_true(work >= 0L && work <= 1L)
        assert_eq(progress, work)
        charged += work
      }
      @local.Complete(value, progress~, work~) => {
        assert_true(work >= 0L && work <= 1L)
        assert_eq(progress, work)
        charged += work
        completed_model = Some(value)
        break
      }
      _ =>
        abort(
          "composed INFER must complete through the existing Local component",
        )
    }
  }
  assert_eq(charged, active.work)
  assert_true(charged > 1L)
  assert_eq(calls.val, 2)
  assert_true(issues.val is None)
  assert_true(entered.val > 1)
  assert_eq(entered.val, returned.val)
  assert_false(observed.val)
  let held = acquire_output(active).unwrap()
  let original_output = output(held).unwrap()
  assert_true(physical_equal(original_output, completed_model.unwrap()))
  assert_eq(@relation.completed_row_count(original_output), 2)
  assert_true(!@local.cleanup_managed_provider(child).unwrap())
  let successor = @input.start_client_infer_suffix(
    projection,
    [original_output],
    limits.input,
    limits.measurement,
  ).unwrap()
  let mut completed_projection = None
  for _ in 0..<5000 {
    match @local.advance_managed_provider(successor, 1).unwrap() {
      @local.Continue(work~, ..) => assert_true(work >= 0L && work <= 1L)
      @local.Complete(value, work~, ..) => {
        assert_true(work >= 0L && work <= 1L)
        completed_projection = Some(value)
        break
      }
      _ =>
        abort(
          "the checked successor must complete from the borrowed Model output",
        )
    }
  }
  let result = completed_projection.unwrap()
  assert_eq(@relation.completed_row_count(result), 2)
  assert_eq(@relation.completed_column_count(result), 2)
  assert_eq(@relation.completed_column_name(result, 0), Some("id"))
  assert_eq(@relation.completed_column_name(result, 1), Some("outcome"))
  assert_true(
    @relation.completed_cell(result, 0, 0) is Some(@relation.Text("a")),
  )
  assert_true(
    @relation.completed_cell(result, 1, 0) is Some(@relation.Text("b")),
  )
  assert_true(
    @relation.completed_cell(result, 0, 1) is Some(@relation.Text("ok")),
  )
  assert_true(
    @relation.completed_cell(result, 1, 1) is Some(@relation.Text("ok")),
  )
  assert_true(@local.cleanup_managed_provider(successor).unwrap())
  assert_true(!@local.cleanup_managed_provider(child).unwrap())
  assert_true(release_output(held))
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "Local component refuses an already advanced original instead of resetting its work history" {
  let calls = Ref(0)
  let active = fixture_start(fixture_prepared(), () => calls.val += 1)
  assert_eq(active.entry_work, 0L)
  for _ in 0..<1000 {
    guard advance_root(active, 1).unwrap() is Continue(..) else {
      abort("the actual input must make progress before Model dispatch")
    }
    if active.work > active.entry_work {
      break
    }
  }
  assert_true(active.phase is Input)
  let before = active.work
  assert_true(before > 0L)
  assert_eq(calls.val, 0)
  assert_true(
    local_component(active, _ => @connector.ComputeUnsupported)
    is Err(InvalidAdvance),
  )
  assert_eq(active.work, before)
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(fixture_finish(active, initial_work=active.work) is Stopped(..))
  assert_true(cleanup(active).unwrap())
  assert_eq(active.work, before)
  assert_eq(calls.val, 0)
}

///|
test "Local component cancellation before its first poll adds no work or Model call" {
  let calls = Ref(0)
  let active = fixture_start(fixture_prepared(), () => calls.val += 1)
  let child = local_component(active, _ => @connector.ComputeUnsupported).unwrap()
  let before = active.work
  assert_true(@local.cancel_managed_provider(child))
  guard @local.advance_managed_provider(child, 1).unwrap()
    is @local.Stopped(progress~, work~) else {
    abort("the original cancelled component must stop on its first poll")
  }
  assert_eq(progress, 0L)
  assert_eq(work, 0L)
  assert_eq(active.work, before)
  assert_eq(@local.managed_provider_cumulative_work(child).unwrap(), 0L)
  assert_eq(calls.val, 0)
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_eq(active.work, before)
  assert_eq(calls.val, 0)
}

///|
test "Local component original step refuses before Core progress and does not gate cancellation" {
  let calls = Ref(0)
  let active = fixture_start(fixture_prepared(), () => calls.val += 1)
  let attempted = Ref(0)
  let child = local_component(
    active,
    _ => @connector.ComputeUnsupported,
    original_step=Some(
      (
        _ => {
          attempted.val += 1
          Err(@connector.ComputeUnsupported)
        },
        (_, _) => abort("an unentered original observation must not return"),
      ),
    ),
  ).unwrap()
  let work = active.work
  assert_true(
    @local.advance_managed_provider(child, 1)
    is Err(@connector.ComputeUnsupported),
  )
  assert_eq(active.work, work)
  assert_eq(attempted.val, 1)
  assert_true(@local.cancel_managed_provider(child))
  assert_true(
    @local.advance_managed_provider(child, 1) is Ok(@local.Stopped(..)),
  )
  assert_eq(attempted.val, 1)
  assert_eq(calls.val, 0)
  assert_true(@local.cleanup_managed_provider(child).unwrap())
}

///|
test "failed assertion component retains stopped evidence until Host cleanup" {
  let source = infer_fixture_program.replace(
    old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
    new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"a\",\"text\":\"second\"}]",
  )
  let prepared = fixture_prepared(source~)
  let (occurrence, sequence) = original_composed_test_input(prepared)
  let limits = standard_limits()
  let predecessor = fixture_model_predecessor_sequence(prepared, occurrence)
  let assertion = fixture_start_checked_relation(predecessor, [], limits)
  assert_false(@local.cleanup_managed_provider(assertion).unwrap())
  let mut refused = false
  for _ in 0..<5000 {
    match @local.advance_managed_provider(assertion, 1).unwrap() {
      @local.Continue(..) => ()
      @local.Failed(
        @connector.Execution(
          @relation.SequenceRunIssue::Rows(
            _,
            @relation.AssertionDuplicate(0, 1),
          ),
        ),
        ..
      ) => {
        refused = true
        break
      }
      _ => abort("the checked predecessor must reject the duplicate input")
    }
  }
  assert_true(refused)
  assert_true(@local.managed_provider_stopped(assertion))
  let calls = Ref(0)
  assert_true(
    start_composed(
      occurrence,
      fixture_checked_model_plan(occurrence),
      sequence,
      [],
      original_funded_start_provider(calls),
      limits,
    )
    is Err(Input(@input.UnsupportedProgram)),
  )
  assert_true(@local.cleanup_managed_provider(assertion).unwrap())
  assert_eq(calls.val, 0)

  // A stopped Model has its own Host return gate. Use a valid predecessor
  // and refuse the Model's item cap before the provider can enter.
  let source = infer_fixture_program.replace(
    old="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"}]",
    new="\"rows\":[{\"id\":\"a\",\"text\":\"hello\"},{\"id\":\"b\",\"text\":\"second\"}]",
  )
  let active = fixture_start(fixture_prepared(source~), () => calls.val += 1, limits={
    ..limits,
    model: { ..limits.model, max_items: 1, },
  })
  let issue : Ref[Issue?] = Ref(None)
  let released = Ref(false)
  let child = local_component(
    active,
    failure => {
      issue.val = Some(failure)
      @connector.ComputeUnsupported
    },
    allow_cleanup=_ => released.val,
  ).unwrap()
  for _ in 0..<5000 {
    match @local.advance_managed_provider(child, 1).unwrap() {
      @local.Continue(..) => ()
      @local.Failed(_, ..) => break
      _ => abort("the Model item limit must refuse before dispatch")
    }
  }
  assert_true(issue.val is Some(Model(@model.ItemLimit)))
  assert_eq(calls.val, 0)
  assert_true(execution_stopped(active))
  assert_true(!@local.cleanup_managed_provider(child).unwrap())
  assert_eq(stopped_attempt_count(active), Some(0))
  assert_true(cleanup(active).unwrap())
  released.val = true
  assert_true(@local.cleanup_managed_provider(child).unwrap())
  assert_eq(calls.val, 0)
}
