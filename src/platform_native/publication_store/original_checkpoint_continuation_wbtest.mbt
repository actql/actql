///|
fn original_continuation_test_checkpoint(
  plain : Bytes,
) -> @checkpoint.SealedCheckpoint {
  @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "original-review",
      continuation_state_cid: "sha256:" + @sha.hex(plain),
      subject: @checkpoint.RunUnit(
        run_id="original-run",
        unit_id="original-unit",
        run_definition_cid="sha256:" + "a".repeat(64),
      ),
      phase: @checkpoint.Commit,
      kind: @checkpoint.EffectSet,
      required_artifact_cid: "sha256:" + "b".repeat(64),
      review_projection_cid: "sha256:" + "c".repeat(64),
      requirements: [@checkpoint.EffectScopeApproved],
      reason_code: "effect_review",
      human_summary: "Original review",
      created_at: "2026-10-11T00:00:00.000Z",
      expires_at: "2026-10-11T01:00:00.000Z",
    },
    { max_wire_bytes: 4096, max_nodes: 100, max_depth: 16, },
  ).unwrap()
}

///|
test "original Checkpoint continuation preserves exact values and line endings" {
  let wire = "{\"value\":\"e\u0301\"}\r\n"
  let plain = @utf8.encode(wire)
  let checkpoint = original_continuation_test_checkpoint(plain)
  assert_eq(
    original_effect_checkpoint_continuation(checkpoint, plain, 4096L).unwrap(),
    wire,
  )
  assert_eq(
    checkpoint.checkpoint.subject,
    @checkpoint.RunUnit(
      run_id="original-run",
      unit_id="original-unit",
      run_definition_cid="sha256:" + "a".repeat(64),
    ),
  )
}

///|
test "original Checkpoint continuation rejects substituted or normalized bytes" {
  let plain = @utf8.encode("e\u0301\r\n")
  let checkpoint = original_continuation_test_checkpoint(plain)
  for
    candidate in [
      @utf8.encode("\u00e9\r\n"),
      @utf8.encode("e\u0301\n"),
      @utf8.encode("foreign"),
    ] {
    assert_true(
      original_effect_checkpoint_continuation(checkpoint, candidate, 4096L)
      is Err(DigestMismatch),
    )
  }
}

///|
test "original Checkpoint continuation rejects a foreign original digest" {
  let original = @utf8.encode("original")
  let foreign = original_continuation_test_checkpoint(@utf8.encode("foreign"))
  assert_true(
    original_effect_checkpoint_continuation(foreign, original, 4096L)
    is Err(DigestMismatch),
  )
}

///|
test "original Checkpoint continuation keeps the existing byte bound" {
  let plain = @utf8.encode("original")
  let checkpoint = original_continuation_test_checkpoint(plain)
  for limit in [0L, -1L, plain.length().to_int64() - 1L] {
    assert_true(
      original_effect_checkpoint_continuation(checkpoint, plain, limit)
      is Err(InvalidConfiguration),
    )
  }
  assert_true(
    original_effect_checkpoint_continuation(
      checkpoint,
      plain,
      plain.length().to_int64(),
    )
    is Ok(_),
  )
}

///|
test "original Checkpoint continuation rejects invalid UTF8 even with matching digest" {
  let plain = Bytes::from_array([0xff])
  let checkpoint = original_continuation_test_checkpoint(plain)
  assert_true(
    original_effect_checkpoint_continuation(checkpoint, plain, 4096L)
    is Err(StateCollision),
  )
}

///|
fn counted_standalone_publication_read(
  count : Ref[Int32],
) -> NativePublicationReadEntry {
  {
    ..standalone_publication_read_entry(),
    enter: (store, run) => {
      store.with_publication_read(read => {
        count.val += 1
        run(read)
      })
    },
  }
}

