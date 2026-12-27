///|
test "Source terminal retention requires the running task's Compute failure" {
  let compute : @connector.FixedComputeIssue = Execution(InputSet)
  let issue : NativeClientSourceWorkIssue = LocalExecution(
    Driver(Configuration(compute)),
  )
  let recorded : (Int32, @strategy.RunIssue) = (1, Compute(compute))
  assert_true(original_source_compute_failed(issue, Some(recorded)))
  assert_false(original_source_compute_failed(issue, None))
  assert_false(original_source_compute_failed(issue, Some((1, Stopped))))
  assert_false(
    original_source_compute_failed(
      LocalExecution(Driver(Execution(Stopped))),
      Some(recorded),
    ),
  )
  assert_false(
    original_source_compute_failed(
      OriginalOperation(AuthorizationDenied),
      Some(recorded),
    ),
  )
}

///|
test "Source terminal retention separates row rejection from unavailable execution" {
  assert_eq(
    NativeLocalSourceReadFailure::ComputeUnsupported.diagnostic(),
    (
      "ACTQL_E_UNPUBLISHED_RUN", "The selected Compute engine does not support this operation",
    ),
  )
  assert_eq(
    original_source_compute_refusal(
      LocalExecution(
        Compute(@native_engine.Strategy(Dispatch(Search(MissingTask(0))))),
      ),
    )
    .unwrap()
    .diagnostic(),
    (
      "ACTQL_E_UNPUBLISHED_RUN", "The selected Compute engine does not support this operation",
    ),
  )
  assert_eq(
    original_source_compute_refusal(
      LocalExecution(
        Compute(@native_engine.Strategy(Dispatch(Search(StrategyLimit)))),
      ),
    )
    .unwrap()
    .diagnostic(),
    (
      "ACTQL_E_EXECUTION_LIMIT", "Compute search exceeded its strategy count limit",
    ),
  )
  let rejections : Array[@execution.RowIssue] = [
    AssertionPredicate(1),
    AssertionNullKey(1, 0),
    AssertionDuplicate(1, 0),
    JoinNullKey(true, 1, 0),
    JoinDuplicateKey(false, 1, 0),
    AsOfTopTie(1, 0, 1),
    DedupeTopTie(1, 0),
    DedupeIdentityCollision,
  ]
  let unavailable : Array[@execution.RowIssue] = [
    RowLimit,
    OwnerMismatch,
    MissingOrderedResourceContext,
  ]
  for (rows, terminal) in [(rejections, true), (unavailable, false)] {
    for row in rows {
      let compute : @connector.FixedComputeIssue = Execution(Rows(2, row))
      let issue : NativeClientSourceWorkIssue = LocalExecution(
        Driver(Configuration(compute)),
      )
      assert_eq(
        original_source_compute_failed(issue, Some((1, Compute(compute)))),
        terminal || row is RowLimit,
      )
      assert_eq(
        original_source_compute_refusal(issue).map(failure => {
          failure.diagnostic()
        }),
        if row is RowLimit {
          Some(
            (
              "ACTQL_E_EXECUTION_LIMIT", "Compute exceeded its row execution limit",
            ),
          )
        } else {
          None
        },
      )
      assert_eq(
        resident_source_compute_data_rejected(
          Work(Compute(Dispatch(Run(Compute(compute))))),
        ),
        terminal,
      )
      assert_eq(
        resident_source_compute_data_rejected(
          Work(Compute(Local(Dispatch(Run(Compute(compute)))))),
        ),
        terminal,
      )
      assert_false(
        original_source_compute_failed(
          issue,
          Some((1, Physical(ExecutionLimit))),
        ),
      )
    }
  }
}

///|
test "Source Compute keeps the row or cell limit only from import preflight" {
  let preflights : Array[(NativeClientSourceWorkIssue, String)] = [
    (Work(Compute(DuckDB(Start(Physical(ImportRows))))), "row"),
    (Work(Compute(DuckDB(Start(Physical(ImportCells))))), "cell"),
  ]
  for (resident, dimension) in preflights {
    guard resident is Work(Compute(preflight)) else {
      fail("expected the original Compute refusal")
    }
    let file : NativeClientSourceWorkIssue = LocalExecution(
      Compute(@native_engine.Strategy(preflight)),
    )
    let expected = (
      "ACTQL_E_EXECUTION_LIMIT",
      "Compute import exceeded its \{dimension} limit",
    )
    assert_eq(
      source_compute_import_limit(resident).unwrap().diagnostic(),
      expected,
    )
    assert_eq(
      original_source_compute_refusal(file).unwrap().diagnostic(),
      expected,
    )
  }
  let entered : NativeClientSourceWorkIssue = Work(
    Compute(
      DuckDB(
        Execution({
          primary: Physical(ImportRows),
          rollback: None,
          settlement: None,
          cleanup: Some("physical return unconfirmed"),
        }),
      ),
    ),
  )
  assert_true(source_compute_import_limit(entered) is None)
  assert_true(
    source_compute_import_limit(
      Work(Compute(DuckDB(Start(Physical(ImportColumns))))),
    )
    is None,
  )
}

