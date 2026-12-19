///|
test "checkpoint ID lookup uses one exact same-transaction original Run locator" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-original",
  )
  defer clean_journal()
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let id = "client-original-checkpoint"
  assert_true(
    journal.transaction(() => journal.checkpoint_request_by_id_locked(scope, id))
    is Ok(Some(_)),
  )
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(scope, "checkpoint-run")
    })
    is Ok(None),
  )
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(scope, "unknown")
    })
    is Ok(None),
  )
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked("sha256:" + "f".repeat(64), id)
    })
    is Ok(None),
  )
  let row = database
    .read(
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, id),
    )
    .unwrap()
  let locator = @host.decode_client_checkpoint_locator({
    key: @host.client_checkpoint_locator_key(scope, id),
    body: row.body,
    revision: row.revision,
  }).unwrap()
  let { request: retained, checkpoint_id: retained_id, checkpoint_cid: cid, .. } = locator
  assert_eq(locator.waiting_revision, waiting.revision)
  let checkpoint = waiting.checkpoint.unwrap()
  let (_, pending) = @host.client_waiting_checkpoint_indexes(
    waiting.request,
    waiting.definition,
    checkpoint.artifact,
    waiting.revision,
    checkpoint.updated_at,
  ).unwrap()
  let ordered = database
    .read(pending.target.namespace_name, pending.target.key)
    .unwrap()
  assert_eq(ordered.revision, 0L)
  assert_eq(ordered.body, pending.body)
  assert_eq(
    @host.client_request_identity_relation(retained, request),
    @host.SameRequest,
  )
  assert_eq(retained_id, id)
  assert_eq(cid, waiting.checkpoint.unwrap().artifact.checkpoint_cid)
  assert_eq(row.revision, 0L)
  assert_true(
    database.scan_after(
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, id),
    )
    is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
test "checkpoint lookup refuses an unversioned locator for the same Run" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-obsolete-format",
  )
  defer clean_journal()
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let id = "client-original-checkpoint"
  let key = @host.client_checkpoint_locator_key(scope, id)
  let current = database.read("client_checkpoint_id_index", key).unwrap()
  let obsolete = @utf8.encode(
    local_project_mock_relation_wire({
      "checkpoint_cid": Json::string(
        waiting.checkpoint.unwrap().artifact.checkpoint_cid,
      ),
      "checkpoint_id": Json::string(id),
      "request": Json::string(
        @host.client_request_identity_record_wire(request).unwrap(),
      ),
    }).unwrap(),
  )
  journal
  .transaction(() => {
    ignore(
      database
      .remove_exact(
        "client_checkpoint_id_index",
        key,
        current.revision,
        current.body,
      )
      .unwrap(),
    )
    ignore(
      database.insert("client_checkpoint_id_index", key, obsolete).unwrap(),
    )
    Ok(())
  })
  .unwrap()
  assert_true(
    journal.transaction(() => journal.checkpoint_request_by_id_locked(scope, id))
    is Err(CustodyLost),
  )
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
test "checkpoint locator survives reopen and a missing locator never backfills" {
  let database = epoch_test_database("checkpoint-id-missing")
  let (_, request, _) = checkpoint_test_waiting(database, [])
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let scope = @host.client_request_authority_scope_cid(request)
  let key = @host.client_checkpoint_locator_key(
    scope, "client-original-checkpoint",
  )
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(
        scope, "client-original-checkpoint",
      )
    })
    is Ok(Some(_)),
  )
  let row = database.read("client_checkpoint_id_index", key).unwrap()
  journal
  .transaction(() => {
    database
    .remove_exact("client_checkpoint_id_index", key, row.revision, row.body)
    .map_err(issue => Physical(issue))
  })
  .unwrap()
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(
        scope, "client-original-checkpoint",
      )
    })
    is Ok(None),
  )
  journal
  .transaction(() => {
    let record = journal.retained(request).unwrap().unwrap()
    journal.save(record).map(_ => ())
  })
  .unwrap()
  assert_true(
    database.read("client_checkpoint_id_index", key) is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
test "checkpoint locator copied to another exact ID cannot select that Run" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-forged",
  )
  defer clean_journal()
  let (journal, request, _) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let row = database
    .read(
      "client_checkpoint_id_index",
      @host.client_checkpoint_locator_key(scope, "client-original-checkpoint"),
    )
    .unwrap()
  database
  .insert(
    "client_checkpoint_id_index",
    @host.client_checkpoint_locator_key(scope, "another-checkpoint"),
    row.body,
  )
  .unwrap()
  |> ignore
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(scope, "another-checkpoint")
    })
    is Err(CustodyLost),
  )
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(
        scope, "client-original-checkpoint",
      )
    })
    is Ok(Some(_)),
  )
  database.close_checked().unwrap()
}

