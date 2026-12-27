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
fn recover_expired_review_page_for_test(
  capture : NativeLocalJournalCapture,
  authority : String,
  refused : String,
) -> Array[String] raise {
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
  let observed : Array[String] = []
  let restore = observe_expired_review_scan_for_test(refused, key => {
    observed.push(key)
  })
  defer restore()
  capture
  .with_original_read(_ => {
    capture.recover_unselected_expired_reviews_in_original_read(
      store, "local", 10000L,
    )
  })
  .unwrap()
  observed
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
