///|
// The physical Store supplies authenticated plaintext. Here the actual
// Common port receives independent Base64 vectors for the original bytes.
test "Raw readback checks the original Call and CID on every read without another send" {
  let original = raw_save_fixture(measured=true)
  let other = raw_save_fixture(measured=true)
  let bytes = b"{\xc3(}"
  let save = @model.observe_model_raw_capture_body(
    original.call,
    original.registration,
    bytes,
    200,
    true,
    original.now.val,
    @sha.digest,
  ).unwrap()
  let bound = @model.model_raw_capture_save_binding(save)
  let (semantic, _, descriptor, content, count) = @publication.model_raw_response_store_binding(
    bound,
  )
  assert_eq(
    content, "sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08",
  )
  assert_eq(count, 4)
  let expected = @utf8.encode(descriptor + "\ne8MofQ==")
  let limit = expected.length()
  let prepare = (call, body, capacity) => {
    @model.model_raw_capture_save_portable_input(save, call, body, capacity)
  }
  let read = (call, body, capacity) => {
    @model.acknowledge_portable_model_raw_readback(save, call, body, capacity)
  }
  assert_true(prepare(other.call, bytes, limit) is Err(ForeignCall))
  assert_true(prepare(original.call, bytes, limit - 1) is Err(ResponseLimit))
  assert_true(
    prepare(original.call, b"{\xc3(]", limit)
    is Err(
      Evidence(RunEvidenceReferenceMismatch("model_raw_response.content_cid")),
    ),
  )
  let (plain, aad) = prepare(original.call, bytes, limit).unwrap()
  assert_eq(plain, expected)
  assert_eq(
    aad,
    @utf8.encode(
      "actql-private-publication-evidence/0.1\u0000model_raw_response\u0000" +
      semantic,
    ),
  )
  let response = @publication.model_raw_response_value(bound)
  let receipts = []
  for _ in 0..<2 {
    assert_true(read(other.call, plain, limit) is Err(ForeignCall))
    assert_true(read(original.call, plain, limit - 1) is Err(ResponseLimit))
    for
      changed in [
        descriptor.replace(old="\"http_status\":200", new="\"http_status\":201") +
        "\ne8MofQ==",
        descriptor + "\ne8MoXQ==",
        descriptor + "\ne8Mo",
        descriptor + "\ne8MofR==",
      ] {
      assert_true(
        read(original.call, @utf8.encode(changed), limit)
        is Err(
          Evidence(
            RunEvidenceReferenceMismatch("model_raw_response.content_cid"),
          ),
        ),
      )
    }
    let (receipt, restored) = read(original.call, plain, limit).unwrap()
    assert_eq(restored, bytes)
    assert_true(
      @model.model_saved_raw_receipt_matches(receipt, original.call, response),
    )
    assert_false(
      @model.model_saved_raw_receipt_matches(receipt, other.call, response),
    )
    receipts.push(receipt)
  }
  assert_true(physical_equal(receipts[0], receipts[1]))
  // The exact saved non-UTF8 body remains evidence, never a decoded answer.
  let outcome = @model.portable_model_saved_http_outcome(
    save,
    original.call,
    plain,
    limit,
    1L,
    4L,
  ).unwrap()
  guard outcome
    is PhysicalMeasuredHttp(
      saved,
      1L,
      4L,
      PhysicalRejected(SchemaInvalid, usage),
    ) else {
    abort("Invalid UTF8 must be rejected after Raw confirmation")
  }
  assert_true(physical_equal(saved, receipts[0]))
  assert_true(usage.input_tokens is None && usage.output_tokens is None)
  original.available.val = false
  assert_true(
    read(original.call, plain, limit) is Err(Capture(UnavailableSelection)),
  )
  assert_true(
    @model.model_saved_raw_receipt_matches(saved, original.call, response),
  )
  assert_eq(@publication.model_raw_response_store_binding(bound).3, content)
  original.available.val = true
  original.response.val = @model.PhysicalIoQuiescent(original.call, outcome)
  original.ready.val = true
  guard fixture_finish(original.active, initial_work=original.work)
    is Settling(0, ..) else {
    abort("Expected the original rejected response to settle once")
  }
  let settlement = call_settlement(original.active).unwrap()
  assert_true(
    physical_equal(
      @model.model_call_settlement_failure_raw(settlement).unwrap(),
      bound,
    ),
  )
  assert_true(acquire_output(original.active) is None)
  assert_true(@model.acknowledge_model_call_settlement(settlement))
  async_io_stop_and_cleanup(original.active)
  assert_eq(original.calls.val, 1)
  structured_fixture_finish_unknown(other)
}
