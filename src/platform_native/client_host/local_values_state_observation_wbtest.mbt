///|
fn test_restore_native_saved_run_state(
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeClientSavedRunState?, NativeClientRunJournalIssue] {
  restore_native_saved_run_state(submitted, run, reads).bind(result => {
    if result.1 {
      Err(CustodyLost)
    } else {
      Ok(result.0)
    }
  })
}

///|
#cfg(target="native")
let observed_state_account_original : Bytes = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[{\"entry_id\":\"explicit-state-purposes\",\"outcome\":\"allow\",\"principal\":{\"any_of\":[\"operator\"]},\"connection\":{\"any_of\":[\"cli\"]},\"resource\":{\"any_of\":[\"run\"]},\"operation\":{\"any_of\":[\"publish\",\"read\",\"submit\"]},\"exclusions\":[]}]}"

///|
// Fresh explicit file selection through the original installation Owner, not
// an automatic grant or a product-default permission change.
#cfg(target="native")
fn observed_state_host_fixture(
  name : String,
  read : Bool,
) -> NativeLocalHostConnection raise {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_private_root(path).unwrap()
  let writer = root.create_writer(name + ".run.stage", 4096L).unwrap()
  writer
  .append(
    @utf8.encode(
      "{\"version\":\"actql-config/0.1\",\"native\":{\"run\":{\"namespace_id\":\"local-test\",\"store_authority_cid\":\"sha256:" +
      "c".repeat(64) +
      "\"}}}",
    ),
  )
  .unwrap()
  writer.seal(name + ".run.json").unwrap() |> ignore
  policy_host_fixture(
    name,
    files=[name + ".run.json"],
    account_body=if read {
      observed_state_account_original
    } else {
      @utf8.encode(
        @utf8.decode(observed_state_account_original).replace(
          old="\"read\",",
          new="",
        ),
      )
    },
  )
}

///|
// A Store belongs to this case's existing owned namespace. A global Store
// fixture would also enable unrelated optional cases in the full Core child.
#cfg(target="native")
fn observed_state_store_fixture(name : String) -> String {
  let base = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_private_root(base).unwrap()
  parent.create_directory(name).unwrap() |> ignore
  parent.close().unwrap()
  base + "/" + name
}

///|
// Original real Values/SQLite/Store fixture. No old Run, fake Store or Provider.
#cfg(target="native")
test "typed Local Host terminal fence accepts actual state and refuses purpose or original loss" {
  observed_state_publication_case("values-state-observation", false)
}

///|
#cfg(target="native")
test "Native Values commits a separate Store independently even when its Journal lends a Write" {
  observed_state_publication_case(
    "values-publication-separate-store-loan", true,
  )
}

///|
#cfg(target="native")
priv enum ObservedValuesRetirement {
  CancelAfterSeal
  LoseCommitReply
  ResumeFromOriginal
}

///|
#cfg(target="native")
test "terminal Native Values cancellation after output retirement reclaims its invisible payload" {
  observed_state_publication_case(
    "values-retirement-cancel",
    false,
    retirement=Some(CancelAfterSeal),
  )
}

///|
#cfg(target="native")
test "terminal Native Values reconciles a lost commit response after output retirement" {
  observed_state_publication_case(
    "values-retirement-lost-reply",
    false,
    retirement=Some(LoseCommitReply),
  )
}

///|
#cfg(target="native")
test "Native Values publication retains the original output when its caller can resume" {
  observed_state_publication_case(
    "values-retirement-resume",
    false,
    retirement=Some(ResumeFromOriginal),
  )
}

///|
#cfg(target="native")
test "Native Values observes the admitted Account once at the publication write" {
  observed_state_publication_case(
    "values-publication-current-account",
    true,
    publication_account=Some(true),
  )
}

///|
#cfg(target="native")
test "Native Values refuses the publication write after the admitted Account changes" {
  observed_state_publication_case(
    "values-publication-withdrawn-account",
    true,
    publication_account=Some(false),
  )
}

///|
#cfg(target="native")
fn observed_state_publication_case(
  host_name : String,
  lend_write : Bool,
  retirement~ : ObservedValuesRetirement? = None,
  publication_account~ : Bool? = None,
) -> Unit raise {
  let host = observed_state_host_fixture(host_name, true)
  let journal = host.journal
  let crypto = epoch_test_crypto()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let epoch = host.epoch
  let token = epoch.issue_epoch(scope, true, 1000.0).unwrap()
  let reference = prepare_native_client_submission_reference(
    token, "original-state-submit",
  ).unwrap()
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    preparation_values_document() +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = submitted_prepare(intent).unwrap()
  guard preparation.preparation is Computation(prepared) else {
    fail("actual Values preparation missing")
  }
  let (request, _, original_compiled, definition) = journal_test_prepared_run(
    prepared,
    reference.request_id,
    "values-state-original",
    scope~,
  )
  let assets = @host.client_local_product_assets()
  let policy_cid = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let compiled = @host.with_client_source_free_result_policy(
    original_compiled,
    policy_cid,
    assets.result_policy,
    65536,
    8192,
    64,
  ).unwrap()
  journal
  .record_submitted_intent(epoch, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    epoch, reference, preparation, request, compiled, definition, scope, true, 1001.0,
  )
  .unwrap()
  |> ignore
  assert_true(
    host.lookup_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      1001.0,
      operations=standalone_journal_access(host.database),
    )
    is Err(Unavailable),
  )
  // Retain exact issued policy bytes before first start in this existing
  // journal. No Source policy or empty completion journal is fabricated.
  let policy_wire = run_policy_originals_wire(prepared, compiled~).unwrap()
  journal
  .transaction(() => {
    let row = journal.retained(request).unwrap().unwrap()
    journal.save({ ..row, publication_policy_originals: Some(policy_wire), })
  })
  .unwrap()
  |> ignore
  let work = match
    open_native_client_local_values_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      @local.prepare_installed_sequence_contracts(
        assets.registry,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
      ).unwrap(),
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      16,
      1000,
      () => true,
    ) {
    Ok(value) => value
    Err(failure) => {
      assert_true(failure.close())
      fail("Values execution fixture unavailable")
    }
  }
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let root = observed_state_store_fixture(host_name + ".store")
  let store_authority = "sha256:" + "c".repeat(64)
  let store = @publication_store.open_store(
    library, root, store_authority, 65536L, 8L, 131072L,
  ).unwrap()
  let (row_limits, limits) = work.publication_limits(65536).unwrap()
  // Match the ordinary Native caller: per-Result row workspace does not
  // supply the separate original bridge and publication-evidence budgets.
  let (bridge_entries, evidence_entries) = work
    .publication_entry_limits()
    .unwrap()
  let retention = @publication.seal_publication_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\",\"retention_contract_cid\":\"" +
    policy_cid +
    "\",\"effective_data_policy_cid\":\"" +
    policy_cid +
    "\",\"available_until\":\"2099-01-01T00:00:00.000Z\",\"delete_by\":\"2099-01-02T00:00:00.000Z\",\"extension_ceiling_at\":\"2099-01-02T00:00:00.000Z\",\"metadata_retention_policy_cid\":\"" +
    policy_cid +
    "\",\"metadata_delete_by\":\"2099-01-03T00:00:00.000Z\",\"clock_contract_cid\":\"" +
    policy_cid +
    "\"}",
    65536,
    8192,
    64,
  ).unwrap()
  let results : Array[
    @native_publication.NativeCapturedResultPublicationContext,
  ] = @host.client_compiled_run_result_names(compiled).map(_ => {
    retention,
    computation_contract_cid: @publication.publication_contract_identity(
      @host.client_compiled_run_plan(compiled),
    ),
    input_relation_cids: [],
    scope_cid: @publication.publication_contract_identity(definition),
    effective_data_policy_cid: policy_cid,
    store_authority_cid: store_authority,
    material_generation_cid: "sha256:" + "d".repeat(64),
    max_payload_bytes: 65536L,
  })
  let authoring = @publication.seal_run_evidence_value(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\",\"program_definition_cid\":\"" +
    @host.client_request_program_cid(request) +
    "\",\"annotations\":[]}",
    65536,
    8192,
    64,
  ).unwrap()
  let loan_commits = Ref(0)
  let account_checks = Ref(0)
  let commit_reply_lost = Ref(false)
  let cancel_requested = Ref(false)
  let service = if lend_write || retirement is Some(LoseCommitReply) {
    assert_false(store.uses_combined_publication())
    let (_, device, inode) = store.custody_location().unwrap()
    let journal_file = host.observe_database_file_original().unwrap()
    assert_true((device, inode) != (journal_file.device, journal_file.inode))
    install_native_client_work_publication_service(
      journal,
      request,
      definition,
      () => true,
      () => work.require_current(),
      store,
      "local-test",
      _ => true,
      65536,
      8192,
      64,
      fence_original=Some((binding, independent, borrowed) => {
        let commit = () => {
          guard journal.database.transaction_state()
            is Ok(@sqlite.ActiveSqliteTransaction) &&
            journal.publication_read_locked &&
            journal.database.enter_store_operation(None) is Ok(rows) &&
            rows.read_access().belongs_to(journal.database) else {
            return Err(@native_publication.CommitFenceUnavailable)
          }
          let loan : NativeClientBorrowedJournalWrite = {
            rows,
            publication_confirmation: None,
          }
          let chosen = loan.publication_commit(
            store.uses_combined_publication(),
            () => {
              loan_commits.val += 1
              independent()
            },
            borrowed,
          )
          chosen()
        }
        match
          journal.fence_publication_outcome(
            request,
            definition,
            binding,
            () => true,
            commit,
            standalone_journal_access(journal.database),
            publication_account_current=() => {
              if publication_account is None {
                return true
              }
              account_checks.val += 1
              host.session.check_account_source_original(None) is Ok(_)
            },
          ) {
          Ok(Ok(result)) if retirement is Some(LoseCommitReply) &&
            result.committed &&
            !commit_reply_lost.val => {
            commit_reply_lost.val = true
            Err(@native_publication.CommitFenceUnavailable)
          }
          Ok(result) => result
          Err(_) => Err(@native_publication.CommitFenceUnavailable)
        }
      }),
    ).unwrap()
  } else {
    let bound = work
      .install_publication_service(
        store,
        "local-test",
        _ => true,
        65536,
        8192,
        64,
      )
      .unwrap()
    if retirement is Some(CancelAfterSeal) {
      @native_publication.install_native_run_publication_service(
        store,
        @native_publication.install_native_run_publication_authority(_ => {
          work.require_current() is Ok(_)
        }),
        65536,
        8192,
        64,
        client_request=Some(request),
        save_cancellation=Some(() => Ok(cancel_requested.val)),
      ).unwrap()
    } else {
      bound
    }
  }
  let publisher = host
    .bind_run_publisher_with_operations(
      crypto,
      "operator",
      "cli",
      request,
      definition,
      host_name + ".run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let publication_intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: "local-test",
    authority_scope_cid: scope,
    publication_policy_cid: publisher.publication_policy_cid(),
    publication_target_cid: store_authority,
    requested_at: "2026-10-15T00:00:00.000Z",
  }
  // Even a context bound to the actual accepted Run and physical Store
  // cannot replace validation on the independent Store route.
  let installation_root = host.session.parent.private_ownership().unwrap()
  let managed = @filesystem.open_private_root(root).unwrap()
  let managed_root = managed.private_ownership().unwrap()
  managed.close().unwrap()
  let (_, device, inode) = store.custody_location().unwrap()
  let original_store = @host.select_client_local_publication_store(
    host.session.journal_installation,
    publication_intent.namespace_id,
    store_authority,
    store_authority,
    {
      installation_root: (installation_root.device, installation_root.inode),
      managed_root: (managed_root.device, managed_root.inode),
      database: (device, inode),
    },
  ).unwrap()
  let result_definition = @publication.result_definition_contract(
    @publication.prepare_result_definition(
      @publication.publication_contract_identity(definition),
      "answer",
    ).unwrap(),
  )
  let issued = @publication.issue_publication_request(
    definition,
    [result_definition],
    publication_intent.namespace_id,
    scope,
    publication_intent.publication_policy_cid,
    store_authority,
    publication_intent.requested_at,
    65536,
    8192,
    64,
  ).unwrap()
  let committed_context = @host.bind_client_committed_run_write_context(
    original_store,
    request,
    definition,
    policy_wire,
    Some(@host.client_local_publication_store_binding(original_store)),
    issued,
    { wire_bytes: 65536, nodes: 8192, depth: 64, },
  ).unwrap()
  let detached = host.database.enter_store_operation(None).unwrap()
  let attempted = Ref(false)
  assert_true(
    store.with_journal_publication_write(
      detached,
      _ => {
        attempted.val = true
        Ok(())
      },
      committed_context=Some(committed_context),
    )
    is Err(@publication_store.InvalidConfiguration),
  )
  assert_false(attempted.val)
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: "original-state-publication",
    fence_cid: "sha256:" + "f".repeat(64),
    external_idempotency_key: None,
    started_at: "2026-10-15T00:00:00.000Z",
    committed_at: "2026-10-15T00:00:01.000Z",
  }
  let pending = work
    .prepare_local_publication(
      service,
      results,
      authoring,
      publication_intent,
      occurrence,
      row_limits,
      bridge_entries,
      65536,
      limits,
      65536,
      8192,
      64,
      retire_terminal_execution=retirement
        is Some(CancelAfterSeal | LoseCommitReply),
    )
    .unwrap()
  if publication_account is Some(allowed) {
    let source = host.session.source_root
    let name = host.session.source_name
    if !allowed {
      source.reclaim_generation(name, host.session.source_generation).unwrap()
      let writer = source
        .create_writer(host_name + ".withdrawn.stage", 4096L)
        .unwrap()
      writer
      .append(
        @utf8.encode(
          @utf8.decode(observed_state_account_original).replace(
            old="\"publish\",",
            new="",
          ),
        ),
      )
      .unwrap()
      writer.seal(name).unwrap() |> ignore
    }
    if allowed {
      assert_true(pending.commit().unwrap().committed)
    } else {
      assert_true(
        pending.commit_original_local_save() is SaveRefused(AccessDenied),
      )
      assert_false(pending.local_commit_requires_reconciliation())
      assert_eq(loan_commits.val, 0)
      assert_true(
        store
        .with_publication_read(read => {
          read.inspect_committed_result_manifest(
            "local-test",
            scope,
            @publication.publication_contract_identity(definition),
            { wire_bytes: 65536, nodes: 8192, depth: 64, },
          )
        })
        .unwrap()
        is None,
      )
      assert_true(pending.cancel().unwrap())
      assert_true(
        store.open_payload_reader(results[0].material_generation_cid) is Err(_),
      )
    }
    assert_eq(account_checks.val, 1)
    assert_true(work.close())
    assert_true(store.close().unwrap())
    host.close().unwrap() |> ignore
    return
  }
  if retirement is Some(scenario) {
    let observe = () => {
      store
      .with_publication_read(read => {
        read.inspect_committed_result_manifest(
          "local-test",
          scope,
          @publication.publication_contract_identity(definition),
          { wire_bytes: 65536, nodes: 8192, depth: 64, },
        )
      })
      .unwrap()
    }
    assert_true(observe() is None)
    match scenario {
      CancelAfterSeal => {
        assert_true(work.execution is None)
        assert_false(@strategy.captured_task_retirement_pending(work.run))
        let generation = results[0].material_generation_cid
        assert_true(
          store.open_payload_reader(generation).unwrap().close() is Ok(_),
        )
        cancel_requested.val = true
        assert_true(
          pending.commit_original_local_save() is SaveCancellationConfirmed,
        )
        assert_false(pending.local_commit_requires_reconciliation())
        assert_true(pending.cancel().unwrap())
        assert_true(observe() is None)
        assert_true(store.open_payload_reader(generation) is Err(_))
      }
      LoseCommitReply => {
        assert_true(work.execution is None)
        assert_false(@strategy.captured_task_retirement_pending(work.run))
        assert_true(
          pending.commit_original_local_save()
          is SaveOutcomeUnconfirmed(CommitFenceUnavailable),
        )
        assert_true(pending.local_commit_requires_reconciliation())
        assert_true(commit_reply_lost.val)
        assert_true(observe() is Some(_))
        guard pending.commit_original_local_save()
          is RecordedIndexOnly(recovered) else {
          abort("The original commit should recover its already recorded index")
        }
        assert_false(pending.local_commit_requires_reconciliation())
        assert_true(recovered.idempotent)
        assert_false(recovered.committed)
        assert_true(work.execution is None)
      }
      ResumeFromOriginal => {
        let bridge = work
          .prepare_result_export(0, row_limits, bridge_entries, 65536, limits)
          .unwrap()
        assert_true(bridge.output_export().definition() is Ok(_))
        bridge.close()
        assert_true(pending.cancel().unwrap())
      }
    }
    assert_true(work.close())
    assert_true(store.close().unwrap())
    host.close().unwrap() |> ignore
    return
  }
  assert_true(
    host.observe_publication_run_state(
      publisher, pending, "2026-10-15T00:00:02.000Z", evidence_entries, 16, 1000,
    )
    is Err(Candidate(Unavailable)),
  )
  let names_original = host
    .lookup_submitted_run_original_by_id_with_operations(
      crypto,
      "operator",
      "cli",
      "values-state-original",
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let before_names_run = run_record_body(
    journal.retained(request).unwrap().unwrap(),
  ).unwrap()
  let before_names_submission = journal
    .retained_submission(reference)
    .unwrap()
    .unwrap().revision
  assert_eq(
    host
    .lookup_original_result_names_json_with_operations(
      crypto,
      "operator",
      "cli",
      names_original,
      store,
      "local-test",
      (n, a, r, limits) => {
        store.with_publication_read(read => {
          read.inspect_committed_result_manifest(n, a, r, limits)
        })
      },
      operations=standalone_journal_access(host.database),
    )
    .unwrap(),
    None,
  )
  assert_eq(
    run_record_body(journal.retained(request).unwrap().unwrap()).unwrap(),
    before_names_run,
  )
  assert_eq(
    journal.retained_submission(reference).unwrap().unwrap().revision,
    before_names_submission,
  )
  // Controlled retention flags exercise only copied metadata in this actual
  // legacy Store fixture. They issue no Native pair, read permission or ACK.
  let data_capture = prepare_native_local_journal_capture(
    host.session,
    library,
    crypto,
    100.0,
    8,
    8388608L,
  )
  data_capture.opening = JournalAcquired(host)
  data_capture.read_operation = data_capture.read_operation.try_enter().unwrap()
  journal.operation_active = true
  let definition_cid = @publication.publication_contract_identity(definition)
  let resolution_calls = Ref(0)
  let observe = () => {
    resolution_calls.val += 1
    store.with_publication_read(read => {
      observe_committed_result_in_read(
        read, "local-test", scope, definition_cid, "answer",
      )
    })
  }
  assert_true(
    read_or_reuse_committed_result(
      store,
      "local-test",
      scope,
      definition_cid,
      "answer",
      capture=Some(data_capture),
      observe,
    )
    is Ok(None),
  )
  assert_eq(data_capture.read_committed_results.length(), 0)
  let publication = pending.commit().unwrap()
  if lend_write {
    assert_eq(loan_commits.val, 1)
    assert_true(publication.committed && !publication.idempotent)
    assert_true(
      journal.database.transaction_state()
      is Ok(@sqlite.NoActiveSqliteTransaction),
    )
  }
  // A real publication changes absence into a positive immutable original.
  // Repeated pure correspondence reuses the same decoded DATA, not another
  // Store resolution, grant, reader or returned scope.
  let committed = read_or_reuse_committed_result(
      store,
      "local-test",
      scope,
      definition_cid,
      "answer",
      capture=Some(data_capture),
      observe,
    )
    .unwrap()
    .unwrap()
  for _ in 0..<3 {
    let retained = read_or_reuse_committed_result(
        store,
        "local-test",
        scope,
        definition_cid,
        "answer",
        capture=Some(data_capture),
        observe,
      )
      .unwrap()
      .unwrap()
    assert_true(
      physical_equal(committed.result_manifest, retained.result_manifest),
    )
    assert_true(
      physical_equal(committed.public_index_entry, retained.public_index_entry),
    )
  }
  assert_eq(resolution_calls.val, 2)
  assert_eq(data_capture.read_committed_results.length(), 1)
  data_capture.read_operation = @host.client_journal_read_operation_idle()
  journal.operation_active = false
  data_capture.clear_read_operation_facts()
  assert_eq(data_capture.read_committed_results.capacity(), 0)
  assert_false(data_capture.cleanup_acknowledged)
  let committed_names_run = run_record_body(
    journal.retained(request).unwrap().unwrap(),
  ).unwrap()
  let committed_names_submission = journal
    .retained_submission(reference)
    .unwrap()
    .unwrap().revision
  assert_eq(
    host
    .lookup_original_result_names_json_with_operations(
      crypto,
      "operator",
      "cli",
      names_original,
      store,
      "local-test",
      (n, a, r, limits) => {
        store.with_publication_read(read => {
          read.inspect_committed_result_manifest(n, a, r, limits)
        })
      },
      operations=standalone_journal_access(host.database),
    )
    .unwrap(),
    Some("[\"answer\"]"),
  )
  assert_eq(
    run_record_body(journal.retained(request).unwrap().unwrap()).unwrap(),
    committed_names_run,
  )
  assert_eq(
    journal.retained_submission(reference).unwrap().unwrap().revision,
    committed_names_submission,
  )
  let observed = match
    host.observe_publication_run_state(
      publisher, pending, "2026-10-15T00:00:02.000Z", evidence_entries, 16, 1000,
    ) {
    Ok(value) => value
    Err(Candidate(ValidationLimit)) =>
      fail("original terminal candidate validation workspace exhausted")
    Err(Candidate(InvalidLimits)) =>
      fail("original terminal candidate rejected invalid limits")
    Err(Candidate(Publication(Commit(issue)))) =>
      fail("original terminal candidate commit: " + @debug.to_string(issue))
    Err(Candidate(State(issue))) =>
      fail("original terminal candidate state: " + @debug.to_string(issue))
    Err(Candidate(Publication(AccessDenied))) =>
      fail("original terminal candidate publication authorization denied")
    Err(Candidate(Publication(Store(_)))) =>
      fail("original terminal candidate Store refusal")
    Err(Candidate(Unavailable)) =>
      fail("original terminal candidate unavailable")
    Err(AuthorizationDenied) =>
      fail("original terminal Host authorization denied")
    Err(ForeignOriginal) => fail("original terminal Host foreign original")
    Err(OriginalUnavailable) =>
      fail("original terminal Host original unavailable")
    Err(Journal(_)) => fail("original terminal Host Journal refusal")
    Err(_) => fail("original terminal candidate unavailable at typed Host")
  }
  assert_eq(
    observed.definition_cid(),
    @publication.publication_contract_identity(definition),
  )
  let run_before = journal.retained(request).unwrap().unwrap()
  let submitted_before = journal
    .retained_submission(reference)
    .unwrap()
    .unwrap()
  assert_eq(submitted_before.run_state_observation, Some((0L, None)))
  let saved = host
    .retain_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      observed,
      1002.0,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let saved_wire = saved.wire()
  assert_true(saved_wire.contains("\"revision\":0"))
  assert_eq(saved_wire.replace(old="\"revision\":0,", new=""), observed.wire())
  assert_eq(saved.control_revision(), run_before.revision)
  let submitted_after = journal.retained_submission(reference).unwrap().unwrap()
  let retained_state = submitted_after.restored_state_original
    .unwrap()
    .resolve()
    .unwrap()
  let reads = standalone_journal_access(host.database).reads
  let reused = test_restore_native_saved_run_state(
      submitted_after, run_before, reads,
    )
    .unwrap()
    .unwrap()
  assert_true(physical_equal(reused.original.unwrap(), retained_state))
  assert_eq(reused.wire(), saved_wire)
  assert_eq(reused.control_revision(), run_before.revision)
  let restored = host
    .lookup_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      1002.0,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  // A separate public lookup observes its own current snapshot. Pointer
  // identity is required above within the original snapshot, not across calls.
  assert_eq(restored.wire(), saved_wire)
  assert_true(
    test_restore_native_saved_run_state(
      { ..submitted_after, run_state_original: Some("changed state"), },
      run_before,
      reads,
    )
    is Err(CustodyLost),
  )
  assert_true(
    test_restore_native_saved_run_state(
      { ..submitted_after, restored_state_original: None, },
      run_before,
      reads,
    )
    is Err(CustodyLost),
  )
  assert_true(
    test_restore_native_saved_run_state(
      {
        ..submitted_after,
        run_state_observation: Some((0L, Some("foreign observation"))),
      },
      run_before,
      reads,
    )
    is Err(CustodyLost),
  )
  let (_, _, _, foreign_definition) = journal_test_run(
    "foreign-state-definition", "foreign-state-definition",
  )
  assert_true(
    test_restore_native_saved_run_state(
      submitted_after,
      { ..run_before, definition: foreign_definition, },
      reads,
    )
    is Err(CustodyLost),
  )
  assert_true(
    test_restore_native_saved_run_state(
      { ..submitted_after, run_state_original: None, },
      run_before,
      reads,
    )
    is Ok(None),
  )
  assert_eq(submitted_after.revision, submitted_before.revision + 1L)
  assert_eq(
    submitted_after.run_admission.unwrap().revision,
    submitted_before.run_admission.unwrap().revision,
  )
  assert_eq(
    run_record_body(journal.retained(request).unwrap().unwrap()).unwrap(),
    run_record_body(run_before).unwrap(),
  )
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    run_before.revision,
  )
  // Same original bytes reuse the saved row after lost-response reconciliation.
  // A different observation timestamp can be stored without logical progress.
  host
  .retain_submitted_run_state_with_operations(
    crypto,
    "operator",
    "cli",
    reference,
    request,
    observed,
    1003.0,
    operations=standalone_journal_access(host.database),
  )
  .unwrap()
  |> ignore
  assert_eq(
    journal.retained_submission(reference).unwrap().unwrap().revision,
    submitted_after.revision,
  )
  let foreign = {
    ..observed,
    request: journal_test_run("foreign-retain", "foreign-retain-run", scope~).0,
  }
  assert_true(
    host.retain_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      foreign,
      1003.0,
      operations=standalone_journal_access(host.database),
    )
    is Err(ForeignRun),
  )
  assert_true(
    host.lookup_submitted_run_state_with_operations(
      crypto,
      "foreign",
      "cli",
      reference,
      request,
      1003.0,
      operations=standalone_journal_access(host.database),
    )
    is Err(Journal(AuthorizationDenied)),
  )
  let changed = host
    .observe_publication_run_state(
      publisher, pending, "2026-10-15T00:00:03.000Z", evidence_entries, 16, 1000,
    )
    .unwrap()
  let changed_saved = host
    .retain_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      changed,
      1003.0,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  let latest_saved_wire = changed_saved.wire()
  assert_true(latest_saved_wire.contains("\"revision\":0"))
  assert_true(latest_saved_wire.contains("2026-10-15T00:00:03.000Z"))
  let submitted_changed = journal
    .retained_submission(reference)
    .unwrap()
    .unwrap()
  assert_eq(submitted_changed.revision, submitted_after.revision + 1L)
  assert_eq(
    submitted_changed.run_state_observation,
    submitted_after.run_state_observation,
  )
  assert_eq(submitted_changed.run_state_observation.unwrap().0, 0L)
  let cancellation_publication = install_native_client_cancellation_publication(
    store, "local-test", 65536, 8192, 64,
  ).unwrap()
  let cancellation = journal
    .cancel_operation(
      request,
      "local-test",
      "same-control-revision-after-state",
      run_before.revision.to_int(),
      () => true,
      cancellation_publication,
    )
    .unwrap()
  assert_eq(cancellation.action, @host.AlreadyTerminal)
  assert_eq(cancellation.expected_revision, run_before.revision.to_int())
  assert_eq(
    journal.retained(request).unwrap().unwrap().revision,
    run_before.revision,
  )
  for _ in 0..<2 {
    let restored = host
      .lookup_submitted_run_state_with_operations(
        crypto,
        "operator",
        "cli",
        reference,
        request,
        1003.0,
        operations=standalone_journal_access(host.database),
      )
      .unwrap()
    assert_eq(restored.wire(), latest_saved_wire)
    assert_eq(restored.control_revision(), run_before.revision)
  }
  let selected = host
    .lookup_submitted_run_state_by_id(
      crypto, "operator", "cli", "values-state-original", 1003.0,
    )
    .unwrap()
  assert_eq(selected.state().wire(), latest_saved_wire)
  assert_eq(
    @host.client_request_identity_relation(
      selected.original().request(),
      request,
    ),
    @host.SameRequest,
  )
  assert_eq(
    native_client_submission_reference_wire(selected.original().reference()),
    native_client_submission_reference_wire(selected.reference()),
  )
  assert_eq(
    @publication.publication_contract_identity(selected.original().definition()),
    @publication.publication_contract_identity(selected.definition()),
  )
  assert_eq(
    native_client_submission_reference_wire(selected.reference()),
    reference.wire,
  )
  assert_eq(
    @publication.publication_contract_identity(selected.definition()),
    @publication.publication_contract_identity(definition),
  )
  assert_true(
    host.lookup_submitted_run_state_by_id(
      crypto, "operator", "cli", "never-admitted", 1003.0,
    )
    is Err(Unavailable),
  )
  assert_true(
    host.lookup_submitted_run_state_by_id(
      crypto, "foreign", "cli", "values-state-original", 1003.0,
    )
    is Err(Journal(AuthorizationDenied)),
  )
  // Independent status/availability oracle; this is not a payload read grant.
  let source = @source.parse_json_bytes_preserving(
    @utf8.encode(latest_saved_wire),
    { max_input_bytes: 65536, max_nodes: 8192, max_depth: 64, },
  ).unwrap()
  let cursor = @decode.admit(source, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
  let body = @decode.open_object(cursor).unwrap()
  assert_eq(epoch_text(body, "run_id"), Some("values-state-original"))
  assert_eq(epoch_text(body, "status"), Some("succeeded"))
  assert_true(latest_saved_wire.contains("unknown"))
  assert_true(latest_saved_wire.contains("verification_pending"))
  assert_true(
    host.observe_publication_run_state(
      publisher, pending, "2026-10-15T00:00:02.000Z", 1, 16, 1000,
    )
    is Err(Candidate(_)),
  )
  assert_true(
    host.observe_publication_run_state(
      publisher, pending, "not-a-time", evidence_entries, 16, 1000,
    )
    is Err(Candidate(State(_))),
  )
  // Publisher-only invalidation after callback-based candidate preparation:
  // the actual typed RunRead purpose remains current in the same real Host.
  let candidate = pending
    .prepare_run_state_candidate(
      "2026-10-15T00:00:02.000Z", evidence_entries, 16, 1000,
    )
    .unwrap()
  let read_authority = native_local_policy_authority_for(
    host,
    crypto,
    "operator",
    "cli",
    request,
    ReadRunMaterials,
  ).unwrap()
  let before = journal.retained(request).unwrap().unwrap()
  journal
  .transaction(() => {
    journal.save({
      ..before,
      publication_binding: Some("foreign-current-binding"),
    })
  })
  .unwrap()
  |> ignore
  assert_true(read_authority.current_for(journal, request))
  assert_false(publisher.current())
  assert_true(
    host.retain_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      observed,
      1003.0,
      operations=standalone_journal_access(host.database),
    )
    is Err(AuthorizationDenied),
  )
  assert_eq(
    journal.retained_submission(reference).unwrap().unwrap().revision,
    submitted_changed.revision,
  )

  assert_true(
    host.finalize_observed_run_state_candidate(
      publisher, read_authority, candidate,
    )
    is Err(AuthorizationDenied),
  )
  journal
  .transaction(() => {
    let row = journal.retained(request).unwrap().unwrap()
    journal.save({ ..row, publication_binding: before.publication_binding, })
  })
  .unwrap()
  |> ignore
  assert_true(publisher.current())
  let foreign = {
    ..publisher,
    request: journal_test_run(
      "foreign-state-request",
      "foreign-state-run",
      scope~,
    ).0,
  }
  assert_true(
    host.finalize_observed_run_state_candidate(
      foreign, read_authority, candidate,
    )
    is Err(ForeignOriginal),
  )
  candidate.release().unwrap()
  assert_true(work.close())
  assert_true(work.publication_limits(65536) is None)
  // A new controlled observation must read the actual Store again. Closing
  // that original afterwards makes retained DATA unavailable; the cache must
  // not bypass actual lifetime or revive the failed operation.
  data_capture.read_operation = data_capture.read_operation.try_enter().unwrap()
  journal.operation_active = true
  resolution_calls.val = 0
  assert_true(
    read_or_reuse_committed_result(
      store,
      "local-test",
      scope,
      definition_cid,
      "answer",
      capture=Some(data_capture),
      observe,
    )
    is Ok(Some(_)),
  )
  assert_true(store.close().unwrap())
  assert_true(
    read_or_reuse_committed_result(
      store,
      "local-test",
      scope,
      definition_cid,
      "answer",
      capture=Some(data_capture),
      observe,
    )
    is Err(PublicationObservation(@publication_store.Closed)),
  )
  assert_eq(resolution_calls.val, 1)
  assert_false(data_capture.read_operation.may_reuse())
  assert_eq(data_capture.read_committed_results.capacity(), 0)
  assert_true(
    data_capture.read_operation_issue
    is Some(Journal(PublicationObservation(@publication_store.Closed))),
  )
  assert_false(data_capture.cleanup_acknowledged)
  data_capture.read_operation = @host.client_journal_read_operation_idle()
  journal.operation_active = false
  assert_true(
    host.lookup_original_result_names_json_with_operations(
      crypto,
      "operator",
      "cli",
      names_original,
      store,
      "local-test",
      (n, a, r, limits) => {
        store.with_publication_read(read => {
          read.inspect_committed_result_manifest(n, a, r, limits)
        })
      },
      operations=standalone_journal_access(host.database),
    )
    is Err(PublicationObservation(@publication_store.Closed)),
  )
  assert_true(
    host.observe_publication_run_state(
      publisher, pending, "2026-10-15T00:00:02.000Z", evidence_entries, 16, 1000,
    )
    is Err(Candidate(Publication(Store(@publication_store.Closed)))),
  )
  let expected_reopen_revision = journal.retained(request).unwrap().unwrap().revision
  host.close().unwrap() |> ignore
  let reopened = policy_host_fixture(
    host_name,
    existing=true,
    files=[host_name + ".run.json"],
    account_body=observed_state_account_original,
  )
  let recovered = reopened
    .lookup_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      1004.0,
      operations=standalone_journal_access(reopened.database),
    )
    .unwrap()
  assert_eq(recovered.wire(), latest_saved_wire)
  assert_eq(recovered.control_revision(), expected_reopen_revision)
  let selected_after_restart = reopened
    .lookup_submitted_run_state_by_id(
      crypto, "operator", "cli", "values-state-original", 1004.0,
    )
    .unwrap()
  assert_eq(selected_after_restart.state().wire(), latest_saved_wire)
  assert_eq(
    selected_after_restart.state().control_revision(),
    expected_reopen_revision,
  )
  // A Run ID is not a unique authorization key. Two authentic Submissions
  // naming it must refuse instead of selecting the first retained row.
  let duplicate_reference = prepare_native_client_submission_reference(
    token, "duplicate-state-submit",
  ).unwrap()
  let duplicate_preparation = submitted_prepare(intent).unwrap()
  guard duplicate_preparation.preparation is Computation(duplicate_prepared) else {
    reopened.close().unwrap() |> ignore
    fail("duplicate fixture preparation: UnsupportedPreparation")
  }
  let (duplicate_request, _, duplicate_compilation, duplicate_definition) = journal_test_prepared_run(
    duplicate_prepared,
    duplicate_reference.request_id,
    "values-state-original",
    scope~,
  )
  let duplicate_compiled = @host.with_client_source_free_result_policy(
    duplicate_compilation,
    policy_cid,
    assets.result_policy,
    65536,
    8192,
    64,
  ).unwrap()
  let reopened_journal = reopened.journal
  reopened_journal
  .record_submitted_intent(
    reopened.epoch,
    duplicate_reference,
    intent,
    scope,
    true,
    1004.0,
  )
  .unwrap()
  |> ignore
  assert_eq(
    @publication.publication_contract_identity(duplicate_definition),
    definition_cid,
  )
  let duplicate_run_before = run_record_body(
    reopened_journal.retained(request).unwrap().unwrap(),
  ).unwrap()
  let duplicate_issued_before = reopened.database
    .read("client_run_custody", "issued")
    .unwrap()
  let duplicate_locator_key = @host.client_saved_run_id_locator_point(
      scope, "values-state-original",
    ).key.key
  let duplicate_locator_before = reopened.database
    .read("client_run_id_index", duplicate_locator_key)
    .unwrap()
  let duplicate_admission = reopened_journal.accept_submitted_run(
    reopened.epoch,
    duplicate_reference,
    duplicate_preparation,
    duplicate_request,
    duplicate_compiled,
    duplicate_definition,
    scope,
    true,
    1004.0,
  )
  if !(duplicate_admission is Err(ForeignRun)) {
    let kind = match duplicate_admission {
      Ok(_) => "unexpected-success"
      Err(issue) => original_selection_journal_kind(issue)
    }
    fail("duplicate original admission: " + kind)
  }
  assert_true(duplicate_admission is Err(ForeignRun))
  assert_eq(
    run_record_body(reopened_journal.retained(request).unwrap().unwrap()).unwrap(),
    duplicate_run_before,
  )
  let duplicate_issued_after = reopened.database
    .read("client_run_custody", "issued")
    .unwrap()
  assert_eq(duplicate_issued_after.body, duplicate_issued_before.body)
  assert_eq(duplicate_issued_after.revision, duplicate_issued_before.revision)
  let duplicate_locator_after = reopened.database
    .read("client_run_id_index", duplicate_locator_key)
    .unwrap()
  assert_eq(duplicate_locator_after.body, duplicate_locator_before.body)
  assert_eq(duplicate_locator_after.revision, duplicate_locator_before.revision)
  assert_true(
    reopened_journal.retained_submission(duplicate_reference).unwrap().unwrap().run_admission
    is None,
  )
  // The existing Owner correctly forbids reusing one exact definition CID.
  // Ambiguity therefore needs two independently issued namespace definitions,
  // each retained under its own authentic new Submission, not a rewritten row.
  let alternate_reference = prepare_native_client_submission_reference(
    token, "alternate-state-submit",
  ).unwrap()
  let (alternate_request, _, alternate_compilation, _) = journal_test_prepared_run(
    duplicate_prepared,
    alternate_reference.request_id,
    "values-state-original",
    scope~,
  )
  let alternate_compiled = @host.with_client_source_free_result_policy(
    alternate_compilation,
    policy_cid,
    assets.result_policy,
    65536,
    8192,
    64,
  ).unwrap()
  let alternate_definition = @host.issue_client_compiled_run_definition(
    alternate_compiled, "alternate-original-namespace", "values-state-original",
    "2026-10-10T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  reopened_journal
  .record_submitted_intent(
    reopened.epoch,
    alternate_reference,
    intent,
    scope,
    true,
    1004.0,
  )
  .unwrap()
  |> ignore
  let alternate_admission = reopened_journal.accept_submitted_run(
    reopened.epoch,
    alternate_reference,
    duplicate_preparation,
    alternate_request,
    alternate_compiled,
    alternate_definition,
    scope,
    true,
    1004.0,
  )
  if alternate_admission is Err(issue) {
    let kind = match issue {
      CustodyLost => "CustodyLost"
      ForeignRun => "ForeignRun"
      ChangedIntent => "ChangedIntent"
      CapacityExceeded => "CapacityExceeded"
      InvalidSubmission => "InvalidSubmission"
      Epoch(_) => "Epoch"
      Start(_) => "Start"
      _ => "OtherTypedIssue"
    }
    reopened.close().unwrap() |> ignore
    fail("alternate fixture accept_submitted_run: " + kind)
  }
  assert_true(
    reopened.lookup_submitted_run_state_by_id(
      crypto, "operator", "cli", "values-state-original", 1004.0,
    )
    is Err(Journal(ForeignRun)),
  )
  assert_eq(
    reopened
    .lookup_submitted_run_state_with_operations(
      crypto,
      "operator",
      "cli",
      reference,
      request,
      1004.0,
      operations=standalone_journal_access(reopened.database),
    )
    .unwrap()
    .wire(),
    latest_saved_wire,
  )
  // Historical metadata absence stays unavailable, even when authentic state
  // bytes exist. Do not turn this disposable legacy row into a fresh zero row.
  reopened_journal
  .transaction(() => {
    let row = reopened_journal.retained_submission(reference).unwrap().unwrap()
    let body = submitted_intent_body(
      reference,
      row.intent,
      run_admission=row.run_admission,
      run_state_original=row.run_state_original.map(wire => {
        wire.replace(old="\\\"revision\\\":0,", new="")
      }),
    ).unwrap()
    reopened_journal.database
    .compare_exchange(
      "client_submitted_intents",
      reference.request_id,
      row.revision,
      body,
    )
    .map_err(issue => NativeClientRunJournalIssue::Physical(issue))
  })
  .unwrap()
  |> ignore
  let legacy_read = reopened.lookup_submitted_run_state_with_operations(
    crypto,
    "operator",
    "cli",
    reference,
    request,
    1004.0,
    operations=standalone_journal_access(reopened.database),
  )
  let legacy_record = reopened_journal.retained_submission(reference)
  reopened.close().unwrap() |> ignore
  assert_true(legacy_read is Err(Unavailable))
  assert_true(legacy_record.unwrap().unwrap().run_state_observation is None)
}

