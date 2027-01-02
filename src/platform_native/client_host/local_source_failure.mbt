///|
/// Provider diagnostics admitted for a public Source terminal.
pub enum NativeLocalSourceReadFailure {
  RowLimit(String)
  FileFilesystem(@filesystem.NativeFilesystemIssue)
  FileResponse(@row_file.NativeRelationFileIssue)
  FileCapacity(@resources.PublicationByteRefusal)
  ResidualCapacity(@resources.PublicationByteRefusal)
  FileReadLimit(@resources.LedgerIssue)
  CsvResponse(@rows.LocalCsvPageIssue)
  HttpStatus(Int32)
  HttpRequestLimit
  HttpDurationLimit
  HttpProviderQuotaExhausted
  HttpPageLimit
  HttpResponseLimit
  HttpCursorRepeated
  HttpDuplicateKey
  HttpInvalidResponse
  HttpAsyncQueryUnresolved
  HttpIdentityMismatch
  HttpCredentialDenied
  SourceUnavailable
  RegisteredReadRefused
  HttpRetryWaitFailed
  ComputeRowLimit
  ComputeSigned64SumOutOfRange
  ComputeCapacity(String)
  ComputeSearchLimit(String)
  DelegationUnavailable
  AccountDenied
  ComputeUnsupported
  ModelUnitInvocation(@host.ClientEffectLocalInvocationIssue)
  ProjectDecodePageRequired(String)
  FileListingEvidenceLimit
  FileContentStoreCapacity
  ModelItemLimit
}

///|
// Only determined binding failures can be saved as an unsent refusal. A
// stale owner, revoked Source or failed reservation needs its own stop proof.
fn model_unit_invocation_refusal(
  issue : @host.ClientEffectLocalInvocationIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    MissingUnit
    | NotSourceFree
    | MissingCapturedInput
    | IncompleteResultImports
    | ForeignResultImport => Some(ModelUnitInvocation(issue))
    ForeignCapturedInput | ForeignSourceObservation | Encoding => None
  }
}

///|
// Closing the local Read is not proof that a possibly accepted job stopped.
fn source_provider_outcome_unresolved(
  failure : NativeLocalSourceReadFailure?,
) -> Bool {
  failure is Some(HttpAsyncQueryUnresolved)
}

///|
pub fn native_local_file_filesystem_refusal() -> String {
  "LocalOriginalSourceWorkUnavailable:source-filesystem"
}

///|
fn NativeClientSourceWorkIssue::file_read_failure(
  self : Self,
) -> NativeLocalSourceReadFailure? {
  match self {
    RelationFile(Filesystem(issue)) => Some(FileFilesystem(issue))
    RelationFile(
      Row(ResidualCapacity(refusal))
      | ManagedRead(Acquisition(ResidualCapacity(refusal))),
    ) => Some(ResidualCapacity(refusal))
    RelationFile(Row(PhysicalCapacity(refusal))) => Some(FileCapacity(refusal))
    RelationFile(
      Row(Physical(TransferLimit | RetentionLimit | ExecutionLimit as issue))
      | ManagedRead(
        Acquisition(
          Physical(TransferLimit | RetentionLimit | ExecutionLimit as issue),
        ),
      ),
    ) => Some(FileReadLimit(issue))
    _ => None
  }
}

///|
// A Site returns the typed physical refusal with the original close loan.
// Preserve that cause for the command as well as the saved Run.
fn site_read_work_issue(
  failure : NativeLocalSourceReadFailure?,
) -> NativeClientSourceWorkIssue {
  match failure {
    Some(FileFilesystem(issue)) => RelationFile(Filesystem(issue))
    Some(FileResponse(issue)) => RelationFile(issue)
    // Missing or untrusted evidence and Account refusals retain their
    // existing command classification.
    None
    | Some(
      AccountDenied
      | DelegationUnavailable
      | HttpIdentityMismatch
      | SourceUnavailable,
    ) => Configuration
    Some(_) if source_provider_outcome_unresolved(failure) => Configuration
    Some(issue) => SiteReadFailure(issue)
  }
}

///|
// Acquisition also covers binding, receipt construction and Local residuals.
// Only a database refusal or an observed physical row limit proves a read
// failure. A transport error alone may precede the first database operation.
fn registered_acquisition_refusal(
  cause : @resident.ResidentSourceComputeIssue,
) -> NativeLocalSourceReadFailure? {
  match cause {
    Capacity(TransferLimit | RetentionLimit | ExecutionLimit as limit) =>
      Some(FileReadLimit(limit))
    ResidualCapacity(refusal) => Some(ResidualCapacity(refusal))
    Acquisition(Database(DatabaseOpen(_) | Query(_)))
    | CooperativeAcquisition(
      Binding(Database(DatabaseOpen(_) | Query(_)))
      | OrderedInputRejected,
    ) => Some(RegisteredReadRefused)
    Execution(failure) | CooperativeAcquisition(Read(failure)) if failure.rollback
      is None &&
      failure.primary is Runtime(Query(_) | CapacityExceeded) =>
      Some(RegisteredReadRefused)
    CooperativeAcquisition(OrderPlanningRefused(issue)) =>
      Some(source_order_planning_failure(issue))
    CooperativeAcquisition(issue) if issue.observed_row_limit() =>
      Some(RowLimit("The Source read exceeded its row limit"))
    _ => None
  }
}

///|
fn source_order_planning_failure(
  issue : @planning.QueryPlanningIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    PlanningLimit => ComputeSearchLimit("planning work")
    _ => SourceUnavailable
  }
}

///|
/// Whole and Query apply the same diagnostic to the original reservation.
/// A failed decoder, binding, or current check proves no capacity refusal.
fn restored_capture_refusal(
  issue : @local.ClientSourceCaptureIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    Physical(limit)
    | RecoveryRequestFunding(
      Capacity(Resource(limit))
      | SnapshotCapacityExceeded(Resource(limit), _),
    )
    | RecoveryWorkFunding(Preparation(Resource(limit)) | Ledger(limit)) if native_local_ledger_byte_limit(
        limit,
      ) ||
      limit is TransferLimit => Some(FileReadLimit(limit))
    _ => None
  }
}

///|
fn model_recovery_row_limit(
  issue : @rows.RowHostIssue,
) -> @resources.LedgerIssue? {
  match issue {
    Physical(issue) | PhysicalCapacity({ dimension: issue, .. }) => Some(issue)
    _ => None
  }
}

///|
fn model_recovery_managed_limit(
  issue : @local.ClientInstalledManagedRunIssue,
) -> @resources.LedgerIssue? {
  match issue {
    Ledger(limit) | Resource(Resource(limit)) | Preparation(Resource(limit)) =>
      Some(limit)
    _ => None
  }
}

///|
fn model_recovery_plan_limit(
  issue : @local.ClientRequestProgramPlanIssue,
) -> @resources.LedgerIssue? {
  match issue {
    Preparation(
      Capacity(Resource(limit))
      | Initial(Resource(limit))
      | SnapshotCapacityExceeded(Resource(limit), _),
    ) => Some(limit)
    CapacityExceeded(measured) =>
      if measured.required_retention > measured.available_retention {
        Some(RetentionLimit)
      } else if measured.required_execution > measured.available_execution {
        Some(ExecutionLimit)
      } else {
        None
      }
    ModelSource(issue) | ContentSource(issue) => model_recovery_row_limit(issue)
    Installed(issue) => model_recovery_managed_limit(issue)
    _ => None
  }
}

///|
/// Route, Query-contract, Whole placement and captured evidence all preserve
/// the refusing ledger. Selection, codec and pending return are not capacity.
/// The caller still requires the existing returned claim with no Model Entry.
fn recovered_model_capacity_refusal(
  issue : NativeRecoveredWholeModelFileIssue,
) -> NativeLocalSourceReadFailure? {
  let limit = match issue {
    RecoveredFileCapture(issue) => return restored_capture_refusal(issue)
    RecoveredFileModel(RecoveredModelModule(issue)) =>
      model_recovery_plan_limit(issue)
    RecoveredFileModel(RecoveredModelScopes(issue)) =>
      model_recovery_managed_limit(issue)
    RecoveredFilePreparation(ResidentInstallationCapacity(limit)) => Some(limit)
    RecoveredFilePreparation(
      DeclarationRow(issue)
      | SelectionRow(issue)
      | AcquisitionRow(issue),
    ) => model_recovery_row_limit(issue)
    RecoveredFilePreparation(
      FileInputs(
        NativeFileSourceSelection(issue)
        | NativeFileWholeConstruction(issue)
        | NativeFileQueryContracts(issue),
      )
      | Capture(_, Limits(issue) | Module(issue)),
    ) => model_recovery_plan_limit(issue)
    RecoveredFilePreparation(WholeCapacity(issue) | Capture(_, Plan(issue))) =>
      model_recovery_managed_limit(issue)
    _ => None
  }
  limit
  .filter(native_local_ledger_byte_limit)
  .map(issue => FileReadLimit(issue))
}

///|
pub fn NativeClientSourceWorkIssue::is_restored_execution_capacity_refusal(
  self : Self,
) -> Bool {
  match self {
    RestoredSourceCapture(issue) => restored_capture_refusal(issue) is Some(_)
    LocalExecution(_) =>
      original_source_compute_refusal(self)
      is Some(ComputeCapacity(_) | ModelItemLimit)
    _ => false
  }
}

///|
/// Borrow the same bounded provider refusal used to save and read the Run.
/// Transport uncertainty and unrelated preparation failures stay with their
/// existing owners.
pub fn NativeClientSourceWorkIssue::response_diagnostic(
  self : Self,
) -> (String, String)? {
  match self {
    SiteReadFailure(issue) => Some(issue.diagnostic())
    RestoredSourceCapture(issue) =>
      restored_capture_refusal(issue).map(value => value.diagnostic())
    LocalExecution(_) if original_source_compute_refusal(self)
      is Some(ComputeCapacity(_) | ModelItemLimit as capacity) =>
      Some(capacity.diagnostic())
    Work(cause) =>
      registered_acquisition_refusal(cause).map(issue => issue.diagnostic())
    _ => self.file_read_failure().map(issue => issue.diagnostic())
  }
}

