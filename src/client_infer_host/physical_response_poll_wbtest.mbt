///|
// Independently authored canonical profile; fixture build identities are not
// shipped SDK originals or proof that an installed public adapter is funded.
fn async_response_profile(
  task_cid~ : String = "sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560",
  profile_cid~ : String = "sha256:1e34a66a438375f2c8a96d130b4d29f2f9189f48be6e665d50aa261b8427c3fa",
  sdk_wire~ : String = "null",
) -> @environment.ModelResponseProfile {
  let wire =
    #|{"adapter":{"build_artifact_cid":"sha256:12b1a34ce23743c38303cc50fb4eb040689c50f37c1a594b1382d754a4c578a2","builder_id":"fixture/http-builder","builder_revision":"1","codec_id":"actql/openai-chat-envelope","codec_revision":"1","port_abi":"model-physical-port/1","sdk":null},"completion":{"basis":"generation_finish","endpoint_envelope":true,"output_contract":true,"transport_eof":true,"validator_artifact_cid":"sha256:9dde7d7e6c108739d709824371c425f8d26afd8451d470d7477ef2ac8ecffacd","validator_id":"fixture/chat-envelope","validator_revision":"1"},"controls":{"cache":false,"fallback":false,"hedging":false,"media_fetch":false,"model_requests":1,"redirect":false,"repair":false,"retry":false,"sdk_telemetry":false,"tools":false,"workflow_restore":false},"limits":{"active_slots":4,"adapter_holding_bytes":4096,"adapter_workspace_bytes":2048,"chunk_bytes":512,"chunks":16,"header_bytes":256,"metadata_bytes":128,"metadata_depth":4,"metadata_nodes":16,"parse_depth":16,"parse_nodes":256,"parse_work":8192,"request_bytes":1000,"response_bytes":2048,"unsettled_slots":4},"observations":["provider_request_id","provider_reported_model_id","finish_reason","input_tokens","output_tokens","provider_metadata"],"operation":{"endpoint":"https://fixture.invalid/v1/chat/completions","method":"POST","streaming":false},"probability":null,"self_cid":"sha256:1e34a66a438375f2c8a96d130b4d29f2f9189f48be6e665d50aa261b8427c3fa","task":{"contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","input_schema_cid":"sha256:57887e29c270383ae1e005ba3476a81c8b0012a8b566db860c75abba9c786dd7","kind":"structured_generate","output_schema_cid":"sha256:d67003c78c0eb8b7ab0499bbed57bc8d5895c43ed0b3ce27755b656a65fd49f3"},"version":"actql-model-response-profile/0.1"}
  @environment.read_model_response_profile(
    @utf8.encode(
      wire
      .replace(
        old="sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560",
        new=task_cid,
      )
      .replace(
        old="sha256:1e34a66a438375f2c8a96d130b4d29f2f9189f48be6e665d50aa261b8427c3fa",
        new=profile_cid,
      )
      .replace(old="\"sdk\":null", new="\"sdk\":" + sdk_wire),
    ),
    profile_cid,
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
}

///|
fn async_response_installation() -> @environment.ModelResponseProfileInstallation {
  {
    builder_id: "fixture/http-builder",
    builder_revision: "1",
    codec_id: "actql/openai-chat-envelope",
    codec_revision: "1",
    build_artifact_cid: "sha256:12b1a34ce23743c38303cc50fb4eb040689c50f37c1a594b1382d754a4c578a2",
    sdk: None,
    endpoint: "https://fixture.invalid/v1/chat/completions",
    http_method: "POST",
    streaming: false,
    validator_id: "fixture/chat-envelope",
    validator_revision: "1",
    validator_artifact_cid: "sha256:9dde7d7e6c108739d709824371c425f8d26afd8451d470d7477ef2ac8ecffacd",
    completion_basis: "generation_finish",
  }
}

///|
fn async_response_observation(
  metadata : @canonical.CanonicalValue?,
) -> @model.ModelPhysicalResponse {
  {
    value: @admitted.object_value([
      ("reason", @admitted.null_value()),
      ("risk", @admitted.text_value("high", 100).unwrap()),
    ]).unwrap(),
    observation: {
      origin: @publication.Reported,
      provider_model: None,
      provider_revision: None,
      provider_request_id: None,
      gateway_request_id: None,
      provider_finish_reason: None,
      historical_finish_reason: None,
      input_tokens: None,
      output_tokens: None,
      observed_at: "2026-10-02T00:00:00.000Z",
      response_profile_cid: Some(
        @environment.model_response_profile_identity(async_response_profile()),
      ),
      response_complete: Some(true),
      raw_response_artifact_cid: None,
      provider_metadata: metadata,
    },
    transport_eof: true,
    endpoint_complete: true,
    answer_complete: true,
  }
}

///|
// All handles are issued by ordinary Program preparation; only the physical
// I/O, ACK and decoder observations are deterministic doubles in these tests.
fn async_response_fixture(
  calls : Ref[Int32],
  polls : Ref[Int32],
  cancels : Ref[Int32],
  cleanup_calls : Array[Bool],
  ready : Ref[Bool],
  release : Ref[Bool],
  observed : @model.ModelPhysicalCallPoll,
  limits~ : Limits = standard_limits(),
  current~ : Ref[@authorization.AdmittedAccountConfiguration] = Ref(
    evidence_account(@authorization.Allow),
  ),
  now~ : Ref[String] = Ref("2026-10-02T00:00:00.000Z"),
  observe_call~ : (@model.ModelPhysicalCall) -> Unit = _ => (),
  observe_entry~ : (@model.ModelCallEntry, @model.ModelRequest) -> Unit = (_, _) => {
    ()
  },
  egress~ : Ref[@publication_host.ClientInferEgressObservation?] = Ref(
    Some(egress_fixture_observation()),
  ),
  observe_response~ : (() -> @model.ModelPhysicalCallPoll)? = None,
  observe_response_call~ : ((Int32, @model.ModelPhysicalCall) -> @model.ModelPhysicalCallPoll)? = None,
  prepare_original~ : ((Execution) -> Unit)? = None,
  slots~ : Int32 = 2,
  start_original~ : (() -> Execution)? = None,
  capacity~ : @model.ModelQuantityCapacity = fixture_quantity_capacity(
    66L, 1000L,
  ),
  profile~ : @environment.ModelResponseProfile = async_response_profile(),
  provider_original? : (@publication.RunEvidenceValue, String, String, String),
  prepare_for_entry~ : (Execution) -> Poll raise = active => {
    fixture_finish(active)
  },
  structured_plan? : (
    Execution,
    @model.ModelRequest,
    (@model.ModelCallEntry) -> @model.ModelPhysicalCall?,
  ) -> Result[@model.ModelPhysicalRequestPlan, @model.ModelExecutionIssue],
) -> (Execution, Int64) raise {
  let holder : Ref[@model.ModelPreparedCallSet?] = Ref(None)
  let (active, prepared, admission, work) = entry_gate_fixture(
    calls,
    current,
    now,
    egress,
    limits~,
    asynchronous=true,
    slots~,
    start_original~,
    provider_original?,
    prepare_for_entry~,
    configure=active => {
      bind_quantity_capacity(active, capacity).unwrap()
      if prepare_original is Some(prepare) {
        prepare(active)
      }
      bind_physical_preflight(active, request => {
        Ok({
          advance: () => {
            let start = entry => {
              let owned : Ref[@model.ModelPhysicalCall?] = Ref(None)
              let call = @model.model_physical_call(
                entry,
                holder.val.unwrap(),
                () => {
                  polls.val += 1
                  if ready.val {
                    if observe_response_call is Some(read) {
                      return read(request.slot, owned.val.unwrap())
                    }
                    match observe_response {
                      Some(read) => read()
                      None => observed
                    }
                  } else {
                    @model.PhysicalPending
                  }
                },
                () => cancels.val += 1,
                acknowledged => {
                  cleanup_calls.push(acknowledged)
                  release.val
                },
              )
              owned.val = call
              if call is Some(original) {
                calls.val += 1
                observe_entry(entry, request)
                observe_call(original)
              }
              call
            }
            let plan = match structured_plan {
              Some(prepare) => prepare(active, request, start)
              None =>
                @model.model_async_physical_request_plan(
                  request,
                  1000L,
                  capacity.per_attempt,
                  profile,
                  async_response_installation(),
                  start,
                )
            }
            plan.map(value => @model.PreflightPrepared(value))
          },
          cleanup: () => true,
        })
      }).unwrap()
    },
  )
  holder.val = Some(prepared)
  bind_model_dispatch(active, prepared, admission, _ => true).unwrap()
  (active, work)
}

///|
fn async_settlement_wire(active : Execution) -> String raise {
  let exporter = @model.start_model_call_settlement_export(
    call_settlement(active).unwrap(),
    capture_export_limits(),
  ).unwrap()
  let wire = StringBuilder()
  let mut done = false
  for _ in 0..<1000 {
    let (terminal, chunk, _) = @model.advance_model_capture_export(exporter, 1).unwrap()
    wire.write_string(chunk)
    if terminal {
      done = true
      break
    }
  }
  assert_true(done)
  assert_true(@model.cleanup_model_capture_export(exporter).unwrap())
  wire.to_string()
}

///|
fn async_assert_wait(active : Execution, expected_work : Int64) -> Unit raise {
  guard advance(active, 1).unwrap() is AwaitIo(work=actual) else {
    abort("physical polling must await I/O")
  }
  assert_eq(actual, expected_work)
}

///|
fn async_finish_quantum(
  active : Execution,
  quantum : Int32,
  work : Int64,
) -> Poll raise {
  let mut last = work
  for _ in 0..<2000 {
    let poll = advance(active, quantum).unwrap()
    let total = match poll {
      Continue(work~)
      | AwaitIo(work~)
      | Waiting(work~)
      | Settling(_, work~)
      | Complete(_, work~)
      | Failed(_, work~)
      | Stopped(work~) => work
    }
    assert_true(total >= last && total - last <= quantum.to_int64())
    last = total
    if !(poll is Continue(_)) {
      return poll
    }
  }
  abort("independent finite async poll ceiling")
}

///|
test "strict physical failure waits for the same settlement and transport retirement" {
  let calls = Ref(0)
  let cancels = Ref(0)
  let cleaned : Array[Bool] = []
  let ready = Ref(false)
  let release = Ref(false)
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    cancels,
    cleaned,
    ready,
    release,
    @model.PhysicalRejected(@model.RateLimit, {
      input_tokens: Some(0L),
      output_tokens: None,
    }),
    start_original=Some(() => {
      contract_capacity_start(calls, 2, 133072L, asynchronous=true, strict=true)
    }),
  )
  guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
    abort("first original Slot did not enter")
  }
  ready.val = true
  guard fixture_finish(active, initial_work=work) is Settling(0, work=settled) else {
    abort("strict failure must allow the original settlement to be saved")
  }
  let settlement = call_settlement(active).unwrap()
  let model = active.model.unwrap()
  let proof = @model.model_execution_attempt_evidence(model, 0).unwrap()
  let outcome = @model.model_attempt_outcome(proof)
  let outcome_cid = @publication.run_evidence_value_identity(outcome)
  assert_true(
    @publication.run_evidence_value_json(outcome).contains("rate_limit"),
  )
  // The capture export is only the structured response bundle. The independently
  // issued Attempt outcome above is the failed-Call evidence to persist.
  assert_true(async_settlement_wire(active).contains("\"captures\":[]"))
  guard advance(active, 31).unwrap() is Settling(0, work=unchanged) else {
    abort("the same failed Slot must remain selected")
  }
  assert_eq(unchanged, settled)
  assert_eq(calls.val, 1)
  assert_eq(cleaned.length(), 0)
  assert_true(acquire_output(active) is None)
  assert_true(@model.acknowledge_model_call_settlement(settlement))
  assert_false(@model.acknowledge_model_call_settlement(settlement))
  async_assert_wait(active, settled)
  assert_eq(cleaned, [true])
  release.val = true
  guard advance(active, 31).unwrap()
    is Failed(Model(@model.Provider(@model.RateLimit)), work=finished) else {
    abort("the first typed failure must follow the same transport retirement")
  }
  assert_eq(finished, settled)
  assert_eq(calls.val, 1)
  assert_eq(cancels.val, 0)
  assert_eq(cleaned, [true, true])
  assert_true(call_settlement(active) is None)
  assert_true(acquire_output(active) is None)
  assert_eq(
    @publication.run_evidence_value_identity(
      @model.model_attempt_outcome(
        @model.model_execution_attempt_evidence(model, 0).unwrap(),
      ),
    ),
    outcome_cid,
  )
  // The two prefunded request cursors retire one per existing cleanup step.
  assert_false(cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(cleaned, [true, true])
}

