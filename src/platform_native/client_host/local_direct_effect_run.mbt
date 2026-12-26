///|
pub(all) suberror NativeLocalDirectFileEffectIssue {
  Unavailable
  Journal(NativeLocalAdoptionIssue)
  Authority(NativeClientSourceWorkIssue)
  Host(@local.ClientInstalledManagedRunIssue)
  Evidence(NativeLocalEffectSourceIdentityIssue)
  Execution(@local.LocalValuesExecutionIssue)
  Store(NativeLocalStoreOperationIssue)
  Target(NativeLocalFileEffectTargetIssue)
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
pub(all) struct NativeLocalRegisteredEffectTargetInput {
  prepared : @host.PreparedClientEffectComputation
  request : @host.ClientRequestIdentity
  compilation : @host.ClientEffectCompilation
  managed : @local.ClientInstalledManagedRun
  plan : @local.ClientInstalledEffectManagedPlan
  invocation : @publication.PublicationContract
  proposal_wires : FixedArray[(String, String)]
  current : () -> Bool
  lend_local_describe : NativeLocalRegisteredDescribeLoan
}

///|
pub(all) struct NativeLocalRegisteredEffectSourcePorts {
  sources : Array[NativeLocalEffectSiteSource]
  read_source : NativeLocalSiteRead
  live : () -> Bool
}

///|
pub(all) struct NativeLocalRegisteredEffectPorts {
  source : NativeLocalRegisteredEffectSourcePorts?
  target : NativeLocalRegisteredEffectTarget
  stop : () -> Unit
}

///|
pub(all) enum NativeLocalRegisteredEffectTarget {
  InstalledCreate(NativeRegisteredCreateSubmission)
  InstalledMutation(NativeRegisteredMutationSubmission)
  TransitionalEffect(NativeLocalTransitionalEffectTarget)
}

///|
priv enum NativeRegisteredTargetCapture {
  CapturedCreate(NativeRegisteredCreateCapture)
  CapturedMutation(NativeRegisteredMutationCapture)
}

///|
pub(all) struct NativeLocalTransitionalEffectTarget {
  observe_target : async (NativeLocalRegisteredEffectTargetInput) -> Result[
    NativeLocalRegisteredEffectPreviewTarget,
    NativeLocalFileEffectTargetIssue,
  ] noraise
  retain_recovery : async (FixedArray[@effect.EffectDispatchKey]) -> Result[
    @mock_review.EffectConnectorRecovery,
    NativeLocalFileEffectTargetIssue,
  ] noraise
  return_targets : async () -> Bool noraise
}

///|
pub async fn NativeLocalRegisteredEffectTarget::return_targets(
  self : Self,
) -> Bool noraise {
  match self {
    InstalledCreate(create) => create.return_observation()
    InstalledMutation(linked) => linked.return_observation()
    TransitionalEffect(legacy) => (legacy.return_targets)()
  }
}

///|
pub fn NativeRegisteredEffectPlan::bind_transport(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  transport : NativeRegisteredCreateTransport[Unit],
  close_key : NativeLocalHttpSourceCleanup,
  diagnostic_ceiling : Int32,
) -> NativeLocalRegisteredEffectTarget {
  match self {
    Create(plan) =>
      InstalledCreate({
        plan,
        runtime,
        transport,
        close_key,
        diagnostic_ceiling,
      })
    Mutation(plan) =>
      InstalledMutation({
        plan,
        runtime,
        transport,
        close_key,
        diagnostic_ceiling,
      })
  }
}

///|
fn NativeLocalRegisteredEffectTarget::direct_delivery(
  self : Self,
) -> NativeDirectRegisteredDelivery? {
  match self {
    InstalledCreate(create) => Some(create.direct_delivery())
    InstalledMutation(linked) => Some(linked.direct_delivery())
    TransitionalEffect(_) => None
  }
}

///|
pub(all) struct NativeLocalFileEffectRunOutcome {
  accepted : NativeClientSubmittedIntentRecord
  failure : Error?
}

///|
/// Run the accepted Effect from the adopted File Work. The checked occurrence
/// selects its Model once. The original Work retains its Review or application.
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
  registered~ : NativeLocalRegisteredEffectPorts? = None,
) -> NativeLocalFileEffectRunOutcome raise Error {
  let mut started = None
  let retain_start = (accepted, start, operation, store) => {
    started = Some((accepted, start, operation, store))
  }
  try {
    let accepted = if self.first._retained_models.is_empty() {
      self.run_direct_in_original_read(
        journal, policy, installation, submission, run, installations, record_bytes,
        ports, retain_start, registered,
      )
    } else {
      self.run_model_in_original_read(
        journal, run, policy, submission, installation, installations, record_bytes,
        model, ports, retain_start, registered,
      )
    }
    let review = match self.source_review {
      Some(_) as review => review
      None =>
        match model.models {
          [work] => work.effect_review
          _ => None
        }
    }
    if started is Some((_, start, operation, _)) &&
      review is Some({ waiting: Some(waiting), .. }) {
      operation.receiver.run_stop_after_return = Some(() => {
        journal
        .retain_waiting_effect_stop_after_return(
          submission.reference,
          start,
          waiting,
          policy,
          self.acquisition.returned_source_credentials,
        )
        .map(_ => None)
      })
    }
    { accepted, failure: None, }
  } catch {
    failure => {
      guard started is Some((accepted, start, operation, store)) else {
        raise failure
      }
      // A physical dispatch or publication may already have committed.
      // The retained direct ledger owns recovery after this boundary.
      if failure
        is (DirectRegisteredApplication(_) | DirectRegisteredReceipts(_)) ||
        self._retained_direct_publication is Some(_) {
        raise failure
      }
      self.read_lifetime.stop()
      let targets_returned = match registered {
        Some(physical) =>
          @async.protect_from_cancel(async fn() {
            physical.target.return_targets()
          }) catch {
            _ => false
          }
        None => true
      }
      match
        self.retain_failed_file_effect_in_original_read(
          journal,
          policy,
          submission.reference,
          operation,
          store,
          start,
          run,
          model.models,
          ports,
          targets_returned,
          file_effect_terminal_failure(failure),
        ) {
        Ok(saved) if saved.is_unpublished_terminal() =>
          { accepted, failure: Some(failure), }
        Ok(_) => raise failure
        Err(recording) =>
          raise NativeLocalFileEffectUnrecordedFailure(failure, recording)
      }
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
fn NativeLocalEffectCompilation::http_effect_whole_sources_match(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Bool {
  if self._retained_models is [{ provider: HttpModel(_), .. }] {
    for index, source in self._retained_sources {
      if !native_http_effect_whole_source_matches(plan, index, source) {
        return false
      }
    }
  }
  true
}

///|
priv struct NativeLocalEffectModelPlan {
  demand : @local.ClientInstalledEffectModelDemand
  provider : @compute_local.ManagedProvider
}

///|
fn NativeLocalEffectCompilation::prepare_effect_model_plan(
  self : Self,
  model_work : (() -> NativeClientMockModelWork?)?,
) -> NativeLocalEffectModelPlan raise NativeLocalFileEffectPlanIssue {
  guard self._retained_models is [selected] && model_work is Some(borrow_model) else {
    raise NativeLocalFileEffectPlanIssue::ModelUnavailable
  }
  let demand = match self.prepare_file_model_demand() {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectPlanIssue::ModelDemand(issue)
  }
  let provider = @infer.composed_local_provider(
    selected.graph.occurrence,
    selected._retained_limits,
    inputs => {
      guard inputs.is_empty() && borrow_model() is Some(work) else {
        return Err(@infer.InvalidAdvance)
      }
      work.borrow_opened_original_model().map_err(_ => @infer.InvalidAdvance)
    },
    _ => @connector.ComputeUnsupported,
  )
  { demand, provider, }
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
  guard @resources.preparation_body_borrow_value(body) is Some(_) else {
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
      let model = self.prepare_effect_model_plan(model_work)
      let limits = selected._retained_limits
      let plan = self.prepare_file_plan(
        installations,
        contracts,
        limits.identity.wire,
        max_bytes,
        capture_recipes,
        model=Some(model.demand),
        provider_factory=_ => [model.provider],
      )
      if !self.http_effect_whole_sources_match(plan) {
        raise NativeLocalFileEffectPlanIssue::HttpSourceUnavailable
      }
      plan
    }
    _ => raise NativeLocalFileEffectPlanIssue::ModelUnavailable
  }
  self.adopt_effect_work_in_original_read(
    parent, input, body, plan, capture_recipes, retain, body_returned,
  )
}

///|
/// Retain the selected connector plan's Work on the original Request before
/// returning its body and transferring custody to the shared managed Run.
pub fn[I] NativeLocalEffectCompilation::adopt_effect_work_in_original_read(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  plan : @local.ClientInstalledEffectManagedPlan,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  retain : (NativeLocalFileEffectWork) -> Unit,
  body_returned : () -> Unit,
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] {
  let work = NativeLocalFileEffectWork::new(
    self,
    self.materials.prepared,
    plan,
    capture_recipes,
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
  registered_plan~ : @local.ClientInstalledEffectManagedPlan? = None,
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
      registered_plan~,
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
    NativeClientSubmittedIntentRecord,
    NativeClientWorkFirstStart,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Unit,
  registered : NativeLocalRegisteredEffectPorts?,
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
    registered_plan=registered.map(_ => self._retained_plan),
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
      start => retain_start(accepted, start, operation, store),
      https_write~,
    )
    is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Start(issue)
  }
  let authorize = fn(source_connection, resource) raise Error {
    if work.require_source_in_original_read(
        connection,
        source_connection,
        resource,
        https_write~,
      )
      is Err(issue) {
      raise NativeLocalFileEffectModelIssue::Authority(issue)
    }
  }
  let (started, completed) = if self.acquisition.catalog_queries.is_empty() {
    self.capture_file_sources_in_original_read(journal, run, ports, authorize, fn() raise Error {
      if work.require_effect_read_progress_in_original_read() is Err(issue) {
        raise NativeLocalFileEffectModelIssue::Authority(issue)
      }
    })
  } else {
    guard work.first_start is Some(start) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let started = (ports.clock)()
    self.capture_catalog_sources(
      run,
      operation,
      start,
      policy,
      installation.namespace_id,
      connection,
      authorize,
      () => self.read_lifetime.is_live() && (ports.owner_current)(),
    )
    (started, (ports.clock)())
  }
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
    journal, run, policy, operation, store, installation, models, installations,
    record_bytes, ports, registered,
  )
  accepted
}

///|
/// Advance the same accepted Effect through capture and computation. The
/// common commit decision selects Review or an authorized registered apply.
async fn[ScopeIssue] NativeLocalFileEffectWork::run_direct_in_original_read(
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
    NativeClientSubmittedIntentRecord,
    NativeClientWorkFirstStart,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Unit,
  registered : NativeLocalRegisteredEffectPorts?,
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
    registered_plan=registered.map(_ => self._retained_plan),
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
        retain_start(accepted, token, operation, store)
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
  let source = registered.bind(physical => physical.source)
  let source_access : NativeLocalRelationOriginalAccess? = if source
    is Some(site) {
    guard operation.registered_effect_original_access(
        start,
        policy,
        self.first.definition,
      )
      is Some(base) else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    Some({ base, source: RegisteredEffectSources(site.sources), })
  } else {
    None
  }
  let (started, completed) = if registered is Some(physical) &&
    source is Some(site) &&
    source_access is Some(access) {
    let started = (ports.clock)()
    self.capture_registered_sources(
      run,
      operation,
      start,
      access,
      installation.namespace_id,
      site,
      physical.stop,
      current,
    )
    (started, (ports.clock)())
  } else if !self.acquisition.catalog_queries.is_empty() {
    let started = (ports.clock)()
    self.capture_catalog_sources(
      run,
      operation,
      start,
      policy,
      installation.namespace_id,
      connection,
      authorize,
      () => self.read_lifetime.is_live() && (ports.owner_current)(),
    )
    (started, (ports.clock)())
  } else {
    self.capture_file_sources_in_original_read(
      journal, run, ports, authorize, progress,
    )
  }
  let (host, captured, direct) = self.capture_direct_effect_in_original_read(
    journal,
    run,
    installation,
    (started, completed),
    fn() raise Error {
      match source_access {
        Some(access) =>
          if access.require_registered_effect_current(start, current)
            is Err(issue) {
            raise NativeLocalDirectFileEffectIssue::Authority(issue)
          }
        None =>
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
      }
    },
    ports,
  )
  let (execution, proposals, observation, invocation, limits) = ports.with_request(
    journal,
    () => {
      if registered is Some(_) &&
        (source is Some(_) || direct.captures.is_empty()) {
        guard operation.install_registered_effect_execution_decision_recorder(
          start,
          policy,
          @strategy.captured_effect_run_dag(captured),
          self.first.definition,
          source.map(site => site.sources).unwrap_or([]),
          current,
        ) else {
          raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
        }
      }
      let execution = self.execute_direct_effect_capture(
        run,
        host,
        captured,
        direct,
        ports.execution_current,
        ports.clock,
      )
      let (proposals, observation, invocation, limits) = prepare_native_local_direct_effect_proposals(
        run,
        {
          first: self.first,
          prepared: self._retained_prepared,
          plan: self._retained_plan,
          producer: if registered is Some(_) {
            Registered
          } else {
            FileRecipes(self._retained_import_recipes)
          },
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
  let (registered_targets, create_capture) = self.observe_effect_targets_in_original_read(
    journal,
    run,
    policy,
    operation,
    installation.namespace_id,
    installations,
    captured,
    proposals,
    invocation,
    ports,
    authorize,
    progress,
    registered,
    source_access~,
  )
  let retention = match
    policy.retention_dependency_bodies_in_original_read(journal, request) {
    Ok(value) => value
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Journal(issue)
  }
  let preview = self.prepare_file_effect_review_outputs_in_original_read(
    journal,
    run,
    {
      captured,
      proposals,
      materials: self.first.materials,
      execution: Some(execution),
      limits,
    },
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
    registered_targets~,
  )
  let commit_route = self.effect_commit_route_in_original_read(
    journal,
    operation,
    policy,
    installation.namespace_id,
    preview,
    installations,
    registered_targets,
  )
  let connector_recovery = self.seal_effect_connector_recovery_in_original_read(
    journal,
    operation,
    installation.namespace_id,
    proposals,
    preview,
    create_capture,
    ports,
    progress,
    registered,
  )
  if commit_route is ApplyWithCurrentAccount &&
    registered is Some({ target, stop, .. }) &&
    target.direct_delivery() is Some(delivery) {
    self.apply_and_publish_direct_registered(
      journal,
      operation,
      store,
      installation,
      policy,
      submission.reference,
      run,
      delivery,
      connector_recovery,
      ports,
      current,
      stop,
    )
    return accepted
  }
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
      connector_recovery~,
    ) {
    Ok(_) => accepted
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Review(issue)
  }
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::observe_effect_targets_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  namespace_id : String,
  installations : Array[LocalProjectMockWriteInstallation],
  captured : @strategy.CapturedEffectRunDAG,
  proposals : NativeLocalEffectProposals,
  invocation : @publication.PublicationContract,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  authorize : (String, String) -> Unit raise Error,
  progress : () -> Unit raise Error,
  registered : NativeLocalRegisteredEffectPorts?,
  source_access~ : NativeLocalRelationOriginalAccess? = None,
) -> (
  Array[NativeLocalRegisteredEffectPreviewTarget]?,
  NativeRegisteredTargetCapture?,
) raise Error {
  let request = self.first.request
  let target_capture : Ref[NativeRegisteredTargetCapture?] = Ref(None)
  let registered_targets = match registered {
    Some(physical) => {
      guard proposals.members is [proposal] &&
        proposal._retained_artifact is Some(artifact) else {
        raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
      }
      if proposal.rows.length() > @host.CLIENT_EFFECT_DISPATCH_RUN_ROWS {
        raise NativeLocalDirectFileEffectIssue::Host(InsufficientCapacity)
      }
      progress()
      let capture_current = () => {
        self.read_lifetime.is_live() &&
        (ports.execution_current)() &&
        @host.client_effect_run_start_current(
          self.first.allowed,
          self.first.definition,
          (ports.clock)(),
        ) &&
        self.preparation_capture_current(
          captured, proposals, proposal, artifact, invocation,
        )
      }
      let describe_account = match physical.target {
        TransitionalEffect(_) =>
          policy.registered_describe_account_in_original_read(
            journal,
            request,
            source_access~,
          )
        InstalledCreate(_) | InstalledMutation(_) => None
      }
      let input : NativeLocalRegisteredEffectTargetInput = {
        prepared: self._retained_prepared,
        request,
        compilation: self.first.allowed.compilation,
        managed: run,
        plan: self._retained_plan,
        invocation,
        proposal_wires: FixedArray::from_array(proposal.rows),
        current: capture_current,
        lend_local_describe: (
          resource,
          target,
          mapping,
          account,
          configuration,
          scope,
        ) => {
          self.lend_registered_effect_describe(
            policy, describe_account, invocation, capture_current, resource, target,
            mapping, account, configuration, scope,
          )
        },
      }
      if physical.target is InstalledCreate(create) {
        guard create.runtime_cid() is Some(runtime_cid) &&
          proposals.construction is Some(construction) else {
          raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
        }
        target_capture.val = Some(
          ports.with_request(journal, () => {
            let original = create.plan.capture_rows(
              runtime_cid,
              proposal.rows,
              construction,
              ports.report_proposal,
            )
            if construction.yield_operation_workspace() is Err(issue) {
              raise NativeLocalDirectFileEffectIssue::Target(Managed(issue))
            }
            CapturedCreate(original)
          }),
        )
      }
      if physical.target is InstalledMutation(linked) {
        guard linked.runtime_cid() is Some(runtime_cid) &&
          proposals.construction is Some(construction) else {
          raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
        }
        target_capture.val = Some(
          ports.with_request(journal, () => {
            let original = linked.plan.capture_rows(
              runtime_cid,
              proposal.rows,
              construction,
              ports.report_proposal,
            )
            if construction.yield_operation_workspace() is Err(issue) {
              raise NativeLocalDirectFileEffectIssue::Target(Managed(issue))
            }
            CapturedMutation(original)
          }),
        )
      }
      let target = match
        operation.with_original_controlled_work(
          namespace_id,
          @host.client_request_authority_scope_cid(request),
          @publication.publication_contract_identity(self.first.definition),
          async fn() noraise {
            let observed = match physical.target {
              InstalledCreate(create) => {
                guard target_capture.val is Some(CapturedCreate(capture)) else {
                  return Err(
                    NativeLocalDirectFileEffectIssue::Target(Unavailable),
                  )
                }
                Ok(
                  create.observe_target(
                    operation,
                    policy,
                    input,
                    capture,
                    ports.root_primitives,
                  ),
                ) catch {
                  issue => Err(issue)
                }
              }
              InstalledMutation(linked) => {
                guard target_capture.val is Some(CapturedMutation(capture)) else {
                  return Err(
                    NativeLocalDirectFileEffectIssue::Target(Unavailable),
                  )
                }
                Ok(
                  linked.observe_target(
                    operation,
                    policy,
                    input,
                    capture,
                    ports.root_primitives,
                  ),
                ) catch {
                  issue => Err(issue)
                }
              }
              TransitionalEffect(legacy) => (legacy.observe_target)(input)
            }
            observed.map_err(issue => {
              NativeLocalDirectFileEffectIssue::Target(issue)
            })
          },
          issue => NativeLocalDirectFileEffectIssue::Store(issue),
          stop=Some(physical.stop),
        ) {
        Ok(target) => target
        Err(issue) => raise issue
      }
      progress()
      guard self.preparation_capture_current(
        captured, proposals, proposal, artifact, invocation,
      ) else {
        raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
      }
      Some([target])
    }
    None => {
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
      None
    }
  }
  (registered_targets, target_capture.val)
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::seal_effect_connector_recovery_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  namespace_id : String,
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  target_capture : NativeRegisteredTargetCapture?,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  progress : () -> Unit raise Error,
  registered : NativeLocalRegisteredEffectPorts?,
) -> Array[@mock_review.EffectConnectorRecovery] raise Error {
  let request = self.first.request
  match registered {
    None => []
    Some(physical) => {
      let keys = FixedArray::from_array(preview._retained_keys[0])
      let recovery = match physical.target {
        InstalledCreate(_) => {
          guard target_capture is Some(CapturedCreate(capture)) else {
            raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
          }
          ports.with_request(journal, () => {
            capture.seal_recovery(keys) catch {
              issue => raise NativeLocalDirectFileEffectIssue::Target(issue)
            }
          })
        }
        InstalledMutation(_) => {
          guard target_capture is Some(CapturedMutation(capture)) &&
            proposals.construction is Some(construction) else {
            raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
          }
          ports.with_request(journal, () => {
            capture.seal_recovery(keys, (held, peak) => {
              construction.prepare_body(
                ports.report_proposal,
                @execution.execution_capacity(held, peak),
              )
            }) catch {
              issue => raise NativeLocalDirectFileEffectIssue::Target(issue)
            }
          })
        }
        TransitionalEffect(legacy) =>
          match
            operation.with_original_controlled_work(
              namespace_id,
              @host.client_request_authority_scope_cid(request),
              @publication.publication_contract_identity(self.first.definition),
              async fn() noraise {
                (legacy.retain_recovery)(keys).map_err(issue => {
                  NativeLocalDirectFileEffectIssue::Target(issue)
                })
              },
              issue => NativeLocalDirectFileEffectIssue::Store(issue),
              stop=Some(physical.stop),
            ) {
            Ok(recovery) => recovery
            Err(issue) => raise issue
          }
      }
      progress()
      // Transfer the sealed wire to the original Request before returning the
      // connector's capture. The review writer accounts for its own encoding.
      ports.with_request(journal, () => {
        let construction = proposals.construction.unwrap_or_else(() => {
          raise NativeLocalEffectPreviewIssue::Stage(Construction, None)
        })
        let capacity = @execution.preparation_representation_cost({
          record_headers: 2L,
          reference_slots: 4L,
          scalar_words: 0L,
          owned_utf16_units: recovery.kind.length().to_int64() +
          recovery.observation_cid.length().to_int64() +
          recovery.wire.length().to_int64(),
          owned_wire_bytes: 0L,
        }).bind(bytes => @execution.execution_capacity(bytes, bytes))
        match construction.prepare_body_result(capacity) {
          Ok(_) => ()
          Err(issue) => {
            (ports.report_proposal)(issue)
            raise NativeLocalEffectPreviewIssue::Stage(
              Construction,
              Some(issue),
            )
          }
        }
      })
      if !physical.target.return_targets() {
        raise NativeLocalDirectFileEffectIssue::Target(CleanupPending)
      }
      [recovery]
    }
  }
}

///|
/// Open the original captured graph and bind its evidence before the selected
/// backend supplies targets or a Preview. The start stays owned by this Run.
fn[ScopeIssue] NativeLocalFileEffectWork::capture_direct_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  installation : @local.ClientLocalRunInstallationData,
  source_time : (String, String),
  require_started : () -> Unit raise Error,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedEffectRunDAG,
  NativeLocalFileEffectEvidence,
) raise Error {
  let (started, completed) = source_time
  let bound = self.first.bound
  let (host, captured, direct) = ports.with_request(journal, () => {
    let (host, captured) = match
      self.first.open_file_effect_source_host(
        run,
        bound,
        self.acquisition.captured_inputs,
        catalog=self.acquisition.catalog_captures,
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.effect_host = Some(host)
    self.effect_capture = Some(captured)
    // Opening the checked DAG already proved that a zero-input capture is
    // source-free. The selected Effect connector does not affect this proof.
    let evidence = if self.acquisition.captured_inputs.is_empty() &&
      self.acquisition.catalog_captures.is_empty() {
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
  require_started()
  (host, captured, direct)
}

///|
/// Retain the completed original computation before any member-specific
/// capture. A failed task leaves its existing cleanup on the same work.
fn NativeLocalFileEffectWork::execute_direct_effect_capture(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  direct : NativeLocalFileEffectEvidence,
  current : () -> Bool,
  clock : () -> String,
) -> @local.LocalValuesExecution raise Error {
  let current_execution = () => {
    current() && direct.captures.all(@execution_query.captured_source_available)
  }
  let execution = match
    self.first.drive_file_effect_tasks(
      run,
      host,
      captured,
      current_execution,
      start_time=Some(clock),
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
  execution
}
