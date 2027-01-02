///|
fn file_effect_test_first_start(
  name : String,
) -> (@sqlite.Database, NativeValuesWorkStart) raise {
  let (database, journal, request, _, _, _, _) = run_observation_reuse_fixture(
    name,
  )
  journal.operation_active = false
  journal.invalidate_operation_record()
  journal
  .bind_publication(
    request,
    name,
    () => true,
    standalone_journal_access(database),
  )
  .unwrap()
  let first = claim_native_client_retained_work_first_start(journal, request, () => {
    true
  }).unwrap()
  (database, FirstValuesStart(first))
}

///|
test "restored Source returns the reservation cause across admission and Work" {
  let limits : Array[@local.ClientSourceCaptureIssue] = [
    Physical(ExecutionLimit),
    RecoveryRequestFunding(Capacity(Resource(ExecutionLimit))),
    RecoveryWorkFunding(Preparation(Resource(ExecutionLimit))),
  ]
  let refused = Some(
    (
      "ACTQL_E_EXECUTION_LIMIT", "Declared File read exceeded its execution_bytes limit",
    ),
  )
  for limit in limits {
    let issue : NativeClientSourceWorkIssue = RestoredSourceCapture(limit)
    assert_true(issue.is_restored_execution_capacity_refusal())
    assert_eq(issue.response_diagnostic(), refused)
  }
  let other : Array[@local.ClientSourceCaptureIssue] = [
    BindingMismatch,
    CustodyUnavailable,
    RecoveryRequestFunding(Policy),
    RecoveryWorkFunding(ForeignOriginal),
    Physical(ClosedReservation),
  ]
  for cause in other {
    let issue : NativeClientSourceWorkIssue = RestoredSourceCapture(cause)
    assert_false(issue.is_restored_execution_capacity_refusal())
    assert_eq(issue.response_diagnostic(), None)
  }
}

///|
test "shared terminal retention requires the selected task or recorded Compute failure" {
  let compute : @connector.FixedComputeIssue = Execution(InputSet)
  let issue : @local.LocalValuesExecutionIssue = Driver(Configuration(compute))
  let recorded : (Int32, @strategy.RunIssue) = (1, Compute(compute))
  assert_true(selected_local_task_failed(issue, None, Some(recorded)))
  assert_false(selected_local_task_failed(issue, None, None))
  assert_false(selected_local_task_failed(issue, None, Some((1, Stopped))))
  assert_false(
    selected_local_task_failed(
      Driver(Execution(Stopped)),
      Some(1),
      Some(recorded),
    ),
  )
  assert_false(selected_local_task_failed(Fenced, Some(1), Some(recorded)))
  let unsupported : @local.LocalValuesExecutionIssue = Driver(
    Configuration(ComputeUnsupported),
  )
  assert_true(selected_local_task_failed(unsupported, Some(1), None))
  assert_false(selected_local_task_failed(unsupported, None, None))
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
        selected_local_task_failed(
          Driver(Configuration(compute)),
          None,
          Some((1, Compute(compute))),
        ),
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
        selected_local_task_failed(
          Driver(Configuration(compute)),
          None,
          Some((1, Physical(ExecutionLimit))),
        ),
      )
    }
  }
}

///|
test "Source execution retains an input row refusal without treating an unknown budget as a limit" {
  for
    (row, confirmed) in (
      [
        (RowLimit, true),
        (LogicalRows(InputRowLimit), true),
        (LogicalRows(FailedLogicalBudget), false),
        (LogicalRows(InvalidLogicalLimits), false),
        (OwnerMismatch, false),
      ] : Array[(@execution.RowIssue, Bool)]) {
    for
      cause in (
        [Execution(Rows(1, row)), Guard(Execution(Rows(1, row)))] :
        Array[@connector.FixedComputeIssue]) {
      for
        issue in (
          [
            LocalExecution(Driver(Configuration(cause))),
            LocalExecution(Driver(Execution(Compute(cause)))),
          ] : Array[NativeClientSourceWorkIssue]) {
        guard issue is LocalExecution(execution) else {
          fail("missing local execution")
        }
        let saved = original_values_terminal_failure(Execution(execution)).diagnostic()
        if row is LogicalRows(InputRowLimit) {
          let (code, message) = native_local_compute_row_limit_diagnostic()
          assert_eq(saved, (Some(code), Some(message)))
        } else {
          assert_true(saved.0 is None)
        }
        let actual = original_source_compute_refusal(issue).map(failure => {
          failure.diagnostic()
        })
        assert_eq(
          actual,
          if confirmed {
            Some(
              (
                "ACTQL_E_EXECUTION_LIMIT", "Compute exceeded its row execution limit",
              ),
            )
          } else {
            None
          },
        )
      }
    }
  }
}

