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
priv enum NativeLocalCompiledRunPolicy {
  OrdinaryValues(String, String)
  SourceFree(String, String)
  Source
}

///|
priv struct NativeLocalCompiledRunSelection {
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
  SourcePreparationRefused(NativeClientSubmittedIntentRecord)
  SourceRefusalAuthority
  SourceRefusalWrite(NativeLocalAdoptionIssue)
  Acceptance(NativeLocalAdoptionIssue)
}

///|
pub(all) enum NativeLocalRunAdoptionIssue[Failure] {
  CallbackFailed(Failure)
  InstallationCapacity(@resources.LedgerIssue)
  AcquisitionRefused((String, String))
}

///|
priv struct NativeLocalCompiledRunPorts[Failure] {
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
  model_http_installations : ArrayView[NativeModelHttpInstallation]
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
  Authoring
  Publication(NativeLocalValuesExecutionPublicationIssue)
}

///|
/// Installation-specific ownership and presentation. Entry points keep their
/// physical acquisitions, return the original handles and project results.
pub(all) struct NativeLocalValuesRunPorts[Output, Failure] {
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
  observe : () -> Result[Output, Failure]
  selection_current : (() -> Bool)?
  open_store : () -> Result[
    (NativeLocalStoreOperation, @publication_store.Store),
    Failure,
  ]
  before_publisher : (() -> Result[Unit, Failure])?
  authoring : @host.ClientAuthoringContextPreparation?
  retain : (NativeLocalValuesPublicationStage) -> Unit
  finish : (
    NativeClientSubmittedIntentRecord,
    NativeClientSavedRunState,
    Failure?,
  ) -> Result[Output, Failure]
  refuse : (NativeLocalValuesRunIssue) -> Failure
}

///|
pub fn[Output, Failure] NativeLocalValuesRunPorts::publication_time(
  self : NativeLocalValuesRunPorts[Output, Failure],
) -> String {
  @values.epoch_milliseconds_timestamp((self.clock)().to_int64()).unwrap_or(
    self.issue_time,
  )
}

///|
pub fn[Output, Failure] NativeLocalValuesRunPorts::authoring_evidence(
  self : NativeLocalValuesRunPorts[Output, Failure],
  prepared : @host.PreparedClientProgram,
) -> Result[@publication.RunEvidenceValue, Failure] {
  native_local_run_authoring_evidence(prepared, self.authoring).map_err(_ => {
    (self.refuse)(Authoring)
  })
}

///|
pub fn native_local_run_authoring_evidence(
  prepared : @host.PreparedClientProgram,
  original : @host.ClientAuthoringContextPreparation?,
) -> Result[@publication.RunEvidenceValue, @host.ClientAuthoringContextIssue] {
  guard original is Some(context) else { return Err(ForeignOriginal) }
  let bounds = @host.client_standard_program_preparation_limits().checking.input.source
  @host.prepared_client_authoring_context_evidence(
    prepared,
    context,
    bounds.max_input_bytes,
    bounds.max_nodes,
    bounds.max_depth,
  )
}

///|
priv struct NativeLocalCompiledAdmission {
  run : NativeLocalValuesRunDefinition
  managed : @local.ClientInstalledManagedRun?
  issued_at : String
  reopened : NativeClientSubmittedIntentRecord?
}

