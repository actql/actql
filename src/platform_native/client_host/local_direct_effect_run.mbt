///|
pub(all) suberror NativeLocalDirectFileEffectIssue {
  Unavailable
  SourceCapture(@local.ClientSourceCaptureIssue)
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
/// Return the Effect execution family and its closed diagnostic label.
/// Neither includes private inputs or the original exception payload.
pub fn native_local_effect_execution_diagnostic(
  issue : @local.LocalValuesExecutionIssue,
) -> (String, String) {
  let family = match issue {
    ModelApprovalPending(_) => "EffectHostModelApprovalPending"
    ModelActivationRefused => "EffectHostModelActivationRefused"
    ModelDispatchRefused(_) => "EffectHostModelDispatchRefused"
    InvalidLimits => "EffectHostLimits"
    Fenced => "EffectHostFenced"
    UnsupportedGraph => "EffectHostGraph"
    MissingLocalModule => "EffectHostModule"
    Driver(original) => {
      let family = "EffectHostDriver"
      let (cause, _) = @local_driver.local_dispatch_failure_diagnostic(original)
      return (family, family + ":" + cause)
    }
    Compute(_) => "EffectHostCompute"
    Estimate(_) => "EffectHostEstimate"
    FinalizationLimit => "EffectHostFinalization"
    MissingOutput => "EffectHostOutput"
    ReturnAfterFailure(original, _) =>
      return native_local_effect_execution_diagnostic(original)
  }
  (family, family)
}

///|
/// Project the original failure once, after the Work owner has decided
/// whether its terminal state could be recorded. Keep the stage code and
/// the typed cause together, without inspecting transport or private data.
pub fn[T] classify_file_effect_failure(
  original : Error,
  journal~ : (NativeLocalAdoptionIssue) -> T,
  acceptance~ : (NativeClientSubmittedEffectMaterialsIssue) -> T,
  reference~ : (NativeClientRunJournalIssue) -> T,
  source~ : (NativeClientSourceWorkIssue) -> T,
  managed~ : (@local.ClientInstalledManagedRunIssue) -> T,
  execution~ : (@local.LocalValuesExecutionIssue) -> T,
  store~ : (NativeLocalStoreOperationIssue) -> T,
  model~ : (NativeClientMockModelIssue) -> T,
  proposal~ : (NativeLocalEffectProposalIssue) -> T,
  computation~ : (String, NativeLocalEffectComputationIssue) -> T,
) -> (String, T)? {
  match original {
    NativeLocalFileEffectAcceptanceIssue::Journal(issue) =>
      Some(("LocalEffectOriginalAcceptanceUnavailable", journal(issue)))
    NativeLocalFileEffectAcceptanceIssue::Materials(issue) =>
      Some(("LocalEffectOriginalAcceptanceUnavailable", acceptance(issue)))
    NativeLocalFileEffectAcceptanceIssue::Publication(Binding(issue)) =>
      Some(("LocalPublicationBindingUnavailable", journal(issue)))
    NativeLocalFileEffectAcceptanceIssue::Publication(Installation(issue)) =>
      Some(("LocalPublicationBindingUnavailable", reference(issue)))
    NativeLocalDirectFileEffectIssue::Journal(issue) =>
      Some(("LocalOriginalEffectStartUnavailable", journal(issue)))
    NativeLocalDirectFileEffectIssue::Authority(issue) =>
      Some(("LocalSourceAuthorizationUnavailable", source(issue)))
    EffectAccountRefused =>
      Some(("LocalSourceAuthorizationUnavailable", source(AuthorizationDenied)))
    NativeLocalFileEffectAcquisitionIssue::SiteRefused(AccountDenied as issue) =>
      Some(
        ("LocalSourceAuthorizationUnavailable", source(SiteReadFailure(issue))),
      )
    NativeLocalDirectFileEffectIssue::Host(issue) =>
      Some(("LocalOriginalEffectHostUnavailable", managed(issue)))
    NativeLocalDirectFileEffectIssue::Target(Managed(issue)) =>
      Some(("LocalOriginalEffectProposalsUnavailable", managed(issue)))
    NativeLocalDirectFileEffectIssue::Execution(issue) =>
      Some(("LocalOriginalEffectProposalsUnavailable", execution(issue)))
    NativeLocalDirectFileEffectIssue::Store(issue)
    | NativeLocalFileEffectModelIssue::Store(issue) =>
      Some(("LocalBusinessScopeUnavailable", store(issue)))
    NativeLocalDirectFileEffectIssue::Review(Persistence(issue)) =>
      Some(("LocalOriginalEffectReviewPersistenceUnavailable", model(issue)))
    NativeLocalEffectPreviewIssue::_ as issue =>
      Some(
        (
          native_local_effect_preview_issue_code(issue),
          proposal(Preview(issue)),
        ),
      )
    NativeLocalFileEffectModelIssue::Retention(issue) =>
      Some((local_host_issue(issue), journal(issue)))
    NativeLocalEffectComputationIssue::ResultUnavailable as issue => {
      let code = "LocalOriginalEffectComputationResultUnavailable"
      Some((code, computation(code, issue)))
    }
    NativeLocalFileEffectModelIssue::Work(issue) =>
      Some(("LocalOriginalModelWorkUnavailable", model(issue)))
    NativeLocalFileEffectModelIssue::Start(issue) =>
      Some(("LocalOriginalEffectStartUnavailable", model(issue)))
    NativeLocalFileEffectModelIssue::Authority(issue) =>
      Some(("LocalSourceAuthorizationUnavailable", model(issue)))
    NativeLocalFileEffectModelIssue::UnitInvocation(issue) if model_unit_invocation_refusal(
        issue,
      )
      is Some(refusal) => {
      let (code, _) = refusal.diagnostic()
      Some((code, source(SiteReadFailure(refusal))))
    }
    NativeLocalFileEffectModelIssue::Step(_, SourceCapture(issue)) if restored_capture_refusal(
        issue,
      )
      is Some(refusal) => {
      let (code, _) = refusal.diagnostic()
      Some((code, source(RestoredSourceCapture(issue))))
    }
    NativeLocalFileEffectModelIssue::Step(code, issue) =>
      Some((code, model(issue)))
    _ => None
  }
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
  request_scope_error : (
    NativeLocalRequestPreparationScopeIssue[
      NativeLocalAdoptionIssue,
      ScopeIssue,
    ],
  ) -> Error
  request_body_error : (
    Error,
    Result[
      Unit,
      NativeLocalRequestPreparationScopeIssue[
        NativeLocalAdoptionIssue,
        ScopeIssue,
      ],
    ],
  ) -> Error
  report_proposal : (NativeLocalEffectProposalIssue) -> Unit
  report_target : (NativeLocalFileEffectTargetIssue) -> Unit
}

///|
pub(all) struct NativeLocalFileEffectModelPorts {
  files : Array[LocalProjectMockFileSource]?
  adoption_cid : String
  models : Array[NativeClientMockModelWork]
  approval : NativeLocalModelApproval?
  select_evaluation : ((NativeClientMockModelWork) -> Unit)?
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> @local.LocalModelDispatchRefusal? raise Error
}

///|
priv struct NativeLocalRegisteredEffectTargetInput {
  prepared : @host.PreparedClientEffectComputation
  request : @host.ClientRequestIdentity
  member_index : Int32
  managed : @local.ClientInstalledManagedRun
  plan : @local.ClientInstalledEffectManagedPlan
  invocation : @publication.PublicationContract
  current : () -> Bool
  target_reads : NativeLocalEffectReadPermits?
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ]
}

///|
struct NativeLocalRegisteredEffectSourcePorts {
  sources : Array[NativeLocalEffectSiteSource]
  live : () -> Bool
}

///|
struct NativeLocalEffectKeyedFileOriginal {
  site : NativeLocalSiteKeyedPlan
  graph : @host.ClientEffectKeyedPlanGraph
  compiled : @host.ClientCompiledRun
}

///|
pub(all) struct NativeLocalRegisteredEffectPorts {
  target : NativeLocalRegisteredEffectTarget
  stop : () -> Unit
}

///|
pub struct NativeLocalRegisteredEffectTarget {
  priv members : FixedArray[NativeRegisteredMemberTarget]
  priv transport : NativeRegisteredCreateTransport[Unit]?
  priv close_key : NativeLocalHttpSourceCleanup
}

///|
priv enum NativeRegisteredMemberTarget {
  InstalledCreate(NativeRegisteredCreateSubmission)
  InstalledMutation(NativeRegisteredMutationSubmission)
  InstalledStore(NativeLocalProjectFileStorePlan)
}

///|
priv enum NativeRegisteredTargetCapture {
  CapturedCreate(NativeRegisteredCreateCapture)
  CapturedMutation(NativeRegisteredMutationCapture)
  CapturedStore(
    NativeLocalProjectFileStoreInstallation,
    NativeLocalProjectFileStoreCapture,
  )
}

///|
pub async fn NativeLocalRegisteredEffectTarget::return_targets(
  self : Self,
) -> Bool noraise {
  let returned = match self.transport {
    None => true
    Some(transport) => (transport.return_transport)()
  }
  let key = self.close_key.close()
  returned && key
}

