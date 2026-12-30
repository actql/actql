///|
priv enum NativeRelationSourceCapture {
  RowCapture(@rows.RowSourceCapture)
  BorrowedCapture(@resident.ResidentOpenedSourceInput)
}

///|
priv enum NativeRelationFileSources {
  RestoredWhole(
    Array[@local.ClientAccountedSourceCapture],
    Array[NativeRecoveredModelFileSnapshot],
  )
  Managed(
    () -> Int32,
    (Int32) -> Result[NativeRelationSourceCapture, NativeClientSourceWorkIssue],
    () -> Bool,
  )
}

///|
priv enum NativeRelationFileExecutionPlan {
  ManagedSourceFileExecution(@execution.RetainedRowDecodeLimits, Int32, Int32)
  TerminalFileExecution(@resources.Ledger)
}

///|
struct NativeClientRelationFileWork {
  access : NativeLocalRelationOriginalAccess
  start : NativeValuesWorkStart
  prepared : @host.PreparedClientProgram
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  source : NativeRelationFileSources
  run : @strategy.CapturedDAG?
  mut source_usage : @resources.LedgerUsage
  mut execution : @local.LocalValuesExecution?
  compute : @native_engine.InstalledNativeComputeRun?
  plan : NativeRelationFileExecutionPlan
  entry : NativeClientRelationFileWorkEntry
  mut output_bridges : Array[@local.LocalValuesResultExport]?
  mut capture_times : (String, String)?
  mut whole_evidence : NativeRelationFileWholeEvidence?
  mut model_content : NativeCompletedFileModelContent?
  mut keyed_lookup : @host.ClientKeyedLookupInput?
  mut publication_original : (
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[String],
    String,
  )?
  mut publication : @local.ClientProgramPublication?
  mut identity_scan : @execution_query.CapturedSourceCellIdentityScan?
  mut publication_basis : (Int64, Int64)?
  mut publication_growing : Bool
  mut publication_identity_issue : NativeClientSourceWorkIssue?
  mut stopping : Bool
  mut placed_execution : Bool
  mut placed_producer_closers : Array[() -> Bool]?
  mut physical_children_closed : Bool
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
}

///|
/// Preserve the first failed original occurrence and its exact cleanup duty.
/// Retry closes only those children, without claiming or reopening any Work.
struct NativeClientRelationFileWorkFailure {
  issue : NativeClientSourceWorkIssue
  mut cleanup : (() -> Bool)?
  mut access : NativeLocalValuesOriginalAccess?
  entry : NativeClientRelationFileWorkEntry?
  mut failed_acquisition : NativeLocalFailedSourceWork?
  failed_initial_model : NativeClientWorkFirstStart?
  model_start : NativeValuesWorkStart?
}

///|
pub fn NativeClientRelationFileWorkFailure::issue(
  self : NativeClientRelationFileWorkFailure,
) -> NativeClientSourceWorkIssue {
  self.issue
}

///|
pub fn NativeClientRelationFileWorkFailure::close(
  self : NativeClientRelationFileWorkFailure,
) -> Bool {
  if self.cleanup is Some(_) || self.access is Some(_) {
    guard self.entry is Some(entry) &&
      entry.used &&
      entry.arena.matches_business_scope(true) else {
      return false
    }
    if !values_original_cleanup_entered(self.access) {
      return false
    }
  }
  if self.cleanup is Some(cleanup) && !cleanup() {
    return false
  }
  self.cleanup = None
  if self.issue is Open(_, failure) &&
    !@remote_output.retry_native_remote_standard_input_failure_cleanup(failure) {
    return false
  }
  if self.entry is Some(entry) {
    if entry.used {
      if !entry.arena.finish_business_cleanup() {
        return false
      }
    } else if !entry.cancel_unclaimed_in_original_read() {
      return false
    }
  }
  self.access = None
  native_file_work_observe(5)
  true
}

///|
// The failed Source-backed work supplies its original start only after
// physical cleanup. The caller still owns the loan and original Read.
fn NativeClientRelationFileWorkFailure::take_closed_acquisition(
  self : Self,
) -> NativeLocalFailedSourceWork? {
  guard self.failed_acquisition is Some({ placed: false, .. } as original) &&
    self.close() else {
    return None
  }
  self.failed_acquisition = None
  Some(original)
}

///|
fn relation_file_work_failure(
  issue : NativeClientSourceWorkIssue,
  access~ : NativeLocalValuesOriginalAccess? = None,
  cleanup~ : (() -> Bool)? = None,
  entry~ : NativeClientRelationFileWorkEntry? = None,
  failed_acquisition~ : NativeLocalFailedSourceWork? = None,
  failed_initial_model~ : NativeClientWorkFirstStart? = None,
  model_start~ : NativeValuesWorkStart? = None,
) -> NativeClientRelationFileWorkFailure {
  {
    issue,
    access,
    cleanup,
    entry,
    failed_acquisition,
    failed_initial_model,
    model_start,
  }
}

