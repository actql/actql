///|
// These are finite physical custody fixture definitions, compile-only until
// matching Native execution. They exercise the private storage step, never
// assert checked Provider authorization, approval or a public grant issuance.
fn local_grant_storage_fixture(
  name : String,
  account_body~ : Bytes = local_issuer_fixture_account,
  state_parent~ : String? = None,
) -> (
  NativeLocalHostConnection,
  NativeLocalCredentialIssuerBinding,
  NativeLocalGrantOriginal,
) {
  let (host, file) = local_issuer_fixture(name, account_body~, state_parent~)
  let original = local_grant_test_original(host, file)
  let binding = host
    .acquire_credential_issuer(
      epoch_test_crypto(),
      file,
      "operator",
      "cli",
      original.operation_cid,
    )
    .unwrap()
  (host, binding, original)
}

///|
// Fixture-only identity/storage setup: constructing an original is not an
// issuer decision, checked Work fence or operational grant acknowledgement.
fn local_grant_test_original(
  host : NativeLocalHostConnection,
  file : String,
  request_id~ : String = "original-submission",
  run_id~ : String = "original-run",
) -> NativeLocalGrantOriginal {
  let crypto = epoch_test_crypto()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    request_id,
    run_id,
    scope~,
  )
  host.journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let selected = host.session.settings.files
    .iter()
    .find_first(value => value.name == file)
    .unwrap()
  let grant = @credential.prepare_local_credential_grant(
    "credential-authority-a",
    {
      account_configuration_cid: host.session.configuration.configuration_cid(),
      account_id: "operator",
      attempt_id: "original-use",
      authority_scope_cid: scope,
      connector_registration: "salesforce",
      connector_revision: "fixture-v1",
      fence_claimant: "host-original",
      fence_generation: 1L,
      fence_intent_cid: "sha256:" + "b".repeat(64),
      host_adoption_cid: host.adoption_cid,
      operation: "salesforce:record:patch",
      operation_occurrence_cid: "sha256:" + "c".repeat(64),
      principal: "operator",
      request_body_cid: "sha256:6399fe49a070085db566de0c03e6098e3562ddf9348d1f81bca23ab0658c8e31",
      request_cid: "sha256:" + "d".repeat(64),
      request_method: "PATCH",
      request_path: "/services/data/v65.0/sobjects/Account/001000000000001AAA",
      resource_origin: "https://example.test",
      run_invocation_cid: "sha256:" + "e".repeat(64),
      submission_scope_cid: @host.client_request_scope_cid(request),
      unit_definition_cid: "sha256:" + "f".repeat(64),
    },
    @values.timestamp_epoch_milliseconds("2099-01-01T00:00:00.000Z").unwrap(),
    2,
  ).unwrap()
  let original = local_grant_original(
    crypto,
    "issue-original",
    request,
    selected.content_cid,
    grant,
  ).unwrap()
  original
}

///|
#cfg(target="native")
test "Native grant custody selects exact usage within two retained Run reservations" {
  let (host, binding, first) = local_grant_storage_fixture("grant-two-scopes")
  let other = local_grant_test_original(
    host,
    binding.file.name,
    request_id="other-submission",
    run_id="other-run",
  )
  let second = local_owned_grant_original(
    binding.crypto,
    "another-grant-for-first-run",
    first.request,
    first.issuer_selection_cid,
    first.grant,
  ).unwrap()
  local_grant_test_store(host, first)
  local_grant_test_store(host, other)
  local_grant_test_store(host, second)
  let operations = standalone_journal_access(host.database)
  assert_true(
    host.local_grant_custody(binding.crypto, appending=Some(first), operations~)
    is Err(Fenced),
  )
  for
    (original, count, used) in [
      (
        first,
        2,
        local_grant_original_packet(first).unwrap().length() +
        local_grant_original_packet(second).unwrap().length(),
      ),
      (other, 1, local_grant_original_packet(other).unwrap().length()),
    ] {
    let custody = host.journal
      .transaction(() => {
        host.local_grant_custody(
          binding.crypto,
          appending=Some(original),
          operations~,
        )
      })
      .unwrap()
    assert_eq(custody.issued_count, 3)
    assert_eq(custody.issued_revision, 3L)
    assert_eq(
      local_grant_test_usage(host, original),
      Some((count, used.to_int64())),
    )
  }
  let usage = host.database
    .capacity_usage("client_local_grant_originals")
    .unwrap()
  assert_eq(usage.reserved_objects, 2L)
  assert_eq(usage.reserved_bytes, 131072L)
  host.close().unwrap()
}

