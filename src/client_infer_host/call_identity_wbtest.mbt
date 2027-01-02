///|
fn call_identity_fixture(
  prepared : @publication_host.PreparedClientProgram,
) -> (
  @input.ClientInferInputExecution,
  @relation.PreparedInferRows,
  @publication_host.ClientInferCallScope,
  String,
) raise {
  call_identity_fixture_with_plan(prepared, call_identity_plan(prepared))
}

///|
fn call_identity_fixture_with_plan(
  prepared : @publication_host.PreparedClientProgram,
  plan : @publication_host.ClientInferPlanGraph,
) -> (
  @input.ClientInferInputExecution,
  @relation.PreparedInferRows,
  @publication_host.ClientInferCallScope,
  String,
) raise {
  let limits = standard_limits()
  let (occurrence, prefix) = original_composed_test_input(prepared)
  let completed = fixture_completed_model_predecessor(
    prepared, occurrence, limits,
  )
  let input = @input.start_client_composed_infer_input(
    occurrence,
    prefix,
    [fixture_model_input_from_output(occurrence, completed, limits)],
    limits.input,
    limits.measurement,
    limits.mapping,
  ).unwrap()
  let mut rows = None
  for _ in 0..<2000 {
    match @input.advance_client_infer_input(input, 1).unwrap() {
      @input.Complete(value, ..) => {
        rows = Some(value)
        break
      }
      @input.Continue(_) => ()
      _ => abort("ordinary Program prefix failed")
    }
  }
  let rows = rows.unwrap()
  assert_true(
    physical_equal(
      @input.client_infer_completed_input(input).unwrap(),
      completed,
    ),
  )
  // The receipt comes from the actual bounded prefix, not manually created
  // completion state, and identity traversal shares its advance quantum.
  let wire : @relation.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 20,
  }
  let stream = @relation.start_completed_relation_identity_scan(
    completed,
    10,
    limits.output_values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    10000,
    10000,
  ).unwrap()
  while !@relation.advance_completed_relation_identity_scan(stream, 1).unwrap().0 {
    ()
  }
  let receipt = @relation.finish_completed_relation_identity_scan(stream).unwrap()
  let scope = @publication_host.issue_client_infer_occurrence_call_scope(
    occurrence, plan, completed, receipt, 100000, 10000, 100,
  ).unwrap()
  let foreign = @publication_host.prepared_client_composed_infer_occurrence(
    fixture_prepared(),
  ).unwrap()
  assert_true(
    @publication_host.issue_client_infer_occurrence_call_scope(
      foreign, plan, completed, receipt, 100000, 10000, 100,
    )
    is Err(@publication_host.ForeignOwner),
  )
  (
    input,
    rows,
    scope,
    @publication_host.client_infer_plan_graph_request_cid(plan),
  )
}

///|
// Run the predecessor selected by the actual checked operation edge. The
// fixture has one source-free predecessor and retains its genuine completion.
fn fixture_completed_model_predecessor(
  prepared : @publication_host.PreparedClientProgram,
  occurrence : @publication_host.ClientInferOccurrence,
  limits : Limits,
) -> @relation.CompletedOutput {
  let sequence = fixture_model_predecessor_sequence(prepared, occurrence)
  fixture_complete_checked_relation(sequence, [], limits).1
}

///|
fn fixture_model_predecessor_sequence(
  prepared : @publication_host.PreparedClientProgram,
  occurrence : @publication_host.ClientInferOccurrence,
) -> @relation.GeneratedSequence {
  let graph = @publication_host.prepared_client_graph(prepared)
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let mut producer = None
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if @strategy.data_edge_consumer(edge) == task &&
      @strategy.data_edge_input_origin(edge) ==
      @relation.OperationOperand(step, 0) {
      guard producer is None else {
        abort("one original input of the fixture Model")
      }
      producer = Some(
        (@strategy.data_edge_producer(edge), @strategy.data_edge_target(edge)),
      )
    }
  }
  let (producer, target) = producer.unwrap()
  guard @strategy.graph_task_target(graph, producer) == Some(target) else {
    abort("the producer must own the original receiving edge target")
  }
  let sequences = @input.prepare_client_local_sequences(
    prepared,
    infer_fixture_installed_contracts(),
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  sequences[producer]
}

