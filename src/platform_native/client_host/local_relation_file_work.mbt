///|
priv enum NativeRelationSourceCapture {
  RowCapture(@rows.RowSourceCapture)
  CatalogCapture(@resident.ResidentOpenedSourceInput)
}

///|
priv enum NativeRelationFileSources {
  Single(@row_file.NativeRelationFileCapture)
  RestoredWhole(
    Array[@local.ClientAccountedSourceCapture],
    Array[@local.ClientWholeSourceSnapshot],
  )
  Managed(
    () -> Int32,
    (Int32) -> Result[NativeRelationSourceCapture, NativeClientSourceWorkIssue],
    () -> Bool,
  )
}

///|
priv enum NativeRelationFileExecutionPlan {
  QueryFileExecution(@local.ClientLocalRequirements)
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
) -> NativeClientRelationFileWorkFailure {
  { issue, access, cleanup, entry, failed_acquisition, failed_initial_model, }
}

///|
// A quote is DATA, not a reservation or permission. Compare every simultaneous
// dimension against this already-installed original Ledger's remaining supply.
fn relation_file_inventory_available(
  ledger : @resources.Ledger,
  source : @resources.LedgerLimits,
  compute : @resources.LedgerLimits,
) -> Bool {
  // Common counts the whole graph's attempts/holdings, including Source
  // task zero. Its byte quote covers only the suffix. Add the Source bytes
  // and transfer, without inventing a second Source task reservation.
  if source.attempts != 1 ||
    source.holdings != 1 ||
    compute.attempts < 2 ||
    compute.holdings < 2 {
    return false
  }
  guard @resources.add_ledger_limits(
      { ..source, attempts: 0, holdings: 0, },
      compute,
    )
    is Some(required) else {
    return false
  }
  let limits = @resources.ledger_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  required.planning_work <= limits.planning_work - usage.planning_work &&
  required.attempts <=
  limits.attempts - usage.attempts - usage.reserved_attempts &&
  required.holdings <= limits.holdings - usage.holdings &&
  required.transfer_bytes <=
  limits.transfer_bytes -
  usage.transferred_bytes -
  usage.uncertain_transfer_bytes -
  usage.reserved_transfer_bytes &&
  required.retained_bytes <=
  limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes &&
  required.execution_bytes <=
  limits.execution_bytes - usage.reserved_execution_bytes
}

