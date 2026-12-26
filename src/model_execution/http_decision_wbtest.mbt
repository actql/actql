///|
// Independent Decision corpus Task and probability profile. Only the
// installation is changed to the SDK-free HTTP route.
fn decision_http_fixture() -> (
  AdmittedStructuredModelProvider,
  ModelRequest,
  @environment.ModelResponseProfileInstallation,
  () -> Int32,
) {
  let (basis, request, calls) = native_decision_projection_fixture(
    "{\"text\":\"other\\r\\n😀\"}",
  )
  let profile_wire =
    #|{"adapter":{"build_artifact_cid":"sha256:12b1a34ce23743c38303cc50fb4eb040689c50f37c1a594b1382d754a4c578a2","builder_id":"actql/native-portable-http","builder_revision":"1","codec_id":"actql/typesafe-decision-envelope","codec_revision":"1","port_abi":"model-physical-port/1","sdk":null},"completion":{"basis":"native_decision","endpoint_envelope":true,"output_contract":true,"transport_eof":true,"validator_artifact_cid":"sha256:9dde7d7e6c108739d709824371c425f8d26afd8451d470d7477ef2ac8ecffacd","validator_id":"actql/typesafe-decision-envelope","validator_revision":"1"},"controls":{"cache":false,"fallback":false,"hedging":false,"media_fetch":false,"model_requests":1,"redirect":false,"repair":false,"retry":false,"sdk_telemetry":false,"tools":false,"workflow_restore":false},"limits":{"active_slots":4,"adapter_holding_bytes":4096,"adapter_workspace_bytes":2048,"chunk_bytes":512,"chunks":16,"header_bytes":256,"metadata_bytes":128,"metadata_depth":4,"metadata_nodes":16,"parse_depth":16,"parse_nodes":256,"parse_work":8192,"request_bytes":1024,"response_bytes":2048,"unsettled_slots":4},"observations":["provider_request_id","provider_reported_model_id","finish_reason","input_tokens","output_tokens","provider_metadata"],"operation":{"endpoint":"https://fixture.invalid/systemone","method":"POST","streaming":false},"probability":{"source":"native","validation_profile_cid":"sha256:55dae6c0400f1d8da79714cd232f94c2fa05334078f86278244e1c6935ff3e7f"},"self_cid":"sha256:64b531b43e324288e7a5c22aa18beef63bb5bede72a83cea25b656f0347969b5","task":{"contract_cid":"sha256:def45fa15b898ea3ae17c7920d24ea8c11af6cfc7dee7b5a39ef7566d5e96d4e","input_schema_cid":"sha256:3b945d01674c1d9006497d459e110bfde9e836e5686fcca3b6dd1fc7b82f9466","kind":"decision","output_schema_cid":"sha256:4ce8bfaf60dd4fe01d0f7df2cc73fb8303c9daef9c06adb09e72385be34ff3f9"},"version":"actql-model-response-profile/0.1"}
  let profile = @environment.read_model_response_profile(
    @utf8.encode(profile_wire),
    "sha256:64b531b43e324288e7a5c22aa18beef63bb5bede72a83cea25b656f0347969b5",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 100, },
    100000,
  ).unwrap()
  let installation = {
    ..native_plan_installation(),
    builder_id: "actql/native-portable-http",
    codec_id: "actql/typesafe-decision-envelope",
    validator_id: "actql/typesafe-decision-envelope",
    sdk: None,
  }
  let configuration =
    #|{"adapter_kind":"portable-http","api_mode":"typesafe-decision","credential_ref":"file:jev.secret","endpoint":"https://fixture.invalid/systemone","model_id":"jev-latest","provider_id":"models/fixture","selector":"fixture-native"}
  let binding = @publication_host.issue_client_model_provider_binding(
    "models/fixture", "{}", "{}", configuration,
  ).unwrap()
  let selected : ResolvedStructuredModel = {
    selector: "fixture-native",
    model_id: "jev-latest",
    adapter_kind: "portable-http",
    api_mode: "typesafe-decision",
    endpoint: installation.endpoint,
  }
  let provider = admit_original_model_http_provider(
    install_async_model_provider("models/fixture").unwrap(),
    binding,
    configuration,
    selected,
    profile,
    basis.execution,
    basis.dependencies,
    installation,
  ).unwrap()
  (provider, request, installation, calls)
}

