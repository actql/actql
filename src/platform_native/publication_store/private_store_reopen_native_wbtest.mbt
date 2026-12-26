///|
#cfg(target="native")
fn stored_private_receipt(owner : PrivateEffectEvidenceCustody) -> Bytes {
  owner.store.database.read(owner.table, owner.holding).unwrap().body
}

///|
#cfg(target="native")
fn check_reopened_receipt(
  owner : PrivateEffectEvidenceCustody,
  original_role : String,
  digest : String,
) -> Unit raise {
  let saved = stored_private_receipt(owner)
  assert_eq(@sha.hex(saved), digest)
  let open = role => {
    open_original_private_evidence(
      owner.crypto,
      owner.key,
      @publication.private_evidence_aad(role, owner.holding).unwrap(),
      saved,
      @publication.EvidenceLeaf,
    )
  }
  assert_eq(open(original_role).unwrap(), @utf8.encode(owner.wire))
  // The independent vectors in signature also cover Preview,
  // Checkpoint and Continuation. Exercise the other roles on real Store rows.
  for
    foreign in [
      "effect_catalog", "credential_raw_observation", "effect_capture", "model_capture_bundle",
      "model_slot_capture", "model_invocation_evidence", "model_call_attempt", "model_attempt_accounting",
      "model_attempt_outcome", "model_dispatch_authority", "observation_set", "run_invocation",
      "source_evidence", "model_raw_response", "review_projection", "model_attachment_admission",
      "captured_input",
    ] {
    if foreign != original_role {
      assert_true(
        open(foreign) is Err(PrivateEvidence(CipherRejected)),
        msg=foreign,
      )
    }
  }
}

///|
#cfg(target="native")
fn check_reopened_lookup(
  store : Store,
  crypto : @signature.Library,
  key : Bytes,
  holding : String,
  expected_record : String,
) -> Unit raise {
  let original = lookup_store_metadata(store.authority_cid, 1)
  let other = lookup_store_metadata(store.authority_cid, 2)
  let protection = store.prepare_lookup_raw_protection(crypto, key).unwrap()
  check_wrong_lookup_key(store, crypto, original, holding)
  let conflict = store
    .prepare_lookup_raw_custody(other, holding, protection)
    .unwrap()
  assert_true(conflict.restore() is Err(StateCollision))
  assert_true(conflict.retry_cleanup().unwrap())
  let content = native_content_candidate(
    store.authority_cid,
    lookup_store_bytes,
  )
  let wrong_kind = store
    .prepare_captured_content_custody(content, holding)
    .unwrap()
  assert_true(wrong_kind.restore() is Err(StateCollision))
  assert_true(wrong_kind.retry_cleanup().unwrap())
  // Keep the holding, descriptor and bytes fixed and select the Model reader.
  let (digest, count) = @publication.lookup_raw_response_content(original).unwrap()
  let selection = (
    @publication.publication_contract_identity(original),
    holding,
    @publication.publication_contract_json(original),
    digest,
    count.to_int(),
  )
  assert_true(
    store.with_read(read => {
      store.observe_entered_model_raw_extent(selection, read)
    })
    is Err(Database(@sqlite.NotFound)),
  )
  let retained = store
    .prepare_lookup_raw_custody(original, holding, protection)
    .unwrap()
  retained.restore().unwrap()
  check_private_lookup_storage(retained, original, protection)
  assert_false(retained.matches_lookup_raw_confirmed(original))
  retained.confirm(3).unwrap()
  assert_true(retained.matches_lookup_raw_confirmed(original))
  assert_false(retained.matches_confirmed(content))
  assert_false(retained.matches_lookup_raw_confirmed(other))
  assert_true(retained.retry_cleanup().unwrap())
  assert_eq(
    @sha.hex(
      store.database.read(captured_content_namespace, holding).unwrap().body,
    ),
    expected_record,
  )
}

///|
#cfg(target="native")
fn empty_response_use(
  grant : @credential.LocalPreparationCredentialGrant,
) -> @credential.LocalPreparationCredentialUse {
  @credential.prepare_local_preparation_credential_use(
    grant,
    "empty-response",
    1000L,
    1,
    false,
    @credential.local_preparation_credential_grant_scope(grant),
  ).unwrap()
}