///|
test "File and Effect Model item limits preserve the reason without admitting another start" {
  let name = "first-file-model-item-limit"
  let (database, start) = file_effect_test_first_start(name)
  defer database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let observer = open_native_client_run_journal(reopened, 8).unwrap()
  assert_true(
    claim_native_client_retained_work_first_start(observer, start.request(), () => {
      true
    })
    is Err(NeedsOriginalReconciliation),
  )
  let (target, claim, _) = entered_target_read_test(
    "model-item-limit-target-resume",
  )
  defer target.database.close_checked().unwrap()
  let target_resume = claim.effect_work_start().unwrap()
  assert_true(target_resume is ResumedTargetReadValuesStart(_))
  let leaf = model_fixed_compute_issue(@infer.Model(@model.ItemLimit))
  assert_true(leaf is @connector.ModelItemLimit)
  assert_true(
    model_fixed_compute_issue(@infer.InvalidAdvance)
    is @connector.ComputeUnsupported,
  )
  assert_true(
    model_fixed_compute_issue(@infer.Model(@model.Ledger(ForeignOwner)))
    is @connector.ComputeUnsupported,
  )
  assert_true(
    model_fixed_compute_issue(@infer.Model(@model.Ledger(RetentionLimit)))
    is @connector.ModelRetentionLimit,
  )
  assert_true(
    model_fixed_compute_issue(@infer.Model(@model.Ledger(ExecutionLimit)))
    is @connector.ModelExecutionLimit,
  )
  assert_true(
    model_fixed_compute_issue(@infer.Input(@local.Local(Execution(InputSet))))
    is @connector.Execution(InputSet),
  )
  let expected = (
    "ACTQL_E_EXECUTION_LIMIT", "Model input exceeded its item limit",
  )
  let item_limits : Array[@infer.Issue] = [
    Input(@local.Mapping(@execution.ItemLimit)),
    Model(@model.ItemLimit),
  ]
  for issue in item_limits {
    let cause = NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelExecutionUnavailable",
      Model(issue),
    )
    assert_eq(
      file_effect_terminal_failure(cause).unwrap().diagnostic(),
      expected,
    )
  }
  assert_true(
    file_effect_terminal_failure(
      NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelExecutionUnavailable",
        Model(InvalidAdvance),
      ),
    )
    is None,
  )
  let executions : Array[@local.LocalValuesExecutionIssue] = [
    Driver(Configuration(leaf)),
    Driver(Execution(@strategy.Compute(leaf))),
  ]
  for execution in executions {
    let cause = NativeLocalDirectFileEffectIssue::Execution(execution)
    let request_issue : NativeClientSourceWorkIssue = LocalExecution(execution)
    let refusal = original_source_compute_refusal(request_issue).unwrap()
    assert_eq(refusal.diagnostic(), expected)
    assert_eq(request_issue.response_diagnostic(), Some(expected))
    assert_true(request_issue.is_restored_execution_capacity_refusal())
    assert_eq(
      file_effect_terminal_failure(cause).unwrap().diagnostic(),
      expected,
    )
    assert_eq(
      original_values_terminal_failure(Execution(execution)).diagnostic(),
      (Some(expected.0), Some(expected.1)),
    )
  }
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
test "Effect review and saved application preserve the same original memory limit" {
  let cases : Array[
    (@resources.LedgerIssue, @wire_policy.SavedEffectApplicationRefusal, String),
  ] = [
    (ExecutionLimit, EffectApplicationReadExecutionLimit, "execution"),
    (RetentionLimit, EffectApplicationReadRetentionLimit, "retained"),
  ]
  for (limit, saved_refusal, axis) in cases {
    let reads : Array[@arena.InstalledArenaOriginalReadIssue] = [
      Read(Resource(limit)),
      Domain(Accounting(Resource(limit))),
    ]
    for issue in reads {
      let read : @arena.InstalledArenaLocalHostResourcesIssue = Read(issue)
      assert_eq(
        saved_effect_application_read_refusal(read).unwrap().code(),
        saved_refusal.code(),
      )
      let effect = NativeLocalDirectFileEffectIssue::Review(
        Persistence(Original(OriginalResources(read))),
      )
      assert_eq(
        file_effect_terminal_failure(effect).unwrap().diagnostic(),
        (
          "ACTQL_E_EXECUTION_LIMIT",
          "Preparing the Effect exceeded the Run's " + axis + " memory limit",
        ),
      )
    }
    let entries : Array[@arena.InstalledArenaNonModelWorkEntryIssue] = [
      Resource(limit),
      Domain(Accounting(Resource(limit))),
    ]
    for issue in entries {
      assert_eq(original_effect_capacity_limit(Entry(issue)), Some(limit))
      let application : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerApplication(
        Entry(issue),
      )
      let opening : NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerEntry(
        EffectEntry(issue),
      )
      let expected = saved_effect_application_ledger_refusal(limit)
        .unwrap()
        .code()
      assert_eq(
        application.saved_application_refusal().unwrap().code(),
        expected,
      )
      assert_eq(opening.saved_application_refusal().unwrap().code(), expected)
    }
  }
  let inconclusive : Array[NativeLocalAdoptionIssue] = [
    OriginalResources(Read(Read(CleanupPending))),
    OriginalResources(Read(Domain(Accounting(Resource(ForeignOwner))))),
    OriginalResources(Read(Domain(Accounting(Resource(InvalidLimits))))),
    OriginalResourceScopePending,
    TransactionUnknown,
  ]
  for issue in inconclusive {
    assert_true(
      file_effect_terminal_failure(
        NativeLocalDirectFileEffectIssue::Review(Persistence(Original(issue))),
      )
      is None,
    )
  }
}