///|
fn NativeLocalSourceReadFailure::diagnostic(self : Self) -> (String, String) {
  match self {
    RowLimit(message) => ("ACTQL_E_SOURCE_ROW_LIMIT", message)
    FileResponse(_) =>
      ("ACTQL_E_SOURCE_READ_UNAVAILABLE", "The Source read could not complete")
    FileFilesystem(_) =>
      (
        "ACTQL_E_SOURCE_READ_UNAVAILABLE",
        native_local_file_filesystem_refusal(),
      )
    FileCapacity(refusal) | ResidualCapacity(refusal) => {
      let owner = if self is ResidualCapacity(_) {
        "Source residual"
      } else {
        "Declared File"
      }
      let dimension = if refusal.dimension is RetentionLimit {
        "retained_bytes"
      } else {
        "execution_bytes"
      }
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "\{owner} capacity exceeded: \{dimension} limit (requested \{refusal.requested} additional bytes, \{refusal.available} bytes available, limit \{refusal.limit} bytes)",
      )
    }
    FileReadLimit(issue) => {
      let dimension = match issue {
        TransferLimit => "transfer_bytes"
        RetentionLimit => "retained_bytes"
        _ => "execution_bytes"
      }
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "Declared File read exceeded its \{dimension} limit",
      )
    }
    CsvResponse(
      LocalCsvBytesLimit
      | LocalCsvFieldLimit
      | LocalFilesPageBytesLimit as issue,
    ) =>
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "The CSV response exceeded its byte limit (" +
        @rows.local_csv_page_issue_code(issue) +
        ")",
      )
    CsvResponse(issue) =>
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE",
        "The CSV response did not match its declaration (" +
        @rows.local_csv_page_issue_code(issue) +
        ")",
      )
    FileListingEvidenceLimit =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "The completed File listing evidence exceeded its byte limit",
      )
    FileContentStoreCapacity =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Saving the captured Source content exceeded the Store capacity",
      )
    HttpStatus(status) =>
      (
        "ACTQL_E_SOURCE_HTTP_REJECTED",
        "The Source provider rejected the request with HTTP \{status}",
      )
    HttpProviderQuotaExhausted => {
      let (code, _) = @publication.unpublished_run_diagnostic()
      (code, "The Source provider's request quota is exhausted")
    }
    HttpRequestLimit =>
      ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its request limit")
    HttpDurationLimit =>
      ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its duration limit")
    HttpPageLimit =>
      ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its page limit")
    HttpResponseLimit =>
      ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its response capacity")
    HttpCursorRepeated =>
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE", "The Source provider repeated a cursor",
      )
    HttpDuplicateKey =>
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE", "The Source provider returned a duplicate key",
      )
    HttpInvalidResponse =>
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE", "The Source response did not match its declaration",
      )
    HttpAsyncQueryUnresolved => @publication.unpublished_run_diagnostic()
    HttpIdentityMismatch => @publication.unpublished_run_diagnostic()
    HttpCredentialDenied =>
      (
        "ACTQL_E_SOURCE_CREDENTIAL_DENIED", "The Source read credential was refused",
      )
    SourceUnavailable | RegisteredReadRefused =>
      ("ACTQL_E_SOURCE_READ_UNAVAILABLE", "The Source read could not complete")
    ProjectDecodePageRequired(connection) =>
      (
        "ACTQL_E_SOURCE_READ_UNAVAILABLE",
        "connections." + connection + ".definition requires SDK decodePage",
      )
    HttpRetryWaitFailed =>
      (
        "ACTQL_E_SOURCE_RETRY_UNAVAILABLE", "The Source read could not wait for its next request",
      )
    ComputeRowLimit => native_local_compute_row_limit_diagnostic()
    ModelItemLimit =>
      ("ACTQL_E_EXECUTION_LIMIT", "Model input exceeded its item limit")
    ComputeSigned64SumOutOfRange =>
      @execution.signed64_sum_overflow_diagnostic()
    ComputeCapacity(message) => ("ACTQL_E_EXECUTION_LIMIT", message)
    ComputeSearchLimit(dimension) =>
      (
        "ACTQL_E_EXECUTION_LIMIT",
        "Compute search exceeded its \{dimension} limit",
      )
    DelegationUnavailable =>
      (
        @authorization.DELEGATION_UNAVAILABLE_CODE,
        "Source read delegation is unavailable",
      )
    AccountDenied =>
      (@authorization.ACCOUNT_DENIED_CODE, "The Account denied the Source read")
    ComputeUnsupported => {
      let (code, _) = @publication.unpublished_run_diagnostic()
      (code, "The selected Compute engine does not support this operation")
    }
    ModelUnitInvocation(issue) => {
      let (code, _) = @publication.unpublished_run_diagnostic()
      let reason = match issue {
        MissingUnit => "The checked Unit is unavailable"
        NotSourceFree => "The Unit requires original Source evidence"
        ForeignCapturedInput =>
          "The Unit inputs do not belong to the current Run"
        MissingCapturedInput => "The Unit is missing an original captured input"
        ForeignSourceObservation =>
          "The Source observation does not match the Unit"
        IncompleteResultImports => "The Unit is missing a checked Result import"
        ForeignResultImport =>
          "The Result import does not match the original Unit"
        Encoding => "The Unit evidence could not be encoded"
      }
      (code, reason)
    }
  }
}

///|
pub fn native_local_compute_row_limit_diagnostic() -> (String, String) {
  ("ACTQL_E_EXECUTION_LIMIT", "Compute exceeded its row execution limit")
}

///|
// Only the physical import preflight can supply this refusal. The enclosing
// Source publication still requires the original Compute and Source to return
// before it can confirm stop and retain the terminal.
fn source_compute_import_limit(
  issue : NativeClientSourceWorkIssue,
) -> NativeLocalSourceReadFailure? {
  let strategy = match issue {
    Work(Compute(strategy))
    | LocalExecution(Compute(@native_engine.Strategy(strategy))) => strategy
    _ => return None
  }
  strategy
  .import_limit_refusal()
  .map(limit => {
    let dimension = match limit {
      Rows => "row"
      Cells => "cell"
    }
    ComputeCapacity("Compute import exceeded its \{dimension} limit")
  })
}

///|
// These limits refuse the next dispatch under the original plan. The Source
// owner still has to confirm physical stop before the Run can retain failure.
fn resident_source_search_limit(
  issue : NativeClientSourceWorkIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    Work(Compute(Dispatch(Search(refusal)))) =>
      source_compute_search_limit(refusal)
    Work(Compute(Dispatch(Run(Physical(PlanningLimit))))) =>
      source_compute_search_limit(Ledger(PlanningLimit))
    _ => None
  }
}

///|
fn source_compute_search_limit(
  issue : @strategy.SearchIssue,
) -> NativeLocalSourceReadFailure? {
  match issue {
    OfferLimit => Some(ComputeSearchLimit("offer count"))
    StrategyLimit => Some(ComputeSearchLimit("strategy count"))
    RevisionLimit => Some(ComputeSearchLimit("revision count"))
    Ledger(PlanningLimit) => Some(ComputeSearchLimit("planning work"))
    _ => None
  }
}

///|
fn resident_source_compute_data_rejected(
  issue : NativeClientSourceWorkIssue,
) -> Bool {
  issue is Work(cause) && cause.is_data_rejection()
}

///|
pub fn admit_native_local_source_read_failure(
  kind : String,
  message : String,
) -> NativeLocalSourceReadFailure? {
  match kind {
    "row_limit" if !message.is_empty() && message.length() <= 128 =>
      Some(RowLimit(message))
    "delegation_unavailable" => Some(DelegationUnavailable)
    _ => None
  }
}

///|
// Classify the original execution separately from its public diagnostic.
// An unresolved external result can outlive the return of the local Work.
priv enum NativeReturnedWorkOutcome {
  ConfirmedWorkFailure
  ExternalOutcomeUnconfirmed
}

///|
priv enum NativeSourceWorkExit {
  ReturnedSourceFailure(
    NativeReturnedWorkOutcome,
    NativeLocalSourceReadFailure?,
    NativeLocalValuesTerminalFailure?,
  )
  ObserveSourceCancellation
}

///|
priv struct NativeLocalFailedSourceWork {
  start : NativeValuesWorkStart
  managed : @local.ClientInstalledManagedRun
  exit : NativeSourceWorkExit
  placed : Bool
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
}

///|
priv enum NativeReturnedSourceTerminal {
  ObserveSourceStop(NativeReturnedWorkModelScopes?)
  ObserveModelStop(Result[NativeFileModelTerminal, NativeLocalAdoptionIssue])
}

///|
struct NativeLocalSourceAcquisitionFailure {
  source : NativeLocalFailedSourceWork
  operation : NativeLocalStoreOperation
  publisher : NativeLocalPublisherBinding
  reference : NativeClientSubmissionReference
  compiled : @host.ClientCompiledRun
  model_reads : NativeLocalModelReadOwnership?
  mut managed_return : Result[Unit, @local.ClientInstalledManagedRunIssue]?
  mut terminal : NativeReturnedSourceTerminal
  finish : (
    Result[Unit, @local.ClientInstalledManagedRunIssue],
    NativeReturnedSourceTerminal,
  ) -> Result[NativeStoppedRun?, NativeLocalAdoptionIssue]
}

///|
/// Assign confirmed Model cancellation to the original Source return. Both
/// still share the same physical children and the same terminal Write.
fn NativeLocalFileRun::defer_acknowledged_file_model_cancellation(
  self : Self,
  operation : NativeLocalStoreOperation,
  terminal : NativeFileModelTerminal,
) -> Bool {
  guard terminal.observation is AcknowledgedCancellation &&
    physical_equal(terminal.capture, operation.receiver.capture) else {
    return false
  }
  guard self.acquisition_failure is Some(failure) else {
    return operation.defer_file_model_terminal(Ok(terminal))
  }
  guard failure.source.exit is ObserveSourceCancellation &&
    failure.managed_return is None &&
    failure.terminal is ObserveSourceStop(_) &&
    operation.receiver.run_stop_after_return is None &&
    physical_equal(failure.operation, operation) &&
    physical_equal(failure.publisher, terminal.publisher) &&
    physical_equal(failure.compiled, terminal.compiled) &&
    failure.reference.wire == terminal.reference.wire else {
    return false
  }
  failure.terminal = ObserveModelStop(Ok(terminal))
  true
}

