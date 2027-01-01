///|
/// Direct Local assembly of the existing Values tasks and original Run journal.
/// This holds their original cleanup responsibility; it introduces no Run,
/// scheduler, approval, Source, publication receipt or read grant of its own.
struct NativeClientValuesWork {
  start : NativeValuesWorkStart
  prepared : @host.PreparedClientProgram
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  normalization : @host.ClientLocalNormalization
  run : @strategy.CapturedDAG
  mut execution : @local.LocalValuesExecution?
  result_inputs : NativeTaskResultInputs?
  mut model_result_stage : NativeWholeModelResultStage?
  mut requirements : @local.ClientLocalRequirements?
  current : () -> Bool
  original_access : NativeLocalValuesOriginalAccess?
  managed : @local.ClientInstalledManagedRun?
  terminal_content : NativeLocalScheduledContent?
  mut publication_invocation : (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  )?
  mut publication : @local.ClientProgramPublication?
}

///|
priv enum NativeValuesWorkStart {
  FirstValuesStart(NativeClientWorkFirstStart)
  ResumedModelValuesStart(NativeResumedValuesStart)
  ResumedTargetReadValuesStart(NativeResumedTargetReadStart)
}

///|
priv struct NativeResumedValuesStart {
  journal : NativeClientRunJournal
  request : @host.ClientRequestIdentity
  owner : NativeModelCompletionOwner
  binding : String
  clock : () -> String
}

///|
fn NativeValuesWorkStart::journal(self : Self) -> NativeClientRunJournal {
  match self {
    FirstValuesStart(start) => start.journal
    ResumedModelValuesStart(start) => start.journal
    ResumedTargetReadValuesStart(start) => start.journal
  }
}

///|
fn NativeValuesWorkStart::request(self : Self) -> @host.ClientRequestIdentity {
  match self {
    FirstValuesStart(start) => start.request
    ResumedModelValuesStart(start) => start.request
    ResumedTargetReadValuesStart(start) => start.request
  }
}

///|
pub(all) enum NativeClientValuesWorkIssue {
  AuthorizationDenied
  SourceAccountDenied
  SourceDelegationUnavailable
  UnsupportedProfile
  Configuration
  Journal(NativeClientRunJournalIssue)
  Start(NativeClientSourceWorkIssue)
  Normalization(@host.ClientLocalNormalizationIssue)
  Execution(@local.LocalValuesExecutionIssue)
  Export(@local.LocalValuesResultExportIssue)
  OriginalOperation(
    NativeClientValuesWorkIssue?,
    NativeLocalStoreOperationIssue,
  )
}

///|
/// A failed occurrence keeps its original cleanup handle. Retrying this handle
/// neither renews authority nor repeats Compute or a physical start claim.
struct NativeClientValuesWorkFailure {
  issue : NativeClientValuesWorkIssue
  task : Int32?
  cleanup : () -> Bool
  mut cleaned : Bool
  mut original_access : NativeLocalValuesOriginalAccess?
  requires_execution_scope : Bool
  failed_start : NativeValuesWorkStart?
  model_start : NativeValuesWorkStart?
  carrier_start : NativeClientWorkFirstStart?
  mut carrier_reconciliation_retained : Bool
}

///|
pub fn native_client_values_work_failure_issue(
  failure : NativeClientValuesWorkFailure,
) -> NativeClientValuesWorkIssue {
  failure.issue
}

///|
pub fn NativeClientValuesWorkFailure::retained_carrier_run_definition(
  self : Self,
) -> String? {
  guard self.carrier_reconciliation_retained else { return None }
  self.carrier_start.map(start => start.definition_cid)
}

///|
pub fn NativeClientValuesWorkFailure::close(
  self : NativeClientValuesWorkFailure,
) -> Bool {
  if !self.cleaned {
    if self.requires_execution_scope &&
      !values_original_cleanup_entered(self.original_access) {
      return false
    }
    self.cleaned = (self.cleanup)()
  }
  self.cleaned
}

///|
fn local_values_work_failure(
  issue : NativeClientValuesWorkIssue,
  task~ : Int32? = None,
  cleanup~ : () -> Bool = () => true,
  original_access~ : NativeLocalValuesOriginalAccess? = None,
  requires_execution_scope~ : Bool = false,
  failed_start~ : NativeValuesWorkStart? = None,
  model_start~ : NativeValuesWorkStart? = None,
  carrier_start~ : NativeClientWorkFirstStart? = None,
) -> NativeClientValuesWorkFailure {
  {
    issue,
    task,
    cleanup,
    cleaned: false,
    original_access,
    requires_execution_scope,
    failed_start,
    model_start,
    carrier_start,
    carrier_reconciliation_retained: false,
  }
}