///|
test "original async call polls without work and retains nullable response until settlement cleanup" {
  for metadata_kind in ["null", "empty", "nonempty"] {
    let metadata = match metadata_kind {
      "null" => None
      "empty" => Some(@canonical.from_json(Json::object({}), 100, 10, 1000))
      _ =>
        Some(
          @canonical.from_json(
            Json::object({ "original": Json::string("é\r\n") }),
            100,
            10,
            1000,
          ),
        )
    }
    let calls = Ref(0)
    let polls = Ref(0)
    let cancels = Ref(0)
    let cleaned : Array[Bool] = []
    let ready = Ref(false)
    let release = Ref(false)
    let (active, prefix) = async_response_fixture(
      calls,
      polls,
      cancels,
      cleaned,
      ready,
      release,
      @model.PhysicalResponse(async_response_observation(metadata)),
    )
    assert_true(!unknown_calls(active))
    guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
      abort("pending original")
    }
    assert_eq(calls.val, 1)
    for _ in 0..<3 {
      async_assert_wait(active, work)
    }
    assert_eq(calls.val, 1)
    assert_eq(cleaned.length(), 0)
    ready.val = true
    guard fixture_finish(active, initial_work=work) is Settling(0, work=settled) else {
      abort("original response settlement")
    }
    assert_true(!unknown_calls(active))
    let wire = async_settlement_wire(active)
    assert_true(
      wire.contains("\"version\":\"actql-model-invocation-evidence/0.2\""),
    )
    assert_true(wire.contains("\"provider_request_id\":null"))
    assert_true(wire.contains("\"input_tokens\":null"))
    assert_true(wire.contains("\"finish_reason\":null"))
    let expected_metadata = match metadata_kind {
      "null" => "null"
      "empty" => "{}"
      _ => "{\"original\":\"é\\r\\n\"}"
    }
    assert_true(wire.contains("\"provider_metadata\":" + expected_metadata))
    let terminal_polls = polls.val
    assert_true(
      @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
    )
    assert_eq(cleaned.length(), 0)
    async_assert_wait(active, settled)
    assert_eq(cleaned, [true])
    assert_eq(polls.val, terminal_polls)
    assert_eq(calls.val, 1)
    release.val = true
    ready.val = false
    guard fixture_finish(active, initial_work=settled) is AwaitIo(work=second) else {
      abort("second pending original")
    }
    assert_eq(calls.val, 2)
    ready.val = true
    guard fixture_finish(active, initial_work=second) is Settling(1, work=last) else {
      abort("second settlement")
    }
    assert_true(
      @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
    )
    assert_true(fixture_finish(active, initial_work=last) is Complete(_, ..))
    assert_eq(cancels.val, 0)
    assert_true(!cleanup(active).unwrap())
    assert_true(cleanup(active).unwrap())
    assert_eq(calls.val, 2)
  }
}

