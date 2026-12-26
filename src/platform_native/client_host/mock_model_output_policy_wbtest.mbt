///|
test "Mock output policy retains the same Task at two receiving occurrences" {
  let cid = "sha256:" + "a".repeat(64)
  let other = "sha256:" + "b".repeat(64)
  let inputs =
    $|[{"classification":"internal","input_index":0,"producer_stage":1,"producer_step":1,"producer_task_cid":"\{other}","producer_binding_cid":"\{cid}","producer_profile_cid":"\{cid}","producer_schema_cid":"\{cid}","receiving_binding_cid":"\{cid}"}]
  let identity =
    $|"receiving_task_cid":"\{cid}","receiving_profile_cid":"\{cid}"
  let first =
    $|{"receiving_stage":2,"receiving_step":1,\{identity},"inputs":\{inputs}}
  let second_inputs = inputs
    .replace(old="\"producer_stage\":1", new="\"producer_stage\":2")
    .replace(old=other, new=cid)
  let second =
    $|{"receiving_stage":3,"receiving_step":1,\{identity},"inputs":\{second_inputs}}
  let version = "\"version\":\"actql-local-model-output-policy/0.1\""
  let wire =
    $|{\{version},"receivers":[\{first},\{second}]}
  let legacy =
    $|{\{version},\{identity},"inputs":\{inputs}}
  let limits = @host.client_local_model_task_limits().bodies
  let body = @utf8.encode(wire)
  assert_true(native_model_output_policy_valid(body, limits))
  let cursor = native_model_output_policy_cursor(body, limits).unwrap()
  let funded = []
  guard read_native_mock_output_policy(cursor, 2, units => {
      funded.push(units)
      true
    })
    is Some(ByOccurrence(policies)) else {
    fail("the same Task must be selectable at both receiving occurrences")
  }
  assert_eq(policies.length(), 2)
  for (stage, producer) in [(2, other), (3, cid)] {
    let policy = policies.get((stage, 1)).unwrap()
    assert_eq(policy.receiving_task, cid)
    assert_eq(policy.declarations[0].task, producer)
    assert_eq(policy.declarations[0].stage, stage - 1)
  }
  assert_eq(funded.length(), 3)
  assert_true(read_native_mock_output_policy(cursor, 1, _ => true) is None)
  let mut reservations = 0
  assert_true(
    read_native_mock_output_policy(cursor, 2, _ => {
      reservations += 1
      reservations < 3
    })
    is None,
  )
  assert_eq(reservations, 3)
  assert_true(native_model_output_policy_valid(@utf8.encode(legacy), limits))
  assert_true(read_native_model_output_policy(cursor, 2) is None)
  for
    invalid in [
      wire.replace(old=second, new=first),
      wire.replace(
        old=second,
        new=second.replace(old="\"receiving_step\":1,", new=""),
      ),
      wire.replace(old="\"receivers\":", new="\"inputs\":[],\"receivers\":"),
      wire.replace(old="\"internal\"", new="\"unknown\""),
    ] {
    assert_false(
      native_model_output_policy_valid(@utf8.encode(invalid), limits),
    )
  }
}
