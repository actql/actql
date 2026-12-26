///|
async test "an HTTPS delivery retains one pending terminal write through Host close" {
  let tries = Ref(0)
  let read : InstalledLocalSavedRead = {
    connection: None,
    publication_store: local_store_access(),
    running: true,
    metadata: None,
    terminal: Some(() => {
      tries.val += 1
      tries.val == 2
    }),
  }
  assert_true(read.close() is Err(SavedRead(ReadPending)))
  assert_eq(tries.val, 0)
  read.running = false
  assert_true(read.close() is Err(SavedRead(ReadPending)))
  assert_eq(tries.val, 1)
  assert_true(read.terminal is Some(_))
  assert_true(read.close() is Ok(_))
  assert_true(read.terminal is None)
  assert_true(read.close() is Ok(_))
  assert_eq(tries.val, 2)
}

///|
test "saved Result description and delivery agree on an original access refusal" {
  let failures : Array[InstalledLocalRuntimeIssue] = [
    Adoption(Journal(ForeignRun)),
    Adoption(Journal(ChangedIntent)),
    Adoption(CustodyLost),
    Adoption(AccountChangedInPlace),
    SavedRead(Result(SavedResultStorageFailure(Storage(AccountChangedInPlace)))),
    SavedRead(Result(SavedResultAccessDenied)),
  ]
  for issue in failures {
    assert_eq(
      installed_saved_result_public_code(issue, DescribeResult),
      "ResultAccessDenied",
    )
    assert_eq(installed_result_delivery_issue(issue).0, "ResultAccessDenied")
    assert_eq(installed_delivery_attempt_issue(issue).0, "ResultAccessDenied")
  }
  let conflict : InstalledLocalRuntimeIssue = SavedRead(
    Result(SavedResultStorageFailure(Storage(Journal(CustodyLost)))),
  )
  assert_eq(installed_result_delivery_issue(conflict).0, "ClientHostFailure")
  assert_eq(installed_delivery_attempt_issue(conflict).0, "ClientHostFailure")
  let unavailable : Array[InstalledLocalRuntimeIssue] = [
    SavedRead(Result(SavedResultUnavailable)),
    SavedRead(
      Binding(Adoption(Journal(PublicationObservation(RecoveryRequired)))),
    ),
  ]
  for issue in unavailable {
    assert_eq(
      installed_saved_result_public_code(issue, DescribeResult),
      "ResultDescriptionUnavailable",
    )
    assert_eq(installed_result_delivery_issue(issue).0, "ResultUnavailable")
    assert_eq(installed_delivery_attempt_issue(issue).0, "ResultUnavailable")
  }
}

///|
test "saved delivery conflicts keep their Host failure distinct from an unreadable Result" {
  let conflicts : Array[InstalledLocalRuntimeIssue] = [
    SavedRead(Result(SavedResultAttemptMismatch)),
    SavedRead(Result(SavedResultAttemptUnresolved)),
    SavedRead(Result(SavedResultAttemptClosed)),
  ]
  for issue in conflicts {
    assert_eq(installed_result_delivery_issue(issue).0, "ClientHostFailure")
  }
  assert_eq(
    installed_result_delivery_issue(
      SavedRead(Result(SavedResultOriginalMismatch)),
    ).0,
    "ResultReadFailed",
  )
}

///|
test "Host connect distinguishes a capacity mismatch from refused authority" {
  assert_eq(
    installed_connection_public_issue(
      Adoption(Journal(RuntimeBinding(CapacityPolicyMismatch))),
    ).0,
    "InstalledHostConfigurationMismatch",
  )
  assert_eq(
    installed_connection_public_issue(Adoption(Journal(AuthorizationDenied))).0,
    "ClientConnectionDenied",
  )
  let (code, issue) = installed_connection_public_issue(
    Adoption(SourceOriginalUnavailable),
  )
  assert_eq(code, "LocalSourceOriginalUnavailable")
  assert_true(issue is Adoption(SourceOriginalUnavailable))
}
