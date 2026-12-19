///|
/// The already checked preparation and the original installation's coordinates.
/// The entrypoint supplies these from its own selected installation.
pub(all) struct NativeLocalValuesRunSelection {
  original : NativeClientSubmittedIntentRecord
  attempt : String
  preparation : NativeClientSubmittedPreparation
  request : @host.ClientRequestIdentity
  namespace_id : String
  result_payload_bytes : Int64
  installation_name : String
  sdk_policy : NativeLocalRunPolicyBinding?
}

///|
pub(all) struct NativeLocalValuesRunDefinition {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  retention : @publication.PublicationContract
}

///|
pub(all) enum NativeLocalCompiledRunPolicy {
  OrdinaryValues(String, String)
  SourceFree(String, String)
  Source
}

///|
pub(all) struct NativeLocalCompiledRunSelection {
  original : NativeClientSubmittedIntentRecord
  preparation : NativeClientSubmittedPreparation
  request : @host.ClientRequestIdentity
  namespace_id : String
  result_policy : NativeLocalCompiledRunPolicy
}

///|
pub(all) enum NativeLocalCompiledRunIssue {
  PolicyPreparation(NativeLocalAdoptionIssue)
  ConfigurationPreparation(NativeLocalAdoptionIssue)
  RetentionUnavailable
  EffectCompilation
  CompiledRunUnavailable
  SourceSerializationUnavailable
  ResultPolicyUnavailable
  DefinitionUnavailable
  SourceInstallationCapacity(@resources.LedgerIssue)
  SourcePreparationRefused((String, String))
  SourceRefusalAuthority
  SourceRefusalWrite(NativeLocalAdoptionIssue)
  Acceptance(NativeLocalAdoptionIssue)
}

///|
pub(all) enum NativeLocalRunAdoptionIssue[Failure] {
  CallbackFailed(Failure)
  InstallationCapacity(@resources.LedgerIssue)
}

///|
pub(all) struct NativeLocalCompiledRunPorts[Failure] {
  clock : () -> Double
  issue_time : String
  compile : (@publication.PublicationContract) -> Result[
    @host.ClientRunCompilation,
    Failure,
  ]
  adopt : (NativeLocalValuesRunDefinition) -> Result[
    @local.ClientInstalledManagedRun?,
    NativeLocalRunAdoptionIssue[Failure],
  ]
  selection_current : (() -> Bool)?
  refuse : (NativeLocalCompiledRunIssue) -> Failure
}

///|
pub(all) enum NativeLocalValuesRunIssue {
  CompiledRun(NativeLocalCompiledRunIssue)
  Authority
  RetainPolicy(NativeLocalAdoptionIssue)
  CancellationInstallation
  CancellationBinding(NativeLocalAdoptionIssue)
  Publisher(NativeLocalPublisherBindingIssue)
  Publication(NativeLocalValuesExecutionPublicationIssue)
}

///|
/// Installation-specific ownership and presentation. Entry points keep their
/// physical acquisitions, return the original handles and project results.
pub(all) struct NativeLocalValuesRunPorts[Output, Failure] {
  clock : () -> Double
  issue_time : String
  publication_time : () -> String
  compile : (@publication.PublicationContract) -> Result[
    @host.ClientRunCompilation,
    Failure,
  ]
  adopt : (NativeLocalValuesRunDefinition) -> Result[
    @local.ClientInstalledManagedRun?,
    NativeLocalRunAdoptionIssue[Failure],
  ]
  observe : () -> Result[Output, Failure]
  selection_current : (() -> Bool)?
  open_store : () -> Result[
    (NativeLocalStoreOperation, @publication_store.Store),
    Failure,
  ]
  before_publisher : (() -> Result[Unit, Failure])?
  authoring : () -> Result[@publication.RunEvidenceValue, Failure]
  retain : (NativeLocalValuesPublicationStage) -> Unit
  finish : (
    NativeClientSubmittedIntentRecord,
    NativeClientSavedRunState,
    Failure?,
  ) -> Result[Output, Failure]
  refuse : (NativeLocalValuesRunIssue) -> Failure
}