///|
test "checkpoint locator collision refuses without replacing the original binding" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-collision",
  )
  defer clean_journal()
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let (other, _, _, _) = journal_test_run(
    "different-checkpoint-request", "different-checkpoint-run",
  )
  let scope = @host.client_request_authority_scope_cid(request)
  assert_eq(scope, @host.client_request_authority_scope_cid(other))
  let key = @host.client_checkpoint_locator_key(
    scope, "client-original-checkpoint",
  )
  let before = database.read("client_checkpoint_id_index", key).unwrap()
  assert_true(
    journal.transaction(() => {
      journal.save_checkpoint_id_index(
        { ..waiting, checkpoint: None, },
        { ..waiting, request: other, },
        standalone_journal_access(database),
      )
    })
    is Err(CustodyLost),
  )
  let after = database.read("client_checkpoint_id_index", key).unwrap()
  assert_eq(after.body, before.body)
  assert_eq(after.revision, before.revision)
  database.close_checked().unwrap()
}

///|
test "Journal rolls back the Run CAS and prior locator after checkpoint index collision" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-cas-rollback",
  )
  defer clean_journal()
  let (journal, request, waiting) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let run_key = @host.client_request_scope_cid(request)
  let original_key = @host.client_checkpoint_locator_key(
    scope, "client-original-checkpoint",
  )
  let collision_key = @host.client_checkpoint_locator_key(
    scope, "occupied-checkpoint",
  )
  let original_run = database.read("client_runs", run_key).unwrap()
  let original_locator = database
    .read("client_checkpoint_id_index", original_key)
    .unwrap()
  let checkpoint = waiting.checkpoint.unwrap()
  let replacement = @checkpoint.seal_checkpoint(
    { ..checkpoint.artifact.checkpoint, checkpoint_id: "occupied-checkpoint", },
    native_checkpoint_limits(),
  ).unwrap()
  // An existing locator forces the index failure after the Run compare-exchange
  // and removal of the prior locator, inside the actual Journal transaction.
  database
  .insert("client_checkpoint_id_index", collision_key, original_locator.body)
  .unwrap()
  |> ignore
  let occupied = database
    .read("client_checkpoint_id_index", collision_key)
    .unwrap()
  let original_custody = database
    .read("client_effect_custody", run_key)
    .unwrap()
  // Use the same persisted-artifact/state issuers as the original fixture;
  // neither a mismatched state nor an early custody refusal reaches the CAS.
  database
  .insert(
    "test_checkpoint_artifacts",
    replacement.checkpoint_cid,
    @utf8.encode(replacement.wire),
  )
  .unwrap()
  |> ignore
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    replacement,
    @utf8.decode(
      database
      .read("test_checkpoint_artifacts", replacement.checkpoint_cid)
      .unwrap().body,
    ),
  ).unwrap()
  let state_wire = @checkpoint.issue_waiting_run_state(
    persisted,
    checkpoint.updated_at,
    checkpoint.declared_results,
    native_checkpoint_limits(),
  ).unwrap()
  let next_checkpoint = {
    ..checkpoint,
    artifact: replacement,
    state: @checkpoint.admit_run_state_wire(
      state_wire,
      native_checkpoint_limits(),
    ).unwrap(),
  }
  let next_body = checkpoint_record_body(next_checkpoint).unwrap()
  assert_true(read_checkpoint_record(next_body, waiting.definition) is Ok(_))
  let next = { ..waiting, checkpoint: Some(next_checkpoint), }
  let calls : Array[String] = []
  let access = journal_test_operation_access(database, calls)
  let mut observed_cas = false
  let mut observed_locator_removal = false
  let mut observed_collision = false
  assert_true(
    journal.transaction(() => {
      // Test-only staged checkpoint custody must match before save's original
      // conjunctive custody check. The same outer transaction owns its rollback.
      match
        database.remove_exact(
          "client_effect_custody",
          run_key,
          original_custody.revision,
          original_custody.body,
        ) {
        Err(issue) => return Err(Physical(issue))
        Ok(_) => ()
      }
      match
        database.insert(
          "client_effect_custody",
          run_key,
          effect_ledger_custody_body(next).unwrap(),
        ) {
        Err(issue) => return Err(Physical(issue))
        Ok(_) => ()
      }
      let result = journal.save_with_operations(next, operations=access)
      observed_collision = result is Err(CustodyLost)
      let changed = database.read("client_runs", run_key).unwrap()
      observed_cas = changed.revision == original_run.revision + 1L &&
        changed.body != original_run.body
      observed_locator_removal = database.read(
          "client_checkpoint_id_index", original_key,
        )
        is Err(@sqlite.NotFound)
      result.map(_ => ())
    })
    is Err(CustodyLost),
  )
  assert_true(observed_collision)
  assert_true(observed_cas)
  assert_true(observed_locator_removal)
  assert_true(calls.contains("compare_exchange:client_runs:" + run_key))
  assert_true(
    calls.contains("remove_exact:client_checkpoint_id_index:" + original_key),
  )
  assert_true(
    calls.contains("read:client_checkpoint_id_index:" + collision_key),
  )
  let retained_run = database.read("client_runs", run_key).unwrap()
  let retained_locator = database
    .read("client_checkpoint_id_index", original_key)
    .unwrap()
  let retained_collision = database
    .read("client_checkpoint_id_index", collision_key)
    .unwrap()
  let retained_custody = database
    .read("client_effect_custody", run_key)
    .unwrap()
  assert_eq(retained_custody.revision, original_custody.revision)
  assert_eq(retained_custody.body, original_custody.body)
  assert_eq(retained_run.revision, original_run.revision)
  assert_eq(retained_run.body, original_run.body)
  assert_eq(retained_locator.revision, original_locator.revision)
  assert_eq(retained_locator.body, original_locator.body)
  assert_eq(retained_collision.revision, occupied.revision)
  assert_eq(retained_collision.body, occupied.body)
  assert_true(
    journal.transaction(() => {
      journal.checkpoint_request_by_id_locked(
        scope, "client-original-checkpoint",
      )
    })
    is Ok(Some(_)),
  )
  database.close_checked().unwrap()
}

