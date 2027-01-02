///|
fn serialized_infer_fixture_program(
  trailing_projection~ : Bool = false,
) -> @publication_host.PreparedClientProgram {
  // Independently sealed Node crypto vector, not a product-derived oracle.
  let task =
    #|{"authored_model_selector":"fixture-risk-model","connector_id":"models/fixture","contract_cid":"sha256:836444f3888092768af981447509670f2efc05bc047bf2665a951603c93b160d","data_handling":{"accepted_classifications":["public","internal"],"allowed_regions":["fixture-region"],"contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","retention":"none","training_use":"forbidden"},"generation_config":{"max_output_tokens":32,"seed_requested":-7,"temperature":0,"top_p":1},"input_contract":{"additional_properties":false,"fields":{"document":{"media_type":"application/x-ndjson","nullable":false,"type":"content_ref"}},"nullable":false,"type":"object"},"input_schema_cid":"sha256:60859537e680a59e68650f78be73ce2c818e3f3f2e37460568c8a54877c03d7a","max_items":2,"output_contract":{"additional_properties":false,"fields":{"reason":{"nullable":true,"type":"string"},"risk":{"nullable":false,"type":"string"}},"nullable":false,"type":"object"},"output_schema_cid":"sha256:d67003c78c0eb8b7ab0499bbed57bc8d5895c43ed0b3ce27755b656a65fd49f3","prompt_template_cid":"sha256:d0ff84aab70965d97df8303954e5ab59e9b554de3251ca53f55da56577eedde2","retrieval_policy":"none","schema":"actql.model_task/0.1","streaming":false,"task_id":"model-task:risk-score.v1","task_kind":"structured_generate","tool_policy":"none","version":"1"}
  let old_task = infer_fixture_environment
  .split("\"model_task_contracts\":[")
  .to_array()[1]
  .split("],\"schema_snapshots\":")
  .to_array()[0].to_owned()
  let environment = infer_fixture_environment
    .replace(
      old="\"model_task_contracts\":[" + old_task + "]",
      new="\"model_task_contracts\":[" + task + "]",
    )
    .replace(
      old="\"max_model_request_bytes_per_item\":1000",
      new="\"max_model_request_bytes_per_item\":4096",
    )
  let source =
    #|{"version":"actql/0.1","id":"generated-content-model","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2},{"id":1}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":2,"max_bytes":18}},"as":"attachment"},{"assert_rows":{"unique_by":["name"]},"as":"unique"},{"infer":{"contract":"model-task:risk-score.v1","key":"name","input":{"document":{"field":"content"}}},"as":"inferred"}],"results":{"answer":{"from":"inferred","fields":["name","outcome","value"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let source = if trailing_projection {
    source
    .replace(
      old="\"as\":\"inferred\"}],",
      new="\"as\":\"inferred\"},{\"select\":[\"name\",\"outcome\",\"value\"],\"as\":\"projected\"}],",
    )
    .replace(old="\"from\":\"inferred\"", new="\"from\":\"projected\"")
  } else {
    source
  }
  fixture_prepared(source~, environment_wire=environment)
}

///|
test "intermediate Content issues at its checked Task without a public root" {
  let prepared = serialized_infer_fixture_program()
  let policy = @publication_host.admit_source_free_result_policy_body(
    "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563", "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
    10000, 1000, 20,
  ).unwrap()
  let sequence = @publication_host.client_standard_values_sequence_limits()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    abort("expected one checked Content occurrence")
  }
  assert_true(task > 0)
  assert_eq(step, 1)
  assert_true(
    @publication_host.issue_prepared_client_serialization_plan_component(
      prepared, 0, step, policy, 2, 18, 3, sequence, 100000, 10000, 100,
    )
    is Err(_),
  )
  assert_true(
    @publication_host.issue_prepared_client_serialization_plan_graph(
      prepared, task, step, policy, 2, 18, 3, sequence, 100000, 10000, 100,
    )
    is Err(_),
  )
  let content = @publication_host.issue_prepared_client_serialization_plan_component(
    prepared, task, step, policy, 2, 18, 3, sequence, 100000, 10000, 100,
  ).unwrap()
  assert_eq(
    @publication_host.client_serialization_plan_graph_coordinates(content),
    (task, step),
  )
  let wire = @publication_host.client_serialization_plan_graph_wire(content)
  let component = @canonical.from_json(@json.parse(wire), 10000, 100, 100000)
  assert_true(
    @canonical.object_field(component, "root_refs")
    is Some(@canonical.Array(roots)) &&
    @canonical.array_values(roots).is_empty(),
  )
  assert_true(!wire.contains("REL.serialize"))
}

