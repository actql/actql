///|
fn serialization_preparation_test_program(
  detour~ : Bool = false,
  empty~ : Bool = false,
  ordered~ : Bool = false,
  projected~ : Bool = false,
  consumer~ : Bool = false,
  content_text? : String,
) -> PreparedClientProgram raise {
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"content-preparation","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2},{"id":1}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let document = if detour {
    document.replace(
      old="{\"serialize\":",
      new="{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":9}]},\"as\":\"other\"},{\"from\":\"seed\",\"serialize\":",
    )
  } else {
    document
  }
  let document = if empty {
    document.replace(old="[{\"id\":2},{\"id\":1}]", new="[]")
  } else {
    document
  }
  let document = if ordered {
    document.replace(
      old="\"preserve_order\":true",
      new="\"order_by\":[{\"id\":\"asc\"}]",
    )
  } else {
    document
  }
  let document = if projected {
    document.replace(
      old="[\"name\",\"content\",\"media_type\",\"size_bytes\",\"row_count\"]",
      new="[\"name\",\"content\"]",
    )
  } else {
    document
  }
  let document = if consumer {
    document
    .replace(
      old="\"as\":\"attachment\"}],\"results\"",
      new="\"as\":\"attachment\"},{\"select\":[\"name\",\"content\"],\"as\":\"consumer\"}],\"results\"",
    )
    .replace(old="\"from\":\"attachment\"", new="\"from\":\"consumer\"")
    .replace(
      old="[\"name\",\"content\",\"media_type\",\"size_bytes\",\"row_count\"]",
      new="[\"name\",\"content\"]",
    )
  } else {
    document
  }
  let document = match content_text {
    None => document
    Some(text) => {
      let row = "{\"id\":" + Json::string(text).stringify() + "}"
      document
      .replace(old="\"type\":\"number\"", new="\"type\":\"string\"")
      .replace(old="[{\"id\":2},{\"id\":1}]", new="[" + row + "," + row + "]")
      .replace(old="\"max_bytes\":128", new="\"max_bytes\":32768")
    }
  }
  match
    prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(Check(diagnostic)) =>
      match @checked.diagnostic_cause(diagnostic) {
        Units(issue) => raise issue
        issue => raise issue
      }
    Err(Graph(_)) => fail("Graph preparation failure")
    Err(_) => fail("unexpected preparation failure")
  }
}

///|
fn serialization_fixture_occurrence(
  owner : PreparedClientProgram,
) -> (Int32, Int32) raise {
  guard prepared_client_serialization_occurrences(owner) is [(task, step)] else {
    fail("expected one checked Serialization occurrence")
  }
  (task, step)
}

///|
fn serialization_fixture_barrier(
  owner : PreparedClientProgram,
) -> @lower.PreparedSerialization raise {
  let (task, step) = serialization_fixture_occurrence(owner)
  match prepare_client_serialization(owner, task, step, max_work=3) {
    Ok(barrier) => barrier
    Err(_) => fail("checked Serialization fixture rejected its occurrence")
  }
}

///|
async test "Serialize the same way into one reused bounded byte buffer" {
  for
    (text_size, max_bytes, buffer_bytes) in [
      (100, 512, 512),
      (9000, 32768, 16384),
    ] {
    let text = "x".repeat(text_size) + "é"
    let owner = serialization_preparation_test_program(content_text=text)
    let barrier = serialization_fixture_barrier(owner)
    let (active, output) = serialization_completed_test_input(
      barrier,
      text_bytes=32768,
      quantum=32,
    )
    let encoder = start_client_serialization_encoder(
      barrier,
      max_rows=2,
      max_bytes~,
      max_value_nodes=100,
      max_value_depth=10,
      max_frames=20,
    ).unwrap()
    let input = bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, output).unwrap(),
      encoder,
      None,
    ).unwrap()
    let received : Array[Byte] = []
    let chunks : Array[Int32] = []
    let mut backing : Bytes? = None
    let mut same_buffer = true
    let (result, work) = write_client_serialization_input(
      input,
      100000,
      () => false,
      piece => {
        match backing {
          None => backing = Some(piece.data())
          Some(first) =>
            same_buffer = same_buffer && physical_equal(first, piece.data())
        }
        chunks.push(piece.length())
        for byte in piece {
          received.push(byte)
        }
        (Ok(()) : Result[Unit, Unit])
      },
    )
    guard result is Ok(complete) else { fail("Common Content writing failed") }
    let expected = @utf8.encode(("{\"id\":\"" + text + "\"}\n").repeat(2))
    assert_eq(Bytes::from_array(received[:]), expected)
    assert_eq((complete.row_count, complete.size_bytes), (2, expected.length()))
    assert_eq(complete.content_cid, "sha256:" + @sha.hex(expected))
    assert_true(work > 0 && same_buffer)
    assert_eq(backing.unwrap().length(), buffer_bytes)
    assert_eq(chunks.length(), if text_size == 100 { 1 } else { 2 })
    assert_true(@execution.cleanup_bounded_values(active).unwrap())
  }
}