///|
test "checkpoint locator exact reads use the same routed Database without index scan" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-routed-read",
  )
  defer clean_journal()
  let (journal, request, _) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let calls : Array[String] = []
  let access = journal_test_operation_access(database, calls)
  journal
  .transaction_with_reads(
    () => {
      journal.checkpoint_request_by_id_locked(
        scope,
        "client-original-checkpoint",
        reads=Some(access.reads),
      )
    },
    reads=Some(access.reads),
  )
  .unwrap()
  .unwrap()
  |> ignore
  assert_true(
    calls.contains(
      "read:client_checkpoint_id_index:" +
      @host.client_checkpoint_locator_key(scope, "client-original-checkpoint"),
    ),
  )
  assert_true(
    calls.contains(
      "read:client_runs:" + @host.client_request_scope_cid(request),
    ),
  )
  assert_false(
    calls.any(value => value.has_prefix("scan:client_checkpoint_id_index:")),
  )
  database.close_checked().unwrap()
}

///|
test "checkpoint locator removal refuses foreign routing before invoking a callback" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-id-routed-foreign",
  )
  defer clean_journal()
  let (foreign, clean_foreign) = open_test_backend_journal(
    "checkpoint-id-routed-foreign-other",
  )
  defer clean_foreign()
  let (journal, _, waiting) = checkpoint_test_waiting(database, [])
  let calls : Array[String] = []
  let access = journal_test_operation_access(foreign, calls)
  assert_true(
    journal.transaction(() => {
      journal.save_checkpoint_id_index(
        waiting,
        { ..waiting, checkpoint: None, },
        access,
      )
    })
    is Err(Physical(@sqlite.Collision)),
  )
  assert_true(calls.is_empty())
  foreign.close_checked().unwrap()
  database.close_checked().unwrap()
}