///|
test "Decision HTTP preserves native options, binds the prepared bytes and decodes typed answers" {
  let (provider, request, installation, calls) = decision_http_fixture()
  assert_true(@environment.model_task_generation_config(request.task) is None)
  let mode = portable_model_http_mode("typesafe-decision").unwrap()
  assert_true(mode.generation() is None)
  assert_true(
    physical_equal(
      provider.decision_probability().unwrap(),
      mode.decision().unwrap().probability,
    ),
  )
  assert_eq(mode.route().headers.credential_name(), "authorization")
  assert_eq(mode.route().headers.credential_prefix(), "Bearer ")
  assert_true(
    portable_generation_http_profile_mode(provider.capability.profile) is None,
  )
  let prepared = prepare_model_http_chat_request(
    provider, request, installation, 100,
  ).unwrap()
  let (endpoint, profile, body) = prepared_model_http_chat_material(
    prepared, request, provider,
  ).unwrap()
  assert_eq(endpoint, "https://fixture.invalid/systemone")
  assert_true(physical_equal(profile, provider.capability.profile))
  let expected =
    #|{"model":"jev-latest","state":{"text":"other\r\n😀"},"questions":{"q0000000000":{"criteria":{"o0000000000":"toString","o0000000001":"__proto__","o0000000002":"constructor"},"instructions":"Choose a routing label.\r\né","type":"choice"},"q0000000001":{"criteria":["low","medium","high"],"instructions":"Score the state.","type":"score"},"q0000000002":{"instructions":"P(true) for eligibility.","type":"noul"}}}
  assert_eq(body, @utf8.encode(expected))
  let original = prepared.decision.unwrap()
  assert_true(native_decision_request_wires(original) is None)
  let amounts : @resources.QuantityAmounts = {
    tokens: 128L,
    cost_units: 0L,
    duration_ms: 1000L,
  }
  let invoked = Ref(0)
  let start = _ => {
    invoked.val += 1
    None
  }
  for measured_transfer in [false, true] {
    let plan = prepared_model_http_chat_plan(
      prepared,
      installation,
      amounts,
      start,
      measured_transfer~,
    ).unwrap()
    assert_eq(plan.wire_bytes, body.length().to_int64())
    assert_true(
      plan.invocation.matches_decision(original, provider.original, request),
    )
    let second = prepare_model_http_chat_request(
      provider, request, installation, 100,
    ).unwrap()
    assert_false(
      plan.invocation.matches_decision(
        second.decision.unwrap(),
        provider.original,
        request,
      ),
    )
    assert_true(
      prepared_model_http_chat_plan(
        { ..prepared, body: b"{}", },
        installation,
        amounts,
        start,
        measured_transfer~,
      )
      is Err(InvalidProvider),
    )
  }
  let (wire, _) = project_native_decision_answers(
    original,
    provider.original,
    request,
    native_answer_fixture_source(native_answer_fixture_wire()),
    2048,
    256,
    16,
    8192,
  ).unwrap()
  let expected_answers =
    #|{"__proto__":{"choice":"__proto__","probabilities":[{"option":"toString","probability":0.33},{"option":"__proto__","probability":0.33},{"option":"constructor","probability":0.33}]},"constructor":{"probabilities":[{"level":0,"probability":0},{"level":1,"probability":0.5},{"level":2,"probability":0.5}],"score":1.5},"enabled":{"probability":0.25}}
  assert_eq(wire, expected_answers)
  assert_true(
    native_answer_child_finish(
      native_answer_child_fixture(original, wire, 8192),
      request.task,
    )
    is Ok(_),
  )
  retire_native_decision_request(original)
  assert_true(
    prepared_model_http_chat_plan(prepared, installation, amounts, start)
    is Err(InvalidProvider),
  )
  assert_eq(invoked.val, 0)
  assert_eq(calls(), 0)
}