///|
/// Prepare, issue and accept the same original compiled Run. None means the
/// caller must observe the existing accepted Run, including a competing
/// acceptance. The original managed Run and Model material enter its first
/// Write together through the existing acceptance operation.
pub fn[Failure] NativeLocalJournalCapture::prepare_and_accept_original_local_run(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  selection : NativeLocalCompiledRunSelection,
  ports : NativeLocalCompiledRunPorts[Failure],
  infer_materials~ : () -> @host.ClientLocalNodeInferFirstWriteMaterials? = () => {
    None
  },
) -> Result[
  (NativeLocalValuesRunDefinition, NativeClientSubmittedIntentRecord)?,
  Failure,
] {
  let reference = selection.original.reference
  let scope = @host.client_request_authority_scope_cid(selection.request)
  let (retention, issued_at, until) = match
    self.prepare_local_compiled_run_in_original_read(
      policy,
      reference,
      selection.preparation,
      selection.request,
      ports.issue_time,
      (ports.clock)(),
    ) {
    Ok(ObserveAcceptedRun) => return Ok(None)
    Ok(PrepareCompiledRun(retention, issued_at, until)) =>
      (retention, issued_at, until)
    Ok(RetentionUnavailable) => return Err((ports.refuse)(RetentionUnavailable))
    Err(issue) => return Err((ports.refuse)(PolicyPreparation(issue)))
  }
  let compilation = match (ports.compile)(retention) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let configuration = match self.configuration_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err((ports.refuse)(ConfigurationPreparation(issue)))
  }
  if compilation is @host.Effects(_) {
    return Err((ports.refuse)(EffectCompilation))
  }
  guard @host.issue_client_local_compiled_run(
      prepared,
      compilation,
      scope,
      configuration.configuration_cid(),
      until,
    )
    is Ok(compiled) else {
    return Err((ports.refuse)(CompiledRunUnavailable))
  }
  let compiled = match selection.result_policy {
    OrdinaryValues(cid, wire) | SourceFree(cid, wire) => {
      guard @host.with_client_source_free_result_policy(
          compiled, cid, wire, 65536, 8192, 64,
        )
        is Ok(compiled) else {
        return Err((ports.refuse)(ResultPolicyUnavailable))
      }
      compiled
    }
    Source => compiled
  }
  if selection.result_policy is OrdinaryValues(_, _) &&
    @host.client_compiled_run_serialization(compiled) is Some(_) {
    return Err((ports.refuse)(ResultPolicyUnavailable))
  }
  guard @host.issue_client_compiled_run_definition(
      compiled,
      selection.namespace_id,
      native_client_submission_request_id(reference),
      issued_at,
      until,
    )
    is Ok(definition) else {
    return Err((ports.refuse)(DefinitionUnavailable))
  }
  let run : NativeLocalValuesRunDefinition = {
    compiled,
    definition,
    retention,
  }
  let managed = match (ports.adopt)(run) {
    Ok(originals) => originals
    Err(CallbackFailed(issue)) => return Err(issue)
    Err(InstallationCapacity(issue)) => {
      guard native_local_source_installation_problem(issue) is Some(problem) else {
        return Err((ports.refuse)(SourceInstallationCapacity(issue)))
      }
      if !ports.selection_current.map(check => check()).unwrap_or(true) {
        return Err((ports.refuse)(SourceRefusalAuthority))
      }
      match
        self.record_local_preparation_refusal_in_original_read(
          policy,
          selection.original,
          problem,
          ports.clock,
        ) {
        Ok(_) => return Err((ports.refuse)(SourcePreparationRefused(problem)))
        Err(issue) => return Err((ports.refuse)(SourceRefusalWrite(issue)))
      }
    }
  }
  match
    self.accept_local_compiled_run_in_original_read(
      policy,
      reference,
      selection.preparation,
      selection.request,
      compiled,
      definition,
      retention,
      issued_at,
      ports.clock,
      managed~,
      infer_materials=infer_materials(),
    ) {
    Ok(ObserveWinningRun) => Ok(None)
    Ok(AcceptedCompiledRun(accepted)) => Ok(Some((run, accepted)))
    Err(issue) => Err((ports.refuse)(Acceptance(issue)))
  }
}

