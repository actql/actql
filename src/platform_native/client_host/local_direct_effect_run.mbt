///|
pub(all) suberror NativeLocalDirectFileEffectIssue {
  Unavailable
  Journal(NativeLocalAdoptionIssue)
  Authority(NativeClientSourceWorkIssue)
  Host(@local.ClientInstalledManagedRunIssue)
  Evidence(NativeLocalEffectSourceIdentityIssue)
  Execution(@local.LocalValuesExecutionIssue)
  Review(NativeLocalEffectReviewSaveIssue)
}

///|
pub(all) struct NativeLocalFileEffectSubmission {
  reference : NativeClientSubmissionReference
  preparation : NativeClientSubmittedPreparation
  issued_at : String
  now : Double
}

///|
pub(all) suberror NativeLocalFileEffectAcceptanceIssue {
  Journal(NativeLocalAdoptionIssue)
  Materials(NativeClientSubmittedEffectMaterialsIssue)
  Publication(NativeLocalCancellationPublicationIssue)
}

///|
pub(all) struct NativeLocalFileEffectPorts[ScopeIssue] {
  arena : @arena.InstalledArenaHost
  execution : @arena.InstalledArenaRetainedExecution
  root_primitives : @filesystem.LocalRootPrimitives?
  open_store : () -> (NativeLocalStoreOperation, @publication_store.Store) raise Error
  // Read checks may observe the current Account. The execution callback is
  // used while that same Read is suspended for physical Request work.
  owner_current : () -> Bool
  execution_current : () -> Bool
  clock : () -> String
  enter_request : () -> Result[Unit, ScopeIssue]
  leave_request : () -> Result[Unit, ScopeIssue]
  request_scope_error : (NativeLocalRequestPreparationScopeIssue[ScopeIssue]) -> Error
  request_body_error : (
    Error,
    Result[Unit, NativeLocalRequestPreparationScopeIssue[ScopeIssue]],
  ) -> Error
  report_proposal : (NativeLocalEffectProposalIssue) -> Unit
  report_target : (NativeLocalFileEffectTargetIssue) -> Unit
}

///|
pub(all) struct NativeLocalFileEffectModelPorts {
  files : Array[LocalProjectMockFileSource]?
  adoption_cid : String
  models : Array[NativeClientMockModelWork]
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Unit raise Error
}

///|
/// Run the accepted Effect from the adopted File Work. The checked occurrence
/// selects its Model once; both paths publish the same kind of waiting review.
pub async fn[ScopeIssue] NativeLocalFileEffectWork::run_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  submission : NativeLocalFileEffectSubmission,
  run : @local.ClientInstalledManagedRun,
  installations : Array[LocalProjectMockWriteInstallation],
  record_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  model~ : NativeLocalFileEffectModelPorts,
) -> NativeClientSubmittedIntentRecord raise Error {
  let mut started = None
  let retain_start = (start, operation, store) => {
    started = Some((start, operation, store))
  }
  let mut recording_issue = None
  try {
    errdefer (if started is Some((start, operation, store)) {
      if self.retain_failed_file_effect_in_original_read(
          journal,
          policy,
          submission.reference,
          operation,
          store,
          start,
          run,
          model.models,
          ports,
        )
        is Err(issue) {
        recording_issue = Some(issue)
      }
    })
    if self.first._retained_models.is_empty() {
      self.run_direct_in_original_read(
        journal, policy, installation, submission, run, installations, record_bytes,
        ports, retain_start,
      )
    } else {
      self.run_model_in_original_read(
        journal, run, policy, submission, installation, installations, record_bytes,
        model, ports, retain_start,
      )
    }
  } catch {
    failure => {
      let reported : Error = match recording_issue {
        Some(recording) =>
          NativeLocalFileEffectUnrecordedFailure(failure, recording)
        None => failure
      }
      raise reported
    }
  }
}