///|
/// Inspect only the existing supported shape before accepting a new Run.
/// Physical start and current authority remain with the original work Owner.
pub fn native_client_local_values_profile_supported(
  prepared : @host.PreparedClientProgram,
  graph_storage~ : Bool = false,
) -> Bool {
  let graph = @host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  // A checked graph's size is not a backend shape restriction. The original
  // preparation and selected runtime must admit its actual task inventory on
  // their same finite Ledger before construction; this check supplies nothing.
  if (
      !graph_storage &&
      (
        @host.prepared_client_uses_graph_carrier(prepared) ||
        @host.prepared_client_has_graph_task_output(prepared)
      )
    ) ||
    @strategy.graph_program_has_effects(graph) ||
    !@strategy.graph_source_free_inputs_complete(graph) ||
    task_count < 1 {
    return false
  }
  !@host.prepared_client_has_infer_tasks(prepared)
}

///|
fn stop_unstarted_values_setup(run : @strategy.CapturedDAG) -> Unit {
  @strategy.stop_captured_dag(run)
  let graph = @strategy.captured_dag_graph(run)
  for task in 0..<@strategy.graph_task_count(graph) {
    @strategy.close_captured_task_output(run, task)
  }
  @strategy.refresh_captured_retention(run)
}

///|
priv struct NativeLocalPreparedValuesTasks {
  work : NativeClientValuesWork
  tasks : @local.LocalValuesTaskExecutionScope[@local.LocalValuesExecution]
  model_dependency_issue : Ref[(Int32, NativeClientMockModelIssue)?]
}

///|
fn NativeLocalPreparedValuesTasks::finish(
  self : Self,
  execution : Result[
    @local.LocalValuesExecution,
    @local.LocalValuesExecutionFailure,
  ],
) -> Result[NativeClientValuesWork, NativeClientValuesWorkFailure] {
  match execution {
    Ok(value) => {
      self.work.execution = Some(value)
      Ok(self.work)
    }
    Err(failure) => Err(self.work.execution_failure(failure))
  }
}

///|
fn NativeClientValuesWork::execution_failure(
  self : Self,
  failure : @local.LocalValuesExecutionFailure,
) -> NativeClientValuesWorkFailure {
  let access = self.original_access
  let execution_issue = @local.local_values_execution_failure_issue(failure)
  let carrier_start = match (self.start, execution_issue) {
    (FirstValuesStart(start), Driver(CarrierSnapshot(_))) => Some(start)
    _ => None
  }
  let issue = values_original_issue(
    access,
    match self.terminal_content.bind(content => content.model_issue) {
      Some(issue) => Start(issue)
      None => Execution(execution_issue)
    },
  )
  // The selected local Task can refuse its preparation before dispatch.
  // Its cleanup and the original Run still have to prove a terminal stop.
  let failed_start = if issue is Execution(_) &&
    selected_local_task_failed(
      execution_issue,
      @local.local_values_execution_failure_task(failure),
      @strategy.captured_dag_failure(self.run),
    ) {
    Some(self.start)
  } else {
    None
  }
  local_values_work_failure(
    issue,
    task=@local.local_values_execution_failure_task(failure),
    cleanup=() => @local.retry_local_values_execution_failure_cleanup(failure),
    original_access=access,
    requires_execution_scope=access is Some(_),
    failed_start~,
    model_start=Some(self.start),
    carrier_start~,
  )
}