///|
pub(all) struct NativeLocalRunPublicationSelection {
  request : @host.ClientRequestIdentity
  namespace_id : String
  installation_name : String
  sdk_policy : NativeLocalRunPolicyBinding?
}

///|
priv enum NativeLocalPreparedPureRun[Output, Work] {
  Observed(Output)
  Runnable(
    NativeLocalValuesRunDefinition,
    NativeClientSubmittedIntentRecord,
    NativeLocalStoreOperation,
    @publication_store.Store,
    NativeLocalPublisherBinding,
    Work,
  )
}

///|
/// Keep admission, cancellation and publisher binding shared by Local pure
/// computations. Observing an accepted request issues no second attempt.
fn[Output, Work, Failure] NativeLocalJournalCapture::prepare_original_local_pure_run(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  selection : NativeLocalValuesRunSelection,
  result_policy : NativeLocalCompiledRunPolicy,
  ports : NativeLocalValuesRunPorts[Output, Failure],
  prepare : (
    NativeLocalValuesRunDefinition,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Result[Work, Failure],
) -> Result[NativeLocalPreparedPureRun[Output, Work], Failure] {
  let (run, accepted) = match
    self.prepare_and_accept_original_local_run(
      policy,
      prepared,
      {
        original: selection.original,
        preparation: selection.preparation,
        request: selection.request,
        namespace_id: selection.namespace_id,
        result_policy,
      },
      {
        clock: ports.clock,
        issue_time: ports.issue_time,
        compile: ports.compile,
        adopt: run => {
          (ports.adopt)(run).bind(managed => {
            if result_policy is Source {
              if @host.client_compiled_run_serialization(run.compiled)
                is Some(_) {
                return Err(
                  CallbackFailed(
                    (ports.refuse)(CompiledRun(SourceSerializationUnavailable)),
                  ),
                )
              }
              Ok(managed)
            } else {
              Ok(None)
            }
          })
        },
        selection_current: None,
        refuse: issue => (ports.refuse)(CompiledRun(issue)),
      },
    ) {
    Ok(None) => return (ports.observe)().map(value => Observed(value))
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
  }
  let (operation, store, publisher, work) = match
    self.prepare_accepted_local_run_publication(
      host,
      policy,
      prepared,
      run,
      accepted,
      {
        request: selection.request,
        namespace_id: selection.namespace_id,
        installation_name: selection.installation_name,
        sdk_policy: selection.sdk_policy,
      },
      ports.selection_current,
      () => (ports.open_store)().map(pair => (pair.0, pair.1, ())),
      (operation, store, _) => {
        if ports.before_publisher is Some(check) && check() is Err(issue) {
          return Err(issue)
        }
        if result_policy is OrdinaryValues(_, _) &&
          (
            selection.result_payload_bytes <= 0L ||
            selection.result_payload_bytes > 2147483647L
          ) {
          return Err((ports.refuse)(Publication(Preparation(Limits))))
        }
        prepare(run, operation, store)
      },
      ports.refuse,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  (ports.retain)(BoundPublisher(publisher))
  Ok(Runnable(run, accepted, operation, store, publisher, work))
}

///|
/// Retain the original policy and cancellation binding before preparing work
/// and binding its publisher. The Store opener retains its own cleanup handles.
pub fn[Context, Work, Failure] NativeLocalJournalCapture::prepare_accepted_local_run_publication(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  accepted : NativeClientSubmittedIntentRecord,
  selection : NativeLocalRunPublicationSelection,
  selection_current : (() -> Bool)?,
  open_store : () -> Result[
    (NativeLocalStoreOperation, @publication_store.Store, Context),
    Failure,
  ],
  before_publisher : (
    NativeLocalStoreOperation,
    @publication_store.Store,
    Context,
  ) -> Result[Work, Failure],
  refuse : (NativeLocalValuesRunIssue) -> Failure,
) -> Result[
  (
    NativeLocalStoreOperation,
    @publication_store.Store,
    NativeLocalPublisherBinding,
    Work,
  ),
  Failure,
] {
  let (principal, connection) = policy.subjects()
  let scope = @host.client_request_authority_scope_cid(selection.request)
  let { compiled, definition, .. } = run
  guard native_client_submitted_run_admission(accepted) is Some(admission) &&
    @host.client_request_identity_relation(admission.request, selection.request)
    is SameRequest &&
    admission.run_definition_cid ==
    @publication.publication_contract_identity(definition) else {
    return Err(refuse(CompiledRun(Acceptance(Journal(CustodyLost)))))
  }
  if selection_current is Some(current) && !current() {
    return Err(refuse(Authority))
  }
  match
    self.retain_admitted_values_policy_in_original_read(
      principal,
      connection,
      scope,
      selection.request,
      prepared,
      compiled,
      definition,
      https_write=policy.https_write,
    ) {
    None => return Err(refuse(Authority))
    Some(Err(issue)) => return Err(refuse(RetainPolicy(issue)))
    Some(Ok(_)) => ()
  }
  let (operation, store, context) = match open_store() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    self.bind_original_cancellation_publication(
      principal,
      connection,
      selection.request,
      store,
      selection.namespace_id,
      65536,
      https_write=policy.https_write,
    ) {
    Ok(_) => ()
    Err(Installation(_)) => return Err(refuse(CancellationInstallation))
    Err(Binding(issue)) => return Err(refuse(CancellationBinding(issue)))
  }
  let work = match before_publisher(operation, store, context) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let publisher = match
    host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      selection.request,
      definition,
      selection.installation_name,
      store,
      sdk_policy=selection.sdk_policy,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Publisher(issue)))
  }
  Ok((operation, store, publisher, work))
}