///|
fn fixture_complete_checked_relation(
  sequence : @relation.GeneratedSequence,
  inputs : Array[@local.ManagedProviderInput],
  limits : Limits,
) -> (@local.ManagedProviderExecution, @relation.CompletedOutput) {
  let execution = fixture_start_checked_relation(sequence, inputs, limits)
  // Continue must report positive work. Bound this synchronous fixture by
  // the original producer allowance, including the last poll's work.
  let work_limit = limits.input.max_work.to_int64()
  for _ in 0..<limits.input.max_work {
    let used = @local.managed_provider_cumulative_work(execution).unwrap()
    guard used < work_limit else {
      abort("original fixture producer exhausted its work allowance")
    }
    let quantum = Int64::min(128L, work_limit - used).to_int()
    let poll = @local.advance_managed_provider(execution, quantum).unwrap()
    let total = @local.managed_provider_cumulative_work(execution).unwrap()
    match poll {
      @local.Continue(..) if total > used => ()
      @local.Complete(output, ..) => return (execution, output)
      _ => abort("original fixture producer failed")
    }
  }
  abort("original fixture producer exhausted its work allowance")
}

///|
fn fixture_start_checked_relation(
  sequence : @relation.GeneratedSequence,
  inputs : Array[@local.ManagedProviderInput],
  limits : Limits,
) -> @local.ManagedProviderExecution {
  let provider = @local.local_bounded_relation_provider(
    limits.input,
    limits.measurement,
    sequence,
  ).unwrap()
  @local.start_managed_provider_with_inputs_and_execution(
    provider,
    sequence,
    inputs,
    limits.input.rows.max_rows,
    limits.measurement.max_bytes,
    limits.input,
  ).unwrap()
}

///|
fn call_identity_plan(
  prepared : @publication_host.PreparedClientProgram,
  attempts~ : Int32 = 4,
  wire_bytes~ : Int64 = 133072L,
  token_reservation~ : Int64 = 128L,
  duration_ms~ : Int64 = 1000L,
  occurrence~ : @publication_host.ClientInferOccurrence? = None,
  sequence_limits~ : @lower.SequenceLimits? = None,
) -> @publication_host.ClientInferPlanGraph {
  let original = match occurrence {
    Some(value) => value
    None =>
      @publication_host.prepared_client_composed_infer_occurrence(prepared).unwrap()
  }
  let model_execution = call_identity_execution_contract(
    original, attempts, wire_bytes, token_reservation, duration_ms,
  )
  @publication_host.issue_prepared_client_composed_infer_plan_graph(
    original,
    model_execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    sequence_limits.unwrap_or(
      @publication_host.client_standard_values_sequence_limits(),
    ),
    100000,
    10000,
    100,
    include_results=false,
  ).unwrap()
}