///|
test "File Effect stores the exact serialization bound refusal and leaves InputSet unclassified" {
  let bounds : Array[(@connector.FixedComputeIssue, String)] = [
    (@connector.SerializationRowLimit, "serialization.row_limit"),
    (@connector.SerializationByteLimit, "serialization.byte_limit"),
  ]
  for (issue, reason) in bounds {
    let cause = NativeLocalDirectFileEffectIssue::Execution(
      Driver(Configuration(issue)),
    )
    assert_eq(
      file_effect_terminal_failure(cause).unwrap().diagnostic(),
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "Run ended before publication: cause=" + reason + ".",
      ),
    )
  }
  let cause = NativeLocalDirectFileEffectIssue::Execution(
    Driver(Configuration(@connector.Execution(@execution.InputSet))),
  )
  assert_true(file_effect_terminal_failure(cause) is None)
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
test "only a refusal from the original Effect commit decision can close the Run as Account denied" {
  let refused = file_effect_terminal_failure(EffectAccountRefused).unwrap()
  assert_eq(
    refused.diagnostic(),
    (@authorization.ACCOUNT_DENIED_CODE, "The Account denied the Effect"),
  )
  let unresolved : Array[Error] = [
    NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied),
    NativeLocalFileEffectModelIssue::Authority(ForeignOriginal),
  ]
  for issue in unresolved {
    assert_true(file_effect_terminal_failure(issue) is None)
  }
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
  let capture_refusal = file_effect_terminal_failure(
    NativeDirectRegisteredApplicationStop::DirectRegisteredCaptureRecordCapacityExceeded,
  ).unwrap()
  assert_eq(
    capture_refusal.diagnostic(),
    (
      "ACTQL_E_UNPUBLISHED_RUN", "Saving the Effect review exceeded the Store capacity.",
    ),
  )
  let unrelated : Array[NativeClientMockModelIssue] = [
    Store(DigestMismatch),
    Store(PrivateCaptureRollback(Database(CapacityExceeded), Busy)),
    Review(Journal(AuthorizationDenied)),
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
test "Effect review records a payload creation refusal only after its release" {
  let refusals : Array[(@filesystem.NativeDirectoryCreationRefusal, String)] = [
    (PermissionDenied, "The Store directory did not permit creation."),
    (ReadOnlyFilesystem, "The filesystem is read-only."),
    (NoSpace, "The filesystem has no free space."),
    (QuotaExceeded, "The filesystem quota was exceeded."),
  ]
  for (cause, diagnostic) in refusals {
    let confirmed = file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Review(
        Persistence(Store(PayloadCreationRefused(cause))),
      ),
    ).unwrap()
    assert_eq(
      confirmed.diagnostic(),
      (
        "ACTQL_E_UNPUBLISHED_RUN",
        "The Store refused to create the Effect review payload. " + diagnostic,
      ),
    )
  }
  let unresolved : Array[@publication_store.NativePublicationStoreIssue] = [
    Filesystem(GenerationMismatch),
    Filesystem(DirectoryCreationRefused(NoSpace)),
    CleanupPending,
    PrivateCaptureRollback(PayloadCreationRefused(NoSpace), Busy),
  ]
  for issue in unresolved {
    assert_true(
      file_effect_terminal_failure(
        NativeLocalDirectFileEffectIssue::Review(Persistence(Store(issue))),
      )
      is None,
    )
  }
}

///|
test "Effect review distinguishes replacement capacity from an unconfirmed rollback" {
  let definite = file_effect_terminal_failure(
    NativeLocalDirectFileEffectIssue::Review(
      Persistence(Review(Journal(CapacityExceeded))),
    ),
  ).unwrap()
  assert_eq(
    definite.diagnostic(),
    (
      "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect review exceeded the Run's capacity.",
    ),
  )
  let unknown : NativeClientRunJournalIssue = JournalStepFailed(
    ScopeStep(@sqlite.Rollback, OriginalResourceScopePending, None),
    Some(CapacityExceeded),
  )
  assert_true(unknown.requires_transaction_reconciliation())
  assert_true(
    file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Review(
        Persistence(Review(Journal(unknown))),
      ),
    )
    is None,
  )
}

///|
test "Direct Effect stop supersedes only the selected Model producer observation" {
  let producer : NativeDirectModelProducerStop = {
    submission_revision: 2L,
    observation: (8L, Some("original observation")),
  }
  assert_true(producer.matches(2L, Some((8L, Some("original observation")))))
  assert_false(producer.matches(3L, Some((8L, Some("original observation")))))
  assert_false(producer.matches(2L, Some((8L, Some("changed observation")))))
  assert_false(producer.matches(2L, None))
}

///|
test "Direct Effect ledger funds Run row measurement before retaining output" {
  let (retained, execution, raw) = direct_effect_ledger_construction_working(
    0, 32, 4,
  ).unwrap()
  assert_eq(retained, 0L)
  assert_true(execution > 0L)
  assert_eq(raw, @resources.managed_text_reference_placement(1L).unwrap())
  let (output, full_execution, _) = direct_effect_ledger_construction_working(
    2048, 32, 4,
  ).unwrap()
  assert_true(output > 0L)
  assert_true(full_execution > execution)
  assert_eq(direct_effect_ledger_construction_working(-1, 32, 4), None)
}