///|
test "Source Compute retains the confirmed request memory refusal" {
  let issue : @local_driver.LocalDispatchIssue = ExecutionCapacityRefusal(
    @resources.ExecutionLimit,
    1372L,
    1152L,
    50331648L,
  )
  let failure = original_source_compute_refusal(LocalExecution(Driver(issue))).unwrap()
  let (code, message) = failure.diagnostic()
  assert_eq(code, "ACTQL_E_EXECUTION_LIMIT")
  assert_true(
    message.contains(
      "dimension=execution_bytes; requested_delta=1372; remaining=1152; policy=50331648",
    ),
  )
  assert_true(
    original_source_compute_refusal(
      LocalExecution(Driver(Execution(Physical(@resources.ForeignOwner)))),
    )
    is None,
  )
}

///|
test "Original publication cleanup waits for the failed staged writer to return" {
  let mut calls = 0
  let cleanup : @publication_store.NativePublicationStoreIssue = Filesystem(
    Cleanup("original writer return pending"),
  )
  let reason : NativeClientValuesPublicationIssue = Publication(
    PrepareCleanup(
      Output(0, StoreCleanup(Filesystem(Write("write refused")), cleanup)),
      [
        {
          result: 0,
          issue: cleanup,
          return_writer: Some(() => {
            calls += 1
            calls == 2
          }),
        },
      ],
    ),
  )
  assert_true(
    close_original_local_values_publication(
      None,
      false,
      Some(reason),
      None,
      None,
      operation=None,
    )
    is Err(Pending),
  )
  assert_true(
    close_original_local_values_publication(
      None,
      false,
      Some(reason),
      None,
      None,
      operation=None,
    )
    is Ok(_),
  )
  assert_eq(calls, 2)
}

///|
test "Resident Compute search limits preserve the refused dimension" {
  let refusals : Array[(@strategy.SearchIssue, String)] = [
    (OfferLimit, "offer count"),
    (StrategyLimit, "strategy count"),
    (RevisionLimit, "revision count"),
  ]
  for (cause, dimension) in refusals {
    let diagnostic = resident_source_search_limit(
      Work(Compute(Dispatch(Search(cause)))),
    ).unwrap()
    assert_eq(
      diagnostic.diagnostic(),
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "Compute search exceeded its \{dimension} limit",
      ),
    )
  }
  assert_true(
    resident_source_search_limit(Work(Compute(Dispatch(Search(StaleChoice)))))
    is None,
  )
  assert_true(resident_source_search_limit(NeedsOriginalReconciliation) is None)
}

///|
test "Effect preparation reports the refused memory dimension" {
  let limits : Array[(@resources.LedgerIssue, String)] = [
    (RetentionLimit, "retained"),
    (ExecutionLimit, "execution"),
  ]
  for (limit, dimension) in limits {
    let failures : Array[Error] = [
      NativeLocalDirectFileEffectIssue::Evidence(Ledger(limit)),
      NativeLocalDirectFileEffectIssue::Evidence(Installed(Ledger(limit))),
      NativeLocalDirectFileEffectIssue::Target(Managed(Ledger(limit))),
      NativeLocalFileEffectTargetIssue::Managed(Ledger(limit)),
    ]
    for issue in failures {
      let refusal = file_effect_terminal_failure(issue).unwrap()
      assert_eq(
        refusal.diagnostic(),
        (
          "ACTQL_E_EXECUTION_LIMIT",
          "Preparing the Effect exceeded the Run's \{dimension} memory limit",
        ),
      )
    }
  }
  assert_true(
    file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Evidence(Coverage),
    )
    is None,
  )
}