///|
test "the stopped unsent Entry excludes only its absent Model outcome" {
  let mut previous = None
  for sent in [false, true] {
    let entry : Ref[@model.ModelCallEntry?] = Ref(None)
    let calls = Ref(0)
    let ready = Ref(false)
    let usage = @model.ModelPhysicalUsage::{
      input_tokens: None,
      output_tokens: None,
    }
    let observation = if sent {
      @model.PhysicalUnknown(usage)
    } else {
      @model.PhysicalRejected(@model.Cancelled, usage)
    }
    let (active, prefix) = async_response_fixture(
      calls,
      Ref(0),
      Ref(0),
      [],
      ready,
      Ref(true),
      observation,
      observe_entry=(original, _) => entry.val = Some(original),
    )
    guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
      abort("the original Model call did not await the transport")
    }
    let original = entry.val.unwrap()
    assert_false(stopped_calls_resolved_except_unsent(active, original))
    assert_true(cancel(active))
    ready.val = true
    let stopped = fixture_finish(active, initial_work=work)
    if sent {
      assert_true(stopped is Failed(Model(@model.UnknownCalls), ..))
    } else {
      assert_true(stopped is Stopped(_))
    }
    assert_true(execution_stopped(active))
    assert_true(unknown_calls(active))
    assert_eq(stopped_calls_resolved_except_unsent(active, original), !sent)
    if previous is Some(other) {
      assert_false(stopped_calls_resolved_except_unsent(other, original))
    }
    previous = Some(active)
    assert_eq(calls.val, 1)
  }
}

