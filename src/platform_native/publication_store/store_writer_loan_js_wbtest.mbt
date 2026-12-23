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
  let open_store = (writer_lender, root_primitives) => {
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
        root_primitives~,
      ),
      original,
    )
  }
  let (refused, refused_route) = open_store(None, {
    ..physical,
    open_advisory_lock: Some((_, _, _) => {
      Err(@filesystem.Lock("original writer refused"))
    }),
  })
  guard refused is Err(CleanupRequired(failure)) else {
    fail("A configured advisory refusal must not supply a writer loan")
  }
  assert_true(
    failure.issue() is Filesystem(@filesystem.Lock("original writer refused")),
  )
  failure.retry_cleanup().unwrap()
  assert_false(database.matches_original_store_operation(refused_route))

  for lender_first in [true, false] {
    let (lender, lender_route) = open_store(None, without_advisory)
    let lender = lender.unwrap()
    database.return_pinned_store_operation(lender_route).unwrap()
    let (borrower, borrower_route) = open_store(Some(lender), without_advisory)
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
}
