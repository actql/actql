///|
pub(all) enum NativeClientSourceWorkIssue {
  Configuration
  FileWorkSourceBinding
  FileWorkControlQuote
  FileWorkEntry(@arena.InstalledArenaNonModelWorkEntryIssue)
  FileWorkPreparedCapacity(@resources.ImportedChildLedgerIssue)
  OriginalOperation(NativeClientValuesWorkIssue)
  RelationFile(@row_file.NativeRelationFileIssue)
  LocalExecution(@local.LocalValuesExecutionIssue)
  InstalledRun(@local.ClientInstalledManagedRunIssue)
  InstalledRead(@local.ClientInstalledSourceReadIssue)
  InstalledCapture(@local.ClientInstalledCaptureHostIssue)
  RestoredSourceCapture(@local.ClientSourceCaptureIssue)
  SourceEvidence(@rows.RowHostIssue)
  KeyedSource(@host.ClientKeyedRequestIssue)
  SiteReadFailure(NativeLocalSourceReadFailure)
  InputLogical(@host.ClientCapturedSourceLogicalIssue)
  Preparation(@local.ClientClosedValuesPreparationIssue)
  LocalExport(@local.LocalValuesResultExportIssue)
  WholeModelProducerExport(@local.LocalWholeUnitResultExportIssue)
  WholeModelOutcomeExport(@execution.CompletedExportIssue)
  ModelContent(NativeTerminalContentIssue)
  CaptureIdentity(@execution_query.CapturedSourceIssue)
  AuthorizationDenied
  Normalization(@host.ClientLocalNormalizationIssue)
  CancelledBeforeStart
  NeedsOriginalReconciliation
  OriginalRunNotCurrent
  Journal(NativeClientRunJournalIssue)
  Work(@resident.ResidentSourceComputeIssue)
  Observation(@resident.ResidentSourcePublicationObservationIssue)
  Invocation(@publication.RunEvidenceValueIssue)
  Open(
    @resident.ResidentSourceComputeIssue,
    @remote_output.NativeRemoteStandardInputFailure,
  )
}

///|
priv enum NativeClientWorkStartOrigin {
  // The revision and optional Task material CID come from the same
  // acknowledged physical start and its retained Run record.
  FirstPhysicalStart(Int64, String?)
  ObservedModelTerminal
  TargetReadContinuation(NativeLocalTargetReadClaim)
  ModelEffectContinuation(NativeLocalModelEffectClaim)
}

///|
// Operational evidence of the original physical start. A recovery Read can
// observe its saved revision for the same failure Write. The acknowledged
// revision identifies the first-start CAS for the live owner's dispatch plan.
// A recovered row still supplies no lease, resume claim or right to send.
struct NativeClientWorkFirstStart {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  definition_cid : String
  origin : NativeClientWorkStartOrigin
  mut target_reads : NativeLocalEffectReadPermits?
  mut observed_revision : Int64
}

///|
fn NativeClientWorkFirstStart::first_physical_start_revision(
  self : Self,
) -> Int64? {
  match self.origin {
    FirstPhysicalStart(revision, _) => Some(revision)
    _ => None
  }
}

///|
fn NativeClientWorkFirstStart::target_claim(
  self : Self,
) -> NativeLocalTargetReadClaim? {
  match self.origin {
    TargetReadContinuation(claim) if !(claim.source_handoff
      is SourceHandoffRecorded) => Some(claim)
    _ => None
  }
}

///|
fn NativeClientWorkFirstStart::recorded_source_handoff(self : Self) -> Bool {
  self.origin
  is TargetReadContinuation({ source_handoff: SourceHandoffRecorded, .. })
}

///|
fn NativeClientWorkFirstStart::pending_source_handoff(
  self : Self,
) -> (NativeLocalTargetReadClaim, NativePendingSourceReadHandoff)? {
  match self.origin {
    TargetReadContinuation(
      { source_handoff: ReadySourceHandoff(original), .. } as claim,
    ) => Some((claim, original))
    _ => None
  }
}

///|
fn NativeClientWorkFirstStart::acknowledge_source_handoff(
  self : Self,
  claim : NativeLocalTargetReadClaim,
  revision : Int64,
) -> Unit {
  claim.source_handoff = SourceHandoffRecorded
  self.observed_revision = revision
}

///|
pub fn claim_native_client_retained_work_first_start(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
) -> Result[NativeClientWorkFirstStart, NativeClientSourceWorkIssue] {
  claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => native_source_work_authorization(current_authorization()),
    NoPendingSourceInventory,
    operations=standalone_journal_access(journal.database),
  )
}

///|
fn native_source_work_authorization(
  allowed : Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if allowed {
    Ok(())
  } else {
    Err(AuthorizationDenied)
  }
}

///|
fn NativeClientRunJournal::original_run_cleanup_observer(
  self : Self,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> ((@resources.LedgerLimits, @resources.LedgerUsage) -> Unit)? {
  guard self.cleanup_observer is Some(observe) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return None
  }
  let scope = @host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  Some((limits, usage) => {
    observe(namespace_id, scope, definition_cid, limits, usage)
  })
}