///|
pub fn NativeRegisteredEffectPlan::bind_transport(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  transport : NativeRegisteredCreateTransport[Unit],
  close_key : NativeLocalHttpSourceCleanup,
  diagnostic_ceiling : Int32,
) -> NativeLocalRegisteredEffectTarget {
  let members : FixedArray[NativeRegisteredMemberTarget] = self.members.map(selected_member => {
    match selected_member {
      Create(plan) =>
        InstalledCreate({
          plan,
          runtime,
          transport,
          close_key,
          diagnostic_ceiling,
        })
      Store(plan) => InstalledStore(plan)
      Mutation(plan) =>
        InstalledMutation({
          plan,
          runtime,
          transport,
          close_key,
          diagnostic_ceiling,
        })
    }
  })
  { members, transport: Some(transport), close_key, }
}

///|
/// Bind the target selected by the registered Plan to the caller's physical
/// transport or to its already adopted File Store.
pub fn NativeRegisteredEffectPlan::bind_original_target(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  close_key : NativeLocalHttpSourceCleanup,
  diagnostic_ceiling : Int32,
  transport : () -> NativeRegisteredCreateTransport[Unit],
) -> NativeLocalRegisteredEffectTarget? {
  if self.uses_http() {
    Some(
      self.bind_transport(runtime, transport(), close_key, diagnostic_ceiling),
    )
  } else {
    self.bind_project_file_store(close_key)
  }
}

///|
/// A Project-only plan needs no HTTP transport or credential owner.
pub fn NativeRegisteredEffectPlan::bind_project_file_store(
  self : Self,
  close_key : NativeLocalHttpSourceCleanup,
) -> NativeLocalRegisteredEffectTarget? {
  let members = []
  for selected in self.members {
    guard selected is Store(plan) else { return None }
    members.push(InstalledStore(plan))
  }
  Some({ members: FixedArray::from_array(members), transport: None, close_key, })
}

///|
fn NativeLocalRegisteredEffectTarget::bind_project_store_proposal(
  self : Self,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  authority_scope : String,
  current : () -> Bool,
) -> @strategy.CapturedEffectCommandTarget? {
  guard self.members.get(member_index) is Some(InstalledStore(plan)) else {
    return None
  }
  plan.bind_captured_target(
    inputs,
    member_index,
    authority_scope,
    current,
    @host.client_standard_effect_computation_limits().effects.max_work,
  )
}

///|
fn NativeRegisteredMemberTarget::direct_delivery(
  self : Self,
) -> NativeDirectRegisteredDelivery? {
  match self {
    InstalledCreate(create) => Some(create.direct_delivery())
    InstalledMutation(linked) => Some(linked.direct_delivery())
    InstalledStore(_) => None
  }
}

