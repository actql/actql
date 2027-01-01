///|
#cfg(target="js")
extern "js" fn observe_expired_review_scan_for_test(
  refused : String,
  record : (String) -> Unit,
) -> () -> Unit =
  #| (refused, record) => {
  #|   const {StatementSync} = process.getBuiltinModule('node:sqlite');
  #|   const proto = StatementSync.prototype;
  #|   const original = Object.getOwnPropertyDescriptor(proto, 'iterate');
  #|   Object.defineProperty(proto, 'iterate', {...original, value(...bindings) {
  #|     if (bindings[0] === 'client_checkpoint_id_index' && this.sourceSQL.includes('record_key >')) {
  #|       const after = bindings[1];
  #|       record(after);
  #|       if (after === refused) throw new Error('Original checkpoint page read failed');
  #|     }
  #|     return original.value.apply(this, bindings);
  #|   }});
  #|   return () => Object.defineProperty(proto, 'iterate', original);
  #| }

///|
#cfg(target="js")
fn[T] with_expired_review_store_for_test(
  capture : NativeLocalJournalCapture,
  authority : String,
  use_store : (@publication_store.Store, NativeLocalStoreOperation) -> T raise,
) -> T raise {
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  defer runtime.close().unwrap()
  let host = capture.original_host().unwrap()
  let retained_runtime = host.packaged_runtime
  host.packaged_runtime = Some({
    current: runtime,
    installed_assets: (
      @host.client_local_product_assets(),
      native_values_work_test_installed_contracts(),
    ),
    files: [],
    pair: None,
    principal: "operator",
    connection: "cli",
    scope: "",
  })
  defer {
    host.packaged_runtime = retained_runtime
  }
  let parent = host.session.parent
  let name = @host.client_local_publication_results_directory()
  let owner = match parent.inspect_directory(name).unwrap() {
    Some(owner) => owner
    None => parent.create_directory(name).unwrap()
  }
  let route = prepare_native_local_original_store_operation(
    capture,
    runtime,
    PinnedJournal,
  ).unwrap()
  defer route.close_checked().unwrap()
  let store = capture
    .with_original_read(_ => {
      route.activate().unwrap()
      @publication_store.open_original_local_store_with_custody(
        CombinedJournal(route.combined_journal_original().unwrap()),
        Some(route.sqlite_original().unwrap()),
        host.session.parent_path + "/" + name,
        authority,
        4096L,
        8L,
        65536L,
        root_ownership=Some(owner),
        root_primitives=@node_filesystem.node_local_filesystem(),
      ).unwrap()
    })
    .unwrap()
  defer assert_true(store.close().unwrap())
  use_store(store, route)
}

///|
#cfg(target="js")
fn scan_expired_review_page_for_test(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  refused : String,
  now_ms : Int64,
  open_host_only : Bool,
) -> Array[String] {
  let observed : Array[String] = []
  let restore = observe_expired_review_scan_for_test(refused, key => {
    observed.push(key)
  })
  defer restore()
  capture
  .with_original_read(_ => {
    capture.recover_unselected_expired_reviews_in_original_read(
      store,
      "local",
      now_ms,
      open_host_only~,
    )
  })
  .unwrap()
  observed
}

///|
#cfg(target="js")
fn recover_expired_review_page_for_test(
  capture : NativeLocalJournalCapture,
  authority : String,
  refused : String,
) -> Array[String] raise {
  with_expired_review_store_for_test(capture, authority, (store, _) => {
    scan_expired_review_page_for_test(capture, store, refused, 10000L, false)
  })
}

///|
#cfg(target="js")
test "expired review recovery retries the unfinished page on the retained SQLite journal" {
  let (parent, _, _) = product_staging_test_roots()
  let directory = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "1".repeat(64)
  let keys = [
    "review-a", "review-b", "review-c", "review-d", "review-e", "review-f", "review-g",
    "review-h", "review-i", "review-j", "review-k", "review-l", "review-m", "review-n",
    "review-o", "review-p",
  ]
  let retained_preview = b"fixture preview witness"
  let retained_locator = b"malformed checkpoint fixture"
  exercise_initial_recovery_open(
    directory,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      let host = capture.original_host().unwrap()
      let database = host.database
      database
      .insert("effect_preview_custody", "retained-review", retained_preview)
      .unwrap()
      |> ignore
      for key in keys {
        database
        .insert("client_checkpoint_id_index", key, retained_locator)
        .unwrap()
        |> ignore
      }
      let observed = recover_expired_review_page_for_test(
        capture, authority, "review-g",
      )
      assert_eq(observed, [
        "", "review-a", "review-b", "review-c", "review-d", "review-e", "review-f",
        "review-g",
      ])
      assert_true(
        database.read("native_expired_review_cursor", authority)
        is Err(@sqlite.NotFound),
      )
      assert_eq(
        database.read("effect_preview_custody", "retained-review").unwrap().body,
        retained_preview,
      )
    },
  )
  exercise_initial_recovery_open(
    directory,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      let host = capture.original_host().unwrap()
      let observed = recover_expired_review_page_for_test(
        capture, authority, "no-fault",
      )
      assert_eq(observed, ["", ..keys[0:15]])
      let saved = host.database
        .read("native_expired_review_cursor", authority)
        .unwrap()
      assert_eq(saved.body, b"review-p")
      assert_eq(
        host.database.read("effect_preview_custody", "retained-review").unwrap().body,
        retained_preview,
      )
    },
  )
}

