///|
test "confirmed Raw classifies non-UTF8 on the original Call without another send" {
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
  let (_, _, _, content, count) = @publication.model_raw_response_store_binding(
    bound,
  )
  assert_eq(
    content, "sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08",
  )
  assert_eq(count, 4)
  assert_true(save.belongs_to_call(original.call))
  assert_false(save.belongs_to_call(other.call))
  let response = @publication.model_raw_response_value(bound)
  // The physical Store's confirmation is supplied by the fixture. Actual
  // Store readback checks its own original wire before invoking this issuer.
  let receipt = @model.acknowledge_saved_model_raw_capture(save).unwrap()
  assert_true(
    physical_equal(
      @model.acknowledge_saved_model_raw_capture(save).unwrap(),
      receipt,
    ),
  )
  assert_true(
    @model.model_saved_raw_receipt_matches(receipt, original.call, response),
  )
  assert_false(
    @model.model_saved_raw_receipt_matches(receipt, other.call, response),
  )
  let outcome = @model.model_saved_http_chat_outcome(receipt, bytes, 1L, 4L).unwrap()
  guard outcome
    is PhysicalMeasuredHttp(
      saved,
      1L,
      4L,
      PhysicalRejected(SchemaInvalid, usage),
    ) else {
    abort("Invalid UTF8 must be rejected after Raw confirmation")
  }
  assert_true(physical_equal(saved, receipt))
  assert_true(usage.input_tokens is None && usage.output_tokens is None)
  original.available.val = false
  assert_true(
    @model.acknowledge_saved_model_raw_capture(save)
    is Err(Capture(UnavailableSelection)),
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