///|
test "async unknown keeps partial usage and original cleanup retry without another call" {
  let calls = Ref(0)
  let polls = Ref(0)
  let cancels = Ref(0)
  let cleaned : Array[Bool] = []
  let ready = Ref(false)
  let release = Ref(false)
  let original_call : Ref[@model.ModelPhysicalCall?] = Ref(None)
  let (active, prefix) = async_response_fixture(
    calls,
    polls,
    cancels,
    cleaned,
    ready,
    release,
    @model.PhysicalUnknown({ input_tokens: Some(7L), output_tokens: None, }),
    observe_call=call => original_call.val = Some(call),
  )
  guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
    abort("pending original")
  }
  assert_true(cancel(active))
  async_assert_wait(active, work)
  assert_eq(cancels.val, 1)
  ready.val = true
  assert_true(
    fixture_finish(active, initial_work=work)
    is Failed(Model(@model.UnknownCalls), ..),
  )
  // Adoption records the actual Unknown; it must not make the original
  // observation false while its physical cleanup remains outstanding.
  assert_true(unknown_calls(active))
  let model = active.model.unwrap()
  assert_eq(@model.stopped_model_attempt_count(model), Some(1))
  let before = @model.model_execution_resource_usage(model)
  let evidence = @model.model_execution_attempt_evidence(model, 0).unwrap()
  let accounting = @publication.run_evidence_value_json(
    @model.model_attempt_accounting(evidence),
  )
  assert_true(accounting.contains("\"input_tokens\":7"))
  assert_true(accounting.contains("\"output_tokens\":null"))
  assert_true(before.reserved_retention_bytes > 0L)
  assert_true(!cleanup(active).unwrap())
  assert_eq(cleaned, [false])
  assert_true(unknown_calls(active))
  assert_true(acquire_output(active) is None)
  assert_true(acquire_capture(active) is None)
  release.val = true
  assert_true(!cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
  assert_eq(cancels.val, 1)
  assert_eq(cleaned, [false, false])
  assert_false(
    @model.model_physical_call_settled_and_retired(original_call.val.unwrap()),
  )
  assert_eq(
    @model.model_execution_resource_usage(model).reserved_retention_bytes,
    0L,
  )
}