///|
fn serialized_infer_fixture_output(
  prepared : @publication_host.PreparedClientProgram,
) -> (
  @relation.CompletedOutput,
  @publication.GeneratedContentReference,
  Ref[Bool],
) raise {
  let limits = standard_limits()
  let graph = @publication_host.prepared_client_graph(prepared)
  let serialization_step = 1
  let serialization_task = @strategy.graph_stage_operation_task(
    graph, 0, serialization_step,
  ).unwrap()
  let barrier = @publication_host.prepare_client_serialization(
    prepared,
    serialization_task,
    serialization_step,
    max_work=3,
  ).unwrap()
  let (producer_task, producer_step) = @publication_host.client_serialization_relation_producer(
    graph, serialization_task, barrier,
  ).unwrap()
  let sequences = @input.prepare_client_local_sequences(
    prepared,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
    None,
    None,
    task_count=Some(producer_task + 1),
  ).unwrap()
  let sequence = sequences[producer_task]
  assert_eq(
    @relation.generated_sequence_step_index_at(sequence, 0),
    Some(producer_step),
  )
  let active = @relation.start_bounded_values(
    @bounded.control(),
    sequence,
    2,
    limits.output_values,
    limits.output_values,
    100000,
    100,
    1000,
    10000,
  ).unwrap()
  let mut source = None
  for _ in 0..<10000 {
    match @relation.advance_bounded_values(active, 1).unwrap() {
      BoundedValuesContinue(..) => ()
      BoundedValuesComplete(output, ..) => {
        source = Some(output)
        break
      }
      _ => abort("actual generated input failed")
    }
  }
  let encoder = @publication_host.start_client_serialization_encoder(
    barrier,
    max_rows=2,
    max_bytes=18,
    max_value_nodes=100,
    max_value_depth=10,
    max_frames=20,
  ).unwrap()
  let input = @publication_host.bind_client_serialization_input_read(
    barrier,
    @relation.prepare_serialization_input_read(barrier, source.unwrap()).unwrap(),
    encoder,
    None,
  ).unwrap()
  let bytes = StringBuilder()
  for phase in 0..<3 {
    if phase > 0 {
      @publication_host.start_client_serialization_input_row(input, phase - 1).unwrap()
    }
    for _ in 0..<10000 {
      match @publication.advance_content_bytes(encoder, 1) {
        ContentBytesContinue(piece, ..) => bytes.write_string(piece)
        ContentBytesReady(piece, ..) => {
          bytes.write_string(piece)
          break
        }
        _ => abort("actual serializer failed")
      }
    }
  }
  assert_eq(bytes.to_string(), "{\"id\":2}\n{\"id\":1}\n")
  let completion = @publication.finish_content_bytes(encoder).unwrap()
  assert_eq(
    completion.content_cid,
    "sha256:982974408fc3063d258439d976049c7f4863d98bedfe933132af17b3636ffd60",
  )
  let reference_limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let candidate = @publication.prepare_generated_content_reference(
    encoder,
    {
      content_store_id: "fixture",
      content_store_cid: "sha256:" + "1".repeat(64),
      workspace_scope_cid: "sha256:" + "2".repeat(64),
      storage_scope: "workspace",
      retention_class: "fixture",
      expires_at: None,
      availability_evidence_cid: "sha256:" + "3".repeat(64),
      effective_data_policy_cid: "sha256:" + "4".repeat(64),
      data_classification: "internal",
      issuer_contract_cid: "sha256:" + "5".repeat(64),
      capture_authority_cid: "sha256:" + "6".repeat(64),
    },
    reference_limits,
  ).unwrap()
  let live = Ref(true)
  let issuer = @admitted.bind_reference_issuer(
    (_, wire) => {
      live.val &&
      wire == @publication.generated_content_reference_wire(candidate)
    },
    _ => live.val,
  )
  let content = @publication.issue_generated_content_reference(
    candidate, issuer, reference_limits,
  ).unwrap()
  let output = @publication_host.complete_client_serialization_output(
    input,
    candidate,
    content,
    () => live.val,
    limits.output_values,
    1000,
  ).unwrap()
  // The generation owns finished bytes independently of the input rows.
  assert_true(@relation.cleanup_bounded_values(active).unwrap())
  assert_true(@relation.completed_output_available(output))
  (output, candidate, live)
}