///|
test "Serialize task boundary retains original kernels without claiming generation completion" {
  let owner = serialization_preparation_test_program(consumer=true)
  let barrier = serialization_fixture_barrier(owner)
  let original = @lower.serialization_owner(barrier)
  let limits = run_materials_limits().sequence
  let sequence = @lower.prepare_sequence_with_serialization_boundary(
    original, 1, limits,
  ).unwrap()
  assert_true(physical_equal(@lower.sequence_owner(sequence), original))
  assert_eq(@lower.sequence_count(sequence), 3)
  assert_true(@lower.sequence_step(sequence, 0) is Some(@lower.ValuesStep(_)))
  assert_true(
    @lower.sequence_step(sequence, 1) is Some(@lower.SerializationBoundary(1)),
  )
  assert_true(@lower.sequence_step(sequence, 2) is Some(@lower.RowStep(_)))
  assert_true(@lower.sequence_serialization_input_kernel(sequence, 1) is None)
  assert_true(
    @lower.prepare_fragment_pipeline(sequence, 1, {
      max_roots: 100,
      max_pointer_bytes: 10000,
      max_work: 100000,
    })
    is Err(@lower.NotExpressionKernel),
  )
  let writer = @encode.writer(10000, 1000, 100)
  let emitted = try {
    @lower.emit_sequence_node(sequence, 1, writer)
    true
  } catch {
    _ => false
  }
  assert_false(emitted)
  let registry = @execution.admit_relation_registry(
    parse_plan_identity_value(
      compiler_registered_body_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let terminal = @lower.node_at(@lower.bound_preparation(original), 2).unwrap()
  let generated = @execution.prepare_generated_sequence(
    registry,
    sequence,
    [],
    [@lower.node_id(terminal)],
    100000,
    10000,
  ).unwrap()
  let values : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  let execution : @execution.SequenceExecutionLimits = {
    rows: {
      max_rows: 2,
      metadata_entries: 1000,
      retained_entries: 1000,
      operation_entries: 1000,
      input_values: values,
      output_values: values,
    },
    max_work: 100000,
    max_frames: 100,
  }
  assert_true(
    @execution.execute_generated_sequence(generated, [], execution) is Err(_),
  )
  assert_true(
    @local.local_bounded_relation_provider(
      execution,
      { max_work: 100000, max_bytes: 10000, max_nodes: 1000, max_depth: 100, },
      generated,
    )
    is None,
  )
  // Selection metadata cannot replace real generation or admit pure execution.
  assert_true(
    @lower.prepare_sequence(original, limits)
    is Err(@lower.KernelFailure(1, @lower.MissingKernelNode)),
  )
  for step in [-1, 0, 2, 3] {
    assert_true(
      @lower.prepare_sequence_with_serialization_boundary(
        original, step, limits,
      )
      is Err(_),
    )
  }
  assert_true(
    @lower.prepare_sequence_with_serialization_boundary(original, 1, {
      ..limits,
      max_steps: 2,
    })
    is Err(@lower.SequenceLimit),
  )
}

///|
test "Serialize consumer lowering keeps generation outside pure Compute" {
  let owner = serialization_preparation_test_program(consumer=true)
  let barrier = serialization_fixture_barrier(owner)
  let original = @lower.serialization_owner(barrier)
  let limits = run_materials_limits().sequence
  let sequence = @lower.prepare_serialization_consumer_sequence(
    original, 1, 2, limits,
  ).unwrap()
  assert_eq(@lower.sequence_count(sequence), 3)
  assert_true(
    @lower.sequence_step(sequence, 0)
    is Some(@lower.CompletedProducerBoundary(0)),
  )
  assert_true(
    @lower.sequence_step(sequence, 1)
    is Some(@lower.CompletedProducerBoundary(1)),
  )
  assert_true(@lower.sequence_step(sequence, 2) is Some(@lower.RowStep(_)))
  // Preparing a suffix must not make whole-sequence execution admissible.
  assert_true(
    @lower.prepare_sequence(original, limits)
    is Err(@lower.KernelFailure(1, @lower.MissingKernelNode)),
  )
  for (producer, terminal) in [(0, 2), (1, 1), (1, 3), (-1, 2)] {
    assert_true(
      @lower.prepare_serialization_consumer_sequence(
        original, producer, terminal, limits,
      )
      is Err(_),
    )
  }
}

///|
test "Serialize whole input rejects partial completion skipped and repeated rows" {
  for quantum in [1, 7, 64] {
    let owner = serialization_preparation_test_program()
    let barrier = serialization_fixture_barrier(owner)
    let (active, output) = serialization_completed_test_input(barrier)
    let encoder = start_client_serialization_encoder(
      barrier,
      max_rows=2,
      max_bytes=18,
      max_value_nodes=100,
      max_value_depth=10,
      max_frames=20,
    ).unwrap()
    let input = bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, output).unwrap(),
      encoder,
      None,
    ).unwrap()
    assert_eq(client_serialization_input_rows(input), 2)
    assert_true(
      bind_client_serialization_input_read(
        barrier,
        @execution.prepare_serialization_input_read(barrier, output).unwrap(),
        encoder,
        None,
      )
      is Err(Encoding(ContentBusy)),
    )
    assert_eq(serialization_test_drain(encoder), "")
    assert_true(
      @publication.finish_content_bytes(encoder) is Err(ContentIncompleteInput),
    )
    assert_true(
      start_client_serialization_input_row(input, 1) is Err(InvalidRow),
    )
    start_client_serialization_input_row(input, 0).unwrap()
    assert_true(
      start_client_serialization_input_row(input, 0)
      is Err(Encoding(ContentBusy)),
    )
    let bytes = StringBuilder()
    let mut work = 0
    for row in 0..<2 {
      if row == 1 {
        assert_true(
          @publication.finish_content_bytes(encoder)
          is Err(ContentIncompleteInput),
        )
        assert_true(
          start_client_serialization_input_row(input, 0) is Err(InvalidRow),
        )
        start_client_serialization_input_row(input, 1).unwrap()
      }
      for _ in 0..<10000 {
        match @publication.advance_content_bytes(encoder, quantum) {
          ContentBytesContinue(piece, work=used) => {
            bytes.write_string(piece)
            work += used
          }
          ContentBytesReady(piece, work=used) => {
            bytes.write_string(piece)
            work += used
            break
          }
          ContentBytesFailed(_, ..) => fail("whole input generation failed")
        }
      }
    }
    assert_true(work > 0)
    assert_eq(bytes.to_string(), "{\"id\":2}\n{\"id\":1}\n")
    let complete = @publication.finish_content_bytes(encoder).unwrap()
    assert_eq((complete.row_count, complete.size_bytes), (2, 18))
    assert_eq(
      complete.content_cid,
      "sha256:982974408fc3063d258439d976049c7f4863d98bedfe933132af17b3636ffd60",
    )
    assert_true(@execution.completed_output_available(output))
    assert_true(@execution.cleanup_bounded_values(active).unwrap())
  }
}

