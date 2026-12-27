///|
fn register_private_result_intent(
  write : @sqlite.NativeStoreWrite,
  request : @payload.PublicationPayloadRequest,
  run_definition_cid : String,
  owner : (String, String),
) -> Result[Unit, NativePublicationStoreIssue] {
  let (run_key, checkpoint_cid) = owner
  register_private_result_capture(write, request, run_definition_cid, {
    run_key,
    capture: CheckpointCapture(checkpoint_cid),
  })
}

///|
let private_result_test_limits : @checkpoint.WireLimits = {
  max_wire_bytes: 65536,
  max_nodes: 4096,
  max_depth: 64,
}

///|
test "private direct Effect Result recovery keeps the original Run witness after reopen" {
  let label = "effect-direct-result-owner"
  guard native_payload_fixture(label, 65536L)
    is Some((store, authority, library, root)) else {
    return
  }
  let fixture = native_commit_fixture(store, authority, label)
  let definition = fixture.run_definition
  let definition_cid = @publication.publication_contract_identity(definition)
  let request = private_result_test_request(fixture, label)
  let scope = @run_host.client_request_logical_scope(request)
  let run_key = @run_host.client_request_scope_cid(request)
  let preview = native_payload_cid("direct-preview")
  let locator = @effect.prepare_logical_item_locator(
    scope, "program", "unit", "create", "\"row\"", 512, 4096, 256, 16,
  ).unwrap()
  let dispatch = @effect.prepare_effect_dispatch_key(
    scope, preview, "\"row\"", 4096, 256, 16,
  ).unwrap()
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    dispatch,
    native_payload_cid("unit"),
    native_payload_cid("member"),
    native_payload_cid("request"),
    native_payload_cid("lower-bound"),
    native_payload_cid("upper-bound"),
    "unavailable",
    native_payload_cid("reservation"),
    native_payload_cid("retention"),
  ).unwrap()
  let entry = @effect.issue_prepared_effect_ledger_entry(basis, 4096, 256, 16).unwrap()
  let entry_cid = @effect.effect_ledger_entry_cid(entry)
  let digest = @sha.text_hex("direct-capture").unwrap()
  let anchor = "sha256:" + digest
  let bundle = "1 " +
    entry_cid +
    " " +
    entry_cid +
    " sha256:" +
    @sha.text_hex(
      "actql-effect-ledger-bundle/0.1\n" + anchor + "\n" + entry_cid,
    ).unwrap()
  let witness = @utf8.encode(
    ["direct:" + digest, definition_cid, run_key, bundle].join("\n"),
  )
  let run_wire = @run_host.client_run_journal_row_body({
    request,
    definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: Some(native_payload_cid("direct-binding")),
    publication_policy_originals: None,
    effect_material_originals: Some("original Effect materials"),
    task_materials_cid: None,
    checkpoint: None,
    debug_park: None,
  }).unwrap()
  let crypto = store_private_result_test_crypto().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let wire = "[{\"value\":7}]"
  let body = @utf8.encode(wire)
  let snapshot = @publication.admit_captured_result_snapshot(
    fixture.definitions[0],
    fixture.artifacts[0],
    wire,
    ["value"],
    65536,
    4096,
    64,
  ).unwrap()
  let holding = @publication.effect_computation_record_holding_cid(
    definition, authority,
  ).unwrap()
  let payload = effect_result_payload_request(
    store,
    holding,
    fixture.captured_run,
    snapshot,
    fixture.orderings[0],
    native_payload_cid(label + "-private-codec"),
  ).unwrap()
  let generation = @payload.publication_payload_material_identity(payload)
  store
  .with_write(write => {
    write.insert("client_runs", run_key, run_wire).unwrap() |> ignore
    write.insert("client_effect_custody", run_key, witness).unwrap() |> ignore
    write
    .insert(
      @run_host.CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE,
      @run_host.client_effect_ledger_entry_key(run_key, anchor, anchor),
      @utf8.encode(@effect.effect_ledger_entry_wire(entry)),
    )
    .unwrap()
    |> ignore
    register_private_result_capture(write, payload, definition_cid, {
      run_key,
      capture: DirectCapture(anchor),
    }).bind(_ => {
      persist_private_result_payload(store, write, payload, crypto, key, body)
    })
  })
  .unwrap()
  let retained = store.database
    .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
    .unwrap()
  private_result_test_crash(store)
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  assert_eq(reopened.recover().unwrap().reclaimed, 0)
  assert_eq(
    reopened
    .with_read(read => {
      read_effect_result_payload_bytes(reopened, read, payload, crypto, key)
    })
    .unwrap(),
    body,
  )

  let foreign = native_payload_cid("foreign-direct-capture")
  let foreign_body = @utf8.encode(
    ["direct:" + foreign[7:].to_owned(), definition_cid, run_key, bundle].join(
      "\n",
    ),
  )
  let successor = reopened.database
    .compare_exchange("client_effect_custody", run_key, 0L, foreign_body)
    .unwrap()
  assert_true(reopened.recover() is Err(StateCollision))
  assert_eq(
    reopened.database.read(EFFECT_RESULT_OWNER_NAMESPACE, generation).unwrap().body,
    retained.body,
  )
  assert_true(reopened.inspect_payload(generation) is Ok(_))
  reopened.database
  .compare_exchange("client_effect_custody", run_key, successor, witness)
  .unwrap()
  |> ignore
  assert_eq(reopened.recover().unwrap().reclaimed, 0)
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
fn store_private_result_test_crypto() -> @signature.Library? {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) else {
    return None
  }
  Some(@signature.load_library(path).unwrap())
}