///|
fn retire_late_source_acquisition(
  pending : NativeLocalSourceAcquisitionFailure?,
) -> Bool {
  guard pending is Some(failure) && failure.managed_return is None else {
    return true
  }
  // The Model scopes were admitted before the first Source read. They still
  // own the preparation census after the File and Model children return.
  if failure.model_reads is Some(reads) &&
    !(@local.quiesce_installed_managed_run(failure.source.managed) is Ok(_) &&
    reads.close() is Ok(true)) {
    return false
  }
  failure.managed_return = Some(
    @local.retire_installed_managed_run(failure.source.managed),
  )
  true
}

///|
fn finish_original_local_source_failure(
  file : NativeLocalFileRun,
) -> Result[NativeStoppedRun?, NativeLocalAdoptionIssue] {
  guard file.acquisition_failure is Some(failure) else { return Ok(None) }
  guard failure.managed_return is Some(returned) else {
    return Err(OriginalResourceScopePending)
  }
  (failure.finish)(returned, failure.terminal).map(observed => {
    file.acquisition_failure = None
    observed
  })
}

///|
/// Transfer the original failed Source Work to the shared post-return stop.
fn NativeLocalFileRun::retain_source_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  failed : NativeClientRelationFileWorkFailure,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  model_reads~ : NativeLocalModelReadOwnership?,
  terminal~ : NativeReturnedSourceTerminal,
) -> Unit {
  if failed.failed_acquisition is Some(source) {
    self.acquisition_failure = Some(
      operation.defer_late_source_failure(
        source,
        publisher,
        reference,
        compiled,
        now,
        model_reads~,
        terminal~,
        observe_capacity_failure=Some(state => {
          retain(ObservedCapacityFailure(state))
        }),
      ),
    )
    failed.failed_acquisition = None
  }
}

///|
/// Resume only the original failed work after its physical close.
/// Keep the original owner until the terminal Write is confirmed.
fn NativeLocalStoreOperation::defer_late_source_failure(
  operation : Self,
  source : NativeLocalFailedSourceWork,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : () -> String,
  model_reads~ : NativeLocalModelReadOwnership?,
  terminal~ : NativeReturnedSourceTerminal,
  observe_capacity_failure~ : ((NativeClientSavedRunState) -> Unit)? = None,
) -> NativeLocalSourceAcquisitionFailure {
  let capture = operation.receiver.capture
  let mut transaction_unconfirmed = None
  let finish = (returned, terminal) => {
    if transaction_unconfirmed is Some(issue) {
      return Err(issue)
    }
    let recorded = operation.with_returned_business_stop_read(() => {
      capture
      .with_original_read(_ => {
        guard finish_stopped_source_execution(
          operation,
          source.managed,
          returned,
        ) else {
          return Err(OriginalResourceScopePending)
        }
        match terminal {
          ObserveModelStop(model) =>
            model.bind(terminal => {
              let saved = terminal.retain_in_original_read(
                source.returned_source_credentials,
              )
              if terminal.observation is AcknowledgedCancellation {
                saved.map(_ => None)
              } else {
                saved
              }
            })
          ObserveSourceStop(returned_models) =>
            match source.exit {
              ObserveSourceCancellation =>
                capture
                .finish_returned_source_cancellation(
                  source, publisher, reference, compiled,
                )
                .map(_ => None)
              ReturnedSourceFailure(outcome, diagnostic, values_failure) =>
                capture.finish_returned_run_in_original_read(
                  source.start,
                  publisher,
                  reference,
                  compiled,
                  now(),
                  outcome~,
                  source_failure=diagnostic,
                  values_failure~,
                  returned_models~,
                  observe_capacity_failure~,
                  returned_source_credentials=source.returned_source_credentials,
                )
            }
        }
      })
      .bind(result => result)
    })
    if recorded is Err(issue) && issue.requires_transaction_reconciliation() {
      transaction_unconfirmed = Some(issue)
    }
    recorded
  }
  {
    source,
    operation,
    publisher,
    reference,
    compiled,
    model_reads,
    managed_return: None,
    terminal,
    finish,
  }
}

///|
/// The original Work has confirmed physical close and returned its children.
fn NativeLocalJournalCapture::finish_closed_original_pure_in_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  stopped : NativePureStop,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : () -> String,
  primary : NativeLocalValuesExecutionPublicationIssue,
  observe : ((String) -> Unit)?,
) -> Result[
  (NativeClientSavedRunState, NativeLocalValuesExecutionPublicationIssue?),
  NativeLocalValuesExecutionPublicationIssue,
] {
  let capacity = original_publication_capacity_failure(primary)
  let (start, outcome, park, source_failure, values_failure, credentials) = match
    stopped {
    StoppedSource(source, returned, requested) => {
      guard finish_stopped_source_execution(operation, source.managed, returned) else {
        return Err(primary)
      }
      guard source.exit is ReturnedSourceFailure(outcome, diagnostic, values) else {
        return match
          self.finish_returned_source_cancellation(
            source, publisher, reference, compiled,
          ) {
          Ok(Some(saved)) => Ok((saved, None))
          Err(issue) if issue.requires_transaction_reconciliation() =>
            Err(CancelledTerminal(issue))
          Err(_) | Ok(None) => Err(primary)
        }
      }
      if requested && outcome is ConfirmedWorkFailure {
        return self
          .finish_original_pure_cancelled(
            publisher,
            reference,
            compiled,
            returned_source_credentials=source.returned_source_credentials,
          )
          .map(value => (value, None))
      }
      guard source.start is FirstValuesStart(first) else { return Err(primary) }
      (
        first,
        outcome,
        None,
        diagnostic,
        match capacity {
          Some(_) => capacity
          None => values
        },
        source.returned_source_credentials,
      )
    }
    StoppedExecution(start, failure, _) =>
      (start, ConfirmedWorkFailure, None, None, Some(failure), [])
    PendingCarrier(start, _) =>
      (start, ExternalOutcomeUnconfirmed, None, None, None, [])
    DebugStop(start, park, interrupted) =>
      (
        start,
        if interrupted {
          ExternalOutcomeUnconfirmed
        } else {
          ConfirmedWorkFailure
        },
        Some(park),
        None,
        None,
        [],
      )
  }
  match
    self
    .retain_original_work_failure_in_original_read(
      FirstValuesStart(start),
      publisher,
      reference,
      @host.client_compiled_run_result_names(compiled),
      now(),
      outcome~,
      source_failure~,
      values_failure~,
      stopped_debug_park=park,
      returned_models=None,
      returned_source_credentials=credentials,
    )
    .bind(require_retained_work_failure) {
    Ok(saved) => {
      match stopped {
        PendingCarrier(_, carrier) =>
          carrier.carrier_reconciliation_retained = true
        StoppedExecution(_, _, Some(detail)) =>
          if observe is Some(emit) {
            emit(detail)
          }
        _ => ()
      }
      // Keep the original byte refusal for the caller's diagnostic, including
      // its balance at the failed Write. A saved source start or Store limit
      // already has its complete terminal observation.
      let diagnostic = match capacity {
        Some(ResultStoreCapacityExceeded) => None
        Some(_) if primary is SourceWork(_) => None
        _ => Some(primary)
      }
      Ok((saved, diagnostic))
    }
    // Only a confirmed return permits reconciliation against a peer's
    // accepted cancellation. Preserve pending Carrier and debug ownership.
    Err(Journal(CustodyLost)) if outcome is ConfirmedWorkFailure && park is None =>
      match
        self.finish_original_pure_cancelled(
          publisher,
          reference,
          compiled,
          returned_source_credentials=credentials,
        ) {
        Ok(saved) => Ok((saved, None))
        Err(CancelledTerminal(cause) as cancelled) if cause.requires_transaction_reconciliation() =>
          Err(cancelled)
        Err(_) => Err(primary)
      }
    Err(_) => Err(primary)
  }
}

///|
priv enum NativeReturnedRunObservation {
  ReturnedWork(NativeReturnedWorkOutcome)
  CancellationProbe
}

///|
priv enum NativeReturnedRun {
  AlreadyTerminal
  Cancelled
  Failed
}

///|
/// The failed Work and its managed loan have both returned. Observe the same
/// original Submission again because cancellation or a terminal Write may
/// have committed while the original Work was returning custody.
fn NativeLocalJournalCapture::finish_returned_run_in_original_read(
  self : Self,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  now : String,
  returned_models~ : NativeReturnedWorkModelScopes?,
  outcome~ : NativeReturnedWorkOutcome,
  source_failure~ : NativeLocalSourceReadFailure? = None,
  values_failure~ : NativeLocalValuesTerminalFailure? = None,
  observe_capacity_failure~ : ((NativeClientSavedRunState) -> Unit)? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeStoppedRun?, NativeLocalAdoptionIssue] {
  let observation = match start {
    FirstValuesStart(first) =>
      self.observe_returned_run_in_original_read(
        first,
        publisher,
        reference,
        outcome=ReturnedWork(outcome),
      )
    ResumedModelValuesStart(_) => Ok(Failed)
    ResumedTargetReadValuesStart(_) => Err(Journal(CustodyLost))
  }
  let execution_unknown = outcome is ExternalOutcomeUnconfirmed
  match observation {
    Ok(AlreadyTerminal) => Ok(None)
    Ok(Cancelled) if !execution_unknown =>
      self
      .finish_cancelled_local_values_in_original_read(
        publisher,
        reference,
        compiled,
        returned_source_credentials~,
      )
      .map(_ => None)
    Ok(Failed | Cancelled) =>
      self
      .retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(compiled),
        now,
        outcome~,
        source_failure~,
        values_failure~,
        returned_models=if execution_unknown { None } else { returned_models },
        returned_source_credentials~,
      )
      .map(observation => {
        match observation {
          RecordedWorkFailure(saved) => {
            if observe_capacity_failure is Some(observe) {
              observe(saved)
            }
            Some(ReturnedUnpublished(saved))
          }
          RecordedWorkFailureWithoutRead | PreservedModelUnknown => None
        }
      })
    Err(issue) => Err(issue)
  }
}