///|
test "Serialize whole input binds typed empty completion and its lifetime" {
  let owner = serialization_preparation_test_program(empty=true)
  let barrier = serialization_fixture_barrier(owner)
  let (active, output) = serialization_completed_test_input(barrier)
  for revoke_after_header in [false, true] {
    let live = Ref(true)
    let borrow = @execution.restrict_completed_output(output, () => live.val)
    let encoder = start_client_serialization_encoder(
      barrier,
      max_rows=0,
      max_bytes=0,
      max_value_nodes=100,
      max_value_depth=10,
      max_frames=20,
    ).unwrap()
    let input = bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, borrow).unwrap(),
      encoder,
      None,
    ).unwrap()
    assert_eq(client_serialization_input_rows(input), 0)
    assert_true(
      start_client_serialization_input_row(input, 0) is Err(InvalidRow),
    )
    if revoke_after_header {
      assert_eq(serialization_test_drain(encoder), "")
    }
    live.val = false
    if revoke_after_header {
      assert_true(
        @publication.finish_content_bytes(encoder)
        is Err(ContentInputUnavailableIssue),
      )
    } else {
      assert_true(
        @publication.advance_content_bytes(encoder, 1)
        is ContentBytesFailed(ContentInputUnavailableIssue, work=0),
      )
    }
    assert_true(
      @publication.finish_content_bytes(encoder)
      is Err(ContentInputUnavailableIssue),
    )
    assert_true(@execution.completed_output_available(output))
  }
  let encoder = start_client_serialization_encoder(
    barrier,
    max_rows=0,
    max_bytes=0,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  ignore(
    bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, output).unwrap(),
      encoder,
      None,
    ).unwrap(),
  )
  assert_eq(serialization_test_drain(encoder), "")
  let complete = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq((complete.row_count, complete.size_bytes), (0, 0))
  assert_eq(
    complete.content_cid,
    "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_true(@execution.cleanup_bounded_values(active).unwrap())
}