///|
fn call_identity_execution_contract(
  occurrence : @publication_host.ClientInferOccurrence,
  attempts : Int32,
  wire_bytes : Int64,
  token_reservation : Int64,
  duration_ms : Int64,
) -> @environment.ModelExecutionContract {
  let execution_wire =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  // Physical fixtures admit a two-request envelope: 2 * (1000 + 65536).
  // This is input construction, not an oracle derived from execution usage.
  // The separate contract-reader vector retains its original 2048-byte cap.
  let unsigned = execution_wire
    .replace(
      old="sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560",
      new=@publication_host.client_infer_occurrence_model_task_cid(occurrence).unwrap(),
    )
    .replace(
      old="\"self_cid\":\"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da\",",
      new="",
    )
    .replace(
      old="\"max_total_attempts\":4",
      new="\"max_total_attempts\":" + attempts.to_string(),
    )
    .replace(
      old="\"max_total_wire_bytes\":2048",
      new="\"max_total_wire_bytes\":" + wire_bytes.to_string(),
    )
    .replace(
      old="\"max_total_token_reservation\":128",
      new="\"max_total_token_reservation\":" + token_reservation.to_string(),
    )
    .replace(
      old="\"max_total_duration_ms\":1000",
      new="\"max_total_duration_ms\":" + duration_ms.to_string(),
    )
  let identity = "sha256:" + @sha.hex(@utf8.encode(unsigned))
  let execution_wire = unsigned.replace(
    old="\"version\":",
    new="\"self_cid\":\"" + identity + "\",\"version\":",
  )
  @publication_host.read_client_infer_occurrence_model_execution(
    occurrence,
    @utf8.encode(execution_wire),
    identity,
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
}

///|
test "normal Infer owner identifies its own completed prefix before scoped dispatch" {
  let slots : Array[String] = []
  for _ in 0..<2 {
    let prepared = fixture_prepared()
    let plan = call_identity_plan(prepared)
    let calls = Ref(0)
    let provider = @model.install_model_provider("models/fixture", request => {
      calls.val += 1
      slots.push(request.slot_cid)
      Ok({
        value: @admitted.object_value([
          ("reason", @admitted.null_value()),
          ("risk", @admitted.text_value("high", 100).unwrap()),
        ]).unwrap(),
        provider_model: "fixture-risk-model",
        provider_request_id: "request-1",
        input_tokens: 1L,
        output_tokens: 2L,
        observed_at: "2026-10-01T00:00:00.000Z",
      })
    }).unwrap()
    let active = fixture_start_from_checked_task(
      prepared,
      provider,
      standard_limits(),
      plan=Some(plan),
    ).unwrap()
    assert_true(fixture_finish(active) is Complete(_, ..))
    assert_eq(calls.val, 1)
    let provisional = capture(active).unwrap()
    assert_eq(provisional.captures[0].slot_cid, slots[slots.length() - 1])
    assert_eq(
      provisional.captures[0].input_key_cid,
      "sha256:042a400915c1e3c348ec713c0e6b496f28dcde211e33c64fbada352b6e6e7011",
    )
    assert_true(call_scope(active) is Some(_))
    let evidence = invocation_evidence(active, 0).unwrap()
    assert_eq(
      @publication.run_evidence_value_name(evidence),
      "model_invocation_evidence",
    )
    let wire = @publication.run_evidence_value_json(evidence)
    assert_true(wire.contains("\"input_row_identity\":\"a\""))
    assert_true(
      wire.contains(
        "\"model_call_slot_cid\":\"" + slots[slots.length() - 1] + "\"",
      ),
    )
    assert_true(wire.contains("\"provider_request_id\":\"request-1\""))
    assert_true(invocation_evidence(active, 1) is None)
    assert_true(cleanup(active).unwrap())
    assert_true(call_scope(active) is None)
    assert_true(invocation_evidence(active, 0) is None)
    assert_eq(calls.val, 1)
  }
  assert_eq(slots[0], slots[1])
}

///|
test "scoped response observation is private until sealed and survives output stop" {
  for stop_after_seal in [false, true] {
    let prepared = fixture_prepared()
    let plan = call_identity_plan(prepared)
    let calls = Ref(0)
    let provider = @model.install_model_provider("models/fixture", _ => {
      calls.val += 1
      Ok({
        value: @admitted.object_value([
          ("reason", @admitted.null_value()),
          ("risk", @admitted.text_value("high", 100).unwrap()),
        ]).unwrap(),
        provider_model: "fixture-risk-model",
        provider_request_id: "request-1",
        input_tokens: 1L,
        output_tokens: 2L,
        observed_at: "2026-10-01T00:00:00.000Z",
      })
    }).unwrap()
    let active = fixture_start_from_checked_task(
      prepared,
      provider,
      standard_limits(),
      plan=Some(plan),
    ).unwrap()
    let mut reached = false
    for _ in 0..<2000 {
      assert_true(advance(active, 1).unwrap() is Continue(_))
      if (if stop_after_seal {
          invocation_evidence(active, 0) is Some(_)
        } else {
          sealing_observation(active)
        }) {
        reached = true
        break
      }
    }
    assert_true(reached)
    assert_eq(calls.val, 1)
    assert_true(acquire_output(active) is None)
    assert_eq(invocation_evidence(active, 0) is Some(_), stop_after_seal)
    assert_true(cancel(active))
    assert_true(!cleanup(active).unwrap())
    assert_true(advance(active, 1).unwrap() is Stopped(_))
    assert_true(acquire_output(active) is None)
    // An accepted observation remains private custody, not a public Result.
    assert_eq(invocation_evidence(active, 0) is Some(_), stop_after_seal)
    assert_true(cleanup(active).unwrap())
    assert_true(cleanup(active).unwrap())
    assert_true(invocation_evidence(active, 0) is None)
    assert_eq(calls.val, 1)
  }
}

///|
test "scoped Infer identity cancellation retains input and makes no model call" {
  let payload = Array::make(500, "0").join(",")
  let source = infer_fixture_program
    .replace(
      old="\"text\":{\"type\":\"string\",\"nullable\":true}",
      new="\"payload\":{\"type\":\"array\",\"nullable\":false,\"items\":{\"type\":\"number\",\"nullable\":false}},\"text\":{\"type\":\"string\",\"nullable\":true}",
    )
    .replace(
      old="\"text\":\"hello\"",
      new="\"text\":\"hello\",\"payload\":[" + payload + "]",
    )
  assert_true(source != infer_fixture_program)
  let environment_wire = infer_fixture_environment
    .replace(
      old="\"max_nested_value_bytes\":1000",
      new="\"max_nested_value_bytes\":10000",
    )
    .replace(
      old="\"max_artifact_bytes\":1000",
      new="\"max_artifact_bytes\":10000",
    )
  let prepared = fixture_prepared(source~, environment_wire~)
  let plan = call_identity_plan(prepared)
  let calls = Ref(0)
  let provider = @model.install_model_provider("models/fixture", _ => {
    calls.val += 1
    Err(@model.ProviderError)
  }).unwrap()
  let active = fixture_start_from_checked_task(
    prepared,
    provider,
    standard_limits(),
    plan=Some(plan),
  ).unwrap()
  for _ in 0..<20000 {
    if identity_pending(active) {
      break
    }
    assert_true(advance(active, 1).unwrap() is Continue(_))
  }
  assert_true(identity_pending(active))
  for _ in 0..<100 {
    assert_true(advance(active, 1).unwrap() is Continue(_))
  }
  assert_true(identity_pending(active))
  let completed = @input.client_infer_completed_input(active.input).unwrap()
  assert_true(cancel(active))
  assert_true(@relation.completed_output_available(completed))
  assert_true(!cleanup(active).unwrap())
  assert_true(advance(active, 1).unwrap() is Stopped(_))
  assert_eq(calls.val, 0)
  assert_true(acquire_output(active) is None)
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 0)
  assert_true(
    fixture_start_from_checked_task(
      fixture_prepared(source~, environment_wire~),
      provider,
      standard_limits(),
      plan=Some(plan),
    )
    is Err(Model(@model.RequestIdentity)),
  )
  assert_eq(calls.val, 0)
}

