///|
/// Preserve the original failure family. Only typed row and byte executor
/// refusals select the public execution-limit diagnostic.
fn local_values_command_diagnostic(
  issue : @local_host.NativeClientValuesWorkIssue,
) -> Unit {
  match issue {
    Execution(Driver(driver)) if @local_host.native_local_driver_row_limit(
        driver,
      ) => command_preparation_diagnostic.val = RuntimeRowExecutionLimit
    Execution(Driver(original)) =>
      if @local_driver.local_managed_failure_budget(original)
        is Some(Memory(_, ..)) {
        command_preparation_diagnostic.val = RuntimeExecutionByteLimit
      }
    _ => ()
  }
}

///|
// Keep the original failure and its submission correlation; only its typed
// resource refusal may contribute a budget explanation.
fn local_values_capacity_message(
  message : String,
  issue : @local_host.NativeClientValuesWorkIssue,
) -> String {
  match issue {
    Execution(Driver(original)) =>
      local_driver_capacity_message(message, original)
    OriginalOperation(Some(original), _) =>
      local_values_capacity_message(message, original)
    _ => message
  }
}

///|
fn local_driver_capacity_message(
  message : String,
  issue : @local_driver.LocalDispatchIssue,
) -> String {
  match @local_driver.local_managed_failure_budget(issue) {
    Some(Memory(dimension, requested~, remaining~, limit~)) =>
      local_byte_limit_message(
        message,
        dimension.diagnostic_name(),
        requested,
        remaining,
        limit,
      )
    _ => message
  }
}

///|
// Existing failed Work variants only. Keep the actual failed occurrence and
// its cleanup with the caller; counters carry no document, identity or handle.
fn local_values_failure_tags(
  issue : @local_host.NativeClientValuesWorkIssue,
  emit : (Int32, Int64) -> Unit,
) -> Unit {
  emit(10, 9L)
  let family = match issue {
    AuthorizationDenied | SourceAccountDenied => 1L
    SourceDelegationUnavailable => 10L
    UnsupportedProfile => 2L
    Configuration => 3L
    Journal(original) => {
      emit(
        12,
        match original {
          CapacityExceeded => 1L
          CustodyLost => 2L
          ForeignRun => 3L
          failure if failure.requires_transaction_reconciliation() => 4L
          Physical(cause) => {
            emit(15, local_submission_sql_tag(cause))
            5L
          }
          _ => 99L
        },
      )
      4L
    }
    Start(ModelContent(original)) => {
      emit(
        12,
        match original {
          TerminalContentCurrent => 1L
          TerminalContentOriginal => 2L
          TerminalContentWorkLimit => 3L
          TerminalContentCapacity => 4L
          TerminalContentEvidence(_) => 5L
          TerminalContentStore(cause) => {
            emit(13, local_publication_store_tag(cause, emit))
            6L
          }
          TerminalContentReference(_) => 7L
          TerminalContentGeneration(_) => 8L
          _ => 99L
        },
      )
      11L
    }
    Start(InstalledRun(Resource(Resource(original)))) => {
      emit(12, local_submission_ledger_tag(original))
      12L
    }
    Start(InstalledRun(Resource(_))) => 13L
    Start(OriginalRunNotCurrent) => 14L
    Start(FileWorkControlQuote) => 15L
    Start(_) => 5L
    Normalization(original) => {
      emit(
        12,
        match original {
          Inventory(_) => 1L
          ForeignPreparation => 2L
          ForeignCatalog => 3L
          SubstitutedJournal => 4L
          Evidence(_) => 5L
          CommonInventory(cause) => {
            let leaf = match cause {
              InvalidLimits => 1L
              BudgetExceeded => 2L
              ForeignOriginal => 3L
              CompletionObserved => 4L
              UnsupportedRequirement => 5L
            }
            100L + leaf
          }
        },
      )
      6L
    }
    Execution(original) => {
      emit(
        12,
        match original {
          ModelApprovalPending(_) => 9L
          ModelActivationRefused => 10L
          ModelDispatchRefused(_) => 12L
          InvalidLimits => 1L
          Fenced => 2L
          UnsupportedGraph => 3L
          MissingLocalModule => 4L
          Driver(_) => 5L
          Compute(_) => 11L
          Estimate(_) => 6L
          FinalizationLimit => 7L
          MissingOutput => 8L
        },
      )
      7L
    }
    Export(original) => {
      emit(
        12,
        match original {
          MissingOutput => 1L
          UnknownResult => 2L
          Bridge(_) => 3L
          Transformation(_) => 4L
          Preparation(_) => 5L
          Selection(_) => 6L
          Compute(_) => 7L
          Export(cause) => {
            if cause is @run_host.Output(original) {
              emit(13, local_completed_export_issue_tag(original))
            }
            100L + local_publication_export_tag(cause)
          }
        },
      )
      8L
    }
    OriginalOperation(_, original) => {
      emit(
        12,
        match original {
          StoreOperationUnavailable => 1L
          StoreOperationForeignOriginal => 2L
          StoreOperationCapture(_) => 3L
          StoreOperationResources(_) => 4L
          StoreOperationExecution(_) => 5L
          StoreOperationSqlite(cause) => {
            emit(15, local_submission_sql_tag(cause))
            6L
          }
        },
      )
      9L
    }
  }
  emit(11, 7000L + family)
}

///|
/// Observe a failed Model evidence issuer after Work finished. The existing
/// Native timings expose only closed numeric categories.
fn local_model_observation_failure_tags(
  issue : @local_host.NativeClientMockModelIssue,
  emit : (Int32, Int64) -> Unit,
) -> Unit {
  emit(10, 12L)
  emit(
    11,
    match issue {
      ForeignOriginal => 1L
      NotOpened => 2L
      Encoding => 3L
      Model(original) => {
        emit(
          12,
          match original {
            Model(_) => 1L
            InvalidAdvance => 2L
            Input(_) => 3L
            Capacity(_) => 4L
            IdentityExport(_) => 5L
            CallScope(_) => 6L
            OriginalCapacity(_) => 7L
          },
        )
        4L
      }
      _ => 99L
    },
  )
}