///|
test "async cancellation retains a late response for original settlement without public output" {
  let calls = Ref(0)
  let ready = Ref(false)
  let release = Ref(false)
  let cancels = Ref(0)
  let cleaned : Array[Bool] = []
  let physical = async_response_observation(None)
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    cancels,
    cleaned,
    ready,
    release,
    @model.PhysicalResponse({
      ..physical,
      observation: {
        ..physical.observation,
        input_tokens: Some(3L),
        output_tokens: Some(2L),
      },
    }),
  )
  guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
    abort("pending original")
  }
  assert_true(cancel(active))
  async_assert_wait(active, work)
  ready.val = true
  guard fixture_finish(active, initial_work=work) is Settling(0, work=settled) else {
    abort("late response must be saved before reclamation")
  }
  assert_eq(cancels.val, 1)
  let wire = async_settlement_wire(active)
  assert_true(wire.contains("\"input_tokens\":3"))
  assert_true(wire.contains("\"output_tokens\":2"))
  assert_true(acquire_output(active) is None)
  assert_true(acquire_capture(active) is None)
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  async_assert_wait(active, settled)
  release.val = true
  assert_true(fixture_finish(active, initial_work=settled) is Stopped(_))
  assert_eq(calls.val, 1)
  let model = active.model.unwrap()
  assert_true(!cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(cancels.val, 1)
  assert_eq(@model.model_execution_quantity_usage(model).consumed.tokens, 5L)
}

///|
test "async response requires original completion output contract and finite opaque metadata" {
  for
    variant in [
      "eof", "envelope", "answer", "profile", "origin", "shape", "metadata",
    ] {
    let original = async_response_observation(None)
    let physical = match variant {
      "eof" => { ..original, transport_eof: false, }
      "envelope" => { ..original, endpoint_complete: false, }
      "answer" => { ..original, answer_complete: false, }
      "profile" =>
        {
          ..original,
          observation: {
            ..original.observation,
            response_profile_cid: Some("sha256:" + "9".repeat(64)),
          },
        }
      "origin" =>
        {
          ..original,
          observation: {
            ..original.observation,
            origin: @publication.HistoricalAdmitted,
          },
        }
      "shape" =>
        {
          ..original,
          value: @admitted.text_value("not an output object", 100).unwrap(),
        }
      _ =>
        {
          ..original,
          observation: {
            ..original.observation,
            provider_metadata: Some(
              @canonical.from_json(
                Json::object({ "opaque": Json::string("x".repeat(129)) }),
                100,
                10,
                1000,
              ),
            ),
          },
        }
    }
    let calls = Ref(0)
    let cleaned : Array[Bool] = []
    let (active, prefix) = async_response_fixture(
      calls,
      Ref(0),
      Ref(0),
      cleaned,
      Ref(true),
      Ref(true),
      @model.PhysicalResponse(physical),
    )
    let result = fixture_finish(active, initial_work=prefix)
    if variant == "shape" {
      assert_true(result is Failed(Model(@model.OutputValue), ..))
    } else {
      assert_true(result is Failed(Model(@model.OutputIdentity), ..))
    }
    assert_eq(calls.val, 1)
    assert_true(acquire_output(active) is None)
    assert_true(acquire_capture(active) is None)
    assert_true(!cleanup(active).unwrap())
    assert_true(cleanup(active).unwrap())
    assert_eq(cleaned, [false])
  }
}

