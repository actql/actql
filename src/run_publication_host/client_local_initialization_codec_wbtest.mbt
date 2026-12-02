///|
fn initialization_fixture_account() -> Bytes {
  // Independent original Account corpus bytes; no output-derived expected CID.
  @utf8.encode(
    "{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"local:operator\",\"entries\":[{\"entry_id\":\"files\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"local-files\"]},\"resource\":{\"all\":true},\"operation\":{\"all\":true},\"exclusions\":[]}]}",
  )
}

///|
fn initialization_fixture_physical() -> ClientLocalInitializationPhysical {
  {
    nonce: "01".repeat(32),
    parent: (1UL, 2UL),
    root: (3UL, 4UL),
    source_root: (5UL, 6UL),
    source_file: "account.json",
    source_path: "/private/e\u{0301}\r\n",
    source_generation: (18446744073709551615UL, 8UL, 270L),
    state_name: "state",
  }
}

///|
fn initialization_fixture_body() -> Bytes {
  client_local_initialization_body(
    local_scope_test_account(),
    initialization_fixture_account(),
    b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    initialization_fixture_physical(),
  ).unwrap()
}

///|
test "original initialization chain preserves independently fixed Native preimages and CIDs" {
  let init = initialization_fixture_body()
  assert_eq(init.length(), 716)
  assert_eq(
    @sha.hex(init),
    "d7b077fa3a803302e5a5374ca5dc71ea879876760af126b7e1c0eaf16d9cf46b",
  )
  assert_eq(
    client_local_initialization_record_nonce(init).unwrap(),
    initialization_fixture_physical().nonce,
  )
  let custody = client_local_configuration_custody_body(init, (9UL, 10UL, 270L)).unwrap()
  assert_eq(
    custody, b"{\"device\":\"9\",\"inode\":\"10\",\"intent_cid\":\"sha256:d7b077fa3a803302e5a5374ca5dc71ea879876760af126b7e1c0eaf16d9cf46b\",\"size\":\"270\",\"version\":\"actql-native-local-configuration-custody/0.1\"}",
  )
  assert_eq(
    @sha.hex(custody),
    "9d5bc55377e09ef63628e1c1e111f4bb6f1ba2e6ade3ba8fb0743187072e3c05",
  )
  let journal = client_local_journal_custody_body(init, custody, (11UL, 12UL)).unwrap()
  assert_eq(
    journal, b"{\"configuration_custody_cid\":\"sha256:9d5bc55377e09ef63628e1c1e111f4bb6f1ba2e6ade3ba8fb0743187072e3c05\",\"device\":\"11\",\"inode\":\"12\",\"intent_cid\":\"sha256:d7b077fa3a803302e5a5374ca5dc71ea879876760af126b7e1c0eaf16d9cf46b\",\"version\":\"actql-native-local-journal-custody/0.1\"}",
  )
  assert_eq(
    @sha.hex(journal),
    "7ea6e70633f16c976c66cf544d70a9dad86a9ad0864d5ce78e99c6733db3ab54",
  )
}

///|
test "original record CID inputs preserve Native physical crypto issuance boundary" {
  let custody = client_local_configuration_custody_record(
    "sha256:" + "a".repeat(64),
    (9UL, 10UL, 270L),
  ).unwrap()
  let fields = client_local_original_record_fields(custody, [
    "device", "inode", "intent_cid", "size", "version",
  ]).unwrap()
  assert_eq(fields[2], "sha256:" + "a".repeat(64))
  assert_true(
    client_local_initialization_record_nonce(custody) is Err(InvalidOriginal),
  )
  let keys = client_local_initialization_record_keys()
  let fields = client_local_original_record_fields(
    initialization_fixture_body(),
    keys,
  ).unwrap()
  fields[3] = "G".repeat(64)
  let malformed = client_local_original_record_body(
    keys.mapi((i, key) => (key, fields[i])),
  ).unwrap()
  assert_true(
    client_local_initialization_record_nonce(malformed) is Err(InvalidOriginal),
  )
}