///|
// After the Work and original Read have returned, only an accepted
// cancellation can settle a current-read conflict.
fn NativeLocalJournalCapture::finish_returned_source_cancellation(
  self : Self,
  source : NativeLocalFailedSourceWork,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
) -> Result[NativeClientSavedRunState?, NativeLocalAdoptionIssue] {
  guard source.start is FirstValuesStart(first) &&
    source.exit is ObserveSourceCancellation else {
    return Err(Journal(CustodyLost))
  }
  self
  .observe_returned_run_in_original_read(
    first,
    publisher,
    reference,
    outcome=CancellationProbe,
  )
  .bind(observation => {
    match observation {
      Cancelled =>
        self
        .finish_cancelled_local_values_in_original_read(
          publisher,
          reference,
          compiled,
          returned_source_credentials=source.returned_source_credentials,
        )
        .map(state => Some(state))
      AlreadyTerminal | Failed => Ok(None)
    }
  })
}

///|
fn NativeLocalJournalCapture::observe_returned_run_in_original_read(
  self : Self,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  outcome~ : NativeReturnedRunObservation,
) -> Result[NativeReturnedRun, NativeLocalAdoptionIssue] {
  self.with_original_journal_queries((host, queries) => {
    let journal = host.journal
    let reads = queries.operation_access().reads
    self
    .current_original_adoption_material(host, queries)
    .bind(material => {
      guard (
          outcome is ReturnedWork(ConfirmedWorkFailure) &&
          self.owns_returned_work_record(publisher, FirstValuesStart(start))
        ) ||
        publisher.authority.current_with_material_for(
          journal,
          start.request,
          material,
        ) else {
        return Err(Journal(AuthorizationDenied))
      }
      queries.with_original_journal_snapshot(reads, () => {
        journal
        .observe_returned_run(
          start,
          reference,
          publisher.store_binding,
          publisher.target_cid,
          self.max_snapshot_bytes,
          reads,
        )
        .map_err(issue => Journal(issue))
      })
    })
  })
}

///|
fn NativeClientRunJournal::observe_returned_run(
  self : Self,
  start : NativeClientWorkFirstStart,
  reference : NativeClientSubmissionReference,
  store_binding : String,
  store_authority : String,
  max_snapshot_bytes : Int64,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeReturnedRun, NativeClientRunJournalIssue] {
  guard physical_equal(start.journal, self) else { return Err(ForeignRun) }
  self.invalidate_operation_run()
  self.invalidate_operation_submission()
  let (original, run) = match
    self.saved_run_state_locked(reference, start.request, reads=Some(reads)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.physical_start_claimed &&
    run.revision >= start.observed_revision &&
    @publication.publication_contract_identity(run.definition) ==
    start.definition_cid &&
    run.publication_binding == Some(store_binding) else {
    return Err(CustodyLost)
  }
  if original.restored_state_original is Some(saved) {
    let terminal = self.retained_unpublished_terminal_in_snapshot(
      original, run, store_binding, store_authority, max_snapshot_bytes, reads,
    )
    match terminal {
      Ok(true) => {
        guard saved.control == Some((run.revision, true)) else {
          return Err(CustodyLost)
        }
        return Ok(AlreadyTerminal)
      }
      Ok(false) => ()
      Err(issue) => return Err(issue)
    }
  }
  if run.cancellation_requested() {
    Ok(Cancelled)
  } else {
    Ok(Failed)
  }
}

///|
priv enum NativeReturnedWorkFailure {
  ValuesRefusal(NativeLocalValuesTerminalFailure)
  SourceRefusal(NativeLocalSourceReadFailure)
  EffectRefusal(
    NativeLocalEffectCompilation,
    NativeLocalFileEffectTerminalFailure?,
    @local.ClientInstalledManagedRunIssue?,
  )
  SettledEffectModelFailure(
    NativeLocalEffectCompilation,
    @publication.BoundModelHttpFailure,
  )
  EffectModelDispatchRefusal(
    NativeLocalEffectCompilation,
    @local.LocalModelDispatchRefusal,
  )
}

///|
/// Record after the original cleanup returns the Work, Request and Read.
/// The same original Store Write decides eligibility for every diagnostic.
fn NativeLocalJournalCapture::defer_returned_work_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  names : Array[String],
  returned : NativeReturnedWorkModelScopes?,
  reason : NativeReturnedWorkFailure,
  clock : () -> String,
  observe : ((NativeClientSavedRunState) -> Unit)?,
  credentials : Array[@credential_resource.NativeReturnedSourceReadGrant],
) -> Bool {
  guard operation.receiver.run_stop_after_return is None else { return false }
  let (values, source, effect, original, detail, model_failure) = match reason {
    ValuesRefusal(issue) => (Some(issue), None, None, None, None, None)
    SourceRefusal(issue) => (None, Some(issue), None, None, None, None)
    EffectRefusal(original, issue, detail) =>
      (None, None, issue, Some(original), detail, None)
    SettledEffectModelFailure(original, failure) =>
      (None, None, None, Some(original), None, Some(failure))
    EffectModelDispatchRefusal(original, reason) =>
      (
        Some(ModelDispatchFailure(reason)),
        None,
        None,
        Some(original),
        None,
        None,
      )
  }
  let mut unknown = None
  operation.receiver.run_stop_after_return = Some(() => {
    if unknown is Some(issue) {
      return Err(issue)
    }
    let saved = self
      .with_original_read(_ => {
        self.retain_original_work_failure_in_original_read(
          start,
          publisher,
          reference,
          names,
          clock(),
          outcome=ConfirmedWorkFailure,
          values_failure=values,
          source_failure=source,
          effect_failure=effect,
          stopped_effect=original,
          model_failure~,
          failure_message=detail.map(issue => {
            @publication.unpublished_run_diagnostic().1 +
            " [" +
            native_local_effect_dependency_inventory_detail(issue) +
            "]"
          }),
          returned_models=returned,
          returned_source_credentials=credentials,
        )
      })
      .bind(result => result)
    if saved is Err(issue) && issue.requires_transaction_reconciliation() {
      unknown = Some(issue)
    }
    saved.map(observation => {
      match observation {
        RecordedWorkFailureWithoutRead | PreservedModelUnknown => None
        RecordedWorkFailure(state) => {
          if observe is Some(present) {
            present(state)
          }
          Some(ReturnedUnpublished(state))
        }
      }
    })
  })
  true
}

///|
priv enum NativeWorkFailureObservation {
  RecordedWorkFailure(NativeClientSavedRunState)
  RecordedWorkFailureWithoutRead
  PreservedModelUnknown
}

///|
// Use the already admitted Work and Store authority only for its own stop
// record. Observing a Model terminal from history is not a returned loan.
fn NativeLocalJournalCapture::owns_returned_work_record(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  start : NativeValuesWorkStart,
) -> Bool {
  guard !(start is FirstValuesStart({ origin: ObservedModelTerminal, .. })) &&
    self.opening is JournalAcquired(host) &&
    physical_equal(publisher.authority.host, host) &&
    physical_equal(start.journal(), host.journal) &&
    publisher.authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    @host.client_request_identity_relation(start.request(), publisher.request)
    is SameRequest &&
    publisher.original_publisher_journal_operation() is Ok(_) else {
    return false
  }
  self.check_original_read_lifetime() is Ok(_) &&
  publisher.store_custody_matches()
}

///|
fn NativeLocalJournalCapture::allows_returned_work_disclosure(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  start : NativeValuesWorkStart,
  material : NativeLocalAdoptionMaterial,
) -> Bool {
  let authority = publisher.authority
  match authority.purpose {
    WriteConfiguredHttps(principal, _, account)
    | RetainReturnedWork(ConfiguredRunReader(principal, account)) =>
      account() is Some(wire) &&
      self.admit_configured_https_run_read_in_original_read(principal, wire)
      is Ok(reader) &&
      reader.scope == authority.scope
    _ => {
      let reader = { ..authority, purpose: ReadRunMaterials, }
      reader.current_with_material_for(
        start.journal(),
        start.request(),
        material,
      )
    }
  }
}

