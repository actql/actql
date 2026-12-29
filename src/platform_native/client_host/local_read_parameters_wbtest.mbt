///|
fn read_parameters_fixture(
  name : String,
  wire : String,
  account_body~ : Bytes = policy_account_original,
) -> (NativeLocalHostConnection, NativeLocalReadPolicyBinding) {
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(root).unwrap()
  let file = name + ".read.json"
  let writer = parent.create_writer(name + ".read.stage", 65536L).unwrap()
  writer.append(@utf8.encode(wire)).unwrap()
  writer.seal(file).unwrap() |> ignore
  let host = policy_host_fixture(name, files=[file], account_body~)
  let binding = host
    .bind_result_read_policy(epoch_test_crypto(), file, "operator", "cli")
    .unwrap()
  (host, binding)
}

///|
test "Native disclosure parameters preserve exact adopted purpose and ceiling without a read" {
  let wire = local_read_original_wire.replace_all(
    old="\"purpose\":\"inspection\"",
    new="\"purpose\":\"export\\u0301\\n\"",
  )
  let (host, binding) = read_parameters_fixture("read-parameters-exact", wire)
  let parameters = binding.disclosure_parameters()
  host.close().unwrap()
  let parameters = parameters.unwrap()
  assert_eq(parameters.purpose, "export\u0301\n")
  assert_eq(parameters.max_output_bytes, 65536)
  let retained = binding.disclosure_parameters().unwrap()
  assert_eq(retained.purpose, parameters.purpose)
  assert_eq(retained.max_output_bytes, parameters.max_output_bytes)
  assert_true(binding.require_current() is Err(Adoption(_)))
}

///|
test "Native disclosure parameters retain metadata while current rejects identical replacement generation" {
  let (disabled, binding) = read_parameters_fixture(
    "read-parameters-disabled",
    local_read_original_wire.replace_all(
      old="\"enabled\":true",
      new="\"enabled\":false",
    ),
  )
  let refusal = binding.disclosure_parameters()
  disabled.close().unwrap()
  assert_true(refusal is Err(Disabled))
  let name = "read-parameters-generation"
  let (host, binding) = read_parameters_fixture(name, local_read_original_wire)
  let before = binding.disclosure_parameters()
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(root).unwrap()
  let file = name + ".read.json"
  let generation = parent.inspect_generation(file).unwrap().unwrap()
  parent.reclaim_generation(file, generation).unwrap()
  let writer = parent
    .create_writer(name + ".replacement.stage", 65536L)
    .unwrap()
  writer.append(@utf8.encode(local_read_original_wire)).unwrap()
  writer.seal(file).unwrap() |> ignore
  let replaced = binding.disclosure_parameters().unwrap()
  let current = binding.require_current()
  host.close().unwrap()
  let before = before.unwrap()
  assert_eq(before.purpose, "inspection")
  assert_eq(replaced.purpose, before.purpose)
  assert_eq(replaced.max_output_bytes, before.max_output_bytes)
  assert_true(current is Err(Adoption(_)))
}

///|
test "Native disclosure metadata never substitutes for current RunRead or original expiry" {
  let account_body = @utf8.decode(policy_account_original).replace_all(
    old="[\"read\",\"submit\"]",
    new="[\"submit\"]",
  )
  let (host, binding) = read_parameters_fixture(
    "read-parameters-not-permission",
    local_read_original_wire,
    account_body=@utf8.encode(account_body),
  )
  let parameters = binding.disclosure_parameters().unwrap()
  let scope = host
    .authority_scope_cid("operator", "cli", epoch_test_crypto())
    .unwrap()
  let (original, _, _, definition) = journal_test_run(
    "parameters-request",
    "parameters-run",
    scope~,
  )
  let request : @result_access.NativeResultAccessRequest = {
    namespace_id: "original-namespace",
    authority_scope_cid: scope,
    run_definition_cid: @publication.publication_contract_identity(definition),
    principal_id: "operator",
    purpose: parameters.purpose,
    result_name: "answer",
    format: "jsonl",
    attempt_id: "explicit-read",
  }
  let denied = binding.authorize_read_request(
    original,
    request,
    "2026-10-11T00:00:00.000Z",
    max_output_bytes=Some(parameters.max_output_bytes),
  )
  let expired = binding.authorize_read_request(
    original,
    request,
    "2026-10-12T00:00:00.000Z",
    max_output_bytes=Some(parameters.max_output_bytes),
  )
  host.close().unwrap()
  assert_eq(parameters.purpose, "inspection")
  assert_eq(parameters.max_output_bytes, 65536)
  assert_true(denied is Err(Journal(AuthorizationDenied)))
  assert_true(expired is Err(PolicyExpired))
}

///|
test "selected Native Result output ceiling backs complete long rows without weakening a smaller ceiling" {
  let (host, binding) = read_parameters_fixture(
    "read-parameters-geometry", local_read_original_wire,
  )
  assert_eq(
    binding.saved_result_delivery_geometry(16777216L).row.wire_bytes,
    16777216,
  )
  assert_eq(
    binding.saved_result_delivery_geometry(33554432L).row.wire_bytes,
    33554432,
  )
  assert_eq(
    binding.saved_result_delivery_geometry(32768L).row.wire_bytes,
    32768,
  )
  let row = "{\"text\":\"" + "a".repeat(524288) + "\"}"
  let payload = @utf8.encode("[" + row + "]")
  for admitted in [true, false] {
    let selected = if admitted { 16777216L } else { 32768L }
    let geometry = binding.saved_result_delivery_geometry(selected)
    assert_eq(geometry.chunk_bytes, 16384)
    let frames = @publication.prepare_durable_result_row_frames(
      payload.length().to_int64(),
      1,
      geometry.row.wire_bytes,
      8,
      geometry.chunk_bytes,
    ).unwrap()
    let mut offset = 0
    let rows : Array[String] = []
    let mut refused = false
    while offset < payload.length() {
      let end = Int32::min(payload.length(), offset + geometry.chunk_bytes)
      match
        @publication.feed_durable_result_row_frames(
          frames,
          payload[offset:end].to_owned(),
        ) {
        Ok(next) =>
          for row in next {
            rows.push(row)
          }
        Err(@publication.DurableRowFrameRowSizeLimit) => {
          refused = true
          break
        }
        Err(_) =>
          fail(
            "the original durable row framer must preserve its typed refusal",
          )
      }
      offset = end
    }
    if admitted {
      assert_false(refused)
      assert_eq(rows, [row])
      assert_eq(
        @publication.finish_durable_result_row_frames(frames),
        Ok({ bytes: payload.length().to_int64(), rows: 1, }),
      )
    } else {
      assert_true(refused)
      assert_eq(rows, [])
    }
  }
  let (request, rows) = binding
    .saved_result_delivery_request(
      "operator",
      "answer",
      purpose => "attempt-" + purpose,
      "jsonl",
      max_output_bytes=Some(32768L),
    )
    .unwrap()
  assert_eq(request.attempt_id, "attempt-inspection")
  assert_eq(request.max_output_bytes, Some(32768L))
  assert_eq(rows.row.wire_bytes, 32768)
  assert_eq(rows.row.nodes, 16384)
  assert_eq(rows.row.depth, 64)
  assert_eq(rows.limits.nodes, 8192)
  assert_true(
    binding.saved_result_delivery_request(
      "operator",
      "answer",
      _ => "too-wide",
      "jsonl",
      max_output_bytes=Some(65537L),
    )
    is Err(SelectionMismatch),
  )
  host.close().unwrap()
}