///|
test "Serialize whole input rejects foreign completion ceilings and unrealized sort" {
  let owner = serialization_preparation_test_program()
  let barrier = serialization_fixture_barrier(owner)
  let (active, output) = serialization_completed_test_input(barrier)
  let encoder = start_client_serialization_encoder(
    barrier,
    max_rows=1,
    max_bytes=128,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  assert_true(
    bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, output).unwrap(),
      encoder,
      None,
    )
    is Err(Encoding(ContentRowLimit)),
  )
  let other = serialization_fixture_barrier(
    serialization_preparation_test_program(),
  )
  assert_true(
    @execution.prepare_serialization_input_read(other, output)
    is Err(ForeignInput),
  )
  let ordered = serialization_fixture_barrier(
    serialization_preparation_test_program(ordered=true),
  )
  let (ordered_active, ordered_output) = serialization_completed_test_input(
    ordered,
  )
  assert_true(
    @execution.prepare_serialization_input_read(ordered, ordered_output)
    is Err(InputOrderUnfulfilled),
  )
  let (other_active, other_output) = serialization_completed_test_input(barrier)
  let receiver = @lower.serialization_owner(barrier)
  let producer = @execution.prepare_producer_read(
    receiver,
    @execution.bind_completed_operation_input(receiver, 1, 0, receiver, output).unwrap(),
    100,
    10000,
  ).unwrap()
  let encoder = start_client_serialization_encoder(
    barrier,
    max_rows=2,
    max_bytes=128,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  assert_true(
    bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, other_output).unwrap(),
      encoder,
      Some(producer),
    )
    is Err(ForeignInput),
  )
  assert_true(
    bind_client_serialization_input_read(
      barrier,
      @execution.prepare_serialization_input_read(barrier, output).unwrap(),
      encoder,
      Some(producer),
    )
    is Ok(_),
  )
  @publication.cancel_content_byte_encoder(encoder)
  assert_true(@execution.cleanup_bounded_values(other_active).unwrap())
  assert_true(@execution.cleanup_bounded_values(ordered_active).unwrap())
  assert_true(@execution.cleanup_bounded_values(active).unwrap())
}