///|
test "awaiting Effect Result files contain only the existing authenticated ciphertext" {
  guard native_payload_fixture("effect-private-file", 65536L)
    is Some((store, authority, _, root)) else {
    return
  }
  let crypto = store_private_result_test_crypto().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let rows = b"[{\"value\":7}]"
  let request = native_payload_request(
    authority,
    "effect-private-file",
    raw_cipher_envelope_bytes(rows.length().to_int64()),
  )
  let generation = @payload.publication_payload_material_identity(request)
  store
  .with_write(write => {
    register_private_result_intent(
      write,
      request,
      native_payload_cid("effect-private-run"),
      (
        native_payload_cid("effect-private-request"),
        native_payload_cid("effect-private-checkpoint"),
      ),
    ).bind(_ => {
      persist_private_result_payload(store, write, request, crypto, key, rows)
    })
  })
  .unwrap()
  let seal = store.inspect_payload(generation).unwrap()
  let reader = store
    .open_payload_reader(generation, expected_seal=seal)
    .unwrap()
  let chunk = reader.next(65536).unwrap()
  assert_true(!chunk.eof)
  let end = reader.next(65536).unwrap()
  assert_true(end.eof)
  assert_true(end.bytes.is_empty())
  reader.finish().unwrap()
  assert_true(chunk.bytes != rows)
  assert_eq(
    crypto
    .open_private_evidence(key, "effect_capture", generation, chunk.bytes)
    .unwrap(),
    rows,
  )
  assert_true(
    crypto.open_private_evidence(key, "effect_preview", generation, chunk.bytes)
    is Err(_),
  )
  assert_true(
    crypto.open_private_evidence(
      key,
      "effect_capture",
      native_payload_cid("foreign-generation"),
      chunk.bytes,
    )
    is Err(_),
  )
  assert_true(
    crypto.open_private_evidence(
      Bytes::make(32, 0),
      "effect_capture",
      generation,
      chunk.bytes,
    )
    is Err(_),
  )
  assert_true(
    store.database.scan_after("publication_payload", generation)
    is Err(@sqlite.NotFound),
  )
  assert_true(
    store.with_read(read => {
      read_effect_result_payload_bytes(
        store,
        read,
        request,
        crypto,
        Bytes::make(32, 0),
      )
    })
    is Err(PrivateEvidence(CipherRejected)),
  )
  let path = @utf8.encode(root + "/" + seal.object_name + "\u{0000}")
  let fd = open_published_test_payload(path, 1)
  assert_true(fd >= 0)
  assert_eq(
    overwrite_published_test_payload(
      fd,
      Bytes::make(1, chunk.bytes[0] ^ 1),
      1L,
      0L,
    ),
    1L,
  )
  assert_eq(close_published_test_payload(fd), 0)
  assert_true(
    store.with_read(read => {
      read_effect_result_payload_bytes(store, read, request, crypto, key)
    })
    is Err(DigestMismatch),
  )
  store.root.reclaim_generation(seal.object_name, seal.generation).unwrap()
  assert_true(
    store.with_read(read => {
      read_effect_result_payload_bytes(store, read, request, crypto, key)
    })
    is Err(DigestMismatch),
  )
  let absent = native_payload_request(
    authority,
    "effect-private-absent",
    raw_cipher_envelope_bytes(rows.length().to_int64()),
  )
  assert_true(
    store.with_read(read => {
      read_effect_result_payload_bytes(store, read, absent, crypto, key)
    })
    is Err(SelectedResultMissing),
  )
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
test "saved Effect Result reopens only through its exact Captured Run reference" {
  guard native_payload_fixture("effect-exact-reference", 65536L)
    is Some((store, authority, _, _)) else {
    return
  }
  let fixture = native_commit_fixture(
    store, authority, "effect-exact-reference",
  )
  let crypto = store_private_result_test_crypto().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let wire = "[{\"value\":7}]"
  let snapshot = @publication.admit_captured_result_snapshot(
    fixture.definitions[0],
    fixture.artifacts[0],
    wire,
    ["value"],
    65536,
    4096,
    64,
  ).unwrap()
  let holding = @publication.effect_computation_record_holding_cid(
    fixture.run_definition,
    authority,
  ).unwrap()
  let codec = native_payload_cid("effect-exact-reference-codec")
  let request = effect_result_payload_request(
    store,
    holding,
    fixture.captured_run,
    snapshot,
    fixture.orderings[0],
    codec,
  ).unwrap()
  store
  .with_write(write => {
    register_private_result_intent(
      write,
      request,
      @publication.publication_contract_identity(fixture.run_definition),
      (
        native_payload_cid("effect-exact-request"),
        native_payload_cid("effect-exact-checkpoint"),
      ),
    ).bind(_ => {
      persist_private_result_payload(
        store,
        write,
        request,
        crypto,
        key,
        @utf8.encode(wire),
      )
    })
  })
  .unwrap()
  assert_true(
    store.with_publication_read(read => {
      read.read_effect_result_payload(
        fixture.run_definition,
        fixture.captured_run,
        snapshot,
        fixture.orderings[0],
        codec,
        crypto,
        key,
        private_result_test_limits,
      )
    })
    is Err(StateCollision),
  )
  let plaintext = store
    .with_read(read => {
      read_effect_result_payload_bytes(store, read, request, crypto, key)
    })
    .unwrap()
  let restored = @publication.admit_captured_result_payload(
    snapshot,
    @utf8.decode(plaintext),
    65536,
    4096,
    64,
  ).unwrap()
  assert_eq(
    @publication.captured_result_snapshot_reference(restored),
    @publication.captured_result_snapshot_reference(snapshot),
  )
  let wrong = effect_result_payload_request(
    store,
    holding,
    fixture.captured_run,
    snapshot,
    fixture.orderings[0],
    native_payload_cid("foreign-codec"),
  ).unwrap()
  assert_true(
    store.with_read(read => {
      read_effect_result_payload_bytes(store, read, wrong, crypto, key)
    })
    is Err(StateCollision),
  )
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
fn private_result_test_request(
  fixture : NativePublicationCommitFixture,
  label : String,
) -> @run_host.ClientRequestIdentity {
  let authority = fixture.authority_scope_cid
  let program = native_payload_cid(label + "-program")
  let parameters = native_payload_cid(label + "-parameters")
  let input = @run_host.source_free_caller_input_intent_cid()
  let scope = native_payload_cid(
    "{\"authority_scope_cid\":\"\{authority}\",\"caller_request_id\":\"\{label}\",\"version\":\"actql-logical-request/0.1\"}",
  )
  let intent = native_payload_cid(
    "{\"caller_input_intent_cid\":\"\{input}\",\"parameter_values_cid\":\"\{parameters}\",\"program_definition_cid\":\"\{program}\",\"version\":\"actql-logical-request-intent/0.1\"}",
  )
  @run_host.admit_source_free_client_request_identity_record(
    authority, label, program, parameters, input, scope, intent,
  ).unwrap()
}

///|
fn private_result_test_checkpoint(
  run : @publication.PublicationContract,
  run_id : String,
) -> @checkpoint.SealedCheckpoint {
  @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "private-result-review",
      continuation_state_cid: native_payload_cid("private-result-continuation"),
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id="private-unit",
        run_definition_cid=@publication.publication_contract_identity(run),
      ),
      phase: @checkpoint.Commit,
      kind: @checkpoint.EffectSet,
      required_artifact_cid: native_payload_cid("private-result-effect"),
      review_projection_cid: native_payload_cid("private-result-preview"),
      requirements: [@checkpoint.EffectScopeApproved],
      reason_code: "effect_review",
      human_summary: "Approve the Effect",
      created_at: "2026-09-20T00:00:01.000Z",
      expires_at: "2026-09-20T01:00:00.000Z",
    },
    private_result_test_limits,
  ).unwrap()
}