///|
fn[T, ScopeIssue] NativeLocalFileEffectPorts::with_request(
  self : NativeLocalFileEffectPorts[ScopeIssue],
  journal : NativeLocalJournalCapture,
  prepare : () -> T raise Error,
) -> T raise Error {
  let (prepared, returned) = match
    journal.with_original_request_execution(
      self.enter_request,
      () => Ok(prepare()) catch { issue => Err(issue) },
      self.leave_request,
    ) {
    Ok(value) => value
    Err(issue) => raise (self.request_scope_error)(issue)
  }
  match (prepared, returned) {
    (Ok(value), Ok(_)) => value
    (Ok(_), Err(issue)) => raise (self.request_scope_error)(issue)
    (Err(issue), returned) => raise (self.request_body_error)(issue, returned)
  }
}

///|
fn[T] require_direct_file_effect_authority(
  outcome : Result[
    Result[T, NativeClientSourceWorkIssue],
    NativeLocalAdoptionIssue,
  ],
) -> T raise NativeLocalDirectFileEffectIssue {
  match outcome {
    Ok(Ok(value)) => value
    Ok(Err(issue)) => raise Authority(issue)
    Err(issue) => raise Journal(issue)
  }
}

///|
fn NativeLocalEffectCompilation::prepare_direct_file_plan(
  self : Self,
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  query_contracts~ : (String, String)? = None,
) -> @local.ClientInstalledEffectManagedPlan raise NativeLocalFileEffectPlanIssue {
  let limits = local_project_mock_file_limits()
  self.prepare_file_plan(
    installations,
    contracts,
    {
      max_columns: 100,
      max_order_work: limits.max_work,
      max_bytes: limits.page.max_bytes,
      max_nodes: limits.page.max_nodes,
      max_depth: limits.page.max_depth,
    },
    record_bytes,
    capture_recipes,
    query_contracts~,
    provider_factory=native_local_request_provider_factory(),
  )
}

///|
// Borrow the exact ordered acquisition owned by this prepared Effect Plan.
// A typed row reader for another installed declaration cannot replace it.
fn native_http_effect_whole_source_matches(
  plan : @local.ClientInstalledEffectManagedPlan,
  index : Int32,
  source : LocalProjectMockEffectSourceInput,
) -> Bool {
  guard @local.prepared_installed_effect_managed_whole_source(plan, index)
    is Ok((whole, acquisition, capacity)) else {
    return false
  }
  let provider = match source._retained_reader {
    Rows(row) => row.provider.capacity()
    Files(_, listing) => listing.capacity()
  }
  @local.check_installed_whole_source_capacity(capacity, acquisition, provider) &&
  @rows.check_row_input_acquisition_original(
    acquisition,
    source._retained_source._retained_declaration,
    whole,
  )
  is Ok(_)
}

///|
/// Prepare and adopt the checked Plan in its existing Request scope. Retain
/// the same Work before returning the borrowed body or entering the DAG.
pub fn[I] NativeLocalEffectCompilation::adopt_file_effect_work(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  max_bytes : Int32,
  retain : (NativeLocalFileEffectWork) -> Unit,
  body_returned : () -> Unit,
  query_contracts~ : (String, String)? = None,
  model_work~ : (() -> NativeClientMockModelWork?)? = None,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] raise NativeLocalFileEffectPlanIssue {
  guard @resources.preparation_body_borrow_value(body) is Some(prepared) else {
    return Err(Body(BorrowReturned))
  }
  let capture_recipes = []
  let plan = match self._retained_models {
    [] =>
      self.prepare_direct_file_plan(
        installations,
        contracts,
        max_bytes,
        capture_recipes,
        query_contracts~,
      )
    [selected] => {
      guard model_work is Some(borrow_model) else {
        raise NativeLocalFileEffectPlanIssue::ModelUnavailable
      }
      let limits = selected._retained_limits
      let model = match self.prepare_file_model_demand() {
        Ok(demand) => demand
        Err(issue) => raise NativeLocalFileEffectPlanIssue::ModelDemand(issue)
      }
      let provider = @infer.composed_local_provider(
        selected.graph.occurrence,
        limits,
        inputs => {
          guard inputs.is_empty() && borrow_model() is Some(work) else {
            return Err(@infer.InvalidAdvance)
          }
          work
          .borrow_opened_original_model()
          .map_err(_ => @infer.InvalidAdvance)
        },
        _ => @connector.ComputeUnsupported,
      )
      let plan = self.prepare_file_plan(
        installations,
        contracts,
        limits.identity.wire,
        max_bytes,
        capture_recipes,
        model=Some(model),
        provider_factory=_ => [provider],
      )
      if selected.provider is HttpModel(_) {
        for index, source in self._retained_sources {
          if !native_http_effect_whole_source_matches(plan, index, source) {
            raise NativeLocalFileEffectPlanIssue::HttpSourceUnavailable
          }
        }
      }
      plan
    }
    _ => raise NativeLocalFileEffectPlanIssue::ModelUnavailable
  }
  let work = NativeLocalFileEffectWork::new(
    self, prepared, plan, capture_recipes,
  )
  retain(work)
  self
  .adopt_file_plan(parent, input, body, plan, body_returned, scope => {
    work.scope = Some(scope)
  })
  .map(managed => (work, managed))
}