///|
#cfg(target="js")
fn expired_review_test_identify(
  fields : Map[String, Json],
  id : String,
) -> (String, Json) {
  let body = @canonical.from_json(Json::object(fields), 512, 16, 8192) catch {
    _ => abort("The stored answer fixture exceeded its parse limit")
  }
  let cid = @canonical.cid_value(body, 8192, 512, 16) catch {
    _ => abort("The stored answer fixture exceeded its encoding limit")
  }
  fields[id] = Json::string(cid)
  (cid, Json::object(fields))
}

///|
#cfg(target="js")
fn seed_answered_review_for_expiry_test(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  authority : String,
) -> (String, String, Int64) {
  seed_model_review_for_expiry_test(capture, store, authority, Failed)
}

///|
#cfg(target="js")
fn seed_model_review_for_expiry_test(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  authority : String,
  status : @publication.RunOutcomeStatus,
) -> (String, String, Int64) {
  let issued_at = "1970-01-01T00:00:02.000Z"
  capture
  .with_original_read(_ => {
    let policy = capture.bind_adopted_sdk_run_policy_in_original_read().unwrap()
    let (principal, connection) = policy.subjects()
    let epoch = capture
      .issue_epoch_in_original_read(principal, connection, policy.scope, 2000.0)
      .unwrap()
    let reference = prepare_native_client_submission_reference(
      epoch, "answered-review",
    ).unwrap()
    let (intent, preparation, request, compiled, _) = submitted_run_test_input(
      reference,
      "answered-review",
      scope=policy.scope,
    ) catch {
      _ => abort("The original test Run could not be prepared")
    }
    capture
    .record_submitted_intent_in_original_read(
      principal,
      connection,
      policy.scope,
      reference,
      intent,
      2001.0,
    )
    .unwrap()
    |> ignore
    let retention = @host.issue_client_local_run_retention_policy(
      policy.profile,
      issued_at,
    ).unwrap()
    let available = @publication.result_retention_available_until(retention).unwrap()
    let definition = @host.issue_client_compiled_run_definition(
      compiled, "local", "answered-review", issued_at, available,
    ).unwrap()
    guard capture.accept_local_compiled_run_in_original_read(
        policy,
        reference,
        preparation,
        request,
        compiled,
        definition,
        retention,
        issued_at,
        () => 2002.0,
      )
      is Ok(AcceptedCompiledRun(_)) else {
      abort("The original test Run was not accepted")
    }
    let delete_at = @values.timestamp_epoch_milliseconds(
      @publication.result_retention_delete_by(retention).unwrap(),
    ).unwrap()
    let limits = native_checkpoint_limits()
    let definition_cid = @publication.publication_contract_identity(definition)
    let definition_fields = @decode.open_object(
      checkpoint_cursor(@publication.publication_contract_json(definition)).unwrap(),
    ).unwrap()
    let context_cid = epoch_text(definition_fields, "authorization_context_cid").unwrap()
    let scope_cid = "sha256:" + "3".repeat(64)
    let continuation = b"original answered Model continuation"
    let review = @publication.seal_run_evidence_value(
      "run_review_projection",
      Json::object({
        "version": "actql-run-review-projection/0.1",
        "prepared_invocation_cid": Json::string(scope_cid),
        "execution_context_cid": Json::string(scope_cid),
        "host_policy_cid": Json::string(scope_cid),
        "approval_claims": ["invocation_scope_approved"],
        "authoring_context_cid": Json::string(scope_cid),
        "redaction_policy_cid": Json::string(scope_cid),
        "sensitivity": "restricted",
        "retention_class": "approval-evidence",
        "encryption_required": true,
        "expires_at": "1970-01-01T00:01:00.000Z",
        "displayed_scope": {},
        "displayed_authoring_context": [],
      }).stringify(),
      4096,
      512,
      16,
    ).unwrap()
    let artifact = @checkpoint.seal_checkpoint(
      {
        ..checkpoint_test_artifact(definition).checkpoint,
        checkpoint_id: "model-answered-review",
        phase: Preflight,
        kind: ModelInvocation,
        required_artifact_cid: scope_cid,
        review_projection_cid: @publication.run_evidence_value_identity(review),
        continuation_state_cid: "sha256:" + @sha.hex(continuation),
        requirements: [InvocationScopeApproved],
        reason_code: "delegated_decision_deferred",
        created_at: issued_at,
        expires_at: "1970-01-01T00:01:00.000Z",
      },
      limits,
    ).unwrap()
    let at = "1970-01-01T00:00:03.000Z"
    // The stored answer is fixture data. Retirement authenticates the retained
    // Run and policy originals and does not treat the answer as new authority.
    let (resolution_cid, resolution) = expired_review_test_identify(
      {
        "version": "actql-checkpoint-resolution/0.1",
        "decision": "approved",
        "checkpoint_cid": Json::string(artifact.checkpoint_cid),
      },
      "resolution_cid",
    )
    let (_, verified) = expired_review_test_identify(
      {
        "version": "actql-verified-checkpoint-resolution/0.1",
        "resolution": resolution,
        "host_attestation": {},
      },
      "verified_resolution_cid",
    )
    let state = @checkpoint.issue_lifecycle_run_state(
      "answered-review",
      status,
      at,
      ["answer"],
      limits,
    ).unwrap()
    let checkpoint : NativeClientCheckpointRecord = {
      artifact,
      state: @checkpoint.admit_run_state_wire(state, limits).unwrap(),
      declared_results: ["answer"],
      unknown_effects: [],
      updated_at: at,
      binding: {
        authorization_context_cid: context_cid,
        environment_binding_cid: scope_cid,
      },
      resolution_cid: Some(resolution_cid),
      verified_wire: Some(verified.stringify()),
      resume_intent_id: @checkpoint.resume_intent_id(
        artifact.checkpoint_cid,
        resolution_cid,
        limits,
      ),
      resume_intent: Some({
        state: if status is Resuming {
          ResumeClaimed
        } else {
          ResumeCompleted
        },
        generation: 1L,
        claimant: "model-owner",
        lease_expires_ms: 31000L,
      }),
      source_read_entered_generation: None,
      settlement_only: false,
      effect_ledger: [],
      effect_authorization: Some({
        authorities: [{ key_id: "reviewer-key", reviewer_id: "reviewer", }],
        decision_subject_cid: scope_cid,
        requested_claims: [InvocationScopeApproved],
        configuration_cid: Some(scope_cid),
      }),
    }
    let locator_key = @host.client_checkpoint_locator_key(
      policy.scope,
      artifact.checkpoint.checkpoint_id,
    )
    let checkpoint_wire = @host.client_checkpoint_journal_row_body(checkpoint).unwrap()
    guard @host.decode_client_checkpoint_journal_row(
        checkpoint_wire, definition, limits,
      )
      is Ok(_) else {
      abort("The answered checkpoint fixture did not round-trip")
    }
    capture
    .with_borrowed_journal_queries(() => Err(OriginalResourceScopePending), (
      host,
      _,
      queries,
      borrowed,
    ) => {
      let operations = queries.operation_access()
      let reads = Some(operations.reads)
      let (actual_authority, device, inode) = store.custody_location().unwrap()
      let binding = installed_publication_binding(
        "local", actual_authority, device, inode,
      ).unwrap()
      guard actual_authority == authority else { return Err(CustodyLost) }
      host.journal
      .bind_publication(request, binding, () => true, operations)
      .unwrap()
      claim_native_client_retained_work_first_start_with_operations(
        host.journal,
        request,
        () => Ok(()),
        operations~,
      ).unwrap()
      |> ignore
      let key = native_content_evidence_key(host, operations.reads).unwrap()
      host.journal
      .transaction_with_reads(
        () => {
          let run = host.journal.retained(request, reads~).unwrap().unwrap()
          let submitted = host.journal
            .retained_submission(reference, reads~)
            .unwrap()
            .unwrap()
          let answered = host.journal
            .save_observed_run(
              { ..run, checkpoint: Some(checkpoint), },
              run,
              operations,
            )
            .unwrap()
          if status is Failed {
            host.journal
            .retain_run_state_locked(
              submitted,
              answered,
              @publication.issue_confirmed_dispatch_barrier_failure_run_state_wire(
                "answered-review",
                at,
                ["answer"],
                65536,
                8192,
                64,
              ).unwrap(),
              None,
              () => true,
              operations~,
              control=Some({
                revision: answered.revision.to_int(),
                cancellation_requested: false,
                physically_unstarted: false,
                pre_dispatch_failure_confirmed: false,
                physical_close_confirmed: true,
              }),
              advance_stop_revision=false,
              returned_source_credentials=[],
            )
            .unwrap()
            |> ignore
          }
          let location = @host.client_checkpoint_locator_body(
            request,
            artifact,
            answered.revision,
          ).unwrap()
          match host.database.read("client_checkpoint_id_index", locator_key) {
            Err(@sqlite.NotFound) =>
              host.database
              .insert("client_checkpoint_id_index", locator_key, location)
              .unwrap()
              |> ignore
            Ok(original) if original.body == location => ()
            _ => abort("The original locator differed from the answered Run")
          }
          host.database
          .insert(
            "client_model_call_scopes",
            definition_cid,
            @utf8.encode(scope_cid + "sha256:" + "4".repeat(64)),
          )
          .unwrap()
          |> ignore
          store
          .stage_invocation_waiting_holdings_in_journal_write(
            borrowed.rows,
            artifact,
            review,
            continuation,
            capture.crypto,
            key,
            _ => true,
            previous=None,
          )
          .unwrap()
          |> ignore
          Ok(())
        },
        reads~,
      )
      .map_err(issue => Journal(issue))
    })
    .unwrap()
    (artifact.checkpoint_cid, locator_key, delete_at)
  })
  .unwrap()
}