///|
fn NativeClientRunJournal::observe_managed_work_cleanup(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Unit {
  if self.original_run_cleanup_observer(request, definition) is Some(observe) {
    @local.observe_installed_managed_run_retirement(managed, ledger => {
      observe(@resources.ledger_limits(ledger), @resources.ledger_usage(ledger))
    })
  }
}

///|
fn claim_native_client_retained_work_first_start_with_operations(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Result[Unit, NativeClientSourceWorkIssue],
  sources : NativeFirstStartSources,
  operations~ : NativeClientJournalOperationAccess,
  debug_start~ : (NativeDebugEntry, Int64, @host.ClientJournalPhysicalMutation)? = None,
) -> Result[NativeClientWorkFirstStart, NativeClientSourceWorkIssue] {
  let reads = Some(operations.reads)
  // Recheck after callbacks and each durable boundary. A reservation alone
  // cannot authorize acquisition, and a false claim never opens another owner.
  if current_authorization() is Err(issue) {
    return Err(issue)
  }
  // The Debug entry already reserved this dispatch. Its command belongs
  // to the physical claim Write, never to a separate reservation Write.
  if debug_start is None {
    match journal.reserve_dispatch_with_operations(request, true, operations~) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    if current_authorization() is Err(issue) {
      return Err(issue)
    }
  }
  let physical_start_revision = match
    journal.claim_physical_start_action(
      request,
      true,
      sources,
      operations~,
      debug_start~,
    ) {
    Ok(PhysicalStartClaimed(revision)) => revision
    Ok(PhysicalStartCancelled) => return Err(CancelledBeforeStart)
    Ok(PhysicalStartUnavailable) => return Err(NeedsOriginalReconciliation)
    Err(issue) => return Err(Journal(issue))
  }
  if current_authorization() is Err(issue) {
    return Err(issue)
  }
  // A callback may observe or admit cancellation itself. Confirm the original
  // retained start/fence facts after that callback, before opening acquisition.
  match journal.lookup_with_reads(request, true, reads~) {
    Ok(Retained(record)) if record.physical_start_claimed &&
      !record.cancellation_requested() &&
      record.checkpoint is None => {
      let definition_cid = @publication.publication_contract_identity(
        record.definition,
      )
      if journal.authorization_observer is Some(observe) &&
        @publication.run_definition_namespace(record.definition)
        is Some(namespace_id) {
        observe(
          namespace_id,
          @host.client_request_authority_scope_cid(request),
          definition_cid,
        )
      }
      Ok({
        journal,
        request,
        definition_cid,
        origin: FirstPhysicalStart(
          physical_start_revision,
          record.task_materials_cid,
        ),
        target_reads: None,
        observed_revision: record.revision,
      })
    }
    Ok(_) => Err(NeedsOriginalReconciliation)
    Err(issue) => Err(Journal(issue))
  }
}

///|
// This observes the same original start responsibility; it never mints a
// replacement token from retained flags. A later Checkpoint owns continuation.
fn NativeClientWorkFirstStart::observe_original_claim(
  self : NativeClientWorkFirstStart,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current : () -> Result[Unit, NativeClientSourceWorkIssue],
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
) -> Result[NativeClientRunRecord, NativeClientSourceWorkIssue] {
  if !physical_equal(self.journal, journal) ||
    !(@host.client_request_identity_relation(self.request, request)
    is @host.SameRequest) {
    return Err(Journal(ForeignRun))
  }
  if current() is Err(issue) {
    return Err(issue)
  }
  let record = match
    journal.lookup_with_reads(request, true, reads~, observe_fresh_run~) {
    Ok(Retained(record)) => record
    Ok(_) => return Err(NeedsOriginalReconciliation)
    Err(issue) => return Err(Journal(issue))
  }
  if self.matches_original_claim(record) {
    Ok(record)
  } else {
    Err(NeedsOriginalReconciliation)
  }
}

///|
fn NativeClientWorkFirstStart::matches_original_claim(
  self : Self,
  record : NativeClientRunRecord,
) -> Bool {
  record.physical_start_claimed &&
  self.owns_execution(record) &&
  @publication.publication_contract_identity(record.definition) ==
  self.definition_cid
}

///|
fn NativeClientWorkFirstStart::require_current(
  self : NativeClientWorkFirstStart,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current : () -> Bool,
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  self.require_current_with_authorization(
    journal,
    request,
    () => native_source_work_authorization(current()),
    reads~,
    observe_fresh_run~,
  )
}

///|
fn NativeClientWorkFirstStart::require_current_with_authorization(
  self : Self,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current : () -> Result[Unit, NativeClientSourceWorkIssue],
  reads~ : NativeClientJournalReadAccess?,
  observe_fresh_run~ : Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  self
  .observe_original_claim(journal, request, current, reads~, observe_fresh_run~)
  .bind(record => {
    if record.cancellation_requested() {
      Err(NeedsOriginalReconciliation)
    } else {
      Ok(())
    }
  })
}

///|
/// Project the local Source failure without exposing the physical receiver.
pub fn NativeClientSourceWorkIssue::resident_failure_suffix(
  self : Self,
) -> String? {
  let issue = match self {
    Open(issue, _) | Work(issue) => issue
    _ => return None
  }
  Some(
    match issue {
      UnsupportedGraph => ":graph"
      Source(Acquisition(InvalidContracts)) => ":contracts"
      Source(Acquisition(Candidate | Selection)) => ":acquisition-candidate"
      Source(Binding(_)) => ":binding"
      Source(_) => ":source"
      Acquisition(_) => ":acquisition"
      Execution(_) => ":execution"
      Capture => ":capture"
      RetainedInput(_) => ":retained-input"
      Run(_) => ":run"
      Dispatch(InvalidConfiguration) => ":dispatch-configuration"
      Dispatch(_) => ":dispatch"
      Compute(_) => ":compute"
      Capacity(ExecutionLimit) => ":execution-limit"
      Capacity(RetentionLimit) => ":retention-limit"
      Capacity(_) => ":capacity"
      ObservationUnrecorded(_) => ":observation"
      _ => ""
    },
  )
}