///|
fn prepare_native_client_local_values_work(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  current : () -> Bool,
  backing~ : @resources.Ledger,
  content~ : NativeLocalValuesContentRun?,
  original_access~ : NativeLocalValuesOriginalAccess? = None,
  requirements~ : @local.ClientLocalRequirements,
  managed~ : @local.ClientInstalledManagedRun? = None,
  debug_start~ : NativeLocalDebugStart? = None,
  decision_store~ : @publication_store.Store? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
  resumed_model~ : (NativeModelCompletionOwner, String, () -> String)? = None,
) -> Result[NativeLocalPreparedValuesTasks, NativeClientValuesWorkFailure] {
  if !current() {
    return Err(
      local_values_work_failure(
        values_original_issue(original_access, AuthorizationDenied),
      ),
    )
  }
  let model = match (scheduled_model, managed, original_access) {
    (Some(_), Some(owner), Some(_)) =>
      requirements.matches(
        prepared, installed_contracts, values_body, fragment_body, ordered_body,
      ) &&
      @local.installed_managed_run_compilation_original(owner, prepared)
      is Some(@host.Tasks(compilation)) &&
      !compilation.infers.is_empty()
    _ => false
  }
  let terminal_content = match content {
    Some(SourceFreeContent(original, _, _)) => Some(original)
    Some(ModelContentRun(reads, _, _, _, _)) => reads.terminal_content
    None => None
  }
  let source_free_terminal = content is Some(SourceFreeContent(_, _, _))
  let content_task = if source_free_terminal {
    guard !model &&
      !@host.prepared_client_has_checked_sources(prepared) &&
      !@host.client_compiled_run_has_infers(compiled) &&
      managed is Some(owner) &&
      @local.installed_managed_run_compilation_original(owner, prepared)
      is Some(@host.Tasks(original)) &&
      @host.client_compiled_run_matches_tasks(compiled, prepared, original) else {
      return Err(local_values_work_failure(Configuration))
    }
    original.serialization.map(component => component.task)
  } else {
    match compiled.compilation {
      @host.Tasks(compilation) => native_file_model_content_task(compilation)
      _ => None
    }
  }
  if content_task != terminal_content.map(content => content.task) ||
    (terminal_content is Some(_) && !model && !source_free_terminal) {
    return Err(local_values_work_failure(Configuration))
  }
  let graph_snapshots = @host.prepared_client_has_graph_task_output(prepared)
  let relation_snapshots = @local.input_stage_relation_snapshot_tasks(prepared)
  let snapshot_store = if managed is Some(_) && original_access is Some(_) {
    match decision_store {
      Some(store) if store.uses_combined_publication() => Some(store)
      _ => None
    }
  } else {
    None
  }
  if (scheduled_model is Some(_) && !model) ||
    (
      !model &&
      !native_client_local_values_profile_supported(
        prepared,
        graph_storage=snapshot_store is Some(_) &&
          (graph_snapshots || !relation_snapshots.is_empty()),
      )
    ) ||
    finalization_quantum <= 0 ||
    max_finalization_rounds <= 0 {
    return Err(local_values_work_failure(UnsupportedProfile))
  }
  match
    journal.validate_prepared_run_binding(
      request, prepared, compiled, definition,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(local_values_work_failure(Journal(issue)))
  }
  // The existing acceptance transaction must already own this exact Run.
  // Unresolved history cannot be repaired by installing a supplied definition.
  let resumed = match resumed_model {
    Some((owner, namespace_id, clock)) => {
      guard original_access is Some(access) && decision_store is Some(store) else {
        return Err(local_values_work_failure(Configuration))
      }
      match
        access.admit_resumed_model_values_start(
          owner, store, namespace_id, clock,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(local_values_work_failure(issue))
      }
    }
    None => {
      let retained = match original_access {
        Some(access) => access.lookup()
        None =>
          journal.lookup(request, current()).map_err(issue => Journal(issue))
      }
      if retained is Err(issue) {
        return Err(local_values_work_failure(issue))
      }
      guard retained is Ok(Retained(record)) else {
        return Err(
          local_values_work_failure(Start(NeedsOriginalReconciliation)),
        )
      }
      if @publication.publication_contract_identity(record.definition) !=
        @publication.publication_contract_identity(definition) {
        return Err(local_values_work_failure(Journal(ForeignRun)))
      }
      if record.physical_start_claimed ||
        record.cancellation_requested() ||
        record.checkpoint is Some(_) {
        return Err(
          local_values_work_failure(Start(NeedsOriginalReconciliation)),
        )
      }
      None
    }
  }
  let normalization = match
    @host.issue_prepared_client_local_normalization(prepared) {
    Ok(value) => value
    Err(issue) => return Err(local_values_work_failure(Normalization(issue)))
  }
  // Both hosts borrow the Ledger owned by the original Request.
  let selected = match managed {
    Some(original) =>
      match
        @local.open_installed_managed_source_free_host(
          original,
          prepared,
          request,
          installed_contracts,
          values_body,
          fragment_body,
          ordered_body,
          model,
          backing=Some(backing),
        ) {
        Err(ComputeStartup(issue)) =>
          return Err(
            local_values_work_failure(Execution(Driver(Execution(issue)))),
          )
        Err(_) => return Err(local_values_work_failure(Configuration))
        Ok(value) => value
      }
    None =>
      @local.open_source_free_local_retained_host_on_ledger(
        prepared,
        backing,
        installed_contracts,
        values_body,
        fragment_body,
        ordered_body,
        requirements=Some(requirements),
      )
  }
  guard selected is Some(setup) else {
    return Err(local_values_work_failure(Configuration))
  }
  let snapshots = native_local_carrier_snapshot_ports(
    snapshot_store,
    definition,
    @builtin.configured_local_module(@builtin.configured_host_modules(setup)),
    graph_snapshots,
    relation_snapshots,
  )
  let run = @driver.dispatch_driver_run(@builtin.configured_host_driver(setup))
  if resumed is None &&
    @local.client_local_values_start_capacity(
      @strategy.captured_dag_ledger(run),
    )
    is Err(issue) {
    return Err(
      values_unstarted_failure(
        run,
        original_access,
        values_original_issue(
          original_access,
          Execution(Driver(Execution(Physical(issue)))),
        ),
      ),
    )
  }
  // Claim only the accepted immutable Run through its existing journal.
  if !current() {
    return Err(
      values_unstarted_failure(
        run,
        original_access,
        values_original_issue(original_access, AuthorizationDenied),
      ),
    )
  }
  let mut invocation = None
  let claimed = if debug_start is Some(debug) {
    guard resumed is None &&
      original_access is Some(access) &&
      managed is Some(owner) &&
      !model else {
      return Err(values_unstarted_failure(run, original_access, Configuration))
    }
    match debug.claim(access, owner, prepared, compiled, definition, run) {
      Ok((start, original)) => {
        invocation = Some(original)
        Ok(NativeValuesWorkStart::FirstValuesStart(start))
      }
      Err(issue) => Err(issue)
    }
  } else {
    match (resumed, original_access) {
      (Some(start), Some(access)) =>
        access
        .with_resumed_values_current(start, () => ())
        .map(_ => ResumedModelValuesStart(start))
      (Some(_), None) => Err(Configuration)
      (None, Some(access)) =>
        access
        .claim(NoPendingSourceInventory)
        .map(start => FirstValuesStart(start))
      (None, None) =>
        claim_native_client_retained_work_first_start(journal, request, current)
        .map_err(issue => NativeClientValuesWorkIssue::Start(issue))
        .map(start => FirstValuesStart(start))
    }
  }
  let start = match claimed {
    Ok(value) => value
    Err(issue) =>
      return Err(values_unstarted_failure(run, original_access, issue))
  }
  if (original_access, decision_store) is (Some(access), Some(store)) &&
    store.uses_combined_publication() &&
    !access.install_execution_decision_recorder(
      run,
      definition,
      resumption=resumed,
    ) {
    return Err(values_unstarted_failure(run, original_access, Configuration))
  }
  if managed is Some(managed) {
    start
    .journal()
    .observe_managed_work_cleanup(managed, start.request(), definition)
  }
  let samples = debug_start.bind(debug => debug.live)
  let program = @strategy.graph_program(@strategy.captured_dag_graph(run))
  let has_result_inputs = for unit in 0..<@checked.unit_count(program) {
    if @checked.unit_result_import_count(program, unit).unwrap_or(0) > 0 {
      break true
    }
  } nobreak {
    false
  }
  let result_inputs : NativeTaskResultInputs? = if managed is Some(_) &&
    has_result_inputs {
    match NativeTaskResultInputs::new(run) {
      Ok(inputs) => inputs
      Err(issue) =>
        return Err(
          values_unstarted_failure(
            run,
            original_access,
            values_original_issue(original_access, Execution(issue)),
          ),
        )
    }
  } else {
    None
  }
  let work : NativeClientValuesWork = {
    start,
    prepared,
    compiled,
    definition,
    normalization,
    run,
    execution: None,
    result_inputs,
    model_result_stage: None,
    requirements: Some(requirements),
    current,
    original_access,
    managed,
    terminal_content,
    publication_invocation: invocation,
    publication: None,
  }
  let model_dependency_issue = Ref(None)
  if (managed, original_access, content)
    is (
      Some(owner),
      Some(access),
      Some(ModelContentRun(reads, works, _, retention, _)),
    ) {
    let results = native_whole_model_results(
      access.operation,
      reads,
      works,
      retention,
      decision_store,
      (task, issue) => model_dependency_issue.val = Some((task, issue)),
    )
    match work.prepare_model_result_stage(owner, reads.graphs, results) {
      Ok(stage) => {
        work.model_result_stage = stage
        if result_inputs is Some(inputs) {
          inputs.model_producers = stage.map(original => original.producers)
        }
      }
      Err(issue) =>
        return Err(
          values_unstarted_failure(
            run,
            original_access,
            issue.values_start_issue(),
          ),
        )
    }
  }
  let scheduled_model = match (terminal_content, content, scheduled_model) {
    (
      Some(content),
      Some(ModelContentRun(reads, works, publisher, _, retain)),
      Some(driver),
    ) =>
      Some(
        content.with_model_driver(driver, () => {
          content.finish_model_generation(
            reads,
            works,
            work.run,
            publisher,
            () => {
              physical_equal(publisher.request, work.start.request()) &&
              work.require_current() is Ok(_) &&
              publisher.current()
            },
            capacity => work.fund_scheduled_content(capacity),
            retain,
          )
        }),
      )
    (Some(content), Some(SourceFreeContent(_, publisher, retain)), None) =>
      Some(
        content.with_model_driver((_, _) => None, () => {
          content.finish_source_free_generation(work, publisher, retain)
        }),
      )
    _ => scheduled_model
  }
  let tasks = @local.open_source_free_local_tasks_guarded(
    setup,
    finalization_quantum,
    max_finalization_rounds,
    () => {
      let entered = match original_access {
        Some(access) => access.require_execution_scope() is Ok(_)
        None => true
      }
      entered &&
      values_original_current(original_access, start, current) is Ok(_)
    },
    scheduled_model~,
    relation_commit=samples.map(driver => index => driver.sample_hook(index)),
    carrier_storage=snapshots.map(ports => ports.0),
    prepare_task=managed.bind(owner => {
      if work.model_result_stage is Some(_) || work.result_inputs is Some(_) {
        Some((task, selected) => {
          work.stage_result_inputs(
            owner, task, selected, finalization_quantum, max_finalization_rounds,
          )
        })
      } else {
        None
      }
    }),
    cleanup_ready=original_access.map(access => {
      () => {
        access.cleanup_entered() &&
        samples.map(driver => driver.return_sample()).unwrap_or(true) &&
        snapshots
        .map(ports => {
          ports.1.retry_cleanup_in_original_operation(access.operation)
        })
        .unwrap_or(true) &&
        work.return_result_inputs()
      }
    }),
  )
  match tasks {
    Ok(tasks) => Ok({ work, tasks, model_dependency_issue, })
    Err(failure) => Err(work.execution_failure(failure))
  }
}

