///|
test "submission diagnostic tags keep physical cause separate from transaction uncertainty" {
  let issue = @local_host.InstallationReadTransactionFailure(
    @local_host.OriginalResourceLeave(
      None,
      @initial_arena.Read(
        @initial_arena.Domain(
          @initial_bootstrap.Bootstrap(@initial_bootstrap.Physical(-3)),
        ),
      ),
    ),
    test_original_routed_commit_issue(),
  )
  let fields : Map[Int32, Int64] = Map([])
  local_submission_failure_tags(issue, (tag, value) => fields[tag] = value)
  assert_eq(fields.get(8), Some(1L))
  assert_eq(fields.get(9), Some(1L))
  assert_eq(fields.get(10), Some(2L))
  assert_eq(fields.get(11), Some(1116L))
  assert_eq(fields.get(12), Some(2147483645L))
  assert_eq(fields.get(14), Some(1L))
  assert_eq(fields.length(), 6)
}

///|
test "submission diagnostic tags cannot carry SQL payloads or arbitrary error text" {
  let one : Map[Int32, Int64] = Map([])
  let two : Map[Int32, Int64] = Map([])
  local_submission_failure_tags(
    @local_host.InstallationReadTransactionFailure(
      @local_host.Physical(@local_sqlite.Physical("private-SQL-and-path-one")),
      test_original_routed_commit_issue(),
    ),
    (tag, value) => one[tag] = value,
  )
  local_submission_failure_tags(
    @local_host.InstallationReadTransactionFailure(
      @local_host.Physical(
        @local_sqlite.Physical("different-private-id-and-input"),
      ),
      test_original_routed_commit_issue(),
    ),
    (tag, value) => two[tag] = value,
  )
  assert_eq(one, two)
  assert_eq(one.get(15), Some(12L))
  assert_eq(one.get(14), Some(1L))
}

///|
test "submission diagnostic tags preserve Core funding refusal and plain Unknown" {
  let fields : Map[Int32, Int64] = Map([])
  local_submission_failure_tags(
    @local_host.InstallationReadTransactionFailure(
      @local_host.OriginalResources(
        @initial_arena.Read(
          @initial_arena.Child(
            @initial_resources.Resource(
              @initial_resources.ChildFundingUnavailable,
            ),
          ),
        ),
      ),
      test_original_routed_commit_issue(),
    ),
    (tag, value) => fields[tag] = value,
  )
  assert_eq(fields.get(11), Some(1206L))
  assert_eq(fields.get(13), Some(17L))
  fields.clear()
  local_submission_failure_tags(
    @local_host.Journal(test_original_routed_commit_issue()),
    (tag, value) => fields[tag] = value,
  )
  assert_eq(fields.get(9), Some(6L))
  assert_eq(fields.get(14), Some(1L))
  assert_eq(fields.length(), 3)
}

///|
test "submission diagnostic tags distinguish closed Journal refusal from SQL status" {
  for
    (issue, expected) in [
      (@local_host.CapacityExceeded, 5001L),
      (@local_host.Encoding, 5002L),
      (@local_host.CustodyLost, 5003L),
    ] {
    let fields : Map[Int32, Int64] = Map([])
    local_submission_failure_tags(@local_host.Journal(issue), (tag, value) => {
      fields[tag] = value
    })
    assert_eq(fields.get(10), Some(7L))
    assert_eq(fields.get(11), Some(expected))
    assert_eq(fields.get(14), None)
    assert_eq(fields.get(15), None)
  }
  let fields : Map[Int32, Int64] = Map([])
  local_submission_failure_tags(
    @local_host.Journal(@local_host.Physical(@local_sqlite.BodyTooLarge)),
    (tag, value) => fields[tag] = value,
  )
  assert_eq(fields.get(10), Some(7L))
  assert_eq(fields.get(11), Some(5000L))
  assert_eq(fields.get(15), Some(10L))
}

///|
test "Journal diagnostic projection never includes physical message content" {
  let one : Map[Int32, Int64] = Map([])
  let two : Map[Int32, Int64] = Map([])
  for
    (message, fields) in [
      ("private-SQL-key-and-path", one),
      ("different-original-private-data", two),
    ] {
    local_submission_failure_tags(
      @local_host.Journal(@local_host.Physical(@local_sqlite.Physical(message))),
      (tag, value) => fields[tag] = value,
    )
  }
  assert_eq(one, two)
  assert_eq(one.get(15), Some(12L))
}

///|
fn test_original_routed_commit_issue() -> @local_host.NativeClientRunJournalIssue {
  @local_host.JournalStepFailed(
    @local_host.ScopeStep(
      @local_sqlite.Commit,
      @local_host.OriginalResourceScopePending,
      None,
    ),
    None,
  )
}