///|
test "Serialize Program keeps the exact checked task input without pure Compute encoding" {
  let owner = serialization_preparation_test_program()
  let (task, step) = serialization_fixture_occurrence(owner)
  assert_eq(step, 1)
  let barrier = serialization_fixture_barrier(owner)
  assert_true(
    physical_equal(
      @lower.serialization_owner(barrier),
      @strategy.graph_task_owner(owner.graph, task).unwrap(),
    ),
  )
  assert_eq(@lower.serialization_author_guards(barrier), (Some(2L), Some(128L)))
  assert_eq(
    @pipeline.serialization_order_input(@lower.serialization_order(barrier)),
    Step(0),
  )
  assert_eq(prepared_client_result_count(owner), 1)
  assert_eq(prepared_client_result_name(owner, 0), Some("file"))
  let missing = @strategy.graph_task_count(owner.graph)
  assert_true(
    prepare_client_serialization(owner, missing, step, max_work=3)
    is Err(MissingTask),
  )
  let end = @strategy.graph_task_interval(owner.graph, task).unwrap().end
  assert_true(
    prepare_client_serialization(owner, task, end, max_work=3)
    is Err(OutsideTask),
  )
  let producer = @strategy.graph_stage_operation_task(owner.graph, 0, 0).unwrap()
  assert_true(
    prepare_client_serialization(owner, producer, 0, max_work=3)
    is Err(Barrier({ kind: NotSerialization, .. })),
  )
  assert_true(
    @lower.prepare_sequence(
      @lower.serialization_owner(barrier),
      run_materials_limits().sequence,
    )
    is Err(KernelFailure(1, MissingKernelNode)),
  )
}

///|
test "Serialize prefix follows the bound input instead of the previous step" {
  let owner = serialization_preparation_test_program(detour=true)
  let (task, step) = serialization_fixture_occurrence(owner)
  assert_eq(step, 2)
  let barrier = serialization_fixture_barrier(owner)
  assert_eq(
    @pipeline.serialization_order_input(@lower.serialization_order(barrier)),
    Step(0),
  )
  let limits = { ..run_materials_limits().sequence, max_steps: 2, }
  let fragment = issue_prepared_client_serialization_prefix_fragment(
    owner, task, step, 3, limits, 100000, 10000, 100,
  ).unwrap()
  assert_eq(
    fragment.node_id,
    "task_" + task.to_string() + "_before_serialize_2",
  )
  let input = @lower.node_at(
    @lower.bound_preparation(@lower.serialization_owner(barrier)),
    0,
  ).unwrap()
  assert_eq(fragment.output_port, @lower.node_id(input))
  assert_eq(fragment.output_carrier, "relation")
  assert_true(!fragment.wire.contains("Content.serialize"))
  // The output is the earlier input but all preceding authored work stays in
  // the fragment. No liveness pruning can suppress failure or its work charge.
  assert_true(fragment.wire.contains("values_1"))
  assert_true(
    issue_prepared_client_serialization_prefix_fragment(
      owner,
      task,
      step,
      3,
      { ..limits, max_steps: 1, },
      100000,
      10000,
      100,
    )
    is Err(Fragment(Pipeline(Sequence(SequenceLimit)))),
  )
  assert_true(
    issue_prepared_client_serialization_prefix_fragment(
      owner, task, step, 2, limits, 100000, 10000, 100,
    )
    is Err(Preparation(Barrier({ kind: BudgetExceeded, .. }))),
  )
  assert_true(
    issue_prepared_client_serialization_prefix_fragment(
      owner, task, step, 3, limits, 0, 10000, 100,
    )
    is Err(Fragment(InvalidLimits)),
  )
}