///|
test "fixed Journal preserves the original checkpoint locator across reopen without backfill" {
  let (path, cleanup) = prepare_test_pinned_journal_path(
    "fixed-checkpoint-locator",
  )
  defer cleanup()
  let database = @local_journal.open_host_journal(path, true, 65536L).unwrap()
  initialize_test_pinned_journal_catalog(database)
  let (_, request, waiting) = checkpoint_test_waiting(database, [])
  let scope = @host.client_request_authority_scope_cid(request)
  let id = "client-original-checkpoint"
  let key = @host.client_checkpoint_locator_key(scope, id)
  let original = database.read("client_checkpoint_id_index", key).unwrap()
  let original_checkpoint = waiting.checkpoint.unwrap().artifact.checkpoint_cid
  database.close_checked().unwrap()

  let database = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let row = database.read("client_checkpoint_id_index", key).unwrap()
  let located = journal
    .transaction(() => journal.checkpoint_request_by_id_locked(scope, id))
    .unwrap()
    .unwrap()
  assert_eq(
    @host.client_request_identity_relation(located, request),
    @host.SameRequest,
  )
  assert_eq(row.revision, original.revision)
  assert_eq(row.body, original.body)
  let locator = @host.decode_client_checkpoint_locator({
    key,
    body: row.body,
    revision: row.revision,
  }).unwrap()
  assert_eq(locator.checkpoint_cid, original_checkpoint)
  journal
  .transaction(() => {
    database
    .remove_exact("client_checkpoint_id_index", key, row.revision, row.body)
    .map_err(issue => Physical(issue))
  })
  .unwrap()
  database.close_checked().unwrap()

  let database = @local_journal.open_host_journal(path, false, 65536L).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  journal
  .transaction(() => {
    assert_true(journal.checkpoint_request_by_id_locked(scope, id) is Ok(None)) catch {
      _ => return Err(CustodyLost)
    }
    let record = journal.retained(request).unwrap().unwrap()
    journal.save(record).map(_ => ())
  })
  .unwrap()
  assert_true(
    database.read("client_checkpoint_id_index", key) is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
test "review recovery detects an adopted Store with only Effect previews" {
  let (database, clean_journal) = open_test_backend_journal(
    "checkpoint-effect-only-review",
  )
  defer clean_journal()
  let reads = standalone_journal_access(database).reads
  assert_true(has_checkpoint_review_holdings(reads) is Ok(false))
  let key = "effect-preview-fixture"
  let body = @utf8.encode("held")
  let revision = database.insert("effect_preview_custody", key, body).unwrap()
  assert_true(has_checkpoint_review_holdings(reads) is Ok(true))
  database.begin_immediate().unwrap()
  database.remove_exact("effect_preview_custody", key, revision, body).unwrap()
  database.commit().unwrap()
  assert_true(has_checkpoint_review_holdings(reads) is Ok(false))
  database.close_checked().unwrap()
}
