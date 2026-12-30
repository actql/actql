///|
priv enum NativeClientModelWorkProvider {
  Mock(@environment.ModelMockProfile)
  PortableHttp(NativeClientModelHttpWork)
}

///|
/// Select the original Account for the Model's active request. A resumed
/// HTTPS invocation carries the reviewer scope used for the original approval.
pub(all) enum NativeOriginalModelAccount {
  LocalModelAccount
  SubmittedHttpsModelAccount(NativeLocalConfiguredHttpsWrite)
  ResumedHttpsModelAccount(String, () -> Bytes?)
}

///|
/// Already admitted originals for the same Run's raw response custody.
pub(all) struct NativeClientModelHttpRawOriginals {
  retention : @publication.CapturedEffectDependencyBody
  metadata : @publication.CapturedEffectDependencyBody
  clock : @publication.CapturedEffectDependencyBody
  data : @publication.CapturedEffectDependencyBody
  available_until : String
  delete_by : String
  extension_ceiling_at : String
  metadata_delete_by : String
}

///|
priv struct NativeClientModelHttpWork {
  installation : NativeModelHttpInstallation
  store : @publication_store.Store
  account_source : NativeOriginalModelAccount
  plans : Array[NativeClientModelHttpPlan?]
  cooperative_calls : Array[NativeModelCooperativeCall?]
  output_used : Bool
  mut registration : @host.ClientModelRawCaptureRegistration?
}