///|
#cfg(target="native")
test "typed Local Host requires independent RunRead even with current Publisher" {
  let name = "state-publish-without-read"
  let host = observed_state_host_fixture(name, false)
  let crypto = epoch_test_crypto()
  let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    name,
    name + "-run",
    scope~,
  )
  host.journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let root = observed_state_store_fixture(name + ".store")
  let store = @publication_store.open_store(
    local_journal_test_library(),
    root,
    "sha256:" + "c".repeat(64),
    65536L,
    8L,
    131072L,
  ).unwrap()
  let publication = install_native_client_cancellation_publication(
    store, "local-test", 65536, 8192, 64,
  ).unwrap()
  host.journal
  .bind_installed_publication(request, publication, () => true)
  .unwrap()
  |> ignore
  let publisher = host
    .bind_run_publisher_with_operations(
      crypto,
      "operator",
      "cli",
      request,
      definition,
      name + ".run.json",
      store,
      operations=standalone_journal_access(host.database),
    )
    .unwrap()
  assert_true(publisher.current())
  assert_true(
    native_local_policy_authority_for(
      host,
      crypto,
      "operator",
      "cli",
      request,
      ReadRunMaterials,
    )
    is Err(AuthorizationDenied),
  )
  assert_true(publisher.current())
  assert_true(store.close().unwrap())
  host.close().unwrap() |> ignore
}

///|
test "saved Run status distinguishes a malformed clock from Store failure" {
  assert_true(
    run_availability_query_issue(@publication_store.MalformedClock)
    is Ok(@publication.ClockUncertain),
  )
  assert_true(
    run_availability_query_issue(@publication_store.ClockRegression)
    is Ok(@publication.ClockUncertain),
  )
  assert_true(
    run_availability_query_issue(@publication_store.StateCollision)
    is Ok(@publication.StoreQueryFailed),
  )
}