///|
test "initialization rejects wrong original Account and impossible physical length nonce or limits" {
  let physical = initialization_fixture_physical()
  let body = initialization_fixture_account()
  for
    altered in [
      { ..physical, nonce: "01".repeat(31), },
      { ..physical, nonce: "G".repeat(64), },
      { ..physical, source_generation: (1UL, 2UL, -1L), },
      { ..physical, source_generation: (1UL, 2UL, 271L), },
    ] {
    assert_true(
      client_local_initialization_body(
        local_scope_test_account(),
        body,
        b"{}",
        altered,
      )
      is Err(InvalidOriginal),
    )
  }
  assert_true(
    client_local_initialization_body(
      local_scope_test_account(),
      b"{}",
      b"{}",
      physical,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    client_local_configuration_custody_body(
      Bytes::make(8193, 0),
      (1UL, 2UL, 3L),
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    client_local_journal_custody_body(b"{}", Bytes::make(8193, 0), (1UL, 2UL))
    is Err(InvalidOriginal),
  )
}

///|
test "initialization original bytes and decomposed path are not normalized or default repaired" {
  let physical = initialization_fixture_physical()
  let first = initialization_fixture_body()
  let changed = client_local_initialization_body(
    local_scope_test_account(),
    initialization_fixture_account(),
    b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    { ..physical, source_path: "/private/é\r\n", },
  ).unwrap()
  assert_true(first != changed)
  let changed_nonce = client_local_initialization_body(
    local_scope_test_account(),
    initialization_fixture_account(),
    b"{}",
    { ..physical, nonce: "02".repeat(32), },
  ).unwrap()
  assert_true(first != changed_nonce)
}

///|
test "shared initialization accepts equivalent Account syntax under a fresh original content digest" {
  let account = local_scope_test_account()
  let original = initialization_fixture_account()
  let alternate = @utf8.encode(@utf8.decode(original) + "\n")
  assert_true(account.retains_original_bytes(original))
  assert_false(account.retains_original_bytes(alternate))
  let physical = initialization_fixture_physical()
  let generation = physical.source_generation
  let alternate_physical = {
    ..physical,
    source_generation: (generation.0, generation.1, generation.2 + 1L),
  }
  let expected = client_local_initialization_body(
    account, original, b"{}", physical,
  ).unwrap()
  let changed = client_local_initialization_body(
    account, alternate, b"{}", alternate_physical,
  ).unwrap()
  assert_true(changed != expected)
}

///|
test "installation accepts oversized Account only with its exact prepared original" {
  let size_limit = @authorization.MAX_CONFIG_INPUT_BYTES
  let padding = " ".repeat(size_limit)
  let wire = @utf8.decode(initialization_fixture_account())
  let body = @utf8.encode(padding + wire)
  let equivalent = @utf8.encode("\t" + " ".repeat(size_limit - 1) + wire)
  let prepared = @authorization.admit_account_configuration_json_prepared(
      padding + wire,
      _ => true,
    )
    .unwrap()
    .unwrap()
  let unprepared = @authorization.admit_account_configuration_json(
    padding + wire,
  ).unwrap()
  let settings = b"{}"
  let physical = {
    ..initialization_fixture_physical(),
    source_generation: (1UL, 2UL, body.length().to_int64()),
  }
  let marker = client_local_initialization_record_body(
    prepared,
    physical,
    content_cid="sha256:" + @sha.hex(body),
    settings_cid="sha256:" + @sha.hex(settings),
  ).unwrap()
  assert_true(
    select_client_local_journal_installation(
      prepared, body, settings, physical, marker,
    )
    is Ok(_),
  )
  assert_true(
    select_client_local_journal_installation(
      unprepared, body, settings, physical, marker,
    )
    is Err(ChangedOriginal),
  )
  assert_true(
    select_client_local_journal_installation(
      prepared, equivalent, settings, physical, marker,
    )
    is Err(ChangedOriginal),
  )
  assert_true(
    select_client_local_journal_installation(
      prepared,
      body,
      settings,
      physical,
      marker,
      selected_state_name="foreign",
    )
    is Err(ForeignState),
  )
  assert_true(
    client_local_initialization_body(prepared, body, settings, physical)
    is Err(InvalidOriginal),
  )
}