///|
fn local_grant_test_usage(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
  reads~ : NativeClientJournalReadAccess? = None,
) -> (Int32, Int64)? {
  host
  .read_local_grant_balance(
    local_original_grant_reservation_scope(original),
    reads,
  )
  .unwrap()
  .map(value => (value.1.originals.to_int(), value.1.bytes))
}

///|
// Stand-alone storage observation; not the production append's claim checks.
fn local_grant_test_store(
  host : NativeLocalHostConnection,
  original : NativeLocalGrantOriginal,
) -> Unit {
  host.journal
  .transaction(() => {
    let operations = standalone_journal_access(host.database)
    let (count, revision) = host
      .local_grant_issuance(Some(operations.reads))
      .unwrap()
    let debit = host
      .read_local_grant_debit_locked(original, count, operations)
      .unwrap()
    let scope = debit.scope
    host.database
    .reserve_capacity_in_transaction(
      "client_local_grant_originals", scope, 65536L, 1L, 524288L, 8L,
    )
    .unwrap()
    |> ignore
    let key = local_grant_original_key(
      epoch_test_crypto(),
      original.request,
      original.operation_id,
    ).unwrap()
    let packet = local_grant_original_packet(original).unwrap()
    host.database.insert("client_local_grant_originals", key, packet).unwrap()
    |> ignore
    host.database
    .compare_exchange(
      "client_local_grant_custody",
      "issued",
      revision,
      @utf8.encode((count + 1).to_string()),
    )
    .unwrap()
    |> ignore
    host.commit_local_grant_debit_locked(
      debit,
      1L,
      0L,
      packet.length().to_int64(),
      operations,
    )
  })
  .unwrap()
}

///|
test "Native grant original keys bind explicit operation IDs while divergent input changes the immutable intent" {
  let (host, _, original) = local_grant_storage_fixture("local-grant-intent")
  let crypto = epoch_test_crypto()
  let key = local_grant_original_key(
    crypto,
    original.request,
    original.operation_id,
  ).unwrap()
  let scope = local_original_resume_grant_scope(original.grant)
  let changed = @credential.prepare_local_credential_grant(
    "credential-authority-a",
    {
      ..scope,
      request_path: "/services/data/v65.0/sobjects/Account/002000000000001AAA",
    },
    @values.timestamp_epoch_milliseconds("2099-01-01T00:00:00.000Z").unwrap(),
    2,
  ).unwrap()
  let divergent = local_grant_original(
    crypto,
    original.operation_id,
    original.request,
    original.issuer_selection_cid,
    changed,
  ).unwrap()
  assert_eq(
    local_grant_original_key(crypto, divergent.request, divergent.operation_id).unwrap(),
    key,
  )
  assert_false(original.operation_cid == divergent.operation_cid)
  assert_false(original.intent == divergent.intent)
  assert_false(
    local_grant_original_key(
      crypto,
      original.request,
      "explicit-other-operation",
    ).unwrap() ==
    key,
  )
  let packet = local_grant_original_packet(original).unwrap()
  let decoded = read_local_grant_original(crypto, {
    key,
    body: packet,
    revision: 0L,
  }).unwrap()
  assert_eq(decoded.operation_id, "issue-original")
  assert_eq(
    local_original_resume_grant_scope(decoded.grant).request_body_cid,
    "sha256:6399fe49a070085db566de0c03e6098e3562ddf9348d1f81bca23ab0658c8e31",
  )
  assert_true(
    read_local_grant_original(crypto, { key, body: packet, revision: 1L, })
    is Err(CustodyLost),
  )
  assert_true(
    read_local_grant_original(crypto, {
      key: "sha256:" + "0".repeat(64),
      body: packet,
      revision: 0L,
    })
    is Err(CustodyLost),
  )
  host.close().unwrap()
}

///|
test "Native original grant lookup returns the exact custody without changing adoption Run or reservations" {
  let (host, binding, original) = local_grant_storage_fixture(
    "local-grant-lookup",
  )
  guard host.journal.lookup(original.request, true) is Ok(Retained(before)) else {
    fail("Run missing")
  }
  let adoption = host.adoption_cid
  assert_true(
    binding.lookup_grant_original(
      original,
      operations=standalone_journal_access(binding.host.database),
    )
    is Ok(None),
  )
  assert_eq(
    host.database.capacity_usage("client_local_grant_originals").unwrap().reserved_bytes,
    0L,
  )
  local_grant_test_store(host, original)
  for _ in 0..<3 {
    let restored = binding
      .lookup_grant_original(
        original,
        operations=standalone_journal_access(binding.host.database),
      )
      .unwrap()
      .unwrap()
    assert_eq(restored.intent, original.intent)
    assert_eq(
      local_original_grant_json(restored.grant),
      local_original_grant_json(original.grant),
    )
  }
  assert_eq(
    host.database.capacity_usage("client_local_grant_originals").unwrap().reserved_bytes,
    65536L,
  )
  assert_eq(
    host.database.read("client_local_grant_custody", "issued").unwrap().revision,
    1L,
  )
  guard host.journal.lookup(original.request, true) is Ok(Retained(after)) else {
    fail("Run missing")
  }
  assert_eq(after.revision, before.revision)
  assert_false(after.dispatch_reserved)
  assert_false(after.physical_start_claimed)
  assert_eq(host.adoption_cid, adoption)
  host.close().unwrap()
}

