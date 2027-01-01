///|
test "fixed input Evidence quotes the original physical call set before any send" {
  let calls = Ref(0)
  let current = Ref(evidence_account(@authorization.Allow))
  let now = Ref("2026-10-02T00:00:00.000Z")
  let egress = Ref(Some(egress_fixture_observation()))
  let (active, prepared, _, _) = entry_gate_fixture(
    calls,
    current,
    now,
    egress,
    configure=active => {
      guard active.source is Physical(provider) else {
        abort("physical fixture")
      }
      bind_quantity_capacity(active, fixture_quantity_capacity(66L, 1000L)).unwrap()
      bind_physical_preflight(active, request => {
        Ok({
          advance: () => {
            @model.model_physical_request_plan(
              request,
              1000L,
              { tokens: 33L, cost_units: 0L, duration_ms: 500L, },
              () => {
                @model.model_provider_synchronous_invoke(provider).unwrap()(
                  request,
                )
              },
              evidence={
                rendered_input: "é\r\n" + request.slot.to_string(),
                context_manifest: "{\"known\":[]}",
              },
            ).map(plan => @model.PreflightPrepared(plan))
          },
          cleanup: () => true,
        })
      }).unwrap()
    },
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let audience : @publication_host.ClientModelEvaluationAudience = {
    authority_scope_cid: "sha256:" + "a".repeat(64),
    target: "risk",
    destination: "local:fixture",
    policy_cid: "sha256:" + "b".repeat(64),
    max_bytes: 8192,
  }
  let evidence = prepare_client_model_evaluation_input(prepared, audience).unwrap()
  let meter = @encode.measuring_writer(8192, 128, 8)
  evidence.emit(scope, meter)
  let (size, _, _) = @encode.observed_writer_usage(meter)
  // The saved permission itself is part of the measured Evidence wire.
  let bounded = prepare_client_model_evaluation_input(prepared, {
    ..audience,
    max_bytes: size,
  }).unwrap()
  let meter = @encode.measuring_writer(size, 128, 8)
  bounded.emit(scope, meter)
  let (bounded_size, _, _) = @encode.observed_writer_usage(meter)
  assert_true(
    prepare_client_model_evaluation_input(prepared, {
      ..audience,
      max_bytes: bounded_size,
    })
    is Some(_),
  )
  assert_true(
    prepare_client_model_evaluation_input(prepared, {
      ..audience,
      max_bytes: bounded_size - 1,
    })
    is None,
  )
  let writer = @encode.writer(size, 128, 8)
  evidence.emit(scope, writer)
  guard @json.parse(@encode.finish(writer)) is Object(fields) &&
    fields.get("inputs") is Some(Array(items)) else {
    abort("original slots must be ordered")
  }
  assert_eq(items.length(), 2)
  for ordinal, item in items {
    guard item is Object(entry) else { abort("original slot fields required") }
    let (slot, _, semantic) = @publication.model_invocation_scope_slot(
      scope, ordinal,
    ).unwrap()
    assert_eq(entry.get("modelCallSlotCid"), Some(Json::string(slot)))
    assert_eq(entry.get("fixedRequestCid"), Some(Json::string(semantic)))
    assert_eq(
      entry.get("renderedInput"),
      Some(Json::string("é\r\n" + ordinal.to_string())),
    )
    assert_eq(
      entry.get("contextManifest"),
      Some(Json::string("{\"known\":[]}")),
    )
  }
  let intent = @publication_host.prepare_client_submitted_intent(
    (
      #|{"kind":"aql","input":{"format":"sql","text":"SELECT 1"},"parameters":null}
    ),
    65536,
    4096,
    64,
  ).unwrap()
  let exported = export_original_model_captured_input(active, prepared).unwrap()
  let largest_funded = Ref(0)
  let captured = seal_original_model_captured_input(
    active,
    prepared,
    intent,
    exported,
    (bytes, _, _) => {
      largest_funded.val = Int32::max(largest_funded.val, bytes)
      true
    },
    evaluation=Some(evidence),
  ).unwrap()
  assert_eq(largest_funded.val, captured.body.length())
  assert_true(captured.matches(active, prepared, intent))
  let other_intent = @publication_host.prepare_client_submitted_intent(
    (
      #|{"kind":"aql","input":{"format":"sql","text":"SELECT 2"},"parameters":null}
    ),
    65536,
    4096,
    64,
  ).unwrap()
  assert_false(captured.matches(active, prepared, other_intent))
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let original = @publication_host.read_client_retained_model_input(
    captured.body,
    scope_cid,
    captured.receipt,
    () => true,
  ).unwrap()
  let saved = original.evaluation.unwrap()
  assert_eq(saved.max_bytes_for(scope, audience), Some(8192))
  assert_eq(
    saved.max_bytes_for(scope, { ..audience, max_bytes: 16384, }),
    Some(8192),
  )
  assert_eq(
    saved.max_bytes_for(scope, { ..audience, max_bytes: 4096, }),
    Some(4096),
  )
  assert_eq(
    saved.original_at(scope, audience, 1),
    Some(("é\r\n1", "{\"known\":[]}")),
  )
  assert_true(saved.original_at(scope, audience, 2) is None)
  for
    foreign in [
      { ..audience, authority_scope_cid: "sha256:" + "c".repeat(64), },
      { ..audience, destination: "local:other", },
      { ..audience, policy_cid: "sha256:" + "d".repeat(64), },
      { ..audience, target: "other", },
      { ..audience, max_bytes: 1, },
    ] {
    assert_true(saved.original_at(scope, foreign, 0) is None)
  }
  assert_true(
    @publication_host.read_client_retained_model_input(
      captured.body,
      scope_cid,
      captured.receipt,
      () => false,
    )
    is Err(_),
  )
  let omitted = seal_original_model_captured_input(
    active,
    prepared,
    intent,
    exported,
    (_, _, _) => true,
  ).unwrap()
  let ordinary = @publication_host.read_client_retained_model_input(
    omitted.body,
    scope_cid,
    omitted.receipt,
    () => true,
  ).unwrap()
  assert_true(ordinary.evaluation is None)
  assert_false(ordinary.has_evaluation_original)
  assert_eq(ordinary.rows, original.rows)
  let snapshot = @json.parse(@utf8.decode(captured.body))
  guard snapshot is Object(original_fields) &&
    original_fields.get("evaluation") is Some(Object(saved_fields)) else {
    abort("expected the saved optional evaluation")
  }
  saved_fields.remove("maxBytes") |> ignore
  let bytes = @utf8.encode(snapshot.stringify())
  let receipt = @publication_host.client_model_captured_input_receipt(
    captured.receipt.run_id,
    captured.receipt.run_definition_cid,
    bytes,
  )
  let without_limit = @publication_host.read_client_retained_model_input(
    bytes,
    scope_cid,
    receipt,
    () => true,
  ).unwrap()
  assert_true(without_limit.has_evaluation_original)
  assert_true(without_limit.evaluation is None)
  assert_eq(without_limit.input_binding, original.input_binding)
  assert_eq(without_limit.rows, original.rows)
  assert_true(
    seal_original_model_captured_input(
      active,
      prepared,
      intent,
      exported,
      (bytes, _, _) => bytes < largest_funded.val,
      evaluation=Some(evidence),
    )
    is Err(_),
  )
  assert_eq(calls.val, 0)
  assert_true(cancel(active))
  assert_true(prepare_client_model_evaluation_input(prepared, audience) is None)
}