///|
test "async metadata cursor has quantum independent response and logical work" {
  let totals : Array[Int64] = []
  for quantum in [1, 7] {
    let metadata = @canonical.from_json(
      Json::object({ "original": Json::string("é\r\n") }),
      100,
      10,
      1000,
    )
    let calls = Ref(0)
    let (active, prefix) = async_response_fixture(
      calls,
      Ref(0),
      Ref(0),
      [],
      Ref(true),
      Ref(true),
      @model.PhysicalResponse(async_response_observation(Some(metadata))),
    )
    let mut work = prefix
    for slot in 0..<2 {
      guard async_finish_quantum(active, quantum, work)
        is Settling(actual, work=total) else {
        abort("same original settlement")
      }
      assert_eq(actual, slot)
      work = total
      let wire = async_settlement_wire(active)
      assert_true(
        wire.contains(
          "\"structured_response\":{\"reason\":null,\"risk\":\"high\"}",
        ),
      )
      assert_true(
        @model.acknowledge_model_call_settlement(
          call_settlement(active).unwrap(),
        ),
      )
    }
    guard async_finish_quantum(active, quantum, work)
      is Complete(output, work=total) else {
      abort("same completed output")
    }
    assert_eq(@relation.completed_row_count(output), 2)
    assert_true(
      @relation.completed_cell(output, 0, 0) is Some(@relation.Text("a")),
    )
    assert_true(
      @relation.completed_cell(output, 1, 0) is Some(@relation.Text("b")),
    )
    totals.push(total)
    assert_eq(calls.val, 2)
    assert_true(!cleanup(active).unwrap())
    assert_true(cleanup(active).unwrap())
  }
  assert_eq(totals[0], totals[1])
}

///|
test "async final diagnostic cancellation dispatches no physical request" {
  let calls = Ref(0)
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    Ref(0),
    [],
    Ref(true),
    Ref(true),
    @model.PhysicalResponse(async_response_observation(None)),
  )
  let prepared = prepared_call_set(active).unwrap()
  let events : Array[String] = []
  assert_true(
    @model.bind_prepared_model_observation(prepared, observation => {
      let (_, _, event, _) = @model.model_physical_observation_facts(
        observation,
      )
      events.push(event)
      if event == "before_invoke" {
        cancel(active) |> ignore
      }
    }),
  )
  assert_true(fixture_finish(active, initial_work=prefix) is Stopped(_))
  assert_eq(calls.val, 0)
  assert_eq(events, ["before_invoke"])
  assert_true(!cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
}

///|
test "stopped async kernel cannot freeze accounting before original physical usage arrives" {
  let calls = Ref(0)
  let ready = Ref(false)
  let release = Ref(false)
  let response = async_response_observation(None)
  let physical = @model.PhysicalResponse({
    ..response,
    observation: {
      ..response.observation,
      input_tokens: Some(3L),
      output_tokens: Some(2L),
    },
  })
  let (reference, prefix) = async_response_fixture(
    calls,
    Ref(0),
    Ref(0),
    [],
    ready,
    Ref(true),
    physical,
  )
  guard fixture_finish(reference, initial_work=prefix) is AwaitIo(work=waiting) else {
    abort("reference original pending")
  }
  // Calibrate only the existing kernel stop location, not expected accounting
  // or a public capacity formula. Both attempts use ordinary preparation.
  guard @model.advance_model_execution(reference.model.unwrap(), 1).unwrap()
    is @model.AwaitIo(_, model_work) else {
    abort("original pending work")
  }
  assert_true(cancel(reference))
  ready.val = true
  guard fixture_finish(reference, initial_work=waiting) is Settling(_, work~) else {
    abort("drain reference")
  }
  assert_true(
    @model.acknowledge_model_call_settlement(
      call_settlement(reference).unwrap(),
    ),
  )
  assert_true(fixture_finish(reference, initial_work=work) is Stopped(_))
  assert_true(!cleanup(reference).unwrap())
  assert_true(cleanup(reference).unwrap())
  let base = standard_limits()
  let limits = {
    ..base,
    model: { ..base.model, max_work: model_work.to_int(), },
  }
  let limited_calls = Ref(0)
  ready.val = false
  let (active, start) = async_response_fixture(
    limited_calls,
    Ref(0),
    Ref(0),
    [],
    ready,
    release,
    physical,
    limits~,
  )
  guard fixture_finish(active, initial_work=start) is AwaitIo(work=waiting) else {
    abort("limited original pending")
  }
  ready.val = true
  assert_true(
    fixture_finish(active, initial_work=waiting)
    is Failed(Model(@model.WorkLimit), ..),
  )
  let model = active.model.unwrap()
  assert_true(
    @model.model_execution_attempt_evidence(model, 0)
    is Err(@model.OutputIdentity),
  )
  assert_true(!cleanup(active).unwrap())
  let evidence = @model.model_execution_attempt_evidence(model, 0).unwrap()
  let wire = @publication.run_evidence_value_json(
    @model.model_attempt_accounting(evidence),
  )
  assert_true(wire.contains("\"input_tokens\":3"))
  assert_true(wire.contains("\"output_tokens\":2"))
  release.val = true
  assert_true(!cleanup(active).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 1)
  assert_eq(limited_calls.val, 1)
}