///|
/// Adopted inputs and the original Work cleanup receiver for a Values Run.
pub(all) struct NativeLocalValuesWorkInputs[Failure] {
  result_policy_cid : String
  result_policy_wire : String
  installed_contracts : @local.ClientInstalledSequenceContracts
  values_body : String
  fragment_body : String?
  ordered_body : String?
  requirements : @local.ClientLocalRequirements?
  borrow_managed : () -> Result[@local.ClientInstalledManagedRun?, Failure]
  retain_work : (Result[NativeClientValuesWork, NativeClientValuesWorkFailure]) -> Unit
}

///|
/// The installed Source capability supplies physical work and retains its handles.
pub(all) struct NativeLocalResidentWorkInputs[Failure] {
  prepare : (
    NativeLocalValuesRunDefinition,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Result[NativeLocalResidentSourceEntry, Failure]
  compute : @resident.ResidentCooperativeCompute?
  original : NativeLocalResidentSourceRun
}

///|
pub(all) struct NativeLocalFileWorkInputs[Failure] {
  stop : (() -> Unit)?
  yield_turn : async () -> Bool noraise
  prepare : (NativeLocalValuesRunDefinition, NativeLocalPublisherBinding) -> Result[
    (NativeClientRelationFileWorkEntry, Array[String]),
    Failure,
  ]
  normalization : @host.ClientLocalNormalization
  original : NativeLocalFileRun
}

///|
pub(all) struct NativeLocalPureRunInputs[Failure] {
  values : NativeLocalValuesWorkInputs[Failure]?
  resident : NativeLocalResidentWorkInputs[Failure]?
  file : NativeLocalFileWorkInputs[Failure]?
}

///|
pub enum NativeLocalInstalledPureInputs {
  Values(@local.ClientLocalRequirements)
  Resident(NativeLocalResidentSourceSettingsOriginal)
  File(NativeLocalDeclaredFileSources, @host.ClientLocalNormalization)
  Site(@host.ClientLocalNormalization)
}

///|
pub enum NativeLocalInstalledPureInputsIssue {
  Unsupported
  Capacity(@local.ClientLocalRequirementsIssue)
  Unavailable
}

///|
/// An observed Values ceiling is a confirmed refusal before a Run is admitted.
pub fn native_local_input_capacity_problem(
  issue : NativeLocalInstalledPureInputsIssue,
) -> (String, String)? {
  match issue {
    Capacity(SequencePreparation(Sequence(ValuesFailure(_, ValuesLimit)))) =>
      Some(("ClientProgramUnsupported", "implementation_limit"))
    _ => None
  }
}

///|
pub fn select_native_local_source_inputs(
  prepared : @host.PreparedClientProgram,
  resident : NativeLocalResidentSourceSettingsOriginal?,
  file : NativeLocalDeclaredFileSources?,
  normalization : @host.ClientLocalNormalization?,
  compute_contracts : @local.ClientInstalledSequenceContracts,
  model_program~ : @host.PreparedClientProgram? = None,
  site~ : Bool = false,
) -> NativeLocalInstalledPureInputs? {
  if (file is Some(_) || site) && normalization is Some(normalization) {
    let graph = @host.prepared_client_graph(prepared)
    if @strategy.graph_result_count(graph) > 0 &&
      !@strategy.graph_program_has_effects(graph) &&
      !@host.prepared_client_uses_graph_carrier(prepared) &&
      @host.prepared_client_serialization_occurrences(prepared).is_empty() &&
      (match model_program {
        Some(original) => physical_equal(original, prepared)
        None => @host.prepared_client_composed_infer_count(prepared) == Some(0)
      }) {
      if file is Some(declarations) {
        return Some(File(declarations, normalization))
      }
      return Some(Site(normalization))
    }
  }
  if resident is Some(original) &&
    model_program is None &&
    @resident.resident_source_compute_shape_supported(prepared) {
    return Some(Resident(original.with_compute_contracts(compute_contracts)))
  }
  None
}

///|
pub fn NativeLocalFileRun::select_installed_run_inputs(
  self : Self,
  prepared : @host.PreparedClientProgram,
  source : NativeLocalSourceInstallation?,
  normalization : @host.ClientLocalNormalization?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  limits : @resources.LedgerLimits,
  source_free_max_work~ : Int32? = None,
  site~ : Bool = false,
) -> Result[NativeLocalInstalledPureInputs, NativeLocalInstalledPureInputsIssue] {
  if @host.prepared_client_has_checked_sources(prepared) {
    let resident = match source {
      Some(Resident(original)) => Some(original)
      _ => None
    }
    return match
      select_native_local_source_inputs(
        prepared,
        resident,
        self.declared_sources(),
        normalization,
        contracts,
        site=site && source is Some(HttpsSite(_)),
      ) {
      Some(selection) => Ok(selection)
      None => Err(Unsupported)
    }
  }
  guard native_client_local_values_profile_supported(prepared) else {
    return Err(Unsupported)
  }
  @local.prepare_bounded_source_free_runtime_requirements(
    prepared,
    contracts,
    assets,
    limits,
    use_supplied_runtime_budget=true,
    source_free_max_work~,
  )
  .map_err(issue => NativeLocalInstalledPureInputsIssue::Capacity(issue))
  .bind(requirements => {
    match requirements {
      Some(requirements) => Ok(Values(requirements))
      None => Err(Unavailable)
    }
  })
}

///|
priv enum NativeLocalPureWork[Failure] {
  Values(NativeLocalValuesWorkInputs[Failure])
  Resident(
    NativeLocalResidentSourceEntry,
    NativeLocalResidentWorkInputs[Failure],
  )
  File(NativeLocalFileWorkInputs[Failure])
}

///|
pub async fn[Output, Failure] NativeLocalJournalCapture::run_original_local_work(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  selection : NativeLocalValuesRunSelection,
  ports : NativeLocalValuesRunPorts[Output, Failure],
  inputs : NativeLocalPureRunInputs[Failure],
) -> Result[Output, Failure] noraise {
  let (result_policy, prepare) = if @host.prepared_client_has_checked_sources(
      prepared,
    ) {
    let prepare = (run, operation, store) => {
      if inputs.file is Some(file) &&
        file.original.prepared_sources() is Some(_) {
        return Ok(NativeLocalPureWork::File(file))
      }
      guard inputs.resident is Some(resident) else {
        return Err((ports.refuse)(Publication(SourceGeometry)))
      }
      (resident.prepare)(run, operation, store).map(entry => {
        NativeLocalPureWork::Resident(entry, resident)
      })
    }
    (NativeLocalCompiledRunPolicy::Source, prepare)
  } else {
    guard inputs.values is Some(values) else {
      return Err((ports.refuse)(CompiledRun(ResultPolicyUnavailable)))
    }
    let prepare = (_, _, _) => Ok(NativeLocalPureWork::Values(values))
    (
      OrdinaryValues(values.result_policy_cid, values.result_policy_wire),
      prepare,
    )
  }
  let (run, accepted, operation, store, publisher, work) = match
    self.prepare_original_local_pure_run(
      host, policy, prepared, selection, result_policy, ports, prepare,
    ) {
    Ok(Observed(output)) => return Ok(output)
    Ok(Runnable(run, accepted, operation, store, publisher, entry)) =>
      (run, accepted, operation, store, publisher, entry)
    Err(issue) => return Err(issue)
  }
  let saved = match work {
    Values(physical) =>
      self.publish_original_local_values(
        host,
        policy,
        prepared,
        run,
        selection,
        operation,
        store,
        publisher,
        physical,
        ports.authoring,
        ports.publication_time,
        ports.retain,
        issue => (ports.refuse)(Publication(issue)),
      )
    Resident(entry, source) => {
      let authoring = match (ports.authoring)() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self
      .publish_original_resident_source(
        entry,
        run,
        operation,
        store,
        publisher,
        selection.original.reference,
        selection.result_payload_bytes,
        selection.attempt,
        authoring,
        ports.publication_time,
        source.compute,
        source.original,
        ports.retain,
      )
      .map(pair => {
        (pair.0, pair.1.map(issue => (ports.refuse)(Publication(issue))))
      })
      .map_err(issue => (ports.refuse)(Publication(issue)))
    }
    File(file) => {
      let authoring = match (ports.authoring)() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (entry, generations) = match (file.prepare)(run, publisher) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let published = self.publish_original_local_file(
        host,
        entry,
        run,
        operation,
        store,
        publisher,
        selection,
        file.normalization,
        generations,
        authoring,
        ports.publication_time,
        opened => file.original.retain_work(opened),
        ports.retain,
        file.stop,
        file.yield_turn,
      )
      if published is Err(_) {
        // A refusal before the File claim can abandon the entry in its
        // original Read. If that Read has not returned, keep the entry.
        file.original.cancel_unclaimed_entry()
      }
      published
      .map(pair => {
        (pair.0, pair.1.map(issue => (ports.refuse)(Publication(issue))))
      })
      .map_err(issue => (ports.refuse)(Publication(issue)))
    }
  }
  saved.bind(pair => {
    let (state, work_issue) = pair
    (ports.finish)(accepted, state, work_issue)
  })
}