///|
fn NativeClientValuesWork::original_prepared_capacity(
  self : Self,
) -> Result[
  (
    @resources.PreparedRunAdmission[@host.PreparedClientProgram],
    @resources.Ledger,
  ),
  NativeClientSourceWorkIssue,
] {
  let ledger = @strategy.captured_dag_ledger(self.run)
  guard self.managed is Some(owner) &&
    @local.installed_managed_preparation_admission_original(
      owner,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) else {
    return Err(OriginalRunNotCurrent)
  }
  Ok((admission, ledger))
}

///|
fn NativeClientValuesWork::dependency_funding(
  self : Self,
) -> Result[
  @resources.PreparationDependencyFunding[@host.PreparedClientProgram],
  NativeClientSourceWorkIssue,
] {
  self
  .original_prepared_capacity()
  .bind(pair => {
    let (admission, ledger) = pair
    @resources.prepared_run_native_dependency_funding(
      admission,
      self.prepared,
      ledger,
    ).map_err(issue => InstalledRun(@local.Resource(issue)))
  })
}

///|
// This quote coexists with the still-live terminal generator and writer.
fn NativeClientValuesWork::fund_scheduled_content(
  self : Self,
  capacity : @execution.ExecutionCapacity,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  let (admission, ledger) = match self.original_prepared_capacity() {
    Ok(pair) => pair
    Err(issue) => return Err(issue)
  }
  let (retained, execution) = match
    @resources.prepared_run_native_capacity(admission, self.prepared, ledger) {
    Ok(value) => value
    Err(issue) => return Err(InstalledRun(@local.Resource(issue)))
  }
  guard @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_retained_bytes(capacity),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      execution,
      @execution.execution_capacity_execution_bytes(capacity),
      1L,
    )
    is Some(execution) else {
    return Err(Configuration)
  }
  @resources.grow_prepared_run_native_work_capacity(
    admission,
    self.prepared,
    ledger,
    retained,
    execution,
  ).map_err(issue => InstalledRun(@local.Resource(issue)))
}