///|
fn private_result_test_run_wire(
  request : @run_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  checkpoint : @checkpoint.SealedCheckpoint,
  state : String?,
) -> Bytes {
  let checkpoint = state.map(wire => {
    let view = @checkpoint.admit_run_state_wire(
      wire, private_result_test_limits,
    ).unwrap()
    @run_host.client_checkpoint_journal_row_body({
      artifact: checkpoint,
      updated_at: "2026-09-20T00:00:02.000Z",
      declared_results: ["answer"],
      unknown_effects: [],
      state: view,
      resolution_cid: None,
      verified_wire: None,
      resume_intent_id: None,
      resume_intent: None,
      source_read_entered_generation: None,
      settlement_only: false,
      effect_ledger: [],
      effect_authorization: Some({
        authorities: [{ key_id: "review-key", reviewer_id: "reviewer", }],
        decision_subject_cid: native_payload_cid("private-result-decision"),
        requested_claims: [PartialApplicationAccepted],
        configuration_cid: None,
      }),
      binding: {
        authorization_context_cid: native_payload_cid(
          "private-result-authorization",
        ),
        environment_binding_cid: native_payload_cid(
          "private-result-environment",
        ),
      },
    }).unwrap()
  })
  @run_host.client_run_journal_row_body({
    request,
    definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: None,
    publication_policy_originals: None,
    effect_material_originals: None,
    task_materials_cid: None,
    debug_park: None,
    checkpoint,
  }).unwrap()
}

///|
// Drop the exact OS handles without entering Store::close's recovery pass.
// This leaves the durable database and file at the selected crash boundary.
fn private_result_test_crash(store : Store) -> Unit {
  store.database.close_checked().unwrap()
  store.lock.unwrap().close_checked().unwrap()
  store.root.close().unwrap()
}

///|
#borrow(database)
extern "C" fn legacy_test_effect_capture_fail_commit_after(
  database : @legacy_handle.LegacyDatabase,
  skip : Int32,
  reply_lost : Int32,
) -> Unit = "actql_native_sqlite_test_fail_commit_after"