///|
pub(all) struct NativeLocalFileEffectRunOutcome {
  accepted : NativeClientSubmittedIntentRecord
  failure : Error?
  awaiting_failure : Bool
  evaluation_issuer : NativeClientMockModelWork?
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
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> NativeLocalFileEffectRunOutcome raise Error {
  guard self.source_start is None else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let mut started = None
  let retain_start = (accepted, start, operation, store) => {
    self.source_start = Some(start)
    start.journal.observe_managed_work_cleanup(
      run,
      start.request,
      self.first.definition,
    )
    started = Some((accepted, start, operation, store))
  }
  try {
    let accepted = if self.first._retained_models.is_empty() {
      self.run_direct_in_original_read(
        journal, policy, installation, submission, run, installations, record_bytes,
        ports, retain_start, registered, target_recovery,
      )
    } else {
      self.run_model_in_original_read(
        journal, run, policy, submission, installation, installations, record_bytes,
        model, ports, retain_start, registered, target_recovery,
      )
    }
    let review = match self.source_review {
      Some(_) as review => review
      None => model.models.last().bind(work => work.effect_review)
    }
    if started is Some((_, start, operation, store)) &&
      review is Some({ waiting: Some(waiting), .. }) {
      operation.receiver.run_stop_after_return = Some(() => {
        journal.retain_waiting_effect_stop_after_return(
          submission.reference,
          start,
          waiting,
          store,
          policy,
          self.acquisition.returned_source_credentials,
        )
      })
    }
    // A fresh Model call may disclose its selected capture only after
    // the original Checkpoint or direct publication has been confirmed.
    let evaluation_issuer = if model.select_evaluation is Some(_) &&
      (
        review is Some({ waiting: Some(_), .. }) ||
        self._retained_direct_publication is Some(_)
      ) {
      model.models.last()
    } else {
      None
    }
    { accepted, failure: None, awaiting_failure: false, evaluation_issuer, }
  } catch {
    failure => {
      guard started is Some((accepted, start, operation, store)) &&
        start.effect_work_start() is Some(work_start) else {
        raise failure
      }
      let saved = self.finish_failed_file_effect_in_original_read(
        journal,
        policy,
        submission.reference,
        operation,
        store,
        work_start,
        run,
        model.models,
        ports,
        registered,
        failure,
      )
      {
        accepted,
        failure: if saved is Some(state) && state.is_unpublished_terminal() {
          None
        } else {
          Some(failure)
        },
        awaiting_failure: saved is None,
        evaluation_issuer: None,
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
    with_original_request_execution(
      suspend=() => journal.suspend_original_read_for_preparation(),
      resume_read=() => journal.resume_original_read_after_preparation(),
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
fn NativeLocalEffectCompilation::effect_source_readers_match(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Bool {
  if self._retained_sources.is_empty() {
    return true
  }
  guard @local.prepared_installed_effect_source_occurrences(
      plan,
      self.materials.prepared,
      self.request,
    )
    is Ok(Some(_)) else {
    return false
  }
  self._retained_sources.all(source => {
    source._retained_profile.provider is Some(provider) &&
    plan.matches_row_reader(
      source._retained_slot,
      source._retained_coordinates,
      source._retained_source._retained_declaration,
      provider,
    )
  })
}

///|
priv struct NativeLocalEffectModelPlan {
  demand : @local.ClientInstalledEffectModelDemand?
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @compute_local.ManagedProvider,
  ]
}

///|
fn NativeLocalEffectCompilation::prepare_effect_model_plan(
  self : Self,
  model_work : Array[NativeClientMockModelWork],
) -> NativeLocalEffectModelPlan raise NativeLocalFileEffectPlanIssue {
  if self._retained_models.is_empty() {
    guard self.model_compiled is None else {
      raise NativeLocalFileEffectPlanIssue::Managed(ForeignOriginal)
    }
    return {
      demand: None,
      provider_factory: native_local_request_provider_factory(),
    }
  }
  guard self.matches_model_work_before_store(model_work) else {
    raise NativeLocalFileEffectPlanIssue::ModelUnavailable
  }
  let demand = match self.prepare_file_model_demand() {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectPlanIssue::ModelDemand(issue)
  }
  let providers = self._retained_models.mapi((index, selected) => {
    let (enter, leave) = native_original_model_step_ports(
      () => model_work.get(index),
      _ => @connector.ComputeUnsupported,
    )
    @infer.composed_local_provider(
      selected.graph.occurrence,
      selected._retained_limits,
      (task_sequence, inputs) => {
        guard model_work.get(index) is Some(work) else {
          return Err(@infer.InvalidAdvance)
        }
        guard work.effect_model_input is Some(open) else {
          return Err(@infer.InvalidAdvance)
        }
        work.effect_model_input = None
        open(task_sequence, inputs)
      },
      model_fixed_compute_issue,
      OriginalRunModel(enter, leave),
      retain_completed=active => {
        model_work.get(index) is Some(work) &&
        work.retain_managed_task_output(active)
      },
    )
  })
  let provider_factory = if self.model_compiled is Some(compiled) &&
    (
      @host.prepared_client_uses_graph_carrier(compiled.owner) ||
      @host.prepared_client_has_graph_task_output(compiled.owner)
    ) {
    base => {
      // Keep the original Model slots and the Graph provider on the same
      // admitted Compute base. The module still checks unique selection.
      let selected = providers.copy()
      selected.append(@installed_families.graph_only_providers(base))
      selected
    }
  } else {
    _ => providers
  }
  { demand: Some(demand), provider_factory, }
}

///|
/// The fresh and recovered Project use the same checked writer and plan.
fn NativeLocalEffectCompilation::prepare_project_file_effect_plan(
  self : Self,
  inputs : NativeRegisteredEffectInputs,
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  max_bytes : Int32,
  values : @local.ClientLocalValuesInstallationData?,
  model_work : Array[NativeClientMockModelWork],
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
) -> @local.ClientInstalledEffectManagedPlan raise NativeLocalFileEffectPlanIssue {
  let model = self.prepare_effect_model_plan(model_work)
  self.prepare_file_plan(
    inputs,
    installations,
    contracts,
    self.file_effect_capture_wire(),
    max_bytes,
    capture_recipes,
    values~,
    model=model.demand,
    provider_factory=model.provider_factory,
  )
}

///|
/// Prepare and adopt the checked Plan in its existing Request scope. Retain
/// the same Work before returning the borrowed body or entering the DAG.
fn[I] NativeLocalEffectCompilation::adopt_file_effect_work(
  self : Self,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  body : @resources.PreparationBodyBorrow[@host.PreparedClientEffectComputation],
  selected : NativeRegisteredEffectInputs,
  installations : Array[LocalProjectMockWriteInstallation],
  contracts : @local.ClientInstalledSequenceContracts,
  max_bytes : Int32,
  retain : (NativeLocalFileEffectWork) -> Unit,
  body_returned : () -> Unit,
  live : () -> Bool,
  values~ : @local.ClientLocalValuesInstallationData?,
  model_work~ : Array[NativeClientMockModelWork] = [],
) -> Result[
  (NativeLocalFileEffectWork, @local.ClientInstalledManagedRun),
  NativeLocalFileEffectAdoptionIssue,
] raise NativeLocalFileEffectPlanIssue {
  guard @resources.preparation_body_borrow_value(body) is Some(_) else {
    return Err(Body(BorrowReturned))
  }
  let capture_recipes = []
  let plan = self.prepare_project_file_effect_plan(
    selected, installations, contracts, max_bytes, values, model_work, capture_recipes,
  )
  let site = selected.sites.bind(_ => selected.site_ports(live))
  self.adopt_effect_work_in_original_read(
    parent,
    input,
    body,
    plan,
    capture_recipes,
    work => {
      selected.retain_bound_sources(work, site)
      retain(work)
    },
    body_returned,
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
  keyed~ : (NativeLocalSiteKeyedPlan, @local.ClientInstalledSequenceContracts)? = None,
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
  .adopt_file_plan(
    parent,
    input,
    body,
    plan,
    body_returned,
    scopes => work.scopes = Some(scopes),
    keyed=keyed.map(pair => {
      (pair.0, pair.1, original => work.keyed_file = Some(original))
    }),
  )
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
  project_source_selection~ : String?,
  plan~ : @local.ClientInstalledEffectManagedPlan,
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
      project_source_selection~,
      plan~,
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
fn LocalProjectMockEffectSourceInput::effect_read_source(
  self : Self,
  slot : Int32,
) -> NativeLocalEffectSiteSource raise NativeLocalFileEffectAcquisitionIssue {
  let view = match self._retained_reader {
    Rows(binding) => binding.view
    Files(source, listing) => {
      guard source._retained_listings
        .iter()
        .find_first(pair => physical_equal(pair.0, listing))
        is Some((_, binding)) else {
        raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
      }
      binding.listing
    }
  }
  let profile = self._retained_profile
  guard @rows.row_declaration_view(profile.declaration, view.source_ref)
    is Some(original) &&
    original.view_cid == view.view_cid else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  }
  {
    port: Some(self._retained_site),
    slot,
    source_ref: view.source_ref,
    resource: view.resource,
    profile,
    input: self._retained_input,
    coordinates: self._retained_coordinates,
  }
}

///|
// One checked Direct occurrence owns the read. The selected reader keeps
// its currentness checks, physical return and entry ACK.
async fn NativeLocalFileEffectWork::capture_effect_source_occurrence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  access : NativeLocalRelationOriginalAccess,
  ledger : @resources.Ledger,
  occurrence : NativeEffectSourceOccurrence,
  namespace_id : String,
  registered : NativeLocalRegisteredEffectPorts?,
  stopped : Ref[Bool],
  current : () -> Bool,
  owner_current : () -> Bool,
  progress : () -> Unit raise Error,
) -> NativeReceivedEffectSource raise Error {
  let access = occurrence.input.read_access(access, start, occurrence.slot)
  match occurrence.input {
    ResidentQuery(query) => {
      let captured = self.capture_borrowed_query(
        run, operation, start, access, ledger, occurrence, query, namespace_id, owner_current,
      )
      progress()
      captured
    }
    DeclaredFile(_) | SiteRows(_) => {
      guard access.source is RegisteredEffectSources([source]) else {
        raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
      }
      // The selected slot owns the Reader. The registered transport only
      // extends the Site's stop and lifetime, including after restoration.
      let (transport, site) = match occurrence.input {
        SiteRows(_) => (registered, self.acquisition.registered_site)
        _ => (None, None)
      }
      let live = () => {
        self.read_lifetime.is_live() &&
        site.map(owner => (owner.live)()).unwrap_or_else(current)
      }
      progress()
      let captured = self.capture_registered_source(
        run,
        operation,
        start,
        access,
        ledger,
        namespace_id,
        occurrence,
        source,
        stopped,
        transport.map(physical => physical.stop).unwrap_or(() => ()),
        live,
        current,
      )
      progress()
      captured
    }
  }
}

///|
fn NativeRegisteredEffectInput::read_access(
  self : Self,
  access : NativeLocalRelationOriginalAccess,
  start : NativeValuesWorkStart,
  slot : Int32,
) -> NativeLocalRelationOriginalAccess raise NativeLocalFileEffectAcquisitionIssue {
  let (reference, source) : (String, NativeLocalWorkSourceOriginal) = match
    self {
    ResidentQuery(query) =>
      (query.source_ref, ResidentSourceRefs([query.source_ref]))
    DeclaredFile(file) => {
      let source = file.effect_read_source(slot)
      (source.source_ref, RegisteredEffectSources([source]))
    }
    SiteRows(source) => (source.source_ref, RegisteredEffectSources([source]))
  }
  { base: access.base.for_effect_source(start, slot, reference), source, }
}

///|
priv struct NativeEffectReadAccessPlan {
  waiting : Int32?
  parked : Map[Int32, NativeLocalParkedSourceReadGrant]
}

///|
fn NativeLocalFileEffectWork::read_access_approvals(
  self : Self,
  active : NativeValuesWorkStart,
  access : NativeLocalRelationOriginalAccess,
  decisions : @strategy_view.BoundSourceDecisions,
  occurrences : @host.ClientDirectAcquisitionOccurrences,
  policy : NativeLocalRunPolicyBinding,
  store : @publication_store.Store,
  namespace_id : String,
  answer_origin : NativeLocalCheckpointAnswerOrigin?,
  current : () -> Bool,
  clock : () -> String,
) -> NativeEffectReadAccessPlan raise Error {
  let capture = access.base.operation.receiver.capture
  let progress = capture.read_original_source_review_progress(active, decisions)
  let parked = Map([])
  let mut waiting = None
  for slot in 0..<@host.client_direct_acquisition_occurrence_count(occurrences) {
    guard decisions.direct_entry(slot) is Ok((_, decision)) &&
      self.source_at(slot) is Some(input) else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    if self.acquisition.direct_receipts.contains(slot) {
      continue
    }
    let selected = input.read_access(access, active, slot)
    let address = decision.occurrence_address()
    if progress.inventory.pending_read_approval(address) is Some(approval) {
      guard answer_origin is Some(answer_origin) else {
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      }
      let grant = self.read_parked_source_approval(
        capture, store, namespace_id, policy, approval, slot, answer_origin, current,
        clock,
      )
      parked[slot] = grant
      let selected = {
        ..selected,
        base: {
          ..selected.base,
          source_read_grant: ParkedSourceReadGrant(grant),
        },
      }
      if selected.require_current_effect_source(active) is Err(issue) {
        raise before_effect_source_acquisition(issue)
      }
      continue
    }
    match selected.require_current_effect_source(active) {
      Ok(_) => ()
      Err(OriginalOperation(SourceDelegationUnavailable)) =>
        if selected.base.source_read_grant is SignedSourceReadGrant(grant) {
          guard policy.effect_commit_account_in_original_read(
              capture,
              active.request(),
            )
            is Some(account) &&
            authorize_native_local_work_source(
              access.base.principal,
              access.base.connection,
              selected.source,
              (tuple, _) => {
                if grant.answer_current(account, tuple) {
                  Ok(())
                } else {
                  Err(DelegationUnavailable)
                }
              },
            )
            is Ok(_) else {
            raise NativeLocalDirectFileEffectIssue::Authority(
              AuthorizationDenied,
            )
          }
        } else if waiting is None {
          waiting = Some(slot)
        }
      Err(issue) => raise before_effect_source_acquisition(issue)
    }
  }
  if self.keyed_file is Some(lookup) {
    let original = @host.client_keyed_acquisition_check(lookup.site.acquisition)
    let bound = for index in 0..<decisions.occurrences().count() {
      if decisions.at(index) is Some(decision) &&
        decision.delivery is @strategy_view.Lookup(_, _, _) &&
        physical_equal(decision.original, original) {
        break true
      }
    } nobreak {
      false
    }
    guard bound else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    if access.for_keyed_site(lookup.site).require_current_effect_source(active)
      is Err(issue) {
      raise NativeLocalDirectFileEffectIssue::Authority(issue)
    }
  }
  if waiting is None &&
    active is FirstValuesStart(start) &&
    start.target_claim() is Some(claim) &&
    claim.review.source_occurrence() is Some(occurrence) {
    let slot = occurrence.ordinal()
    guard decisions.direct_entry(slot) is Ok((_, decision)) else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    let (after, update) = capture.retain_pending_source_answer(progress, claim)
    guard after.inventory.pending_read_approval(decision.occurrence_address())
      is Some(approval) else {
      raise NativeLocalDirectFileEffectIssue::Authority(
        NeedsOriginalReconciliation,
      )
    }
    claim.source_handoff = ReadySourceHandoff({
      store,
      namespace_id,
      decisions,
      update,
    })
    parked[slot] = {
      approval,
      permit: claim.permit,
      proof: ActiveSourceApproval(claim, occurrence),
      tuple: claim.review.tuple,
      clock,
    }
  }
  { waiting, parked, }
}

///|
type NativeEffectDirectReceiver = async (
  @strategy.CapturedEffectRunDAG,
  Int32,
  Int32,
  @strategy_view.SourceDecision,
) -> Unit raise Error

///|
fn NativeLocalRelationOriginalAccess::with_parked_read(
  self : Self,
  parked : Map[Int32, NativeLocalParkedSourceReadGrant],
  slot : Int32,
) -> Self {
  match parked.get(slot) {
    Some(grant) =>
      {
        ..self,
        base: { ..self.base, source_read_grant: ParkedSourceReadGrant(grant), },
      }
    None => self
  }
}

///|
priv struct NativeEffectSourceReception {
  access : NativeLocalRelationOriginalAccess?
  started : String
  parked : Map[Int32, NativeLocalParkedSourceReadGrant]
  receive : NativeEffectDirectReceiver
}

///|
/// Physical readers belong to the original Work. A checked receiving Task
/// selects a slot before this closure can open or lend that Source.
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_effect_source_reception(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  start : NativeValuesWorkStart,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  registered : NativeLocalRegisteredEffectPorts?,
  original_started : String?,
  answer_origin : NativeLocalCheckpointAnswerOrigin?,
  wait_for_read : (@strategy_view.BoundSourceDecisions, Int32, String) -> Unit raise Error,
  current : () -> Bool,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  progress : () -> Unit raise Error,
) -> NativeEffectSourceReception? raise Error {
  let capture = operation.receiver.capture
  let started = original_started.unwrap_or_else(ports.clock)
  let site = self.acquisition.registered_site
  guard @local.prepared_installed_effect_source_occurrences(
      self._retained_plan,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(occurrences) &&
    @local.prepared_installed_effect_source_decisions(
      self._retained_plan,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(decisions) &&
    self.acquisition.bound_inputs
    .map(inputs => inputs.ordered.length())
    .unwrap_or(0) ==
    occurrences
    .map(@host.client_direct_acquisition_occurrence_count)
    .unwrap_or(0) else {
    raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
  }
  let access = if decisions is Some(_) || site is Some(_) {
    guard store.uses_combined_publication() || decisions is None else {
      raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
    }
    guard operation.registered_effect_original_access(
        start,
        policy,
        self.first.definition,
      )
      is Some(base) else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    Some({
      base,
      source: RegisteredEffectSources(
        site.map(value => value.sources).unwrap_or([]),
      ),
    })
  } else {
    None
  }
  let parked = match (access, decisions, occurrences) {
    (Some(access), Some(bound), Some(occurrences)) => {
      let plan = self.read_access_approvals(
        start,
        access,
        bound,
        occurrences,
        policy,
        store,
        namespace_id,
        answer_origin,
        current,
        ports.clock,
      )
      if plan.waiting is Some(slot) {
        wait_for_read(bound, slot, started)
        return None
      }
      plan.parked
    }
    _ => Map([])
  }
  let stopped = Ref(false)
  let receive : NativeEffectDirectReceiver = async fn(
    captured,
    task,
    acquisition,
    decision,
  ) {
    let dag = @strategy.captured_effect_run_dag(captured)
    let graph = @strategy.captured_dag_graph(dag)
    guard access is Some(access) &&
      decisions is Some(bound) &&
      graph.bound_source_decisions() is Ok(original) &&
      physical_equal(original, bound) &&
      decision.direct_read_index() is Some(slot) &&
      bound.direct_entry(slot) is Ok((ordinal, selected)) &&
      ordinal == acquisition &&
      physical_equal(selected, decision) &&
      self.source_at(slot) is Some(input) &&
      current() else {
      raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
    }
    let receipt = match self.acquisition.direct_receipts.get(slot) {
      Some(receipt) => receipt
      None => {
        let ledger = @strategy.captured_dag_ledger(dag)
        let occurrence : NativeEffectSourceOccurrence = {
          decisions: bound,
          ordinal,
          slot,
          input,
        }
        let received = self.capture_effect_source_occurrence(
          run,
          operation,
          start,
          access.with_parked_read(parked, slot),
          ledger,
          occurrence,
          namespace_id,
          registered,
          stopped,
          current,
          () => self.read_lifetime.is_live() && (ports.owner_current)(),
          progress,
        )
        let completed = (ports.clock)()
        let original = match graph.source_receipt_requires_body(ordinal) {
          Ok(true) =>
            Some(
              self.seal_received_effect_source(
                capture,
                run,
                ledger,
                occurrence,
                received.input,
                received.original,
                started,
                completed,
                ports,
              ),
            )
          Ok(false) => None
          Err(_) =>
            raise NativeLocalFileEffectAcquisitionIssue::InputUnavailable
        }
        match
          received.access.save_source_receipt(
            start,
            bound,
            { entry: received.entry, capture: original, },
            store,
          ) {
          Ok(_) => ()
          Err(issue) => raise NativeLocalDirectFileEffectIssue::Authority(issue)
        }
        self.acquisition.retain_effect_source(occurrence, received, completed)
        self.acquisition.direct_receipts[slot]
      }
    }
    ports.with_request(capture, () => {
      let source = match receipt {
        LiveEffectSource(row, _, _) => @rows.row_captured_input_source(row)
        RestoredEffectSource(saved) =>
          @local.accounted_client_source_capture_source(saved.capture)
      }
      guard source is Some(source) && current() else {
        raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
      }
      let attached = match decision.delivery {
        @strategy_view.Completed(port, _) if port.task == task =>
          @strategy.complete_borrowed_captured_acquisition(dag, task, source)
        @strategy_view.Supply(_) | @strategy_view.OrderedCandidate(_) =>
          @strategy.complete_planned_captured_source(
            dag,
            task,
            acquisition,
            source,
            order_residual=None,
          )
        _ => Err(@strategy.ForeignCapture)
      }
      guard attached is Ok(_) else {
        raise NativeLocalDirectFileEffectIssue::Execution(UnsupportedGraph)
      }
      if receipt is RestoredEffectSource(saved) {
        match saved.attached {
          Some(original) if physical_equal(original, dag) => ()
          None => {
            let retain = match saved.original {
              Query(_) => @local.retain_accounted_client_source_capture_task
              Whole(_) => @local.retain_accounted_client_source_capture_input
            }
            guard retain(saved.capture, dag, task) is Ok(_) else {
              raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
            }
            saved.attached = Some(dag)
          }
          _ => raise NativeLocalDirectFileEffectIssue::Host(ForeignOriginal)
        }
      }
    })
  }
  Some({ access, started, parked, receive, })
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_first_effect_source_reception(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  submission_cid : String,
  start : NativeClientWorkFirstStart,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  registered : NativeLocalRegisteredEffectPorts?,
  current : () -> Bool,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  progress : () -> Unit raise Error,
) -> NativeEffectSourceReception? raise Error {
  let capture = operation.receiver.capture
  let original_started = match start.target_claim() {
    Some(claim) if claim.review.source_reference() is Some(_) =>
      self.restore_source_review_receipts(
        capture, store, start, claim, run, ports, current,
      )
    _ => None
  }
  self.prepare_effect_source_reception(
    run,
    operation,
    store,
    FirstValuesStart(start),
    policy,
    namespace_id,
    registered,
    original_started,
    start.target_claim().map(claim => claim.answer_origin),
    (bound, slot, started) => {
      self.save_waiting_source_read(
        capture, policy, start, store, namespace_id, submission_cid, bound, slot,
        started, run, ports, current,
      )
    },
    current,
    ports,
    progress,
  )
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
  SourceUnit(@publication.RunEvidenceValueIssue)
  UnitInvocation(@host.ClientEffectLocalInvocationIssue)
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
  target_recovery : NativeLocalTargetReadRecovery?,
) -> NativeClientSubmittedIntentRecord raise Error {
  let (principal, connection) = policy.subjects()
  let first = self.first
  let { files, adoption_cid, models, approval, select_evaluation, await_io, } = model
  guard !first._retained_models.is_empty() &&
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
    project_source_selection=self.acquisition.project_selection,
    plan=self._retained_plan,
  )
  let https_write = policy.configured_https_write().map(pair => pair.1)
  if models.is_empty() {
    guard first.model_compiled is Some(compiled) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let installed = Array(capacity=first._retained_models.length())
    for selected in first._retained_models {
      guard selected.provider is HttpModel(value) else {
        raise NativeLocalFileEffectModelIssue::WorkUnavailable
      }
      installed.push(value)
    }
    let receivers = if installed.length() > 1 { Some(installed) } else { None }
    for index, selected in first._retained_models {
      let work = match
        prepare_native_client_model_http_work(
          operation,
          first.request,
          compiled,
          first.definition,
          selected.graph,
          installed[index],
          store,
          selected._retained_limits,
          principal,
          connection,
          installation.namespace_id,
          ports.clock,
          output_receivers=receivers,
          https_write~,
          target_recovery~,
        ) {
        Ok(work) => work
        Err(issue) => raise NativeLocalFileEffectModelIssue::Work(issue)
      }
      models.push(work)
    }
  }
  guard models.length() == first._retained_models.length() &&
    models is [work, ..] else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  guard work.resumption is None &&
    work.first_start is None &&
    !work.open_attempted &&
    !work.closing &&
    !work.closed &&
    physical_equal(work.capture, journal) &&
    work.request == first.request &&
    work.principal == principal else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  if select_evaluation is Some(select) {
    for selected in models {
      select(selected)
    }
  }
  let current = () => {
    self.read_lifetime.is_live() &&
    !work.closing &&
    !work.closed &&
    (ports.owner_current)() &&
    @host.client_effect_run_start_current(
      first.allowed,
      first.definition,
      (ports.clock)(),
    )
  }
  let (original_start, target_plan) = self.claim_file_effect_start(
    journal,
    policy,
    store,
    installation.namespace_id,
    submission,
    installations,
    registered,
    current,
    start => {
      work.bind_lookup_first_start(start) |> ignore
      retain_start(accepted, start, operation, store)
    },
    target_recovery,
  )
  guard work.first_start is Some(bound) && physical_equal(bound, original_start) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  if !self.require_target_reads(
      journal,
      policy,
      original_start,
      operation,
      store,
      installation.namespace_id,
      target_plan,
      target_recovery,
      current,
      ports.clock,
    ) {
    return accepted
  }
  guard effect_model_lookup_material(self.first.materials) is Ok(lookups) else {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  }
  let lookup_read : NativeLiveEffectLookupRead = (
    operation,
    policy,
    FirstValuesStart(original_start),
  )
  let lookup_sources = self.prepare_model_lookup_sources(
    lookups, files, lookup_read,
  )
  guard self.prepare_first_effect_source_reception(
      run,
      operation,
      store,
      submission.preparation.intent_cid,
      original_start,
      policy,
      installation.namespace_id,
      registered,
      current,
      ports,
      fn() raise Error {
        if work.require_effect_read_progress_in_original_read() is Err(issue) {
          raise NativeLocalFileEffectModelIssue::Authority(issue)
        }
      },
    )
    is Some({ started, receive, .. }) else {
    return accepted
  }
  guard self.scopes is Some(scopes) &&
    scopes.length() == models.length() &&
    scopes is [scope, ..] else {
    raise NativeLocalFileEffectContentIssue::Preparation(
      "LocalOriginalModelContentUnavailable",
    )
  }
  let capture_keyed = self.model_content_capture(
    journal,
    run,
    scopes,
    lookup_sources,
    work,
    store,
    installation,
    record_bytes,
    lookup_read,
    FirstEffectLookup,
    connection,
    adoption_cid,
    ports,
  )
  let initial = original_start.origin is FirstPhysicalStart(_, _) ||
    original_start.recorded_source_handoff() ||
    original_start.pending_source_handoff() is Some(_)
  let occurrences = if initial || approval is Some(_) {
    require_model_effect_step(self.checked_model_effect_acquisitions(run))
  } else {
    None
  }
  let initial_input = if initial {
    Some(NativeInitialModelSettlementInput::{
      submitted: accepted,
      authority: EffectFirstStart({ work: self, start: original_start, policy, }),
    })
  } else {
    None
  }
  let waiting = match (approval, models) {
    (Some(approval), _) =>
      if occurrences is Some(_) || registered is Some(_) {
        guard models.all(model => model.enable_model_waiting()) else {
          raise NativeLocalFileEffectModelIssue::WorkUnavailable
        }
        Some((model, report) => {
          self.save_effect_model_waiting(
            model, operation, store, accepted, policy, approval, report,
          )
        })
      } else {
        None
      }
    _ => None
  }
  self.run_managed_effect_models_in_original_read(
    journal,
    run,
    operation,
    store,
    policy,
    models,
    scope,
    started,
    installation.retention,
    record_bytes,
    await_io,
    ports,
    receive,
    capture_keyed,
    waiting,
    initial_input,
  ) catch {
    NativeLocalDirectFileEffectIssue::Execution(ModelApprovalPending(_)) if waiting
      is Some(_) &&
      operation.receiver.run_stop_after_return is Some(_) => return accepted
    issue => raise issue
  }
  ignore(
    self.complete_model_effect_after_managed_in_original_read(
      journal,
      run,
      policy,
      operation,
      store,
      installation,
      models,
      installations,
      record_bytes,
      started,
      ports,
      registered,
      submission.reference,
    ),
  )
  accepted
}

///|
/// A checkpoint wire precedes the return of its producer. A waited reply
/// must observe the saved Run after that return, not infer a physical stop.
pub(all) enum NativeModelResumeReply {
  ResumeState(String)
  ResumeWaiting(String)
  ResumeObserved(NativeClientSavedRunState)
}

///|
/// Select the reply only after the original return. A scheduled stop can
/// supply the reply, but absence of both the reply and that stop is a refusal.
pub fn native_model_resume_observation(
  reply : NativeModelResumeReply?,
  returned : NativeStoppedRun?,
) -> (String, Bool)? {
  match (returned, reply) {
    (Some(ReturnedUnpublished(saved) as stopped), _) if stopped.returned_unpublished()
      is Some(_) => Some((saved.wire(), false))
    (Some(ReturnedUnpublished(_)), _) => None
    (Some(RetainedRun(_, state)), _) =>
      Some((state.state_wire(), state.original_manifest() is Some(_)))
    (Some(WaitingRun(wire)), _) => Some((wire, true))
    (None, Some(ResumeWaiting(wire))) => Some((wire, true))
    (None, Some(ResumeState(wire))) => Some((wire, false))
    (None, Some(ResumeObserved(saved))) =>
      Some((saved.wire(), saved.has_published_manifest()))
    (None, None) => None
  }
}

///|
/// Drive the same Effect Plan from the approved Model claim. The Query
/// acquisitions are already stopped and only their rated receivers reopen.
pub async fn[ScopeIssue] NativeLocalFileEffectWork::run_resumed_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  saved : @host.ClientModelResumePreparationOriginal,
  continuation : NativeEffectModelResume,
  answer_origin : NativeLocalCheckpointAnswerOrigin?,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  writers : NativeLocalResumedEffectWriters,
  reference : NativeClientSubmissionReference,
  record_bytes : Int32,
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> @local.LocalModelDispatchRefusal? raise Error,
) -> NativeModelResumeReply? raise Error {
  let work = continuation.claimed()
  let models = continuation.works
  let (installations, registered) = match writers {
    ProjectResumeWriters(original) => (original, None)
    RegisteredResumeWriters(original) => ([], Some(original))
  }
  guard self.source_start is None &&
    self.resumed_model is Some((original, group)) &&
    physical_equal(group, continuation) &&
    physical_equal(original, saved) &&
    self.scopes is Some(scopes) &&
    scopes.length() == models.length() &&
    scopes is [scope, ..] &&
    self.first._retained_models.get(continuation.active) is Some(selected) &&
    physical_equal(selected.graph, work.graph) &&
    physical_equal(work.capture, journal) &&
    continuation.matches_work(work) &&
    work.resumption is Some(resumed) &&
    saved.retention is Some(retention) &&
    physical_equal(saved.definition, self.first.definition) &&
    (ports.owner_current)() else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  let original_reference = match continuation.original {
    ApprovedEffectModel(claim, _) => claim.selected.reference()
    SettledEffectModel(settled, _) => settled.submitted.reference
  }
  guard original_reference.wire == reference.wire else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  require_model_effect_step(work.observe_step_in_original_read())
  let finish_failed = async fn(
    failure : Error,
  ) -> NativeModelResumeReply? raise Error {
    guard journal.opening is JournalAcquired(host) &&
      operation.receiver.run_stop_after_return is None &&
      run_observation_store_binding(store, installation.namespace_id)
      is Ok(binding) else {
      raise failure
    }
    let start = ResumedModelValuesStart({
      journal: host.journal,
      request: self.first.request,
      owner: resumed.owner,
      binding,
      clock: ports.clock,
    })
    self
    .finish_failed_file_effect_in_original_read(
      journal, policy, reference, operation, store, start, run, models, ports, registered,
      failure,
    )
    .map(state => ResumeState(state.wire()))
  }
  ports.with_request(journal, () => {
    self
    .restore_model_query_inputs(run, saved, work, ports.execution_current)
    .map_err(issue => NativeClientMockModelIssue::SourceCapture(issue))
    |> require_model_effect_step
  }) catch {
    failure => return finish_failed(failure)
  }
  let started = match self.acquisition.direct_receipts.iter().next() {
    Some((_, RestoredEffectSource(original))) => original.started
    // The checked empty capture has no Source clock.
    _ => (ports.clock)()
  }
  let waiting = match continuation.original {
    ApprovedEffectModel(claim, approval) =>
      require_model_effect_step(
        journal.submission_for_model_successor(
          claim.selected,
          claim,
          policy.subjects(),
          ports.clock,
          continuation.active + 1 < models.length(),
        ),
      ).map(accepted => {
        (model, report) => {
          self.save_effect_model_waiting(
            model,
            operation,
            store,
            accepted,
            policy,
            approval,
            report,
            previous=Some(claim),
          )
        }
      })
    SettledEffectModel(_, _) => None
  }
  guard journal.opening is JournalAcquired(host) &&
    run_observation_store_binding(store, installation.namespace_id)
    is Ok(binding) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  let start = ResumedModelValuesStart({
    journal: host.journal,
    request: self.first.request,
    owner: resumed.owner,
    binding,
    clock: ports.clock,
  })
  guard self.prepare_effect_source_reception(
      run,
      operation,
      store,
      start,
      policy,
      installation.namespace_id,
      registered,
      Some(started),
      answer_origin,
      (_, _, _) => {
        raise NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)
      },
      ports.owner_current,
      ports,
      () => (),
    )
    is Some(reception) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  guard effect_model_lookup_material(self.first.materials) is Ok(lookups) else {
    refuse_model_effect_content("LocalOriginalModelContentUnavailable")
  }
  let lookup_read : NativeLiveEffectLookupRead = (operation, policy, start)
  let lookup_sources = self.prepare_model_lookup_sources(
    lookups,
    None,
    lookup_read,
  ) catch {
    NativeLocalDirectFileEffectIssue::Authority(
      SiteReadFailure(AccountDenied | DelegationUnavailable),
    ) as failure => return finish_failed(failure)
    failure => raise failure
  }
  let capture_keyed = self.model_content_capture(
    journal,
    run,
    scopes,
    lookup_sources,
    work,
    store,
    installation,
    record_bytes,
    lookup_read,
    ResumedEffectLookup(continuation),
    policy.connection,
    policy.host.adoption_cid(),
    ports,
  )
  let mut failure_stage = 15
  let published = try {
    self.run_managed_effect_models_in_original_read(
      journal,
      run,
      operation,
      store,
      policy,
      models,
      scope,
      started,
      retention,
      record_bytes,
      await_io,
      ports,
      reception.receive,
      capture_keyed,
      waiting,
      None,
    )
    failure_stage = 16
    self.complete_model_effect_after_managed_in_original_read(
      journal, run, policy, operation, store, installation, models, installations,
      record_bytes, started, ports, registered, reference,
    )
  } catch {
    NativeLocalDirectFileEffectIssue::Execution(ModelApprovalPending(wire)) if waiting
      is Some(_) &&
      operation.receiver.run_stop_after_return is Some(_) =>
      return Some(ResumeWaiting(wire))
    failure => {
      observe_native_model_effect_resume_failure(failure_stage, failure)
      return finish_failed(failure)
    }
  }
  if published is Some(state) {
    return Some(ResumeState(state.wire()))
  }
  if operation.receiver.run_stop_after_return is Some(_) &&
    self.source_start is Some(start) &&
    start.origin is ModelEffectContinuation(owner) &&
    owner.ledger_revision is Some(_) {
    return None
  }
  guard operation.receiver.run_stop_after_return is None &&
    self.source_review
    is Some({ waiting: Some(waiting), prior_waiting_revision: prior, .. }) &&
    (match (continuation.original, prior) {
      (ApprovedEffectModel(_, _), Some(_)) | (SettledEffectModel(_, _), None) =>
        true
      _ => false
    }) &&
    NativeWaitingCheckpointProducer::from_waiting_effect(
      waiting,
      self.first.request,
      @publication.publication_contract_identity(saved.definition),
      prior,
    )
    is Some(producer) &&
    producer.kind == @checkpoint.EffectSet else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  operation.receiver.run_stop_after_return = Some(() => {
    journal.retain_waiting_checkpoint_stop_after_return(
      reference,
      producer,
      store,
      policy.subjects(),
      policy.configured_https_write().map(pair => pair.1),
      self.acquisition.returned_source_credentials,
    )
  })
  Some(ResumeWaiting(producer.state_wire))
}

///|
async fn[ScopeIssue] NativeLocalFileEffectWork::complete_model_effect_after_managed_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  policy : NativeLocalRunPolicyBinding,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  installation : @local.ClientLocalRunInstallationData,
  models : Array[NativeClientMockModelWork],
  installations : Array[LocalProjectMockWriteInstallation],
  record_bytes : Int32,
  started : String,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  registered : NativeLocalRegisteredEffectPorts?,
  reference : NativeClientSubmissionReference,
) -> NativeClientSavedRunState? raise Error {
  let first = self.first
  guard models.last() is Some(observation_owner) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  let (plans, generations, completed_sources) = ports.with_request(journal, () => {
    guard self.effect_host is Some(_) &&
      self.effect_capture is Some(captured) &&
      observation_owner.managed_task_output is Some(held) &&
      self.model_use is None else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    self.model_use = Some(held)
    observation_owner.managed_task_output = None
    let count = models.length().to_int64()
    let (_, observed_unit, _) = @host.client_infer_plan_graph_coordinates(
      observation_owner.graph,
    )
    let unit_count = models.fold(init=0L, (total, model) => {
      let (_, unit, _) = @host.client_infer_plan_graph_coordinates(model.graph)
      if unit == observed_unit {
        total + 1L
      } else {
        total
      }
    })
    let generation = match self.store_content {
      None => None
      Some({ generation: Some(value), .. }) => Some(value)
      Some(_) => raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let graph = @strategy.captured_dag_graph(
      @strategy.captured_effect_run_dag(captured),
    )
    let source_count = graph.source_occurrence_addresses().count()
    let source_refs = source_count.to_int64()
    let extra = if generation is Some(_) { 1L } else { 0L }
    // The five new vectors carry the Unit observations, the retained bodies,
    // the Scope/body pairs, and the two checked observation inventories.
    // The Scope/body pairs and retained original bodies each store two refs.
    // The terminal Source vector and the journal receipt set coexist here.
    guard @execution.preparation_array_representation(
        8L + extra,
        count * 2L + extra + 5L * unit_count + source_refs,
        true,
      )
      is Some(inventory) &&
      @shape.map_construction_extent(1L, source_refs) is Some(receipts) &&
      @execution.preparation_representation_cost({
        ..inventory,
        record_headers: inventory.record_headers +
        receipts.record_headers +
        4L +
        3L * unit_count +
        source_refs,
        reference_slots: inventory.reference_slots +
        receipts.reference_slots +
        13L +
        6L * unit_count +
        4L * source_refs,
        scalar_words: inventory.scalar_words + receipts.scalar_words + 1L,
      })
      is Some(bytes) &&
      @execution.execution_capacity(bytes, bytes) is Some(census) &&
      @infer.original_model_unit_result_proof_capacity(
        @strategy.captured_effect_run_dag(captured),
        observed_unit,
        unit_count,
      )
      is Some(proof) &&
      @execution.add_execution_capacity(census, proof) is Some(quote) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    match
      @local.reserve_effect_unit_publication_capacity(
        run,
        self._retained_plan,
        first.request,
        quote,
      ) {
      Ok(_) => ()
      Err(Preparation(Resource(RetentionLimit | ExecutionLimit)) as cause) =>
        raise NativeLocalDirectFileEffectIssue::Evidence(Installed(cause))
      Err(_) => raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    let completed_sources = match
      self.completed_effect_model_observation_sources(
        observation_owner,
        run,
        graph,
        source_count,
        started,
        (ports.clock)(),
      ) {
      Ok(value) => value
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelObservationUnavailable",
          NativeClientMockModelIssue::Start(issue),
        )
    }
    (
      models.map(selected => selected.graph),
      match generation {
        Some(value) => [value]
        None => []
      },
      completed_sources,
    )
  })
  prepare_effect_model_observation(
    journal,
    operation,
    store,
    observation_owner,
    models,
    plans,
    ports,
    generations~,
    completed_sources~,
  )
  let model_unit = self.collect_local_effect_model_unit_observations(
    journal, observation_owner, models, ports,
  )
  self.prepare_model_effect_proposals(
    journal,
    run,
    observation_owner,
    models,
    model_unit,
    installation.retention,
    record_bytes,
    store.effect_capture_max_bytes(),
    ports,
    published_target_for=(inputs, index) => {
      registered.bind(physical => {
        physical.target.bind_project_store_proposal(
          inputs,
          index,
          @host.client_request_authority_scope_cid(first.request),
          ports.execution_current,
        )
      })
    },
  )
  self.finish_model_effect_in_original_read(
    journal, run, policy, operation, store, installation, models, installations,
    record_bytes, ports, registered, reference,
  )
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
  target_recovery : NativeLocalTargetReadRecovery?,
) -> NativeClientSubmittedIntentRecord raise Error {
  let request = self.first.request
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  guard self.acquisition.sources.is_empty() else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  let (accepted, operation, store) = self.first.accept_file_work_in_original_read(
    journal,
    policy,
    installation,
    submission,
    max_bytes,
    ports.open_store,
    project_source_selection=self.acquisition.project_selection,
    plan=self._retained_plan,
  )
  let current = () => self.initial_effect_current(ports)
  let capture_bytes = store.effect_capture_max_bytes()
  let (start, target_plan) = self.claim_file_effect_start(
    journal,
    policy,
    store,
    installation.namespace_id,
    submission,
    installations,
    registered,
    current,
    token => retain_start(accepted, token, operation, store),
    target_recovery,
  )
  if !self.require_target_reads(
      journal,
      policy,
      start,
      operation,
      store,
      installation.namespace_id,
      target_plan,
      target_recovery,
      current,
      ports.clock,
    ) {
    return accepted
  }
  let progress = fn() raise Error {
    require_direct_file_effect_authority(
      journal.require_effect_work_progress_in_original_read(
        start, request, current,
      ),
    )
  }
  let source = self.acquisition.registered_site
  guard self.prepare_first_effect_source_reception(
      run,
      operation,
      store,
      submission.preparation.intent_cid,
      start,
      policy,
      installation.namespace_id,
      registered,
      current,
      ports,
      progress,
    )
    is Some({ started, access: source_access, parked, receive, }) else {
    return accepted
  }
  let completed = self.acquisition.latest_receipt().unwrap_or(started)
  guard self.keyed_file is None || source_access is Some(_) else {
    raise NativeLocalDirectFileEffectIssue::Unavailable
  }
  progress()
  let (host, captured) = self.open_direct_effect_in_original_read(
    journal, run, ports,
  )
  let require_evidence = fn() raise Error {
    self.require_direct_effect_evidence(
      run,
      installation,
      captured,
      started,
      self.acquisition.latest_receipt().unwrap_or(completed),
    )
  }
  let require_content_input = fn(compiled) raise Error {
    self.require_direct_content_input(
      run,
      installation,
      captured,
      compiled,
      started,
      self.acquisition.latest_receipt().unwrap_or(completed),
    )
  }
  ports.with_request(journal, () => {
    if registered is Some(_) &&
      (
        source is Some(_) ||
        !@strategy.graph_has_checked_sources(
          @strategy.captured_dag_graph(
            @strategy.captured_effect_run_dag(captured),
          ),
        )
      ) {
      guard operation.install_registered_effect_execution_decision_recorder(
        start,
        policy,
        @strategy.captured_effect_run_dag(captured),
        self.first.definition,
        current,
      ) else {
        raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
      }
    }
  })
  let sources_current = () => {
    current() &&
    source_access
    .map(access => {
      let active : NativeValuesWorkStart = FirstValuesStart(start)
      guard access.source is RegisteredEffectSources(sources) else {
        return access.require_current_effect_source(active) is Ok(_)
      }
      let mut checked = false
      for source in sources {
        if !self.acquisition.direct_receipts.contains(source.slot) {
          continue
        }
        let access = access.with_parked_read(parked, source.slot)
        let retained : NativeLocalRelationOriginalAccess = {
          base: access.base.for_effect_source(
            active,
            source.slot,
            source.source_ref,
          ),
          source: RegisteredEffectSources([source]),
        }
        if retained.require_current_effect_source(active) is Err(_) {
          return false
        }
        checked = true
      }
      // Keep the original execution/cancellation check even before receipts.
      checked ||
      (
        { ..access, source: NativeLocalWorkSourceOriginal::SourceFree, } :
        NativeLocalRelationOriginalAccess).require_current_effect_source(active)
      is Ok(_)
    })
    .unwrap_or(true)
  }
  // Keep observing cancellation on the original claim while a Task polls.
  // Account checks for the retained Sources belong to the Task boundaries.
  let execution_current = () => {
    current() &&
    source_access
    .map(access => {
      access.base.in_original_read((operations, _) => {
        start
        .require_current(
          access.base.host.journal,
          request,
          current,
          reads=Some(operations.reads),
          observe_fresh_run=true,
        )
        .map_err(issue => issue.values_start_issue())
      })
      is Ok(_)
    })
    .unwrap_or(true)
  }
  let receive_input = async fn(
    task,
    acquisition,
    decision : @strategy_view.SourceDecision,
    borrow_managed,
  ) {
    if decision.direct_read_index() is Some(_) {
      receive(captured, task, acquisition, decision)
      return
    }
    let receiving = @strategy.captured_effect_run_dag(captured)
    guard decision.delivery is @strategy_view.Lookup(slot, _, _) &&
      slot.consumer == task &&
      self.keyed_file is Some(selected) &&
      source_access is Some(access) &&
      @host.bound_client_keyed_source_port(
        selected.site.acquisition,
        @strategy.captured_dag_graph(receiving),
      )
      is Some((actual, expected, _)) &&
      actual == acquisition &&
      physical_equal(expected, slot) else {
      raise NativeLocalDirectFileEffectIssue::Execution(@local.UnsupportedGraph)
    }
    guard sources_current() else {
      raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
    }
    self.capture_keyed_file_in_original_read(
      selected,
      journal,
      operation,
      store,
      policy,
      run,
      start,
      access,
      installation.retention,
      captured,
      Some(borrow_managed),
      ports,
    )
  }
  let execution = self.execute_direct_effect_capture(
    journal, operation, store, policy, run, host, captured, receive_input, require_content_input,
    require_evidence, ports, execution_current, sources_current,
  )
  let direct = ports.with_request(journal, require_evidence)
  let (proposals, observation, invocation, limits) = ports.with_request(
    journal,
    () => {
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
        capture_bytes~,
        held => self.proposals = Some(held),
        ports.report_proposal,
        published_target_for=(inputs, index) => {
          registered.bind(physical => {
            physical.target.bind_project_store_proposal(
              inputs,
              index,
              @host.client_request_authority_scope_cid(request),
              ports.execution_current,
            )
          })
        },
      )
      (proposals, observation, invocation, limits)
    },
  )
  let (registered_targets, captures) = self.observe_effect_targets_in_original_read(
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
    fn(target_connection, resource) raise Error {
      require_direct_file_effect_authority(
        journal.require_effect_source_in_original_read(
          start,
          request,
          principal,
          connection,
          target_connection,
          resource,
          current,
          https_write~,
        ),
      )
    },
    progress,
    registered,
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
    capture_bytes,
    () => (observation, invocation, [], direct.observations, None),
    preview => {
      self.bind_direct_dependencies(
        run,
        direct,
        proposals,
        preview,
        retention,
        installation.store_authority_cid,
        capture_bytes,
        ports.report_proposal,
        values_installation=installation.source_free,
      )
    },
    ports,
    registered_targets~,
  )
  guard sources_current() else {
    raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
  }
  ignore(
    self.finish_file_effect_in_original_read(
      journal,
      run,
      policy,
      operation,
      store,
      installation,
      [],
      installations,
      max_bytes,
      ports,
      registered,
      submission.reference,
      proposals,
      preview,
      registered_targets,
      captures,
      progress,
      current,
    ),
  )
  accepted
}

///|
fn native_client_preparation_capture_matches(
  inputs : @strategy.CapturedEffectInputs,
  run : @strategy.CapturedEffectRunDAG,
  definition : @publication.PublicationContract,
) -> Bool {
  @strategy.captured_effect_inputs_match_run(inputs, run) &&
  @strategy.captured_effect_inputs_run_definition_cid(inputs) ==
  Some(@publication.publication_contract_identity(definition))
}

///|
// The File Work keeps the proposal and completed artifact live while its
// original Store work is outside the Read. The first-start and Checkpoint
// observations stay with the caller's original Read, on both sides of I/O.
fn NativeLocalFileEffectWork::preparation_capture_current(
  self : NativeLocalFileEffectWork,
  captured : @strategy.CapturedEffectRunDAG,
  proposals : NativeLocalEffectProposals,
  member_index : Int32,
  proposal : NativeLocalEffectProposalMember,
  artifact : @host.ClientEffectLocalResultArtifact,
  invocation : @publication.PublicationContract,
) -> Bool {
  self.read_lifetime.is_live() &&
  self.effect_capture is Some(original_run) &&
  physical_equal(original_run, captured) &&
  self.proposals is Some(original_proposals) &&
  physical_equal(original_proposals, proposals) &&
  proposals.members.get(member_index) is Some(original_member) &&
  physical_equal(original_member, proposal) &&
  proposal._retained_artifact is Some(original_artifact) &&
  physical_equal(original_artifact, artifact) &&
  proposals.publication_context is Some((_, original_invocation, _)) &&
  physical_equal(original_invocation, invocation) &&
  @strategy.captured_effect_inputs_retained(proposals.inputs) &&
  native_client_preparation_capture_matches(
    proposals.inputs,
    captured,
    self.first.definition,
  )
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
) -> (
  Array[NativeLocalRegisteredEffectPreviewTarget]?,
  Array[NativeRegisteredTargetCapture],
) raise Error {
  let request = self.first.request
  let captures = []
  let registered_targets = match registered {
    Some(physical) => {
      let members = physical.target.members
      guard !proposals.members.is_empty() &&
        proposals.members.length() == members.length() &&
        proposals.construction is Some(construction) else {
        raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
      }
      let mut rows = 0L
      for proposal in proposals.members {
        rows += proposal.rows.length().to_int64()
      }
      if !@host.client_fresh_effect_ledger_fits(rows) {
        raise NativeLocalDirectFileEffectIssue::Host(InsufficientCapacity)
      }
      let targets = Array(capacity=members.length())
      for member_index, proposal in proposals.members {
        guard proposal._retained_artifact is Some(artifact) else {
          raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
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
            captured, proposals, member_index, proposal, artifact, invocation,
          )
        }
        let input : NativeLocalRegisteredEffectTargetInput = {
          prepared: self._retained_prepared,
          request,
          member_index,
          managed: run,
          plan: self._retained_plan,
          invocation,
          current: capture_current,
          target_reads: self.target_reads,
          returned_source_credentials: self.acquisition.returned_source_credentials,
        }
        let selected_member = members[member_index]
        let runtime = match selected_member {
          InstalledCreate(create) => Some(create.runtime)
          InstalledMutation(linked) => Some(linked.runtime)
          InstalledStore(_) => None
        }
        let runtime_cid = match selected_member {
          InstalledStore(plan) => plan.runtime_cid
          _ => {
            guard runtime is Some(runtime) &&
              runtime.runtime_bundle_cid() is Ok(cid) else {
              raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
            }
            cid
          }
        }
        let store_installation = match selected_member {
          InstalledStore(plan) => {
            // The original Run Read is active before proposal capture. The
            // physical Writer will borrow approval only during application.
            guard physical_equal(operation.receiver.capture, journal) &&
              plan.select_in_original_read(journal, physical.target.close_key)
              is Ok(Some(value)) else {
              raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
            }
            Some(value)
          }
          _ => None
        }
        let capture : NativeRegisteredTargetCapture = ports.with_request(
          journal,
          () => {
            let original = match selected_member {
              InstalledCreate(create) =>
                CapturedCreate(
                  create.plan.capture_rows(
                    runtime_cid,
                    proposal.rows,
                    construction,
                    ports.report_proposal,
                  ),
                )
              InstalledStore(_) => {
                guard store_installation is Some(installation) &&
                  installation.capture_proposal_rows(
                    runtime_cid,
                    @host.client_request_authority_scope_cid(request),
                    proposal.rows,
                    native_client_effect_storage_profile.receipt.max_wire_bytes,
                    capture_current,
                  )
                  is Some(original) else {
                  raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
                }
                CapturedStore(installation, original)
              }
              InstalledMutation(linked) =>
                CapturedMutation(
                  linked.plan.capture_rows(
                    runtime_cid,
                    proposal.rows,
                    construction,
                    ports.report_proposal,
                  ),
                )
            }
            if construction.yield_operation_workspace() is Err(issue) {
              raise NativeLocalDirectFileEffectIssue::Target(Managed(issue))
            }
            original
          },
        )
        let target = match
          operation.with_original_controlled_work(
            namespace_id,
            @host.client_request_authority_scope_cid(request),
            @publication.publication_contract_identity(self.first.definition),
            async fn() noraise {
              let observed = match (selected_member, capture) {
                (InstalledCreate(create), CapturedCreate(original)) =>
                  Ok(
                    create.observe_target(
                      operation,
                      policy,
                      input,
                      original,
                      ports.root_primitives,
                    ),
                  ) catch {
                    issue => Err(issue)
                  }
                (InstalledMutation(linked), CapturedMutation(original)) =>
                  Ok(
                    linked.observe_target(
                      operation,
                      policy,
                      input,
                      original,
                      ports.root_primitives,
                    ),
                  ) catch {
                    issue => Err(issue)
                  }
                (InstalledStore(_), CapturedStore(_, original)) =>
                  Ok(original.preview)
                _ => Err(Unavailable)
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
        guard capture_current() else {
          raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
        }
        targets.push(target)
        captures.push(capture)
      }
      Some(targets)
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
        fn(connection, resource) raise Error {
          if self.target_reads is None {
            authorize(connection, resource)
          } else {
            progress()
            if !policy.effect_target_read_current(
                journal,
                request,
                connection,
                resource,
                self.target_reads,
              ) {
              raise NativeLocalDirectFileEffectIssue::Authority(
                AuthorizationDenied,
              )
            }
          }
        },
        progress,
        task => ports.with_request(journal, task),
        ports.report_target,
        root_primitives?=ports.root_primitives,
      )
      None
    }
  }
  (registered_targets, captures)
}

///|
async fn[ScopeIssue] seal_effect_connector_recovery_in_original_read(
  journal : NativeLocalJournalCapture,
  proposals : NativeLocalEffectProposals,
  preview : NativeLocalEffectPreview,
  captures : Array[NativeRegisteredTargetCapture],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  progress : () -> Unit raise Error,
  registered : NativeLocalRegisteredEffectPorts?,
) -> Array[@host.EffectConnectorRecovery] raise Error {
  guard registered is Some(physical) else { return [] }
  guard captures.length() == physical.target.members.length() &&
    captures.length() == preview._retained_keys.length() &&
    proposals.construction is Some(construction) else {
    raise NativeLocalDirectFileEffectIssue::Target(Unavailable)
  }
  let recoveries = Array(capacity=captures.length())
  for index, original in captures {
    let recovery = ports.with_request(journal, () => {
      let keys = FixedArray::from_array(preview._retained_keys[index])
      try {
        match original {
          CapturedStore(installation, capture) =>
            installation.seal_store_recovery(capture, keys)
          CapturedCreate(capture) => capture.seal_recovery(keys)
          CapturedMutation(capture) =>
            capture.seal_recovery(index, keys, (held, peak) => {
              construction.prepare_body(
                ports.report_proposal,
                @execution.execution_capacity(held, peak),
              )
            })
        }
      } catch {
        issue => raise NativeLocalDirectFileEffectIssue::Target(issue)
      }
    })
    progress()
    // Transfer the sealed wire to the original Request before returning the
    // connector's capture. The review writer accounts for its own encoding.
    ports.with_request(journal, () => {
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
          raise NativeLocalEffectPreviewIssue::Stage(Construction, Some(issue))
        }
      }
      // Sealing has returned its temporary buffers. The original wire stays
      // charged when the next member or the first physical check borrows
      // the same Run controls.
      if construction.yield_returned_workspace() is Err(issue) {
        raise NativeLocalDirectFileEffectIssue::Target(Managed(issue))
      }
    })
    recoveries.push(recovery)
  }
  if !physical.target.return_targets() {
    raise NativeLocalDirectFileEffectIssue::Target(CleanupPending)
  }
  recoveries
}

///|
/// Open the admitted Effect with its checked ports initially waiting on the
/// original scheduler. The caller still owns the managed Host and cleanup.
fn[ScopeIssue] NativeLocalFileEffectWork::open_direct_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> (
  @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  @strategy.CapturedEffectRunDAG,
) raise Error {
  ports.with_request(journal, () => {
    guard self.effect_host is None && self.effect_capture is None else {
      raise NativeLocalDirectFileEffectIssue::Unavailable
    }
    let (host, captured, _) = match
      @local.open_installed_effect_managed_host(run, self.first.bound, []) {
      Ok(Some(value)) => value
      Ok(None) => raise NativeLocalDirectFileEffectIssue::Host(Unsupported)
      Err(issue) => raise NativeLocalDirectFileEffectIssue::Host(issue)
    }
    self.effect_host = Some(host)
    self.effect_capture = Some(captured)
    (host, captured)
  })
}

///|
fn NativeLocalFileEffectWork::require_direct_effect_evidence(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  installation : @local.ClientLocalRunInstallationData,
  captured : @strategy.CapturedEffectRunDAG,
  started : String,
  completed : String,
) -> NativeLocalFileEffectEvidence raise NativeLocalDirectFileEffectIssue {
  if self.direct_sources is Some(original) {
    return original
  }
  if @local.installed_effect_managed_plan_has_content(self._retained_plan) {
    return self.complete_direct_content_sources(
      run, captured, started, completed,
    )
  }
  if self.keyed_file is Some(_) {
    guard self.lookup_holdings is [holding] && holding.val is Some(lookup) else {
      raise Evidence(Coverage)
    }
    match
      self.issue_keyed_file_source_evidence(
        run, captured, lookup, started, completed,
      ) {
      Ok(evidence) => {
        self.acquisition.source_evidence_prefix = None
        self.direct_sources = Some(evidence)
        return evidence
      }
      Err(issue) => raise Evidence(issue)
    }
  }
  let bound = self.first.bound
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let evidence = if @strategy.graph_has_checked_sources(graph) {
    self.issue_direct_file_source_evidence(
      run, bound, captured, started, completed,
    )
  } else {
    guard installation.source_free is Some(values) else {
      raise Evidence(Coverage)
    }
    self.first.issue_file_effect_values_evidence(
      run,
      self._retained_plan,
      bound,
      captured,
      values.result_policy_cid,
      held => self.direct_sources = Some(held),
    )
  }
  match evidence {
    Ok(value) => value
    Err(issue) => raise Evidence(issue)
  }
}