///|
/// Publication borrows the original plan already consumed by this work's
/// configuration. Reading it does not re-prepare sequences or grant a Start.
/// It is immutable DATA; existing publication methods retain their separate
/// current/Account gates. Closing this work fences further plan borrowing.
pub fn NativeClientValuesWork::publication_limits(
  self : NativeClientValuesWork,
  max_payload_bytes : Int32,
) -> (@execution.RetainedRowDecodeLimits, @host.PublicationOutputExportLimits)? {
  guard self.requirements is Some(original) else { return None }
  original
  .publication_limits(self.prepared, max_payload_bytes)
  .map(pair => {
    let (rows, limits) = pair
    (
      rows,
      self.terminal_content
      .bind(content => content.result_limits)
      .unwrap_or(limits),
    )
  })
}

///|
pub fn NativeClientValuesWork::prepare_result_export(
  self : NativeClientValuesWork,
  result_index : Int32,
  row_limits : @execution.RetainedRowDecodeLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
  limits : @host.PublicationOutputExportLimits,
  borrow_original~ : Bool = false,
) -> Result[@local.LocalValuesResultExport, NativeClientValuesWorkIssue] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard self.execution is Some(execution) else {
    return Err(Export(@local.MissingOutput))
  }
  let output = match
    execution.prepare_result_export(
      result_index,
      row_limits,
      max_entries,
      max_name_bytes,
      limits,
      publication=self.publication,
      borrow_original~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Export(issue))
  }
  match self.require_current() {
    Ok(_) => Ok(output)
    Err(issue) => {
      output.close()
      Err(issue)
    }
  }
}