///|
test "private Effect Capture COMMIT preserves its exact custody for an unconfirmed stop" {
  for committed in [false, true] {
    let label = "effect-capture-cut-" + committed.to_string()
    let (store, authority, library, root) = native_payload_fixture(
      label, 65536L,
    ).unwrap()
    let fixture = native_commit_fixture(store, authority, label)
    let run = fixture.run_definition
    let run_cid = @publication.publication_contract_identity(run)
    let run_id = @publication.run_definition_run_id(run).unwrap()
    let request = private_result_test_request(fixture, label)
    let run_key = @run_host.client_request_scope_cid(request)
    let checkpoint = private_result_test_checkpoint(run, run_id)
    let run_body = private_result_test_run_wire(request, run, checkpoint, None)
    store.database.insert("client_runs", run_key, run_body).unwrap() |> ignore
    let crypto = store_private_result_test_crypto().unwrap()
    let key = Bytes::makei(32, index => index.to_byte())
    let body = b"[{\"value\":7}]"
    let captured = fixture.captured_run
    let captured_cid = @publication.publication_contract_identity(captured)
    let captured_wire = @publication.publication_contract_json(captured)
    let holding = @publication.effect_computation_record_holding_cid(
      run, authority,
    ).unwrap()
    let snapshot = @publication.admit_captured_result_snapshot(
      fixture.definitions[0],
      fixture.artifacts[0],
      "[{\"value\":7}]",
      ["value"],
      65536,
      4096,
      64,
    ).unwrap()
    let payload = effect_result_payload_request(
      store,
      holding,
      captured,
      snapshot,
      fixture.orderings[0],
      native_payload_cid("capture-cut-codec"),
    ).unwrap()
    let generation = @payload.publication_payload_material_identity(payload)
    store
    .with_write(write => {
      register_private_result_intent(
        write,
        payload,
        run_cid,
        (run_key, checkpoint.checkpoint_cid),
      ).bind(_ => {
        persist_private_result_payload(store, write, payload, crypto, key, body)
      })
    })
    .unwrap()
    let result_owner = store.database
      .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
      .unwrap()
    let result_file = store.inspect_payload(generation).unwrap().object_name
    let capture = prepare_private_effect_custody(
      store, holding, "effect_capture", captured_cid, captured_wire, "effect_capture_custody",
      "effect-capture", "retired", crypto, key,
    ).unwrap()
    // The Capture owns this COMMIT. Cut its reply before or after SQLite
    // applies it, leaving the independently sealed Result's original in place.
    legacy_test_effect_capture_fail_commit_after(
      store.database.legacy_sqlite_original().unwrap(),
      0,
      if committed {
        1
      } else {
        0
      },
    )
    assert_true(
      store.with_write(write => capture.persist(write))
      is Err(
        Database(@sqlite.Physical(_))
        | PrivateCaptureRollback(Database(@sqlite.Physical(_)), _),
      ),
    )
    let retained_capture = store.database.read(
      "effect_capture_custody", holding,
    )
    assert_eq(retained_capture is Ok(_), committed)
    private_result_test_crash(store)
    let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
    for _ in 0..<2 {
      let read : Result[Result[String, Unit], NativePublicationStoreIssue] = reopened.observe_effect_capture(
        run,
        captured_cid,
        crypto,
        _ => Ok(key),
        standalone_publication_read_entry(),
      )
      let observed_capture = reopened.database.read(
        "effect_capture_custody", holding,
      )
      if committed {
        assert_eq(read.unwrap().unwrap(), captured_wire)
        assert_eq(
          observed_capture.unwrap().revision,
          retained_capture.unwrap().revision,
        )
        assert_eq(
          observed_capture.unwrap().body,
          retained_capture.unwrap().body,
        )
      } else {
        assert_true(read is Err(Database(@sqlite.NotFound)))
        assert_true(observed_capture is Err(@sqlite.NotFound))
      }
      let observed_owner = reopened.database
        .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
        .unwrap()
      assert_eq(observed_owner.revision, result_owner.revision)
      assert_eq(observed_owner.body, result_owner.body)
      assert_true(
        reopened.root.inspect_generation(result_file).unwrap() is Some(_),
      )
      assert_eq(
        reopened.database.read("client_runs", run_key).unwrap().body,
        run_body,
      )
    }
    private_result_test_crash(reopened)
    crypto.close_checked().unwrap()
  }
}