///|
#cfg(target="js")
test "submission review maintenance does not advance the connection recovery cursor" {
  let (parent, _, _) = product_staging_test_roots()
  let directory = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "2".repeat(64)
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  defer crypto.close_checked().unwrap()
  // Checkpoint locators are hexadecimal. These malformed keys sort after
  // the initial empty cursor and before every possible locator, including 0.
  let keys = [
    "!a", "!b", "!c", "!d", "!e", "!f", "!g", "!h", "!i", "!j", "!k", "!l", "!m",
    "!n", "!o", "!p",
  ]
  let page_end = keys[15]
  let page_end_body = @utf8.encode(page_end)
  exercise_initial_recovery_open(
    directory,
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      let database = capture.original_host().unwrap().database
      for key in keys {
        database
        .insert(
          "client_checkpoint_id_index", key, b"malformed checkpoint fixture",
        )
        .unwrap()
        |> ignore
      }
      with_expired_review_store_for_test(capture, authority, (store, _) => {
        let (checkpoint, locator, delete_at) = seed_answered_review_for_expiry_test(
          capture, store, authority,
        )
        let pass = (limited, now_ms) => {
          scan_expired_review_page_for_test(
            capture, store, "no-fault", now_ms, limited,
          )
        }
        let holding = () => database.read("effect_review_custody", checkpoint)
        let reservation = () => {
          database
          .enter_store_operation(None)
          .unwrap()
          .read_access()
          .read_capacity("publication_payload", "effect-review:" + checkpoint)
        }
        let original = holding().unwrap()
        let capacity = reservation().unwrap()
        assert_eq(capacity.reserved_objects, 1L)
        let assert_held = () => {
          let held = holding().unwrap()
          let reserved = reservation().unwrap()
          assert_eq(
            (held.body, held.revision),
            (original.body, original.revision),
          )
          assert_eq(
            (reserved.reserved_bytes, reserved.reserved_objects),
            (capacity.reserved_bytes, 1L),
          )
        }
        let cursor = () => {
          database.read("native_expired_review_cursor", authority)
        }
        let submission_cursor = () => {
          database.read(
            "native_expired_review_cursor",
            "open-host/" + authority,
          )
        }
        for now_ms in [delete_at - 1L, delete_at] {
          assert_eq(pass(true, now_ms), ["", ..keys[0:15]])
          assert_true(cursor() is Err(@sqlite.NotFound))
          let limited = submission_cursor().unwrap()
          assert_eq((limited.body, limited.revision), (page_end_body, 0L))
          assert_eq(pass(false, now_ms), ["", ..keys[0:15]])
          let normal = cursor().unwrap()
          assert_eq((normal.body, normal.revision), (page_end_body, 0L))
          let still_limited = submission_cursor().unwrap()
          assert_eq(
            (still_limited.body, still_limited.revision),
            (limited.body, limited.revision),
          )
          assert_eq(pass(true, now_ms), [page_end, locator])
          assert_true(submission_cursor() is Err(@sqlite.NotFound))
          let still_normal = cursor().unwrap()
          assert_eq(
            (still_normal.body, still_normal.revision),
            (normal.body, normal.revision),
          )
          assert_held()
          assert_eq(pass(false, now_ms), [page_end, locator])
          assert_true(cursor() is Err(@sqlite.NotFound))
          assert_true(submission_cursor() is Err(@sqlite.NotFound))
          if now_ms < delete_at {
            assert_held()
          }
        }
        assert_true(holding() is Err(@sqlite.NotFound))
        assert_true(reservation() is Err(@sqlite.NotFound))
      })
    },
    crypto~,
  )
}

