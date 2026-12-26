///|
// Use the fixed Journal's actual Store route. The injected failures affect
// only the return of one Read, after its physical rows have been observed.
#cfg(target="js")
test "a corrupt first contract read keeps its failure until the original return is confirmed" {
  let path = writer_loan_test_directory()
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
  let results = parent.create_directory("results").unwrap()
  let filename = @run_host.client_local_journal_database_filename()
  let journal = parent
    .create_writer("journal-stage", 0L)
    .unwrap()
    .seal(filename)
    .unwrap()
  let database = @local_journal.open_host_journal(
    path + "/" + filename,
    true,
    65536L,
  ).unwrap()
  defer database.close_checked().unwrap()

  // Independent Run Invocation vector from the canonical contract tests.
  // The changed body is valid at its own address, never at the second one.
  let cid = "sha256:49e5afcdeaf57b77db072d5db04ce83fcaf25b6eee8f5d33ae9606fb504ded18"
  let other = "sha256:" + "3".repeat(64)
  let template = "sha256:" + "1".repeat(64)
  let observation = "sha256:" + "2".repeat(64)
  let wire =
    $|{"invocation_cid":"\{cid}","invocation_template_cid":"\{template}","observation_set_cid":"\{observation}","version":"actql-run-invocation/0.1"}
  let contracts = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  for address in [cid, other] {
    assert_eq(
      database.insert(contracts, address, @utf8.encode(wire)).unwrap(),
      0L,
    )
  }
  database.commit().unwrap()
  let entries = Ref(0)
  let pending = Ref(false)
  let refusals = Ref(0)
  let original = database
    .managed_store_operation({
      route: tag => {
        match tag {
          0 | 4 => {
            if pending.val {
              return 42
            }
            pending.val = true
            entries.val += 1
          }
          3 => {
            if !pending.val {
              return 43
            }
            if refusals.val > 0 {
              refusals.val -= 1
              return 41
            }
            pending.val = false
          }
          _ => ()
        }
        0
      },
      read_current: () => true,
      pending: () => pending.val,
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
    captured_recovery_cid("semantic-reader"),
    64L,
    4L,
    65536L,
    existing=true,
    root_ownership=Some(results),
    root_primitives=primitives,
  ).unwrap()
  let read = address => {
    store.read_publication_contract("run_invocation", address)
  }
  assert_eq(@publication.publication_contract_json(read(cid).unwrap()), wire)
  assert_true(
    read("sha256:" + "4".repeat(64)) is Err(Database(@sqlite.NotFound)),
  )
  assert_false(store.reconcile_original_return().unwrap())
  assert_true(
    store
    .with_publication_read(_ => Ok(store.close() is Err(CleanupPending)))
    .unwrap(),
  )

  refusals.val = 2
  assert_true(
    read(other)
    is Err(
      OperationRouting(Some(StateCollision), @sqlite.OperationRoutingBefore(41)),
    ),
  )
  let observed = entries.val
  assert_true(original.pending_scope().unwrap())
  assert_true(read(cid) is Err(CleanupPending))
  assert_true(
    store.close()
    is Err(
      OperationRouting(Some(StateCollision), @sqlite.OperationRoutingBefore(42)),
    ),
  )
  assert_false(store.closed)
  assert_true(original.pending_scope().unwrap())
  assert_true(database.matches_original_store_operation(original))
  assert_true(store.reconcile_original_return().unwrap())
  assert_false(store.reconcile_original_return().unwrap())
  assert_false(original.pending_scope().unwrap())
  assert_eq(entries.val, observed)
  assert_eq(database.read(contracts, other).unwrap().body, @utf8.encode(wire))
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())
  assert_true(read(cid) is Err(Closed))
}