///|
/// Internal installed-Host assembly of one declared relation-file Source and
/// real Common Compute suffix. The coordinator already admitted this exact
/// business execution and the original Submission/Run under its captured Read.
/// This entry takes no caller Ledger or Allow and never enables CLI admission.
/// Paths are selected Host data, not a replacement immutable installation.
pub fn NativeLocalHostConnection::open_original_relation_file_source_work(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  entry : NativeClientRelationFileWorkEntry,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  requirements : @local.ClientLocalRequirements,
  occurrence : String,
  quantum : Int32,
  max_rounds : Int32,
) -> Result[NativeClientRelationFileWork, NativeClientRelationFileWorkFailure] {
  guard entry.file_input is Some((selection, source_limits)) else {
    return entry.unavailable
  }
  let ledger = match entry.take_entered_ledger(self, operation) {
    Some(value) => value
    None => return entry.unavailable
  }
  let access = entry.access.unwrap()
  let original = entry.original
  // The nominal once-only take above established this same live payload.
  let (prepared, compiled, definition) = entry.payload.unwrap()
  let request = access.base.request
  let execution = match operation.receiver.domain {
    StoreBusinessDomain(value) => value
    StoreRunObservationDomain => return entry.unavailable
  }
  let unstarted = (issue : NativeClientSourceWorkIssue) => {
    relation_file_work_failure(
      issue,
      access=Some(access.base),
      entry=Some(entry),
    )
  }
  if !access.current() {
    return Err(
      unstarted(
        OriginalOperation(access.base.primary.unwrap_or(AuthorizationDenied)),
      ),
    )
  }
  // Recheck immediately after original Read current: that exchange could
  // invalidate or replace correspondence. Never rebuild the cache in business.
  if !relation_file_prepared_binding_current(
      self.journal,
      request,
      prepared,
      compiled,
      definition,
    ) {
    return Err(unstarted(OriginalRunNotCurrent))
  }
  match
    self.journal.validate_prepared_run_binding(
      request, prepared, compiled, definition,
    ) {
    Err(issue) => return Err(unstarted(Journal(issue)))
    Ok(_) => ()
  }
  // The exact requirements owner already rejected Graph carriers before
  // construction. matches below binds that immutable prepared graph, so do not
  // repeat its allocating task/input scan in this business preflight.
  if quantum <= 0 ||
    max_rounds <= 0 ||
    @host.prepared_client_acquisition_count(prepared) != 1 ||
    @strategy.graph_captured_prefix(@host.prepared_client_graph(prepared)) != 1 ||
    @strategy.graph_result_count(@host.prepared_client_graph(prepared)) <= 0 ||
    @strategy.graph_program_has_effects(@host.prepared_client_graph(prepared)) ||
    @host.client_compiled_run_has_infers(compiled) {
    return Err(unstarted(Configuration))
  }
  guard access.source is RelationFile(declaration, requirement, acquisition) &&
    requirements.matches(
      prepared, installed_contracts, values_body, fragment_body, ordered_body,
    ) &&
    @host.client_query_requirement_matches_program(prepared, 0, 0, requirement) else {
    return Err(unstarted(Configuration))
  }
  match access.lookup() {
    Ok(Retained(record)) if @publication.publication_contract_identity(
        record.definition,
      ) ==
      @publication.publication_contract_identity(definition) &&
      !record.physical_start_claimed &&
      !record.cancellation_requested() &&
      record.checkpoint is None => ()
    Ok(_) => return Err(unstarted(NeedsOriginalReconciliation))
    Err(issue) => return Err(unstarted(OriginalOperation(issue)))
  }
  let source_inventory = match
    @row_file.native_relation_file_capture_limits(
      declaration, requirement, acquisition, selection, source_limits,
    ) {
    Err(issue) => return Err(unstarted(RelationFile(issue)))
    Ok(value) => value
  }
  guard entry.arena.owns_only_control() &&
    requirements.simultaneous_limits() is Some(compute_inventory) &&
    relation_file_inventory_available(
      ledger, source_inventory, compute_inventory,
    ) else {
    return Err(unstarted(Configuration))
  }
  let start = match access.claim() {
    Err(issue) => return Err(unstarted(OriginalOperation(issue)))
    Ok(value) => value
  }
  match access.require_start_current(start) {
    Err(issue) => return Err(unstarted(OriginalOperation(issue)))
    Ok(_) => ()
  }
  let opened = @row_file.prepare_native_relation_file_capture(
    original.host,
    execution,
    declaration,
    requirement,
    acquisition,
    occurrence,
    selection,
    source_limits,
  )
  let source = match opened {
    Err(failure) =>
      return Err(
        relation_file_work_failure(
          RelationFile(failure.issue()),
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => failure.retry_cleanup() is Ok(true)),
        ),
      )
    Ok(value) => value
  }
  let source_cleanup = () => source.close() is Ok(true)
  let acquisition_cleanup = () => {
    source.close_with_input_cleanup(@local.whole_file_current_work())
    is Ok(true)
  }
  match access.advance_file_acquisition(start, source, quantum, max_rounds) {
    Err(issue) =>
      return Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(acquisition_cleanup),
        ),
      )
    Ok(_) => ()
  }
  let source_usage = @resources.ledger_usage(ledger)
  match access.require_start_current(start, observe_fresh_run=true) {
    Err(issue) =>
      return Err(
        relation_file_work_failure(
          OriginalOperation(issue),
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(acquisition_cleanup),
        ),
      )
    Ok(_) => ()
  }
  let capture = match source.capture() {
    Err(issue) =>
      return Err(
        relation_file_work_failure(
          RelationFile(issue),
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(acquisition_cleanup),
        ),
      )
    Ok(value) => value
  }
  let input = match @rows.row_capture_source(capture) {
    Err(issue) =>
      return Err(
        relation_file_work_failure(
          CaptureIdentity(issue),
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(acquisition_cleanup),
        ),
      )
    Ok(value) => value
  }
  let setup = match
    @local.open_captured_local_retained_host_on_ledger(
      prepared,
      input,
      ledger,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      requirements=Some(requirements),
    ) {
    Some(value) => value
    None =>
      return Err(
        relation_file_work_failure(
          Configuration,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(source_cleanup),
        ),
      )
  }
  let run = @driver.dispatch_driver_run(@builtin.configured_host_driver(setup))
  let computed = match
    @local.execute_captured_local_tasks_guarded(
      setup,
      capture,
      requirements,
      quantum,
      max_rounds,
      () => access.require_execution_current(start) is Ok(_),
      cleanup_ready=Some(() => access.base.cleanup_entered()),
    ) {
    Err(failure) =>
      return Err(
        relation_file_work_failure(
          match access.base.primary {
            Some(issue) => OriginalOperation(issue)
            None =>
              LocalExecution(
                @local.local_values_execution_failure_issue(failure),
              )
          },
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => {
            @local.retry_local_values_execution_failure_cleanup(failure) &&
            source_cleanup()
          }),
        ),
      )
    Ok(value) => value
  }
  let owner : NativeClientRelationFileWork = {
    access,
    start: FirstValuesStart(start),
    prepared,
    compiled,
    definition,
    source: Single(source),
    run: Some(run),
    compute: None,
    source_usage,
    execution: Some(computed),
    placed_producer_closers: None,
    physical_children_closed: false,
    returned_source_credentials: [],
    plan: QueryFileExecution(requirements),
    entry,
    output_bridges: None,
    capture_times: None,
    whole_evidence: None,
    keyed_lookup: None,
    publication_original: None,
    publication: None,
    identity_scan: None,
    publication_basis: None,
    publication_growing: false,
    publication_identity_issue: None,
    stopping: false,
    placed_execution: false,
  }
  match owner.require_current() {
    Err(issue) =>
      return Err(
        relation_file_work_failure(
          issue,
          access=Some(access.base),
          entry=Some(entry),
          cleanup=Some(() => owner.close()),
        ),
      )
    Ok(_) => ()
  }
  Ok(owner)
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
      self.access.source is ManagedWholeRelationFiles(owner, _) =>
      @local.cleanup_installed_managed_terminal_serialization(owner) is Ok(true)
    None =>
      match self.access.source {
        ManagedRelationFiles(owner, _) =>
          @local.retire_installed_query_capture_ports(
            owner,
            self.prepared,
            self.start.request(),
          )
        ManagedWholeRelationFiles(owner, _) =>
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
      Single(source) => source.close() is Ok(true)
      RestoredWhole(sources, _) => close_recovered_whole_file_captures(sources)
      Managed(_, _, close_sources) =>
        close_sources() &&
        (match self.access.source {
          ManagedRelationFiles(_, _) =>
            retire_managed_relation_file_ports(self.access, self.prepared)
          _ => true
        })
    })
  self.physical_children_closed
}