///|
test "Model Source retirement extent ignores other Checkpoints and refuses orphaned reservations" {
  let (path, cleanup) = prepare_test_pinned_journal_path(
    "model-source-retirement-extent",
  )
  defer cleanup()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  initialize_test_pinned_journal_catalog(database)
  let write = database.enter_store_operation(None).unwrap()
  let checkpoint = "sha256:" + "a".repeat(64)
  let sibling = "sha256:" + "b".repeat(64)
  let read = write.read_access()
  assert_false(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint).unwrap(),
  )
  database.begin_immediate().unwrap()
  let sibling_key = sibling + "/source/0"
  assert_true(
    write
    .reserve_capacity_in_transaction(
      "publication_payload",
      "model-checkpoint:" + sibling_key,
      9L,
      1L,
      40L,
      4L,
    )
    .unwrap(),
  )
  assert_eq(
    write.insert("model_evidence_custody", sibling_key, b"unrelated").unwrap(),
    0L,
  )
  database.commit().unwrap()
  assert_false(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint).unwrap(),
  )
  let later_key = checkpoint + "/source/1"
  database.begin_immediate().unwrap()
  assert_true(
    write
    .reserve_capacity_in_transaction(
      "publication_payload",
      "model-checkpoint:" + later_key,
      6L,
      1L,
      40L,
      4L,
    )
    .unwrap(),
  )
  assert_true(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint)
    is Err(StateCollision),
  )
  assert_eq(
    write.insert("model_evidence_custody", later_key, b"source").unwrap(),
    0L,
  )
  assert_true(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint).unwrap(),
  )
  database.rollback().unwrap()
  assert_false(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint).unwrap(),
  )
  assert_eq(
    read.read("model_evidence_custody", sibling_key).unwrap().body,
    b"unrelated",
  )
  // Lose the selected custody row while retaining its committed reservation.
  let orphan = "model-checkpoint:" + later_key
  database.begin_immediate().unwrap()
  assert_true(
    write
    .reserve_capacity_in_transaction(
      "publication_payload", orphan, 6L, 1L, 40L, 4L,
    )
    .unwrap(),
  )
  database.commit().unwrap()
  database.close_checked().unwrap()
  let reopened = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  let read = reopened.enter_store_operation(None).unwrap().read_access()
  assert_true(
    @publication_store.model_waiting_source_holdings_present(read, checkpoint)
    is Err(StateCollision),
  )
  let retained = read.read_capacity("publication_payload", orphan).unwrap()
  assert_eq((retained.reserved_bytes, retained.reserved_objects), (6L, 1L))
  assert_eq(
    read.read("model_evidence_custody", sibling_key).unwrap().body,
    b"unrelated",
  )
  assert_true(
    read.read("model_evidence_custody", later_key) is Err(@sqlite.NotFound),
  )
  reopened.close_checked().unwrap()
}

