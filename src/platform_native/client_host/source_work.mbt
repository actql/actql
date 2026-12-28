///|
/// A Local connection to the existing Native acquisition/Compute owner. It
/// carries the original request guard; it is not a scheduler, Run lifecycle,
/// approval owner, or execution continuation. Configurations are Host-owned.
struct NativeClientSourceWork {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  owner : @resident.ResidentSourceCompute
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  capture_started_at : String
  capture_completed_at : Ref[String?]
  current_authorization : () -> Bool
  original_current : (() -> Result[Unit, NativeClientSourceWorkIssue])?
  original_entry : NativeLocalResidentSourceEntry?
  decision_store : @publication_store.Store?
  mut captured_outputs : @local.LocalValuesExecution?
  mut captured_failure : @local.LocalValuesExecutionFailure?
  captured_exports : Array[@local.LocalValuesResultExport]
  original_start : NativeClientWorkFirstStart?
  local_normalization : (
    @host.PreparedClientProgram,
    @host.ClientLocalNormalization,
  )?
}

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
/// The standard Local CLI profile obtains its journal from the original
/// checked preparation before any start claim or Source I/O. Reuse the same
/// physical Source/Compute owner below; a completion outside this installed
/// profile is never permission to fabricate an empty audit.
pub fn open_native_client_local_source_work(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  configuration : @resident.ResidentSourceComputeConfiguration,
  occurrence : String,
  current_time : () -> String,
  current_authorization : () -> Bool,
  observe? : (@resident.ResidentSourceComputeEvent) -> Bool,
  inputs? : @resident.ResidentPreparedSourceInputs,
  authorize_source? : (String) -> Bool,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  if !current_authorization() {
    return Err(AuthorizationDenied)
  }
  match
    journal.validate_prepared_run_binding(
      request, prepared, compiled, definition,
    ) {
    Err(issue) => return Err(Journal(issue))
    Ok(_) => ()
  }
  let normalization = match
    @host.issue_prepared_client_local_normalization(prepared) {
    Ok(value) => value
    Err(issue) => return Err(Normalization(issue))
  }
  open_native_client_source_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    configuration,
    occurrence,
    current_time,
    current_authorization,
    observe?,
    inputs?,
    authorize_source?,
  ).map(work => {
    // This projection retains the same physical owner and original Run. No
    // acquisition, task, reservation or cleanup handle is duplicated.
    ..work,
    local_normalization: Some((prepared, normalization)),
  })
}

///|
fn claim_native_client_work_start(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  current_authorization : () -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  if !current_authorization() {
    return Err(AuthorizationDenied)
  }
  // bind_run checks exact intent, compiled owner and Run identity; replay may
  // retrieve the same binding but cannot select a replacement Run definition.
  match journal.bind_run(request, prepared, compiled, definition, true) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  claim_native_client_retained_work_start(
    journal, request, current_authorization,
  )
}

///|
/// The family-specific caller has checked and retained the original Run.
/// Acquisition and Effect computation share these exact reservation/start
/// facts; this helper never constructs a Run or a replacement continuation.
fn claim_native_client_retained_work_start(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  claim_native_client_retained_work_first_start(
    journal, request, current_authorization,
  ).map(_ => ())
}

///|
priv enum NativeClientWorkStartOrigin {
  FirstPhysicalStart(Int64)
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
    FirstPhysicalStart(revision) => Some(revision)
    _ => None
  }
}

///|
fn NativeClientWorkFirstStart::target_claim(
  self : Self,
) -> NativeLocalTargetReadClaim? {
  match self.origin {
    TargetReadContinuation(claim) => Some(claim)
    _ => None
  }
}