///|
#cfg(target="native")
fn check_reopened_store(root : String) -> Unit raise {
  let env = name => @env.get_env_var(name).unwrap()
  let library = @sqlite.load_library(env("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")).unwrap()
  let crypto = @signature.load_library(env("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY")).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let store = open_store_owned_with_custody(
    StandaloneJournal(library),
    root,
    env("ACTQL_TEST_RECEIPT_AUTHORITY"),
    65536L,
    8L,
    65536L,
    true,
  ).unwrap()
  let (grant, original_use) = raw_test_credentials()
  let raw = store
    .restore_local_preparation_raw_observation(grant, original_use, crypto, key)
    .unwrap()
  let response = raw.confirm().unwrap()
  assert_eq((response.status, response.body), (200, b"\x00\xff\r\n"))
  check_reopened_receipt(
    raw.private_custody,
    "credential_raw_observation",
    env("ACTQL_TEST_RAW_RECEIPT"),
  )
  let empty = store
    .restore_local_preparation_raw_observation(
      grant,
      empty_response_use(grant),
      crypto,
      key,
    )
    .unwrap()
  assert_eq(
    @sha.hex(stored_private_receipt(empty.private_custody)),
    env("ACTQL_TEST_EMPTY_RECEIPT"),
  )
  let no_content = empty.confirm().unwrap()
  assert_eq((no_content.status, no_content.body), (204, b""))
  assert_true(empty.retry_cleanup().unwrap())
  assert_false(empty.retry_cleanup().unwrap())
  let expected = effect_catalog_test_response()
  let catalog = store
    .restore_effect_catalog_custody(
      effect_catalog_test_binding(),
      "Account",
      expected.use_cid,
      effect_catalog_test_limits(),
      crypto,
      key,
    )
    .unwrap()
  let observed = catalog.confirm().unwrap()
  assert_eq(
    (observed.use_cid, observed.status, observed.body),
    (expected.use_cid, 200, expected.body),
  )
  check_reopened_receipt(
    catalog.private_custody,
    "effect_catalog",
    env("ACTQL_TEST_CATALOG_RECEIPT"),
  )
  check_reopened_lookup(
    store,
    crypto,
    key,
    env("ACTQL_TEST_LOOKUP_HOLDING"),
    env("ACTQL_TEST_LOOKUP_RECEIPT"),
  )
  assert_true(catalog.retry_cleanup().unwrap())
  assert_false(catalog.retry_cleanup().unwrap())
  assert_true(raw.retry_cleanup().unwrap())
  assert_false(raw.retry_cleanup().unwrap())
  // Only the committed Lookup payload remains under durable custody.
  let usage = store.capacity_usage().unwrap()
  assert_eq(
    (usage.reserved_bytes, usage.reserved_objects),
    (lookup_store_bytes.length().to_int64(), 1L),
  )
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
#cfg(target="native")
async test "another process restores the original private receipts after lost Store replies" {
  let marker = "Original Store receipts confirmed and returned"
  if @env.get_env_var("ACTQL_TEST_RECEIPT_REOPEN") is Some(root) {
    check_reopened_store(root)
    println(marker)
    return
  }
  let (store, authority, _, crypto, root) = raw_native_fixture(
    "private-receipts",
  ).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let raw = raw_native_custody(store, authority, crypto)
  raw.reserve().unwrap()
  let (grant, _) = raw_test_credentials()
  let empty = prepare_local_raw_custody(
    store,
    local_preparation_raw_binding(
      grant,
      empty_response_use(grant),
      authority,
      16L,
    ).unwrap(),
    crypto,
    key,
  ).unwrap()
  empty.reserve().unwrap()
  let evidence = effect_catalog_test_response()
  let catalog = store
    .prepare_effect_catalog_custody(
      evidence.catalog,
      effect_catalog_test_binding(),
      "Account",
      evidence.use_cid,
      200,
      evidence.body,
      effect_catalog_test_limits(),
      crypto,
      key,
    )
    .unwrap()
  let holding = native_payload_cid("lookup-original")
  let lookup = store
    .prepare_lookup_raw_custody(
      lookup_store_metadata(authority, 1),
      holding,
      store.prepare_lookup_raw_protection(crypto, key).unwrap(),
    )
    .unwrap()
  let commits = []
  store.observe_allocation(step => {
    if step == "effect-catalog-persisted" || step == "credential-raw-persisted" {
      commits.push(step)
    }
  })
  store.allocation_failure.val = Some(step => {
    if step == "credential-raw-after-persist-readback" ||
      step == "effect-catalog-after-persist-readback" ||
      step == "captured-content-terminal-return" {
      Some(StateCollision)
    } else {
      None
    }
  })
  assert_true(raw.persist(200, b"\x00\xff\r\n") is Err(StateCollision))
  assert_true(empty.persist(204, b"") is Err(StateCollision))
  assert_true(catalog.persist() is Err(StateCollision))
  assert_true(lookup.persist(lookup_store_bytes) is Err(StateCollision))
  store.allocation_failure.val = None
  let saved = stored_private_receipt(catalog.private_custody)
  let raw_saved = stored_private_receipt(raw.private_custody)
  let empty_saved = stored_private_receipt(empty.private_custody)
  let lookup_saved = store.database
    .read(captured_content_namespace, holding)
    .unwrap().body
  // Reconcile the saved replies by reading, without repeating a commit.
  assert_eq(raw.confirm().unwrap().body, b"\x00\xff\r\n")
  assert_eq(empty.confirm().unwrap().body, b"")
  assert_eq(catalog.confirm().unwrap().body, evidence.body)
  assert_eq(commits, [
    "credential-raw-persisted", "credential-raw-persisted", "effect-catalog-persisted",
  ])
  assert_true(lookup.persist(lookup_store_bytes) is Err(RecoveryRequired))
  assert_true(lookup.retry_cleanup().unwrap())
  let usage = store.capacity_usage().unwrap()
  assert_eq(
    usage.reserved_bytes,
    raw.reserved_bytes() +
    empty.reserved_bytes() +
    catalog.reserved_bytes() +
    lookup_store_bytes.length().to_int64(),
  )
  assert_eq(usage.reserved_objects, 6L)
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
  // Re-enter only this file's single test in the already built Native driver.
  let child = @async.with_timeout(30000, () => {
    @process.run(
      @env.args()[0],
      ["private_store_reopen_native_wbtest.mbt:0-1"],
      extra_env={
        "ACTQL_TEST_RECEIPT_REOPEN": root,
        "ACTQL_TEST_RECEIPT_AUTHORITY": authority,
        "ACTQL_TEST_RAW_RECEIPT": @sha.hex(raw_saved),
        "ACTQL_TEST_CATALOG_RECEIPT": @sha.hex(saved),
        "ACTQL_TEST_EMPTY_RECEIPT": @sha.hex(empty_saved),
        "ACTQL_TEST_LOOKUP_RECEIPT": @sha.hex(lookup_saved),
        "ACTQL_TEST_LOOKUP_HOLDING": holding,
      },
      stdout=Collect,
      stderr=Collect,
    )
  })
  let output = child.stdout_text()
  assert_eq(child.exit_code, 0, msg=child.stderr_text())
  assert_true(output.split("\n").any(line => line == marker), msg=output)
}
