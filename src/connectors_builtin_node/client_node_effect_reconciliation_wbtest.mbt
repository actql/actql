///|
test "only one terminal Effect write can commit against the same Run and Checkpoint revision" {
  for
    (first, second) in [
      (b"resume terminal", b"Catalog terminal"),
      (b"Catalog terminal", b"resume terminal"),
    ] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let original : @publication_host.ClientJournalPhysicalRow = {
      key: "original-run",
      revision: 0L,
      body: b"uncertain Effect with its original Checkpoint",
    }
    let database = open_original_model_state_test_database(
      root,
      original.key,
      original.body,
    )
    defer close_original_model_state_test_database(database)
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    let target : @publication_host.ClientJournalPhysicalKey = {
      namespace_name: "client_runs",
      key: original.key,
    }
    fn terminal(
      body : Bytes,
    ) -> @publication_host.ClientJournalPhysicalWritePlan {
      {
        guards: [{ namespace_name: target.namespace_name, row: original, }],
        mutations: [
          { target, expected_revision: Some(original.revision), body, },
        ],
        exact_replacement: None,
      }
    }
    let first_plan = terminal(first)
    let second_plan = terminal(second)
    assert_true(
      journal.commit_run_write(_ => Some(first_plan), () => ()) is Committed(_),
    )
    assert_true(
      journal.commit_run_write(_ => Some(second_plan), () => ()) is Conflict(_),
    )
    let retained = journal
      .read((rows, _) => {
        rows
        .record_reader()
        .read(target.namespace_name, target.key, 128L, _ => true)
      })
      .unwrap()
      .unwrap()
      .unwrap()
    assert_eq(retained.body, first)
    assert_eq(retained.revision, 1L)
  }
}