///|
fn NativeClientRelationFileWork::require_current(
  self : NativeClientRelationFileWork,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if !self.entry.arena.matches_business_scope(false) {
    return self.entry.unavailable_current
  }
  self.require_bound_source_current(observe_fresh_run~)
}

///|
// Only the retained publication service uses this cut. Its Journal/Store
// callbacks also run after the caller has returned the SAME business borrower
// to its original Read. No execution, export or cleanup entry changes scope.
fn NativeClientRelationFileWork::require_publication_current(
  self : NativeClientRelationFileWork,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if !self.entry.arena.matches_publication_scope() {
    return self.entry.unavailable_current
  }
  self.require_bound_source_current()
}

///|
fn NativeClientRelationFileWork::require_bound_source_current(
  self : NativeClientRelationFileWork,
  observe_fresh_run~ : Bool = false,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if self.stopping ||
    !relation_file_prepared_binding_current(
      self.start.journal(),
      self.start.request(),
      self.prepared,
      self.compiled,
      self.definition,
    ) {
    return Err(OriginalRunNotCurrent)
  }
  if self.access.base.primary is Some(issue) {
    return Err(OriginalOperation(issue))
  }
  match
    self.start
    .journal()
    .validate_prepared_run_binding(
      self.start.request(),
      self.prepared,
      self.compiled,
      self.definition,
    ) {
    Err(issue) => return Err(Journal(issue))
    Ok(_) => ()
  }
  self.access.base
  .require_work_current(
    self.start,
    source=self.access.source,
    observe_fresh_run~,
  )
  .map_err(issue => OriginalOperation(issue))
}

///|
pub fn NativeClientRelationFileWork::close(
  self : NativeClientRelationFileWork,
) -> Bool {
  self.close_children() && self.entry.arena.finish_business_cleanup()
}

///|
fn NativeClientRelationFileWork::close_children(self : Self) -> Bool {
  if !self.entry.arena.matches_business_scope(true) {
    return false
  }
  self.stopping = true
  if self.publication_growing || !self.access.base.cleanup_entered() {
    return false
  }
  self.close_export()
  if self.identity_scan is Some(scan) {
    if !@execution_query.cancel_captured_source_cell_identity(scan) {
      return false
    }
    self.identity_scan = None
  }
  self.whole_evidence = None
  self.publication_original = None
  self.publication = None
  self.publication_basis = None
  self.publication_identity_issue = None
  self.close_physical_children()
}

///|
// After every Pure Result is sealed, the same physical cleanup can finish
// without retiring the publication's original Read or submission authority.
fn NativeClientRelationFileWork::retire_sealed_file_execution(
  self : Self,
) -> Bool {
  self.execution is Some(_) &&
  self.entry.arena.matches_business_scope(true) &&
  self.access.base.cleanup_entered() &&
  self.close_physical_children()
}

///|
fn NativeClientRelationFileWork::retain_placed_file_producer(
  self : Self,
  close : () -> Bool,
) -> Unit {
  if self.placed_producer_closers is Some(held) {
    held.push(close)
  } else {
    self.placed_producer_closers = Some([close])
  }
}

///|
fn NativeClientRelationFileWork::close_placed_file_producers(
  self : Self,
) -> Bool {
  if self.placed_producer_closers is Some(held) {
    // The execution has returned the dependent Transfers. Each remaining
    // producer can now return its own dispatch independently.
    if !close_managed_file_children(held) {
      return false
    }
    self.placed_producer_closers = None
  }
  true
}

///|
fn NativeClientRelationFileWork::close_physical_children(self : Self) -> Bool {
  if self.physical_children_closed {
    return true
  }
  let ports_closed = match self.execution {
    Some(execution) => execution.close()
    None if self.plan is TerminalFileExecution(_) &&
      self.access.source is ManagedWholeRelationFiles(owner, _, _) =>
      @local.cleanup_installed_managed_terminal_serialization(owner) is Ok(true)
    None =>
      match self.access.source {
        ManagedRelationFiles(owner, _, _) =>
          @local.retire_installed_query_capture_ports(
            owner,
            self.prepared,
            self.start.request(),
          )
        ManagedWholeRelationFiles(owner, _, _) =>
          @local.retire_installed_whole_source_ports(
            owner,
            self.prepared,
            self.start.request(),
          )
        _ => false
      }
  }
  self.physical_children_closed = ports_closed &&
    self.close_placed_file_producers() &&
    (match self.source {
      RestoredWhole(sources, _) => close_recovered_whole_file_captures(sources)
      Managed(_, _, close_sources) =>
        close_sources() &&
        (match self.access.source {
          ManagedRelationFiles(_, _, _) =>
            retire_managed_relation_file_ports(self.access, self.prepared)
          _ => true
        })
    })
  self.physical_children_closed
}