///|
test "private Effect Result recovery retains unknown outcomes and retires exact terminal owners" {
  for
    mode in [
      "preapproval", "pending-publication", "unknown-outcome", "lost-commit", "reclaimed-run",
    ] {
    let label = "effect-private-" + mode
    guard native_payload_fixture(label, 65536L)
      is Some((store, authority, library, root)) else {
      return
    }
    let fixture = native_commit_fixture(store, authority, label)
    let request = private_result_test_request(fixture, label)
    let run_key = @run_host.client_request_scope_cid(request)
    let run_cid = @publication.publication_contract_identity(
      fixture.run_definition,
    )
    let run_id = @publication.run_definition_run_id(fixture.run_definition).unwrap()
    let checkpoint = private_result_test_checkpoint(
      fixture.run_definition,
      run_id,
    )
    let crypto = store_private_result_test_crypto().unwrap()
    let key = Bytes::makei(32, index => index.to_byte())
    let body = b"[{\"value\":7}]"
    let private_request = native_payload_request(
      authority,
      label + "-ciphertext",
      raw_cipher_envelope_bytes(body.length().to_int64()),
    )
    let generation = @payload.publication_payload_material_identity(
      private_request,
    )
    let waiting = @checkpoint.prepare_waiting_run_state_body(
      checkpoint,
      "2026-09-20T00:00:02.000Z",
      ["answer"],
      private_result_test_limits,
    ).unwrap()
    let resuming = @checkpoint.issue_lifecycle_run_state(
      run_id,
      Resuming,
      "2026-09-20T00:00:02.000Z",
      ["answer"],
      private_result_test_limits,
    ).unwrap()
    let succeeded = @publication.issue_succeeded_run_state_wire(
      run_id,
      "2026-09-20T00:00:03.000Z",
      ["answer"],
      ["answer"],
      ["available"],
      ["confirmed_present"],
      ["2026-09-20T00:00:03.000Z"],
      65536,
      4096,
      64,
    ).unwrap()
    let initial = private_result_test_run_wire(
      request,
      fixture.run_definition,
      checkpoint,
      if mode == "preapproval" {
        None
      } else if mode == "pending-publication" {
        Some(resuming)
      } else if mode == "unknown-outcome" {
        Some(
          @publication.issue_effect_free_unpublished_run_state_wire(
            run_id,
            "2026-09-20T00:00:02.000Z",
            ["answer"],
            true,
            false,
            private_result_test_limits.max_wire_bytes,
            private_result_test_limits.max_nodes,
            private_result_test_limits.max_depth,
            execution_unknown=true,
          ).unwrap(),
        )
      } else {
        Some(waiting)
      },
    )
    assert_eq(
      store.database.insert("client_runs", run_key, initial).unwrap(),
      0L,
    )
    store
    .with_write(write => {
      register_private_result_intent(
        write,
        private_request,
        run_cid,
        (run_key, checkpoint.checkpoint_cid),
      ).bind(_ => {
        persist_private_result_payload(
          store, write, private_request, crypto, key, body,
        )
      })
    })
    .unwrap()
    let seal = store.inspect_payload(generation).unwrap()
    if mode == "lost-commit" {
      store.database.begin_immediate().unwrap()
      let terminal = private_result_test_run_wire(
        request,
        fixture.run_definition,
        checkpoint,
        Some(succeeded),
      )
      assert_eq(
        store.database
        .compare_exchange("client_runs", run_key, 0L, terminal)
        .unwrap(),
        1L,
      )
      test_payload_admission_lose_commit_reply(store.database, 1)
      assert_true(store.database.commit() is Err(_))
      assert_true(
        store.database.transaction_state()
        is Ok(@sqlite.NoActiveSqliteTransaction),
      )
    } else if mode == "reclaimed-run" {
      store.database.begin_immediate().unwrap()
      store.database.remove_exact("client_runs", run_key, 0L, initial).unwrap()
      store.database.commit().unwrap()
    }
    private_result_test_crash(store)
    let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
    if mode == "unknown-outcome" {
      let owner = reopened.database
        .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
        .unwrap()
      let reader = reopened
        .open_payload_reader(generation, expected_seal=seal)
        .unwrap()
      let original = reader.next(65536).unwrap()
      assert_true(!original.bytes.is_empty())
      assert_true(reader.next(65536).unwrap().eof)
      reader.finish().unwrap()
      let path = @utf8.encode(root + "/" + seal.object_name + "\u{0000}")
      let fd = open_published_test_payload(path, 1)
      assert_true(fd >= 0)
      let altered = Bytes::makei(1, _ => original.bytes[0] ^ 1)
      assert_eq(overwrite_published_test_payload(fd, altered, 1L, 0L), 1L)
      assert_eq(close_published_test_payload(fd), 0)
      assert_eq(reopened.recover().unwrap().reclaimed, 0)
      let retained = reopened.database
        .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
        .unwrap()
      assert_eq(retained.revision, owner.revision)
      assert_eq(retained.body, owner.body)
      assert_true(
        reopened.root.inspect_generation(seal.object_name).unwrap() is Some(_),
      )
      private_result_test_crash(reopened)
      crypto.close_checked().unwrap()
      continue
    }
    let recovered = reopened.recover().unwrap()
    if mode == "pending-publication" {
      assert_eq(recovered.reclaimed, 0)
      assert_eq(
        reopened
        .with_read(read => {
          read_effect_result_payload_bytes(
            reopened, read, private_request, crypto, key,
          )
        })
        .unwrap(),
        body,
      )
      // Reconcile this same checkpoint, then retire the exact private file.
      let terminal = private_result_test_run_wire(
        request,
        fixture.run_definition,
        checkpoint,
        Some(succeeded),
      )
      assert_eq(
        reopened.database
        .compare_exchange("client_runs", run_key, 0L, terminal)
        .unwrap(),
        1L,
      )
      assert_eq(reopened.recover().unwrap().reclaimed, 1)
    } else {
      assert_eq(recovered.reclaimed, 1)
    }
    assert_true(
      reopened.root.inspect_generation(seal.object_name).unwrap() is None,
    )
    assert_true(
      reopened.inspect_payload(fixture.material_generation_cid) is Ok(_),
    )
    assert_eq(reopened.recover().unwrap().reclaimed, 0)
    assert_true(reopened.close().unwrap())
    crypto.close_checked().unwrap()
  }
}