///|
test "Direct Effect ledger only reports acknowledged reservation refusals as capacity" {
  let confirmed = file_effect_terminal_failure(
    NativeDirectRegisteredApplicationStop::DirectRegisteredLedgerReservationRefused,
  ).unwrap()
  assert_eq(
    confirmed.diagnostic(),
    (
      "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect ledger exceeded the Run's capacity.",
    ),
  )
  let uncertain : Array[NativeLocalAdoptionIssue] = [
    Journal(CapacityExceeded),
    Journal(
      JournalStepFailed(
        ScopeStep(@sqlite.Rollback, OriginalResourceScopePending, None),
        Some(CapacityExceeded),
      ),
    ),
    TransactionUnknown,
    OriginalResourceScopePending,
    PublicationBootstrap(Database(CapacityExceeded)),
  ]
  for original in uncertain {
    assert_true(
      file_effect_terminal_failure(
        NativeDirectRegisteredApplicationStop::DirectRegisteredPreparation(
          SavedEffectAnswerAdoption(original),
        ),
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
  let limit : NativeClientSourceWorkIssue = RelationFile(
    Row(Physical(TransferLimit)),
  )
  assert_eq(
    limit.file_read_failure().map(failure => failure.diagnostic()),
    Some(
      (
        "ACTQL_E_EXECUTION_LIMIT", "Declared File read exceeded its transfer_bytes limit",
      ),
    ),
  )
  let uncertain : NativeClientSourceWorkIssue = RelationFile(FileLimit)
  assert_true(uncertain.file_read_failure() is None)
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
test "only confirmed File listing evidence capacity supplies an Effect terminal diagnostic" {
  let confirmed : Array[Error] = [
    NativeLocalFileEffectAcquisitionIssue::Advance(
      Document(ListingLimit(ListingEvidence)),
    ),
    NativeLocalFileEffectAcquisitionIssue::Advance(
      Row(Source(ListingLimit(ListingEvidence))),
    ),
    NativeLocalDirectFileEffectIssue::Evidence(
      Observation(SourceEvidence(Evidence(FileListingEvidenceCapacity))),
    ),
    NativeLocalFileEffectAcquisitionIssue::SiteRefused(FileListingEvidenceLimit),
  ]
  for failure in confirmed {
    assert_eq(
      file_effect_terminal_failure(failure).unwrap().diagnostic(),
      (
        "ACTQL_E_EXECUTION_LIMIT", "The completed File listing evidence exceeded its byte limit",
      ),
    )
  }
  assert_true(
    file_effect_terminal_failure(
      NativeLocalFileEffectAcquisitionIssue::Advance(
        Row(Source(ListingLimitUnresolved(ListingEvidence))),
      ),
    )
    is None,
  )
}

///|
test "Pure and Effect retain the same unresolved Source provider outcome after return" {
  let (target, claim, _) = entered_target_read_test(
    "site-provider-outcome-target-resume",
  )
  defer target.database.close_checked().unwrap()
  let target_resume = claim.effect_work_start().unwrap()
  assert_true(target_resume is ResumedTargetReadValuesStart(_))
  assert_false(source_provider_outcome_unresolved(None))
  for
    (failure, pending) in [
      (HttpAsyncQueryUnresolved, true),
      (HttpStatus(429), false),
      (HttpInvalidResponse, false),
      (AccountDenied, false),
    ] {
    assert_eq(source_provider_outcome_unresolved(Some(failure)), pending)
    let issue = NativeLocalFileEffectAcquisitionIssue::SiteRefused(failure)
    guard file_effect_terminal_failure(issue) is Some(SourceRefused(original)) else {
      fail("missing Source refusal")
    }
    assert_eq(source_provider_outcome_unresolved(Some(original)), pending)
    assert_eq(original.diagnostic(), failure.diagnostic())
  }
}

///|
test "keyed Source content reports a confirmed Store capacity refusal" {
  let failure = keyed_content_persist_failure(Database(CapacityExceeded))
  assert_eq(
    file_effect_terminal_failure(
      NativeLocalFileEffectAcquisitionIssue::SiteRefused(failure),
    )
    .unwrap()
    .diagnostic(),
    (
      "ACTQL_E_EXECUTION_LIMIT", "Saving the captured Source content exceeded the Store capacity",
    ),
  )
  let unresolved : Array[@publication_store.NativePublicationStoreIssue] = [
    DigestMismatch,
    CleanupPending,
    Database(Busy),
    PrivateCaptureRollback(Database(CapacityExceeded), Busy),
  ]
  for issue in unresolved {
    assert_true(keyed_content_persist_failure(issue) is SourceUnavailable)
  }
}

///|
test "Effect dependency preparation retains its report without changing terminal eligibility" {
  let issue : @local.ClientInstalledManagedRunIssue = Ledger(RetentionLimit)
  let failure = NativeLocalEffectPreviewIssue::DependencyInventoryPreparation(
    issue,
  )
  assert_true(file_effect_terminal_failure(failure) is None)
  assert_eq(
    native_local_effect_dependency_inventory_detail(issue),
    "LocalOriginalEffectDependencyInventoryUnavailable:Managed(Ledger(resource.retention_limit))",
  )
  assert_eq(
    native_local_effect_dependency_inventory_detail(
      DependencyInventory(UnusedDependency),
    ),
    "LocalOriginalEffectDependencyInventoryUnavailable:Managed(DependencyInventory(UnusedDependency))",
  )
}

///|
test "Model Effect preparation distinguishes confirmed capacity refusals from unobserved Store writes" {
  let reservation : Array[(Error, String)] = [
    (
      NativeLocalDirectFileEffectIssue::Evidence(
        Installed(Preparation(Resource(RetentionLimit))),
      ),
      "Preparing the Effect exceeded the Run's retained memory limit",
    ),
    (
      NativeLocalDirectFileEffectIssue::Evidence(
        Installed(Preparation(Resource(ExecutionLimit))),
      ),
      "Preparing the Effect exceeded the Run's execution memory limit",
    ),
  ]
  for (failure, message) in reservation {
    assert_eq(
      file_effect_terminal_failure(failure).unwrap().diagnostic(),
      ("ACTQL_E_EXECUTION_LIMIT", message),
    )
  }
  for
    issue in [
      @publication_store.NativePublicationStoreIssue::CleanupPending,
      Database(Busy),
      PrivateCaptureRollback(Database(CapacityExceeded), Busy),
    ] {
    assert_true(
      file_effect_terminal_failure(
        NativeLocalDirectFileEffectIssue::Review(Persistence(Store(issue))),
      )
      is None,
    )
  }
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
  guard native_local_file_generation(root, name) is Err(failure) else {
    fail("a missing CSV has no generation")
  }
  let issue = site_read_work_issue(Some(failure))
  assert_true(issue is RelationFile(Filesystem(Read(_))))
  assert_eq(
    failure.diagnostic(),
    ("ACTQL_E_SOURCE_READ_UNAVAILABLE", native_local_file_filesystem_refusal()),
  )
  root.create_directory(name).unwrap() |> ignore
  guard native_local_file_generation(root, name)
    is Err(FileFilesystem(GenerationMismatch) as changed) else {
    fail("a directory cannot replace the original File")
  }
  for original_failure in [failure, changed] {
    let terminal = file_effect_terminal_failure(
      NativeLocalFileEffectAcquisitionIssue::SiteRefused(original_failure),
    ).unwrap()
    assert_eq(terminal.diagnostic(), failure.diagnostic())
    assert_eq(
      site_read_work_issue(Some(original_failure))
      .file_read_failure()
      .unwrap()
      .diagnostic(),
      terminal.diagnostic(),
    )
  }
  assert_true(
    native_local_file_generation(root, "../private-data.csv")
    is Err(SourceUnavailable),
  )
  assert_true(site_read_work_issue(Some(AccountDenied)) is Configuration)
  assert_true(original.close())
  assert_true(root.require_current_original_read() is Err(_))
}

///|
test "original Source response refusal gives the command the saved diagnostic" {
  let responses : Array[(NativeLocalSourceReadFailure, String, String)] = [
    (
      CsvResponse(DuplicateLocalCsvKey),
      "ACTQL_E_SOURCE_INVALID_RESPONSE",
      "The CSV response did not match its declaration (DuplicateLocalCsvKey)",
    ),
    (
      CsvResponse(InvalidLocalCsvInt64),
      "ACTQL_E_SOURCE_INVALID_RESPONSE",
      "The CSV response did not match its declaration (InvalidLocalCsvInt64)",
    ),
    (
      HttpCursorRepeated,
      "ACTQL_E_SOURCE_INVALID_RESPONSE",
      "The Source provider repeated a cursor",
    ),
    (
      HttpDuplicateKey,
      "ACTQL_E_SOURCE_INVALID_RESPONSE",
      "The Source provider returned a duplicate key",
    ),
    (
      HttpInvalidResponse,
      "ACTQL_E_SOURCE_INVALID_RESPONSE",
      "The Source response did not match its declaration",
    ),
    (
      HttpStatus(429),
      "ACTQL_E_SOURCE_HTTP_REJECTED",
      "The Source provider rejected the request with HTTP 429",
    ),
    (
      HttpRequestLimit,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its request limit",
    ),
    (
      HttpPageLimit,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its page limit",
    ),
    (
      HttpDurationLimit,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its duration limit",
    ),
    (
      HttpResponseLimit,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its response capacity",
    ),
    (
      HttpCredentialDenied,
      "ACTQL_E_SOURCE_CREDENTIAL_DENIED",
      "The Source read credential was refused",
    ),
    (
      HttpProviderQuotaExhausted,
      "ACTQL_E_UNPUBLISHED_RUN",
      "The Source provider's request quota is exhausted",
    ),
  ]
  for (failure, code, message) in responses {
    assert_eq(failure.diagnostic(), (code, message))
    assert_eq(
      site_read_work_issue(Some(failure)).response_diagnostic(),
      Some((code, message)),
    )
  }
  let other_site_failures : Array[NativeLocalSourceReadFailure] = [
    AccountDenied,
    DelegationUnavailable,
    HttpIdentityMismatch,
    HttpAsyncQueryUnresolved,
    SourceUnavailable,
  ]
  assert_true(site_read_work_issue(None) is Configuration)
  for failure in other_site_failures {
    assert_true(site_read_work_issue(Some(failure)) is Configuration)
    assert_eq(
      NativeClientSourceWorkIssue::SiteReadFailure(failure).response_diagnostic(),
      Some(failure.diagnostic()),
    )
  }
  assert_eq(
    NativeClientSourceWorkIssue::Configuration.response_diagnostic(),
    None,
  )
  let row_message = "Source read exceeded its row limit"
  assert_eq(
    NativeClientSourceWorkIssue::SiteReadFailure(RowLimit(row_message)).response_diagnostic(),
    Some(("ACTQL_E_SOURCE_ROW_LIMIT", row_message)),
  )
  let failure = NativeLocalSourceReadFailure::HttpDurationLimit
  let (code, message) = failure.diagnostic()
  assert_eq(
    NativeClientSourceWorkIssue::SiteReadFailure(failure).response_diagnostic(),
    Some(("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its duration limit")),
  )
  let run_id = "original-source-duration-refusal"
  check_saved_work_diagnostic(run_id, Some((code, message))) |> ignore
}

///|
test "the saved Run supplies the original selected Local Compute reason" {
  let issue : NativeClientSourceWorkIssue = LocalExecution(
    Driver(Configuration(ComputeUnsupported)),
  )
  // The bounded Source diagnostic catalogue does not give this cause
  // terminal eligibility. Its original Local driver already owns the reason.
  assert_true(original_source_compute_refusal(issue) is None)
  let (code, detail) = confirmed_values_work_diagnostic(
    Execution(Driver(Configuration(ComputeUnsupported))),
  ).diagnostic()
  assert_true(code is None)
  assert_eq(detail, Some("compute.unsupported"))
  let saved = check_saved_work_diagnostic(
    "selected-local-compute-refused",
    Some((@publication.unpublished_run_diagnostic().0, detail.unwrap())),
  )
  let stopped = NativeStoppedRun::ReturnedUnpublished(saved)
  assert_eq(stopped.returned_unpublished().unwrap().wire(), saved.wire())
}

///|
test "the returned Model dispatch refusal supplies the original failed Run reply" {
  for
    (reason, name) in [
      (@local.AuthorizationRefused, "original-model-authorization-refusal"),
      (@local.CredentialUnavailable, "original-model-credential-refusal"),
    ] {
    let (code, message) = original_values_terminal_failure(
      Execution(ModelDispatchRefused(reason)),
    ).diagnostic()
    let saved = check_saved_work_diagnostic(
      name,
      Some((code.unwrap(), message.unwrap())),
    )
    let stopped = NativeStoppedRun::ReturnedUnpublished(saved)
    assert_eq(stopped.returned_unpublished().unwrap().wire(), saved.wire())
    assert_eq(
      native_model_resume_observation(None, Some(stopped)),
      Some((saved.wire(), false)),
    )
    let original = saved.owner_observation().unwrap()
    let unconfirmed = NativeStoppedRun::ReturnedUnpublished({
      ..saved,
      owner_observation: Some({ ..original, physical_stop_confirmed: false, }),
    })
    assert_true(unconfirmed.returned_unpublished() is None)
    assert_eq(native_model_resume_observation(None, Some(unconfirmed)), None)
  }
}

///|
fn check_saved_work_diagnostic(
  run_id : String,
  diagnostic : (String, String)?,
) -> NativeClientSavedRunState raise {
  let (database, journal, request, _, compiled, _, reference) = run_observation_reuse_fixture(
    run_id,
  )
  defer database.close_checked().unwrap()
  journal.operation_active = false
  journal.invalidate_operation_record()
  let operations = standalone_journal_access(database)
  journal
  .bind_publication(request, "source-duration-output", () => true, operations)
  .unwrap()
  claim_native_client_retained_work_first_start(journal, request, () => true).unwrap()
  |> ignore
  let reads = Some(operations.reads)
  let key = @host.client_request_scope_cid(request)
  let candidate = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-11-23T00:00:00.000Z",
    @host.client_compiled_run_result_names(compiled),
    true,
    false,
    65536,
    8192,
    64,
    observed_terminal_outcome=Some(Failed),
    failure_code=diagnostic.map(pair => pair.0),
    failure_message=diagnostic.map(pair => pair.1),
  ).unwrap()
  let saved = journal
    .transaction_with_reads(
      () => {
        let (original, run) = journal
          .saved_run_state_locked(reference, request, reads~)
          .unwrap()
        journal.retain_run_state_locked(
          original,
          run,
          candidate,
          None,
          () => true,
          operations~,
          control=run.work_control(true),
          returned_source_credentials=[],
        )
      },
      reads~,
    )
    .unwrap()
  let persisted = database.read("client_runs", key).unwrap()
  let recovered = journal
    .transaction_with_reads(
      () => {
        let (original, run) = journal
          .saved_run_state_locked(reference, request, reads~)
          .unwrap()
        test_restore_native_saved_run_state(original, run, operations.reads)
      },
      reads~,
    )
    .unwrap()
    .unwrap()
  assert_eq(recovered.wire(), saved.wire())
  assert_true(recovered.is_unpublished_terminal())
  assert_eq(recovered.control_revision(), saved.control_revision())
  let (code, message) = diagnostic.unwrap_or(
    @publication.unpublished_run_diagnostic(),
  )
  let expected_diagnostic : Json = { "code": code, "message": message }
  assert_false(database.transaction_fenced())
  guard @json.parse(recovered.wire()) is Object(body) else {
    fail("expected the original saved Run")
  }
  assert_eq(body.get("run_id"), Some(Json(run_id)))
  assert_eq(body.get("status"), Some(Json("failed")))
  assert_eq(body.get("result_available"), Some(Json(false)))
  guard body.get("control") is Some(Object(control)) else {
    fail("expected the original saved control")
  }
  assert_eq(control.get("physical_stop"), Some(Json("confirmed")))
  assert_eq(body.get("terminal_error"), Some(expected_diagnostic))
  assert_false(journal.claim_physical_start(request, true).unwrap())
  let unchanged = database.read("client_runs", key).unwrap()
  assert_eq(unchanged.body, persisted.body)
  assert_eq(unchanged.revision, persisted.revision)
  saved
}

///|
test "expired Source delegation is saved only for a confirmed pre-acquisition refusal" {
  let unavailable = NativeClientSourceWorkIssue::OriginalOperation(
    SourceDelegationUnavailable,
  )
  let failure = before_effect_source_acquisition(unavailable)
  assert_true(
    failure
    is NativeLocalDirectFileEffectIssue::Authority(
      SiteReadFailure(DelegationUnavailable),
    ),
  )
  let stopped = file_effect_terminal_failure(failure).unwrap()
  assert_true(stopped is SourceRefused(DelegationUnavailable))
  assert_eq(
    stopped.diagnostic(),
    (
      @authorization.DELEGATION_UNAVAILABLE_CODE,
      "Source read delegation is unavailable",
    ),
  )
  assert_true(
    file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Authority(unavailable),
    )
    is None,
  )
  let saved = check_saved_work_diagnostic(
    "expired-unconsumed-source-approval",
    Some(stopped.diagnostic()),
  )
  assert_true(saved.is_unpublished_terminal())
  assert_true(
    NativeStoppedRun::ReturnedUnpublished(saved).returned_unpublished()
    is Some(_),
  )
}

///|
test "only explicit pre-acquisition Source denial supplies an Account terminal cause" {
  let refusal = before_effect_source_acquisition(
    OriginalOperation(SourceAccountDenied),
  )
  assert_true(
    refusal
    is NativeLocalDirectFileEffectIssue::Authority(
      SiteReadFailure(AccountDenied),
    ),
  )
  let terminal = file_effect_terminal_failure(refusal)
  assert_true(terminal is Some(SourceRefused(AccountDenied)))
  assert_eq(
    terminal.unwrap().diagnostic(),
    (@authorization.ACCOUNT_DENIED_CODE, "The Account denied the Source read"),
  )
  assert_true(
    file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Authority(
        OriginalOperation(SourceAccountDenied),
      ),
    )
    is None,
  )
}

///|
test "registered Source and Effect keep the same confirmed acquisition diagnostic" {
  let cases : Array[(@resident.ResidentSourceComputeIssue, String)] = [
    (Acquisition(Database(Query("private"))), "ACTQL_E_SOURCE_READ_UNAVAILABLE"),
    (
      Acquisition(Database(DatabaseOpen("private"))),
      "ACTQL_E_SOURCE_READ_UNAVAILABLE",
    ),
    (
      CooperativeAcquisition(
        Read({ primary: Runtime(Query("private")), rollback: None, }),
      ),
      "ACTQL_E_SOURCE_READ_UNAVAILABLE",
    ),
    (
      Execution({ primary: Runtime(Query("private")), rollback: None, }),
      "ACTQL_E_SOURCE_READ_UNAVAILABLE",
    ),
    (
      CooperativeAcquisition(TransportFailure(Observed(Some("Rows")))),
      "ACTQL_E_SOURCE_ROW_LIMIT",
    ),
  ]
  for (cause, expected) in cases {
    let failure = NativeLocalFileEffectAcquisitionIssue::CatalogRefused(cause)
    let diagnostic = file_effect_terminal_failure(failure).unwrap().diagnostic()
    assert_eq(diagnostic.0, expected)
    assert_false(diagnostic.1.contains("private"))
    assert_eq(
      NativeClientSourceWorkIssue::Work(cause).response_diagnostic(),
      Some(diagnostic),
    )
  }
  let pending : Array[@resident.ResidentSourceComputeIssue] = [
    CooperativeAcquisition(
      Read({ primary: Runtime(Query("private")), rollback: Some(Closed), }),
    ),
    CooperativeAcquisition(ReturnPending),
    CooperativeAcquisition(SourceNotCurrent),
    CooperativeAcquisition(TransportFailure(ReplyUnavailable)),
    Execution({ primary: Runtime(Query("private")), rollback: Some(Closed), }),
    Unavailable,
  ]
  for cause in pending {
    assert_true(
      file_effect_terminal_failure(
        NativeLocalFileEffectAcquisitionIssue::CatalogRefused(cause),
      )
      is None,
    )
    assert_true(
      NativeClientSourceWorkIssue::Work(cause).response_diagnostic() is None,
    )
  }
}

///|
test "File residual reports only confirmed compute limits after returning its reader" {
  for
    issue in (
      [
        Residual(Guard(Measurement(InputValues, 0, 0, OutputLimit))),
        Residual(Guard(MeasurementWork)),
        Residual(Guard(ValueBytes(Output, 0, 0))),
        Residual(Execution(Rows(0, RowLimit))),
        Residual(Execution(Rows(0, LogicalRows(InputRowLimit)))),
        Residual(Guard(Execution(Rows(0, LogicalRows(InputRowLimit))))),
        Residual(Guard(Execution(Rows(0, RowLimit)))),
        Residual(ControlWorkLimit),
      ] : Array[@rows.RowHostIssue]) {
    let failure = native_file_row_failure(issue)
    let diagnostic = failure.diagnostic()
    assert_eq(diagnostic.0, "ACTQL_E_EXECUTION_LIMIT")
    assert_eq(
      site_read_work_issue(Some(failure)).response_diagnostic(),
      Some(diagnostic),
    )
  }
  for
    issue in (
      [
        Residual(InputUnavailable),
        Residual(ComputeAuthorizationDenied),
        Residual(Guard(ForeignInput)),
        Residual(Guard(Measurement(InputValues, 0, 0, InvalidUnicode))),
        InvalidState,
      ] : Array[@rows.RowHostIssue]) {
    assert_true(
      site_read_work_issue(Some(native_file_row_failure(issue)))
      is Configuration,
    )
  }
}

///|
test "binding and Local residual refusals are not physical Source read failures" {
  let causes : Array[@resident.ResidentSourceComputeIssue] = [
    Acquisition(ForeignSource),
    Acquisition(InvalidConfiguration),
    Acquisition(Database(InvalidLimits)),
    Acquisition(AcquisitionHost(InvalidState)),
    CooperativeAcquisition(Binding(ForeignSource)),
    CooperativeAcquisition(Binding(InvalidConfiguration)),
    CooperativeAcquisition(
      Read({ primary: Host(InvalidState), rollback: None, }),
    ),
    CooperativeAcquisition(Transport),
    CooperativeAcquisition(TransportFailure(Observed(None))),
    CooperativeAcquisition(TransportFailure(Observed(Some("ReceiptRefused")))),
    CooperativeAcquisition(Capture),
    BroadAcquisition(InvalidState),
    BroadResidualExecution(Local(InvalidLimits)),
    BroadResidualExecution(Local(Execution(InputSet))),
  ]
  for cause in causes {
    assert_true(
      NativeClientSourceWorkIssue::Work(cause).response_diagnostic() is None,
    )
    assert_true(
      file_effect_terminal_failure(
        NativeLocalFileEffectAcquisitionIssue::CatalogRefused(cause),
      )
      is None,
    )
  }
}

///|
test "Whole and registered acquisition agree on declined transport and confirmed read refusals" {
  let cases : Array[(@resident.ResidentSourceComputeIssue, String?)] = [
    (Capacity(ExecutionLimit), Some("ACTQL_E_EXECUTION_LIMIT")),
    (Capacity(TransferLimit), Some("ACTQL_E_EXECUTION_LIMIT")),
    (CooperativeAcquisition(Transport), None),
    (
      CooperativeAcquisition(TransportFailure(Observed(Some("ReceiptRefused")))),
      None,
    ),
    (
      CooperativeAcquisition(TransportFailure(Observed(Some("Rows")))),
      Some("ACTQL_E_SOURCE_ROW_LIMIT"),
    ),
    (
      CooperativeAcquisition(OrderedInputRejected),
      Some("ACTQL_E_SOURCE_READ_UNAVAILABLE"),
    ),
    (
      CooperativeAcquisition(
        Read({ primary: Runtime(Query("private")), rollback: None, }),
      ),
      Some("ACTQL_E_SOURCE_READ_UNAVAILABLE"),
    ),
  ]
  for index, entry in cases {
    let (cause, code) = entry
    let whole = registered_acquisition_refusal(cause)
    let saved = whole.map(issue => issue.diagnostic())
    assert_eq(saved.map(pair => pair.0), code)
    assert_eq(site_read_work_issue(whole).response_diagnostic(), saved)
    assert_eq(
      NativeClientSourceWorkIssue::Work(cause).response_diagnostic(),
      saved,
    )
    check_saved_work_diagnostic(
      "original-whole-refusal-" + index.to_string(),
      saved,
    )
    |> ignore
  }
}

///|
test "Effect and Source-only Work retain the same determined input row limit" {
  for
    row in (
      [
        LogicalRows(InputRowLimit),
        LogicalRows(InvalidLogicalLimits),
        OwnerMismatch,
      ] : Array[@execution.RowIssue]) {
    let issue : @local.LocalValuesExecutionIssue = Driver(
      Configuration(Execution(Rows(0, row))),
    )
    let source = original_source_compute_refusal(LocalExecution(issue))
    let effect = file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Execution(issue),
    )
    assert_eq(
      source.map(value => value.diagnostic()),
      effect.map(value => value.diagnostic()),
    )
    assert_eq(
      source is Some(ComputeRowLimit),
      row is LogicalRows(InputRowLimit),
    )
    if source is Some(refusal) {
      check_saved_work_diagnostic(
        "compute-input-row-limit",
        Some(refusal.diagnostic()),
      )
      |> ignore
    }
  }
}