///|
test "failed Model Source retirement requires an empty original scope" {
  let (path, cleanup) = prepare_test_pinned_journal_path("unsent-model-scope")
  defer cleanup()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  initialize_test_pinned_journal_catalog(database)
  let write = database.enter_store_operation(None).unwrap()
  let reads = write.read_access()
  let definition = "sha256:" + "a".repeat(64)
  let selected = "sha256:" + "b".repeat(64)
  let sibling = "sha256:" + "c".repeat(64)
  let input = "sha256:" + "d".repeat(64)
  let sibling_ordinal = @model.model_call_entry_journal_scope_ordinal_key(
    sibling, 0,
  )
  let selected_ordinal = @model.model_call_entry_journal_scope_ordinal_key(
    selected, 0,
  )
  let no_entry = scope => {
    model_scope_has_no_saved_entry(definition, scope, reads, _ => true)
  }
  assert_false(no_entry(selected).unwrap())
  let first = @utf8.encode(selected + input)
  let index = @utf8.encode(selected + input + sibling + input)
  database.begin_immediate().unwrap()
  assert_eq(
    write.insert("client_model_call_scopes", definition, first).unwrap(),
    0L,
  )
  assert_eq(
    write
    .compare_exchange("client_model_call_scopes", definition, 0L, index)
    .unwrap(),
    1L,
  )
  assert_eq(
    write
    .insert(
      sibling_ordinal.namespace_name,
      sibling_ordinal.key,
      @utf8.encode(input),
    )
    .unwrap(),
    0L,
  )
  database.commit().unwrap()
  assert_true(no_entry(selected).unwrap())
  assert_false(no_entry(sibling).unwrap())

  database.begin_immediate().unwrap()
  assert_true(
    write
    .reserve_capacity_in_transaction(
      "client_model_call_originals", selected, 9L, 1L, 40L, 4L,
    )
    .unwrap(),
  )
  assert_false(no_entry(selected).unwrap())
  database.rollback().unwrap()

  database.begin_immediate().unwrap()
  assert_eq(
    write
    .insert(
      selected_ordinal.namespace_name,
      selected_ordinal.key,
      @utf8.encode(input),
    )
    .unwrap(),
    0L,
  )
  assert_false(no_entry(selected).unwrap())
  database.rollback().unwrap()
  assert_true(no_entry(selected).unwrap())
  assert_false(no_entry(sibling).unwrap())
  database.close_checked().unwrap()
}