///|
test "A refused second settlement returns its call without another send" {
  let calls = Ref(0)
  let cleaned : Array[Bool] = []
  let ready = Ref(false)
  let (active, prefix) = async_response_fixture(
    calls,
    Ref(0),
    Ref(0),
    cleaned,
    ready,
    Ref(true),
    @model.PhysicalResponse(async_response_observation(None)),
    slots=2,
    observe_response_call=Some((_, call) => {
      @model.PhysicalIoQuiescent(
        call,
        @model.PhysicalResponse(async_response_observation(None)),
      )
    }),
  )
  guard fixture_finish(active, initial_work=prefix) is AwaitIo(work~) else {
    abort("first pending call")
  }
  ready.val = true
  guard fixture_finish(active, initial_work=work) is Settling(0, work=settled) else {
    abort("first settlement")
  }
  let first = call_settlement(active).unwrap()
  let original = async_settlement_wire(active)
  assert_true(@model.acknowledge_model_call_settlement(first))
  ready.val = false
  guard fixture_finish(active, initial_work=settled) is AwaitIo(work=entered) else {
    abort("second pending call")
  }
  ready.val = true
  guard fixture_finish(active, initial_work=entered)
    is Settling(1, work=refused) else {
    abort("second settlement")
  }
  let second = call_settlement(active).unwrap()
  assert_false(@model.retire_refused_model_evidence_settlement(second))
  assert_true(cancel(active))
  assert_true(@model.retire_refused_model_evidence_settlement(second))
  assert_false(@model.acknowledge_model_call_settlement(second))
  assert_false(@model.acknowledge_model_call_settlement(first))
  assert_true(fixture_finish(active, initial_work=refused) is Stopped(_))
  assert_true(original.contains("actql-model-invocation-evidence"))
  assert_eq(cleaned, [true, false])
  assert_eq(calls.val, 2)
  assert_true(acquire_output(active) is None)
}