///|
test "Model resume uses one confirmed capacity refusal across source preparation" {
  let execution : Array[NativeRecoveredWholeModelFileIssue] = [
    RecoveredFileModel(RecoveredModelScopes(Ledger(ExecutionLimit))),
    RecoveredFileCapture(Physical(ExecutionLimit)),
    RecoveredFilePreparation(DeclarationRow(Physical(ExecutionLimit))),
    RecoveredFilePreparation(SelectionRow(Physical(ExecutionLimit))),
  ]
  let whole = NativeRecoveredWholeModelFileIssue::RecoveredFilePreparation(
    ResidentInstallationCapacity(RetentionLimit),
  )
  for issue in execution {
    assert_true(
      recovered_model_capacity_refusal(issue)
      is Some(FileReadLimit(ExecutionLimit)),
    )
  }
  assert_true(
    recovered_model_capacity_refusal(whole)
    is Some(FileReadLimit(RetentionLimit)),
  )
  for
    deferred in [
      NativeRecoveredWholeModelFileIssue::RecoveredFileSelection,
      RecoveredFilePreparation(MissingQueryContracts),
      RecoveredFilePreparation(SelectionRow(Physical(ResourceParked))),
      RecoveredFilePreparation(ResidentInstallationCapacity(ResourceParked)),
      RecoveredFileModel(RecoveredModelScopes(ForeignOriginal)),
      RecoveredFileModel(RecoveredModelScopes(CleanupPending)),
    ] {
    assert_true(recovered_model_capacity_refusal(deferred) is None)
  }
}