///|
/// Open the selected Store after the original acceptance and bind its
/// cancellation holding before any physical task starts.
fn NativeLocalEffectCompilation::accept_file_work_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  submission : NativeLocalFileEffectSubmission,
  max_bytes : Int32,
  open_store : () -> (NativeLocalStoreOperation, @publication_store.Store) raise Error,
) -> (
  NativeClientSubmittedIntentRecord,
  NativeLocalStoreOperation,
  @publication_store.Store,
) raise Error {
  let accepted = match
    self.accept_in_original_read(
      journal,
      policy,
      submission.reference,
      submission.preparation,
      installation.retention,
      submission.issued_at,
      submission.now,
    ) {
    Ok(Ok(value)) => value
    Ok(Err(issue)) =>
      raise NativeLocalFileEffectAcceptanceIssue::Materials(issue)
    Err(issue) => raise NativeLocalFileEffectAcceptanceIssue::Journal(issue)
  }
  let (operation, store) = open_store()
  let (principal, connection) = policy.subjects()
  if journal.bind_original_cancellation_publication(
      principal,
      connection,
      self.request,
      store,
      installation.namespace_id,
      max_bytes,
      https_write=policy.configured_https_write().map(pair => pair.1),
    )
    is Err(issue) {
    raise NativeLocalFileEffectAcceptanceIssue::Publication(issue)
  }
  (accepted, operation, store)
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::capture_file_sources_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  authorize : (String, String) -> Unit raise Error,
  progress : () -> Unit raise Error,
) -> (String, String) raise Error {
  let started = (ports.clock)()
  self.acquisition.capture_all(
    self.first,
    run,
    ports.arena,
    ports.execution,
    authorize~,
    progress~,
    open_in_request=task => ports.with_request(journal, () => task()),
    with_request=task => ports.with_request(journal, () => task()),
    root_primitives?=ports.root_primitives,
  )
  let completed = (ports.clock)()
  (started, completed)
}

///|
pub(all) suberror NativeLocalFileEffectModelIssue {
  PlanUnavailable
  WorkUnavailable
  Work(NativeClientMockModelIssue)
  Start(NativeClientMockModelIssue)
  Authority(NativeClientMockModelIssue)
  Input(String)
  Retention(NativeLocalAdoptionIssue)
  SourceIdentity(NativeLocalEffectSourceIdentityIssue)
  Step(String, NativeClientMockModelIssue)
  Store(NativeLocalStoreOperationIssue)
}

