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
        terminal,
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
test "Resident publication keeps an unconfirmed write or commit out of terminal cleanup" {
  let failed = (cleanup : @publication_store.NativePublicationStoreIssue) => {
    let output : @native_publication.NativePublicationOutputIssue = StoreCleanup(
      Filesystem(Write("injected write")),
      cleanup,
    )
    let issue : NativeLocalValuesExecutionPublicationIssue = SourceSave(
      Prepare(Publication(Publication(Prepare(Output(1, output))))),
    )
    resident_publication_pending_write_result(issue)
  }
  assert_eq(failed(Filesystem(Cleanup("return refused"))), Some(1))
  assert_eq(failed(Filesystem(GenerationMismatch)), None)
  assert_eq(
    resident_publication_pending_write_result(Commit(CommitFenceUnavailable)),
    None,
  )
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