///|
test "a Decision contract cannot lend its probability to a different mode or adapter" {
  let (provider, _, installation, calls) = decision_http_fixture()
  let selected = provider.capability
  for
    (adapter_kind, api_mode) in [
      ("portable-http", "responses"),
      ("portable-http", "fixture-judgment"),
      ("fixture-sdk", selected.resolved.api_mode),
    ] {
    let configuration =
      $|{"adapter_kind":"\{adapter_kind}","api_mode":"\{api_mode}","endpoint":"https://fixture.invalid/systemone","model_id":"\{selected.resolved.model_id}","provider_id":"models/fixture","selector":"fixture-native"}
    let binding = @publication_host.issue_client_model_provider_binding(
      "models/fixture", "{}", "{}", configuration,
    ).unwrap()
    let alternate = register_structured_model_capability(
      selected.provider,
      binding,
      configuration,
      { ..selected.resolved, adapter_kind, api_mode, },
      selected.profile,
      true,
      true,
    ).unwrap()
    assert_true(alternate.decision_probability() is None)
    assert_true(
      bind_admitted_structured_model_provider(
        alternate,
        provider.original,
        installation,
      )
      is Err(UnsupportedAdapter),
    )
  }
  assert_eq(calls(), 0)
}

///|
test "Decision HTTP shares one bounded writer and requires the complete installation before projection" {
  let (provider, request, installation, calls) = decision_http_fixture()
  for
    foreign in [
      native_plan_installation(),
      { ..installation, completion_basis: "generation_finish", },
      { ..installation, streaming: true, },
      { ..installation, endpoint: "https://foreign.invalid/systemone", },
      { ..installation, codec_id: "fixture/foreign-decision", },
      {
        ..installation,
        codec_id: portable_model_http_mode("responses").unwrap().route().codec_id,
      },
    ] {
    assert_false(model_http_chat_installation_matches(provider, foreign))
    assert_true(
      start_model_http_chat_request_projection(provider, request, foreign, 100)
      is Err(ForeignRequest),
    )
  }
  let child = start_model_http_chat_request_projection(
    provider, request, installation, 100,
  ).unwrap()
  assert_true(advance_model_http_chat_request_projection(child) is Ok(None))
  retire_model_http_chat_request_projection(child)
  assert_true(
    advance_model_http_chat_request_projection(child) is Err(ForeignRequest),
  )
  let mode = portable_model_http_mode("typesafe-decision")
    .unwrap()
    .decision()
    .unwrap()
  let start = (bytes, nodes, depth, work) => {
    start_decision_projection(
      provider.original,
      request,
      bytes,
      nodes,
      depth,
      100,
      work,
      Some((mode.request, "jev-latest")),
    ).unwrap()
  }
  let cursor = start(1024, 256, 16, 8192)
  let value = native_projection_run(cursor, 1)
  guard value.payload is Some(HttpBody(body)) else { fail("missing HTTP body") }
  let work = native_decision_projection_work(cursor)
  retire_native_decision_projection(cursor)
  let exact = start(body.length(), 256, 16, work)
  assert_true(native_projection_run(exact, 1).payload is Some(HttpBody(_)))
  retire_native_decision_projection(exact)
  for
    short in [
      start(body.length() - 1, 256, 16, work),
      start(1024, 256, 16, work - 1),
      start(1024, 3, 16, work),
      start(1024, 256, 2, work),
    ] {
    for _ in 0..<(work + 1) {
      match advance_native_decision_projection(short) {
        Ok(None) => continue
        Err(Limit) => break
        _ => fail("incomplete HTTP funding admitted a request")
      }
    } nobreak {
      fail("projection never reached refusal")
    }
    retire_native_decision_projection(short)
  }
  let profile = provider.capability.profile
  let unit = model_http_chat_preflight_capacity(profile, 100).unwrap()
  assert_true(@relation.execution_capacity_retained_bytes(unit) > 1024L)
  assert_true(
    @relation.execution_capacity_execution_bytes(unit) >
    @relation.execution_capacity_retained_bytes(unit),
  )
  assert_true(model_http_chat_preflight_capacity(profile, 0) is None)
  assert_eq(calls(), 0)
}