///|
// The checked Relation Task borrows the existing Content output. Its
// completion is the ordinary Model receiving input and remains with the
// predecessor until the mapper returns its borrow.
fn content_fixture_predecessor_inputs(
  occurrence : @publication_host.ClientInferOccurrence,
  content : @relation.CompletedOutput,
  limits : Limits,
) -> Array[@local.ManagedProviderInput] {
  let owner = @publication_host.client_infer_occurrence_preparation(occurrence)
  let (_, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let bound = @relation.bind_completed_operation_input(
    owner,
    step - 1,
    0,
    owner,
    content,
  ).unwrap()
  let read = @relation.prepare_producer_read(
    owner,
    bound,
    limits.input.rows.metadata_entries,
    limits.measurement.max_bytes,
  ).unwrap()
  [@local.managed_provider_relation_input(read)]
}

///|
fn content_fixture_model_input(
  prepared : @publication_host.PreparedClientProgram,
  output : @relation.CompletedOutput,
  segment : @relation.GeneratedSequence,
  limits : Limits,
) -> (
  @input.ClientInferInputExecution,
  @local.ManagedProviderExecution,
  @local.ManagedProviderInput,
) {
  let (occurrence, boundary) = original_composed_test_input(prepared)
  let (producer, completed) = fixture_complete_checked_relation(
    segment,
    content_fixture_predecessor_inputs(occurrence, output, limits),
    limits,
  )
  let input = fixture_model_input_from_output(occurrence, completed, limits)
  let active = @input.start_client_composed_infer_input(
    occurrence,
    boundary,
    [input],
    limits.input,
    limits.measurement,
    limits.mapping,
  ).unwrap()
  (active, producer, input)
}

///|
test "actual serialized Content reaches checked Infer mapping without replaying the producer" {
  for quantum in [1, 7] {
    let prepared = serialized_infer_fixture_program()
    let (output, candidate, live) = serialized_infer_fixture_output(prepared)
    let limits = standard_limits()
    assert_true(
      @input.prepare_client_infer_prefix(
        prepared,
        0,
        3,
        infer_fixture_installed_contracts(),
        infer_fixture_values,
      )
      is None,
    )
    let segment = @relation.prepare_serialization_consumer_segment(
      output,
      2,
      @publication_host.client_standard_values_sequence_limits(),
      100000,
      10000,
    ).unwrap()
    for terminal in [0, 1, 3, 4] {
      assert_true(
        @relation.prepare_serialization_consumer_segment(
          output,
          terminal,
          @publication_host.client_standard_values_sequence_limits(),
          100000,
          10000,
        )
        is None,
      )
    }
    assert_eq(@relation.generated_sequence_step_count(segment), 1)
    assert_eq(@relation.generated_sequence_step_index_at(segment, 0), Some(2))
    assert_true(
      @lower.sequence_step(@relation.generated_prepared_sequence(segment), 1)
      is Some(@lower.CompletedProducerBoundary(1)),
    )
    // The selected suffix cannot be run through the full-sequence entry.
    assert_true(
      @relation.execute_generated_sequence(segment, [], limits.input) is Err(_),
    )
    let (active, producer, _) = content_fixture_model_input(
      prepared, output, segment, limits,
    )
    let mut rows = None
    for _ in 0..<10000 {
      match @input.advance_client_infer_input(active, quantum).unwrap() {
        Continue(..) => ()
        Complete(value, ..) => {
          rows = Some(value)
          break
        }
        _ => abort("serialized input suffix failed")
      }
    }
    let rows = rows.unwrap()
    assert_eq(@relation.prepared_infer_rows_count(rows), 1)
    guard @relation.prepared_infer_rows_value(rows, 0, 0).unwrap().value
      is @admitted.Reference(reference) else {
      abort("original typed Content lost")
    }
    guard @relation.completed_cell(output, 0, 0)
      is Some(@relation.Captured(original)) &&
      original is @admitted.Reference(original_reference) else {
      abort("original completion must expose the issued opaque Ref")
    }
    assert_true(physical_equal(reference, original_reference))
    assert_eq(
      @admitted.reference_identity_cid(reference),
      @publication.generated_content_reference_identity(candidate),
    )
    assert_eq(
      @admitted.reference_wire(reference),
      @publication.generated_content_reference_wire(candidate),
    )
    let completion = @input.client_infer_completion_preparation(active, rows).unwrap()
    assert_true(@relation.infer_completion_matches_rows(completion, rows))
    assert_eq(@relation.completion_preparation_terminal_step(completion), 3)
    let consumer = @relation.acquire_prepared_infer_rows(rows).unwrap()
    assert_true(@input.cleanup_client_infer_input(active) is Ok(false))
    assert_true(@relation.completed_output_available(output))
    assert_true(@relation.release_prepared_infer_rows_use(consumer))
    assert_true(@input.cleanup_client_infer_input(active) is Ok(true))
    assert_true(@input.cleanup_client_infer_input(active) is Ok(true))
    assert_true(@local.cleanup_managed_provider(producer).unwrap())
    assert_true(@relation.completed_output_available(output))
    live.val = false
    assert_false(@relation.completed_output_available(output))
  }
}

///|
test "serialized Infer completion uses its selected prefix before a later checked projection" {
  let prepared = serialized_infer_fixture_program(trailing_projection=true)
  let (output, _, live) = serialized_infer_fixture_output(prepared)
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let limits = standard_limits()
  let segment = @relation.prepare_serialization_consumer_segment(
    output,
    2,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
  ).unwrap()
  assert_eq(@relation.generated_sequence_step_count(segment), 1)
  assert_eq(@relation.generated_sequence_step_index_at(segment, 0), Some(2))
  let owner = @publication_host.client_infer_occurrence_preparation(occurrence)
  let semantic = @lower.prepare_sequence_with_infer_boundary(
    owner,
    3,
    @publication_host.client_standard_values_sequence_limits(),
    serialization=Some(1),
  ).unwrap()
  let contracts = @relation.admit_relation_registry(
    @canonical.from_json(
      @json.parse(infer_fixture_registry),
      10000,
      100,
      100000,
    ),
    @canonical.from_json(@json.parse(infer_fixture_values), 10000, 100, 100000),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let whole = @relation.prepare_generated_sequence(
    contracts,
    semantic,
    [],
    [
      @lower.node_id(
        @lower.node_at(@lower.bound_preparation(owner), 2).unwrap(),
      ),
    ],
    100000,
    10000,
  ).unwrap()
  let selected = @relation.select_generated_sequence_range(whole, 2, 2).unwrap()
  assert_true(@lower.sequence_count(semantic) > 3)
  let (active, producer, _) = content_fixture_model_input(
    prepared, output, segment, limits,
  )
  let mut rows = None
  for _ in 0..<10000 {
    match @input.advance_client_infer_input(active, 7).unwrap() {
      Continue(..) => ()
      Complete(value, ..) => {
        rows = Some(value)
        break
      }
      _ => abort("original serialized prefix did not complete")
    }
  }
  let rows = rows.unwrap()
  let completion = @relation.prepare_infer_completion(selected, rows, 3).unwrap()
  assert_true(@relation.infer_completion_matches_rows(completion, rows))
  assert_eq(@relation.completion_preparation_terminal_step(completion), 3)
  assert_true(
    @relation.prepare_infer_completion(
      @relation.select_generated_sequence_range(whole, 1, 1).unwrap(),
      rows,
      3,
    )
    is None,
  )
  assert_true(@input.cleanup_client_infer_input(active).unwrap())
  assert_true(@local.cleanup_managed_provider(producer).unwrap())
  assert_true(@relation.prepare_infer_completion(selected, rows, 3) is None)
  assert_true(@relation.completed_output_available(output))
  live.val = false
  assert_false(@relation.completed_output_available(output))
}

///|
test "completed Infer mapping rejects equal foreign owners and keeps borrowed cleanup separate" {
  let prepared = fixture_prepared()
  let (producer, _, _, _) = call_identity_fixture(prepared)
  let live = Ref(true)
  let output = @relation.restrict_completed_output(
    @input.client_infer_completed_input(producer).unwrap(),
    () => live.val,
  )
  let (occurrence, prefix) = original_composed_test_input(prepared)
  let (foreign, other_prefix) = original_composed_test_input(fixture_prepared())
  let limits = standard_limits()
  let inputs = [fixture_model_input_from_output(occurrence, output, limits)]
  let start = (candidate, sequence) => {
    @input.start_client_composed_infer_input(
      candidate,
      sequence,
      inputs,
      limits.input,
      limits.measurement,
      limits.mapping,
    )
  }
  assert_true(start(foreign, other_prefix) is Err(Mapping(ForeignInput)))
  let active = start(occurrence, prefix).unwrap()
  assert_true(@input.cleanup_client_infer_input(active) is Ok(false))
  assert_true(@input.cancel_client_infer_input(active))
  assert_true(
    @input.advance_client_infer_input(active, 1).unwrap() is Stopped(..),
  )
  assert_true(@input.cleanup_client_infer_input(active) is Ok(true))
  assert_true(@relation.completed_output_available(output))
  assert_true(@input.cleanup_client_infer_input(producer) is Ok(true))
  assert_true(@input.client_infer_completed_input(producer) is None)
  // Logical cleanup and a borrowed representation's physical lifetime are
  // separate facts. Narrow that original lifetime through its installed fence.
  live.val = false
  assert_false(@relation.completed_output_available(output))
  assert_true(start(occurrence, prefix) is Err(Mapping(InputUnavailable)))
}

///|
test "checked Content predecessor refuses foreign reads and revocation after positive work" {
  let prepared = serialized_infer_fixture_program()
  let (output, _, live) = serialized_infer_fixture_output(prepared)
  let (occurrence, _) = original_composed_test_input(prepared)
  let (foreign, foreign_boundary) = original_composed_test_input(
    serialized_infer_fixture_program(),
  )
  let limits = standard_limits()
  let segment = @relation.prepare_serialization_consumer_segment(
    output,
    2,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
  ).unwrap()
  let (active, producer, input) = content_fixture_model_input(
    prepared, output, segment, limits,
  )
  assert_true(
    @input.start_client_composed_infer_input(
      foreign,
      foreign_boundary,
      [input],
      limits.input,
      limits.measurement,
      limits.mapping,
    )
    is Err(Mapping(ForeignInput)),
  )
  assert_true(@input.cancel_client_infer_input(active))
  assert_true(
    @input.advance_client_infer_input(active, 1).unwrap() is Stopped(..),
  )
  assert_true(@input.cleanup_client_infer_input(active).unwrap())
  assert_true(@local.cleanup_managed_provider(producer).unwrap())

  let pending = fixture_start_checked_relation(
    segment,
    content_fixture_predecessor_inputs(occurrence, output, limits),
    limits,
  )
  assert_true(
    @local.advance_managed_provider(pending, 1).unwrap() is @local.Continue(..),
  )
  assert_true(@local.managed_provider_cumulative_work(pending).unwrap() > 0L)
  live.val = false
  let mut refused = false
  for _ in 0..<10000 {
    match @local.advance_managed_provider(pending, 1) {
      Ok(@local.Continue(..)) => ()
      Ok(@local.Failed(_, ..)) | Err(_) => {
        refused = true
        break
      }
      _ => abort("revoked original Content cannot complete its checked Task")
    }
  }
  assert_true(refused)
  assert_true(@local.cleanup_managed_provider(pending).unwrap())
  assert_true(@local.cleanup_managed_provider(pending).unwrap())
  assert_true(
    @relation.prepare_serialization_consumer_segment(
      output,
      2,
      @publication_host.client_standard_values_sequence_limits(),
      100000,
      10000,
    )
    is None,
  )
}

///|
test "serialized Infer cancellation and mapping exhaustion preserve generation custody" {
  for cancel in [true, false] {
    let prepared = serialized_infer_fixture_program()
    let (output, _, live) = serialized_infer_fixture_output(prepared)
    let limits = standard_limits()
    let segment = @relation.prepare_serialization_consumer_segment(
      output,
      2,
      @publication_host.client_standard_values_sequence_limits(),
      100000,
      10000,
    ).unwrap()
    let mapper = if cancel {
      limits.mapping
    } else {
      { ..limits.mapping, max_work: 0, }
    }
    let (active, producer, _) = content_fixture_model_input(
      prepared,
      output,
      segment,
      { ..limits, mapping: mapper, },
    )
    assert_true(@local.managed_provider_cumulative_work(producer).unwrap() > 0L)
    assert_true(@input.cleanup_client_infer_input(active) is Ok(false))
    if cancel {
      assert_true(
        @input.advance_client_infer_input(active, 1).unwrap() is Continue(..),
      )
      assert_true(@input.cancel_client_infer_input(active))
    }
    let mut ended = false
    for _ in 0..<10000 {
      match @input.advance_client_infer_input(active, 1).unwrap() {
        Continue(..) => ()
        Stopped(..) if cancel => {
          ended = true
          break
        }
        Failed(Mapping(WorkLimit), ..) if !cancel => {
          ended = true
          break
        }
        _ =>
          abort(
            "no Model input completion after cancellation or exhausted mapping",
          )
      }
    }
    assert_true(ended)
    assert_true(@input.cleanup_client_infer_input(active) is Ok(true))
    assert_true(@input.cleanup_client_infer_input(active) is Ok(true))
    assert_true(@local.cleanup_managed_provider(producer).unwrap())
    assert_true(@relation.completed_output_available(output))
    assert_true(live.val)
    live.val = false
    assert_false(@relation.completed_output_available(output))
  }
}
