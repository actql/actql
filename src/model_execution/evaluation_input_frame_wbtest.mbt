///|
test "the typed input frame measures and emits the same bounded original without sending" {
  let (_, request, calls) = openai_projection_fixture()
  let expected =
    #|{"model_task_contract_cid":"sha256:35db189b1ef0b8e41d799f6aa6420dc1acaf572afc290a2e28873e191ed01d4f","model_call_slot_cid":"sha256:1111111111111111111111111111111111111111111111111111111111111111","semantic_request_cid":"sha256:2222222222222222222222222222222222222222222222222222222222222222","input_contract":{"additional_properties":false,"fields":{"absent":{"nullable":true,"type":"boolean"},"amount":{"nullable":false,"precision":20,"scale":2,"type":"decimal"},"text":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"output_contract":{"additional_properties":false,"fields":{"answer":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"key":[],"key_contracts":[],"inputs":{"absent":null,"amount":"9007199254740993.00","text":"é\r\n😀"}}
  let bytes = @utf8.encode(expected).length()
  for limit in [bytes, 65536] {
    let layout = client_program_model_request_input_frame_geometry(
      request, limit,
    ).unwrap()
    assert_eq(layout.bytes, bytes)
    assert_eq(
      client_program_model_request_input_frame_bounded(request, limit),
      Some(expected),
    )
  }
  for limit in [0, bytes - 1, 65537] {
    assert_true(
      client_program_model_request_input_frame_geometry(request, limit)
      is Err(_),
    )
    assert_true(
      client_program_model_request_input_frame_bounded(request, limit) is None,
    )
  }
  assert_eq(calls(), 0)
}
