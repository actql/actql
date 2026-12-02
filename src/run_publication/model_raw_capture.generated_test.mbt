// Generated from independent model-raw-capture corpus.

///|
test "private Host raw capture selection" {
  let body = "{\"available_until\":\"2026-10-12T01:00:00.000Z\",\"clock_contract_cid\":\"sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479\",\"delete_by\":\"2026-10-12T02:00:00.000Z\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"extension_ceiling_at\":\"2026-10-12T02:00:00.000Z\",\"metadata_delete_by\":\"2026-10-12T03:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895\",\"model_task_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"purpose\":\"model_raw_capture\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"retention_contract_cid\":\"sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"selected_at\":\"2026-10-12T00:00:00.000Z\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-model-raw-capture-policy/0.1\"}"
  let wire = "{\"available_until\":\"2026-10-12T01:00:00.000Z\",\"clock_contract_cid\":\"sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479\",\"delete_by\":\"2026-10-12T02:00:00.000Z\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"extension_ceiling_at\":\"2026-10-12T02:00:00.000Z\",\"metadata_delete_by\":\"2026-10-12T03:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895\",\"model_task_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"purpose\":\"model_raw_capture\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"retention_contract_cid\":\"sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"selected_at\":\"2026-10-12T00:00:00.000Z\",\"self_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-model-raw-capture-policy/0.1\"}"
  let issued = @run_publication.seal_run_evidence_value(
    "model_raw_capture_policy", body, 8192, 128, 8,
  ).unwrap()
  assert_eq(
    @run_publication.run_evidence_value_identity(issued),
    "sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c",
  )
  assert_eq(@run_publication.run_evidence_value_json(issued), wire)
  let restored = @run_publication.admit_run_evidence_value(
    "model_raw_capture_policy", wire, 8192, 128, 8,
  ).unwrap()
  assert_eq(@run_publication.run_evidence_value_json(restored), wire)
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_capture_policy", "{\"available_until\":\"2026-10-12T01:00:00.000Z\",\"clock_contract_cid\":\"sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479\",\"delete_by\":\"2026-10-12T02:00:00.000Z\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"extension_ceiling_at\":\"2026-10-12T02:00:00.000Z\",\"metadata_delete_by\":\"2026-10-12T03:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895\",\"model_task_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"purpose\":\"model_raw_capture\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"retention_contract_cid\":\"sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"selected_at\":\"2026-10-12T00:00:00.000Z\",\"self_cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-model-raw-capture-policy/0.1\"}",
      8192, 128, 8,
    )
    is Err(RunEvidenceIdentityMismatch),
  )
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_capture_policy",
      " " + wire,
      8192,
      128,
      8,
    )
    is Err(RunEvidenceInvalidWire),
  )
  for
    invalid in [
      "{\"available_until\":\"2026-10-12T01:00:00.000Z\",\"clock_contract_cid\":\"sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479\",\"complete\":true,\"delete_by\":\"2026-10-12T02:00:00.000Z\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"extension_ceiling_at\":\"2026-10-12T02:00:00.000Z\",\"metadata_delete_by\":\"2026-10-12T03:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895\",\"model_task_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"purpose\":\"model_raw_capture\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"retention_contract_cid\":\"sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"selected_at\":\"2026-10-12T00:00:00.000Z\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"version\":\"actql-model-raw-capture-policy/0.1\"}",
      "{\"available_until\":\"2026-10-12T01:00:00.000Z\",\"clock_contract_cid\":\"sha256:d67d8062754216896c89195ae0552d2f80a725455e6d5da88e3211dff0c06479\",\"delete_by\":\"2026-10-12T02:00:00.000Z\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"extension_ceiling_at\":\"2026-10-12T02:00:00.000Z\",\"metadata_delete_by\":\"2026-10-12T03:00:00.000Z\",\"metadata_retention_policy_cid\":\"sha256:7a8f73a0a50704a2826e26b5a2d7179dcf9d29acb6d354abbc1885f558c7e895\",\"model_task_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"purpose\":\"model_raw_capture\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"retention_contract_cid\":\"sha256:52b5203f74728093e67d207b2a3c33d0b4b9bc7c10753df1d052eca825cdbc32\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"selected_at\":\"2026-10-12T00:00:00.000Z\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\"}",
      body.replace(old="/0.1", new="/9.9"),
    ] {
    assert_true(
      @run_publication.seal_run_evidence_value(
        "model_raw_capture_policy", invalid, 8192, 128, 8,
      )
      is Err(RunEvidenceInvalidShape),
    )
  }
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_capture_policy", wire, 32, 128, 8,
    )
    is Err(_),
  )
}

///|
test "partial error response is raw observation not success" {
  let body = "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}"
  let wire = "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"self_cid\":\"sha256:197872d61f95ff0fc4b3dc7d3fb38331415b0fa048e8cadbe476d8b3a48f6c2d\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}"
  let issued = @run_publication.seal_run_evidence_value(
    "model_raw_response", body, 8192, 128, 8,
  ).unwrap()
  assert_eq(
    @run_publication.run_evidence_value_identity(issued),
    "sha256:197872d61f95ff0fc4b3dc7d3fb38331415b0fa048e8cadbe476d8b3a48f6c2d",
  )
  assert_eq(@run_publication.run_evidence_value_json(issued), wire)
  let restored = @run_publication.admit_run_evidence_value(
    "model_raw_response", wire, 8192, 128, 8,
  ).unwrap()
  assert_eq(@run_publication.run_evidence_value_json(restored), wire)
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_response", "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"self_cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      8192, 128, 8,
    )
    is Err(RunEvidenceIdentityMismatch),
  )
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_response",
      " " + wire,
      8192,
      128,
      8,
    )
    is Err(RunEvidenceInvalidWire),
  )
  for
    invalid in [
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"complete\":true,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false}",
      "{\"attempt\":2,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"settled\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":99,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":600,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":-1,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":2147483648,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":false,\"version\":\"actql-model-raw-response/0.1\"}",
      "{\"attempt\":1,\"attempt_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"byte_count\":4,\"content_cid\":\"sha256:06381b7d11954460d9785b4831b0a42eaa9fdabfb55b3071c107002733517a08\",\"effective_data_policy_cid\":\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\",\"http_status\":503,\"observed_at\":\"2026-10-12T00:00:01.000Z\",\"phase\":\"entered\",\"raw_capture_policy_cid\":\"sha256:8c05837fcdaa1233dd221da49e351ab244d929b219a75ff5ed2dc5f1d4f0408c\",\"response_profile_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"run_definition_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"slot_cid\":\"sha256:ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\",\"store_authority_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"transport_eof\":null,\"version\":\"actql-model-raw-response/0.1\"}",
      body.replace(old="/0.1", new="/9.9"),
    ] {
    assert_true(
      @run_publication.seal_run_evidence_value(
        "model_raw_response", invalid, 8192, 128, 8,
      )
      is Err(RunEvidenceInvalidShape),
    )
  }
  assert_true(
    @run_publication.admit_run_evidence_value(
      "model_raw_response", wire, 32, 128, 8,
    )
    is Err(_),
  )
}