///|
test "Native Review expiry atomically returns only the selected ciphertext and capacity" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) else {
    fail("Native Review expiry requires the physical Crypto test library")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let authoring = "sha256:" + "a".repeat(64)
  let other_authoring = "sha256:" + "c".repeat(64)
  let preview = "{\"review\":\"original\"}"
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 100,
    max_depth: 16,
  }
  for inline in [false, true] {
    guard native_payload_fixture("expired-review-" + inline.to_string(), 65536L)
      is Some((store, authority, library, root)) else {
      fail("Native Review expiry requires physical SQLite")
    }
    let continuation = if inline {
      preview
    } else {
      "{\"authoring\":\"original\"}"
    }
    let fixture = original_continuation_test_checkpoint(
      @utf8.encode(continuation),
    )
    let artifact = @checkpoint.seal_checkpoint(
      {
        ..fixture.checkpoint,
        review_projection_cid: "sha256:" + @sha.hex(@utf8.encode(preview)),
      },
      limits,
    ).unwrap()
    let persisted = store
      .with_write(write => {
        store.save_effect_checkpoint_in_journal_write(
          write,
          artifact,
          continuation,
          authority,
          crypto,
          key,
          _ => (),
        )
      })
      .unwrap()
    let waiting = @checkpoint.issue_waiting_run_state(
        persisted,
        "2026-10-11T00:15:00.000Z",
        [],
        limits,
      )
      .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
      .unwrap()
    let original : @run_host.ClientCheckpointJournalRecord = {
      artifact,
      declared_results: [],
      unknown_effects: [],
      updated_at: "2026-10-11T00:15:00.000Z",
      state: waiting,
      resolution_cid: None,
      verified_wire: None,
      resume_intent_id: None,
      resume_intent: None,
      source_read_entered_generation: None,
      settlement_only: false,
      effect_ledger: [],
      binding: {
        authorization_context_cid: authoring,
        environment_binding_cid: other_authoring,
      },
      effect_authorization: None,
    }
    let semantic = artifact.checkpoint.required_artifact_cid
    let run = artifact.checkpoint.run_definition_cid().unwrap()
    let keys = [authoring, other_authoring].map(context => {
      @publication.effect_preview_private_holding_cid_from_original(
        context, semantic, run, authority,
      ).unwrap()
    })
    for holding in keys {
      let custody = prepare_private_effect_custody(
        store, holding, "effect_preview", semantic, preview, "effect_preview_custody",
        "effect-preview", "retired", crypto, key,
      ).unwrap()
      store.with_write(write => custody.persist(write)).unwrap()
    }
    let sibling = store.database
      .read("effect_preview_custody", keys[1])
      .unwrap().body
    let selected = store.database
      .read("effect_preview_custody", keys[0])
      .unwrap().body
    let retained_continuation = store.database
      .read("effect_continuation_custody", artifact.checkpoint_cid)
      .unwrap().body
    let before = store.capacity_usage().unwrap()
    let at = "2026-10-11T01:00:00.000Z"
    let retire = () => {
      store.with_write(write => {
        store.retire_expired_effect_preview(
          write, original, authoring, at, crypto, key, inline,
        )
      })
    }
    store.database.begin_immediate().unwrap()
    retire().unwrap()
    store.database.rollback().unwrap()
    assert_eq(
      store.database.read("effect_preview_custody", keys[0]).unwrap().body,
      selected,
    )
    let marker = @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE
    assert_true(
      store.database.read(marker, artifact.checkpoint_cid)
      is Err(@sqlite.NotFound),
    )
    assert_eq(
      store.capacity_usage().unwrap().reserved_bytes,
      before.reserved_bytes,
    )
    store.database.begin_immediate().unwrap()
    retire().unwrap()
    store.database.commit().unwrap()
    store.close().unwrap() |> ignore
    let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
    assert_eq(
      reopened.database.read(marker, artifact.checkpoint_cid).unwrap().body,
      b"expired\noriginal-review",
    )
    assert_true(
      reopened.database.read("effect_preview_custody", keys[0])
      is Err(@sqlite.NotFound),
    )
    assert_eq(
      reopened.database.read("effect_preview_custody", keys[1]).unwrap().body,
      sibling,
    )
    assert_true(
      reopened.database.read(
        "effect_checkpoint_custody",
        artifact.checkpoint_cid,
      )
      is Ok(_),
    )
    let original_continuation = reopened.database.read(
      "effect_continuation_custody",
      artifact.checkpoint_cid,
    )
    if inline {
      assert_true(original_continuation is Err(@sqlite.NotFound))
    } else {
      assert_eq(original_continuation.unwrap().body, retained_continuation)
    }
    let expired_bytes = selected.length() +
      (if inline { retained_continuation.length() } else { 0 })
    assert_eq(
      reopened.capacity_usage().unwrap().reserved_bytes,
      before.reserved_bytes - expired_bytes.to_int64(),
    )
    assert_true(reopened.close().unwrap())
  }
}