///|
test "original proof returns only measured construction backing after settlement and transport return" {
  let calls = Ref(0)
  let cancels = Ref(0)
  let cleanup_calls : Array[Bool] = []
  let released = Ref(false)
  let first_call : Ref[@model.ModelPhysicalCall?] = Ref(None)
  let quantities = fixture_quantity_capacity(65536L, 129000L)
  // The 129-item Task and profile are independently pinned in their
  // canonical admission domains. The two-item profile cannot prepare it.
  let profile = async_response_profile(
    task_cid="sha256:a03440d14b75831e85dab8abfcd636d4e2970199eda1e136d875e2578154d8a7",
    profile_cid="sha256:9685a6e9fed8248ffe0bb97a4384fb574b0d7fbfd91d625c13df012943b87bd1",
  )
  let response = async_response_observation(None)
  let response = {
    ..response,
    observation: {
      ..response.observation,
      response_profile_cid: Some(
        @environment.model_response_profile_identity(profile),
      ),
    },
  }
  let original : Ref[
    (@resources.Ledger, @publication_host.ClientModelReadConsumer)?,
  ] = Ref(None)
  let (active, _) = async_response_fixture(
    calls,
    Ref(0),
    cancels,
    cleanup_calls,
    Ref(true),
    released,
    @model.PhysicalResponse(response),
    start_original=Some(() => {
      let (active, ledger, consumer, _) = original_129_snapshot_start(
        @model.install_async_model_provider("models/fixture").unwrap(),
        65536L,
        129000L,
        Some(quantities.limits),
      ) catch {
        _ => abort("the original Model startup must admit")
      }
      original.val = Some((ledger, consumer))
      active
    }),
    slots=129,
    now=Ref("2026-10-12T00:00:00.000Z"),
    capacity=quantities,
    profile~,
    prepare_for_entry=original_129_finish,
    observe_call=call => {
      if first_call.val is None {
        first_call.val = Some(call)
      }
    },
  )
  let (ledger, consumer) = original.val.unwrap()
  let ready_poll = () => {
    for _ in 0..<16 {
      let poll = original_129_finish(active)
      if !(poll is AwaitIo(..)) {
        return poll
      }
    }
    abort("a ready response could not reach the original settlement")
  }
  guard ready_poll() is Settling(0, work=settled) else {
    abort("the first original attempt must reach settlement")
  }
  let proof = attempt_evidence(active, 0).unwrap()
  let initial_call = first_call.val.unwrap()
  assert_false(@model.model_physical_call_settled_and_retired(initial_call))
  let before = @resources.ledger_usage(ledger)
  let ceiling = @resources.ledger_limits(ledger).retained_bytes
  let spare = ceiling - before.held_bytes - before.reserved_retention_bytes
  assert_true(
    @resources.reserve_capacity(ledger, spare + 1L, 0L)
    is Err(@resources.RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(
    @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
  )
  async_assert_wait(active, settled)
  assert_eq(cleanup_calls, [true])
  assert_false(@model.model_physical_call_settled_and_retired(initial_call))
  assert_eq(@resources.ledger_usage(ledger), before)
  released.val = true
  guard ready_poll() is Settling(1, ..) else {
    abort("the same transport must return before the next settlement")
  }
  assert_true(@model.model_physical_call_settled_and_retired(initial_call))
  let after = @resources.ledger_usage(ledger)
  let returned = before.reserved_retention_bytes -
    after.reserved_retention_bytes
  assert_true(returned > 0L)
  assert_eq(
    before.reserved_execution_bytes - after.reserved_execution_bytes,
    returned,
  )
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_true(physical_equal(attempt_evidence(active, 0).unwrap(), proof))
  let exact = @resources.reserve_capacity(ledger, spare + returned, 0L).unwrap()
  assert_true(
    @resources.reserve_capacity(ledger, 1L, 0L)
    is Err(@resources.RetentionLimit),
  )
  @resources.settle_capacity(ledger, exact).unwrap()
  for slot in 1..<129 {
    assert_eq(
      @model.model_call_settlement_slot(call_settlement(active).unwrap()),
      Some(slot),
    )
    let _ = attempt_evidence(active, slot).unwrap()
    assert_true(
      @model.acknowledge_model_call_settlement(call_settlement(active).unwrap()),
    )
    if slot + 1 < 129 {
      assert_true(ready_poll() is Settling(_, ..))
    }
  }
  assert_true(ready_poll() is Complete(_, ..))
  assert_eq(calls.val, 129)
  assert_eq(cancels.val, 0)
  assert_eq(cleanup_calls.length(), 130)
  let mut reclaimed = false
  for _ in 0..<512 {
    if cleanup(active).unwrap() {
      reclaimed = true
      break
    }
  }
  assert_true(reclaimed)
  original_composed_test_release(ledger, consumer)
}

///|
test "a synchronous settlement returns its original proof construction backing once" {
  let calls = Ref(0)
  let (active, ledger, consumer, _) = original_129_snapshot_start(
    original_funded_start_provider(calls),
    65536L,
    129000L,
    None,
  )
  let (_, prepared, admission, _) = entry_gate_fixture(
    calls,
    Ref(evidence_account(@authorization.Allow)),
    Ref("2026-10-12T00:00:00.000Z"),
    Ref(Some(egress_fixture_observation())),
    start_original=Some(() => active),
    slots=129,
    prepare_for_entry=original_129_finish,
  )
  bind_model_dispatch(active, prepared, admission, _ => true).unwrap()
  for slot in 0..<129 {
    guard original_129_finish(active) is Settling(current, ..) else {
      abort("the synchronous response must reach its original settlement")
    }
    assert_eq(current, slot)
    let settlement = call_settlement(active).unwrap()
    let proof = attempt_evidence(active, slot).unwrap()
    let before = @resources.ledger_usage(ledger)
    assert_true(@model.acknowledge_model_call_settlement(settlement))
    let after = @resources.ledger_usage(ledger)
    assert_true(
      after.reserved_retention_bytes < before.reserved_retention_bytes,
    )
    assert_eq(after.held_bytes, before.held_bytes)
    assert_eq(after.live_reservations, before.live_reservations)
    assert_true(physical_equal(attempt_evidence(active, slot).unwrap(), proof))
    assert_false(@model.acknowledge_model_call_settlement(settlement))
    assert_eq(@resources.ledger_usage(ledger), after)
    assert_eq(calls.val, slot + 1)
  }
  assert_true(original_129_finish(active) is Complete(_, ..))
  assert_true(cleanup(active).unwrap())
  original_composed_test_release(ledger, consumer)
}
