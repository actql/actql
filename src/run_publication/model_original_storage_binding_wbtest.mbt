///|
test "original storage binding independent exact preimage" {
  let body =
    #|{"key_generation_cid":"sha256:2222222222222222222222222222222222222222222222222222222222222222","private_namespace":"local-continuation-private","store_authority_cid":"sha256:1111111111111111111111111111111111111111111111111111111111111111","store_contract_cid":"sha256:247d00ffcfddef53c9631b096e4ee3dfd37e2f83a035e0bcf6f7559b852476df","store_contract_wire":"{\"version\":\"actql-local-publication-store/0.1\",\"isolation\":\"execution-namespace\",\"store_authority_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\"}","version":"actql-model-original-storage-binding/0.1"}
  let value = seal_run_evidence_value(
    "model_original_storage_binding", body, 2048, 32, 2,
  ).unwrap()
  assert_eq(
    run_evidence_value_identity(value),
    "sha256:78c803436a1ff3cb68ebd954f539a2353049544615e942931d7aa0ab6839e2a3",
  )
  let wire = run_evidence_value_json(value)
  let authority = "sha256:" + "1".repeat(64)
  let generation = "sha256:" + "2".repeat(64)
  let contract = model_original_storage_contract_wire(authority).unwrap()
  let observed = seal_model_original_storage_binding(
    authority, contract, generation,
  ).unwrap()
  assert_eq(run_evidence_value_json(observed), wire)
  assert_true(
    seal_model_original_storage_binding(authority, contract + " ", generation)
    is Err(RunEvidenceInvalidWire),
  )
  assert_eq(
    run_evidence_value_json(
      admit_run_evidence_value(
        "model_original_storage_binding", wire, 2048, 32, 2,
      ).unwrap(),
    ),
    wire,
  )
  assert_true(
    admit_run_evidence_value(
      "model_original_storage_binding",
      " " + wire,
      2048,
      32,
      2,
    )
    is Err(RunEvidenceInvalidWire),
  )
  // These independent substitutions are not produced from product output.
  for
    invalid in [
      body.replace(old="247d00", new="347d00"),
      body.replace(old="local-continuation-private", new="publication-private"),
      body.replace(old="execution-namespace", new="shared"),
      body.replace(old="key_generation_cid", new="key"),
      body.replace(
        old="actql-model-original-storage-binding/0.1",
        new="actql-model-original-storage-binding/" + "9.9",
      ),
      body.replace(
        old="{\"key_generation_cid\"",
        new="{\"holding_cid\":\"sha256:0000000000000000000000000000000000000000000000000000000000000000\",\"key_generation_cid\"",
      ),
    ] {
    assert_true(
      seal_run_evidence_value(
        "model_original_storage_binding", invalid, 2048, 32, 2,
      )
      is Err(_),
    )
  }
  assert_true(
    seal_run_evidence_value("model_original_storage_binding", body, 32, 32, 2)
    is Err(_),
  )
}

///|
test "original Model state retains the continuation holding CID" {
  let cid = "sha256:e6c6b87dc82a5b9e10b90e5546e57cf6d805875584df7cd796f8a61608350967"
  assert_eq(
    original_model_state_holding_cid("state-run", cid),
    Some(
      "sha256:bbe9dd62f5878ccc7abdbdd0cba1d1d4f466efb3f09762ca5e3d0671a7305ef7",
    ),
  )
  for foreign in ["", "../foreign", "a".repeat(123)] {
    assert_true(original_model_state_holding_cid(foreign, cid) is None)
  }
}

///|
test "Source capture retains the existing continuation holding CID" {
  let cid = "sha256:e6c6b87dc82a5b9e10b90e5546e57cf6d805875584df7cd796f8a61608350967"
  assert_eq(
    source_capture_holding_cid("state-run", cid),
    Some(
      "sha256:33b2dc649d0e602bfaf001f18c3173615b5668b4cb13fedd19e18a7416689c7a",
    ),
  )
  assert_true(source_capture_holding_cid("../state-run", cid) is None)
}