///|
test "checked call identity survives reconstruction without a runtime row position" {
  let identities : Array[String] = []
  for index in 0..<3 {
    let prepared = if index == 2 {
      fixture_prepared(
        source=infer_fixture_program.replace(old="hello", new="changed"),
      )
    } else {
      fixture_prepared()
    }
    let (input, rows, scope, fixed) = call_identity_fixture(prepared)
    let calls = Ref(0)
    let slots : Array[String] = []
    let provider = @model.install_model_provider("models/fixture", request => {
      calls.val += 1
      slots.push(request.slot_cid)
      Ok({
        value: @admitted.object_value([
          ("reason", @admitted.null_value()),
          ("risk", @admitted.text_value("high", 100).unwrap()),
        ]).unwrap(),
        provider_model: "fixture-risk-model",
        provider_request_id: "request-1",
        input_tokens: 1L,
        output_tokens: 2L,
        observed_at: "2026-10-01T00:00:00.000Z",
      })
    }).unwrap()
    assert_true(
      @model.start_model_execution(
        rows,
        provider,
        "sha256:" + "f".repeat(64),
        standard_limits().model,
        call_scope=Some(scope),
      )
      is Err(@model.RequestIdentity),
    )
    let active = @model.start_model_execution(
      rows,
      provider,
      fixed,
      standard_limits().model,
      call_scope=Some(scope),
    ).unwrap()
    let mut terminal = false
    for _ in 0..<2000 {
      match @model.advance_model_execution(active, 1).unwrap() {
        @model.Completed(bundle, _, _) => {
          assert_eq(calls.val, 1)
          assert_eq(bundle.captures[0].slot_cid, slots[0])
          // Independent canonical hash of the typed string key contract/value
          // and authored field name, not the private raw key array spelling.
          assert_eq(
            bundle.captures[0].input_key_cid,
            "sha256:042a400915c1e3c348ec713c0e6b496f28dcde211e33c64fbada352b6e6e7011",
          )
          identities.push(slots[0])
          terminal = true
          break
        }
        @model.Continue(_, _) => ()
        _ => abort("model fixture failed")
      }
    }
    assert_true(terminal)
    assert_true(@model.cleanup_model_execution(active).unwrap())
    assert_true(@input.cleanup_client_infer_input(input).unwrap())
    assert_true(@input.client_infer_completed_input(input) is None)
    assert_eq(calls.val, 1)
  }
  assert_eq(identities[0], identities[1])
  assert_true(identities[0] != identities[2])
}
