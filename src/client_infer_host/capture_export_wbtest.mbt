///|
fn captured_model_fixture() -> (
  Execution,
  @model.VerifiedModelCapture,
  Ref[Int32],
) raise {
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
  assert_true(acquire_capture(active) is None)
  assert_true(fixture_finish(active) is Complete(_, ..))
  (active, acquire_capture(active).unwrap(), calls)
}

///|
fn capture_export_limits() -> @model.ModelCaptureExportLimits {
  {
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
    max_chunk_bytes: 65536,
    max_work: 10000,
  }
}

///|
test "formal capture export retains checked raw response and owner through cleanup" {
  let (original, saved, calls) = captured_model_fixture()
  let limits = capture_export_limits()
  let stream = @model.start_model_capture_export(saved, limits).unwrap()
  assert_true(@model.release_verified_model_capture(saved))
  assert_true(!cleanup(original).unwrap())
  assert_true(@model.model_capture_export_identity(stream) is None)
  let wire = StringBuilder()
  let mut last = 0L
  let mut done = false
  for _ in 0..<1000 {
    let (terminal, chunk, work) = @model.advance_model_capture_export(stream, 1).unwrap()
    assert_eq(work - last, 1L)
    last = work
    wire.write_string(chunk)
    if terminal {
      done = true
      break
    }
    assert_true(@model.model_capture_export_identity(stream) is None)
  }
  assert_true(done)
  let body = wire.to_string()
  let admitted = @publication.admit_run_evidence_value(
    "model_capture_bundle",
    body,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let (bytes, nodes, depth) = @publication.run_evidence_value_wire_usage(
    admitted,
  ).unwrap()
  let identity = @model.model_capture_export_identity(stream).unwrap()
  assert_eq(bytes, @utf8.encode(body).length())
  assert_true(nodes > 0 && depth > 0)
  assert_eq(@publication.run_evidence_value_json(admitted), body)
  assert_eq(@publication.run_evidence_value_identity(admitted), identity)
  assert_true(body.contains("\"version\":\"actql-model-capture-bundle/0.1\""))
  assert_true(
    body.contains("\"structured_response\":{\"reason\":null,\"risk\":\"high\"}"),
  )
  assert_true(body.contains("\"bundle_cid\":\"" + identity + "\""))
  assert_true(!cleanup(original).unwrap())
  assert_true(@model.cleanup_model_capture_export(stream).unwrap())
  assert_true(@model.cleanup_model_capture_export(stream).unwrap())
  assert_true(@model.model_capture_export_identity(stream) is None)
  assert_true(cleanup(original).unwrap())
  assert_eq(calls.val, 1)
}

///|
test "capture export stop and limit failure do not issue a completed bundle" {
  for stop in [true, false] {
    let (original, saved, calls) = captured_model_fixture()
    let limits = capture_export_limits()
    let stream = @model.start_model_capture_export(saved, {
      ..limits,
      max_work: 2,
    }).unwrap()
    assert_true(@model.release_verified_model_capture(saved))
    assert_true(!@model.advance_model_capture_export(stream, 1).unwrap().0)
    if stop {
      assert_true(@model.cancel_model_capture_export(stream))
      assert_true(!@model.cleanup_model_capture_export(stream).unwrap())
      assert_true(
        @model.advance_model_capture_export(stream, 1) is Err(@model.Cancelled),
      )
    } else {
      assert_true(!@model.advance_model_capture_export(stream, 1).unwrap().0)
      assert_true(
        @model.advance_model_capture_export(stream, 1) is Err(@model.WorkLimit),
      )
    }
    assert_true(@model.model_capture_export_identity(stream) is None)
    assert_true(!cleanup(original).unwrap())
    assert_true(@model.cleanup_model_capture_export(stream).unwrap())
    assert_true(cleanup(original).unwrap())
    assert_eq(calls.val, 1)
  }
}