///|
test "Serialize selects a preceding Model only when its checked input comes from that Model" {
  let (_, environment) = client_infer_prefix_test_environment()
  let document =
    #|{"version":"actql/0.1","id":"content-input-lineage","stages":[
    #|  {"id":"offer","inputs":{},"steps":[{"as":"offered","values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"offered"}]}}],"results":{"rows":{"from":"offered","fields":["id"]}}},
    #|  {"id":"publish","inputs":{"previous":{"result":{"stage":"offer","result":"rows"}}},"steps":[
    #|    {"as":"seed","values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"a","text":"first"}]}},
    #|    {"as":"unique","from":"seed","assert_rows":{"unique_by":["id"]}},
    #|    {"as":"inferred","from":"unique","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}}},
    #|    {"as":"projected","from":"chosen_input","select":["id"]},
    #|    {"as":"ordered_key","from":"projected","assert_rows":{"unique_by":["id"]}},
    #|    {"as":"attachment","from":"ordered_key","serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":1,"max_bytes":512}}}
    #|  ],"results":{model_publication"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}
    #|],"results":{"answer":{"from":{"stage":"publish","result":"answer"}}}}
  for
    (input, original_target) in [
      ("inferred", @pipeline.Step(2)),
      ("unique", @pipeline.Step(1)),
      ("previous", @pipeline.Input(0)),
    ] {
    // The separately published Model still consumes its original assertion
    // when the Content input comes solely from the imported Result.
    let model_publication = if input == "previous" {
      (
        #|"model_answer":{"from":"inferred","fields":["id","outcome"]},
      )
    } else {
      ""
    }
    let prepared = match
      prepare_effect_free_client_program(
        document
        .replace(old="chosen_input", new=input)
        .replace(old="model_publication", new=model_publication),
        Json,
        environment,
        None,
        client_standard_program_preparation_limits(),
      ) {
      Ok(value) => value
      Err(Check(diagnostic)) =>
        match @checked.diagnostic_cause(diagnostic) {
          Closure(UnresolvedOperation(site)) =>
            fail("\{input}: unresolved operation at \{site.stage}/\{site.step}")
          issue => raise issue
        }
      Err(Graph(issue)) => fail("\{input}: \{@debug.to_string(issue)}")
      Err(_) => fail("\{input}: fixture preparation refused")
    }
    guard prepared_client_serialization_occurrences(prepared) is [(task, step)] else {
      fail("\{input}: expected one original Content occurrence")
    }
    let graph = prepared.graph
    assert_eq(@strategy.graph_task_unit_index(graph, task), Some(1))
    assert_eq(step, 5)
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    assert_eq((interval.unit, interval.first, interval.end), (1, 5, 6))
    let owner = @lower.bound_preparation(
      @strategy.graph_task_owner(graph, task).unwrap(),
    )
    assert_true(
      @lower.payload(@lower.node_at(owner, 2).unwrap()) is @lower.Infer(_),
    )
    let projected = @lower.node_at(owner, 3).unwrap()
    assert_eq(@lower.node_input_target(projected, 0), Some(original_target))
  }
}