///|
/// Retain the original unpublished Run observation. A pending return keeps
/// physical stop unknown. The Store has returned Business before this Write.
fn NativeLocalJournalCapture::retain_original_work_failure_in_original_read(
  self : Self,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  result_names : Array[String],
  observed_at : String,
  returned_models~ : NativeReturnedWorkModelScopes?,
  outcome~ : NativeReturnedWorkOutcome,
  stopped_debug_park~ : @host.ClientDebugPark? = None,
  failure_message~ : String? = None,
  values_failure~ : NativeLocalValuesTerminalFailure? = None,
  effect_failure~ : NativeLocalFileEffectTerminalFailure? = None,
  source_failure~ : NativeLocalSourceReadFailure? = None,
  model_failure~ : @publication.BoundModelHttpFailure? = None,
  model_settlement_refusal~ : NativeBoundModelSettlementRefusal? = None,
  stopped_http_entry~ : NativeStoppedFileModelEvidence? = None,
  stopped_effect~ : NativeLocalEffectCompilation? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeWorkFailureObservation, NativeLocalAdoptionIssue] {
  let execution_unknown = outcome is ExternalOutcomeUnconfirmed
  let max_wire = 65536
  let max_nodes = 8192
  let max_depth = 64
  self
  .prepare_unpublished_terminal_state_construction(
    max_wire, max_nodes, max_depth,
  )
  .bind(_ => {
    let retain = fn(
      host : NativeLocalHostConnection,
      material : NativeLocalAdoptionMaterial,
      queries : NativeLocalJournalReadQueries,
      write : NativeClientBorrowedJournalWrite?,
    ) -> Result[NativeWorkFailureObservation, NativeLocalAdoptionIssue] {
      let journal = host.journal
      let operations = queries
        .operation_access()
        .with_terminal_source_owner(self, publisher, write)
      let reads = Some(operations.reads)
      // A cleanup Read has its own admitted material. Keep the same publisher,
      // request and Store while using the material from this Read.
      let publisher = {
        ..publisher,
        authority: { ..publisher.authority, material: Some(material), },
      }
      let returned_work = outcome is ConfirmedWorkFailure &&
        stopped_debug_park is None &&
        self.owns_returned_work_record(publisher, start)
      journal
      .transaction_with_reads(
        () => {
          journal.invalidate_operation_record()
          let current = () => {
            if returned_work {
              return self.owns_returned_work_record(publisher, start)
            }
            publisher.current_in_owned_transaction() &&
            self.operation_account(host, material, {
              principal: publisher.authority.principal,
              connection: publisher.authority.connection,
              resource: "run",
              operation: "submit",
            })
            is Ok(@authorization.Allow(_))
          }
          let (original, run) = match
            journal.saved_run_state_locked(reference, start.request(), reads~) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if model_settlement_refusal is Some(refusal) {
            guard !execution_unknown &&
              physical_equal(start.journal(), journal) &&
              run.publication_binding == Some(publisher.store_binding) &&
              (
                (
                  refusal.reason is RefusedOverrun &&
                  publisher.store.owns_exclusive_advisory_writer()
                ) ||
                (
                  refusal.values_failure() is Some(_) &&
                  publisher.store.uses_combined_publication() &&
                  journal.database.uses_pinned_local_journal()
                )
              ) else {
              return Err(CustodyLost)
            }
            match start {
              FirstValuesStart(_) => ()
              ResumedModelValuesStart(resumed) if resumed.owner.owns_recorded_model_response(
                  run, observed_at,
                ) =>
                if stopped_effect is Some(_) {
                  guard resumed.owner is CheckpointOwner(claim) &&
                    @publication.model_invocation_scope_cid(
                      claim.original.input.scope,
                    ) ==
                    @publication.model_invocation_scope_cid(refusal.scope) else {
                    return Err(CustodyLost)
                  }
                }
              _ => return Err(CustodyLost)
            }
            for earlier in refusal.predecessors {
              match
                recheck_model_settlement_refusal_prefix(
                  run,
                  publisher.store_binding,
                  @publication.model_invocation_scope_cid(earlier),
                  @publication.model_invocation_scope_slot_count(earlier),
                  None,
                  self.max_snapshot_bytes,
                  operations.reads,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
            }
            let scope = refusal.scope
            match
              recheck_model_settlement_refusal_prefix(
                run,
                publisher.store_binding,
                @publication.model_invocation_scope_cid(scope),
                @publication.model_invocation_scope_slot_count(scope),
                Some((refusal.slot, refusal.attempt)),
                self.max_snapshot_bytes,
                operations.reads,
              ).bind(_ => {
                read_native_saved_model_row(
                  operations.reads,
                  "client_model_call_originals",
                  refusal.attempt,
                  self.max_snapshot_bytes,
                ).bind(entry => {
                  guard @sha.hex(entry) == refusal.entry_digest else {
                    return Err(CustodyLost)
                  }
                  read_native_saved_model_entry(
                    run,
                    operations.reads,
                    entry,
                    refusal.attempt,
                    @publication.model_invocation_scope_cid(scope),
                    refusal.slot,
                    true,
                    None,
                    resumed_scope=Some(scope),
                  ).map(_ => ())
                })
              }) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          // A saved terminal can change the Submission without advancing
          // the Run's control revision, so both originals matter here.
          if stopped_debug_park is Some(park) {
            guard park.task is Some(task) &&
              start is FirstValuesStart(first) &&
              first.first_physical_start_revision() ==
              Some(task.start_revision.to_int64()) &&
              first.observed_revision == run.revision &&
              run.physical_start_claimed &&
              run.debug_park == Some(park) &&
              !run.cancellation_requested() &&
              run.checkpoint is None &&
              @host.client_submitted_intent_execution_profile(original.intent)
              is Debug else {
              return Err(CustodyLost)
            }
          }
          guard run.work_control(
              !execution_unknown ||
              stopped_http_entry is Some(_) ||
              stopped_debug_park is Some(_),
            )
            is Some(control) else {
            return Err(CustodyLost)
          }
          let mut supersede_producer_stop = false
          let mut stopped_target = None
          let mut model_unknown = None
          let mut returned_census = FinalReturnedModelCensus
          let prior_unknown = if stopped_http_entry is Some(stopped) {
            guard execution_unknown &&
              model_failure is None &&
              physical_equal(start.journal(), journal) &&
              run.dispatch_reserved &&
              run.physical_start_claimed else {
              return Err(CustodyLost)
            }
            let resumed_scope = match start {
              FirstValuesStart(first) => {
                guard first.target_claim() is None &&
                  @publication.publication_contract_identity(run.definition) ==
                  first.definition_cid &&
                  run.checkpoint is None else {
                  return Err(CustodyLost)
                }
                let already_stopped = original.restored_state_original
                  is Some({ control: Some((_, true)), .. })
                if run.cancellation_head is Some(head) {
                  guard head.observed_revision > first.observed_revision &&
                    (head.observed_revision == run.revision || already_stopped) else {
                    return Err(CustodyLost)
                  }
                } else if run.revision != first.observed_revision &&
                  !already_stopped {
                  return Err(CustodyLost)
                }
                None
              }
              ResumedModelValuesStart(resumed) => {
                guard resumed.owner is CheckpointOwner(claim) &&
                  run.publication_binding == Some(resumed.binding) &&
                  claim.matches_run(run) else {
                  return Err(CustodyLost)
                }
                match
                  claim.require_waiting_model_producer_stop(
                    original,
                    run,
                    observed_at,
                    operations.reads,
                  ) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
                supersede_producer_stop = true
                Some(claim.original.input.scope)
              }
              ResumedTargetReadValuesStart(_) => return Err(CustodyLost)
            }
            match
              run.confirm_terminal_effect_materials(
                journal,
                operations.reads,
                original,
                TerminalWorkStart(start),
                stopped_effect,
              ) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
            if run.cancellation_head is Some(_) {
              match
                journal.confirmed_save_cancellation(
                  run,
                  publisher.namespace_id,
                  operations.reads,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
            }
            if stopped.entry is DependentEntry(_) && resumed_scope is None {
              guard original.run_state_original is None &&
                original.run_state_observation == Some((0L, None)) else {
                return Err(CustodyLost)
              }
            }
            if stopped.receipt is Some(_) && !current() {
              return Err(AuthorizationDenied)
            }
            match
              stopped.retain_in_terminal_write(
                self,
                host,
                publisher,
                run,
                operations.reads,
                write,
                resumed_scope,
              ) {
              Ok(locator) => model_unknown = locator
              Err(issue) => return Err(issue)
            }
            if !supersede_producer_stop &&
              original.run_state_original is Some(_) {
              guard original.restored_state_original is Some(saved) &&
                saved.resolve() is Ok(prior) &&
                prior.needs_physical_reconciliation() else {
                return Err(CustodyLost)
              }
              Some(prior.state_wire())
            } else {
              None
            }
          } else {
            match start {
              FirstValuesStart(first) if first.recorded_source_handoff() &&
                returned_work &&
                stopped_effect is Some(_) => {
                guard first.owns_execution(run) &&
                  !run.cancellation_requested() &&
                  run.publication_binding == Some(publisher.store_binding) else {
                  return Err(CustodyLost)
                }
                match
                  self.returned_source_handoff_producer_revision(
                    host, queries, first, run, original,
                  ) {
                  Ok(_) => supersede_producer_stop = true
                  Err(issue) => return Err(issue)
                }
              }
              FirstValuesStart(first) => {
                guard first.target_claim() is None &&
                  run.revision == first.observed_revision &&
                  original.run_state_original is None &&
                  original.run_state_observation == Some((0L, None)) else {
                  return Err(CustodyLost)
                }
              }
              ResumedTargetReadValuesStart(start) =>
                stopped_target = Some((start, observed_at))
              ResumedModelValuesStart(start) => {
                guard (
                    returned_models is Some(_) ||
                    model_failure is Some(_) ||
                    model_settlement_refusal is Some(_)
                  ) &&
                  !execution_unknown &&
                  !run.cancellation_requested() &&
                  physical_equal(start.journal, journal) &&
                  run.publication_binding == Some(start.binding) &&
                  start.owner.owns_recorded_model_response(run, observed_at) else {
                  return Err(CustodyLost)
                }
                // Pure and Effect Model admissions retain observation and
                // policy originals before the physical claim. The resume
                // owner above authenticates that claim.
                if model_failure is Some(_) &&
                  (
                    run.run_observation_originals is None ||
                    run.publication_policy_originals is None
                  ) {
                  return Err(CustodyLost)
                }
                match
                  journal.recheck_model_run_cut(
                    start.owner.request(),
                    operations.reads,
                  ) {
                  Err(issue) => return Err(issue)
                  Ok(_) => ()
                }
                match
                  (original.run_state_original, original.run_state_observation) {
                  (None, Some((0L, None))) => ()
                  _ => {
                    guard start.owner is CheckpointOwner(claim) else {
                      return Err(CustodyLost)
                    }
                    match
                      claim.require_waiting_model_producer_stop(
                        original,
                        run,
                        observed_at,
                        operations.reads,
                      ) {
                      Err(issue) => return Err(issue)
                      Ok(_) => supersede_producer_stop = true
                    }
                  }
                }
              }
            }
            if returned_models is Some(_) ||
              model_settlement_refusal is Some(_) ||
              start is ResumedModelValuesStart(_) {
              if run.cancellation_requested() {
                return Err(CustodyLost)
              }
              match
                run.confirm_terminal_effect_materials(
                  journal,
                  operations.reads,
                  original,
                  TerminalWorkStart(start),
                  stopped_effect,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
            }
            if returned_models is Some(returned) {
              guard !execution_unknown &&
                !run.cancellation_requested() &&
                physical_equal(start.journal(), journal) &&
                run.publication_binding == Some(publisher.store_binding) else {
                return Err(CustodyLost)
              }
              if !current() {
                return Err(AuthorizationDenied)
              }
              match
                self.confirm_returned_work_model_scopes(
                  returned, start, run, publisher, queries, operations,
                ) {
                Ok(census) => returned_census = census
                Err(issue) => return Err(issue)
              }
            }
            None
          }
          let publication = match
            install_native_client_cancellation_publication(
              publisher.store,
              publisher.namespace_id,
              max_wire,
              max_nodes,
              max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard publication.binding == run.publication_binding else {
            return Err(CustodyLost)
          }
          match (publication.observe)(run, operations) {
            Ok(false) => ()
            Ok(true) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          if returned_census is PreservedUnknownModelCensus {
            // The original pending attempt has no stop proof. The current
            // Work returned, so release its Store without changing the Run.
            if !current() {
              return Err(AuthorizationDenied)
            }
            return Ok(PreservedModelUnknown)
          }
          let state = match (prior_unknown, model_failure) {
            (Some(wire), _) => Ok(wire)
            (None, Some(failure)) =>
              @publication.issue_bound_model_http_failed_run_state_wire(
                run.definition,
                failure,
                observed_at,
                result_names,
                max_wire,
                max_nodes,
                max_depth,
              )
            (None, None) => {
              guard @publication.run_definition_run_id(run.definition)
                is Ok(run_id) else {
                return Err(CustodyLost)
              }
              let diagnostic = match (source_failure, effect_failure) {
                (Some(failure), _) => Some(failure.diagnostic())
                (None, Some(failure)) if !execution_unknown =>
                  Some(failure.diagnostic())
                _ => None
              }
              let (code, message) = match diagnostic {
                Some((code, message)) => (Some(code), Some(message))
                None =>
                  match values_failure {
                    Some(failure) if !execution_unknown => failure.diagnostic()
                    _ => (None, failure_message)
                  }
              }
              @publication.issue_effect_free_unpublished_run_state_wire(
                run_id,
                observed_at,
                result_names,
                run.dispatch_reserved,
                false,
                max_wire,
                max_nodes,
                max_depth,
                observed_terminal_outcome=if execution_unknown {
                  None
                } else {
                  Some(Failed)
                },
                execution_unknown~,
                failure_code=code,
                failure_message=message,
              )
            }
          }
          guard state is Ok(wire) else { return Err(CustodyLost) }
          journal
          .retain_run_state_locked(
            original,
            run,
            wire,
            None,
            current,
            operations~,
            model_failure~,
            model_unknown~,
            control=Some(control),
            supersede_producer_stop~,
            stopped_target~,
            returned_source_credentials~,
          )
          .map(saved => RecordedWorkFailure(saved))
        },
        reads~,
      )
      .bind(saved => {
        guard stopped_http_entry is Some({ receipt: Some(_), .. }) &&
          write is Some(write) else {
          return Ok(saved)
        }
        // The Run and the private receipt commit together. Only their
        // confirmed transaction can retire the pending evidence names.
        publisher.store
        .recover_model_evidence_before_journal_write(write.rows, bytes => {
          self.fund_model_captured_input_store(bytes)
        })
        .map_err(issue => PublicationObservation(issue))
        .map(_ => saved)
      })
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
      .map(observation => {
        if observation is RecordedWorkFailure(_) && returned_work {
          // This decision is for the reply after the terminal CAS.
          if !self.allows_returned_work_disclosure(publisher, start, material) {
            return RecordedWorkFailureWithoutRead
          }
        }
        observation
      })
    }
    if stopped_http_entry is Some({ receipt: Some(_), .. }) {
      self.with_borrowed_journal_queries(() => Err(Journal(CustodyLost)), (
        host,
        material,
        queries,
        write,
      ) => retain(host, material, queries, Some(write)))
    } else {
      self.with_original_journal_loan((host, queries, write) => {
        self
        .current_original_adoption_material(host, queries)
        .bind(material => retain(host, material, queries, write))
      })
    }
  })
}

///|
fn require_retained_work_failure(
  observation : NativeWorkFailureObservation,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  match observation {
    RecordedWorkFailure(state) => Ok(state)
    RecordedWorkFailureWithoutRead => Err(Journal(AuthorizationDenied))
    PreservedModelUnknown => Err(Journal(CustodyLost))
  }
}

///|
priv enum NativeTerminalEffectOwner {
  TerminalWorkStart(NativeValuesWorkStart)
  StandaloneHttpStop
}

///|
fn NativeClientRunRecord::has_model_effect_stop_checkpoint(self : Self) -> Bool {
  self.checkpoint is Some(checkpoint) &&
  checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
  checkpoint.effect_ledger.is_empty() &&
  checkpoint.unknown_effects.is_empty()
}

///|
/// The original start determines the owner's proof. The terminal CAS still
/// checks the exact claim, current authority and producer-stop revision.
fn NativeClientRunRecord::confirm_terminal_effect_materials(
  self : Self,
  journal : NativeClientRunJournal,
  reads : NativeClientJournalReadAccess,
  original : NativeClientSubmittedIntentRecord,
  owner : NativeTerminalEffectOwner,
  effect : NativeLocalEffectCompilation?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let owns_materials = match owner {
    StandaloneHttpStop =>
      self.effect_material_originals is None && effect is None
    TerminalWorkStart(FirstValuesStart(_)) =>
      self.dispatch_reserved &&
      self.physical_start_claimed &&
      self.checkpoint is None
    TerminalWorkStart(ResumedModelValuesStart(_)) =>
      self.effect_material_originals is None ||
      self.has_model_effect_stop_checkpoint()
    TerminalWorkStart(ResumedTargetReadValuesStart(target)) =>
      physical_equal(target.journal, journal) &&
      target.owner is ReturnedTargetRead(_) &&
      self.checkpoint is Some(checkpoint) &&
      checkpoint.artifact.checkpoint.kind == @checkpoint.ReadAccess
  }
  guard owns_materials else { return Err(CustodyLost) }
  match (self.effect_material_originals, effect) {
    (None, None) => Ok(())
    (Some(wire), Some(effect)) =>
      confirm_stopped_file_effect_materials(
        journal.database,
        reads,
        wire,
        effect,
        original,
        self,
      )
    _ => Err(CustodyLost)
  }
}

///|
pub(all) enum NativeLocalFileEffectFailureStateIssue {
  Publisher(NativeLocalPublisherBindingIssue)
  Journal(NativeLocalAdoptionIssue)
}

///|
pub(all) suberror NativeLocalFileEffectUnrecordedFailure {
  NativeLocalFileEffectUnrecordedFailure(
    Error,
    NativeLocalFileEffectFailureStateIssue,
  )
}

///|
/// Closed terminal diagnostics. No provider reply or exception text is saved.
priv enum NativeLocalFileEffectTerminalFailure {
  AccountDenied
  TargetRefused
  TargetUnavailable
  RetentionLimit
  ExecutionLimit
  ReviewPreparationCapacityExceeded
  ReviewStoreCapacityExceeded
  ReviewPayloadCreationRefused(@filesystem.NativeDirectoryCreationRefusal)
  DirectLedgerCapacityExceeded
  SourceRefused(NativeLocalSourceReadFailure)
  WriteValueRefused(NativeLocalEffectWriteValueRefusal)
}

///|
fn file_effect_terminal_failure(
  issue : Error,
) -> NativeLocalFileEffectTerminalFailure? {
  match issue {
    NativeLocalDirectFileEffectIssue::SourceCapture(issue)
    | NativeLocalFileEffectModelIssue::Step(_, SourceCapture(issue)) =>
      restored_capture_refusal(issue).map(value => SourceRefused(value))
    NativeLocalFileEffectModelIssue::Step(_, Model(issue)) if model_fixed_compute_issue(
        issue,
      )
      is @connector.ModelItemLimit => Some(SourceRefused(ModelItemLimit))
    NativeLocalDirectFileEffectIssue::Evidence(
      Content(TerminalContentWorkspaceRefusal(issue)),
    ) =>
      original_source_compute_refusal(LocalExecution(Driver(issue))).map(value => {
        SourceRefused(value)
      })
    NativeLocalDirectFileEffectIssue::Execution(issue) =>
      original_source_compute_refusal(LocalExecution(issue)).map(value => {
        SourceRefused(value)
      })
    NativeLocalFileEffectModelIssue::UnitInvocation(issue) =>
      model_unit_invocation_refusal(issue).map(value => SourceRefused(value))
    EffectAccountRefused => Some(AccountDenied)
    NativeLocalDirectFileEffectIssue::Target(RejectedTarget)
    | NativeLocalFileEffectTargetIssue::RejectedTarget => Some(TargetRefused)
    NativeLocalDirectFileEffectIssue::Target(WriteValueRefused(refusal))
    | NativeLocalFileEffectTargetIssue::WriteValueRefused(refusal) =>
      Some(WriteValueRefused(refusal))
    NativeLocalDirectFileEffectIssue::Target(Managed(Ledger(RetentionLimit)))
    | NativeLocalFileEffectTargetIssue::Managed(Ledger(RetentionLimit)) =>
      Some(RetentionLimit)
    NativeLocalDirectFileEffectIssue::Target(Managed(Ledger(ExecutionLimit)))
    | NativeLocalFileEffectTargetIssue::Managed(Ledger(ExecutionLimit)) =>
      Some(ExecutionLimit)
    NativeLocalDirectFileEffectIssue::Target(_)
    | NativeLocalFileEffectTargetIssue::_ => Some(TargetUnavailable)
    NativeLocalDirectFileEffectIssue::Evidence(
      Ledger(RetentionLimit)
      | Installed(
        Ledger(RetentionLimit)
        | Preparation(Resource(RetentionLimit)),
      ),
    ) => Some(RetentionLimit)
    NativeLocalDirectFileEffectIssue::Evidence(
      Ledger(ExecutionLimit)
      | Installed(
        Ledger(ExecutionLimit)
        | Preparation(Resource(ExecutionLimit)),
      ),
    ) => Some(ExecutionLimit)
    NativeLocalFileEffectAcquisitionIssue::Advance(
      Document(ListingLimit(ListingEvidence))
      | Row(Source(ListingLimit(ListingEvidence))),
    )
    | NativeLocalDirectFileEffectIssue::Evidence(
      Observation(SourceEvidence(Evidence(FileListingEvidenceCapacity))),
    ) => Some(SourceRefused(FileListingEvidenceLimit))
    NativeLocalDirectFileEffectIssue::Review(
      Persistence(Original(OriginalResources(Read(issue)))),
    ) =>
      match original_effect_capacity_limit(Read(issue)) {
        Some(ExecutionLimit) => Some(ExecutionLimit)
        Some(RetentionLimit) => Some(RetentionLimit)
        _ => None
      }
    NativeLocalDirectFileEffectIssue::Review(
      Persistence(Review(Journal(CapacityExceeded))),
    ) => Some(ReviewPreparationCapacityExceeded)
    NativeDirectRegisteredApplicationStop::DirectRegisteredLedgerReservationRefused =>
      Some(DirectLedgerCapacityExceeded)
    // The capture and Checkpoint are saved by the Store. The final Review
    // reservation belongs to the waiting transaction. A failed rollback
    // still belongs to its original recovery owner.
    NativeLocalDirectFileEffectIssue::Review(
      Persistence(
        Store(Database(CapacityExceeded))
        | Review(Journal(PublicationObservation(Database(CapacityExceeded)))),
      ),
    )
    | NativeDirectRegisteredApplicationStop::DirectRegisteredCaptureRecordCapacityExceeded =>
      Some(ReviewStoreCapacityExceeded)
    NativeLocalDirectFileEffectIssue::Review(
      Persistence(Store(PayloadCreationRefused(cause))),
    ) => Some(ReviewPayloadCreationRefused(cause))
    NativeLocalFileEffectAcquisitionIssue::CatalogRefused(cause) =>
      registered_acquisition_refusal(cause).map(issue => SourceRefused(issue))
    NativeLocalDirectFileEffectIssue::Authority(
      SiteReadFailure(AccountDenied | DelegationUnavailable as issue),
    )
    | NativeLocalFileEffectAcquisitionIssue::SiteRefused(issue) =>
      Some(SourceRefused(issue))
    _ => None
  }
}

///|
fn NativeLocalFileEffectTerminalFailure::diagnostic(
  self : Self,
) -> (String, String) {
  match self {
    AccountDenied =>
      (@authorization.ACCOUNT_DENIED_CODE, "The Account denied the Effect")
    ReviewPreparationCapacityExceeded =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect review exceeded the Run's capacity.",
      )
    DirectLedgerCapacityExceeded =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect ledger exceeded the Run's capacity.",
      )
    ReviewStoreCapacityExceeded => {
      let (code, _) = @publication.unpublished_run_diagnostic()
      (code, "Saving the Effect review exceeded the Store capacity.")
    }
    ReviewPayloadCreationRefused(cause) => {
      let (code, _) = @publication.unpublished_run_diagnostic()
      let (_, message) = cause.diagnostic()
      (
        code,
        "The Store refused to create the Effect review payload. " + message,
      )
    }
    TargetRefused =>
      ("ACTQL_E_EFFECT_TARGET_REFUSED", "The Effect target was refused")
    TargetUnavailable =>
      (
        "ACTQL_E_EFFECT_TARGET_UNAVAILABLE", "The Effect target could not be prepared",
      )
    RetentionLimit =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect exceeded the Run's retained memory limit",
      )
    ExecutionLimit =>
      (
        "ACTQL_E_EXECUTION_LIMIT", "Preparing the Effect exceeded the Run's execution memory limit",
      )
    SourceRefused(issue) => issue.diagnostic()
    WriteValueRefused(refusal) =>
      (
        "ACTQL_E_EFFECT_WRITE_VALUE_REFUSED",
        "The Effect write refused field " +
        refusal.field +
        " (" +
        refusal.kind +
        ", expected " +
        refusal.expected_type +
        ")",
      )
  }
}

///|
/// Return the original Effect and Model children before writing their stopped
/// outcome. An approved Model claim can record a confirmed refusal before send
/// during Effect preparation, while its original Run and packet are current.
async fn[ScopeIssue] NativeLocalFileEffectWork::finish_failed_file_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  start : NativeValuesWorkStart,
  run : @local.ClientInstalledManagedRun,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  registered : NativeLocalRegisteredEffectPorts?,
  failure : Error,
) -> NativeClientSavedRunState? raise Error {
  // A physical dispatch or publication may already have committed. The
  // retained direct ledger owns recovery after this boundary.
  if failure is (DirectRegisteredApplication(_) | DirectRegisteredReceipts(_)) ||
    self._retained_direct_publication is Some(_) {
    raise failure
  }
  // A Read limit can also surface after attempting to install the waiting
  // state. Only the original Review clears this flag after known rollback.
  if failure
    is NativeLocalDirectFileEffectIssue::Review(
      Persistence(Original(OriginalResources(_))),
    ) &&
    (
      (self.source_review is Some(review) && review.waiting_attempted) ||
      models.any(work => {
        work.effect_review is Some(review) && review.waiting_attempted
      })
    ) {
    raise failure
  }
  let effect_failure = file_effect_terminal_failure(failure)
  // Original authorization, custody and unacknowledged Store mutations
  // remain with their existing owners.
  match failure {
    NativeLocalDirectFileEffectIssue::Authority(_) if effect_failure is None =>
      raise failure
    NativeLocalFileEffectModelIssue::Authority(_)
    | NativeLocalDirectFileEffectIssue::Journal(_)
    | NativeLocalDirectFileEffectIssue::Store(_)
    | NativeLocalFileEffectModelIssue::Store(_)
    | NativeLocalFileEffectModelIssue::Retention(_)
    | NativeLocalFileEffectModelIssue::Step(
      _,
      Original(_)
      | Account(_)
      | ForeignOriginal,
    )
    | NativeLocalFileEffectModelIssue::Work(
      Original(_)
      | Account(_)
      | ForeignOriginal,
    ) => raise failure
    NativeLocalDirectFileEffectIssue::Review(Persistence(_))
    | NativeDirectRegisteredApplicationStop::DirectRegisteredPreparation(_) if effect_failure
      is None => raise failure
    _ => ()
  }
  self.read_lifetime.stop()
  let targets_returned = match registered {
    Some(physical) =>
      @async.protect_from_cancel(async fn() { physical.target.return_targets() }) catch {
        _ => false
      }
    None => true
  }
  @async.protect_from_cancel(async fn() {
    for work in models {
      if work.terminal_evidence() is Some(AwaitingStop) {
        work.retire_cooperative_model_http() |> ignore
      }
    }
  }) catch {
    _ => ()
  }
  let inventory_failure = match failure {
    NativeLocalEffectPreviewIssue::DependencyInventoryPreparation(issue) =>
      Some(issue)
    _ => None
  }
  match
    self.retain_failed_file_effect_in_original_read(
      journal, policy, reference, operation, store, start, run, models, ports, targets_returned,
      effect_failure, inventory_failure,
    ) {
    Ok(None) => None
    Ok(Some((saved, stopped))) if stopped || saved.is_unpublished_terminal() =>
      Some(saved)
    Ok(_) => raise failure
    Err(Journal(Journal(AuthorizationDenied))) =>
      raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
    Err(recording) =>
      raise NativeLocalFileEffectUnrecordedFailure(failure, recording)
  }
}

///|
// Retain the identity of the only unsettled owner. Multiple unresolved
// children still mean unknown, but none can attest the stop of its siblings.
fn[T] unsettled_model_owner(
  works : Array[T],
  unresolved : (T) -> Bool,
) -> (Bool, T?) {
  let mut owner = None
  for work in works {
    if unresolved(work) {
      if owner is Some(_) {
        return (true, None)
      }
      owner = Some(work)
    }
  }
  (owner is Some(_), owner)
}

///|
priv enum NativeFileEffectFailureFinish {
  RefusedModelCapacity(
    NativeClientMockModelWork,
    @host.ClientCompiledRun,
    NativeModelTerminalEvidence,
  )
  SettledModelResume(
    NativeClientMockModelWork,
    NativeReturnedWorkModelScopes,
    String,
  )
  UnresolvedModelResume(NativeClientMockModelWork, String)
  ObserveEnteredModel(NativeClientMockModelWork)
  ObserveReturnedWork(
    NativeReturnedWorkOutcome,
    @publication.BoundModelHttpFailure?,
  )
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::return_failed_request(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Bool {
  ports.with_request(journal, () => {
    self.close_request(
      Some(run),
      models,
      arena=ports.arena,
      execution=ports.execution,
    )
    is Ok(true)
  }) catch {
    _ => false
  }
}

///|
/// Publish the failed observation on the same started Run. Preserve a Model
/// transport outcome before returning the physical children that prove it.
fn[ScopeIssue] NativeLocalFileEffectWork::retain_failed_file_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  start : NativeValuesWorkStart,
  run : @local.ClientInstalledManagedRun,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  targets_returned : Bool,
  effect_failure : NativeLocalFileEffectTerminalFailure?,
  inventory_failure : @local.ClientInstalledManagedRunIssue?,
) -> Result[
  (NativeClientSavedRunState, Bool)?,
  NativeLocalFileEffectFailureStateIssue,
] {
  let (principal, connection) = policy.subjects()
  guard journal.opening is JournalAcquired(host) else {
    return Err(Journal(Closed))
  }
  let source_pending = source_provider_outcome_unresolved(
    match (self.acquisition.unresolved_provider, effect_failure) {
      (Some(_) as original, _) => original
      (None, Some(SourceRefused(failure))) => Some(failure)
      (None, _) => None
    },
  )
  // A confirmed settlement refusal must not fall through to the
  // transport-unknown path if ownership or return cannot be proved.
  let (observed, owner) = unsettled_model_owner(models, work => {
    work.terminal_evidence() is Some(_)
  })
  let evidence = owner.bind(work => work.terminal_evidence())
  let model_scopes = capture_returned_work_model_scopes(
    start,
    models,
    journal,
    self.first.definition,
  )
  let dispatch_refusal = match evidence {
    Some(DispatchRefusal(reason)) => {
      if start is ResumedModelValuesStart(resumed) {
        guard self.resumed_model is Some((_, group)) &&
          owner is Some(work) &&
          physical_equal(group.claimed(), work) &&
          resumed.owner is CheckpointOwner(claim) &&
          work.claimed_model_resume() is Some(original) &&
          physical_equal(claim, original) else {
          return Err(Journal(Journal(CustodyLost)))
        }
      }
      Some(reason)
    }
    _ => None
  }
  if observed && evidence is None {
    return Err(Journal(Journal(CustodyLost)))
  }
  let at = (ports.clock)()
  let (unsettled_call, unfinished) = unsettled_model_owner(models, work => {
    // An authenticated unsent entry is not an unresolved provider attempt.
    work.has_unsettled_entered_call() &&
    !(evidence is Some(DispatchRefusal(_)) &&
    owner is Some(unsent) &&
    physical_equal(unsent, work))
  })
  let finish : NativeFileEffectFailureFinish = if !source_pending &&
    evidence is Some(SettlementCapacity | RawCapacity as capacity) {
    guard targets_returned &&
      owner is Some(work) &&
      self.first.model_compiled is Some(compiled) &&
      (match (start, self.resumed_model) {
        (FirstValuesStart(_), None) => true
        (ResumedModelValuesStart(_), Some((_, group))) =>
          physical_equal(work, group.claimed())
        _ => false
      }) else {
      return Err(Journal(Journal(CustodyLost)))
    }
    RefusedModelCapacity(work, compiled, capacity)
  } else if !source_pending &&
    dispatch_refusal is None &&
    start is ResumedModelValuesStart(resumed) &&
    (observed || (unsettled_call && model_scopes is None)) {
    guard self.resumed_model is Some((_, group)) &&
      targets_returned &&
      owner is Some(work) &&
      physical_equal(group.claimed(), work) &&
      resumed.owner is CheckpointOwner(claim) &&
      work.claimed_model_resume() is Some(original) &&
      physical_equal(claim, original) &&
      physical_equal(resumed.journal, host.journal) else {
      return Err(Journal(Journal(CustodyLost)))
    }
    if evidence is Some(SettledFailure(_)) {
      guard !unsettled_call && model_scopes is Some(scopes) else {
        return Err(Journal(Journal(CustodyLost)))
      }
      SettledModelResume(work, scopes, resumed.binding)
    } else {
      guard evidence is Some(UnknownResponse) &&
        unfinished is Some(active) &&
        physical_equal(active, work) else {
        return Err(Journal(Journal(CustodyLost)))
      }
      UnresolvedModelResume(work, resumed.binding)
    }
  } else if !source_pending &&
    (observed || model_scopes is None) &&
    unfinished is Some(work) {
    // Observe the admitted Entry before returning the child's own handles.
    ObserveEnteredModel(work)
  } else {
    let model_failure = match (owner, evidence) {
      (Some(work), Some(SettledFailure(_))) =>
        work
        .bind_stopped_http_failure(store, self.first.definition)
        .map(proof => Some(proof))
      _ => Ok(None)
    }
    let returned = targets_returned &&
      self.return_failed_request(journal, run, models, ports)
    if !returned && start is ResumedModelValuesStart(_) {
      return Err(Journal(Journal(CustodyLost)))
    }
    if source_pending ||
      unsettled_call ||
      !returned ||
      ((!observed || dispatch_refusal is Some(_)) && model_scopes is None) {
      ObserveReturnedWork(ExternalOutcomeUnconfirmed, None)
    } else {
      match model_failure {
        Ok(proof) => ObserveReturnedWork(ConfirmedWorkFailure, proof)
        Err(issue) => return Err(Journal(Journal(issue)))
      }
    }
  }
  // Exactly one choice of authority follows the original failure evidence.
  // The private Store binding confers no permission for unresolved outcomes.
  let selected = match finish {
    RefusedModelCapacity(_, _, _)
    | SettledModelResume(_, _, _)
    | ObserveReturnedWork(ConfirmedWorkFailure, _) =>
      operation.bind_returned_effect_failure_store(
        start,
        self.first,
        policy,
        store,
      )
    UnresolvedModelResume(_, _)
    | ObserveEnteredModel(_)
    | ObserveReturnedWork(ExternalOutcomeUnconfirmed, _) =>
      host.bind_original_run_publisher(
        operation,
        principal,
        connection,
        self.first.request,
        self.first.definition,
        policy.run_installation_name(),
        store,
        sdk_policy=policy.sdk_publication_store().map(_ => policy),
      )
  }
  guard selected is Ok(publisher) else {
    return selected.map(_ => None).map_err(issue => Publisher(issue))
  }
  let returned_source_credentials = self.acquisition.returned_source_credentials
  let (outcome, model_failure, stopped_http_entry) = match finish {
    RefusedModelCapacity(work, compiled, capacity) => {
      let effect = Some(self.first)
      let deferred = if capacity is SettlementCapacity {
        work.owns_refused_entry() &&
        selected_model_settlement_refusal(models, operation, publisher)
        is Some(refusal) &&
        operation.defer_model_settlement_refusal(
          publisher,
          reference,
          compiled,
          start,
          refusal,
          ports.clock,
          effect~,
          returned_source_credentials~,
        )
      } else {
        operation.defer_model_raw_capacity_refusal(
          publisher,
          reference,
          compiled,
          start,
          models,
          ports.clock,
          effect~,
          returned_source_credentials~,
        )
      }
      if deferred {
        return Ok(None)
      }
      return Err(Journal(Journal(CustodyLost)))
    }
    SettledModelResume(work, scopes, binding) => {
      guard publisher.store_binding == binding else {
        return Err(Journal(Journal(CustodyLost)))
      }
      let failure = match
        work.bind_stopped_http_failure(store, self.first.definition) {
        Ok(value) => value
        Err(issue) => return Err(Journal(Journal(issue)))
      }
      if journal.defer_returned_work_failure(
          operation,
          start,
          publisher,
          reference,
          @host.client_compiled_run_result_names(work.compiled),
          Some(scopes),
          SettledEffectModelFailure(self.first, failure),
          ports.clock,
          None,
          returned_source_credentials,
        ) {
        return Ok(None)
      }
      return Err(Journal(OriginalResourceScopePending))
    }
    UnresolvedModelResume(work, binding) => {
      guard publisher.store_binding == binding &&
        (ports.with_request(journal, () => {
          self.close_publication_children(Some(run)) is Ok(true)
        }) catch {
          _ => false
        }) else {
        return Err(Journal(Journal(CustodyLost)))
      }
      let stopped_at = (ports.clock)()
      guard @values.timestamp_epoch_milliseconds(stopped_at) is Some(now) else {
        return Err(Journal(Encoding))
      }
      return work
        .retain_http_terminal_in_original_read(
          publisher,
          reference,
          connection,
          stopped_at,
          now.to_double(),
          true,
          TerminalWorkStart(start),
          effect=Some(self.first),
          returned_source_credentials~,
        )
        .map(pair => Some((pair.1, true)))
        .map_err(issue => Journal(issue))
    }
    ObserveEnteredModel(work) => {
      let entered = work.stopped_single_file_model_entry(publisher)
      let returned = targets_returned &&
        self.return_failed_request(journal, run, models, ports)
      if !returned && start is ResumedModelValuesStart(_) {
        return Err(Journal(Journal(CustodyLost)))
      }
      let stopped = if returned {
        match entered {
          Ok(value) => value
          Err(issue) => return Err(Journal(Journal(issue)))
        }
      } else {
        None
      }
      (ExternalOutcomeUnconfirmed, None, stopped)
    }
    ObserveReturnedWork(outcome, model_failure) =>
      (outcome, model_failure, None)
  }
  let names = []
  let prepared = self._retained_prepared
  for index in 0..<@host.prepared_client_effect_result_count(prepared) {
    if @host.prepared_client_effect_result_name(prepared, index) is Some(name) {
      names.push(name)
    }
  }
  if outcome is ConfirmedWorkFailure &&
    (!observed || dispatch_refusal is Some(_)) &&
    model_scopes is Some(scopes) {
    let reason = match (effect_failure, dispatch_refusal) {
      (None, Some(refusal)) => EffectModelDispatchRefusal(self.first, refusal)
      _ => EffectRefusal(self.first, effect_failure, inventory_failure)
    }
    if journal.defer_returned_work_failure(
        operation,
        start,
        publisher,
        reference,
        names,
        Some(scopes),
        reason,
        ports.clock,
        None,
        returned_source_credentials,
      ) {
      return Ok(None)
    }
    return Err(Journal(OriginalResourceScopePending))
  }
  let execution_unknown = outcome is ExternalOutcomeUnconfirmed
  journal
  .retain_original_work_failure_in_original_read(
    start,
    publisher,
    reference,
    names,
    at,
    outcome~,
    effect_failure~,
    failure_message=if execution_unknown {
      None
    } else {
      inventory_failure.map(issue => {
        @publication.unpublished_run_diagnostic().1 +
        " [" +
        native_local_effect_dependency_inventory_detail(issue) +
        "]"
      })
    },
    model_failure~,
    stopped_http_entry~,
    stopped_effect=match start {
      ResumedModelValuesStart(_) => Some(self.first)
      _ => stopped_http_entry.map(_ => self.first)
    },
    returned_models=None,
    returned_source_credentials=if execution_unknown {
      []
    } else {
      self.acquisition.returned_source_credentials
    },
  )
  .bind(require_retained_work_failure)
  .map(saved => Some((saved, stopped_http_entry is Some(_))))
  .map_err(issue => Journal(issue))
}

///|
fn native_row_residual_failure(
  issue : @rows.RowHostIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    ResidualCapacity(refusal) => ResidualCapacity(refusal)
    Residual(Execution(Rows(_, LogicalRows(LiveValueLimit)))) =>
      ComputeCapacity("The Source residual exceeded its live value limit")
    Residual(cause) if source_compute_row_limit(cause) is Some(_) =>
      ComputeRowLimit
    Residual(Guard(InputRows | OutputRows) | CommonInputRows) => ComputeRowLimit
    Residual(
      Guard(
        MeasurementWork
        | Measurement(_, _, _, OutputLimit)
        | ValueBytes(_, _, _),
      ),
    ) =>
      ComputeCapacity(
        "The Source residual exceeded its value measurement limit",
      )
    Residual(Execution(InputLimit)) =>
      ComputeCapacity("The Source residual exceeded its execution input limit")
    Residual(ControlWorkLimit) =>
      ComputeCapacity("The Source residual exceeded its control work limit")
    _ => SourceUnavailable
  }
}
