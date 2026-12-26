///|
#cfg(target="js")
fn captured_recovery_store(
  path : String,
  authority : String,
  initialize~ : Bool,
  payload_bytes~ : Int64 = 64L,
  record_bytes~ : Int64 = 65536L,
  run : (Store) -> Unit raise,
) -> Unit raise {
  let primitives = {
    ..@node_filesystem.node_local_filesystem(),
    open_advisory_lock: None,
  }
  let parent = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives~,
  ).unwrap()
  defer parent.close().unwrap()
  let filename = @run_host.client_local_journal_database_filename()
  if initialize {
    parent.create_directory("results").unwrap() |> ignore
    parent.create_writer("journal-stage", 0L).unwrap().seal(filename).unwrap()
    |> ignore
  }
  let results = parent.inspect_directory("results").unwrap().unwrap()
  let journal = parent.inspect_generation(filename).unwrap().unwrap()
  let database = match
    @local_journal.open_host_journal(
      path + "/" + filename,
      initialize,
      record_bytes,
    ) {
    Ok(database) => database
    Err(@sqlite.Physical(message)) => fail(message)
    Err(@sqlite.DatabaseClosed) => fail("The selected Journal could not open")
    Err(_) => fail("Unexpected Journal open refusal")
  }
  defer database.close_checked().unwrap()
  if initialize {
    database.begin_immediate().unwrap()
    database.initialize_local_journal_catalog().unwrap()
    database.commit().unwrap()
  }
  let original = database
    .managed_store_operation({
      route: _ => 0,
      read_current: () => true,
      pending: () => false,
      cleanup_only: () => false,
      prepare_publication: (_, _, _, _) => 0,
      prepare_delivery: _ => 0,
      prepare_workspace: (_, _, _, _) => 0,
    })
    .unwrap()
  defer database.return_pinned_store_operation(original).unwrap()
  let combined = CombinedJournal(
    (
      database,
      parent,
      { device: journal.device, inode: journal.inode, },
      @run_host.ClientPublicationClockConfirmation::new(),
    ),
  )
  let store = open_original_local_store_with_custody(
    combined,
    Some(original),
    path + "/results",
    authority,
    payload_bytes,
    4L,
    record_bytes,
    existing=true,
    root_ownership=Some(results),
    root_primitives=primitives,
  ).unwrap()
  run(store)
}

///|
#cfg(target="js")
fn captured_recovery_cid(label : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(label))
}

///|
#cfg(target="js")
fn captured_recovery_case(step : String, committed~ : Bool) -> Unit raise {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("capture-store")
  let bytes = b"seven!\n"
  let original = @publication.prepare_captured_content_reference(
    {
      content_store_id: "capture-recovery-fixture",
      content_store_cid: authority,
      workspace_scope_cid: captured_recovery_cid("workspace"),
      storage_scope: "workspace",
      retention_class: "component",
      expires_at: None,
      availability_evidence_cid: captured_recovery_cid("availability"),
      effective_data_policy_cid: captured_recovery_cid("data-policy"),
      data_classification: "internal",
      issuer_contract_cid: captured_recovery_cid("issuer"),
      capture_authority_cid: captured_recovery_cid("capture-authority"),
    },
    "text/plain",
    "sha256:" + @sha.hex(bytes),
    bytes.length(),
    { max_bytes: 4096, max_nodes: 100, max_depth: 8, max_text_units: 4096, },
  ).unwrap()
  let completed = captured_recovery_cid("completed-holding")
  let interrupted = captured_recovery_cid("interrupted-holding")
  let retained_bytes = if committed { 14L } else { 7L }
  let retained_objects = if committed { 2L } else { 1L }
  captured_recovery_store(path, authority, initialize=true, store => {
    let sibling = store
      .prepare_captured_content_custody(original, completed)
      .unwrap()
    sibling.persist(bytes).unwrap()
    sibling.confirm(3).unwrap()
    assert_true(sibling.retry_cleanup().unwrap())

    let pending = store
      .prepare_captured_content_custody(original, interrupted)
      .unwrap()
    store.allocation_failure.val = Some(observed => {
      if observed == step {
        Some(Filesystem(@filesystem.Write("capture commit interrupted")))
      } else {
        None
      }
    })
    assert_true(
      pending.persist(bytes)
      is Err(Filesystem(@filesystem.Write("capture commit interrupted"))),
    )
    store.allocation_failure.val = None
    assert_false(pending.matches_confirmed(original))
    assert_true(pending.persist(bytes) is Err(RecoveryRequired))
    assert_true(store.recover() is Err(CleanupPending))
    assert_true(store.close() is Err(CleanupPending))
    let usage = store.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (14L, 2L))

    let generation = store.root
      .inspect_generation(pending.name)
      .unwrap()
      .unwrap()
    assert_true(pending.retry_cleanup().unwrap())
    assert_true(pending.retry_cleanup().unwrap())
    assert_false(pending.matches_confirmed(original))
    assert_eq(
      store.root.inspect_generation(pending.name).unwrap(),
      if committed {
        Some(generation)
      } else {
        None
      },
    )
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      (usage.reserved_bytes, usage.reserved_objects),
      (retained_bytes, retained_objects),
    )
    assert_true(store.close().unwrap())
  })
  captured_recovery_store(path, authority, initialize=false, store => {
    assert_eq(store.recover().unwrap().retained.to_int64(), retained_objects)
    let sibling = store
      .prepare_captured_content_custody(original, completed)
      .unwrap()
    sibling.restore().unwrap()
    sibling.confirm(2).unwrap()
    assert_true(sibling.matches_confirmed(original))
    assert_true(sibling.retry_cleanup().unwrap())

    let pending = store
      .prepare_captured_content_custody(original, interrupted)
      .unwrap()
    if committed {
      pending.restore().unwrap()
      pending.confirm(2).unwrap()
      assert_true(pending.matches_confirmed(original))
    } else {
      assert_true(pending.restore() is Err(StateCollision))
      assert_false(pending.matches_confirmed(original))
    }
    assert_true(pending.retry_cleanup().unwrap())
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      (usage.reserved_bytes, usage.reserved_objects),
      (retained_bytes, retained_objects),
    )
    assert_true(store.close().unwrap())
  })
}

///|
#cfg(target="js")
test "capture recovery retires an interrupted holding before its commit" {
  captured_recovery_case("captured-content-terminal", committed=false)
}

///|
#cfg(target="js")
test "capture recovery preserves the original holding after lost commit acknowledgment" {
  captured_recovery_case("captured-content-terminal-return", committed=true)
}