///|
/// Prepare the exact compiled Run and its original managed planning inputs.
fn[Failure] NativeLocalJournalCapture::prepare_original_compiled_admission(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  selection : NativeLocalCompiledRunSelection,
  ports : NativeLocalCompiledRunPorts[Failure],
  hold : (
    @host.ClientCompiledRun,
    @publication.PublicationContract,
    String,
    @checkpoint.ReviewerAuthority,
  ) -> Result[Unit, Failure],
  check_source_refs : Bool,
  allow_source_delegation~ : Bool = false,
  file~ : NativeLocalFileRun? = None,
) -> Result[NativeLocalCompiledAdmission?, Failure] {
  let reference = selection.original.reference
  let scope = @host.client_request_authority_scope_cid(selection.request)
  let policy_preparation = match
    self.prepare_run_policy_in_original_read(
      policy,
      reference,
      selection.preparation,
      selection.request,
      ports.issue_time,
      (ports.clock)(),
      replay_unstarted=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err((ports.refuse)(PolicyPreparation(issue)))
  }
  let (retention, issued_at, until, reopened) = match policy_preparation {
    Accepted({ original, unstarted: Some((definition, accepted)), }) => {
      let saved_source = match
        @host.client_local_run_policy_original_source_selection(
          original,
          selection.request,
          definition,
        ) {
        Ok(value) => value
        Err(_) => return Err((ports.refuse)(Acceptance(Journal(CustodyLost))))
      }
      // A new connection can observe the accepted Run but cannot start its
      // unfinished work with a different adopted Site selection.
      if saved_source is Some(cid) &&
        file
        .bind(owner => owner.project_source_selection)
        .map(source => source.selection_cid) !=
        Some(cid) {
        return Ok(None)
      }
      let retention = @host.client_local_run_policy_original_retention(original)
      guard @publication.run_definition_lifetime(definition)
        is Some((issued_at, until)) &&
        @publication.result_retention_interval_state(
          retention,
          ports.issue_time,
        )
        is Ok("available") else {
        return Err((ports.refuse)(RetentionUnavailable))
      }
      (retention, issued_at, until, Some((definition, accepted)))
    }
    other =>
      match other.compiled_run_preparation() {
        ObserveAcceptedRun => return Ok(None)
        PrepareCompiledRun(retention, issued_at, until) =>
          (retention, issued_at, until, None)
        RetentionUnavailable => return Err((ports.refuse)(RetentionUnavailable))
      }
  }
  let mut waiting = None
  // An explicit Values realization decision is independent of Run control.
  // Accounts with no matching realization entry retain ordinary Run admission.
  if reopened is None &&
    policy.https_write is None &&
    selection.result_policy is OrdinaryValues(_, _) {
    let decision = self.with_current_adoption_material_in_original_read((
      host,
      material,
      _operations,
    ) => {
      guard physical_equal(host, policy.host) else { return Err(CustodyLost) }
      self.operation_account(host, material, {
        principal: policy.principal,
        connection: policy.connection,
        resource: "source-free-values",
        operation: "write",
      })
    })
    let delegated = match decision {
      Ok(@authorization.Delegate(matched)) =>
        policy.delegated_run_decision(
          matched,
          selection.namespace_id,
          selection.request,
        )
      _ => ReviewRun
    }
    let problem = match decision {
      Ok(@authorization.Delegate(_)) if delegated is RejectRun =>
        Some(@authorization.DELEGATION_REJECTED_CODE)
      Ok(@authorization.Delegate(_)) if delegated is PermitRun => None
      Ok(@authorization.Allow(_) | @authorization.Deny(NoMatch)) => None
      Ok(@authorization.Delegate(_)) => {
        waiting = self.preflight_reviewer(
          policy.principal,
          policy.connection,
          RunPreparationReviewer,
        )
        if waiting is Some(_) {
          None
        } else {
          Some(@authorization.DELEGATION_UNAVAILABLE_CODE)
        }
      }
      Ok(@authorization.Deny(reason)) =>
        Some(@authorization.deny_reason_error_code(reason))
      Err(issue) => return Err((ports.refuse)(ConfigurationPreparation(issue)))
    }
    if problem is Some(code) {
      return Err(
        self.record_compiled_preparation_refusal(
          policy,
          selection,
          ports,
          (code, @host.client_submit_problem_classification(code)),
        ),
      )
    }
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
  if policy.preparation_claim is Some(claim) {
    guard reopened is None &&
      waiting == Some(claim.lease.record.reviewer) &&
      claim.lease.current(@env.now().reinterpret_as_int64()) &&
      claim.original.material.matches_compilation(
        compiled, retention, issued_at,
      ) else {
      return Err(
        (ports.refuse)(
          Acceptance(Journal(Checkpoint(NeedsOriginalContinuation))),
        ),
      )
    }
  } else if waiting is Some(reviewer) {
    if !policy.current_in_original_read(self, Some(selection.request), true) {
      return Err((ports.refuse)(Acceptance(Journal(AuthorizationDenied))))
    }
    return hold(compiled, retention, issued_at, reviewer).map(_ => None)
  }
  let definition = match reopened {
    Some((original, _)) => {
      guard @host.check_client_compiled_run_definition(compiled, original)
        is Ok(_) else {
        return Err((ports.refuse)(DefinitionUnavailable))
      }
      original
    }
    None => {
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
      definition
    }
  }
  let run : NativeLocalValuesRunDefinition = {
    compiled,
    definition,
    retention,
  }
  if check_source_refs && reopened is None {
    let access = self
      .source_refs_allowed_before_selection(
        policy,
        prepared,
        allow_source_delegation~,
      )
      .map(allowed => {
        if allowed {
          None
        } else {
          Some(@authorization.ACCOUNT_DENIED_CODE)
        }
      })
    if self.require_compiled_source_read(policy, selection, ports, access)
      is Err(issue) {
      return Err(issue)
    }
  }
  if reopened is None &&
    policy.preparation_claim is None &&
    !ports.model_http_installations.is_empty() &&
    native_model_initial_policy_refusal(
      compiled,
      ports.model_http_installations.iter(),
    ).bind(NativeClientModelHttpIssue::preparation_refusal_problem)
    is Some(problem) {
    return Err(
      self.record_compiled_preparation_refusal(
        policy, selection, ports, problem,
      ),
    )
  }
  if reopened is None &&
    file is Some(original) &&
    selection.result_policy is Source &&
    self.file_site_placement is Some(placement) {
    original.bind_dispatch_request(run, placement)
  }
  let managed = match (ports.adopt)(run) {
    Ok(originals) => originals
    Err(CallbackFailed(issue)) => return Err(issue)
    Err(AcquisitionRefused(problem)) => {
      let scope = @host.client_request_authority_scope_cid(selection.request)
      guard reopened is None &&
        policy.site_diagnostic_visibility_current(self, scope) else {
        return Err((ports.refuse)(SourceRefusalAuthority))
      }
      return Err(
        self.record_compiled_preparation_refusal(
          policy, selection, ports, problem,
        ),
      )
    }
    Err(InstallationCapacity(issue)) => {
      guard native_local_source_installation_problem(issue) is Some(problem) else {
        return Err((ports.refuse)(SourceInstallationCapacity(issue)))
      }
      return Err(
        self.record_compiled_preparation_refusal(
          policy, selection, ports, problem,
        ),
      )
    }
  }
  if !allow_source_delegation &&
    reopened is None &&
    managed is Some(_) &&
    file.bind(original => original.prepared_sources()) is Some(sources) {
    let access = self.original_source_read_refusal_before_admission(
      policy, sources,
    )
    if self.require_compiled_source_read(policy, selection, ports, access)
      is Err(issue) {
      return Err(issue)
    }
  }
  if !policy.current_in_original_read(self, Some(selection.request), true) {
    return Err((ports.refuse)(Acceptance(Journal(AuthorizationDenied))))
  }
  Ok(Some({ run, managed, issued_at, reopened: reopened.map(pair => pair.1), }))
}

///|
fn[Failure] NativeLocalJournalCapture::require_compiled_source_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalCompiledRunSelection,
  ports : NativeLocalCompiledRunPorts[Failure],
  access : Result[String?, NativeLocalAdoptionIssue],
) -> Result[Unit, Failure] {
  match access {
    Ok(None) => Ok(())
    Ok(Some(code)) =>
      Err(
        self.record_compiled_preparation_refusal(
          policy,
          selection,
          ports,
          (code, @host.client_submit_problem_classification(code)),
        ),
      )
    Err(issue) => Err((ports.refuse)(ConfigurationPreparation(issue)))
  }
}