///|
fn serialization_completed_test_input(
  barrier : @lower.PreparedSerialization,
  text_bytes~ : Int32 = 10000,
  quantum~ : Int32 = 1,
) -> (@execution.BoundedValuesExecution, @execution.CompletedOutput) raise {
  let registry = @execution.admit_relation_registry(
    parse_plan_identity_value(
      compiler_registered_body_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    parse_plan_identity_value(
      compiler_registered_values_wire(),
      100000,
      10000,
      100,
    ).unwrap(),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let owner = @lower.serialization_owner(barrier)
  let sequence = @lower.prepare_sequence_prefix(
    owner,
    0,
    run_materials_limits().sequence,
  ).unwrap()
  let node = @lower.node_at(@lower.bound_preparation(owner), 0).unwrap()
  let generated = @execution.prepare_generated_sequence(
    registry,
    sequence,
    [],
    [@lower.node_id(node)],
    100000,
    10000,
  ).unwrap()
  let values : @execution.ValueLimits = {
    max_nodes: 1000,
    max_text_bytes: text_bytes,
    max_depth: 100,
    max_work: 100000,
  }
  // The synchronous full-Stage driver deliberately requires complete wiring.
  // Use the installed bounded operation owner for this checked prefix instead
  // of weakening that driver's full-sequence invariant.
  let active = @execution.start_bounded_values(
    @bounded.control(),
    generated,
    2,
    values,
    values,
    100000,
    100,
    1000,
    10000,
  ).unwrap()
  for _ in 0..<10000 {
    match @execution.advance_bounded_values(active, quantum).unwrap() {
      BoundedValuesContinue(..) => ()
      BoundedValuesComplete(output, ..) => return (active, output)
      _ => fail("bounded Compute prefix did not complete")
    }
  }
  fail("bounded Compute prefix exceeded the fixture poll ceiling")
}

///|
fn serialization_test_drain(
  encoder : @publication.ContentByteEncoder,
) -> String raise {
  let output = StringBuilder()
  for _ in 0..<10000 {
    match @publication.advance_content_bytes(encoder, 1) {
      ContentBytesContinue(piece, ..) => output.write_string(piece)
      ContentBytesReady(piece, ..) => {
        output.write_string(piece)
        return output.to_string()
      }
      ContentBytesFailed(_, ..) => fail("unexpected content generation failure")
    }
  }
  fail("bounded serialization fixture did not finish")
}

///|
test "Serialize encoder uses finite Host ceilings without relaxing author guards" {
  let owner = serialization_preparation_test_program()
  let barrier = serialization_fixture_barrier(owner)
  let (active, input) = serialization_completed_test_input(barrier)
  let encoder = start_client_serialization_encoder(
    barrier,
    max_rows=1,
    max_bytes=128,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  let read = @execution.prepare_serialization_input_read(barrier, input).unwrap()
  assert_true(
    bind_client_serialization_input_read(barrier, read, encoder, None)
    is Err(Encoding(ContentRowLimit)),
  )
  assert_eq(@publication.content_byte_completed_rows(encoder), 0)
  let author_limited = start_client_serialization_encoder(
    barrier,
    max_rows=100,
    max_bytes=10000,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  let input_rows = bind_client_serialization_input_read(
    barrier,
    read,
    author_limited,
    None,
  ).unwrap()
  assert_eq(serialization_test_drain(author_limited), "")
  for row in 0..<2 {
    start_client_serialization_input_row(input_rows, row).unwrap()
    ignore(serialization_test_drain(author_limited))
  }
  assert_eq(
    @publication.finish_content_bytes(author_limited).unwrap().row_count,
    2,
  )
  assert_true(@execution.completed_output_available(input))
  assert_true(@execution.cleanup_bounded_values(active).unwrap())
  assert_true(!@execution.bounded_values_cleanup_pending(active))
}

///|
test "Serialize borrows the exact executed prefix into the common byte encoder" {
  let owner = serialization_preparation_test_program(detour=true)
  let barrier = serialization_fixture_barrier(owner)
  let (active, input) = serialization_completed_test_input(barrier)
  let profile = @pipeline.serialization_profile(
    @lower.serialization_checked(barrier),
  )
  let encoder = @publication.start_content_byte_encoder(
    profile,
    max_rows=2,
    max_bytes=18,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  let read = @execution.prepare_serialization_input_read(barrier, input).unwrap()
  let input_rows = bind_client_serialization_input_read(
    barrier,
    read,
    encoder,
    None,
  ).unwrap()
  assert_eq(serialization_test_drain(encoder), "")
  let output = StringBuilder()
  for row in 0..<2 {
    start_client_serialization_input_row(input_rows, row).unwrap()
    output.write_string(serialization_test_drain(encoder))
  }
  assert_eq(output.to_string(), "{\"id\":2}\n{\"id\":1}\n")
  let completion = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq((completion.size_bytes, completion.row_count), (18, 2))
  // Independent SHA-256 of the literal UTF-8 vector, not encoder output.
  assert_eq(
    completion.content_cid,
    "sha256:982974408fc3063d258439d976049c7f4863d98bedfe933132af17b3636ffd60",
  )
  assert_true(@execution.completed_output_available(input))
  let other = serialization_fixture_barrier(
    serialization_preparation_test_program(detour=true),
  )
  assert_true(
    bind_client_serialization_input_read(other, read, encoder, None)
    is Err(ForeignInput),
  )
  assert_true(
    start_client_serialization_input_row(input_rows, 2) is Err(InvalidRow),
  )
  let live = Ref(true)
  let restricted = @execution.restrict_completed_output(input, () => live.val)
  let encoder = @publication.start_content_byte_encoder(
    profile,
    max_rows=2,
    max_bytes=18,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  let restricted_read = @execution.prepare_serialization_input_read(
    barrier, restricted,
  ).unwrap()
  let input_rows = bind_client_serialization_input_read(
    barrier,
    restricted_read,
    encoder,
    None,
  ).unwrap()
  ignore(serialization_test_drain(encoder))
  start_client_serialization_input_row(input_rows, 0).unwrap()
  ignore(@publication.advance_content_bytes(encoder, 1))
  live.val = false
  assert_true(
    @publication.advance_content_bytes(encoder, 1)
    is ContentBytesFailed(ContentInputUnavailableIssue, work=0),
  )
  assert_true(
    @publication.finish_content_bytes(encoder)
    is Err(ContentInputUnavailableIssue),
  )
  assert_true(@execution.completed_output_available(input))
  assert_true(@execution.cleanup_bounded_values(active).unwrap())
  assert_true(!@execution.bounded_values_cleanup_pending(active))
}
