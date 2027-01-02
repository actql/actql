///|
test "Native terminal retirement rolls back ciphertext when the final Source body cannot be placed" {
  let mib = 1048576L
  let (seed, authority, _, path) = native_payload_fixture(
    "terminal-source-retirement", mib,
  ).unwrap()
  let fixture = native_commit_fixture(
    seed, authority, "terminal-source-retirement",
  )
  assert_true(seed.close().unwrap())
  let parent = @filesystem.open_root(path).unwrap()
  defer parent.close().unwrap()
  let results = parent.create_directory("results").unwrap()
  let filename = @run_host.client_local_journal_database_filename()
  let generation = parent
    .create_writer("journal-stage", 0L)
    .unwrap()
    .seal(filename)
    .unwrap()
  let database = @local_journal.open_host_journal(
    path + "/" + filename,
    true,
    mib,
  ).unwrap()
  defer database.close_checked().unwrap()
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  database.commit().unwrap()
  let store = open_original_local_store_with_custody(
    CombinedJournal(
      (
        database,
        parent,
        { device: generation.device, inode: generation.inode, },
        @run_host.ClientPublicationClockConfirmation::new(),
      ),
    ),
    None,
    path + "/results",
    authority,
    mib,
    8L,
    mib,
    existing=false,
    root_ownership=Some(results),
  ).unwrap()
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  let key = Bytes::make(32, 17)
  let run = fixture.run_definition
  let capture = fixture.captured_run
  let run_cid = @publication.publication_contract_identity(run)
  let capture_key = @publication.effect_computation_record_holding_cid(
    run, authority,
  ).unwrap()
  let authoring = "sha256:" + "a".repeat(64)
  let preview = "{\"review\":\"original\"}"
  let preview_cid = "sha256:" + @sha.hex(@utf8.encode(preview))
  let continuation = "{\"preview_wire_cid\":\"" + preview_cid + "\"}"
  let original = private_result_test_checkpoint(
      run,
      @publication.run_definition_run_id(run).unwrap(),
    ).checkpoint
  let checkpoint = @checkpoint.seal_checkpoint(
    {
      ..original,
      continuation_state_cid: "sha256:" + @sha.hex(@utf8.encode(continuation)),
    },
    { max_wire_bytes: 4096, max_nodes: 100, max_depth: 16, },
  ).unwrap()
  let checkpoint_cid = checkpoint.checkpoint_cid
  let semantic = checkpoint.checkpoint.required_artifact_cid
  let preview_key = @publication.effect_preview_private_holding_cid_from_original(
    authoring, semantic, run_cid, authority,
  ).unwrap()
  let write = database.enter_store_operation(None).unwrap()
  store
  .save_effect_checkpoint_in_journal_write(
    write,
    checkpoint,
    continuation,
    authority,
    crypto,
    key,
    _ => (),
  )
  .unwrap()
  |> ignore
  for
    (holding, role, identity, body, namespace_name, prefix) in [
      (
        capture_key,
        "effect_capture",
        @publication.publication_contract_identity(capture),
        @publication.publication_contract_json(capture),
        "effect_capture_custody",
        "effect-capture",
      ),
      (
        preview_key, "effect_preview", semantic, preview, "effect_preview_custody",
        "effect-preview",
      ),
    ] {
    let custody = prepare_private_effect_custody(
      store, holding, role, identity, body, namespace_name, prefix, "retired", crypto,
      key,
    ).unwrap()
    custody.persist(write).unwrap()
  }
  let sources = [
    prepare_native_model_waiting_source_capture(b"first Source body").unwrap(),
    prepare_native_model_waiting_source_capture(Bytes::make(300000, b'x')).unwrap(),
  ]
  let progress = "[[0,0,null,\"received\",\"" +
    sources[0].cid +
    "\",\"2\"],[0,1,null,\"received\",\"" +
    sources[1].cid +
    "\",\"4\"]]"
  let (review_target, review_reservation, role, cid) = checkpoint_review_holding_original(
    checkpoint_cid,
  )
  database.begin_immediate().unwrap()
  store
  .stage_model_waiting_envelope(
    write,
    review_target,
    review_reservation,
    crypto,
    key,
    @publication.private_evidence_aad(role, cid).unwrap(),
    @utf8.encode(checkpoint.checkpoint.checkpoint_id + "\nsealed Public Review"),
    @publication.EvidenceLeaf,
  )
  .unwrap()
  |> ignore
  for ordinal, source in sources {
    store
    .stage_captured_model_source_in_journal_write(
      write,
      run,
      ordinal,
      source,
      crypto,
      key,
      _ => true,
    )
    .unwrap()
    |> ignore
  }
  database.commit().unwrap()
  let source_rows = sources.mapi((ordinal, _) => {
    let (target, _, _) = store
      .captured_model_source_target(run, ordinal)
      .unwrap()
    (target.namespace_name, target.key)
  })
  let ciphertext = [
    ("effect_capture_custody", capture_key),
    ("effect_preview_custody", preview_key),
    ("effect_checkpoint_custody", checkpoint_cid),
    ("effect_continuation_custody", checkpoint_cid),
    (review_target.namespace_name, review_target.key),
  ]
  let selected = ciphertext + source_rows
  let originals = selected.map(pair => database.read(pair.0, pair.1).unwrap())
  let before = store.capacity_usage().unwrap()
  let final_body_quote = 7L *
    originals[originals.length() - 1].body.length().to_int64() +
    512L
  for short in [true, false] {
    let host = @arena.prepare_installed_arena_host(
      "0123456789012345678901234567890123456789",
      key,
      1L,
      64L * mib,
      {
        planning_work: 64,
        attempts: 16,
        holdings: 16,
        transfer_bytes: mib,
        retained_bytes: 0L,
        execution_bytes: 64L * mib,
      },
      mib,
    ).unwrap()
    host.acquire().unwrap()
    let backing = host.borrow_backing().unwrap()
    host.enter_backing_borrow_scope(backing).unwrap()
    let domain = match
      host
      .prepare_domain_in_process(backing, 48L * mib, {
        planning_work: 32,
        attempts: 8,
        holdings: 8,
        transfer_bytes: mib,
        retained_bytes: if short {
          mib
        } else {
          8L * mib
        },
        execution_bytes: 32L * mib,
      })
      .unwrap() {
      @arena.PreparedDomain(value) => value
      @arena.PendingDomain(_, _) =>
        fail("terminal retirement test domain pending")
    }
    host.transfer_domain(domain).unwrap()
    host.leave_backing_borrow_scope(backing).unwrap()
    host.return_backing_borrow(backing).unwrap()
    host.prepare_domain_read(domain).unwrap()
    let read = match
      host
      .prepare_domain_original_read(domain, {
        bootstrap_retained: 65536L,
        bootstrap_execution: 65536L,
        workspace_execution: 262144L,
        read_retained: 131072L,
        read_execution: mib,
      })
      .unwrap() {
      @arena.ReadyOriginalRead(value) => value
      @arena.PendingOriginalRead(_, _) =>
        fail("terminal retirement test Read pending")
    }
    let consumer = host
      .prepare_domain_original_read_consumer(read, 65536L, 131072L)
      .unwrap()
    let entered = Ref(false)
    let refused_quote : Ref[Int64?] = Ref(None)
    database.begin_immediate().unwrap()
    store
    .retire_terminal_effect_ciphertext_in_journal_write(
      write,
      checkpoint,
      run,
      capture,
      authoring,
      crypto,
      key,
      _ => true,
      preview_cid,
      _ => true,
    )
    .unwrap()
    for (table, holding) in ciphertext {
      assert_true(database.read(table, holding) is Err(@sqlite.NotFound))
    }
    let outcome = store.retire_run_source_receipts_in_journal_write(
      write,
      run,
      progress,
      crypto,
      () => Some(key),
      bytes => {
        if entered.val {
          host.resume_domain_original_read_consumer_scope(consumer).unwrap()
        } else {
          host.enter_domain_original_read_consumer(consumer).unwrap()
          entered.val = true
        }
        let funding = host.prepare_domain_original_read_construction_outcome(
          read,
          bytes,
          0L,
          1L,
          optional_limit=true,
        )
        host.leave_domain_original_read_consumer(consumer).unwrap()
        match funding {
          Ok(None) => true
          Ok(Some(@resources.RetentionLimit)) => {
            refused_quote.val = Some(bytes)
            false
          }
          _ => abort("expected budget refusal before Read placement")
        }
      },
      (_, _, _) => true,
    )
    if short {
      assert_true(outcome is Err(InvalidConfiguration))
      assert_eq(refused_quote.val, Some(final_body_quote))
      assert_true(
        database.read(source_rows[0].0, source_rows[0].1)
        is Err(@sqlite.NotFound),
      )
      assert_eq(
        database.read(source_rows[1].0, source_rows[1].1).unwrap().body,
        originals[originals.length() - 1].body,
      )
      database.rollback().unwrap()
      for index, (table, holding) in selected {
        let restored = database.read(table, holding).unwrap()
        assert_eq(
          (restored.body, restored.revision),
          (originals[index].body, originals[index].revision),
        )
      }
      let restored = store.capacity_usage().unwrap()
      assert_eq(
        (restored.reserved_bytes, restored.reserved_objects),
        (before.reserved_bytes, before.reserved_objects),
      )
    } else {
      assert_eq(refused_quote.val, None)
      outcome.unwrap()
      database.commit().unwrap()
      for (table, holding) in selected {
        assert_true(database.read(table, holding) is Err(@sqlite.NotFound))
      }
      let cleared = store.capacity_usage().unwrap()
      assert_eq((cleared.reserved_bytes, cleared.reserved_objects), (0L, 0L))
    }
    assert_eq(
      store
      .with_publication_read(view => {
        view.run_source_retirement_confirmed(run, progress, _ => true)
      })
      .unwrap(),
      !short,
    )
    host.close_domain_original_read(read).unwrap()
    host.close_domain_after_owner_ack(domain).unwrap()
    host.try_close().unwrap()
  }
  assert_true(store.close(recover_private_results=false).unwrap())
}