///|
#cfg(target="js")
test "saved approval Journal returns its exact loan before exposing the checkpoint read" {
  for refuse_return in [false, true] {
    let (parent, _, _) = product_staging_test_roots()
    let authority = "sha256:" + "1".repeat(64)
    let filesystem = @node_filesystem.node_local_filesystem()
    let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
    defer crypto.close_checked().unwrap()
    exercise_initial_recovery_open(
      parent + "/sdk-installation",
      parent,
      filesystem,
      @local_journal.open_host_journal,
      (opened, capture, _, _) => {
        assert_true(opened is Ok(None))
        let capture = capture.unwrap()
        let database = capture.original_host().unwrap().database
        with_expired_review_store_for_test(capture, authority, (store, route) => {
          let (_, locator, _) = seed_answered_review_for_expiry_test(
            capture, store, authority,
          )
          let index_table = "client_checkpoint_id_index"
          let before = database.read(index_table, locator).unwrap()
          let observed = Ref(None)
          let returned = Ref(None)
          let published = capture.with_original_read(_ => {
            let access = route
              .begin_captured_journal_read()
              .unwrap()
              .read_access()
            let row = access.read(index_table, locator).unwrap()
            observed.val = Some((row.revision, row.body))
            if refuse_return {
              // Inject the original Read failure at the return boundary,
              // after SQLite has completed the same checkpoint lookup.
              capture.read_operation_issue = Some(OriginalResourceScopePending)
            }
            let result = route.finish_captured_journal_read()
            returned.val = Some(result)
            result.map(_ => (row.revision, row.body))
          })
          let original = (before.revision, before.body)
          assert_eq(observed.val, Some(original))
          if refuse_return {
            assert_true(published is Err(OriginalResourceScopePending))
            assert_true(returned.val is Some(Err(StoreOperationUnavailable)))
            assert_true(route.pending_scope().unwrap())
            assert_true(route.begin_captured_journal_read() is Err(_))
            route.retry_scope_cleanup().unwrap()
          } else {
            assert_eq(published.unwrap().unwrap(), original)
          }
          assert_false(route.pending_scope().unwrap())
          route.retry_scope_cleanup().unwrap()
          assert_false(route.pending_scope().unwrap())
          let after = database.read(index_table, locator).unwrap()
          assert_eq((after.revision, after.body), original)
        })
      },
      crypto~,
    )
  }
}

///|
#cfg(target="js")
test "publication scratch fits its original execution limit after retaining the prior output" {
  let preparation = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let (budget, limits) = @arena.installed_local_read_budget(
    preparation,
    8L * 1048576L,
  )
  // The fixture's bootstrap, physical workspace and original consumer have
  // independent reservations. The next flight can use only their remainder.
  let available = limits.execution_bytes -
    budget.bootstrap_execution -
    budget.workspace_execution -
    budget.read_execution
  let filesystem = @node_filesystem.node_local_filesystem()
  let authority = "sha256:" + "1".repeat(64)
  for short in [0L, 1L] {
    let (parent, _, _) = product_staging_test_roots()
    exercise_initial_recovery_open(
      parent + "/sdk-installation",
      parent,
      filesystem,
      @local_journal.open_host_journal,
      (opened, capture, _, _) => {
        assert_true(opened is Ok(None))
        let capture = capture.unwrap()
        let database = capture.original_host().unwrap().database
        let opening = database
          .read("client_local_adoption", "adoption")
          .unwrap()
        with_expired_review_store_for_test(capture, authority, (store, route) => {
          let bridge = route.sqlite_original().unwrap()
          let original = capture.original_resources.unwrap()
          let before = route.receiver.publication_preparation_bytes
          let result = capture
            .with_original_read(_ => {
              store
              .with_publication_read(_ => {
                bridge
                .prepare_publication_construction(120L, 512L, 32L, true)
                .map_err(issue => @publication_store.Database(issue))
              })
              .unwrap()
              for scratch in [8192L, 12288L] {
                store
                .prepare_run_observation_construction(bridge, 0L, scratch, 32L)
                .unwrap()
              }
              let coheld = original.metadata_retained() +
                route.receiver.delivery_preparation_bytes +
                route.receiver.publication_preparation_bytes
              store.prepare_run_observation_construction(
                bridge,
                0L,
                available - coheld + short,
                32L,
              )
            })
            .unwrap()
          assert_eq(route.receiver.publication_preparation_bytes, before + 120L)
          assert_true(
            physical_equal(route.receiver.original.unwrap(), original),
          )
          if short == 0L {
            result.unwrap()
            assert_true(route.receiver.return_acknowledged)
          } else {
            assert_true(result is Err(OperationRouting(_, _)))
            assert_true(
              route.receiver.primary
              is Some(
                StoreOperationResources(
                  @arena.Read(Domain(Accounting(Resource(ExecutionLimit)))),
                ),
              ),
            )
            assert_false(route.receiver.return_acknowledged)
            assert_true(route.pending_scope().unwrap())
            route.retry_scope_cleanup().unwrap()
          }
          assert_false(route.pending_scope().unwrap())
          route.retry_scope_cleanup().unwrap()
          assert_false(route.pending_scope().unwrap())
          let current = database
            .read("client_local_adoption", "adoption")
            .unwrap()
          assert_eq(
            (current.revision, current.body),
            (opening.revision, opening.body),
          )
        })
      },
    )
  }
}

