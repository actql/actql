///|
#cfg(target="js")
test "failed first SDK open keeps its Journal and Read until the original loan returns" {
  let (parent, _, _) = product_staging_test_roots()
  let filesystem = @node_filesystem.node_local_filesystem()
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let opens = []
  let interruptions = Ref(0)
  let restore : Ref[() -> Unit] = Ref(() => ())
  defer (restore.val)()
  let opening = prepare_native_local_retained_product_opening(
    parent + "/first-open",
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=(path, fresh, limit) => {
      opens.push(fresh)
      if opens.length() == 1 && fresh {
        restore.val = interrupt_initial_journal_commit(path, false, () => {
          interruptions.val += 1
        })
      }
      @local_journal.open_host_journal(path, fresh, limit)
    },
    root_primitives=filesystem,
    shared=true,
  )
  let adoption = Ref(None)
  let published = Ref(None)
  let close = () => {
    close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
    )
  }
  defer (if resources.originals() is Some(_) { close().unwrap() })
  let result = opening.open_adopted_sdk_journal(
    filesystem.read_effective_account,
    value => adoption.val = Some(value),
    value => published.val = Some(value),
    operator_home=parent,
    source_profile=None,
    require_mock=false,
    https=None,
    fresh_at=Some("1970-01-01T00:00:01.000Z"),
  )
  assert_eq(interruptions.val, 1)
  assert_true(published.val is None)
  let capture = adoption.val.unwrap()
  let journal = capture.original_journal().unwrap()
  let failure = journal.original_failure().unwrap()
  let database = failure.database.unwrap()
  assert_true(
    result
    is Err(
      AdoptedSdkJournal(
        AdoptionJournal(
          JournalAdoption(
            DatabasePending(
              original,
              JournalStepFailed(SqlStep(@sqlite.Commit, _), None),
            ),
          ),
        ),
      ),
    ) &&
    physical_equal(original, database),
  )
  // A borrowed Read prevents the failed installer from returning its database.
  host.enter_local_host_phase(pair, @arena.HostRead).unwrap()
  let held = Ref(true)
  defer (if held.val { host.leave_local_host_phase(pair).unwrap() })
  assert_true(
    close()
    is Err(
      Installation(
        AdoptionJournal(
          JournalAdoption(
            OriginalResources(
              Domain(@bootstrap.Bootstrap(@bootstrap.ReadersPending)),
            ),
          ),
        ),
      ),
    ),
  )
  assert_false(capture.descriptor_cleanup_acknowledged())
  assert_false(journal.descriptor_cleanup_acknowledged())
  assert_true(physical_equal(failure.database.unwrap(), database))
  let (_, same_read, same_pair) = resources.originals().unwrap()
  assert_true(physical_equal(same_read, read))
  assert_true(physical_equal(same_pair, pair))
  host.leave_local_host_phase(pair).unwrap()
  held.val = false
  close().unwrap()
  assert_true(capture.descriptor_cleanup_acknowledged())
  assert_true(journal.descriptor_cleanup_acknowledged())
  assert_true(resources.originals() is None)
  assert_true(failure.database is None)
  assert_true(physical_equal(journal.original_failure().unwrap(), failure))
  assert_true(
    failure.issue()
    is DatabasePending(
      original,
      JournalStepFailed(SqlStep(@sqlite.Commit, _), None),
    ) &&
    physical_equal(original, database),
  )
  assert_eq(opens, [true])
}
