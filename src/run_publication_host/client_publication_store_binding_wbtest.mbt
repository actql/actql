///|
test "publication Store binding preserves existing Native bytes and full UInt64 fields" {
  assert_eq(
    client_publication_store_binding_body(
      "local",
      "sha256:" + "a".repeat(64),
      7UL,
      18446744073709551615UL,
    ),
    Ok(
      "[\"local\",\"sha256:" +
      "a".repeat(64) +
      "\",\"7\",\"18446744073709551615\"]",
    ),
  )
  assert_eq(
    client_publication_store_binding_body(
      "e\u{301}\r\n/~", "raw\"target", 0UL, 9UL,
    ),
    Ok("[\"e\u{301}\\r\\n/~\",\"raw\\\"target\",\"0\",\"9\"]"),
  )
}

///|
test "publication Store binding retains existing finite encoding limit" {
  assert_eq(
    client_publication_store_binding_body("x".repeat(4096), "target", 7UL, 9UL),
    Err(Encoding),
  )
}

///|
test "logical Store binding separates installations and evidence purposes without file identity" {
  let physical = initialization_fixture_physical()
  let account = local_scope_test_account()
  let account_original = initialization_fixture_account()
  let settings = b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}"
  fn installed_store(source : ClientLocalInitializationPhysical) {
    let original = client_local_initialization_body(
      account, account_original, settings, source,
    ).unwrap()
    let installed = select_client_local_journal_installation(
      account, account_original, settings, source, original,
    ).unwrap()
    client_local_journal_installation_store_id(installed)
  }

  let store = installed_store(physical)
  let authority = "sha256:" + "a".repeat(64)
  let binding = client_publication_logical_store_binding(
    store, "local", authority,
  ).unwrap()
  let relocated = client_publication_logical_store_binding(
    installed_store({ ..physical, parent: (19UL, 20UL), root: (21UL, 22UL), }),
    "local",
    authority,
  ).unwrap()
  let model_key = client_local_logical_evidence_key_preimage(
    binding,
    ModelEvidenceKey,
  ).unwrap()
  assert_eq(
    model_key, b"{\"domain\":\"actql-native-local-model-evidence-key/0.1\",\"store_binding\":\"[\\\"local\\\",\\\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\\\",\\\"sha256:a00eb9e65a316be101a7d018fb00ab0c8d386269347fcd728d974acb283dc4f5\\\"]\"}",
  )
  assert_eq(binding.wire(), relocated.wire())
  assert_eq(
    client_local_logical_evidence_key_preimage(relocated, ModelEvidenceKey).unwrap(),
    model_key,
  )
  assert_true(
    client_local_logical_evidence_key_preimage(binding, EffectReviewKey).unwrap() !=
    model_key,
  )
  for
    other in [
      client_publication_logical_store_binding(
        installed_store({ ..physical, nonce: "02".repeat(32), }),
        "local",
        authority,
      ).unwrap(),
      client_publication_logical_store_binding(store, "other", authority).unwrap(),
      client_publication_logical_store_binding(
        store,
        "local",
        "sha256:" + "b".repeat(64),
      ).unwrap(),
    ] {
    assert_true(
      client_local_logical_evidence_key_preimage(other, ModelEvidenceKey).unwrap() !=
      model_key,
    )
  }
}