///|
fn NativeClientValuesWork::require_current(
  self : NativeClientValuesWork,
) -> Result[Unit, NativeClientValuesWorkIssue] {
  match
    self.start
    .journal()
    .validate_prepared_run_binding(
      self.start.request(),
      self.prepared,
      self.compiled,
      self.definition,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  values_original_current(self.original_access, self.start, self.current)
}

///|
/// The original checked Owner supplies the audit. It is never inferred from
/// success, missing material or the absence of a Source installation.
pub fn NativeClientValuesWork::normalization_evidence(
  self : NativeClientValuesWork,
) -> Result[@publication.RunEvidenceValue, NativeClientValuesWorkIssue] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let evidence = match
    @host.prepared_client_local_normalization_evidence(
      self.prepared,
      self.normalization,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Normalization(issue))
  }
  self.require_current().map(_ => evidence)
}

///|
pub fn NativeClientValuesWork::usage(
  self : NativeClientValuesWork,
) -> @resources.LedgerUsage {
  @resources.ledger_usage(@strategy.captured_dag_ledger(self.run))
}

///|
/// No authority is required to finish the original temporary cleanup. False
/// preserves the same existing execution handle for retry, without rerunning it.
pub fn NativeClientValuesWork::close(self : NativeClientValuesWork) -> Bool {
  if !values_original_cleanup_entered(self.original_access) {
    return false
  }
  if self.execution is Some(execution) && !execution.close() {
    return false
  }
  self.requirements = None
  true
}

///|
fn NativeClientValuesWork::return_result_inputs(self : Self) -> Bool {
  if self.model_result_stage is Some(stage) {
    if !retire_native_whole_model_producers(stage.producers) {
      return false
    }
    self.model_result_stage = None
    if self.result_inputs is Some(inputs) {
      inputs.model_producers = None
    }
  }
  self.result_inputs.map(NativeTaskResultInputs::close).unwrap_or(true)
}

///|
fn NativeClientValuesWork::retire_sealed_terminal_execution(
  self : NativeClientValuesWork,
) -> Unit {
  // Every Result is sealed. Return only this Work's imported views before
  // checking the remaining pins. An incomplete return keeps the same owner.
  guard self.execution is Some(execution) &&
    values_original_cleanup_entered(self.original_access) &&
    self.return_result_inputs() &&
    @strategy.captured_source_free_outputs_can_retire(self.run) else {
    return
  }
  // Keep the existing cleanup owner and its retry path until the same
  // provider and physical Task release acknowledgements have arrived.
  if execution.close() && !@strategy.captured_task_retirement_pending(self.run) {
    self.execution = None
  }
}

///|
/// Borrow the same Plan's bridge and evidence metadata limits separately from
/// Result row workspace. This issues no Start, Read or publication authority.
pub fn NativeClientValuesWork::publication_entry_limits(
  self : NativeClientValuesWork,
) -> (Int32, Int32)? {
  guard self.requirements is Some(original) else { return None }
  original.publication_entry_limits(self.prepared)
}