///|
#cfg(target="js")
test "reconciliation only observes a saved Run and refuses a foreign namespace" {
  let (parent, _, _) = product_staging_test_roots()
  let store_authority = "sha256:" + "1".repeat(64)
  let filesystem = @node_filesystem.node_local_filesystem()
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  defer crypto.close_checked().unwrap()
  exercise_initial_recovery_open(
    parent + "/sdk-installation",
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      with_expired_review_store_for_test(capture, store_authority, (store, _) => {
        ignore(
          seed_answered_review_for_expiry_test(capture, store, store_authority),
        )
        capture
        .with_original_read(_ => {
          let policy = capture
            .bind_adopted_sdk_run_policy_in_original_read()
            .unwrap()
          let (principal, connection) = policy.subjects()
          let authority = capture
            .admit_run_read_in_original_read(principal, connection)
            .unwrap()
          let scope = authority.run_read_scope()
          let (_, original) = capture
            .lookup_retained_run_id_in_original_read(
              principal, connection, "answered-review",
            )
            .unwrap()
          let definition = @publication.publication_contract_identity(
            original.definition(),
          )
          let before = capture
            .lookup_retained_sdk_run_in_original_read(
              policy, "local", scope, definition,
            )
            .unwrap()
          let recovery : NativeLocalCancelledSaveRecovery[
            NativeLocalAdoptionIssue,
          ] = {
            clock: () => "1970-01-01T00:00:04.000Z",
            bind_publisher: (_, _) => {
              abort("Saved state must not lend a publisher")
            },
            read_error: issue => issue,
            save_error: issue => issue,
          }
          let observations = Ref(0)
          for namespace_id in ["local", "foreign"] {
            let ports : NativeLocalRunReconciliationPorts[
              Result[
                (NativeClientOriginalRunSelection, Int64),
                NativeLocalAdoptionIssue,
              ],
            ] = {
              stopped: _ => abort("Saved terminal must not be recovered"),
              model: _ => abort("Saved terminal must not start Model"),
              read_access: _ => {
                abort("Saved terminal must not start ReadAccess")
              },
              effect: _ => abort("Saved terminal must not start Effect"),
              observe: () => {
                observations.val += 1
                capture.lookup_retained_sdk_run_in_original_read(
                  policy, namespace_id, scope, definition,
                )
              },
            }
            let selected = capture
              .reconcile_original_run_in_original_read(
                (principal, connection),
                namespace_id,
                scope,
                definition,
                4000.0,
                recovery,
                ports,
              )
              .unwrap()
            if namespace_id == "local" {
              let (original, revision) = selected.unwrap()
              guard revision == before.1 &&
                @publication.publication_contract_identity(
                  original.definition(),
                ) ==
                definition else {
                abort(
                  "The observer must return the exact saved Run and revision",
                )
              }
            } else {
              guard selected is Err(Journal(ForeignRun)) else {
                abort("A foreign namespace must not expose the saved Run")
              }
            }
          }
          let after = capture
            .lookup_retained_sdk_run_in_original_read(
              policy, "local", scope, definition,
            )
            .unwrap()
          guard observations.val == 2 && after.1 == before.1 else {
            abort(
              "Both observations must leave the original revision unchanged",
            )
          }
        })
        .unwrap()
      })
    },
    crypto~,
  )
}