///|
/// Attach one HTTP Work to the admitted Run and its already bound Store.
/// The existing Model owns preflight buffers and physical limits.
pub fn prepare_native_client_model_http_work(
  operation : NativeLocalStoreOperation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  installation : NativeModelHttpInstallation,
  store : @publication_store.Store,
  limits : @infer.Limits,
  principal : String,
  connection : String,
  namespace_id : String,
  current_time : () -> String,
  output_receivers~ : Array[NativeModelHttpInstallation]? = None,
  resumed~ : NativeClaimedModelResume? = None,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[NativeClientMockModelWork, NativeClientMockModelIssue] {
  let account_source = match https_write {
    Some(write) => SubmittedHttpsModelAccount(write)
    None => LocalModelAccount
  }
  if resumed is Some(claim) {
    guard target_recovery is None &&
      @host.client_request_identity_relation(request, claim.original.request)
      is @host.SameRequest else {
      return Err(ForeignOriginal)
    }
    return prepare_native_client_resumed_model_http_work(
      claim,
      operation,
      compiled,
      definition,
      graph,
      installation,
      store,
      limits,
      principal,
      connection,
      namespace_id,
      current_time,
      output_receivers~,
      account_source~,
    )
  }
  let prepared = prepare_owned_native_client_model_http_work(
    operation,
    request,
    compiled,
    definition,
    graph,
    installation,
    store,
    limits,
    principal,
    connection,
    namespace_id,
    current_time,
    output_receivers,
    None,
    account_source,
    target_recovery~,
  )
  if target_recovery is None &&
    prepared is Err(issue) &&
    issue.unstarted_work_refusal() is Some(diagnostic) {
    operation.defer_unstarted_work_refusal(
      request, compiled, definition, store, principal, connection, namespace_id,
      current_time, diagnostic, https_write,
    )
  }
  prepared
}

///|
// A closed reservation refusal is evidence about Work preparation only.
// Authority, Store identity, partial Read return and transaction errors
// retain their existing unresolved paths.
fn NativeClientMockModelIssue::unstarted_work_refusal(
  self : Self,
) -> (String, String)? {
  let cause = match self {
    Original(issue) | Transport(Original(issue)) => issue
    _ => return None
  }
  match cause {
    ConfigurationLimit
    | OriginalResources(
      Read(Read(Resource(ExecutionLimit | RetentionLimit | PlanningLimit))),
    ) =>
      Some(
        (
          "ACTQL_E_EXECUTION_LIMIT", "Preparing the Run's Work exceeded its capacity",
        ),
      )
    _ => None
  }
}

///|
/// Compare the installed Raw policy with the original compiled Run. This
/// neither selects a replacement policy nor authorizes reading or dispatch.
fn check_native_model_raw_policy_original(
  installed : @publication.CapturedEffectDependencyBody,
  selected : String?,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard selected is Some(cid) else { return Err(ForeignOriginal) }
  if @publication.captured_effect_dependency_body_cid(installed) != cid {
    Err(RawPolicy(ForeignPolicy))
  } else {
    Ok(())
  }
}

///|
// A missing compiled policy still needs the original custody checks. Only
// the definite mismatch of two selected policy originals is a refusal.
fn native_model_initial_policy_refusal(
  compiled : @host.ClientCompiledRun,
  installations : Iter[NativeModelHttpInstallation],
) -> NativeClientModelHttpIssue? {
  let selected = @host.client_compiled_run_infer_observation_policy(compiled)
  for installation in installations {
    if check_native_model_raw_policy_original(
        installation.run_policy.raw.data,
        selected,
      )
      is Err(RawPolicy(ForeignPolicy) as issue) {
      return Some(issue)
    }
  }
  None
}

///|
/// Open each original checked occurrence and give its owner the Work before
/// opening the next occurrence. The caller supplies only physical subjects.
pub fn NativeLocalModelReadOwnership::prepare_model_works(
  self : Self,
  operation : NativeLocalStoreOperation,
  request : @host.ClientRequestIdentity,
  installations : Array[NativeModelHttpInstallation],
  bounds : Array[@infer.Limits],
  store : @publication_store.Store,
  principal : String,
  connection : String,
  namespace_id : String,
  clock : () -> String,
  retain : (NativeClientMockModelWork) -> Unit,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  let graphs = self.graphs()
  guard !graphs.is_empty() &&
    installations.length() == graphs.length() &&
    bounds.length() == graphs.length() else {
    return Err(ForeignOriginal)
  }
  for index, graph in graphs {
    match
      prepare_native_client_model_http_work(
        operation,
        request,
        self.compiled(),
        self.definition(),
        graph,
        installations[index],
        store,
        bounds[index],
        principal,
        connection,
        namespace_id,
        clock,
        output_receivers=Some(installations),
        https_write~,
      ) {
      Ok(work) => retain(work)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// Release the actual Model children before dropping the owned slots.
pub fn close_original_model_works(
  works : Array[NativeClientMockModelWork],
  dependents_first~ : Bool = false,
) -> Result[Bool, NativeClientMockModelIssue] {
  let count = works.length()
  for offset in 0..<count {
    let index = if dependents_first { count - offset - 1 } else { offset }
    match works[index].close() {
      Err(issue) => return Err(issue)
      Ok(false) => return Ok(false)
      Ok(true) => ()
    }
  }
  works.clear()
  works.shrink_to_fit()
  Ok(true)
}

///|
/// Attach the same HTTP Work to the original Run after its checked claim ACK.
/// This constructor does not enter an attempt or allocate an HTTP Client.
pub fn prepare_native_client_resumed_model_http_work(
  claim : NativeClaimedModelResume,
  operation : NativeLocalStoreOperation,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  installation : NativeModelHttpInstallation,
  store : @publication_store.Store,
  limits : @infer.Limits,
  principal : String,
  connection : String,
  namespace_id : String,
  current_time : () -> String,
  output_receivers~ : Array[NativeModelHttpInstallation]? = None,
  account_source~ : NativeOriginalModelAccount = LocalModelAccount,
) -> Result[NativeClientMockModelWork, NativeClientMockModelIssue] {
  let scope = @publication.model_invocation_scope_boundary(
    claim.original.input.scope,
  )
  guard claim.permits_entry &&
    scope.principal == principal &&
    claim.original.input.receipt.run_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    scope.task_index ==
    @host.client_infer_occurrence_coordinates(graph.occurrence).0.to_int64() &&
    scope.inference_barrier_cid ==
    @host.client_infer_plan_graph_barrier_cid(graph) else {
    return Err(ForeignOriginal)
  }
  prepare_owned_native_client_model_http_work(
    operation,
    claim.original.request,
    compiled,
    definition,
    graph,
    installation,
    store,
    limits,
    principal,
    connection,
    namespace_id,
    current_time,
    output_receivers,
    Some({ owner: CheckpointOwner(claim), connection, mode: ClaimedModel, }),
    account_source,
  )
}

///|
fn prepare_owned_native_client_model_http_work(
  operation : NativeLocalStoreOperation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  installation : NativeModelHttpInstallation,
  store : @publication_store.Store,
  limits : @infer.Limits,
  principal : String,
  connection : String,
  namespace_id : String,
  current_time : () -> String,
  output_receivers : Array[NativeModelHttpInstallation]?,
  resumption : NativeModelWorkResumption?,
  account_source : NativeOriginalModelAccount,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> Result[NativeClientMockModelWork, NativeClientMockModelIssue] {
  let capture = operation.receiver.capture
  let execution = @host.client_infer_plan_graph_execution_contract(graph)
  guard physical_equal(installation.capture, capture) &&
    native_model_http_output_policy_selected_once(
      installation,
      output_receivers.unwrap_or([]),
    ) &&
    installation.originals_for(execution) is Some((provider, _, _)) &&
    limits.model.max_items > 0 &&
    check_native_model_raw_policy_original(
      installation.run_policy.raw.data,
      @host.client_compiled_run_infer_observation_policy(compiled),
    )
    is Ok(_) &&
    @infer.check_original_composed_preparation(
      compiled,
      definition,
      graph.occurrence,
      graph,
    )
    is Ok(_) &&
    operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) else {
    return Err(ForeignOriginal)
  }
  match store.retained_data_current() {
    Ok(_) => ()
    Err(issue) => return Err(Store(issue))
  }
  // The existing canonical Store location writer is temporary on this Read.
  // Verify it against the admitted row before allocating or returning Work.
  match capture.prepare_model_entry_construction(Some(4096), nodes=8, depth=2) {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  let binding = match run_observation_store_binding(store, namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(Original(Journal(issue)))
  }
  let effect = compiled.compilation is @host.Effects(_)
  let authorized = match resumption {
    Some(resumed) => {
      let at = current_time()
      capture.with_current_adoption_material_in_original_read((
        host,
        material,
        operations,
      ) => {
        host.journal
        .require_resumed_model_work_run(
          resumed.owner,
          binding,
          operations.reads,
          fallback => {
            if capture.operation_scope(
                host,
                material,
                principal,
                resumed.connection,
              )
              is Ok(scope) &&
              scope == @host.client_request_authority_scope_cid(request) {
              Ok(())
            } else {
              Err(fallback)
            }
          },
          at,
        )
        .map_err(issue => Journal(issue))
      })
    }
    None =>
      capture.with_local_effect_start_authority(
        request,
        principal,
        connection,
        () => true,
        None,
        (journal, queries, current) => {
          let operations = queries.operation_access()
          journal
          .require_unstarted_model_work_run(
            request,
            definition,
            binding,
            effect,
            operations.reads,
            current,
            target_recovery~,
          )
          .map_err(issue => Journal(issue))
        },
        https_write=match account_source {
          SubmittedHttpsModelAccount(write) => Some(write)
          _ => None
        },
      )
  }
  if authorized is Err(issue) {
    return Err(Original(issue))
  }
  guard operation.sqlite_original() is Ok(current) &&
    physical_equal(original, current) &&
    store.matches_original_operation(current) else {
    return Err(ForeignOriginal)
  }
  match store.retained_data_current() {
    Ok(_) => ()
    Err(issue) => return Err(Store(issue))
  }
  let slot_arrays = if installation.cooperative is Some(_) { 2L } else { 1L }
  guard @execution.preparation_array_representation(
      slot_arrays,
      slot_arrays * limits.model.max_items.to_int64(),
      true,
    )
    is Some(array) &&
    @execution.compose_preparation_representation([
      native_client_mock_model_work_construction(),
      {
        ..array,
        record_headers: array.record_headers + 1L,
        reference_slots: array.reference_slots + 6L,
        scalar_words: array.scalar_words + 1L,
      },
    ])
    is Some(controls) &&
    @execution.preparation_representation_cost(controls) is Some(bytes) else {
    return Err(Original(ConfigurationLimit))
  }
  // The Work and its slot array survive the Read/Compute scope switches.
  // Fund both on this exact installed original before either is allocated.
  let block = if @resources.has_managed_allocator_placement() {
    let slots = @resources.managed_reference_array_placement(
      limits.model.max_items.to_int64(),
    )
    Int64::max(slots, bytes - slots)
  } else {
    0L
  }
  match capture.fund_model_http_material_in_original_read(bytes, block) {
    Err(issue) => return Err(Transport(issue))
    Ok(_) => ()
  }
  let role = PortableHttp({
    installation,
    store,
    account_source,
    plans: Array::make(limits.model.max_items, None),
    cooperative_calls: if installation.cooperative is Some(_) {
      Array::make(limits.model.max_items, None)
    } else {
      []
    },
    output_used: output_receivers
    .map(receivers => {
      native_model_http_output_is_used(installation, graph, receivers)
    })
    .unwrap_or(false),
    registration: None,
  })
  prepare_native_client_model_work(
    capture,
    request,
    compiled,
    definition,
    graph,
    role,
    provider,
    limits,
    principal,
    namespace_id,
    current_time,
    resumption~,
  )
}

///|
// Compare the actual retained Run under its original Submit Read. Even a
// same-authority Store at a different physical location cannot attach Work.
fn NativeClientRunJournal::require_unstarted_model_work_run(
  self : Self,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  effect : Bool,
  reads : NativeClientJournalReadAccess,
  current : () -> Bool,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !current() {
    return Err(AuthorizationDenied)
  }
  let run = match self.retained(request, reads=Some(reads)) {
    Ok(Some(record)) => record
    Ok(None) => return Err(ForeignRun)
    Err(issue) => return Err(issue)
  }
  let available = match target_recovery {
    None => !run.physical_start_claimed && run.checkpoint is None
    Some(target) => {
      guard effect &&
        run.physical_start_claimed &&
        target.selected.kind == @checkpoint.ReadAccess else {
        return Err(ForeignRun)
      }
      match
        self.retained_submission(target.selected.reference, reads=Some(reads)) {
        Ok(Some(original)) => target.selected.matches_resume(run, original)
        Ok(None) => false
        Err(issue) => return Err(issue)
      }
    }
  }
  guard available &&
    !run.cancellation_requested() &&
    run.publication_binding == Some(binding) &&
    (run.effect_material_originals is Some(_)) == effect &&
    @publication.publication_contract_identity(run.definition) ==
    @publication.publication_contract_identity(definition) else {
    return Err(ForeignRun)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  self.recheck_model_run_cut(request, reads)
}

///|
fn NativeClientRunJournal::require_resumed_model_work_run(
  self : Self,
  owner : NativeModelCompletionOwner,
  binding : String,
  reads : NativeClientJournalReadAccess,
  current : (NativeClientRunJournalIssue) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ],
  at : String,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let request = owner.request()
  if current(AuthorizationDenied) is Err(issue) {
    return Err(issue)
  }
  let run = match self.retained(request, reads=Some(reads)) {
    Ok(Some(record)) => record
    Ok(None) => return Err(ForeignRun)
    Err(issue) => return Err(issue)
  }
  guard owner.owns_recorded_model_response(run, at) &&
    !run.cancellation_requested() &&
    run.publication_binding == Some(binding) else {
    return Err(ForeignRun)
  }
  current(ForeignRun).bind(_ => self.recheck_model_run_cut(request, reads))
}

///|
fn NativeClientModelHttpWork::bind_preflight(
  self : Self,
  active : @infer.Execution,
  full_evaluation~ : Bool = false,
  completion_only~ : Bool = false,
) -> Result[Unit, NativeClientMockModelIssue] {
  let policy = self.installation.run_policy
  @infer.bind_quantity_capacity(active, policy.quantities)
  .bind(_ => {
    @infer.bind_physical_preflight(active, request => {
      // Core keeps the physical provider's bounded setup shape. The settled
      // send mask is empty, and even an unexpected preflight cannot open I/O.
      if completion_only {
        return Err(@model.CallEntryRefused)
      }
      let slot = request.slot
      if slot < 0 || slot >= self.plans.length() || self.plans[slot] is Some(_) {
        return Err(@model.RequestIdentity)
      }
      self.installation.start_model_http_preflight(
        request,
        policy.quantities.per_attempt,
        policy.max_projection_frames,
        plan => self.plans[slot] = Some(plan),
        full_evaluation~,
      )
    })
  })
  .map_err(issue => NativeClientMockModelIssue::Model(issue))
}

///|
fn NativeClientModelHttpWork::raw_registration(
  self : Self,
  owner : NativeClientMockModelWork,
  scope : @publication.BoundModelInvocationScope,
  dispatch : @host.ClientInferDispatchAdmission,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Result[@host.ClientModelRawCaptureRegistration, NativeClientMockModelIssue] {
  if self.registration is Some(value) {
    return Ok(value)
  }
  let store = match self.store.custody_location() {
    Ok((authority, _, _)) => authority
    Err(issue) => return Err(Store(issue))
  }
  let raw = self.installation.run_policy.raw
  let response = self.installation.response
  let profile = self.installation.profile
  let probability = self.installation.provider.decision_probability()
  let policy = match
    @host.issue_client_model_raw_capture_policy(
      dispatch,
      scope,
      response,
      profile,
      probability,
      store,
      raw.retention,
      raw.metadata,
      raw.clock,
      raw.data,
      at,
      raw.available_until,
      raw.delete_by,
      raw.extension_ceiling_at,
      raw.metadata_delete_by,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Transport(RawPolicy(issue)))
  }
  @host.register_client_model_raw_capture(
    dispatch,
    scope,
    policy,
    response,
    profile,
    probability,
    account,
    at,
    store,
    () => !owner.closing && !owner.closed,
    () => {
      owner
      .current_step()
      .map_err(issue => {
        match issue {
          @host.ForeignRun => @host.ClientModelRawCaptureIssue::ForeignRun
          _ => @host.UnavailableSelection
        }
      })
    },
  )
  .map(value => {
    self.registration = Some(value)
    value
  })
  .map_err(issue => Transport(RawPolicy(issue)))
}

///|
fn NativeClientMockModelWork::prepare_http_entry_in_original_read(
  self : Self,
  work : NativeClientModelHttpWork,
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
  dispatch : @host.ClientInferDispatchAdmission,
) -> Result[Unit, NativeClientMockModelIssue] {
  self
  .observe_model_step_in_original_read(physical=true)
  .bind(_ => {
    self.with_observed_step(_ => {
      guard self.model_output_dependency_scope_current() &&
        self.account is Some(account) &&
        self.observation_time is Some(at) &&
        self.model_output_dependency_issuers_current(account, at) &&
        self.scope is Some(scope) &&
        @model.model_call_entry_persistence_originals(entry, prepared, dispatch)
        is Some((_, slot, _, _, _, original_scope)) &&
        physical_equal(scope, original_scope) &&
        work.plans.get(slot) is Some(Some(plan)) &&
        @model.prepared_model_request(prepared, slot) is Some(request) &&
        physical_equal(plan.request, request) else {
        return Err(ForeignOriginal)
      }
      work
      .raw_registration(self, scope, dispatch, account, at)
      .bind(registration => {
        if work.installation.cooperative is Some(transport) {
          return prepare_cooperative_model_http_call(
              plan, registration, transport,
            )
            .map_err(issue => Transport(issue))
            .map(call => {
              work.cooperative_calls[slot] = Some(call)
              work.plans[slot] = None
            })
        }
        let policy = work.installation.run_policy
        guard policy.authority is ConfiguredCa(ca_path, connect_timeout_ms) else {
          return Err(Transport(Library(Unavailable)))
        }
        self.capture
        .prepare_model_http_call_in_original_read(
          ca_path,
          connect_timeout_ms,
          policy.operation_timeout_ms,
          plan,
          registration,
          policy.credential_expires_at,
        )
        .map_err(issue => Transport(issue))
        .map(_ => work.plans[slot] = None)
      })
    })
  })
}

///|
/// Attach each selected Mock invocation to the same accepted Model Work
/// vector used by the other installed provider entrance.
pub fn NativeLocalModelReadOwnership::prepare_mock_model_works(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  request : @host.ClientRequestIdentity,
  providers : Array[NativeLocalEffectModelProvider],
  bounds : Array[@infer.Limits],
  principal : String,
  namespace_id : String,
  clock : () -> String,
  retain : (NativeClientMockModelWork) -> Unit,
) -> Result[Unit, NativeClientMockModelIssue] {
  let graphs = self.graphs()
  guard !graphs.is_empty() &&
    providers.length() == graphs.length() &&
    bounds.length() == graphs.length() &&
    operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) else {
    return Err(ForeignOriginal)
  }
  for index, graph in graphs {
    guard providers[index] is MockModel(profile, provider) else {
      return Err(ForeignOriginal)
    }
    match
      prepare_native_client_mock_model_work(
        operation.receiver.capture,
        request,
        self.compiled(),
        self.definition(),
        graph,
        profile,
        provider,
        bounds[index],
        principal,
        namespace_id,
        clock,
      ) {
      Ok(work) => {
        work.scheduled_mock_store = Some(store)
        retain(work)
      }
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
/// The selected compilation supplies the exact physical work for either kind
/// of installed Model. Both callers retain the same work before proceeding.
pub fn NativeLocalModelCompilationPlan::prepare_works(
  self : Self,
  reads : NativeLocalModelReadOwnership,
  operation : NativeLocalStoreOperation,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  principal : String,
  connection : String,
  namespace_id : String,
  clock : () -> String,
  retain : (NativeClientMockModelWork) -> Unit,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  match self.mock_providers {
    Some(providers) =>
      reads.prepare_mock_model_works(
        operation,
        store,
        request,
        providers,
        self.bounds,
        principal,
        namespace_id,
        clock,
        retain,
      )
    None =>
      reads.prepare_model_works(
        operation,
        request,
        self.installations,
        self.bounds,
        store,
        principal,
        connection,
        namespace_id,
        clock,
        retain,
        https_write~,
      )
  }
}