///|
fn claim_native_client_retained_work_first_start(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
) -> Result[NativeClientWorkFirstStart, NativeClientSourceWorkIssue] {
  claim_native_client_retained_work_first_start_with_operations(
    journal,
    request,
    () => native_source_work_authorization(current_authorization()),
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
fn NativeClientWorkFirstStart::observe_managed_work_cleanup(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  definition : @publication.PublicationContract,
) -> Unit {
  if self.journal.cleanup_observer is Some(observe) &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) {
    let scope = @host.client_request_authority_scope_cid(self.request)
    let definition_cid = self.definition_cid
    @local.observe_installed_managed_run_retirement(managed, ledger => {
      observe(namespace_id, scope, definition_cid, ledger)
    })
  }
}

///|
fn claim_native_client_retained_work_first_start_with_operations(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Result[Unit, NativeClientSourceWorkIssue],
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
        origin: FirstPhysicalStart(physical_start_revision),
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
  if record.physical_start_claimed &&
    self.owns_execution(record) &&
    @publication.publication_contract_identity(record.definition) ==
    self.definition_cid {
    Ok(record)
  } else {
    Err(NeedsOriginalReconciliation)
  }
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
/// Start the original checked single-Source linear Program in this process.
/// This acquires/executes through existing Native owners, without a Coordinator
/// or transport dispatch. The caller must have adopted trusted configuration,
/// authenticated the original Submission and supplied current Run/Source
/// authority. Configuration must be the original selected mapping retained
/// with that Run, not a replacement from current Host settings; this physical
/// connection does not itself persist installation context. No path or grant
/// is extracted from the Program. Once a physical
/// claim exists, reopening this constructor is forbidden, including after an
/// acquisition failure or lost reply; the original work must be reconciled.
pub fn open_native_client_source_work(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  configuration : @resident.ResidentSourceComputeConfiguration,
  occurrence : String,
  current_time : () -> String,
  current_authorization : () -> Bool,
  observe? : (@resident.ResidentSourceComputeEvent) -> Bool,
  inputs? : @resident.ResidentPreparedSourceInputs,
  authorize_source? : (String) -> Bool,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  if !current_authorization() {
    return Err(AuthorizationDenied)
  }
  if !@resident.resident_source_compute_shape_supported(prepared) {
    return Err(Work(@resident.UnsupportedGraph))
  }
  // Sample before the final authority/claim guard: this callback cannot move
  // cancellation between that guard and physical acquisition.
  let capture_started_at = current_time()
  match
    claim_native_client_work_start(
      journal, request, prepared, compiled, definition, current_authorization,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let guarded_observe = native_client_work_observer(
    journal, request, current_authorization, observe,
  )
  open_native_client_source_compute_owner(
    journal,
    request,
    prepared,
    compiled,
    definition,
    configuration,
    occurrence,
    capture_started_at,
    current_time,
    current_authorization,
    guarded_observe,
    inputs?,
    authorize_source?,
  )
}

///|
fn open_native_client_source_compute_owner(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  configuration : @resident.ResidentSourceComputeConfiguration,
  occurrence : String,
  capture_started_at : String,
  current_time : () -> String,
  current_authorization : () -> Bool,
  observe : (@resident.ResidentSourceComputeEvent) -> Bool,
  inputs? : @resident.ResidentPreparedSourceInputs,
  authorize_source? : (String) -> Bool,
  original_current~ : (() -> Result[Unit, NativeClientSourceWorkIssue])? = None,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  @resident.open_resident_source_compute(
    prepared,
    configuration,
    occurrence,
    observe~,
    inputs?,
    authorize_source?,
  )
  .map(owner => {
    new_native_client_source_work(
      owner,
      journal,
      request,
      compiled,
      definition,
      capture_started_at,
      Ref(Some(current_time())),
      current_authorization,
      original_current,
    )
  })
  .map_err(failure => Open(failure.0, failure.1))
}

///|
fn new_native_client_source_work(
  owner : @resident.ResidentSourceCompute,
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  capture_started_at : String,
  capture_completed_at : Ref[String?],
  current_authorization : () -> Bool,
  original_current : (() -> Result[Unit, NativeClientSourceWorkIssue])?,
) -> NativeClientSourceWork {
  {
    journal,
    request,
    owner,
    compiled,
    definition,
    capture_started_at,
    capture_completed_at,
    current_authorization,
    original_current,
    original_entry: None,
    decision_store: None,
    captured_outputs: None,
    captured_failure: None,
    captured_exports: [],
    original_start: None,
    local_normalization: None,
  }
}

///|
fn native_client_work_observer(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
  observe : ((@resident.ResidentSourceComputeEvent) -> Bool)?,
) -> (@resident.ResidentSourceComputeEvent) -> Bool {
  event => {
    if observe is Some(record) && !record(event) {
      false
    } else {
      match event {
        @resident.CleanupPending | @resident.CleanupCompleted => true
        _ =>
          current_authorization() &&
          journal.lookup(request, true) is Ok(Retained(record)) &&
          record.physical_start_claimed &&
          !record.cancellation_requested()
      }
    }
  }
}

///|
/// Bind the actual Source observation to the original compiled Run. Repeated
/// calls retain the acquisition interval; they do not refresh its lifetime or
/// reopen the Source. Every call rechecks current authority and cancellation.
pub fn NativeClientSourceWork::publication_invocation(
  self : NativeClientSourceWork,
  limits : @host.PublicationOutputExportLimits,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ),
  NativeClientSourceWorkIssue,
] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let authority = @host.client_request_authority_scope_cid(self.request)
  guard self.capture_completed_at.val is Some(capture_completed_at) else {
    return Err(Work(Unavailable))
  }
  let observation = match
    self.owner.source_publication_observation(
      authority, capture_completed_at, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let (evidence, logical, source_ref, source_contract, policy) = @resident.resident_source_publication_observation_values(
    observation,
  )
  let (observations, invocation) = match
    @host.issue_client_compiled_task_invocation(
      self.compiled,
      self.definition,
      @publication.run_evidence_value_json(evidence),
      @publication.run_evidence_value_json(logical),
      source_ref,
      source_contract,
      authority,
      policy,
      self.capture_started_at,
      capture_completed_at,
      max_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  match self.require_current() {
    Ok(_) => Ok((evidence, logical, observations, invocation))
    Err(issue) => Err(issue)
  }
}

///|
fn NativeClientSourceWork::require_current(
  self : NativeClientSourceWork,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  match self.original_current {
    Some(original) => original()
    None =>
      require_native_client_work_current(
        self.journal,
        self.request,
        self.current_authorization,
      )
  }
}

///|
fn require_native_client_work_current(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  require_native_client_work_current_record(
    journal, request, current_authorization,
  ).map(_ => ())
}

///|
// One synchronous predicate uses the record returned by its own authenticated
// lookup. That lookup keeps its full custody/transaction protocol, including
// the existing owned-publication-fence join. No callback or physical operation separates
// this record from the caller's final original-start checks; nothing is cached
// across predicates or exposed as an execution permission.
fn require_native_client_work_current_record(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  current_authorization : () -> Bool,
  reads~ : NativeClientJournalReadAccess? = None,
  observe_fresh_run~ : Bool = false,
) -> Result[NativeClientRunRecord, NativeClientSourceWorkIssue] {
  if !current_authorization() {
    return Err(AuthorizationDenied)
  }
  match journal.lookup_with_reads(request, true, reads~, observe_fresh_run~) {
    Ok(Retained(record)) if record.physical_start_claimed &&
      !record.cancellation_requested() => Ok(record)
    Ok(_) => Err(NeedsOriginalReconciliation)
    Err(issue) => Err(Journal(issue))
  }
}

///|
pub enum NativeLocalSourceTaskFailure {
  Acquisition(NativeClientSourceWorkIssue)
  Progress(NativeClientSourceWorkIssue)
}

///|
async fn NativeClientSourceWork::acquire_checked_slot(
  self : Self,
  index : Int32,
) -> Result[Unit, NativeLocalSourceTaskFailure] noraise {
  let acquisition = match self.owner.prepare_acquisition(index) {
    Ok(value) => value
    Err(issue) => return Err(Progress(Work(issue)))
  }
  let acquired = acquisition.acquire_cooperative()
  self.owner
  .complete_acquisition(index, acquired)
  .map_err(issue => {
    match issue {
      Acquisition(_)
      | BroadAcquisition(_)
      | BroadResidualExecution(Local(_))
      | CooperativeAcquisition(_)
      | Execution(_) => NativeLocalSourceTaskFailure::Acquisition(Work(issue))
      _ => Progress(Work(issue))
    }
  })
}

///|
fn NativeClientSourceWork::compute_task_scope(
  self : Self,
  physical : @resident.ResidentCooperativeCompute?,
  failure : Ref[NativeLocalSourceTaskFailure?],
) -> @local.LocalValuesTaskExecutionScope[Unit] {
  let run = self.owner.execution_graph()
  let graph = @strategy.captured_dag_graph(run)
  let current = () => {
    match self.require_current() {
      Ok(_) => true
      Err(issue) => {
        if failure.val is None {
          failure.val = Some(Progress(issue))
        }
        false
      }
    }
  }
  let retain_failure = (issue : NativeLocalSourceTaskFailure) => {
    if failure.val is None {
      failure.val = Some(issue)
    }
    @local.Fenced
  }
  let capture_prefix = @strategy.captured_compute_first_task(run)
  @local.open_local_cooperative_task_scope(
    run,
    current,
    index => {
      if index < capture_prefix {
        return self.acquire_checked_slot(index).map_err(retain_failure)
      }
      Err(retain_failure(Progress(Work(Unavailable))))
    },
    () => (),
    () => self.close(),
    prepare_advance=index => {
      guard index >= capture_prefix else { return Ok(None) }
      guard @strategy.graph_task_original_index(graph, index) is Some(task) else {
        return Err(retain_failure(Progress(Work(Unavailable))))
      }
      self.owner
      .prepare_task_cooperative(task, physical, current, issue => {
        retain_failure(Progress(Work(issue)))
      })
      .map(value => Some(value))
    },
  )
}

///|
/// Only a physical wait differs from the same installed Local DAG.
pub async fn NativeClientSourceWork::execute_compute_cooperative(
  self : Self,
  physical : @resident.ResidentCooperativeCompute?,
  yield_turn : async () -> Bool noraise,
) -> Result[Unit, NativeLocalSourceTaskFailure] noraise {
  if (self.original_entry, self.decision_store) is (Some(entry), Some(store)) {
    return self.execute_installed_captured_tasks(
      entry, store, physical, yield_turn,
    )
  }
  let failure : Ref[NativeLocalSourceTaskFailure?] = Ref(None)
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  @local.drive_scheduled_local_tasks(
    self.compute_task_scope(physical, failure),
    authorize,
    () => @env.now().to_double(),
    yield_turn,
  )
  .map(_ => ())
  .map_err(pair => {
    failure.val.unwrap_or(
      Progress(
        LocalExecution(@local.local_values_execution_failure_issue(pair.0)),
      ),
    )
  })
}

///|
/// Obtain the checked Named Result export, not a publication receipt or a read
/// grant. The CLI still commits through the existing Native publication Store
/// and authorizes each delivery through the existing Result access service.
pub fn NativeClientSourceWork::prepare_result_export(
  self : NativeClientSourceWork,
  limits : @host.PublicationOutputExportLimits,
  result~ : Int32 = 0,
) -> Result[@host.PublicationOutputExport, NativeClientSourceWorkIssue] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.prepare_managed_result_export(limits, result) {
    Ok(Some(output)) => Ok(output)
    Ok(None) =>
      self.owner
      .prepare_result_export(limits, result~)
      .map_err(issue => Work(issue))
    Err(issue) => Err(LocalExport(issue))
  }
}

///|
fn NativeClientSourceWork::prepare_managed_result_export(
  self : Self,
  limits : @host.PublicationOutputExportLimits,
  result : Int32,
) -> Result[@host.PublicationOutputExport?, @local.LocalValuesResultExportIssue] {
  guard self.captured_outputs is Some(outputs) else { return Ok(None) }
  guard self.original_entry is Some(entry) &&
    @local.installed_managed_capture_publication_geometry_original(
      entry.managed,
      entry.prepared,
      self.request,
    )
    is Some((_, rows, entries, _)) else {
    return Err(MissingOutput)
  }
  outputs
  .prepare_managed_result_export(result, rows, entries, limits)
  .map(output => {
    output.map(result_export => {
      self.captured_exports.push(result_export)
      result_export.output_export()
    })
  })
}

///|
pub fn NativeClientSourceWork::usage(
  self : NativeClientSourceWork,
) -> @resources.LedgerUsage {
  self.owner.usage()
}

///|
/// Cleanup may proceed after authorization loss. The same acquisition/
/// Compute owner retains failed-close responsibility and reservations. Closing
/// this physical work is neither accepting a cancellation nor proving a Run
/// terminal; a false result requires retry on this exact owner.
pub fn NativeClientSourceWork::close(self : NativeClientSourceWork) -> Bool {
  for output in self.captured_exports {
    output.close()
  }
  self.captured_exports.clear()
  // Managed tasks can still own an original Source loan until their close
  // is acknowledged. Keep the physical input with its original owner.
  if self.captured_outputs is Some(outputs) {
    if !outputs.close() {
      return false
    }
    self.captured_outputs = None
  }
  if self.captured_failure is Some(failure) {
    if !@local.retry_local_values_execution_failure_cleanup(failure) {
      return false
    }
    self.captured_failure = None
  }
  self.owner.close()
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