///|
#cfg(target="js")
test "a cancelled Model claim belongs to Model reconciliation before the Effect Store is opened" {
  let (parent, _, _) = product_staging_test_roots()
  let store_authority = "sha256:" + "1".repeat(64)
  let filesystem = @node_filesystem.node_local_filesystem()
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  defer crypto.close_checked().unwrap()
  exercise_initial_recovery_open(
    parent + "/sdk-installation",
    parent,
    filesystem,
    @local_journal.open_host_journal,
    (opened, capture, _, _) => {
      assert_true(opened is Ok(None))
      let capture = capture.unwrap()
      with_expired_review_store_for_test(capture, store_authority, (store, _) => {
        let (checkpoint, _, _) = seed_model_review_for_expiry_test(
          capture,
          store,
          store_authority,
          Resuming,
        )
        capture
        .with_original_read(_ => {
          let policy = capture
            .bind_adopted_sdk_run_policy_in_original_read()
            .unwrap()
          let (principal, connection) = policy.subjects()
          let scope = policy.scope
          let (_, original) = capture
            .lookup_retained_run_id_in_original_read(
              principal, connection, "answered-review",
            )
            .unwrap()
          let definition_cid = @publication.publication_contract_identity(
            original.definition(),
          )
          let namespace_id = "local"
          let (_, revision) = capture
            .lookup_retained_sdk_run_in_original_read(
              policy, namespace_id, scope, definition_cid,
            )
            .unwrap()
          let publication = install_native_client_cancellation_publication(
            store, namespace_id, 65536, 8192, 64,
          ).unwrap()
          let cancelled = capture
            .cancel_operation_in_original_read(
              principal,
              connection,
              scope,
              original.request(),
              namespace_id,
              "cancel-answered-model",
              revision.to_int(),
              publication,
              None,
            )
            .unwrap()
          guard cancelled.action is @host.AcceptCancellation else {
            abort("The original cancellation must be accepted")
          }
          let recovery : NativeLocalCancelledSaveRecovery[
            NativeLocalAdoptionIssue,
          ] = {
            clock: () => "1970-01-01T00:00:32.000Z",
            bind_publisher: (_, _) => {
              abort("Model must not lend an Effect publisher")
            },
            read_error: issue => issue,
            save_error: issue => issue,
          }
          let model : NativeLocalRunReconciliationPorts[
            NativeLocalCheckpointSelection,
          ] = {
            stopped: _ => {
              abort("Model must not be recovered as a stopped Effect")
            },
            model: selected => selected,
            read_access: _ => abort("Model must not enter ReadAccess"),
            effect: _ => abort("Model must not enter Effect"),
            observe: () => abort("The original Model claim still exists"),
          }
          let selected = capture
            .reconcile_original_run_in_original_read(
              (principal, connection),
              namespace_id,
              scope,
              definition_cid,
              32000.0,
              recovery,
              model,
            )
            .unwrap()
          guard selected.checkpoint_cid == checkpoint else {
            abort("Reconciliation must select the original Model checkpoint")
          }
          let live = capture
            .select_original_model_resume_in_original_read(
              selected, principal, connection, namespace_id, "1970-01-01T00:00:30.999Z",
            )
            .unwrap()
          guard live is ObserveOriginalModelResume(saved) &&
            saved.owner_observation() is Some(observation) &&
            observation.status == @publication.Resuming &&
            !observation.physical_stop_confirmed &&
            saved.cancellation_requested() &&
            saved.control_revision() == revision + 1L else {
            abort(
              "The held Model claim must be observed from its original Journal without a writer",
            )
          }
          let expired = capture
            .select_original_model_resume_in_original_read(
              selected, principal, connection, namespace_id, "1970-01-01T00:00:31.000Z",
            )
            .unwrap()
          guard expired is OpenOriginalModelResumeStore(candidate) &&
            candidate.action is ClaimOriginalModelWork &&
            candidate.selected.checkpoint_cid == checkpoint else {
            abort(
              "An expired claim can only nominate the exact original for fenced Store work",
            )
          }
          guard capture.select_original_model_resume_in_original_read(
              selected, principal, connection, "other-namespace", "1970-01-01T00:00:30.999Z",
            )
            is Err(Journal(ForeignRun)) else {
            abort(
              "A different namespace must not observe or claim the saved Run",
            )
          }
          let (_, after) = capture
            .lookup_retained_sdk_run_in_original_read(
              policy, namespace_id, scope, definition_cid,
            )
            .unwrap()
          guard after == revision + 1L else {
            abort("Only acceptance may advance the original revision")
          }
        })
        .unwrap()
      })
    },
    crypto~,
  )
}