///|
// The original local task reports its own failure. Scheduler fences and
// carrier/Model waits do not attest a completed external outcome. The
// caller still needs an acknowledged return and the original Run census.
fn selected_local_task_failed(
  issue : @local.LocalValuesExecutionIssue,
  task : Int32?,
  primary : (Int32, @strategy.RunIssue)?,
) -> Bool {
  match issue.primary() {
    ModelApprovalPending(_) | Fenced | Driver(CarrierSnapshot(_)) => false
    Driver(
      Execution(
        NotReady
        | Stopped
        | ForeignCapture
        | ForeignCandidate
        | ActivationNotAuthorized,
      ),
    ) => false
    ModelActivationRefused | ModelDispatchRefused(_) | FinalizationLimit => true
    _ if task is Some(_) => true
    Compute(@native_engine.Strategy(physical)) => physical.is_data_rejection()
    Driver(Configuration(Execution(_))) =>
      // A running DAG can record the original Compute refusal before cleanup
      // even when the caller has no selected scheduler slot in its error.
      primary is Some((_, failure)) &&
      (
        failure.is_data_rejection() ||
        (
          failure is Compute(@connector.Execution(@execution.Rows(_, row))) &&
          @execution.row_failure_is_row_limit(row)
        )
      )
    _ => false
  }
}

///|
priv enum NativeLocalValuesTerminalFailure {
  UnclassifiedValuesFailure
  UnpublishedValues(String?)
  Signed64SumOutOfRange
  ValuesCapacityExceeded(String)
  ResultStoreCapacityExceeded
  ModelDispatchFailure(@local.LocalModelDispatchRefusal)
}

///|
fn NativeLocalValuesTerminalFailure::diagnostic(
  self : Self,
) -> (String?, String?) {
  match self {
    UnclassifiedValuesFailure => (None, None)
    UnpublishedValues(message) => (None, message)
    Signed64SumOutOfRange => {
      let (code, message) = @execution.signed64_sum_overflow_diagnostic()
      (Some(code), Some(message))
    }
    ValuesCapacityExceeded(message) =>
      (Some("ACTQL_E_EXECUTION_LIMIT"), Some(message))
    ResultStoreCapacityExceeded =>
      (None, Some("Result publication exceeded the Store capacity."))
    ModelDispatchFailure(refusal) => {
      let (code, message) = match refusal {
        CredentialUnavailable =>
          (
            "ACTQL_E_CREDENTIAL_UNAVAILABLE", "The configured Model credential is unavailable",
          )
        AuthorizationRefused =>
          (
            "ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED", "The Host refused Model dispatch",
          )
        PreparationUnavailable =>
          (
            "ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE", "The Model transport could not be prepared",
          )
        AdditionalRequestRefused =>
          (
            "ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE", "The Model provider prepared an additional request before transport.",
          )
        InputEgressRejected(reason, stage~, step~) => {
          let provenance = match reason {
            UnknownDataClassification =>
              " A contributing value has unknown provenance or data classification."
            DataPolicyDenied => ""
          }
          (
            native_model_egress_refusal_code(reason),
            "The data policy refused Model egress at INFER in stage \{stage + 1}, step \{step + 1}." +
            provenance,
          )
        }
      }
      (Some(code), Some(message))
    }
  }
}