///|
test "Model evidence refusal cannot establish a returned stop from a lost owner" {
  assert_false(returned_model_observation_refusal(Model(Model(OutputIdentity))))
  assert_false(
    returned_model_observation_refusal(Model(Model(Ledger(ForeignOwner)))),
  )
  assert_false(
    returned_model_observation_refusal(
      Model(Model(Authorization(Authorization(@authorization.Denied)))),
    ),
  )
  assert_false(returned_model_observation_refusal(Model(Model(UnknownCalls))))
  assert_false(returned_model_observation_refusal(Model(Model(Cancelled))))
  assert_false(returned_model_observation_refusal(Model(Model(Deadline))))
  assert_false(
    returned_model_observation_refusal(Model(Model(CallEntryRefused))),
  )
  assert_false(returned_model_observation_refusal(Original(TransactionUnknown)))
  assert_true(
    returned_model_observation_refusal(Model(Model(Ledger(ExecutionLimit)))),
  )
}

///|
test "initial and resumed replies retain only acknowledged unpublished observations" {
  let stored = check_saved_work_diagnostic(
    "returned-effect-failure-reply",
    Some(
      ("ACTQL_E_EXECUTION_LIMIT", "The Source exceeded its original row limit"),
    ),
  )
  let acknowledged = NativeStoppedRun::ReturnedUnpublished(stored)
  assert_true(
    acknowledged.returned_unpublished() is Some(original) &&
    original.wire() == stored.wire(),
  )
  assert_eq(
    native_model_resume_observation(None, Some(acknowledged)),
    Some((stored.wire(), false)),
  )
  let observation = stored.owner_observation().unwrap()
  let pending = NativeStoppedRun::ReturnedUnpublished({
    ..stored,
    owner_observation: Some({ ..observation, physical_stop_confirmed: false, }),
  })
  assert_true(pending.returned_unpublished() is None)
  assert_eq(native_model_resume_observation(None, Some(pending)), None)
  assert_true(
    NativeStoppedRun::WaitingRun(stored.wire()).returned_unpublished() is None,
  )
  let run_id = "returned-effect-failure-reply"
  let candidate = @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    "2026-11-23T00:00:00.000Z",
    ["answer"],
    true,
    false,
    65536,
    8192,
    64,
    execution_unknown=true,
  ).unwrap()
  for returned in [false, true] {
    let state = @publication.prepare_run_state_observation(
      candidate,
      run_id,
      0L,
      65536,
      8192,
      64,
      control=Some({
        revision: 5,
        cancellation_requested: false,
        physically_unstarted: false,
        pre_dispatch_failure_confirmed: false,
        physical_close_confirmed: returned,
      }),
    ).unwrap()
    let evidence = state.owner_observation(5L)
    assert_true(evidence.status is NeedsReconciliation)
    let wire = state.wire(5L).unwrap()
    let stopped = NativeStoppedRun::ReturnedUnpublished({
      ..stored,
      state_wire: wire,
      control_revision: 5L,
      owner_observation: Some(evidence),
    })
    assert_eq(
      native_model_resume_observation(None, Some(stopped)),
      if returned {
        Some((wire, false))
      } else {
        None
      },
    )
  }
}