///|
test "Native cold Checkpoint restoration funds and confirms the exact encrypted pair in one Store Read" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("checkpoint-cold-pair", 65536L)
    is Some((store, authority, library, root)) else {
    abort("Native cold Checkpoint test requires physical Crypto and SQLite")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let wire = "{\"original\":\"e\u0301\"}\r\n"
  let checkpoint = original_continuation_test_checkpoint(@utf8.encode(wire))
  let retained : Ref[EffectCheckpointCustody?] = Ref(None)
  let retained_before_write = Ref(false)
  store.allocation_failure.val = Some(step => {
    if step == "effect-continuation-before-persist" {
      retained_before_write.val = retained.val is Some(_)
    }
    None
  })
  let persisted = store
    .with_write(write => {
      store.save_effect_checkpoint_in_journal_write(
        write,
        checkpoint,
        wire,
        authority,
        crypto,
        key,
        custody => retained.val = Some(custody),
      )
    })
    .unwrap()
  store.allocation_failure.val = None
  assert_true(retained_before_write.val)
  assert_eq(retained.val.unwrap().confirm().unwrap(), (persisted, wire))
  let original_usage = store.capacity_usage().unwrap()
  store.close().unwrap() |> ignore
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let entries = Ref(0)
  let entry = counted_standalone_publication_read(entries)
  let funded = Ref(0)
  let restored_pair : Result[
    Result[(NativeRestoredEffectCheckpoint, Int32), String],
    _,
  ] = reopened.observe_restored_effect_checkpoint(
    checkpoint,
    authority,
    crypto,
    layout => {
      funded.val += 1
      Ok((key, layout.envelope_bytes))
    },
    entry,
  )
  // Only the single entered scope can authenticate both persisted originals.
  guard restored_pair is Ok(Ok(((_, exact, continuation), bytes))) else {
    fail("Native saved Effect original pair failed to restore")
  }
  assert_eq((exact, continuation), (persisted, wire))
  assert_true(bytes > @utf8.encode(wire).length())
  assert_eq(funded.val, 1)
  assert_eq(entries.val, 1)
  let (extent, layout) = reopened
    .with_publication_read(read => {
      read.effect_checkpoint_restore_construction(checkpoint)
    })
    .unwrap()
  assert_eq(extent.revision, 0L)
  assert_true(extent.body_bytes > @utf8.encode(wire).length().to_int64())
  assert_true(
    @execution.preparation_representation_cost(layout.retained).unwrap() > 0L,
  )
  assert_true(
    @execution.preparation_representation_cost(layout.workspace).unwrap() > 0L,
  )
  // A changed extent cannot be used to copy/decrypt under the old quote.
  assert_true(
    reopened.restore_confirmed_effect_checkpoint_custody(
      checkpoint,
      authority,
      crypto,
      key,
      continuation_extent=Some({ ..extent, body_bytes: extent.body_bytes + 1L, }),
    )
    is Err(Database(_)),
  )
  // Exercise the selected pair logic on the physical SQLite connection.
  // This fixture has no installed Request's Store-routing owner.
  let (stamp, restored, persisted, continuation) = reopened
    .with_read(store_read => {
      reopened.with_canonical_publication_snapshot(() => {
        let stamp = match reopened.observe_publication_read_stamp(store_read) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        reopened.restore_confirmed_effect_checkpoint_custody_in_scope(
          store_read,
          checkpoint,
          authority,
          crypto,
          key,
          (custody, pair) => (stamp, custody, pair.0, pair.1),
          continuation_extent=Some(extent),
          fixed_snapshot=true,
        )
      })
    })
    .unwrap()
  assert_eq(persisted.artifact.checkpoint_cid, checkpoint.checkpoint_cid)
  assert_eq(continuation, wire)
  assert_true(stamp is Some(_))
  let mut fallbacks = 0
  let fund_fallback = () => {
    fallbacks += 1
    Ok(())
  }
  let same = reopened
    .with_read(store_read => {
      reopened.with_canonical_publication_snapshot(() => {
        restored.reobserve_saved_pair_in_snapshot(
          store_read, stamp, fund_fallback,
        )
      })
    })
    .unwrap()
  assert_eq(fallbacks, 0)
  // A write on this connection need not change SQLite data_version.
  reopened.database.insert("original", "stamp", b"changed").unwrap() |> ignore
  let changed = reopened
    .with_read(store_read => {
      reopened.with_canonical_publication_snapshot(() => {
        restored.reobserve_saved_pair_in_snapshot(
          store_read, same, fund_fallback,
        )
      })
    })
    .unwrap()
  assert_eq(fallbacks, 1)
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    original_usage.reserved_bytes,
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_objects,
    original_usage.reserved_objects,
  )
  // These are read aliases: retirement is still the original explicit Store
  // cleanup operation, and the terminal pair cannot be revived by cold read.
  assert_true(restored.retry_cleanup().unwrap())
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(
    reopened.with_read(store_read => {
      reopened.with_canonical_publication_snapshot(() => {
        restored.reobserve_saved_pair_in_snapshot(
          store_read, changed, fund_fallback,
        )
      })
    })
    is Err(RecoveryRequired),
  )
  assert_eq(fallbacks, 2)
  assert_true(
    reopened.with_publication_read(read => {
      read.effect_checkpoint_restore_construction(checkpoint)
    })
    is Err(RecoveryRequired),
  )
  assert_true(
    reopened.restore_confirmed_effect_checkpoint_custody(
      checkpoint,
      authority,
      crypto,
      key,
      continuation_extent=Some(extent),
    )
    is Err(_),
  )
  reopened.close().unwrap() |> ignore
}