///|
extern "C" fn effect_recovery_sql_steps(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
async fn assert_private_result_index_fixture(
  path : String,
  count : String,
) -> Unit {
  let inspect =
    #| import assert from 'node:assert/strict';
    #| import {DatabaseSync} from 'node:sqlite';
    #| const db = new DatabaseSync(process.argv[1], {readOnly: true});
    #| assert.equal(db.prepare('PRAGMA user_version').get().user_version, 3);
    #| const index = db.prepare("SELECT count(*) AS n FROM sqlite_schema WHERE type='index' AND name='actql_private_effect_result_recovery'");
    #| assert.equal(index.get().n, Number(process.argv[2]));
    #| db.close();
  let result = @process.run("node", [
    "--input-type=module", "-e", inspect, path, count,
  ])
  assert_eq(result.exit_code, 0)
}

///|
async test "opening an index-free version 3 standalone Store enables private Result recovery" {
  let label = "private-result-recovery-existing-store"
  guard native_payload_test_location(label) is Some((authority, library, root)) else {
    return
  }
  let directory = @filesystem.open_root(root).unwrap()
  admit_store_format(directory, root, true).unwrap()
  directory.close().unwrap()
  let path = root + "/.actql-publication.sqlite3"
  let create =
    #| import {DatabaseSync} from 'node:sqlite';
    #| const db = new DatabaseSync(process.argv[1]);
    #| // Existing-only open compares the retained table DDL byte for byte.
    #| db.exec('PRAGMA journal_mode=WAL;'
    #|   + 'CREATE TABLE actql_records(namespace TEXT NOT NULL,record_key TEXT NOT NULL,'
    #|   + 'revision INTEGER NOT NULL CHECK(revision >= 0),body BLOB NOT NULL,'
    #|   + 'PRIMARY KEY(namespace, record_key)) STRICT;'
    #|   + 'CREATE TABLE actql_capacity(namespace TEXT NOT NULL,reservation_key TEXT NOT NULL,'
    #|   + 'reserved_bytes INTEGER NOT NULL CHECK(reserved_bytes >= 0),'
    #|   + 'reserved_objects INTEGER NOT NULL CHECK(reserved_objects >= 0),'
    #|   + 'PRIMARY KEY(namespace, reservation_key)) STRICT;'
    #|   + 'CREATE TABLE actql_claims(namespace TEXT NOT NULL,claim_key TEXT NOT NULL,'
    #|   + 'ordinal INTEGER NOT NULL CHECK(ordinal > 0),PRIMARY KEY(namespace, claim_key),'
    #|   + 'UNIQUE(namespace, ordinal)) STRICT;'
    #|   + 'PRAGMA user_version=3;');
    #| db.close();
  let created = @process.run("node", ["--input-type=module", "-e", create, path])
  assert_eq(created.exit_code, 0)
  let request = native_payload_request(authority, label, 1024L)
  let generation = @payload.publication_payload_material_identity(request)
  // The existing-only SQLite opener supplies a Database for point access.
  // The normal publication Store opener owns admission and recovery.
  let existing = library.open_existing_database(path, 65536L).unwrap()
  let write = existing.enter_store_operation(None).unwrap()
  register_private_result_intent(
    write,
    request,
    native_payload_cid(label + "-definition"),
    (
      native_payload_cid(label + "-uncommitted-run"),
      native_payload_cid(label + "-checkpoint"),
    ),
  ).unwrap()
  existing.close_checked().unwrap()
  assert_private_result_index_fixture(path, "0")

  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  assert_eq(reopened.recover().unwrap().reclaimed, 1)
  assert_eq(
    reopened.database.read(EFFECT_RESULT_OWNER_NAMESPACE, generation).unwrap().body,
    b"retired",
  )
  assert_eq(reopened.recover().unwrap().reclaimed, 0)
  assert_true(reopened.close().unwrap())
  assert_private_result_index_fixture(path, "1")
}

///|
test "private Effect Result recovery visits live owners regardless of retired history" {
  for retired in [0, 100, 1000] {
    let label = "private-result-recovery-index-\{retired}"
    guard native_payload_fixture(label, 65536L)
      is Some((store, authority, _, _)) else {
      return
    }
    let fixture = native_commit_fixture(store, authority, label)
    let request = private_result_test_request(fixture, label)
    let run_key = @run_host.client_request_scope_cid(request)
    let run_definition_cid = @publication.publication_contract_identity(
      fixture.run_definition,
    )
    let run_id = @publication.run_definition_run_id(fixture.run_definition).unwrap()
    let checkpoint = private_result_test_checkpoint(
      fixture.run_definition,
      run_id,
    )
    let waiting = @checkpoint.prepare_waiting_run_state_body(
      checkpoint,
      "2026-09-20T00:00:02.000Z",
      ["answer"],
      private_result_test_limits,
    ).unwrap()
    let body = private_result_test_run_wire(
      request,
      fixture.run_definition,
      checkpoint,
      Some(waiting),
    )
    store.database.insert("client_runs", run_key, body).unwrap() |> ignore
    for i in 0..<retired {
      let key = native_payload_cid("retired-private-result-\{i}")
      store.database
      .insert(EFFECT_RESULT_OWNER_NAMESPACE, key, b"staged")
      .unwrap()
      |> ignore
      store.database
      .compare_exchange(EFFECT_RESULT_OWNER_NAMESPACE, key, 0L, b"retired")
      .unwrap()
      |> ignore
    }
    for i in 0..<2 {
      let label = label + "-owner-\{i}"
      let private_request = native_payload_request(authority, label, 1024L)
      store
      .with_write(write => {
        register_private_result_intent(
          write,
          private_request,
          run_definition_cid,
          (run_key, checkpoint.checkpoint_cid),
        )
      })
      .unwrap()
    }
    let measure = @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1")
    let scan_and_recover = store
      .with_write(write => {
        let read = write.read_access()
        let before_scan = effect_recovery_sql_steps(2)
        let first = read.scan_after(EFFECT_RESULT_OWNER_NAMESPACE, "")
        let (ordered, exhausted) = if first is Ok(first) &&
          read.scan_after(EFFECT_RESULT_OWNER_NAMESPACE, first.key) is Ok(next) {
          (
            first.key < next.key,
            read.scan_after(EFFECT_RESULT_OWNER_NAMESPACE, next.key)
            is Err(@sqlite.NotFound),
          )
        } else {
          (false, false)
        }
        let owner_steps = effect_recovery_sql_steps(2) - before_scan
        let before_recovery = effect_recovery_sql_steps(2)
        let recovered = recover_private_effect_results(store, write, None)
        let total_steps = effect_recovery_sql_steps(2) - before_recovery
        Ok((ordered, exhausted, owner_steps, total_steps, recovered))
      })
      .unwrap()
    let (ordered, exhausted, owner_steps, total_steps, recovered) = scan_and_recover
    assert_true(ordered && exhausted)
    assert_true(recovered is Ok(0))
    if measure {
      assert_eq(owner_steps, 3L)
      assert_eq(total_steps - owner_steps, 2L)
      println(
        "private_result_recovery retired=\{retired} fetched=2 run_reads=\{total_steps - owner_steps}",
      )
    }

    // Only an exact, revision-one tombstone is a valid exclusion.
    store.database
    .insert(EFFECT_RESULT_OWNER_NAMESPACE, "invalid-owner", b"staged")
    .unwrap()
    |> ignore
    store.database
    .compare_exchange(
      EFFECT_RESULT_OWNER_NAMESPACE,
      "invalid-owner",
      0L,
      b"invalid",
    )
    .unwrap()
    |> ignore
    assert_true(
      store.with_write(write => {
        recover_private_effect_results(store, write, None)
      })
      is Err(StateCollision),
    )
    private_result_test_crash(store)
  }
}

///|
test "terminal Effect reclaims only its authenticated private Result generation" {
  guard native_payload_fixture("effect-terminal-private-result", 65536L)
    is Some((store, authority, library, root)) else {
    fail("original SQLite fixture is required")
  }
  let fixture = native_commit_fixture(
    store, authority, "effect-terminal-private-result",
  )
  let request = private_result_test_request(fixture, "terminal-private-result")
  let run = fixture.run_definition
  let run_cid = @publication.publication_contract_identity(run)
  let checkpoint = private_result_test_checkpoint(
    run,
    @publication.run_definition_run_id(run).unwrap(),
  )
  let snapshot = @publication.admit_captured_result_snapshot(
    fixture.definitions[0],
    fixture.artifacts[0],
    "[{\"value\":7}]",
    ["value"],
    65536,
    4096,
    64,
  ).unwrap()
  let holding = @publication.effect_computation_record_holding_cid(
    run, authority,
  ).unwrap()
  let selected = effect_result_payload_request(
    store,
    holding,
    fixture.captured_run,
    snapshot,
    fixture.orderings[0],
    native_payload_cid("terminal-result-codec"),
  ).unwrap()
  let expected = @run_host.client_request_scope_cid(request)
  let crypto = store_private_result_test_crypto().unwrap()
  let key = Bytes::makei(32, index => index.to_byte())
  let other = native_payload_request(
    authority,
    "terminal-result-unrelated",
    raw_cipher_envelope_bytes(13L),
  )
  for
    (payload, run_key) in [
      (selected, expected),
      (other, native_payload_cid("another-run")),
    ] {
    store
    .with_write(write => {
      register_private_result_intent(
        write,
        payload,
        run_cid,
        (run_key, checkpoint.checkpoint_cid),
      ).bind(_ => {
        persist_private_result_payload(
          store, write, payload, crypto, key, b"[{\"value\":7}]",
        )
      })
    })
    .unwrap()
  }
  let selected_generation = @payload.publication_payload_material_identity(
    selected,
  )
  let sibling = @payload.publication_payload_material_identity(other)
  let other_seal = store.inspect_payload(sibling).unwrap()
  let before = store.capacity_usage().unwrap()
  let retire = write => {
    store.reclaim_terminal_effect_results(
      write,
      run,
      request,
      checkpoint,
      fixture.captured_run,
    )
  }
  store.database.begin_immediate().unwrap()
  assert_true(store.with_write(retire) is Err(StateCollision))
  store.database.rollback().unwrap()
  assert_true(store.inspect_payload(selected_generation) is Ok(_))
  assert_true(
    store.with_write(write => {
      reclaim_private_result_intent(
        store,
        write,
        selected_generation,
        exact_owner=Some(
          (
            run_cid,
            native_payload_cid("other-intent"),
            checkpoint.checkpoint_cid,
          ),
        ),
      )
    })
    is Err(StateCollision),
  )
  assert_true(store.inspect_payload(selected_generation) is Ok(_))
  store.with_write(retire).unwrap()
  store.with_write(retire).unwrap()
  assert_true(store.inspect_payload(selected_generation) is Err(_))
  assert_eq(
    store.inspect_payload(sibling).unwrap().generation,
    other_seal.generation,
  )
  assert_eq(
    store.database
    .read(EFFECT_RESULT_OWNER_NAMESPACE, selected_generation)
    .unwrap().body,
    b"retired",
  )
  assert_eq(
    store.database.read(EFFECT_RESULT_OWNER_NAMESPACE, sibling).unwrap().revision,
    0L,
  )
  let after = store.capacity_usage().unwrap()
  assert_eq(after.reserved_objects, before.reserved_objects - 1L)
  assert_eq(
    after.reserved_bytes,
    before.reserved_bytes -
    @payload.publication_payload_request_max_bytes(selected),
  )
  assert_true(
    store.root.inspect_generation(
      @payload.publication_payload_object_name(selected),
    )
    is Ok(None),
  )
  // A missing sealed record is unresolved for this committed capture.
  // The preallocation recovery path can still retire its own empty intents.
  let missing = native_payload_request(
    authority, "terminal-missing-result", 1024L,
  )
  let missing_generation = @payload.publication_payload_material_identity(
    missing,
  )
  store
  .with_write(write => {
    register_private_result_intent(
      write,
      missing,
      run_cid,
      (expected, checkpoint.checkpoint_cid),
    )
  })
  .unwrap()
  assert_true(
    store.with_write(write => {
      reclaim_private_result_intent(
        store,
        write,
        missing_generation,
        exact_owner=Some((run_cid, expected, checkpoint.checkpoint_cid)),
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  assert_eq(
    store.database
    .read(EFFECT_RESULT_OWNER_NAMESPACE, missing_generation)
    .unwrap().revision,
    0L,
  )
  private_result_test_crash(store)
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let retired = reopened.database
    .read(EFFECT_RESULT_OWNER_NAMESPACE, selected_generation)
    .unwrap()
  assert_eq(retired.revision, 1L)
  assert_eq(retired.body, b"retired")
  assert_true(
    reopened.root.inspect_generation(
      @payload.publication_payload_object_name(selected),
    )
    is Ok(None),
  )
  assert_eq(
    reopened.inspect_payload(sibling).unwrap().generation,
    other_seal.generation,
  )
  private_result_test_crash(reopened)
  crypto.close_checked().unwrap()
}

///|
test "private Effect Result cleanup returns its exact pending writer" {
  let label = "private-result-pending-writer"
  guard native_payload_fixture(label, 4096L) is Some((store, authority, _, _)) else {
    return
  }
  let definition = native_payload_cid(label + "-run")
  let scope = native_payload_cid(label + "-scope")
  let checkpoint = native_payload_cid(label + "-checkpoint")
  let request = native_payload_request(authority, label, 128L)
  let sibling = native_payload_request(authority, label + "-sibling", 128L)
  let generation = @payload.publication_payload_material_identity(request)
  let other = @payload.publication_payload_material_identity(sibling)
  store
  .with_write(write => {
    register_private_result_intent(
      write,
      request,
      definition,
      (scope, checkpoint),
    )
  })
  .unwrap()
  for payload in [request, sibling] {
    let writer = store.begin_payload(payload).unwrap()
    writer.append(b"partial original").unwrap()
    retain_pending_writer(store, writer.record, writer.physical, false).unwrap()
  }
  let sibling_pending = store.pending_writers.get(other).unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 2L)
  let reclaim = exact_owner => {
    store.with_write(write => {
      reclaim_private_result_intent(
        store,
        write,
        generation,
        exact_owner=Some(exact_owner),
      )
    })
  }
  assert_true(
    reclaim((definition, native_payload_cid("other-scope"), checkpoint))
    is Err(StateCollision),
  )
  assert_true(store.pending_writers.contains(generation))
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 2L)
  assert_true(reclaim((definition, scope, checkpoint)) is Ok(_))
  assert_false(store.pending_writers.contains(generation))
  assert_true(
    physical_equal(store.pending_writers.get(other).unwrap(), sibling_pending),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 1L)
  let owner = store.database
    .read(EFFECT_RESULT_OWNER_NAMESPACE, generation)
    .unwrap()
  assert_eq(owner.revision, 1L)
  assert_eq(owner.body, b"retired")
  reclaim((definition, scope, checkpoint)).unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 1L)
  assert_true(store.acquire_payload_cleanup(sibling).unwrap().retry().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 0L)
  assert_true(store.close().unwrap())
}

///|
fn payload_cleanup_reader(store : Store, authority : String) -> PayloadReader {
  let request = native_payload_request(authority, "payload-cleanup-reader", 16L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"payload").unwrap()
  let seal = writer.seal().unwrap()
  store.open_payload_reader(seal.material_generation_cid).unwrap()
}

///|
test "Store cleanup returns only its retained payload reader pin" {
  guard native_payload_fixture("confirmed-payload-reader-close", 64L)
    is Some((store, authority, library, root)) else {
    return
  }
  let retained = payload_cleanup_reader(store, authority)
  let generation = retained.material_generation_cid
  let seal = store.inspect_payload(generation).unwrap()
  let capacity_of = (owner : Store) => {
    let usage = owner.capacity_usage().unwrap()
    (usage.reserved_bytes, usage.reserved_objects)
  }
  let capacity = capacity_of(store)
  assert_true(capacity.0 > 0L)
  assert_eq(capacity.1, 1L)
  let external = store.open_payload_reader(generation).unwrap()
  store.pending_payload_verification = Some(PinnedReader(retained))
  assert_eq(store.active_readers.get(generation), Some(2))

  assert_true(store.close() is Err(CleanupPending))
  assert_true(retained.closed)
  assert_true(store.pending_payload_verification is None)
  assert_eq(store.active_readers.get(generation), Some(1))
  assert_eq(external.next(16).unwrap().bytes, b"payload")
  retained.close().unwrap()
  assert_eq(store.active_readers.get(generation), Some(1))
  assert_eq(capacity_of(store), capacity)

  external.close().unwrap()
  assert_true(store.active_readers.is_empty())
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())

  let reopened = open_store(library, root, authority, 64L, 8L, 65536L).unwrap()
  assert_eq(capacity_of(reopened), capacity)
  let cold = reopened
    .open_payload_reader(generation, expected_seal=seal)
    .unwrap()
  assert_eq(cold.next(16).unwrap().bytes, b"payload")
  assert_true(cold.next(16).unwrap().eof)
  cold.finish().unwrap()
  assert_eq(capacity_of(reopened), capacity)
  assert_true(reopened.close().unwrap())
}

///|
#borrow(reader)
extern "C" fn lose_payload_reader_close_ack(
  reader : @filesystem.Reader,
) -> Int32 = "actql_native_filesystem_test_reader_consumed_unknown"

///|
test "Store shutdown holds the exact payload reader after close acknowledgement is lost" {
  guard native_payload_fixture("unknown-payload-reader-close", 64L)
    is Some((store, authority, _, _)) else {
    return
  }
  let reader = payload_cleanup_reader(store, authority)
  let generation = reader.material_generation_cid
  assert_eq(lose_payload_reader_close_ack(reader.physical), 1)
  assert_true(
    store.with_read(fn(_) -> Result[Unit, NativePublicationStoreIssue] {
      Err(reader.return_failed_effect_result_read(DigestMismatch))
    })
    is Err(CleanupPending),
  )

  for _ in 0..<2 {
    assert_true(store.close() is Err(Filesystem(_)))
    guard store.pending_payload_verification is Some(PinnedReader(retained)) else {
      fail("unconfirmed cleanup lost its original payload reader")
    }
    assert_true(physical_equal(retained, reader))
    assert_false(retained.closed)
    assert_eq(store.active_readers.get(generation), Some(1))
    assert_true(store.open_payload_reader(generation) is Err(CleanupPending))
  }
}