///|
#cfg(target="native")
test "Native grant lookup refuses damaged original or capacity custody and never repairs it" {
  for
    mode in [
      "packet", "reservation", "foreign-reservation", "witness", "corrupt", "orphan-signing-result",
    ] {
    let (host, binding, original) = local_grant_storage_fixture(
      "local-grant-loss-" + mode,
    )
    local_grant_test_store(host, original)
    let key = local_grant_original_key(
      epoch_test_crypto(),
      original.request,
      original.operation_id,
    ).unwrap()
    if mode == "packet" {
      let table_bytes = @utf8.encode("client_local_grant_originals")
      let key_bytes = @utf8.encode(key)
      assert_true(
        submitted_test_remove_record(
          host.database,
          table_bytes,
          table_bytes.length(),
          key_bytes,
          key_bytes.length(),
        ),
      )
    } else if mode == "reservation" || mode == "foreign-reservation" {
      host.database
      .release_capacity(
        "client_local_grant_originals",
        @host.client_request_scope_cid(original.request),
        65536L,
        1L,
      )
      .unwrap()
      |> ignore
      if mode == "foreign-reservation" {
        host.database
        .reserve_capacity(
          "client_local_grant_originals", "foreign-run", 65536L, 1L, 524288L, 8L,
        )
        .unwrap()
        |> ignore
      }
    } else if mode == "witness" {
      let table_bytes = @utf8.encode("client_local_grant_custody")
      assert_true(
        submitted_test_remove_record(
          host.database,
          table_bytes,
          table_bytes.length(),
          b"issued",
          6,
        ),
      )
    } else if mode == "orphan-signing-result" {
      host.database
      .insert(
        "client_local_signing_result_originals",
        original.operation_cid,
        b"{}",
      )
      .unwrap()
      |> ignore
    } else {
      host.database
      .compare_exchange("client_local_grant_originals", key, 0L, b"{}")
      .unwrap()
      |> ignore
    }
    assert_true(
      binding.lookup_grant_original(
        original,
        operations=standalone_journal_access(binding.host.database),
      )
      is Err(CustodyLost),
    )
    assert_true(
      binding.lookup_grant_original(
        original,
        operations=standalone_journal_access(binding.host.database),
      )
      is Err(CustodyLost),
    )
    if mode == "reservation" {
      assert_eq(
        host.database.capacity_usage("client_local_grant_originals").unwrap().reserved_bytes,
        0L,
      )
    }
    if mode == "foreign-reservation" {
      // The aggregate matches, but the original reservation is still missing.
      // Refused lookup must roll back its fresh probe and preserve that loss.
      assert_eq(
        host.database.capacity_usage("client_local_grant_originals").unwrap().reserved_objects,
        1L,
      )
      assert_true(
        host.database
        .reserve_capacity(
          "client_local_grant_originals",
          @host.client_request_scope_cid(original.request),
          65536L,
          1L,
          524288L,
          8L,
        )
        .unwrap(),
      )
    }
    if mode == "packet" {
      assert_true(
        host.database.read("client_local_grant_originals", key)
        is Err(@sqlite.NotFound),
      )
    }
    if mode == "orphan-signing-result" {
      assert_eq(
        host.database
        .read("client_local_signing_result_originals", original.operation_cid)
        .unwrap().body,
        b"{}",
      )
    }
    host.close().unwrap()
  }
}