///|
test "Native cold Checkpoint preserves the admitted one MiB plaintext boundary" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture(
      "checkpoint-cold-envelope-boundary",
      4194304L,
      max_record_bytes=2097152L,
    )
    is Some((store, authority, library, root)) else {
    abort("Native cold Checkpoint boundary requires physical Crypto and SQLite")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let wire = "a".repeat(1048576)
  let checkpoint = original_continuation_test_checkpoint(@utf8.encode(wire))
  let saved = store
    .prepare_effect_checkpoint_custody(checkpoint, wire, authority, crypto, key)
    .unwrap()
  saved.persist().unwrap()
  store.close().unwrap() |> ignore
  let reopened = open_store(library, root, authority, 4194304L, 8L, 2097152L).unwrap()
  let (extent, layout) = reopened
    .with_publication_read(read => {
      read.effect_checkpoint_restore_construction(checkpoint)
    })
    .unwrap()
  assert_eq(extent.body_bytes, 1398232L)
  assert_eq(layout.envelope_bytes, 1398232)
  let restored = reopened
    .restore_confirmed_effect_checkpoint_custody(
      checkpoint,
      authority,
      crypto,
      key,
      continuation_extent=Some(extent),
    )
    .unwrap()
  assert_eq(restored.confirm().unwrap().1, wire)
  assert_true(restored.retry_cleanup().unwrap())
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 0L)
  reopened.close().unwrap() |> ignore
}

///|
test "Native exact Capture read authenticates the cold Run holding and refuses replacement" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("capture-cold-exact", 262144L)
    is Some((store, authority, library, root)) else {
    abort("Native cold Capture requires physical Crypto and SQLite")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let original = native_commit_fixture(
    store, authority, "capture-cold-original",
  )
  let captured = original.captured_run
  let wire = @publication.publication_contract_json(captured)
  let cid = @publication.publication_contract_identity(captured)
  let holding = @publication.effect_computation_record_holding_cid(
    original.run_definition,
    authority,
  ).unwrap()
  // Install the original encrypted body through the same independent durable
  // Capture writer. This control targets Store custody, not Effect approval.
  let child = prepare_private_effect_custody(
    store, holding, "effect_capture", cid, wire, "effect_capture_custody", "effect-capture",
    "{\"cleanup_complete\":true}", crypto, key,
  ).unwrap()
  child.store.with_write(store_write => child.persist(store_write)).unwrap()
  let usage = store.capacity_usage().unwrap()
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 262144L, 8L, 65536L).unwrap()
  let entry = standalone_publication_read_entry()
  let funded = Ref(0)
  let captured_units = Ref(0L)
  let fund = fn(
    layout : PrivateEvidenceCustodyConstruction,
  ) -> Result[Bytes, String] {
    captured_units.val = layout.retained.owned_utf16_units
    funded.val += 1
    Ok(key)
  }
  assert_eq(
    reopened
    .observe_effect_capture(original.run_definition, cid, crypto, fund, entry)
    .unwrap()
    .unwrap(),
    wire,
  )
  assert_true(captured_units.val >= wire.length().to_int64())
  let foreign = "sha256:" + "f".repeat(64)
  assert_true(
    reopened.observe_effect_capture(
      original.run_definition,
      foreign,
      crypto,
      fund,
      entry,
    )
    is Err(PrivateEvidence(_)),
  )
  assert_true(
    reopened.observe_effect_capture(
      original.run_definition,
      foreign,
      crypto,
      _ => Err("refused"),
      entry,
    )
    is Ok(Err("refused")),
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    usage.reserved_bytes,
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_objects,
    usage.reserved_objects,
  )
  let reopened_child = { ..child, store: reopened, }
  assert_true(
    reopened_child.store
    .with_write(
      store_write => reopened_child.retry_cleanup(store_write),
      cleanup_work=true,
    )
    .unwrap(),
  )
  assert_true(
    reopened.observe_effect_capture(
      original.run_definition,
      cid,
      crypto,
      fund,
      entry,
    )
    is Err(RecoveryRequired),
  )
  assert_eq(funded.val, 2)
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
  // The stock SQLite library can remain resident until the fixture process
  // exits. Both exact Store/Database closes above have acknowledged.
  assert_true(
    library.close_checked()
    is Err(@sqlite.Physical("original SQLite Library cleanup pending")),
  )
}