///|
/// Capture and run the accepted Model on its original File inputs and Store.
async fn[ScopeIssue] NativeLocalFileEffectWork::run_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  submission : NativeLocalFileEffectSubmission,
  installation : @local.ClientLocalRunInstallationData,
  installations : Array[LocalProjectMockWriteInstallation],
  record_bytes : Int32,
  model : NativeLocalFileEffectModelPorts,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  retain_start : (
    NativeClientWorkFirstStart,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Unit,
) -> NativeClientSubmittedIntentRecord raise Error {
  let (principal, connection) = policy.subjects()
  let first = self.first
  let { files, adoption_cid, models, await_io, } = model
  guard first._retained_models is [selected] &&
    self.acquisition.sources.is_empty() &&
    first.matches_model_work_before_store(models) else {
    raise NativeLocalFileEffectModelIssue::PlanUnavailable
  }
  let (accepted, operation, store) = first.accept_file_work_in_original_read(
    journal,
    policy,
    installation,
    submission,
    record_bytes,
    ports.open_store,
  )
  let https_write = policy.configured_https_write().map(pair => pair.1)
  if selected.provider is HttpModel(installed) {
    guard first.model_compiled is Some(compiled) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let work = match
      prepare_native_client_model_http_work(
        operation,
        first.request,
        compiled,
        first.definition,
        selected.graph,
        installed,
        store,
        selected._retained_limits,
        principal,
        connection,
        installation.namespace_id,
        ports.clock,
        https_write~,
      ) {
      Ok(work) => work
      Err(issue) => raise NativeLocalFileEffectModelIssue::Work(issue)
    }
    models.push(work)
  }
  guard models is [work] else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  if work.claim_start_in_original_read(
      connection,
      start => retain_start(start, operation, store),
      https_write~,
    )
    is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Start(issue)
  }
  let (started, completed) = self.capture_file_sources_in_original_read(
    journal,
    run,
    ports,
    fn(source_connection, resource) raise Error {
      if work.require_source_in_original_read(
          connection,
          source_connection,
          resource,
          https_write~,
        )
        is Err(issue) {
        raise NativeLocalFileEffectModelIssue::Authority(issue)
      }
    },
    fn() raise Error {
      if work.require_effect_read_progress_in_original_read() is Err(issue) {
        raise NativeLocalFileEffectModelIssue::Authority(issue)
      }
    },
  )
  guard self.scope is Some(scope) else {
    raise NativeLocalFileEffectContentIssue::Preparation(
      "LocalOriginalModelContentUnavailable",
    )
  }
  self.capture_model_content_in_original_read(
    journal, run, scope, work, store, installation, record_bytes, files, connection,
    adoption_cid, completed, ports,
  )
  let model_max_work = self.open_captured_model_in_original_read(
    journal, run, scope, work, started, completed, ports,
  )
  work.drive_file_effect_in_original_read(
    journal,
    store,
    record_bytes,
    model_max_work,
    ports,
    async fn(work, store) raise Error { await_io(work, operation, store) },
  )
  prepare_effect_model_observation(journal, work, ports)
  self.retain_completed_model_effect_host(journal, run, work, ports)
  self.retain_local_effect_model_observation(journal, work, ports)
  self.prepare_model_effect_proposals(
    journal,
    run,
    work,
    files,
    installation.retention,
    record_bytes,
    ports,
  )
  self.finish_model_effect_in_original_read(
    journal, run, policy, store, installation, models, installations, record_bytes,
    ports,
  )
  accepted
}

