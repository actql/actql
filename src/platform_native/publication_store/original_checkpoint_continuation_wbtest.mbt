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
test "the Store restores the original Run read and rejects a forged locator or other bytes" {
  let plain = @utf8.encode("original binding")
  let original = original_continuation_test_checkpoint(plain)
  let seal = id => {
    @checkpoint.seal_checkpoint(
      {
        ..original.checkpoint,
        checkpoint_id: id,
        phase: @checkpoint.Preflight,
        kind: @checkpoint.ReadAccess,
        requirements: [@checkpoint.InvocationScopeApproved],
      },
      { max_wire_bytes: 4096, max_nodes: 100, max_depth: 16, },
    ).unwrap()
  }
  let source_id = @checkpoint.effect_source_read_checkpoint_id(
    "original-run",
    original.checkpoint.required_artifact_cid,
  ).unwrap()
  for id in ["original-run-target-0", source_id] {
    let exact = seal(id)
    assert_eq(
      original_effect_checkpoint_continuation(exact, plain, 4096L).unwrap(),
      "original binding",
    )
    assert_true(
      original_effect_checkpoint_continuation(
        exact,
        @utf8.encode("other binding"),
        4096L,
      )
      is Err(DigestMismatch),
    )
  }
  for
    id in [
      "original-run-source-0", "other-run-target-0", "original-run-target-00",
    ] {
    assert_true(
      original_effect_checkpoint_continuation(seal(id), plain, 4096L)
      is Err(InvalidConfiguration),
    )
  }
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
test "Native terminal Effect retirement returns only the selected ciphertext and capacity" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) else {
    fail("terminal Effect retirement requires the physical Crypto test library")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let authoring = "sha256:" + "a".repeat(64)
  let other_authoring = "sha256:" + "c".repeat(64)
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 4096,
    max_nodes: 100,
    max_depth: 16,
  }
  for
    (retain_review, split_capture) in [
      (false, false),
      (true, false),
      (false, true),
    ] {
    let padding = if split_capture { "x".repeat(10000) } else { "" }
    let preview = "{\"review\":\"original–行" + padding + "\"}"
    let preview_wire_cid = "sha256:" + @sha.hex(@utf8.encode(preview))
    let name = "retired-review-" +
      retain_review.to_string() +
      "-" +
      split_capture.to_string()
    guard native_payload_fixture(name, 65536L)
      is Some((store, authority, library, root)) else {
      fail("terminal Effect retirement requires physical SQLite")
    }
    let fixture = native_commit_fixture(store, authority, name)
    let run = fixture.run_definition
    let captured = fixture.captured_run
    let capture_wire = @publication.publication_contract_json(captured)
    let record_limit = if split_capture {
      store.effect_capture_custody_construction(capture_wire).unwrap().envelope_bytes.to_int64() -
      1L
    } else {
      65536L
    }
    // Capture, Preview, Review and continuation each get their own parts.
    let objects = if split_capture { 16L } else { 8L }
    assert_true(store.close().unwrap())
    let store = open_store(
      library, root, authority, 65536L, objects, record_limit,
    ).unwrap()
    let checkpoint = private_result_test_checkpoint(
        run,
        @publication.run_definition_run_id(run).unwrap(),
      ).checkpoint
    let continuation = "{\"preview_wire_cid\":\"" +
      preview_wire_cid +
      "\"}" +
      " ".repeat(padding.length())
    let artifact = @checkpoint.seal_checkpoint(
      {
        ..checkpoint,
        review_projection_cid: "sha256:" + "d".repeat(64),
        continuation_state_cid: "sha256:" + @sha.hex(@utf8.encode(continuation)),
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
    let capture_holding = @publication.effect_computation_record_holding_cid(
      run, authority,
    ).unwrap()
    let capture = prepare_private_effect_custody(
      store,
      capture_holding,
      "effect_capture",
      @publication.publication_contract_identity(captured),
      capture_wire,
      "effect_capture_custody",
      "effect-capture",
      "retired",
      crypto,
      key,
    ).unwrap()
    store.with_write(write => capture.persist(write)).unwrap()
    let semantic = artifact.checkpoint.required_artifact_cid
    let keys = [authoring, other_authoring].map(context => {
      @publication.effect_preview_private_holding_cid_from_original(
        context,
        semantic,
        @publication.publication_contract_identity(run),
        authority,
      ).unwrap()
    })
    for index, holding in keys {
      let projection = if index == 0 {
        preview
      } else {
        "{\"review\":\"foreign\"}"
      }
      let custody = prepare_private_effect_custody(
        store, holding, "effect_preview", semantic, projection, "effect_preview_custody",
        "effect-preview", "retired", crypto, key,
      ).unwrap()
      store.with_write(write => custody.persist(write)).unwrap()
    }
    let review_body = @utf8.encode(
      artifact.checkpoint.checkpoint_id + "\nsealed Public Review" + padding,
    )
    let (target, reservation, role, cid) = checkpoint_review_holding_original(
      artifact.checkpoint_cid,
    )
    store.database.begin_immediate().unwrap()
    store
    .with_write(write => {
      store.stage_model_waiting_envelope(
        write,
        target,
        reservation,
        crypto,
        key,
        @publication.private_evidence_aad(role, cid).unwrap(),
        review_body,
        store.private_effect_evidence_extent(),
      )
    })
    .unwrap()
    |> ignore
    store.database.commit().unwrap()
    let sibling = store.database
      .read("effect_preview_custody", keys[1])
      .unwrap()
    let selected_holds = [
      ("effect_capture_custody", capture_holding),
      ("effect_preview_custody", keys[0]),
      ("effect_checkpoint_custody", artifact.checkpoint_cid),
      ("effect_continuation_custody", artifact.checkpoint_cid),
      (target.namespace_name, target.key),
    ]
    assert_true(store.close().unwrap())
    let store = open_store(
      library, root, authority, 65536L, objects, record_limit,
    ).unwrap()
    if split_capture {
      for
        (table, holding, reservation) in [
          (
            "effect_capture_custody",
            capture_holding,
            "effect-capture:" + capture_holding,
          ),
          ("effect_preview_custody", keys[0], "effect-preview:" + keys[0]),
          (
            "effect_continuation_custody",
            artifact.checkpoint_cid,
            "effect-continuation:" + artifact.checkpoint_cid,
          ),
          (target.namespace_name, target.key, reservation),
        ] {
        let locator = store.database.read(table, holding).unwrap().body
        let parts = store
          .decode_private_evidence_parts_bounded(locator, 65536)
          .unwrap()
          .unwrap()
        let address = private_effect_part_address(table, holding, reservation)
        let count = effect_capture_part_count(
          parts.reference.bytes,
          parts.part_bytes,
        )
        assert_true(count > 1)
        for index in 0..<count {
          selected_holds.push(
            (effect_capture_parts_namespace, address + ":" + index.to_string()),
          )
        }
      }
      let (review, original_continuation, original_preview, wrong_key) = store
        .with_publication_read(read => {
          let (extent, _) = read
            .effect_preview_restore_construction(
              persisted, authoring, preview_wire_cid,
            )
            .unwrap()
          Ok(
            (
              read
              .read_checkpoint_review_holding(
                artifact.checkpoint_cid,
                crypto,
                key,
                _ => true,
              )
              .unwrap(),
              read
              .read_effect_review_continuation_wire(artifact, crypto, key, _ => {
                true
              })
              .unwrap(),
              read
              .read_effect_preview_original_wire(extent, crypto, key)
              .unwrap(),
              read.read_effect_preview_original_wire(
                extent,
                crypto,
                Bytes::make(32, 0),
              ),
            ),
          )
        })
        .unwrap()
      assert_eq(review, Some(review_body))
      assert_eq(original_continuation, continuation)
      assert_eq(original_preview, preview)
      assert_true(wrong_key is Err(PrivateEvidence(_)))
    }
    let selected = selected_holds.map(pair => {
      let (table, holding) = pair
      (table, holding, store.database.read(table, holding).unwrap())
    })
    let before = store.capacity_usage().unwrap()
    let retire = (fund : (PrivateEvidenceCustodyConstruction) -> Bool) => {
      store.with_write(write => {
        store.retire_terminal_effect_ciphertext(
          write,
          artifact,
          run,
          captured,
          authoring,
          crypto,
          key,
          fund,
          preview_wire_cid,
          _ => true,
          retain_review~,
        )
      })
    }
    store.database.begin_immediate().unwrap()
    let funded = Ref(0)
    let refused_at = if retain_review { 1 } else { 2 }
    match
      retire(_ => {
        funded.val += 1
        funded.val < refused_at
      }) {
      Err(RecoveryRequired) => ()
      _ => fail("retirement must keep the original funding refusal")
    }
    assert_eq(funded.val, refused_at)
    store.database.rollback().unwrap()
    for (table, holding, row) in selected {
      let restored = store.database.read(table, holding).unwrap()
      assert_eq(restored.body, row.body)
      assert_eq(restored.revision, row.revision)
    }
    assert_eq(
      store.capacity_usage().unwrap().reserved_bytes,
      before.reserved_bytes,
    )
    assert_eq(
      store.capacity_usage().unwrap().reserved_objects,
      before.reserved_objects,
    )
    store.database.begin_immediate().unwrap()
    retire(_ => true).unwrap()
    store.database.commit().unwrap()
    store.close().unwrap() |> ignore
    let reopened = open_store(
      library, root, authority, 65536L, objects, record_limit,
    ).unwrap()
    let other = reopened.database
      .read("effect_preview_custody", keys[1])
      .unwrap()
    assert_eq(other.body, sibling.body)
    assert_eq(other.revision, sibling.revision)
    let mut retired_bytes = 0L
    let mut retired_objects = 0L
    for (table, holding, row) in selected {
      if retain_review && table != "effect_capture_custody" {
        let original = reopened.database.read(table, holding).unwrap()
        assert_eq(original.body, row.body)
        assert_eq(original.revision, row.revision)
      } else {
        assert_true(
          reopened.database.read(table, holding) is Err(@sqlite.NotFound),
        )
        retired_bytes += row.body.length().to_int64()
        retired_objects += 1L
      }
    }
    assert_eq(
      reopened
      .with_publication_read(read => {
        read.read_checkpoint_review_holding(
          artifact.checkpoint_cid,
          crypto,
          key,
          _ => true,
        )
      })
      .unwrap(),
      if retain_review {
        Some(review_body)
      } else {
        None
      },
    )
    if retain_review {
      // Private apply evidence is independently authenticated.
      let bytes = @utf8.encode(preview)
      let (
        checkpoint_wire,
        wrong_key,
        missing,
        continuation_wire,
        fits,
        undersized,
        restored,
        mismatched_projection,
      ) = reopened
        .with_publication_read(read => {
          let checkpoint_wire = read
            .read_effect_review_checkpoint_wire(
              artifact.checkpoint_cid,
              limits.max_wire_bytes,
              crypto,
              key,
              _ => true,
            )
            .unwrap()
          let wrong_key = read.read_effect_review_checkpoint_wire(
            artifact.checkpoint_cid,
            limits.max_wire_bytes,
            crypto,
            Bytes::make(32, 0),
            _ => true,
          )
          let missing = read.read_effect_review_checkpoint_wire(
            "sha256:" + "f".repeat(64),
            limits.max_wire_bytes,
            crypto,
            key,
            _ => true,
          )
          let continuation_wire = read
            .read_effect_review_continuation_wire(artifact, crypto, key, _ => {
              true
            })
            .unwrap()
          let (extent, _) = read
            .effect_preview_restore_construction(
              persisted, authoring, preview_wire_cid,
            )
            .unwrap()
          let fits = extent.fits_review_bound(bytes.length())
          let undersized = extent.fits_review_bound(bytes.length() - 3)
          let restored = read
            .read_effect_preview_original_bytes(extent, crypto, key)
            .unwrap()
          let (foreign_extent, _) = read
            .effect_preview_restore_construction(
              persisted, other_authoring, preview_wire_cid,
            )
            .unwrap()
          let mismatched_projection = read.read_effect_preview_original_bytes(
            foreign_extent, crypto, key,
          )
          Ok(
            (
              checkpoint_wire, wrong_key, missing, continuation_wire, fits, undersized,
              restored, mismatched_projection,
            ),
          )
        })
        .unwrap()
      assert_eq(checkpoint_wire, Some(artifact.wire))
      assert_true(wrong_key is Err(PrivateEvidence(_)))
      assert_true(missing is Ok(None))
      assert_eq(continuation_wire, continuation)
      assert_true(fits)
      assert_false(undersized)
      assert_eq(restored, bytes)
      assert_true(mismatched_projection is Err(StateCollision))
      let entry = counted_standalone_publication_read(Ref(0))
      let restored : Result[
        Result[(NativeRestoredEffectCheckpoint, Unit), String],
        _,
      ] = reopened.observe_restored_effect_checkpoint(
        artifact,
        authority,
        crypto,
        _ => Ok((key, ())),
        entry,
      )
      guard restored
        is Ok(Ok(((_, restored_checkpoint, restored_continuation), _))) else {
        fail("the original Review must reopen without its Capture")
      }
      assert_eq(
        (restored_checkpoint, restored_continuation),
        (persisted, continuation),
      )
      let restored_preview = reopened
        .with_publication_read(read => {
          read
          .effect_preview_restore_construction(
            restored_checkpoint, authoring, preview_wire_cid,
          )
          .bind(pair => {
            read.read_effect_preview_original_wire(pair.0, crypto, key)
          })
        })
        .unwrap()
      assert_eq(restored_preview, preview)
      reopened.database.begin_immediate().unwrap()
      assert_true(
        reopened.with_write(write => {
          reopened.retire_terminal_effect_ciphertext(
            write,
            artifact,
            run,
            captured,
            authoring,
            crypto,
            key,
            _ => true,
            preview_wire_cid,
            _ => true,
            retain_review=true,
          )
        })
        is Err(Database(@sqlite.NotFound)),
      )
      reopened.database.rollback().unwrap()
    }
    let after = reopened.capacity_usage().unwrap()
    assert_eq(after.reserved_bytes, before.reserved_bytes - retired_bytes)
    assert_eq(after.reserved_objects, before.reserved_objects - retired_objects)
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
  native_exact_capture_read_and_retirement("capture-cold-exact", false)
}

///|
test "Native split Capture keeps its original cold wire and atomically returns its records" {
  native_exact_capture_read_and_retirement("capture-cold-parts", true)
}

///|
fn native_exact_capture_read_and_retirement(
  label : String,
  split : Bool,
) -> Unit raise {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture(label, 262144L)
    is Some((store, authority, library, root)) else {
    abort("Native cold Capture requires physical Crypto and SQLite")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let original = native_commit_fixture(store, authority, label)
  let captured = original.captured_run
  let wire = @publication.publication_contract_json(captured)
  let cid = @publication.publication_contract_identity(captured)
  let holding = @publication.effect_computation_record_holding_cid(
    original.run_definition,
    authority,
  ).unwrap()
  let layout = store.effect_capture_custody_construction(wire).unwrap()
  let record_bytes = if split {
    layout.envelope_bytes.to_int64() - 1L
  } else {
    65536L
  }
  let baseline = store.capacity_usage().unwrap()
  assert_true(store.close().unwrap())
  fn prepare_capture(store : Store) {
    prepare_private_effect_custody(
      store, holding, "effect_capture", cid, wire, "effect_capture_custody", "effect-capture",
      "{\"cleanup_complete\":true}", crypto, key,
    ).unwrap()
  }
  let total_bytes = if split {
    baseline.reserved_bytes + layout.envelope_bytes.to_int64() + 72L
  } else {
    262144L
  }
  if split {
    let short = open_store(
      library,
      root,
      authority,
      total_bytes - 1L,
      8L,
      record_bytes,
    ).unwrap()
    let refused = prepare_capture(short)
    assert_eq(refused.envelope.length().to_int64(), record_bytes + 1L)
    assert_eq(
      short.capacity_usage().unwrap().reserved_bytes,
      baseline.reserved_bytes,
    )
    assert_true(
      short.with_write(write => refused.persist(write))
      is Err(Database(@sqlite.CapacityExceeded)),
    )
    assert_true(
      short.database.transaction_state()
      is Ok(@sqlite.NoActiveSqliteTransaction),
    )
    assert_true(
      short.database.read("effect_capture_custody", holding)
      is Err(@sqlite.NotFound),
    )
    assert_true(
      short.database.read_capacity(
        "publication_payload",
        "effect-capture:" + holding,
      )
      is Err(@sqlite.NotFound),
    )
    for index in 0..<2 {
      assert_true(
        short.database.read(
          effect_capture_parts_namespace,
          holding + ":" + index.to_string(),
        )
        is Err(@sqlite.NotFound),
      )
    }
    let remaining = short.capacity_usage().unwrap()
    assert_eq(remaining.reserved_bytes, baseline.reserved_bytes)
    assert_eq(remaining.reserved_objects, baseline.reserved_objects)
    assert_true(short.close().unwrap())
  }
  let store = open_store(
    library, root, authority, total_bytes, 8L, record_bytes,
  ).unwrap()
  let previous = store.capacity_usage().unwrap()
  // Install the original encrypted body through the same independent durable
  // Capture writer used by the positive and one-byte-short controls.
  let child = prepare_capture(store)
  child.store.with_write(store_write => child.persist(store_write)).unwrap()
  let usage = store.capacity_usage().unwrap()
  assert_eq(
    usage.reserved_bytes - previous.reserved_bytes,
    child.envelope.length().to_int64() + (if split { 72L } else { 0L }),
  )
  assert_eq(
    usage.reserved_objects - previous.reserved_objects,
    if split {
      3L
    } else {
      1L
    },
  )
  if split {
    assert_eq(usage.reserved_bytes, total_bytes)
    let first = store.database
      .read(effect_capture_parts_namespace, holding + ":0")
      .unwrap()
    let second = store.database
      .read(effect_capture_parts_namespace, holding + ":1")
      .unwrap()
    assert_eq(first.body.length().to_int64(), record_bytes)
    assert_eq(second.body.length(), 1)
    assert_eq(first.body + second.body, child.envelope)
  }
  assert_true(store.close().unwrap())
  let reopened = open_store(
    library, root, authority, total_bytes, 8L, record_bytes,
  ).unwrap()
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
  let remaining = reopened.capacity_usage().unwrap()
  assert_eq(remaining.reserved_bytes, previous.reserved_bytes)
  assert_eq(remaining.reserved_objects, previous.reserved_objects)
  assert_false(
    reopened
    .with_write(
      store_write => reopened_child.retry_cleanup(store_write),
      cleanup_work=true,
    )
    .unwrap(),
  )
  if split {
    for index in 0..<2 {
      assert_true(
        reopened.database.read(
          effect_capture_parts_namespace,
          holding + ":" + index.to_string(),
        )
        is Err(@sqlite.NotFound),
      )
    }
  }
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