///|
fn original_values_terminal_failure(
  failure : NativeClientValuesWorkIssue,
) -> NativeLocalValuesTerminalFailure {
  guard failure is Execution(original) else { return UnclassifiedValuesFailure }
  let issue = match original.primary() {
    ModelActivationRefused =>
      return UnpublishedValues(Some("The Host refused Model activation"))
    ModelDispatchRefused(refusal) => return ModelDispatchFailure(refusal)
    Driver(issue) => issue
    _ => return UnclassifiedValuesFailure
  }
  // A logical input count identifies the exhausted resource. Generic RowLimit
  // retains the existing bounded-run outcome without claiming a resource.
  if driver_row_limit(issue)
    is Some(LogicalRows(InputRowLimit) | JoinInputRowsLimit(..)) {
    return ValuesCapacityExceeded(native_local_compute_row_limit_diagnostic().1)
  }
  match issue {
    Configuration(@connector.Execution(@execution.InputLimit)) =>
      return UnpublishedValues(@local_driver.local_managed_failure_cause(issue))
    Configuration(@connector.ModelItemLimit)
    | Execution(@strategy.Compute(@connector.ModelItemLimit)) =>
      return ValuesCapacityExceeded(
        NativeLocalSourceReadFailure::ModelItemLimit.diagnostic().1,
      )
    Configuration(@connector.Execution(@execution.Rows(_, row)))
    | Execution(
      @strategy.Compute(@connector.Execution(@execution.Rows(_, row))),
    ) =>
      if row is RowLimit {
        return UnpublishedValues(
          Some("Run ended before publication: cause=rows.row_limit."),
        )
      } else if row is @execution.Signed64SumOutOfRange {
        return Signed64SumOutOfRange
      } else if @execution.row_failure_is_data_rejection(row) {
        return UnpublishedValues(
          @local_driver.local_managed_failure_cause(issue),
        )
      }
    // These provider refusals keep their original terminal classification.
    Configuration(cause) if !(cause is @connector.Execution(original) &&
      original.is_unclassified_provider_refusal()) &&
      cause.is_data_rejection() =>
      return UnpublishedValues(@local_driver.local_managed_failure_cause(issue))
    _ => ()
  }
  match @local_driver.local_managed_failure_budget(issue) {
    Some(Memory(dimension, requested~, remaining~, limit~)) => {
      let diagnostic = dimension.diagnostic_name()
      ValuesCapacityExceeded(
        "Budget exceeded: phase=local_managed_advance; dimension=\{diagnostic}; requested_delta=\{requested}; remaining=\{remaining}; policy=\{limit}; unit=logical_bytes; setting=native.run.request_memory.\{diagnostic}. Logical quota, not process RSS.",
      )
    }
    Some(CaptureWork(SourceFreeInstallation, remaining~, limit~, ..)) => {
      let requested = remaining.to_int64() + 1L
      UnpublishedValues(
        Some(
          "Budget exceeded: phase=local_managed_advance; dimension=value_capture_work; requested_delta=>=\{requested}; remaining=\{remaining}; policy=\{limit}; unit=work_units; setting=native.run.source_free.max_work. Logical Compute work, not Program parsing/checking.",
        ),
      )
    }
    _ if @local.client_local_capacity_refusal(issue) =>
      ValuesCapacityExceeded(
        "Run ended before publication: cause=" +
        @local_driver.local_managed_failure_cause(issue).unwrap() +
        ".",
      )
    Some(CaptureWork(Unspecified, ..)) => UnpublishedValues(None)
    _ => UnclassifiedValuesFailure
  }
}

///|
fn confirmed_values_work_diagnostic(
  issue : NativeClientValuesWorkIssue,
) -> NativeLocalValuesTerminalFailure {
  match original_values_terminal_failure(issue) {
    UnclassifiedValuesFailure if issue is Execution(original) &&
      original.primary() is Driver(driver) =>
      UnpublishedValues(@local_driver.local_managed_failure_cause(driver))
    original => original
  }
}

///|
/// Project only the original charged budget and checked Task. The recovered
/// result or a cleanup failure cannot supply either.
fn original_values_budget_event(
  failure : NativeClientValuesWorkFailure,
  publisher : NativeLocalPublisherBinding,
  start : NativeClientWorkFirstStart,
) -> String? {
  guard failure.issue is Execution(original) &&
    original.primary() is Driver(issue) &&
    failure.task is Some(task) &&
    @local_driver.local_managed_failure_budget(issue) is Some(budget_failure) else {
    return None
  }
  let primary : Map[String, Json] = {
    "code": "MoonBitHostFailure",
    "phase": "local_managed_advance",
    "task": Json::number(task.to_double()),
  }
  let (requested, remaining, limit, lower_bound) = match budget_failure {
    Memory(dimension, requested~, remaining~, limit~) => {
      primary["kind"] = "resource"
      primary["dimension"] = Json::string(dimension.diagnostic_name())
      (requested, remaining, limit, false)
    }
    CaptureWork(SourceFreeInstallation, step~, remaining~, limit~) => {
      primary["kind"] = "value_capture_work"
      primary["step"] = Json::number(step.to_double())
      primary["workLimit"] = Json::number(limit.to_double())
      (remaining.to_int64() + 1L, remaining.to_int64(), limit.to_int64(), true)
    }
    CaptureWork(Unspecified, ..) => return None
  }
  primary["budget"] = {
    "requested": requested.to_string(),
    "remaining": remaining.to_string(),
    "policy": limit.to_string(),
    "requestedIsLowerBound": lower_bound,
  }
  let detail : Json = {
    "ref": {
      "namespaceId": publisher.namespace_id,
      "authorityScopeCid": publisher.authority.scope,
      "runDefinitionCid": start.definition_cid,
    },
    "code": "CapturedRunExecutionFailed",
    "primaryCode": "MoonBitHostFailure",
    "primaryDiagnostic": Json::object(primary),
  }
  Some(detail.stringify())
}