///|
/// Advance the same accepted File Effect through capture, computation and
/// the waiting checkpoint. No approval or target mutation occurs here.
fn[ScopeIssue] NativeLocalFileEffectWork::run_direct_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
  installation : @local.ClientLocalRunInstallationData,
  submission : NativeLocalFileEffectSubmission,
  run : @local.ClientInstalledManagedRun,
  installations : Array[LocalProjectMockWriteInstallation],
  max_bytes : Int32,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  retain_start : (
    NativeClientWorkFirstStart,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Unit,
) -> NativeClientSubmittedIntentRecord raise Error {
  let request = self.first.request
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  guard self.source_start is None && self.acquisition.sources.is_empty() else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let (accepted, operation, store) = self.first.accept_file_work_in_original_read(
    journal,
    policy,
    installation,
    submission,
    max_bytes,
    ports.open_store,
  )
  let current = () => {
    self.read_lifetime.is_live() &&
    (ports.owner_current)() &&
    @host.client_effect_run_start_current(
      self.first.allowed,
      self.first.definition,
      (ports.clock)(),
    )
  }
  let start = require_direct_file_effect_authority(
    journal.claim_effect_start_in_original_read(
      request,
      principal,
      connection,
      current,
      token => {
        self.source_start = Some(token)
        retain_start(token, operation, store)
      },
      https_write~,
    ),
  )
  let authorize = fn(source_connection, resource) raise Error {
    require_direct_file_effect_authority(
      journal.require_effect_source_in_original_read(
        start,
        request,
        principal,
        connection,
        source_connection,
        resource,
        current,
        https_write~,
      ),
    )
  }
  let progress = fn() raise Error {
    require_direct_file_effect_authority(
      journal.require_effect_work_progress_in_original_read(
        start, request, current,
      ),
    )
  }
  let (started, completed) = self.capture_file_sources_in_original_read(
    journal, run, ports, authorize, progress,
  )
  let bound = self.first.bound
  let (host, captured, direct) = ports.with_request(journal, () => {
    let (host, captured) = match
      self.first.open_file_effect_source_host(
        run,
        bound,
        self.acquisition.captured_inputs,
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.effect_host = Some(host)
    self.effect_capture = Some(captured)
    let evidence = if self.first.is_mock_values_create() {
      guard installation.source_free is Some(values) else {
        raise NativeLocalDirectFileEffectIssue::Evidence(Coverage)
      }
      self.first.issue_file_effect_values_evidence(
        run,
        self._retained_plan,
        bound,
        captured,
        values.result_policy_cid,
        held => self.direct_sources = Some(held),
      )
    } else {
      self.issue_direct_file_source_evidence(
        run, bound, captured, started, completed,
      )
    }
    match evidence {
      Ok(direct) => (host, captured, direct)
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
    }
  })
  require_direct_file_effect_authority(
    journal.require_effect_start_in_original_read(
      start,
      request,
      principal,
      connection,
      current,
      https_write~,
    ),
  )
  let (execution, proposals, observation, invocation, limits) = ports.with_request(
    journal,
    () => {
      let current_execution = () => {
        (ports.execution_current)() &&
        direct.captures.all(@execution_query.captured_source_available)
      }
      let execution = match
        self.first.drive_file_effect_tasks(
          run,
          host,
          captured,
          current_execution,
          start_time=Some(ports.clock),
        ) {
        Ok(execution) => {
          self.suffix = Some(execution)
          execution
        }
        Err(failure) => {
          self.suffix_failure = Some(failure)
          raise NativeLocalDirectFileEffectIssue::Execution(
            @local.local_values_execution_failure_issue(failure),
          )
        }
      }
      let (proposals, observation, invocation, limits) = prepare_native_local_direct_effect_proposals(
        run,
        {
          first: self.first,
          prepared: self._retained_prepared,
          plan: self._retained_plan,
          capture_recipes: self._retained_import_recipes,
          direct,
          captured,
          host,
          execution,
          acquisition: self.acquisition,
        },
        installation.retention,
        max_bytes,
        held => self.proposals = Some(held),
        ports.report_proposal,
      )
      (execution, proposals, observation, invocation, limits)
    },
  )
  observe_native_local_file_effect_targets(
    run,
    self._retained_prepared,
    request,
    self._retained_plan,
    proposals.inputs,
    proposals.members.length(),
    index => proposals.members[index].rows,
    installations,
    self.targets,
    authorize,
    progress,
    task => ports.with_request(journal, task),
    ports.report_target,
    root_primitives?=ports.root_primitives,
  )
  let retention = match
    policy.retention_dependency_bodies_in_original_read(journal, request) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  self.prepare_file_effect_review_outputs_in_original_read(
    journal,
    run,
    { captured, proposals, materials: self.first.materials, execution, limits, },
    installations,
    installation.store_authority_cid,
    max_bytes,
    () => (observation, invocation, [], direct.observations, None),
    preview => {
      self.bind_direct_dependencies(
        run,
        direct,
        proposals,
        preview,
        retention,
        installation.store_authority_cid,
        max_bytes,
        ports.report_proposal,
        values_installation=installation.source_free,
      )
    },
    ports,
  )
  match
    self.save_review_in_original_read(
      journal,
      store,
      installation,
      [],
      principal,
      connection,
      ports.clock,
      Some(current),
      max_bytes,
      https_write~,
    ) {
    Ok(_) => accepted
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Review(issue)
  }
}