///|
fn[Failure] NativeLocalJournalCapture::record_compiled_preparation_refusal(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalCompiledRunSelection,
  ports : NativeLocalCompiledRunPorts[Failure],
  problem : (String, String),
) -> Failure {
  if !ports.selection_current.map(check => check()).unwrap_or(true) {
    return (ports.refuse)(SourceRefusalAuthority)
  }
  (ports.refuse)(
    self.compiled_preparation_refusal_in_original_read(
      policy,
      selection.original,
      problem,
      ports.clock,
    ),
  )
}

///|
/// Keep the selected Submission for disclosure under the current RunRead.
pub fn NativeLocalJournalCapture::compiled_preparation_refusal_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  original : NativeClientSubmittedIntentRecord,
  problem : (String, String),
  clock : () -> Double,
) -> NativeLocalCompiledRunIssue {
  if policy.debug_resume is Some(_) {
    // A parked Run already owns its Submission. Resume cannot replace it
    // with a preparation refusal or disclose a newly computed reason.
    return SourcePreparationRefused(original)
  }
  match
    self.record_local_preparation_refusal_in_original_read(
      policy,
      original,
      problem,
      clock,
      unclaimed=None,
    ) {
    Ok(record) => SourcePreparationRefused(record)
    Err(issue) => SourceRefusalWrite(issue)
  }
}

///|
fn[Failure] NativeLocalJournalCapture::accept_original_compiled_admission(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalCompiledRunSelection,
  ports : NativeLocalCompiledRunPorts[Failure],
  candidate : NativeLocalCompiledAdmission,
  infer_materials : () -> @host.ClientLocalNodeInferFirstWriteMaterials?,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
  file~ : NativeLocalFileRun? = None,
  model_project_source~ : String? = None,
) -> Result[
  (NativeLocalValuesRunDefinition, NativeClientSubmittedIntentRecord)?,
  Failure,
] {
  let { run, managed, issued_at, reopened, } = candidate
  // Model FirstWrite is part of the accepted original. On replay the same
  // admission verifies its materials against the saved Run before any Work.
  if reopened is Some(accepted) &&
    !@host.client_compiled_run_has_infers(run.compiled) {
    return Ok(Some((run, accepted)))
  }
  let materials = infer_materials()
  if reopened is Some(_) && materials is None {
    return Err((ports.refuse)(Acceptance(Journal(CustodyLost))))
  }
  match
    self.accept_local_compiled_run_in_original_read(
      policy,
      selection.original.reference,
      selection.preparation,
      selection.request,
      run.compiled,
      run.definition,
      run.retention,
      issued_at,
      ports.clock,
      managed~,
      infer_materials=materials,
      source_delegation~,
      project_source_selection=match file {
        Some(original) => original.project_source_selection_cid()
        None => model_project_source
      },
      captured_task_materials=file.bind(original => {
        original.dispatch_first_write()
      }),
    ) {
    Ok(outcome) => {
      if file is Some(original) {
        original.finish_dispatch_admission(outcome is AcceptedCompiledRun(_))
      }
      match outcome {
        ObserveWinningRun => Ok(None)
        AcceptedCompiledRun(accepted) => Ok(Some((run, accepted)))
      }
    }
    Err(issue) => Err((ports.refuse)(Acceptance(issue)))
  }
}