///|
test "Native grant original append requires the actual retained resume fence instead of fixture scope strings" {
  let (host, binding, original) = local_grant_storage_fixture(
    "local-grant-no-resume",
  )
  // Owning-module hostile material: a constructed claim is not present in the
  // journal. This must refuse before packet/reservation/Run changes occur.
  let scope = local_original_resume_grant_scope(original.grant)
  let fabricated : NativeClientEffectResumeClaim = {
    journal: host.journal,
    request: original.request,
    checkpoint_cid: "sha256:" + "1".repeat(64),
    resolution_cid: "sha256:" + "2".repeat(64),
    intent_id: scope.fence_intent_cid,
    lease_ms: 1L,
    ledger_tip: Ref(None),
    acknowledged_expiry_ms: 0L,
    claim: {
      claimant: scope.fence_claimant,
      generation: scope.fence_generation,
    },
    approval: @checkpoint.resumed_approval(
      @env.get_env_var("ACTQL_TEST_CLIENT_APPROVE_VERIFIED_WIRE").unwrap(),
      native_checkpoint_limits(),
    ).unwrap(),
  }
  let operations = standalone_journal_access(host.database)
  assert_true(
    host.journal.transaction_with_reads(
      () => {
        host.issue_resume_grant_locked(
          binding.crypto,
          binding.file,
          binding.selection,
          binding.connection,
          scope,
          fabricated,
          operations,
          CheckTarget(MemberCheck(0)),
        )
      },
      reads=Some(operations.reads),
    )
    is Err(Checkpoint(StaleRevision)),
  )
  assert_true(
    host.database.scan_after("client_local_grant_originals", "")
    is Err(@sqlite.NotFound),
  )
  assert_eq(
    host.database.read("client_local_grant_custody", "issued").unwrap().body,
    b"0",
  )
  assert_eq(
    host.database.capacity_usage("client_local_grant_originals").unwrap().reserved_bytes,
    0L,
  )
  host.close().unwrap()
}

///|
// Test-only explicit unwrap of the old typed branch. It is never a fake
// positive-generation scope for preparation or a production fallback.
fn local_original_resume_grant_scope(
  grant : NativeLocalOriginalGrant,
) -> @credential.LocalCredentialScope {
  match grant {
    ResumeGrant(value) => @credential.local_credential_grant_scope(value)
    PreparationGrant(_) | SigningGrant(_) =>
      abort("test expected an original Resume grant")
  }
}

///|
test "resume grants bind distinct dispatches of identical bytes and refuse a second send of the same row" {
  let database = epoch_test_database("local-grant-equal-rows")
  defer database.close_checked().unwrap()
  let (journal, request, _) = resume_test_approved(database)
  guard journal.lookup(request, true) is Ok(Retained(run)) &&
    run.checkpoint is Some(checkpoint) else {
    fail("missing approval")
  }
  let (a, a_key, a_basis) = effect_row_test_binding(request, row="first")
  let (b, b_key, b_basis) = effect_row_test_binding(request, row="second")
  let limits = @host.client_effect_ledger_wire_limits()
  let prepare = basis => {
    @effect.issue_prepared_effect_ledger_entry(
      basis,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
  }
  let first = prepare(a_basis)
  let second = prepare(b_basis)
  let plan = (history, locator, key, basis) => {
    @host.client_plan_effect_row_dispatch(
      request,
      { ..checkpoint, effect_ledger: history, },
      locator,
      key,
      basis,
      () => true,
    )
  }
  guard plan([], a, a_key, a_basis) is Ok(AppendEffectDispatch(_, sent)) &&
    plan([first, second], b, b_key, b_basis)
    is Ok(AppendEffectDispatch(_, next)) else {
    fail("missing distinct dispatches")
  }
  assert_eq(sent.canonical_request_cid, next.canonical_request_cid)
  assert_not_eq(sent.logical_item_locator_cid, next.logical_item_locator_cid)
  assert_not_eq(sent.cid, next.cid)
  assert_true(@effect.effect_ledger_entry_follows(Some(second), next))
  assert_false(@effect.effect_ledger_entry_follows(Some(first), next))
  assert_true(plan([first], a, b_key, a_basis) is Err(InvalidEffectDispatch))
  assert_true(plan([second], a, b_key, b_basis) is Err(InvalidEffectDispatch))
  let (foreign, foreign_key, foreign_basis) = effect_row_test_binding(
    request,
    row="second",
    preview=sent.cid,
  )
  assert_true(
    plan([], foreign, foreign_key, foreign_basis) is Err(InvalidEffectDispatch),
  )
  let different = @effect.prepare_effect_ledger_basis(
    @host.client_request_logical_scope(request),
    b,
    b_key,
    b_basis.unit_definition_cid,
    b_basis.original_membership_cid,
    b_basis.intent_fingerprint_cid,
    sent.cid,
    b_basis.recovery_contract_cid,
    b_basis.capability,
    b_basis.reservation_evidence_cid,
    b_basis.retention_contract_cid,
  ).unwrap()
  assert_true(plan([second], b, b_key, different) is Err(InvalidEffectDispatch))
  let unknown = @host.client_effect_unknown_successor(next).unwrap()
  for history in [[second, next], [second, next, unknown]] {
    guard plan(history, b, b_key, b_basis) is Ok(RetainEffectDispatch(retained)) else {
      fail("a retained attempt must not lend a grant")
    }
    assert_eq(retained.wire, history[history.length() - 1].wire)
  }
}