///|
test "Effect review reports only confirmed Store exhaustion across both save boundaries" {
  let last_object : NativeClientRunJournalIssue = PublicationObservation(
    Database(CapacityExceeded),
  )
  let confirmed : Array[NativeClientMockModelIssue] = [
    Store(Database(CapacityExceeded)),
    Review(Journal(last_object)),
  ]
  for issue in confirmed {
    let refusal = file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Review(Persistence(issue)),
    ).unwrap()
    assert_eq(
      refusal.diagnostic(),
      (
        "ACTQL_E_UNPUBLISHED_RUN", "Saving the Effect review exceeded the Store capacity.",
      ),
    )
  }
  let unrelated : Array[NativeClientMockModelIssue] = [
    Store(DigestMismatch),
    Store(PrivateCaptureRollback(Database(CapacityExceeded), Busy)),
    Review(Journal(AuthorizationDenied)),
    Review(Journal(CapacityExceeded)),
    Review(Journal(PublicationObservation(StateCollision))),
    Review(
      Journal(
        JournalStepFailed(
          ScopeStep(@sqlite.Rollback, OriginalResourceScopePending, None),
          Some(last_object),
        ),
      ),
    ),
  ]
  for issue in unrelated {
    assert_true(
      file_effect_terminal_failure(
        NativeLocalDirectFileEffectIssue::Review(Persistence(issue)),
      )
      is None,
    )
  }
}

///|
test "Mock File acquisition preserves the CLI refusal without exposing the original path" {
  let issue : NativeClientSourceWorkIssue = RelationFile(
    Filesystem(Read("/private/project/mock/data.json")),
  )
  assert_eq(
    issue.file_read_failure().map(failure => failure.diagnostic()),
    Some(
      (
        "ACTQL_E_SOURCE_READ_UNAVAILABLE", "LocalOriginalSourceWorkUnavailable:source-filesystem",
      ),
    ),
  )
  let unrelated : NativeClientSourceWorkIssue = AuthorizationDenied
  assert_true(unrelated.file_read_failure() is None)
}

///|
test "Source installation limits and unsupported programs retain distinct preparation codes" {
  let unsupported = NativeLocalEffectCompilationIssue::NormalizationProfileNotInstalled
  let (code, classification) = unsupported.submission_refusal().unwrap()
  assert_eq(
    @host.client_submission_problem_view(code, classification),
    ("ClientProgramUnsupported", "implementation_limit"),
  )
  for
    issue in [
      @resources.AttemptLimit,
      HoldingLimit,
      RetentionLimit,
      ExecutionLimit,
    ] {
    let (code, classification) = native_local_source_installation_problem(issue).unwrap()
    assert_eq(
      @host.client_submission_problem_view(code, classification),
      ("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"),
    )
  }
  assert_true(native_local_source_installation_problem(ForeignOwner) is None)
}

///|
test "a refused write value exposes only the checked field, reason and type" {
  let value = native_local_effect_write_value_refusal(
    "Choices__c", "format", "array",
  )
  let refusals : Array[Error] = [
    value,
    NativeLocalDirectFileEffectIssue::Target(value),
  ]
  for issue in refusals {
    assert_eq(
      file_effect_terminal_failure(issue).unwrap().diagnostic(),
      (
        "ACTQL_E_EFFECT_WRITE_VALUE_REFUSED", "The Effect write refused field Choices__c (format, expected array)",
      ),
    )
  }
  assert_true(
    file_effect_terminal_failure(
      NativeLocalFileEffectTargetIssue::RejectedTarget,
    )
    is Some(TargetRefused),
  )
  for
    (field, kind, expected) in [
      ("not a field", "format", "array"),
      ("Choices__c", "untrusted reason", "array"),
      ("Choices__c", "format", "untrusted type"),
    ] {
    assert_true(
      native_local_effect_write_value_refusal(field, kind, expected)
      is ObservationUnavailable,
    )
  }
  assert_true(
    local_effect_declaration_issue(
      RefusedWriteValue(
        field="Choices__c",
        kind="format",
        expected_type="array",
      ),
    )
    is CustodyLost,
  )
}

///|
#cfg(target="js")
test "missing adopted CSV retains the filesystem refusal without exposing its name" {
  let directory = create_epoch_test_directory()
  let original = NativeLocalHttpSourceCleanup::new()
  let (root, name) = original
    .open_named_file(
      directory + "/private-data.csv",
      512,
      false,
      Some(@node_filesystem.node_local_filesystem()),
    )
    .unwrap()
  guard project_csv_generation(root, name) is Err(failure) else {
    fail("a missing CSV has no generation")
  }
  let issue = site_read_work_issue(Some(failure))
  assert_true(issue is RelationFile(Filesystem(Read(_))))
  assert_eq(
    failure.diagnostic(),
    ("ACTQL_E_SOURCE_READ_UNAVAILABLE", native_local_file_filesystem_refusal()),
  )
  assert_true(
    project_csv_generation(root, "../private-data.csv")
    is Err(SourceUnavailable),
  )
  assert_true(site_read_work_issue(Some(AccountDenied)) is Configuration)
  assert_true(original.close())
  assert_true(root.require_current_original_read() is Err(_))
}
