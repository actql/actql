///|
extern "js" fn writer_loan_test_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'actql-writer-loan-'));
  #|   process.once('exit', () => fs.rmSync(directory, { recursive: true }));
  #|   return directory;
  #| }

///|
test "pinned publication writer survives either Store returning first without an advisory port" {
  let path = writer_loan_test_directory()
  let physical = @node_filesystem.node_local_filesystem()
  let without_advisory = { ..physical, open_advisory_lock: None, }
  let parent = @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives=without_advisory,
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
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  database.commit().unwrap()
  let combined = CombinedJournal(
    (
      database,
      parent,
      { device: journal.device, inode: journal.inode, },
      @run_host.ClientPublicationClockConfirmation::new(),
    ),
  )
  let return_refusals = Ref(0)
  let open_store = (writer_lender, root_primitives, entrance) => {
    let original = database
      .managed_store_operation({
        route: tag => {
          if tag == 3 && return_refusals.val > 0 {
            return_refusals.val -= 1
            41
          } else {
            0
          }
        },
        read_current: () => true,
        pending: () => false,
        cleanup_only: () => false,
        prepare_publication: (_, _, _, _) => 0,
        prepare_delivery: _ => 0,
        prepare_workspace: (_, _, _, _) => 0,
      })
      .unwrap()
    (
      open_original_local_store_with_custody(
        combined,
        Some(original),
        path + "/results",
        "sha256:" + "a".repeat(64),
        4096L,
        8L,
        65536L,
        existing=true,
        root_ownership=Some(results),
        writer_lender?,
        entrance~,
        root_primitives~,
      ),
      original,
    )
  }
  let (refused, refused_route) = open_store(
    None,
    {
      ..physical,
      open_advisory_lock: Some((_, _, _) => {
        Err(@filesystem.Lock("original writer refused"))
      }),
    },
    None,
  )
  guard refused is Err(CleanupRequired(failure)) else {
    fail("A configured advisory refusal must not supply a writer loan")
  }
  assert_true(
    failure.issue() is Filesystem(@filesystem.Lock("original writer refused")),
  )
  failure.retry_cleanup().unwrap()
  assert_false(database.matches_original_store_operation(refused_route))

  for lender_first in [true, false] {
    let (lender, lender_route) = open_store(None, without_advisory, None)
    let lender = lender.unwrap()
    database.return_pinned_store_operation(lender_route).unwrap()
    let (borrower, borrower_route) = open_store(
      Some(lender),
      without_advisory,
      None,
    )
    let borrower = borrower.unwrap()
    let loan = lender.writer_loan.unwrap()
    assert_true(physical_equal(loan, borrower.writer_loan.unwrap()))
    assert_eq(loan.stores, 2)
    let (closed, closed_route, remaining, remaining_route) = if lender_first {
      database.return_pinned_store_operation(borrower_route).unwrap()
      database.bind_original_store_operation(lender_route).unwrap()
      (lender, lender_route, borrower, borrower_route)
    } else {
      (borrower, borrower_route, lender, lender_route)
    }
    assert_true(closed.close().unwrap())
    database.return_pinned_store_operation(closed_route).unwrap()
    assert_eq(loan.stores, 1)
    database.bind_original_store_operation(remaining_route).unwrap()
    assert_eq(remaining.capacity_usage().unwrap().reserved_bytes, 0L)
    assert_true(remaining.close().unwrap())
    database.return_pinned_store_operation(remaining_route).unwrap()
    assert_eq(loan.stores, 0)
  }

  // A checkpoint observation hands its writer back before the continuation
  // opens the same Journal with its own operation. No second lock is taken.
  let lock = parent.acquire_exclusive_lock_with_custody("writer").unwrap()
  let entrance : NativePublicationStoreEntrance = {
    path: path + "/results",
    ownership: results,
    held: Some(lock),
  }
  let (observed, first) = open_store(None, without_advisory, Some(entrance))
  let observed = observed.unwrap()
  let foreign = { ..entrance, held: None, }
  assert_true(
    observed.close(return_writer_to=Some(foreign)) is Err(StateCollision),
  )
  assert_true(foreign.held is None && entrance.held is None)
  assert_true(physical_equal(observed.lock.unwrap(), lock))
  return_refusals.val = 2
  assert_true(
    observed.capacity_usage()
    is Err(OperationRouting(None, @sqlite.OperationRoutingBefore(41))),
  )
  assert_true(
    observed.close(return_writer_to=Some(entrance))
    is Err(OperationRouting(None, @sqlite.OperationRoutingBefore(41))),
  )
  assert_true(entrance.held is None)
  assert_true(physical_equal(observed.lock.unwrap(), lock))
  assert_true(observed.reconcile_original_return().unwrap())
  assert_true(observed.close(return_writer_to=Some(entrance)).unwrap())
  database.return_pinned_store_operation(first).unwrap()
  assert_true(physical_equal(entrance.held.unwrap(), lock))
  assert_true(observed.lock is None)
  let (resumed, second) = open_store(None, without_advisory, Some(entrance))
  let resumed = resumed.unwrap()
  assert_true(entrance.held is None)
  assert_true(physical_equal(resumed.lock.unwrap(), lock))
  database.return_pinned_store_operation(second).unwrap()
  let (borrower, third) = open_store(Some(resumed), without_advisory, None)
  let borrower = borrower.unwrap()
  database.return_pinned_store_operation(third).unwrap()
  database.bind_original_store_operation(second).unwrap()
  assert_true(
    resumed.close(return_writer_to=Some(entrance)) is Err(StateCollision),
  )
  assert_true(entrance.held is None)
  assert_true(resumed.close().unwrap())
  database.return_pinned_store_operation(second).unwrap()
  database.bind_original_store_operation(third).unwrap()
  assert_true(borrower.close().unwrap())
  database.return_pinned_store_operation(third).unwrap()
  entrance.close().unwrap()
  let available = parent.acquire_exclusive_lock_with_custody("writer").unwrap()
  available.close_checked().unwrap()
}