///|
priv enum NativeLocalPreparedRun[Output, Work] {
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
/// Keep admission, cancellation and publisher binding on the same original
/// Run. Observing an accepted request issues no second attempt.
async fn[Output, Work, Failure] NativeLocalJournalCapture::prepare_original_local_run(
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
    @host.ClientSourceDelegationOriginal?,
  ) -> Result[Work, Failure],
  special : NativeLocalSpecialRun[Output, Failure]?,
  check_source_refs~ : Bool,
  resident_model_source~ : Bool,
  file~ : NativeLocalFileRun?,
) -> Result[NativeLocalPreparedRun[Output, Work], Failure] noraise {
  let compiled_selection : NativeLocalCompiledRunSelection = {
    original: selection.original,
    preparation: selection.preparation,
    request: selection.request,
    namespace_id: selection.namespace_id,
    result_policy,
  }
  let compiled_ports : NativeLocalCompiledRunPorts[Failure] = {
    clock: ports.clock,
    issue_time: ports.issue_time,
    compile: special.map(original => original.compile).unwrap_or(ports.compile),
    adopt: run => {
      let adopt = special.map(original => original.adopt).unwrap_or(ports.adopt)
      adopt(run).bind(managed => {
        // The scheduled Model Work can lend its completed output only to the
        // terminal Content task bound to that same compilation.
        if special.bind(model => model.infer_materials) is Some(_) &&
          @host.client_compiled_run_serialization(run.compiled) is Some(_) &&
          !(run.compiled.compilation is @host.Tasks(tasks) &&
          native_file_model_content_task(tasks) is Some(_)) {
          return Err(
            CallbackFailed(
              (ports.refuse)(CompiledRun(SourceSerializationUnavailable)),
            ),
          )
        }
        Ok(if result_policy is Source { managed } else { None })
      })
    },
    model_http_installations: special
    .map(original => original.model_http_installations)
    .unwrap_or([][:]),
    selection_current: if special is Some(_) {
      ports.selection_current
    } else {
      None
    },
    refuse: issue => (ports.refuse)(CompiledRun(issue)),
  }
  let infer_materials = special
    .bind(original => original.infer_materials)
    .unwrap_or(() => None)
  let delegation = if check_source_refs ||
    (
      file is Some(_) &&
      self.retained_operator_settings() is Some((settings, _, _)) &&
      !settings.source_acquisition_answering_authorities.is_empty()
    ) {
    policy.source_decision(self, selection.request)
  } else {
    None
  }
  // The answer Read has returned. Keep the reopened Store under the same
  // caller-owned close path as the ordinary first publication.
  let (admitting, opened) = if selection.original.preparation_checkpoint_cid
    is Some(_) {
    guard result_policy is OrdinaryValues(_, _) &&
      special is None &&
      delegation is None &&
      !resident_model_source else {
      return Err(
        (compiled_ports.refuse)(Acceptance(Journal(AuthorizationDenied))),
      )
    }
    let pair = match (ports.open_store)() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let claim = match self.claim_preparation(policy, selection, pair.1) {
      Ok(value) => value
      Err(issue) => return Err((compiled_ports.refuse)(Acceptance(issue)))
    }
    let authoring = match ports.authoring_evidence(prepared) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @publication.run_evidence_value_identity(authoring) ==
      claim.original.material.authoring_cid else {
      return Err((compiled_ports.refuse)(Acceptance(Journal(ChangedIntent))))
    }
    ({ ..policy, preparation_claim: Some(claim), }, Some(pair))
  } else {
    (policy, None)
  }
  let original = match
    self.prepare_original_compiled_admission(
      admitting,
      prepared,
      compiled_selection,
      compiled_ports,
      (compiled, retention, at, reviewer) => {
        with_durable_preparation_hold(
          self.journal_durability(),
          () => {
            (compiled_ports.refuse)(Acceptance(Journal(AuthorizationDenied)))
          },
          () => {
            ports
            .authoring_evidence(prepared)
            .bind(authoring => {
              (ports.open_store)().bind(pair => {
                self
                .hold_run_preparation(
                  policy,
                  compiled_selection,
                  compiled,
                  retention,
                  authoring,
                  at,
                  reviewer,
                  pair.1,
                )
                .map_err(issue => (compiled_ports.refuse)(Acceptance(issue)))
              })
            })
          },
        )
      },
      check_source_refs || resident_model_source,
      file~,
      allow_source_delegation=delegation is Some(_),
    ) {
    Ok(None) => return (ports.observe)().map(value => Observed(value))
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
  }
  let source_delegation = match
    (delegation, original.reopened, original.managed) {
    (Some(decision), None, Some(managed)) =>
      match
        self.authorize_prepared_sources(
          decision,
          prepared,
          selection.request,
          original.run.definition,
          managed,
          check_source_refs,
          file.bind(original => original.prepared_sources()),
        ) {
        Ok(value) => value
        Err(SourceDecisionRefused(problem)) =>
          return Err(
            self.record_compiled_preparation_refusal(
              admitting, compiled_selection, compiled_ports, problem,
            ),
          )
        Err(SourceDecisionOriginal(issue)) =>
          return Err((compiled_ports.refuse)(ConfigurationPreparation(issue)))
      }
    _ => None
  }
  if source_delegation is Some(_) &&
    @host.client_compiled_run_serialization(original.run.compiled) is Some(_) {
    return Err((ports.refuse)(CompiledRun(SourceSerializationUnavailable)))
  }
  let (run, accepted) = match
    self.accept_original_compiled_admission(
      admitting,
      compiled_selection,
      compiled_ports,
      original,
      infer_materials,
      source_delegation~,
      file~,
      model_project_source=special.bind(original => {
        original.model_project_source
      }),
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
      selection,
      ports.selection_current,
      () => {
        match opened {
          Some(pair) => Ok(pair)
          None => (ports.open_store)()
        }
      },
      (operation, store) => {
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
        prepare(run, operation, store, source_delegation)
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
fn[Work, Failure] NativeLocalJournalCapture::prepare_accepted_local_run_publication(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  accepted : NativeClientSubmittedIntentRecord,
  selection : NativeLocalValuesRunSelection,
  selection_current : (() -> Bool)?,
  open_store : () -> Result[
    (NativeLocalStoreOperation, @publication_store.Store),
    Failure,
  ],
  before_publisher : (NativeLocalStoreOperation, @publication_store.Store) -> Result[
    Work,
    Failure,
  ],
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
  let (operation, store) = match open_store() {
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
  let work = match before_publisher(operation, store) {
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
  check_source_refs : Bool
  file : NativeLocalFileWorkInputs[Failure]?
}

///|
pub(all) struct NativeLocalAcceptedExecution {
  run : NativeLocalValuesRunDefinition
  accepted : NativeClientSubmittedIntentRecord
  operation : NativeLocalStoreOperation
  store : @publication_store.Store
  publisher : NativeLocalPublisherBinding
}

///|
pub type NativeLocalAcceptedWork[Output, Failure] = async (
  NativeLocalAcceptedExecution,
) -> Result[Output, Failure] noraise

///|
/// A capability that can park on a checkpoint or publish a captured carrier.
/// It supplies its work, while the Host admits the Run and lends its Store.
pub(all) struct NativeLocalSpecialRun[Output, Failure] {
  source_free_result_policy : (String, String)?
  compile : (@publication.PublicationContract) -> Result[
    @host.ClientRunCompilation,
    Failure,
  ]
  adopt : (NativeLocalValuesRunDefinition) -> Result[
    @local.ClientInstalledManagedRun?,
    NativeLocalRunAdoptionIssue[Failure],
  ]
  infer_materials : (() -> @host.ClientLocalNodeInferFirstWriteMaterials?)?
  model_http_installations : ArrayView[NativeModelHttpInstallation]
  model_project_source : String?
  prepare : (
    NativeLocalValuesRunDefinition,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Result[NativeLocalAcceptedWork[Output, Failure], Failure]
}

///|
// Select the terminal Content family. Its exact checked coordinates and
// Result roots are verified by the existing dedicated Content Graph issuer.
pub fn native_local_terminal_serialization_occurrence(
  prepared : @host.PreparedClientProgram,
) -> (Int32, Int32)? {
  @host.prepared_client_terminal_serialization_occurrence(prepared)
}

///|
pub(all) struct NativeLocalSubmissionProfile {
  source_free : Bool
  special : Bool
}

///|
pub enum NativeLocalInstalledPureInputs {
  Values(@local.ClientLocalRequirements)
  Sources(
    @host.ClientLocalNormalization,
    NativeLocalResidentSourceSettingsOriginal?,
  )
  Model(NativeLocalModelRoute, NativeLocalModelSource?)
  TerminalContent(@host.ClientLocalNormalization)
}

///|
priv struct NativeModelInputOriginal {
  subject : @checked.SourceExecutionSubject
  reference : String
  contract_cid : String
  selected : NativeLocalInputSelection
}

///|
pub struct NativeLocalModelSource {
  declarations : NativeLocalDeclaredFileSources?
  resident : NativeLocalResidentSourceSettingsOriginal?
  site : NativeLocalSiteInventory?
  priv catalog : NativeLocalInputCatalog
  priv inputs : Map[(Int32, Int32), NativeModelInputOriginal]
  priv keyed : NativeLocalSiteKeyedPlan?
  priv approval : ModelApprovalSelection
  priv project : InstalledView?
}

///|
pub fn NativeLocalInstalledPureInputs::profile(
  self : Self,
) -> NativeLocalSubmissionProfile {
  match self {
    Values(_) => { source_free: true, special: false, }
    Model(_, file) => { source_free: file is None, special: true, }
    TerminalContent(_) => { source_free: true, special: true, }
    Sources(_, _) => { source_free: false, special: false, }
  }
}

///|
pub enum NativeLocalInstalledPureInputsIssue {
  SourceUnavailable
  ModelUnavailable
  ModelSourceUnavailable(NativeLocalModelRoute)
  KeyedSourceNotInstalled
  ValuesProfile
  InitialRefusal(
    @local.ClientLocalRequirementsIssue,
    @local.ClientLocalInitialRequirementsRefusal,
  )
  Capacity(@local.ClientLocalRequirementsIssue)
  Unavailable
}

///|
// Only initial admission may record the public problem. A reopened request
// needs the original requirements failure, including its step and work.
fn NativeLocalInstalledPureInputsIssue::requirements(
  cause : @local.ClientLocalRequirementsIssue,
) -> Self {
  match cause.initial_input_refusal() {
    Some(refusal) => InitialRefusal(cause, refusal)
    None => Capacity(cause)
  }
}

///|
fn NativeLocalInputCatalog::model_inputs(
  catalog : Self,
  prepared : @host.PreparedClientProgram,
) -> NativeLocalModelSource? {
  guard native_local_site_keyed_selection(prepared, catalog) is Ok(keyed) else {
    return None
  }
  catalog.model_inputs_with_keyed(prepared, keyed)
}

///|
fn NativeLocalInputCatalog::model_inputs_with_keyed(
  catalog : Self,
  prepared : @host.PreparedClientProgram,
  keyed : (NativeLocalSiteKeyedPlan, NativeLocalInputSelection)?,
) -> NativeLocalModelSource? {
  let inputs : Map[(Int32, Int32), NativeModelInputOriginal] = Map([])
  let mut declarations = None
  let mut selected_project = None
  let mut selected_site = None
  let mut approval = ModelApprovalSelection::NoInput
  let mut selected_engine = None
  guard checked_direct_inputs_match(prepared, (subject, facts) => {
    guard catalog.resolve(facts.source_ref, facts.source_contract_cid)
      is Some(input) else {
      return false
    }
    let position = input.position
    match input.view {
      Some({ owner: Declaration, .. }) => declarations = catalog.files
      Some({ owner: Project, .. }) as selected => selected_project = selected
      Some({ owner: Registered, .. }) => selected_site = catalog.site
      None => {
        guard position is Selected(_, source) &&
          source.profile is EngineProfile(engine) else {
          return false
        }
        selected_engine = Some(engine)
      }
    }
    let coordinates = (subject.stage, subject.input)
    guard !inputs.contains(coordinates) else { return false }
    inputs[coordinates] = {
      subject,
      reference: facts.source_ref,
      contract_cid: facts.source_contract_cid,
      selected: input,
    }
    approval = approval.participating(position)
    true
  }) else {
    return None
  }
  if keyed is Some((_, selected)) {
    guard selected.view is Some(view) && !(selected.position is MissingOriginal) else {
      return None
    }
    match view.owner {
      Declaration => declarations = catalog.files
      Project => selected_project = Some(view)
      Registered => selected_site = catalog.site
    }
    approval = approval.participating(selected.position)
  }
  Some({
    catalog,
    inputs,
    keyed: keyed.map(pair => pair.0),
    declarations,
    project: selected_project,
    site: selected_site,
    approval,
    resident: selected_engine,
  })
}

///|
/// The single-engine optimization requires one owner for every direct View.
/// A mixed request retains the ordinary per-occurrence readers.
fn NativeLocalInputCatalog::direct_engine(
  self : Self,
  prepared : @host.PreparedClientProgram,
) -> NativeLocalResidentSourceSettingsOriginal? {
  guard self.model_inputs(prepared) is Some(binding) &&
    binding.keyed is None &&
    binding.resident is Some(engine) else {
    return None
  }
  for original in binding.inputs.values() {
    let input = original.selected
    guard input.view is None &&
      input.position is Selected(_, source) &&
      source.profile is EngineProfile(original) &&
      physical_equal(original, engine) else {
      return None
    }
  }
  Some(engine)
}

///|
// Determine the acquisition and compute path from one checked Program. File
// and Site use the same graph constraints and the acquired originals supplied
// by the adopted installation. The preparation does not open either Source.
fn select_native_local_source_inputs(
  prepared : @host.PreparedClientProgram,
  installed : NativeLocalInstalledSources?,
  file : NativeLocalDeclaredFileSources?,
  normalization : @host.ClientLocalNormalization?,
  model : NativeLocalModelRoute?,
  site : NativeLocalSiteInventory?,
  project : NativeLocalFileRun,
) -> Result[
  NativeLocalInstalledPureInputs?,
  NativeLocalInstalledPureInputsIssue,
] {
  let catalog = project.input_catalog(file, site, installed)
  let resident = if model is Some(_) {
    None
  } else {
    catalog.direct_engine(prepared)
  }
  let has_source_inventory = file is Some(_) ||
    site is Some(_) ||
    project.has_project_source_inputs() ||
    (
      model is Some(_) &&
      installed is Some(sources) &&
      sources.resident() is Some(_)
    )
  if normalization is Some(normalization) {
    let graph = @host.prepared_client_graph(prepared)
    if @strategy.graph_result_count(graph) > 0 &&
      !@strategy.graph_program_has_effects(graph) &&
      !@host.prepared_client_uses_graph_carrier(prepared) &&
      (
        @host.prepared_client_serialization_occurrences(prepared).is_empty() ||
        (if model is Some(_) {
          @host.checked_client_has_terminal_model_content(graph)
        } else {
          native_local_terminal_serialization_occurrence(prepared) is Some(_)
        })
      ) {
      match model {
        Some(route) =>
          // The Check inventory and this selection both resolve the checked
          // Lookup through keyed_site. Only a known absence is conclusive.
          return match native_local_site_keyed_selection(prepared, catalog) {
            Err(InstalledRun(Unsupported)) => Err(KeyedSourceNotInstalled)
            Ok(keyed) if has_source_inventory =>
              Ok(
                catalog
                .model_inputs_with_keyed(prepared, keyed)
                .map(inputs => Model(route, Some(inputs))),
              )
            _ => Ok(None)
          }
        None if has_source_inventory =>
          return Ok(Some(Sources(normalization, resident)))
        None => ()
      }
    }
  }
  if model is None &&
    resident is Some(original) &&
    (
      @resident.resident_source_compute_shape_supported(prepared) ||
      native_local_terminal_serialization_occurrence(prepared) is Some(_)
    ) {
    guard @host.prepared_client_local_normalization_original(prepared)
      is Some(checked) else {
      return Ok(None)
    }
    return Ok(Some(Sources(checked, Some(original))))
  }
  Ok(None)
}

///|
/// Select the original run's installed engine and quote its requirements on
/// the caller's existing Request. CLI and SDK lend their acquired capabilities.
pub fn NativeLocalJournalCapture::select_original_submission_inputs(
  self : Self,
  prepared : @host.PreparedClientProgram,
  source : NativeLocalInstalledSources?,
  file : NativeLocalDeclaredFileSources?,
  normalization : @host.ClientLocalNormalization?,
  contracts : @local.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  limits : @resources.LedgerLimits,
  model_route~ : NativeLocalModelRoute?,
  use_supplied_runtime_budget~ : Bool,
  source_free_max_work~ : Int32? = None,
  site~ : NativeLocalSiteInventory?,
  project~ : NativeLocalFileRun,
) -> Result[NativeLocalInstalledPureInputs, NativeLocalInstalledPureInputsIssue] {
  let has_sources = @host.prepared_client_has_checked_sources(prepared)
  let model = @host.prepared_client_composed_infer_count(prepared)
    .map(count => count > 0)
    .unwrap_or(false)
  if !@host.client_program_model_runtime_available(
      @strategy.graph_program(@host.prepared_client_graph(prepared)),
      model_route is Some(_),
    ) {
    return Err(ModelUnavailable)
  }
  if has_sources {
    let selected_site = site.filter(_ => {
      project.project_source_selection is Some(_) ||
      source.bind(original => original.https_site()) is Some(_)
    })
    let selected = select_native_local_source_inputs(
      prepared,
      source,
      file,
      normalization,
      if model {
        model_route
      } else {
        None
      },
      selected_site,
      project,
    )
    return match selected {
      Ok(Some(original)) => Ok(original)
      // A description outside the selected original is not proof of absence.
      Err(KeyedSourceNotInstalled) if site is Some(_) &&
        selected_site is None &&
        model_route is Some(route) => Err(ModelSourceUnavailable(route))
      Err(issue) => Err(issue)
      Ok(None) =>
        match model_route {
          Some(route) if model => Err(ModelSourceUnavailable(route))
          _ => Err(SourceUnavailable)
        }
    }
  }
  if model && model_route is Some(route) {
    return Ok(Model(route, None))
  }
  let graph_storage = self.graph_snapshot_store_selected()
  guard native_client_local_values_profile_supported(prepared, graph_storage~) else {
    return Err(ValuesProfile)
  }
  if native_local_terminal_serialization_occurrence(prepared) is Some(_) {
    guard normalization is Some(original) else { return Err(ValuesProfile) }
    return Ok(TerminalContent(original))
  }
  match
    @local.prepare_bounded_source_free_runtime_requirements(
      prepared,
      contracts,
      assets,
      limits,
      use_supplied_runtime_budget~,
      source_free_max_work~,
      graph_storage~,
    ) {
    Ok(Some(requirements)) => Ok(Values(requirements))
    Ok(None) => Err(Unavailable)
    Err(issue) => Err(NativeLocalInstalledPureInputsIssue::requirements(issue))
  }
}

///|
pub enum NativeLocalPurePreparationIssue[Failure] {
  InputsRefused(NativeLocalInstalledPureInputsIssue)
  ConfirmedInputRefusal((String, String))
  ModelPreparation(NativeLocalPureModelPreparationIssue[Failure])
}

///|
pub enum NativeLocalPureModelPreparationIssue[Failure] {
  BeforeAdmission(Failure)
  ConfirmedRefusal(Failure, (String, String))
}

///|
/// Classify Model preparation before allowing an initial admission. Checked
/// Model policy can establish a refusal even without a physical Source.
/// An approved preparation already has an original and cannot record a new
/// initial refusal.
pub fn[Model, Failure] prepare_native_local_pure_submission(
  selected : Result[
    NativeLocalInstalledPureInputs,
    NativeLocalInstalledPureInputsIssue,
  ],
  prepare_model : (
    NativeLocalModelRoute,
    Result[NativeLocalModelSource?, NativeLocalInstalledPureInputsIssue],
  ) -> Result[Model, Failure] raise?,
  confirmed_problem : (Failure) -> (String, String)?,
  approved~ : Bool,
) -> Result[
  (NativeLocalInstalledPureInputs, Model?),
  NativeLocalPurePreparationIssue[Failure],
] raise? {
  let classify = failure => {
    if !approved && confirmed_problem(failure) is Some(problem) {
      ModelPreparation(ConfirmedRefusal(failure, problem))
    } else {
      ModelPreparation(BeforeAdmission(failure))
    }
  }
  match selected {
    Ok(Model(route, source) as inputs) =>
      prepare_model(route, Ok(source))
      .map(model => (inputs, Some(model)))
      .map_err(classify)
    Ok(inputs) => Ok((inputs, None))
    Err(KeyedSourceNotInstalled) if !approved &&
      unsupported_source_plan() is Some(problem) =>
      Err(ConfirmedInputRefusal(problem))
    Err(ModelSourceUnavailable(route) as issue) =>
      match prepare_model(route, Err(issue)) {
        Ok(_) => Err(InputsRefused(issue))
        Err(failure) => Err(classify(failure))
      }
    Err(issue) => Err(InputsRefused(issue))
  }
}

///|
priv enum NativeLocalPureInput[Failure] {
  Values(NativeLocalValuesWorkInputs[Failure])
  File(
    NativeLocalFileWorkInputs[Failure],
    @host.ClientSourceDelegationOriginal?,
  )
}

///|
priv enum NativeLocalRunWork[Output, Failure] {
  Pure(NativeLocalPureInput[Failure])
  Special(NativeLocalAcceptedWork[Output, Failure])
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
  special~ : NativeLocalSpecialRun[Output, Failure]? = None,
  resident_model_source~ : Bool = false,
  values_yield_turn~ : (async () -> Bool noraise)? = None,
  observe_values_failure~ : ((String) -> Unit)? = None,
) -> Result[Output, Failure] noraise {
  let has_sources = @host.prepared_client_has_checked_sources(prepared)
  let (result_policy, prepare) = if special is Some(special) {
    let result_policy = if has_sources {
      NativeLocalCompiledRunPolicy::Source
    } else {
      guard special.source_free_result_policy is Some((cid, wire)) else {
        return Err((ports.refuse)(CompiledRun(ResultPolicyUnavailable)))
      }
      NativeLocalCompiledRunPolicy::SourceFree(cid, wire)
    }
    (
      result_policy,
      (run, operation, store, _) => {
        (special.prepare)(run, operation, store).map(work => {
          NativeLocalRunWork::Special(work)
        })
      },
    )
  } else if has_sources {
    let prepare = (_, _, _, source_delegation) => {
      guard inputs.file is Some(file) &&
        file.original.prepared_sources() is Some(_) else {
        return Err((ports.refuse)(Publication(SourceGeometry)))
      }
      Ok(NativeLocalRunWork::Pure(File(file, source_delegation)))
    }
    (NativeLocalCompiledRunPolicy::Source, prepare)
  } else {
    guard inputs.values is Some(values) else {
      return Err((ports.refuse)(CompiledRun(ResultPolicyUnavailable)))
    }
    let prepare = (_, _, _, _) => Ok(NativeLocalRunWork::Pure(Values(values)))
    (
      OrdinaryValues(values.result_policy_cid, values.result_policy_wire),
      prepare,
    )
  }
  let (run, accepted, operation, store, publisher, work) = match
    self.prepare_original_local_run(
      host,
      policy,
      prepared,
      selection,
      result_policy,
      ports,
      prepare,
      special,
      check_source_refs=inputs.check_source_refs && has_sources,
      resident_model_source~,
      file=if has_sources && special is None {
        inputs.file.map(value => value.original)
      } else {
        None
      },
    ) {
    Ok(Observed(output)) => return Ok(output)
    Ok(Runnable(run, accepted, operation, store, publisher, entry)) =>
      (run, accepted, operation, store, publisher, entry)
    Err(issue) => return Err(issue)
  }
  if @host.client_submitted_intent_execution_profile(accepted.intent) is Debug &&
    policy.debug_resume is None {
    guard work is Pure(Values(physical)) else {
      return Err((ports.refuse)(CompiledRun(CompiledRunUnavailable)))
    }
    let owner = match (physical.borrow_managed)() {
      Ok(Some(owner)) => owner
      Ok(None) =>
        return Err((ports.refuse)(CompiledRun(CompiledRunUnavailable)))
      Err(issue) => return Err(issue)
    }
    return match
      self.park_values_before_start(
        policy, prepared, run, accepted, selection, owner, physical,
      ) {
      Ok(_) => (ports.observe)()
      Err(issue) => Err((ports.refuse)(RetainPolicy(issue)))
    }
  }
  let saved = match work {
    Special(execute) =>
      return execute({ run, accepted, operation, store, publisher, })
    Pure(input) => {
      let published = self.publish_original_local_pure(
        host,
        policy,
        prepared,
        run,
        selection,
        operation,
        store,
        publisher,
        input,
        () => ports.authoring_evidence(prepared),
        () => ports.publication_time(),
        ports.retain,
        issue => (ports.refuse)(Publication(issue)),
        yield_turn=values_yield_turn,
        observe_values_failure~,
      )
      if published is Err(_) && input is File(file, _) {
        // Abandon only an unclaimed entry in its original returned Read.
        file.original.cancel_unclaimed_entry()
      }
      published
    }
  }
  saved.bind(pair => {
    let (state, work_issue) = pair
    (ports.finish)(accepted, state, work_issue)
  })
}
