///|
priv enum InstalledLocalSubmitAuthority {
  AdoptedLocal
  ConfiguredHttps(String, String, () -> Bytes?)
}

///|
priv struct InstalledLocalSubmissionInput {
  mut admitted_intent : @host.ClientSubmittedIntent?
}

///|
fn InstalledLocalSubmissionInput::intent(
  self : Self,
) -> @host.ClientSubmittedIntent {
  self.admitted_intent.unwrap()
}

///|
priv struct InstalledLocalSubmissionReference {
  reference : @installed_host.NativeClientSubmissionReference
  attempt : String
  name : (String, String)?
  restart : InstalledLocalSubmissionRestart?
}

///|
priv struct InstalledLocalSubmissionRestart {
  previous : @installed_host.NativeClientSubmissionReference
  acknowledgement : String
  wire : Json
}

///|
pub type NodeInstalledEngine = @engine.NodeInstalledEngine

///|
pub type NodeInstalledEngineLoader = @engine.NodeInstalledEngineLoader

///|
priv struct InstalledLocalSourcePorts {
  engine : NodeInstalledEngineLoader
  site : @installed_host.NativeLocalSiteSources?
  site_stop : (() -> Unit)?
  site_request : NodeConfiguredHttpsSite
}

///|
priv enum InstalledTerminalContentSave {
  Unpublished
  Unconfirmed
  PublishedContent
}

///|
priv struct InstalledLocalSubmission {
  connection : @host.ClientLocalConnectionLease
  scope : @installed_arena.InstalledLocalRequestScope[
    InstalledLocalSubmissionInput,
  ]
  mut parent : @client.ClientRequestPreparation[InstalledLocalSubmissionInput]?
  mut body : @installed_host.NativeClientSubmittedRequestBody?
  mut entered : Bool
  mut read_metadata : (
    @installed_host.NativeLocalJournalCapture,
    @installed_host.NativeLocalReadMetadata,
  )?
  publication_store : InstalledLocalStoreAccess
  mut managed : @client.ClientInstalledManagedRun?
  mut work : @installed_host.NativeClientValuesWork?
  mut work_failure : @installed_host.NativeClientValuesWorkFailure?
  mut registered_target : @installed_host.NativeLocalRegisteredEffectTarget?
  mut effect_work : @installed_host.NativeLocalFileEffectWork?
  resident : @installed_host.NativeLocalResidentSourceRun
  file : @installed_host.NativeLocalFileRun
  model : InstalledLocalModelOwnership
  mut pending : @local_publication.NativePreparedCapturedRunPublication?
  mut terminal_content : @local_store.CapturedContentCustody?
  mut terminal_save : InstalledTerminalContentSave
  mut preparation_failure : @installed_host.NativeClientValuesPublicationIssue?
  mut contexts : Array[
    @local_publication.NativeCapturedResultPublicationContext,
  ]?
}

///|
pub(all) enum InstalledLocalSubmissionIssue {
  AdmissionStopped
  InvalidInput
  ConfiguredHttpsWrite(@installed_host.NativeLocalConfiguredHttpsWriteIssue)
  Environment
  Configuration
  RequestScope(@installed_arena.InstalledLocalRequestScopeIssue)
  Request(@client.ClientRequestPreparationIssue)
  RequestBody(@resources.PreparationCapacityIssue)
  Intake(@client.ClientRequestPreparationIssue)
  Preparation(@installed_host.NativeClientSubmittedPreparationIssue)
  Compilation(@client.ClientRequestProgramPlanIssue)
  UnsupportedProfile
  Journal(@installed_host.NativeLocalAdoptionIssue)
  DebugControl(@host.ClientCombinedDebugResumeIssue)
  Reference(@installed_host.NativeClientRunJournalIssue)
  StoreOperation(@installed_host.NativeLocalStoreOperationIssue)
  Store(@local_store.NativePublicationStoreIssue)
  Capacity(@client.ClientLocalRequirementsIssue)
  Managed(@client.ClientInstalledManagedRunIssue)
  Publisher(@installed_host.NativeLocalPublisherBindingIssue)
  Work(@installed_host.NativeClientValuesWorkIssue)
  SourceWork(@installed_host.NativeClientSourceWorkIssue)
  ModelWork(@installed_host.NativeClientMockModelIssue)
  ModelCancellationTerminal(@installed_host.NativeLocalAdoptionIssue)
  EffectAcceptance(@installed_host.NativeClientSubmittedEffectMaterialsIssue)
  EffectPlan(@installed_host.NativeLocalFileEffectPlanIssue)
  EffectProposal(@installed_host.NativeLocalEffectProposalIssue)
  EffectFailureUnrecorded(
    @installed_host.NativeLocalFileEffectUnrecordedFailure,
  )
  ModelApproval(@installed_host.NativeLocalModelApprovalIssue)
  ModelRead(@host.ClientModelReadPreparationIssue)
  SourceSave(@installed_host.NativeLocalSourceSavePreparationIssue)
  SourceAcquisitionDeferred
  SourceAcquisitionUnsupported
  FilePreparation(@installed_host.NativeLocalFilePreparationIssue)
  FileWorkPreparation(@installed_host.NativeLocalFileWorkPreparationIssue)
  SourceInstallationCapacity(@resources.LedgerIssue)
  SourcePreparationRefused((String, String))
  Publication(@installed_host.NativeClientValuesPublicationIssue)
  Commit(@local_publication.NativeRunPublicationIssue)
  Observation(@installed_host.NativeLocalObservedRunStateIssue)
  JournalCapacity(@host.ClientJournalEncodingIssue)
  PublicationUnavailable
}

///|
priv suberror InstalledLocalSubmissionStop {
  InstalledLocalSubmissionStop(InstalledLocalSubmissionIssue)
}

///|
fn[T] require_installed_local_submission(
  result : Result[T, InstalledLocalSubmissionIssue],
) -> T raise InstalledLocalSubmissionStop {
  match result {
    Ok(value) => value
    Err(issue) => raise InstalledLocalSubmissionStop(issue)
  }
}

///|
fn InstalledLocalSubmission::close(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  @installed_host.close_original_local_values_children(
    () => self.close_publication(),
    () => self.close_work(),
    () => {
      self
      .close_request()
      .bind(_ => {
        guard self.effect_work is Some(work) else { return Ok(()) }
        match work.close_generated_content() {
          Ok(true) => {
            self.effect_work = None
            Ok(())
          }
          Ok(false) => Err(PublicationUnavailable)
          Err(Review(issue)) => Err(ModelWork(issue))
          Err(_) => Err(PublicationUnavailable)
        }
      })
    },
    () => self.publication_store.close_payload_store(),
    operation=self.publication_store.operation,
    refuse_stop=issue => Journal(issue),
    after_store=() => {
      self.publication_store
      .close_operation()
      .bind(_ => {
        self.file
        .close_request_scope(self.scope, self.managed, () => self.managed = None)
        .map_err(issue => RequestScope(issue))
      })
    },
  ).bind(_ => {
    if self.read_metadata is Some((journal, metadata)) {
      guard journal.return_original_read_metadata(metadata) else {
        return Err(PublicationUnavailable)
      }
      self.read_metadata = None
    }
    Ok(())
  })
}

///|
/// Return the original physical children before releasing their Request,
/// reservation and Store. A failed return leaves the same owner for retry.
async fn InstalledLocalSubmission::close_after_physical_children(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] noraise {
  if self.registered_target is Some(target) {
    if !target.return_targets() {
      return Err(PublicationUnavailable)
    }
    self.registered_target = None
  }
  if self.finish_original_model_transport() is Err(issue) {
    return Err(issue)
  }
  if !self.file.finish_placed_transfer_cleanup() {
    return Err(PublicationUnavailable)
  }
  let carrier = if self.work_failure is Some(failure) &&
    failure.retained_carrier_run_definition() is Some(_) {
    self.publication_store.operation
  } else {
    None
  }
  if carrier is Some(operation) && !operation.journal_route_is_bound() {
    if operation.resume_retained_carrier_journal() is Err(issue) {
      return Err(StoreOperation(issue))
    }
  }
  let closed = self.close()
  if closed is Err(_) &&
    self.work_failure is Some(_) &&
    carrier is Some(operation) &&
    operation.journal_route_is_bound() {
    if operation.suspend_retained_carrier_journal() is Err(issue) {
      return Err(StoreOperation(issue))
    }
  }
  closed
}

///|
fn InstalledLocalSubmission::close_publication(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  if self.terminal_content is Some(_) && self.terminal_save is Unconfirmed {
    return Err(PublicationUnavailable)
  }
  @installed_host.close_original_local_values_publication(
    self.pending,
    false,
    self.preparation_failure,
    self.publication_store.store,
    self.contexts,
    operation=self.publication_store.operation,
  )
  .bind(_ => {
    self.pending = None
    self.preparation_failure = None
    match self.terminal_content {
      None => Ok(())
      Some(content) =>
        @installed_host.return_terminal_content_generation(
          content,
          self.terminal_save is PublishedContent,
        ).map(_ => self.terminal_content = None)
    }
  })
  .map_err(issue => {
    match issue {
      Store(original) => InstalledLocalSubmissionIssue::Store(original)
      Journal(issue) => InstalledLocalSubmissionIssue::Journal(issue)
      Pending | Cancellation(_) => PublicationUnavailable
    }
  })
}

///|
fn InstalledLocalSubmission::close_work(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  try {
    if self.publication_store.operation is Some(operation) {
      require_installed_local_submission(
        operation.retry_scope_cleanup().map_err(issue => StoreOperation(issue)),
      )
      if operation.source_execution_retired() {
        if self.managed is Some(managed) {
          require_installed_local_submission(
            @client.retire_installed_managed_run(managed).map_err(issue => {
              Managed(issue)
            }),
          )
          self.managed = None
        }
      }
    }
    let effect_request = self.effect_work.filter(work => {
      !work.generated_content_pending_return()
    })
    if !self.entered &&
      (
        self.parent is Some(_) ||
        (self.managed is Some(_) && self.scope.retained_execution() is Some(_)) ||
        self.work is Some(_) ||
        self.work_failure is Some(_) ||
        effect_request is Some(_) ||
        self.resident.has_work() ||
        self.file.has_work() ||
        self.model.has_work()
      ) {
      require_installed_local_submission(
        self.scope.enter().map_err(issue => RequestScope(issue)),
      )
      self.entered = true
    }
    if effect_request is Some(work) {
      work.read_lifetime.stop()
      guard self.scope.original_execution() is Some((arena, execution)) else {
        return Err(PublicationUnavailable)
      }
      match
        work.close_request(self.managed, self.model.work, arena~, execution~) {
        Err(Review(issue) | Model(issue)) => return Err(ModelWork(issue))
        Ok(true) =>
          if !work.generated_content_pending_return() {
            self.effect_work = None
          }
        _ => return Err(PublicationUnavailable)
      }
    }
    require_installed_local_submission(self.model.close_work())
    @installed_host.close_original_local_run_work(
      self.resident,
      self.file,
      self.work,
      self.work_failure,
      () => self.work = None,
      () => self.work_failure = None,
      () => Ok(()),
      source_failure => {
        if source_failure && self.entered {
          self.scope
          .leave()
          .map_err(issue => RequestScope(issue))
          .map(_ => self.entered = false)
        } else {
          Ok(())
        }
      },
      PublicationUnavailable,
    ).map(_ => self.file.retire_declarations())
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalSubmission::close_request(
  self : Self,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  try {
    if self.entered {
      require_installed_local_submission(self.model.close_request(self.managed))
      if self.body is Some(body) {
        require_installed_local_submission(
          @installed_host.return_native_client_submitted_request_body(body).map_err(issue => {
              RequestBody(issue)
            },
          ),
        )
        |> ignore
        self.body = None
      }
      require_installed_local_submission(
        @installed_host.close_original_local_values_request_payload(
          self.managed,
          self.parent,
          () => self.managed = None,
        ).map_err(issue => Request(issue)),
      )
      self.parent = None
      // Closing returns the whole loan after leaving the physical scope.
      // Only a request that will reenter needs a new waiting allowance.
      require_installed_local_submission(
        self.scope.leave().map_err(issue => RequestScope(issue)),
      )
      self.entered = false
    }
    self.file
    .finish_model_terminal()
    .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn installed_local_request_input(
  wire : String,
  limits : @source.ParseLimits,
) -> Result[
  (
    @host.ClientSubmittedIntent,
    InstalledLocalSubmissionReference,
    (Int64, Int64),
  ),
  InstalledLocalSubmissionIssue,
] {
  let parsed = @json.parse(wire) catch { _ => return Err(InvalidInput) }
  guard parsed is Object(request) &&
    request.get("submissionRef") is Some(reference) &&
    request.get("attemptRef") is Some(Object(attempt)) &&
    attempt.get("operation") is Some(String("submit")) &&
    attempt.get("attemptId") is Some(String(attempt)) &&
    request.get("intentCid") is Some(String(expected)) else {
    return Err(InvalidInput)
  }
  let envelope : Map[String, Json] = Map([])
  for
    field in [
      "kind", "input", "parameters", "stopBefore", "readOnly", "executionProfile",
    ] {
    if request.get(field) is Some(value) {
      envelope[field] = value
    }
  }
  guard @host.prepare_client_submitted_intent(
      Json::object(envelope).stringify(),
      limits.max_input_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(intent) &&
    @host.client_submitted_intent_cid(intent) == expected else {
    return Err(InvalidInput)
  }
  let restart = match request.get("unresolvedHistory") {
    None => None
    Some(Object(fields) as wire) => {
      guard fields.length() == 2 &&
        fields.get("submissionRef") is Some(original) &&
        fields.get("acknowledgement") is Some(String(acknowledgement)) &&
        @installed_host.admit_native_client_submission_reference(
          original.stringify(),
        )
        is Ok(previous) else {
        return Err(InvalidInput)
      }
      Some({ previous, acknowledgement, wire, })
    }
    Some(_) => return Err(InvalidInput)
  }
  let name = match request.get("requestName") {
    None => None
    Some(String(name)) if restart is None => Some((name, expected))
    _ => return Err(InvalidInput)
  }
  @installed_host.admit_native_client_submission_reference(
    reference.stringify(),
  )
  .map(reference => {
    (
      intent,
      { reference, attempt, name, restart, },
      installed_submission_control_geometry(request),
    )
  })
  .map_err(issue => Reference(issue))
}

///|
// Submission identities and the transport's reply correlation remain live.
// Measure their projection of the already bounded input without including
// the Program again.
fn installed_submission_control_geometry(
  request : Map[String, Json],
) -> (Int64, Int64) {
  let mut units = 1L
  let mut values = 1L
  for
    key in [
      "connection", "submissionRef", "attemptRef", "intentCid", "unresolvedHistory",
      "requestName",
    ] {
    if request.get(key) is Some(value) {
      let (child_units, child_values) = submission_control_value_geometry(
        value,
        connection=key == "connection",
      )
      units += key.length().to_int64() + child_units
      values += child_values
    }
  }
  (units, values)
}

///|
fn submission_control_value_geometry(
  value : Json,
  connection~ : Bool = false,
) -> (Int64, Int64) {
  let mut units = 1L
  let mut values = 1L
  match value {
    Object(fields) =>
      for key, child in fields {
        let (child_units, child_values) = submission_control_value_geometry(
          child,
        )
        units += key.length().to_int64() + child_units
        values += child_values
        // The same six-unit bound fits every admitted connection label.
        if connection &&
          (key == "mode" || key == "owner") &&
          child is String(label) {
          units += (Int32::max(6, label.length()) - label.length()).to_int64()
        }
      }
    Array(items) =>
      for child in items {
        let (child_units, child_values) = submission_control_value_geometry(
          child,
        )
        units += child_units
        values += child_values
      }
    String(text) => units += text.length().to_int64()
    Null | True | False | Number(_, ..) => ()
  }
  (units, values)
}

///|
fn InstalledLocalSubmission::request_source_context(
  self : Self,
  owner : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  scope : String,
  context : @installed_host.NativeLocalAdoptedRequestEnvironment,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  InstalledLocalSubmissionIssue,
] {
  journal
  .registered_effect_request_environment_in_original_read(
    context,
    policy.effect_preparation_visibility(journal),
  )
  .map_err(_ => PublicationUnavailable)
  .bind(context => {
    self.file
    .prepare_adopted_source_context(
      journal,
      runtime,
      context,
      policy,
      scope,
      owner.project_files,
      project_http=owner.project_http,
    )
    .map_err(issue => FilePreparation(issue))
  })
}

///|
async fn InstalledLocalSubmission::prepare(
  self : Self,
  signal : @js_async.AbortSignal?,
  journal : @installed_host.NativeLocalJournalCapture,
  input : InstalledLocalSubmissionInput,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  source : @installed_host.NativeLocalInstalledSources?,
  owner : InstalledLocalRuntime,
  installation : @client.ClientLocalRunInstallationData,
  site : @installed_host.NativeLocalSiteSources?,
) -> Result[
  (
    @installed_host.NativeClientSubmittedPreparation,
    @host.ClientAuthoringContextPreparation?,
    @installed_host.NativeLocalInstalledPureInputs?,
    (String, String)?,
  ),
  InstalledLocalSubmissionIssue,
] noraise {
  try {
    let file_sources = self.file.declared_sources()
    guard self.parent is Some(parent) else { return Err(Configuration) }
    require_installed_local_submission(
      self.scope.enter().map_err(issue => RequestScope(issue)),
    )
    self.entered = true
    let intent = input.intent()
    let rows = installation.source_free.bind(values => values.values_max_rows)
    let checked = match owner.verify_request {
      None =>
        @installed_host.prepare_native_client_authored_request_input(
          parent,
          input,
          intent,
          environment,
          publication,
          verify_request_value_policy=file_sources.map(sources => {
            subject => sources.verify_request_value_policy(subject)
          }),
          values_max_rows=rows,
        )
      Some(callback) => {
        let count = require_installed_local_submission(
          @installed_host.begin_native_client_submitted_request_input(
            parent,
            input,
            intent,
            environment,
            publication,
            true,
            values_max_rows=rows,
          ).map_err(issue => Preparation(issue)),
        )
        for index in 0..<count {
          let subject = @client.request_computation_policy_subject(
            parent, input, environment, index,
          ) catch {
            issue => return Err(Preparation(Request(issue)))
          }
          let verified = match
            installed_request_policy_answer(callback, subject, signal) {
            Ok(answer) => answer
            Err(_) => return Err(Configuration)
          }
          if file_sources.bind(sources => {
              sources.verify_request_value_policy(subject)
            })
            is Some(original) &&
            verified is Some(policy) &&
            policy != original {
            return Err(Configuration)
          }
          @client.bind_request_computation_policy_subject(
            parent, input, environment, index, verified,
          ) catch {
            issue => return Err(Preparation(Request(issue)))
          }
        }
        @client.finish_request_computation_policy_subjects(
          parent, input, environment,
        ) catch {
          issue => return Err(Preparation(Request(issue)))
        }
        @installed_host.finish_native_client_authored_request_input(
          parent, input, intent, environment, publication,
        )
      }
    }
    let (prepared, body, authoring) = require_installed_local_submission(
      checked.map_err(issue => Preparation(issue)),
    )
    self.body = Some(body)
    if @installed_host.native_client_submitted_preparation(prepared)
      is EffectComputation(effect) {
      let model_http = owner.runtime is Some(runtime) &&
        runtime.has_model_http_transport()
      let count = @host.prepared_client_effect_infer_count(effect)
      let selected_models = count is Some(size) &&
        (size == 0 || model_http || journal.sdk_mock_project_selected())
      let selected_write = @host.prepared_client_effect_published_store_selected(
          effect,
        ) ||
        owner.retained
        .map(original => original.has_operator_http_effect())
        .unwrap_or(false) ||
        file_sources
        .map(files => !files.effect_writes.is_empty())
        .unwrap_or(false)
      let installed = selected_models && selected_write
      if !installed {
        return Err(UnsupportedProfile)
      }
      require_installed_local_submission(
        self.scope.leave().map_err(issue => RequestScope(issue)),
      )
      self.entered = false
      return Ok((prepared, None, None, None))
    }
    guard @installed_host.native_client_submitted_preparation(prepared)
      is Computation(program) &&
      authoring is Some((normalization, authoring)) else {
      return Err(UnsupportedProfile)
    }
    let (selected, problem) = match
      journal.select_original_submission_inputs(
        program,
        source,
        file_sources,
        Some(normalization),
        contracts,
        assets,
        installation.request_limits,
        model_installed=owner.has_selected_pure_model(journal),
        use_supplied_runtime_budget=true,
        source_free_max_work=installation.source_free.bind(values => {
          values.max_work
        }),
        site~,
        project=self.file,
      ) {
      Ok(value) => (Some(value), None)
      Err(
        SourceUnavailable
        | ModelUnavailable
        | ModelSourceUnavailable
        | ValuesProfile,
      ) => return Err(UnsupportedProfile)
      Err(Unavailable) => return Err(PublicationUnavailable)
      Err(Capacity(issue)) => {
        guard issue.initial_input_refusal() is Some(refusal) else {
          return Err(Capacity(issue))
        }
        (None, Some(refusal.problem()))
      }
    }
    require_installed_local_submission(
      self.scope.leave().map_err(issue => RequestScope(issue)),
    )
    self.entered = false
    Ok((prepared, Some(authoring), selected, problem))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalSubmission::compile_computation_request(
  self : Self,
  input : InstalledLocalSubmissionInput,
  prepared : @host.PreparedClientProgram,
  journal : @installed_host.NativeLocalJournalCapture,
  contracts : @client.ClientInstalledSequenceContracts,
  terminal_policy~ : (String, String)? = None,
) -> Result[@host.ClientRunCompilation, InstalledLocalSubmissionIssue] {
  guard self.parent is Some(parent) else { return Err(Configuration) }
  self.with_request_preparation(journal, () => {
    @installed_host.compile_original_computation_request(
      parent,
      input,
      prepared,
      contracts,
      self.body,
      body => self.body = body,
      terminal_policy~,
    ).map_err(issue => {
      match issue {
        TerminalResultPolicyRequired => PublicationUnavailable
        TerminalCompilation(cause) =>
          installed_local_terminal_request_issue(cause)
        ValuesCompilation(Limits(cause) | Plan(cause)) => Compilation(cause)
        ValuesCompilation(Run(cause)) => Managed(cause)
      }
    })
  })
}

///|
fn[T] InstalledLocalSubmission::with_request_scope(
  self : Self,
  prepare : () -> T,
) -> Result[T, InstalledLocalSubmissionIssue] {
  self.scope
  .enter()
  .map_err(issue => RequestScope(issue))
  .bind(_ => {
    self.entered = true
    let prepared = prepare()
    self.scope
    .leave()
    .map_err(issue => RequestScope(issue))
    .map(_ => {
      self.entered = false
      prepared
    })
  })
}

///|
fn[T] InstalledLocalSubmission::with_request_preparation(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  prepare : () -> Result[T, InstalledLocalSubmissionIssue],
) -> Result[T, InstalledLocalSubmissionIssue] {
  journal
  .with_original_request_execution(
    () => self.scope.enter().map(_ => self.entered = true),
    prepare,
    () => self.scope.leave().map(_ => self.entered = false),
  )
  .map_err(installed_local_request_preparation_scope_issue)
  .bind(result => {
    let (prepared, returned) = result
    let must_return = returned is Err(LeavePreparation(_)) ||
      prepared is Err(SourceInstallationCapacity(_))
    let returned = returned.map_err(
      installed_local_request_preparation_scope_issue,
    )
    if must_return {
      returned.bind(_ => prepared)
    } else {
      prepared.bind(value => returned.map(_ => value))
    }
  })
}

///|
fn installed_local_request_preparation_scope_issue(
  issue : @installed_host.NativeLocalRequestPreparationScopeIssue[
    @installed_arena.InstalledLocalRequestScopeIssue,
  ],
) -> InstalledLocalSubmissionIssue {
  match issue {
    SuspendPreparation(cause) | ResumePreparation(cause) => Journal(cause)
    EnterPreparation(cause) | LeavePreparation(cause) => RequestScope(cause)
  }
}

///|
fn installed_local_held_outcome(
  journal : @installed_host.NativeLocalJournalCapture,
  reference : Json,
  record : @installed_host.NativeClientSubmittedIntentRecord,
) -> Result[Json, String] {
  guard journal.journal_durability() is Some(durability) &&
    record.held_request(durability~) is Some(held) else {
    return Err("ClientHostFailure")
  }
  Ok({
    "kind": "held",
    "submissionRef": reference,
    "intentCid": @host.client_submitted_intent_cid(
      @installed_host.native_client_submitted_intent(record),
    ),
    "held": held,
  })
}

///|
fn installed_local_held_reply(
  journal : @installed_host.NativeLocalJournalCapture,
  record : @installed_host.NativeClientSubmittedIntentRecord,
  submitted : InstalledLocalSubmissionReference,
  kind : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted.reference),
  ) catch {
    _ => return Err(InvalidInput)
  }
  // The same held projection is used at submit and on a cold lookup.
  installed_local_held_outcome(journal, reference, record)
  .map_err(_ => PublicationUnavailable)
  .map(outcome => installed_local_submit_reply(submitted, kind, outcome))
}

///|
fn installed_local_ready_reply(
  journal : @installed_host.NativeLocalJournalCapture,
  admitted : @installed_host.NativeClientSubmittedRunAdmission,
  submitted : InstalledLocalSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  namespace_id : String,
  scope : String,
  kind : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  installed_local_ready_outcome(
    journal,
    admitted,
    submitted.reference,
    intent,
    namespace_id,
    scope,
  ).map(outcome => installed_local_submit_reply(submitted, kind, outcome))
}

///|
fn installed_local_submit_reply(
  submitted : InstalledLocalSubmissionReference,
  kind : String,
  outcome : Json,
) -> String {
  if submitted.restart is Some(restart) && outcome is Object(fields) {
    fields["unresolvedHistory"] = restart.wire
  }
  if submitted.name is Some((name, intent_cid)) {
    return (
      {
        "kind": "observed",
        "requestName": name,
        "intentCid": intent_cid,
        "attemptRef": { "operation": "submit", "attemptId": submitted.attempt },
        "outcome": outcome,
      } : Json).stringify()
  }
  let reply : Json = {
    "kind": kind,
    "attemptRef": { "operation": "submit", "attemptId": submitted.attempt },
    "outcome": outcome,
  }
  reply.stringify()
}

///|
fn installed_local_submit_conflict(
  submitted : InstalledLocalSubmissionReference,
  intent_cid : String,
  reason : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  let attempt : Json = { "operation": "submit", "attemptId": submitted.attempt }
  if submitted.name is Some((name, _)) {
    guard reason == "intent" else { return Err(InvalidInput) }
    let reply : Json = {
      "kind": "conflict",
      "reason": reason,
      "attemptRef": attempt,
      "requestName": name,
      "intentCid": intent_cid,
    }
    return Ok(reply.stringify())
  }
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted.reference),
  ) catch {
    _ => return Err(InvalidInput)
  }
  let reply : Json = {
    "kind": "conflict",
    "reason": reason,
    "attemptRef": attempt,
    "submissionRef": reference,
    "intentCid": intent_cid,
  }
  Ok(reply.stringify())
}

///|
fn installed_local_submit_capacity_refusal(
  submitted : InstalledLocalSubmissionReference,
  intent_cid : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted.reference),
  ) catch {
    _ => return Err(InvalidInput)
  }
  let reply : Json = {
    "kind": "refused",
    "attemptRef": { "operation": "submit", "attemptId": submitted.attempt },
    "submissionRef": reference,
    "intentCid": intent_cid,
    "guarantee": "attempt_uncommitted_unconsumed",
    "reason": "admission_capacity",
  }
  Ok(reply.stringify())
}

///|
fn installed_local_record_preparation_refusal(
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  original : @installed_host.NativeClientSubmittedIntentRecord,
  submitted : InstalledLocalSubmissionReference,
  scope : String,
  problem : (String, String),
) -> Result[String, InstalledLocalSubmissionIssue] {
  journal
  .record_local_preparation_refusal_in_original_read(
    policy,
    original,
    problem,
    () => @env.now().to_double(),
  )
  .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
  .bind(record => {
    installed_local_preparation_failed_reply(
      journal, policy, scope, record, submitted, "recorded",
    )
  })
}

///|
fn installed_local_preparation_failed_reply(
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  scope : String,
  record : @installed_host.NativeClientSubmittedIntentRecord,
  submitted : InstalledLocalSubmissionReference,
  kind : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  guard @installed_host.native_client_submitted_preparation_problem(record)
    is Some(problem) &&
    journal.require_submitted_run_read_in_original_read(policy, scope) is Ok(_) else {
    return Err(PublicationUnavailable)
  }
  installed_local_preparation_problem_reply(
    submitted,
    @installed_host.native_client_submitted_intent(record),
    problem,
    kind,
    phase=@installed_host.native_client_submitted_preparation_refusal_phase(
      record,
    ),
  )
}

///|
fn installed_local_preparation_problem_reply(
  submitted : InstalledLocalSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  problem : (String, String),
  kind : String,
  phase~ : String = "preparation_failed",
) -> Result[String, InstalledLocalSubmissionIssue] {
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted.reference),
  ) catch {
    _ => return Err(InvalidInput)
  }
  Ok(
    installed_local_submit_reply(
      submitted,
      kind,
      installed_local_preparation_problem_outcome(
        reference,
        intent,
        problem,
        phase~,
      ),
    ),
  )
}

///|
fn installed_local_ready_outcome(
  journal : @installed_host.NativeLocalJournalCapture,
  admitted : @installed_host.NativeClientSubmittedRunAdmission,
  submitted : @installed_host.NativeClientSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  namespace_id : String,
  scope : String,
) -> Result[Json, InstalledLocalSubmissionIssue] {
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted),
  ) catch {
    _ => return Err(InvalidInput)
  }
  let run = @installed_host.native_client_submitted_run_definition_cid(admitted)
  let revision = @installed_host.native_client_submitted_run_admission_revision(
    admitted,
  )
  guard journal.journal_durability() is Some(durability) else {
    return Err(PublicationUnavailable)
  }
  @host.client_run_admission(namespace_id, scope, run, revision, durability~)
  .map(admission => {
    let reply : Json = {
      "kind": "ready",
      "submissionRef": reference,
      "intentCid": @host.client_submitted_intent_cid(intent),
      "admission": admission,
    }
    reply
  })
  .map_err(_ => PublicationUnavailable)
}

///|
fn installed_local_observe_accepted_reply(
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  submitted : InstalledLocalSubmissionReference,
  input : InstalledLocalSubmissionInput,
  namespace_id : String,
  scope : String,
  now : Double,
  kind~ : String = "already_satisfied",
  defer_recovery~ : Bool = false,
  retain_admission~ : (@installed_host.NativeClientSubmittedRunAdmission) -> Unit = _ => {
    ()
  },
) -> Result[String?, InstalledLocalSubmissionIssue] {
  let (principal, connection) = policy.subjects()
  match
    journal.lookup_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      submitted.reference,
      now,
      https_write=policy.configured_https_write().map(pair => pair.1),
      namespace_id=Some(namespace_id),
    ) {
    Ok(Submitted(record)) => {
      let history = submitted.restart.map(restart => {
        (
          @installed_host.native_client_submission_reference_wire(
            restart.previous,
          ),
          restart.acknowledgement,
        )
      })
      guard @installed_host.native_client_submitted_restart_history(record) ==
        history else {
        return installed_local_submit_conflict(
          submitted,
          @host.client_submitted_intent_cid(input.intent()),
          "restart_decision",
        ).map(value => Some(value))
      }
      let intent = @installed_host.native_client_submitted_intent(record)
      if @host.client_submitted_intent_cid(intent) !=
        @host.client_submitted_intent_cid(input.intent()) {
        return installed_local_submit_conflict(
          submitted,
          @host.client_submitted_intent_cid(input.intent()),
          "intent",
        ).map(value => Some(value))
      }
      if defer_recovery {
        match
          journal.resume_retained_submission_in_original_read(
            record,
            scope,
            principal,
            connection,
            https_write=policy.configured_https_write().map(pair => pair.1),
          ) {
          Ok(true) => return Ok(None)
          Ok(false) => ()
          Err(issue) => return Err(Journal(issue))
        }
      }
      match @installed_host.native_local_submission_record_phase(record) {
        HeldPreparation =>
          installed_local_held_reply(journal, record, submitted, kind).map(value => {
            Some(value)
          })
        PreparationRefused(_, _) =>
          installed_local_preparation_failed_reply(
            journal, policy, scope, record, submitted, kind,
          ).map(value => Some(value))
        AlreadyAdmitted(admission) =>
          installed_local_ready_reply(
            journal, admission, submitted, intent, namespace_id, scope, kind,
          ).map(value => {
            retain_admission(admission)
            Some(value)
          })
        AwaitingAdmission => Ok(None)
      }
    }
    Ok(_) => Ok(None)
    Err(issue) => Err(Journal(issue))
  }
}

///|
fn InstalledLocalSubmission::adopt_run(
  self : Self,
  input : InstalledLocalSubmissionInput,
  journal : @installed_host.NativeLocalJournalCapture,
  contracts : @client.ClientInstalledSequenceContracts,
  request : @host.ClientRequestIdentity,
  selected : @installed_host.NativeLocalValuesRunDefinition,
  prepare_capture : ((
    @client.ClientRequestPreparation[InstalledLocalSubmissionInput],
    @installed_host.NativeLocalValuesRunDefinition,
  ) -> Result[
    @client.ClientInstalledManagedCapturePlan?,
    InstalledLocalSubmissionIssue,
  ])?,
  source_free_max_work~ : Int32? = None,
) -> Result[@client.ClientInstalledManagedRun, InstalledLocalSubmissionIssue] {
  guard self.parent is Some(parent) else { return Err(Configuration) }
  self.with_request_preparation(journal, () => {
    try {
      let whole_plan = if prepare_capture is Some(prepare) {
        let plan = require_installed_local_submission(prepare(parent, selected))
        guard self.body is Some(_) else {
          raise InstalledLocalSubmissionStop(Configuration)
        }
        plan
      } else {
        None
      }
      let original = require_installed_local_submission(
        selected
        .adopt_computation_request(
          parent,
          input,
          contracts,
          request,
          prepare_capture is Some(_) && whole_plan is None,
          self.body,
          () => self.body = None,
          whole_plan~,
          source_free_max_work~,
        )
        .map_err(installed_local_computation_request_issue),
      )
      self.managed = Some(original)
      self.parent = None
      Ok(original)
    } catch {
      InstalledLocalSubmissionStop(issue) => Err(issue)
    }
  })
}

///|
fn installed_local_computation_request_issue(
  issue : @installed_host.NativeLocalComputationRequestIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    ComputationTerminalRequest(cause) =>
      installed_local_terminal_request_issue(cause)
    ComputationCaptureRequest(BodyReturn(cause)) => RequestBody(cause)
    ComputationCaptureRequest(Run(cause)) => Managed(cause)
    ComputationValuesRequest(
      Limits(cause)
      | Plan(@client.Preparation(_) as cause),
    ) => Compilation(cause)
    ComputationValuesRequest(Plan(_)) => PublicationUnavailable
    ComputationValuesRequest(Run(cause)) => Managed(cause)
  }
}

///|
async fn InstalledLocalSubmission::run_computation(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  owner : InstalledLocalRuntime,
  root_primitives : @local_filesystem.LocalRootPrimitives,
  runtime_assets : (
    @host.ClientLocalProductAssets,
    @client.ClientInstalledSequenceContracts,
  ),
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  submitted : InstalledLocalSubmissionReference,
  preparation : @installed_host.NativeClientSubmittedPreparation,
  authoring : @host.ClientAuthoringContextPreparation?,
  selected : @installed_host.NativeLocalInstalledPureInputs?,
  environment : @checked.CheckEnvironment,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings]?,
  physical : InstalledLocalSourcePorts,
  yield_turn : async () -> Bool noraise,
  scope : String,
  now : Double,
  input_problem~ : (String, String)? = None,
  approved_preparation~ : @installed_host.NativeLocalApprovedPreparation? = None,
  adopted_sources~ : @installed_host.NativeLocalInstalledSources? = None,
) -> Result[String, InstalledLocalSubmissionIssue] noraise {
  guard @values.epoch_milliseconds_timestamp(now.to_int64())
    is Some(observed_at) else {
    return Err(Configuration)
  }
  let (principal, connection) = policy.subjects()
  let https_write = policy.configured_https_write().map(pair => pair.1)
  try {
    let outcome = journal.begin_prepared_local_submission(
      {
        authority: AdoptedPolicy(policy, {
          name: submitted.name.map(pair => pair.0),
          restart: submitted.restart.map(restart => {
            (restart.previous, restart.acknowledgement)
          }),
        }),
        scope,
        reference: submitted.reference,
        preparation,
        intent: input.intent(),
        preparing_attempt: (installation.namespace_id, submitted.attempt),
      },
      () => now,
      {
        clock: () => {
          @values.epoch_milliseconds_timestamp(
            @env.now().reinterpret_as_int64(),
          ).unwrap_or("")
        },
        bind_publisher: (request, definition) => {
          self.publication_store
          .open(runtime, journal, installation, root_primitives)
          .bind(store => {
            guard self.publication_store.operation is Some(operation) else {
              return Err(Configuration)
            }
            host
            .bind_original_run_publisher(
              operation,
              principal,
              connection,
              request,
              definition,
              policy.run_installation_name(),
              store,
              sdk_policy=Some(policy),
            )
            .map_err(issue => Publisher(issue))
          })
        },
        read_error: issue => Journal(issue),
        save_error: issue => Journal(issue),
      },
      approved_preparation~,
      preparation_refusal=input_problem.map(problem => {
        @installed_host.InitialInput(policy, problem)
      }),
    )
    let name_reply = selected => {
      installed_local_named_existing_reply(
        journal, policy, submitted, scope, selected,
      ).bind(reply => {
        match reply {
          Some(value) => Ok(value)
          None => Err(PublicationUnavailable)
        }
      })
    }
    let original = match outcome {
      Ok(PrepareRun(record)) => record
      Ok(ExistingPreparation(record)) =>
        return installed_local_held_reply(
          journal, record, submitted, "already_satisfied",
        )
      Ok(ExistingRun(existing, reference, _)) =>
        return installed_local_ready_reply(
          journal,
          existing,
          { ..submitted, reference, },
          input.intent(),
          installation.namespace_id,
          scope,
          "already_satisfied",
        )
      Ok(RefusedPreparation(record, fresh)) =>
        return installed_local_preparation_failed_reply(
          journal,
          policy,
          scope,
          record,
          submitted,
          if fresh {
            "recorded"
          } else {
            "already_satisfied"
          },
        )
      Ok(ExistingName(selected)) => return name_reply(Ok(selected))
      Err(Recording(issue)) if submitted.name is Some(_) =>
        return name_reply(Err(issue))
      Err(Recording(Journal(Journal(ChangedIntent)))) =>
        return installed_local_submit_conflict(
          submitted,
          @host.client_submitted_intent_cid(input.intent()),
          "intent",
        )
      Err(Recording(Authority)) => return Err(PublicationUnavailable)
      Err(Recording(JournalCapacity(CapacityExceeded))) =>
        return installed_local_submit_capacity_refusal(
          submitted,
          @host.client_submitted_intent_cid(input.intent()),
        )
      Err(Recording(JournalCapacity(issue))) =>
        return Err(JournalCapacity(issue))
      Err(Recording(Journal(issue)) | Refusal(issue)) =>
        return Err(Journal(issue))
      Err(Recovery(issue)) => return Err(issue)
    }
    let reference = @installed_host.native_client_submitted_intent_reference(
      original,
    )
    let submitted = { ..submitted, reference, }
    if @installed_host.native_client_submitted_preparation(preparation)
      is EffectComputation(effect) {
      return self.run_file_effect(
        journal,
        runtime,
        host,
        owner,
        configured.unwrap_or([][:]),
        root_primitives,
        runtime_assets.1,
        policy,
        installation,
        input,
        SubmittedEffect(submitted, original),
        physical,
        adopted_sources,
        preparation,
        effect,
        environment,
        scope,
        observed_at,
        now,
      )
    }
    guard @installed_host.native_client_submitted_preparation(preparation)
      is Computation(prepared) &&
      authoring is Some(authoring) else {
      return Err(Configuration)
    }
    guard @installed_host.prepare_native_local_values_submission_identity(
        prepared, scope, reference,
      )
      is Ok(request) else {
      return Err(PublicationUnavailable)
    }
    let observe_accepted = () => {
      installed_local_observe_accepted_reply(
        journal,
        policy,
        submitted,
        input,
        installation.namespace_id,
        scope,
        @env.now().to_double(),
      ).bind(reply => {
        match reply {
          Some(value) => Ok(value)
          None => Err(PublicationUnavailable)
        }
      })
    }
    let cooperative_read = registration => {
      @engine.installed_engine_read(physical.engine, registration)
    }
    let model = if selected is Some(Model(source)) {
      let site_readers = if source is Some(SiteModelSource(site)) {
        Some(
          self.file.request_source_readers(
            adopted_sources,
            journal,
            Some(site),
            declarations=self.file.declared_sources(),
            cooperative=Some(cooperative_read),
          ),
        )
      } else {
        None
      }
      match
        self.prepare_original_model_request(
          journal,
          runtime,
          owner,
          configured.unwrap_or([][:]),
          environment,
          input,
          prepared,
          runtime_assets.1,
          source,
          cooperative_read,
          site_readers,
        ) {
        Ok(value) => Some(value)
        Err(ModelWork(Transport(cause)) as issue) => {
          guard cause.preparation_refusal_problem() is Some(problem) else {
            return Err(issue)
          }
          return installed_local_record_preparation_refusal(
            journal, policy, original, submitted, scope, problem,
          )
        }
        Err(issue) => return Err(issue)
      }
    } else {
      None
    }
    let file_input = fn(
      normalization : @host.ClientLocalNormalization,
      stop : (() -> Unit)?,
    ) -> @installed_host.NativeLocalFileWorkInputs[
      InstalledLocalSubmissionIssue,
    ] {
      {
        normalization,
        stop,
        yield_turn,
        original: self.file,
        prepare: (run, publisher) => {
          guard self.managed is Some(managed) &&
            self.file.prepared_sources() is Some(file_sources) &&
            self.publication_store.operation is Some(operation) else {
            return Err(Configuration)
          }
          host.prepare_managed_file_work_entry(
            operation,
            principal,
            connection,
            request,
            prepared,
            run.compiled,
            run.definition,
            managed,
            publisher,
            file_sources,
            self.file,
            work => {
              self.with_request_preparation(journal, () => {
                work().map_err(issue => {
                  RequestScope(@installed_arena.Execution(issue))
                })
              })
            },
            issue => FileWorkPreparation(issue),
          )
        },
      }
    }
    let prepare_sources = fn(
      contracts : @client.ClientInstalledSequenceContracts,
      readers : @installed_host.NativeLocalRequestSourceReaders,
    ) {
      (parent, run) => {
        self.file.prepare_compiled_request(
          parent,
          input,
          prepared,
          request,
          run,
          contracts,
          readers,
          () => runtime.query_contract_assets().map_err(_ => Environment),
          issue => {
            match issue {
              ResidentInstallationCapacity(original) =>
                SourceInstallationCapacity(original)
              AcquisitionDeferred => SourceAcquisitionDeferred
              AcquisitionUnsupported => SourceAcquisitionUnsupported
              _ => FilePreparation(issue)
            }
          },
        )
      }
    }
    let prepared_inputs : (
      @client.ClientInstalledSequenceContracts,
      ((
        @client.ClientRequestPreparation[InstalledLocalSubmissionInput],
        @installed_host.NativeLocalValuesRunDefinition,
      ) -> Result[
        @client.ClientInstalledManagedCapturePlan?,
        InstalledLocalSubmissionIssue,
      ])?,
      @installed_host.NativeLocalPureRunInputs[InstalledLocalSubmissionIssue],
    ) = match selected {
      Some(Model(_) | TerminalContent(_)) =>
        (runtime_assets.1, None, { values: None, resident: None, file: None, })
      None => return Err(UnsupportedProfile)
      Some(Values(requirements)) => {
        let (assets, contracts) = match
          journal.runtime_submission_assets_in_original_read(
            reference,
            preparation,
            1000,
            https_write~,
          ) {
          Ok(Accepted) => return observe_accepted()
          Ok(Pending(Some(original))) => original
          Ok(Pending(None)) => return Err(Environment)
          Err(issue) => return Err(Journal(issue))
        }
        let inputs : @installed_host.NativeLocalValuesWorkInputs[
          InstalledLocalSubmissionIssue,
        ] = {
          result_policy_cid: "sha256:" +
          @sha.hex(@utf8.encode(assets.result_policy)),
          result_policy_wire: assets.result_policy,
          installed_contracts: contracts,
          values_body: assets.values,
          fragment_body: Some(assets.fragment),
          ordered_body: assets.ordered,
          requirements: Some(requirements),
          borrow_managed: () => {
            guard self.managed is Some(managed) else {
              return Err(Configuration)
            }
            Ok(Some(managed))
          },
          retain_work: opened => {
            match opened {
              Ok(work) => self.work = Some(work)
              Err(issue) => self.work_failure = Some(issue)
            }
          },
        }
        (contracts, None, { values: Some(inputs), resident: None, file: None, })
      }
      Some(Resident(source)) => {
        guard journal.managed_root_path_in_original_read() is Ok(Some(root)) &&
          @host.prepared_client_local_normalization_original(prepared)
          is Some(normalization) else {
          return Err(Environment)
        }
        let (_, contracts) = runtime_assets
        let registration = source.engine_registration()
        let read = cooperative_read(registration)
        let readers = self.file.request_source_readers(
          adopted_sources,
          journal,
          None,
          declarations=self.file.declared_sources(),
          cooperative=Some(cooperative_read),
          compute_engine=installation.compute_engine,
          cooperative_compute=Some(registration => {
            @engine.installed_engine_compute(physical.engine, registration)
          }),
        )
        let (configuration, installations) = require_installed_local_submission(
          source
          .cooperative_bindings(root, read, contracts)
          .map_err(issue => SourceWork(issue)),
        )
        let inputs : @installed_host.NativeLocalResidentWorkInputs[
          InstalledLocalSubmissionIssue,
        ] = {
          installations,
          prepare: (run, operation, _, source_delegation) => {
            guard self.managed is Some(managed) else {
              return Err(Configuration)
            }
            host
            .prepare_original_cooperative_resident_source_work(
              operation,
              principal,
              connection,
              request,
              prepared,
              run.compiled,
              run.definition,
              managed,
              configuration,
              installations,
              https_write~,
              source_delegation~,
              catalog_sources=self.file.prepared_catalog_queries(),
            )
            .map_err(issue => SourceWork(issue))
          },
          compute: Some(
            @engine.installed_engine_compute(physical.engine, registration),
          ),
          original: self.resident,
        }
        (
          contracts,
          Some(prepare_sources(contracts, readers)),
          {
            values: None,
            resident: Some(inputs),
            file: Some(file_input(normalization, None)),
          },
        )
      }
      Some(Sources(normalization)) => {
        let (_, contracts) = runtime_assets
        let readers = self.file.request_source_readers(
          adopted_sources,
          journal,
          physical.site,
          declarations=self.file.declared_sources(),
          cooperative=Some(cooperative_read),
          compute_engine=installation.compute_engine,
          cooperative_compute=Some(registration => {
            @engine.installed_engine_compute(physical.engine, registration)
          }),
        )
        (
          contracts,
          Some(prepare_sources(contracts, readers)),
          {
            values: None,
            resident: None,
            file: Some(
              file_input(
                normalization,
                physical.site.bind(_ => physical.site_stop),
              ),
            ),
          },
        )
      }
    }
    let (contracts, prepare_capture, inputs) = prepared_inputs
    let selection : @installed_host.NativeLocalValuesRunSelection = {
      original,
      attempt: submitted.attempt,
      preparation,
      request,
      namespace_id: installation.namespace_id,
      result_payload_bytes: installation.result_payload_bytes,
      installation_name: policy.run_installation_name(),
      sdk_policy: Some(policy),
    }
    let ports : @installed_host.NativeLocalValuesRunPorts[
      String,
      InstalledLocalSubmissionIssue,
    ] = {
      issue_time: observed_at,
      clock: () => @env.now().to_double(),
      compile: _ => {
        let terminal_policy = if @installed_host.native_local_terminal_serialization_occurrence(
            prepared,
          )
          is Some(_) {
          let wire = runtime_assets.0.result_policy
          Some(("sha256:" + @sha.hex(@utf8.encode(wire)), wire))
        } else {
          None
        }
        self.compile_computation_request(
          input,
          prepared,
          journal,
          contracts,
          terminal_policy~,
        )
      },
      adopt: run => {
        self
        .adopt_run(
          input,
          journal,
          contracts,
          request,
          run,
          prepare_capture,
          source_free_max_work=installation.source_free.bind(values => {
            values.max_work
          }),
        )
        .map(managed => Some(managed))
        .map_err(issue => {
          match issue {
            SourceInstallationCapacity(original) =>
              InstallationCapacity(original)
            SourceAcquisitionDeferred => AcquisitionDeferred
            SourceAcquisitionUnsupported => AcquisitionUnsupported
            _ => CallbackFailed(issue)
          }
        })
      },
      observe: observe_accepted,
      selection_current: None,
      open_store: () => {
        self.publication_store
        .open(
          runtime,
          journal,
          installation,
          root_primitives,
          execution?=self.scope.retained_execution(),
        )
        .bind(store => {
          match self.publication_store.operation {
            Some(operation) => Ok((operation, store))
            None => Err(Configuration)
          }
        })
      },
      before_publisher: None,
      authoring: Some(authoring),
      retain: stage => {
        self.retain_publication_stage(stage)
        if stage is ObservedCapacityFailure(_) && model is None {
          self.model.submitted_capacity_reply = Some(observe_accepted())
        }
      },
      finish: (accepted, _, _) => {
        guard @installed_host.native_client_submitted_run_admission(accepted)
          is Some(admitted) else {
          return Err(PublicationUnavailable)
        }
        installed_local_ready_reply(
          journal,
          admitted,
          submitted,
          input.intent(),
          installation.namespace_id,
          scope,
          "recorded",
        )
      },
      refuse: issue => {
        match issue {
          CompiledRun(original) =>
            match original {
              PolicyPreparation(issue)
              | ConfigurationPreparation(issue)
              | SourceRefusalWrite(issue)
              | Acceptance(issue) => Journal(issue)
              SourceInstallationCapacity(issue) =>
                SourceInstallationCapacity(issue)
              SourcePreparationRefused(problem) =>
                SourcePreparationRefused(problem)
              SourceRefusalAuthority =>
                Journal(@installed_host.Journal(AuthorizationDenied))
              EffectCompilation
              | CompiledRunUnavailable
              | SourceSerializationUnavailable
              | ResultPolicyUnavailable
              | DefinitionUnavailable => UnsupportedProfile
              RetentionUnavailable => PublicationUnavailable
            }
          RetainPolicy(original) | CancellationBinding(original) =>
            Journal(original)
          Authority => Journal(@installed_host.Journal(AuthorizationDenied))
          Publisher(original) => Publisher(original)
          Authoring => PublicationUnavailable
          Publication(original) => self.publication_issue(original)
          CancellationInstallation => PublicationUnavailable
        }
      },
    }
    let special = if selected is Some(TerminalContent(normalization)) {
      Some(
        self.original_terminal_content_execution(
          journal,
          prepared,
          normalization,
          input,
          contracts,
          runtime_assets.0.result_policy,
          selection,
          ports,
        ),
      )
    } else {
      model.map(model => {
        self.original_model_execution(
          host,
          journal,
          policy,
          prepared,
          input,
          submitted,
          selection,
          model,
          installation.store_record_bytes,
          contracts,
          runtime_assets.0,
          ports,
          yield_turn,
        )
      })
    }
    let result = journal.run_original_local_work(
      host,
      policy,
      prepared,
      selection,
      ports,
      inputs,
      special~,
      resident_model_source=selected
        is Some(Model(Some(ResidentModelSource(_)))),
      values_yield_turn=Some(yield_turn),
      observe_values_failure=owner.run_observer.bind(observer => {
        observer.values_failure()
      }),
    )
    if result is Ok(_) {
      self.model.publish_evaluation()
    }
    match result {
      Err(SourcePreparationRefused(problem)) => {
        guard journal.require_submitted_run_read_in_original_read(policy, scope)
          is Ok(_) else {
          return Err(PublicationUnavailable)
        }
        installed_local_preparation_problem_reply(
          submitted,
          input.intent(),
          problem,
          "recorded",
        )
      }
      _ => result
    }
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalSubmission::publication_issue(
  self : Self,
  issue : @installed_host.NativeLocalValuesExecutionPublicationIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    BusinessEntry(original) | BusinessReturn(original) =>
      StoreOperation(original)
    Preparation(Invocation(original) | Service(original)) =>
      Publication(original)
    Preparation(Prepare(original)) => {
      self.preparation_failure = Some(original)
      Publication(original)
    }
    CancelUnconfirmed => Commit(SaveCancelled)
    Commit(original) => Commit(original)
    CancelledTerminal(original) | TerminalRetention(original) =>
      Journal(original)
    TerminalObservation(original) => Observation(original)
    TerminalContent(_) => PublicationUnavailable
    ValuesWork(Some(original)) => Work(original)
    ValuesWork(None) => PublicationUnavailable
    SourceWork(original) => SourceWork(original)
    SourceSave(original) => {
      if original is Prepare(CapturedPublication(captured)) {
        self.preparation_failure = Some(Publication(captured))
      }
      SourceSave(original)
    }
    Generation(_)
    | Preparation(Limits)
    | SourceGeometry
    | ConfirmedIndexOnly
    | TerminalMissing => PublicationUnavailable
  }
}

///|
fn installed_submit_public_issue(
  issue : InstalledLocalRuntimeIssue,
) -> (String, InstalledLocalRuntimeIssue) {
  let code = match issue {
    Submission(AdmissionStopped) => "SubmissionNotSent"
    Submission(ConfiguredHttpsWrite(refusal)) =>
      refusal.refusal_code().unwrap_or("ClientHostFailure")
    Submission(
      Intake(
        Capacity(Resource(RetentionLimit | ExecutionLimit))
        | SnapshotCapacityExceeded(_, _),
      ),
    ) => "ClientRequestTooLarge"
    Submission(EffectFailureUnrecorded(_)) => "RunFailureRecordingUnavailable"
    Submission(ModelCancellationTerminal(_)) => "RunStateObservationUnavailable"
    Submission(
      SourceWork(AuthorizationDenied | OriginalOperation(AuthorizationDenied)),
    ) => "ACTQL_E_ACCOUNT_DENIED"
    _ => "ClientHostFailure"
  }
  (code, issue)
}

///|
#export_name("clientInstalledLocalSubmit")
pub fn client_installed_local_submit(
  lease : InstalledLocalSdkLease,
  wire : String,
  now : () -> Double,
  signal : @js_async.AbortSignal,
  engine : NodeInstalledEngineLoader,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
  source_decision : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  let pending_wire = Ref(Some(wire))
  lease.start_local_work(lease => {
    submit_installed_local(
      lease.original,
      lease.connection,
      AdoptedLocal,
      pending_wire,
      now,
      signal,
      {
        engine,
        site: lease.original.site_source_ports(),
        site_stop: site.stop_port(),
        site_request: site,
      },
      () => await_installed_local_turn(yield_turn),
      source_answer=source_decision.host_answer(),
    ).map_err(installed_submit_public_issue)
  })
}

///|
#export_name("clientInstalledConfiguredHttpsSubmit")
pub fn client_installed_configured_https_submit(
  original : InstalledLocalRuntime,
  authenticated_principal : String,
  installed_realization : String,
  current_account : () -> Bytes?,
  wire : String,
  now : () -> Double,
  signal : @js_async.AbortSignal,
  engine : NodeInstalledEngineLoader,
  yield_turn : () -> @js_async.Promise[Bool],
  site : NodeConfiguredHttpsSite,
  request_body : ConfiguredHttpsRequestBody,
  source_decision : NodeConfiguredSourceDecision,
) -> @js_async.Promise[Result[String, (String, InstalledLocalRuntimeIssue)]] {
  let pending_wire = Ref(Some(wire))
  @js_async.Promise::from_async(() => {
    guard original.configured_https_scope is Some(_) &&
      request_body.phase is Prepared &&
      physical_equal(original, request_body.original) else {
      return Err(("ClientHostFailure", Adoption(Closed)))
    }
    let lease = request_body.work.connection
    defer (if request_body.phase is Submitted {
      lease.seal()
      lease.release()
    })
    submit_installed_local(
      original,
      lease,
      ConfiguredHttps(
        authenticated_principal, installed_realization, current_account,
      ),
      pending_wire,
      now,
      signal,
      {
        engine,
        site: original.site_source_ports(),
        site_stop: site.stop_port(),
        site_request: site,
      },
      () => await_installed_local_turn(yield_turn),
      request_body=Some(request_body),
      source_answer=source_decision.host_answer(),
    ).map_err(installed_submit_public_issue)
  })
}

///|
fn installed_local_submit_policy(
  journal : @installed_host.NativeLocalJournalCapture,
  authority : InstalledLocalSubmitAuthority,
  source_answer~ : @installed_host.NativeLocalSourceHostAnswer? = None,
) -> Result[
  @installed_host.NativeLocalRunPolicyBinding,
  InstalledLocalSubmissionIssue,
] {
  match authority {
    AdoptedLocal =>
      journal
      .bind_adopted_sdk_run_policy_in_original_read(
        local_source_answer=source_answer,
      )
      .map_err(issue => Journal(issue))
    ConfiguredHttps(principal, realization, account) =>
      journal
      .admit_configured_https_write_in_original_read(
        principal,
        account,
        realization,
        source_answer~,
      )
      .map_err(issue => ConfiguredHttpsWrite(issue))
      .bind(write => {
        journal
        .bind_configured_https_write_policy_in_original_read(write)
        .map_err(issue => Journal(issue))
      })
  }
}

///|
async fn submit_installed_local(
  original : InstalledLocalRuntime,
  lease : @host.ClientLocalConnectionLease,
  authority : InstalledLocalSubmitAuthority,
  wire : Ref[String?],
  now : () -> Double,
  signal : @js_async.AbortSignal,
  physical : InstalledLocalSourcePorts,
  yield_turn : async () -> Bool noraise,
  request_body~ : ConfiguredHttpsRequestBody? = None,
  source_answer~ : @installed_host.NativeLocalSourceHostAnswer? = None,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  let stopped = InstalledLocalRuntimeIssue::Submission(AdmissionStopped)
  guard lease.is_open() &&
    original.journal is Some(journal) &&
    original.runtime is Some(runtime) &&
    original.static_check is None else {
    return Err(stopped)
  }
  let admitted = @js_async.Promise::from_async(abort_signal=signal, () => {
    journal.wait_for_original_read_return(() => {
      let body_available = match (original.https_body, request_body) {
        (None, _) => true
        (Some(current), Some(owned)) => physical_equal(current, owned)
        _ => false
      }
      !lease.is_open() ||
      original.submission_return_blocked() ||
      (body_available && original.active_run_control_store() is None)
    })
    guard lease.is_open() &&
      !original.submission_return_blocked() &&
      !@async.is_being_cancelled() else {
      return Err(stopped)
    }
    // Cancellation stops an unadmitted waiter. An entered submission returns
    // its own Read and physical children through the existing operation ports.
    @async.protect_from_cancel(() => {
      let clock = now()
      let recovery = original.with_checkpoint_maintenance(recovery => {
        journal
        .with_original_read(_ => {
          original.recover_installed_checkpoint_reviews_in_original_read(
            journal,
            runtime,
            () => {
              let maintenance_authority = match authority {
                ConfiguredHttps(principal, realization, account) => {
                  // Expiry maintenance uses the original Read as well as the
                  // current submission authority before changing an older Run.
                  guard account() is Some(wire) &&
                    journal.admit_configured_https_run_read_in_original_read(
                      principal, wire,
                    )
                    is Ok(_) else {
                    return Ok(None)
                  }
                  ConfiguredHttps(principal, realization, () => {
                    guard account() == Some(wire) else { return None }
                    Some(wire)
                  })
                }
                AdoptedLocal => authority
              }
              installed_local_submit_policy(journal, maintenance_authority)
              .map(policy => Some(policy))
              .map_err(issue => Submission(issue))
            },
            clock,
            recovery,
            open_host_only=true,
          )
        })
        .map_err(issue => Adoption(issue))
        .bind(value => value)
      })
      if recovery is Err(issue) {
        return Err(issue)
      }
      run_installed_local_submission(
        original,
        lease,
        SubmitOriginal(authority, wire, request_body),
        signal=Some(signal),
        now(),
        physical,
        yield_turn,
        source_answer~,
      )
    })
  })
  admitted.wait() catch {
    _ => Err(stopped)
  }
}

///|
priv enum InstalledLocalSubmissionEntry {
  SubmitOriginal(
    InstalledLocalSubmitAuthority,
    Ref[String?],
    ConfiguredHttpsRequestBody?,
  )
  ResumeCheckpoint(InstalledLocalResumedSubmission, String?)
}

///|
async fn run_installed_local_submission(
  original : InstalledLocalRuntime,
  lease : @host.ClientLocalConnectionLease,
  entry : InstalledLocalSubmissionEntry,
  signal~ : @js_async.AbortSignal? = None,
  now : Double,
  physical : InstalledLocalSourcePorts,
  yield_turn : async () -> Bool noraise,
  source_answer~ : @installed_host.NativeLocalSourceHostAnswer? = None,
) -> Result[String, InstalledLocalRuntimeIssue] noraise {
  guard lease.is_open() &&
    original.journal is Some(journal) &&
    original.runtime is Some(runtime) &&
    original.static_check is None &&
    original.foreground_submission() is None else {
    return Err(Adoption(Closed))
  }
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let entered_slot : Ref[InstalledLocalSubmissionSlot?] = Ref(None)
  let submitted = journal.with_original_read_async(
    host => {
      try {
        let (authority, request_body) = match entry {
          SubmitOriginal(authority, _, body) => (authority, body)
          ResumeCheckpoint(selected, realization) => {
            guard original.retained_carrier_cleanup() is None &&
              original.checkpoint_answer is None &&
              original.https_body is None else {
              return Err(PublicationUnavailable)
            }
            if selected is ReopenDebugEntry(_, _, _, Some((principal, account))) {
              guard original.configured_https_scope is Some(_) &&
                realization is Some(site) else {
                return Err(Configuration)
              }
              (
                InstalledLocalSubmitAuthority::ConfiguredHttps(
                  principal, site, account,
                ),
                None,
              )
            } else {
              match
                (
                  original.configured_https_scope,
                  match selected {
                    ReopenTargetRead(target) => target.current_account
                    ReopenPreparation(_) | ReopenDebugEntry(_) => None
                  },
                  realization,
                ) {
                (None, None, None) =>
                  (InstalledLocalSubmitAuthority::AdoptedLocal, None)
                (Some(_), Some(account), Some(realization)) => {
                  // Only the retained operator may supply the original submission
                  // authority. The reviewer is checked on the separate proof path.
                  let adopted = require_installed_local_submission(
                    journal
                    .bind_adopted_sdk_run_policy_in_original_read()
                    .map_err(issue => Journal(issue)),
                  )
                  let (owner, _) = adopted.subjects()
                  (
                    ConfiguredHttps(owner, realization, () => account(owner)),
                    None,
                  )
                }
                _ => return Err(Configuration)
              }
            }
          }
        }
        let policy = require_installed_local_submission(
          installed_local_submit_policy(journal, authority, source_answer~),
        )
        let (principal, connection) = policy.subjects()
        let scope = match policy.configured_https_write() {
          Some((scope, _)) => {
            require_installed_local_submission(
              journal
              .bind_adopted_sdk_runtime_in_original_read(
                runtime,
                policy,
                capacity_policy=original.capacity_policy,
              )
              .map_err(issue => Journal(issue)),
            )
            scope
          }
          None =>
            require_installed_local_submission(
              journal
              .authority_scope_cid_in_original_read(principal, connection)
              .map_err(issue => Journal(issue)),
            )
        }
        guard policy.sdk_publication_store() is Some(installation) else {
          return Err(Configuration)
        }
        let (input, submission) = match request_body {
          Some(body) => {
            guard body.take() is Ok(_) else { return Err(Configuration) }
            (body.input, body.work)
          }
          None => {
            let input : InstalledLocalSubmissionInput = {
              admitted_intent: None,
            }
            guard original.read.prepare_local_request_scope(input)
              is Some(request_scope) else {
              return Err(Configuration)
            }
            let submission = new_installed_local_submission(
              lease, request_scope,
            )
            ignore(original.retain_submission(submission))
            (input, submission)
          }
        }
        submission.read_metadata = Some((journal, metadata))
        entered_slot.val = original.submission_slot(submission)
        let wire = match entry {
          SubmitOriginal(_, wire, _) => wire
          ResumeCheckpoint(selected, _) =>
            return submission.resume_checkpoint_submission(
              original, journal, runtime, host, policy, installation, input, selected,
              physical, scope, now, yield_turn,
            )
        }
        let submitted = require_installed_local_submission(
          submission.admit_submit_intent(
            journal,
            input,
            wire,
            installation.request_limits,
            grow_window=original.has_yielded_submission(),
            http_body_returned=request_body is Some(_),
          ),
        )
        let accepted : Ref[@installed_host.NativeClientSubmittedRunAdmission?] = Ref(
          None,
        )
        let existing = if submitted.name is Some((name, _)) {
          require_installed_local_submission(
            installed_local_named_existing_reply(
              journal,
              policy,
              submitted,
              scope,
              journal
              .resolve_local_submission_name_in_original_read(
                policy,
                name,
                input.intent(),
                None,
                scope,
                now,
              )
              .map_err(issue => {
                @installed_host.NativeLocalSubmissionRecordIssue::Journal(issue)
              }),
              defer_recovery=true,
            ),
          )
        } else {
          require_installed_local_submission(
            installed_local_observe_accepted_reply(
              journal,
              policy,
              submitted,
              input,
              installation.namespace_id,
              scope,
              now,
              defer_recovery=true,
              retain_admission=admission => accepted.val = Some(admission),
            ),
          )
        }
        if existing is Some(reply) {
          if accepted.val is Some(admitted) &&
            original.retained_carrier_cleanup() is None &&
            require_installed_local_submission(
              journal
              .has_initial_model_recovery_in_original_read(
                admitted,
                submitted.reference,
              )
              .map_err(issue => Journal(issue)),
            ) {
            guard runtime.installed_assets() is Ok(assets) else {
              return Err(Environment)
            }
            let configured = original.retained.bind(retained => {
              retained.operator_model_http_installations()
            })
            let completed = submission.complete_retained_model_submission(
              host,
              journal,
              runtime,
              original,
              assets,
              policy,
              () => {
                match authority {
                  AdoptedLocal => Ok(policy)
                  ConfiguredHttps(_) =>
                    installed_local_submit_policy(
                      journal,
                      authority,
                      source_answer~,
                    )
                }
              },
              installation,
              input,
              submitted.attempt,
              admitted,
              submitted.reference,
              configured.unwrap_or([][:]),
              yield_turn,
            )
            return completed.map(_ => reply)
          }
          return Ok(reply)
        }
        let record_preparation_refusal = (problem, refusal_report) => {
          let recorded = journal.record_rejected_local_submission_in_original_read(
            policy,
            scope,
            submitted.reference,
            input.intent(),
            submitted.attempt,
            problem,
            now,
            name=submitted.name.map(pair => pair.0),
            restart=submitted.restart.map(restart => {
              (restart.previous, restart.acknowledgement)
            }),
          )
          match recorded {
            Err(Journal(ChangedIntent)) =>
              installed_local_submit_conflict(
                submitted,
                @host.client_submitted_intent_cid(input.intent()),
                "intent",
              )
            Err(Journal(RequestCancelled)) =>
              installed_local_preparation_problem_reply(
                submitted,
                input.intent(),
                @host.client_cancelled_submission_problem,
                "already_satisfied",
              )
            Err(issue) => Err(Journal(issue))
            Ok((record, fresh)) => {
              let original = @installed_host.native_client_submitted_intent_reference(
                record,
              )
              let reference = @json.parse(
                @installed_host.native_client_submission_reference_wire(
                  original,
                ),
              ) catch {
                _ => return Err(InvalidInput)
              }
              installed_local_recorded_submission_projection(
                journal,
                reference,
                record,
                installation.namespace_id,
                scope,
                CheckAtProjection(policy),
                refusal_report=if fresh &&
                  @installed_host.native_client_submitted_preparation_problem(
                    record,
                  ) ==
                  Some(problem) {
                  refusal_report
                } else {
                  None
                },
              )
              .map(outcome => {
                installed_local_submit_reply(
                  submitted,
                  if fresh {
                    "recorded"
                  } else {
                    "already_satisfied"
                  },
                  outcome,
                )
              })
              .map_err(_ => PublicationUnavailable)
            }
          }
        }
        if @host.client_submitted_intent_execution_profile(input.intent())
          is Debug &&
          !policy.allows_initial_debug_control(journal) {
          return record_preparation_refusal(
            ("ClientConnectionDenied", "operation_failed"),
            None,
          )
        }
        // A retained Graph cleanup still owns this Store loan. An already
        // accepted intent can be observed through the original Read above.
        guard original.retained_carrier_cleanup() is None else {
          return Err(PublicationUnavailable)
        }
        guard runtime.installed_assets() is Ok((assets, contracts)) else {
          return Err(Environment)
        }
        let configured = original.retained.bind(owner => {
          owner.operator_model_http_installations()
        })
        let context = require_installed_local_submission(
          journal
          .adopted_sdk_request_environment_in_original_read(policy)
          .map_err(issue => Journal(issue)),
        )
        let source_context = submission.request_source_context(
          original, journal, runtime, policy, scope, context,
        )
        if source_context
          is Err(FilePreparation(LocalIcebergUnsupported(source))) {
          require_installed_local_submission(submission.close_request())
          let source_is_visible = match authority {
            AdoptedLocal =>
              policy.source_diagnostic_visibility(journal)(source, "files")
            ConfiguredHttps(principal, _, account) =>
              journal.configured_https_check_subject_in_original_read(
                principal,
                account(),
              )
              is Ok(current) &&
              current.scope == scope &&
              (current.visible)(source, "files")
          }
          if !source_is_visible {
            return Err(Environment)
          }
          return record_preparation_refusal(
            (
              @host.client_project_local_files_issue_code(
                @host.LocalIcebergUnsupported,
              ),
              "operation_failed",
            ),
            None,
          )
        }
        let (environment, publication, publication_wire) = require_installed_local_submission(
          source_context,
        )
        require_installed_local_submission(
          journal
          .suspend_original_read_for_preparation()
          .map_err(issue => Journal(issue)),
        )
        let prepared = submission.prepare(
          signal,
          journal,
          input,
          environment,
          publication,
          contracts,
          assets,
          context.source,
          original,
          installation,
          physical.site,
        )
        let checked_site_visibility = () => {
          if context.source.bind(source => source.https_site()) is Some(_) {
            physical.site.map(site => {
              policy.site_diagnostic_visibility(
                journal,
                publication,
                site.describe,
              )
            })
          } else {
            None
          }
        }
        let checked_order_visible = prepared
          is Err(Preparation(Request(CheckOutcome(Rejected(_))))) &&
          submission.parent is Some(parent) &&
          checked_site_visibility() is Some(visible) &&
          @client.original_checked_input_visible(
            parent,
            Some(visible),
            structured_order=true,
          )
        let refusal = match (checked_order_visible, prepared) {
          (false, Err(Preparation(issue))) =>
            issue.confirmed_problem(context, checked_input_visible=() => {
              guard submission.parent is Some(parent) else { return false }
              @client.original_checked_input_visible(
                parent,
                checked_site_visibility(),
              )
            })
          _ => None
        }
        // Authored diagnostics use the same visibility as ordinary Check.
        let (refusal, refusal_report) = if prepared
          is Err(Preparation(StructuralRefusal(structure))) &&
          refusal is Some((code, _)) &&
          code == @host.client_authored_program_structure_problem {
          (
            refusal,
            original.structural_submit_refusal_report(
              submission, input, scope, environment, publication_wire, structure,
            ),
          )
        } else if prepared is Err(Preparation(Request(terminal))) &&
          refusal is Some((code, _)) &&
          code != @host.client_authored_program_structure_problem &&
          !(@host.client_submission_problem_evidence(code) is NoneRequired) {
          match context.source {
            None =>
              (
                refusal,
                original.authored_submit_refusal_report(
                  submission,
                  input,
                  scope,
                  environment,
                  publication_wire,
                  terminal,
                  code,
                  for_reply=true,
                ),
              )
            Some(source) if source.resident() is Some(_) &&
              refusal.bind(
                @host.client_submission_problem_after_source_visibility,
              )
              is Some(_) =>
              (
                refusal,
                original.authored_submit_refusal_report(
                  submission, input, scope, environment, publication_wire, terminal,
                  code,
                ),
              )
            Some(source) if source.declared_file() is Some(_) &&
              code == "ClientProgramInvalidInput" => {
              let visible = submission.parent is Some(owner) &&
                @client.reserve_request_native_static_observation(
                  owner, input, publication_wire, 0L,
                )
                is Ok(_) &&
                submission.file.file_diagnostic_publication(
                  journal, policy, environment,
                )
                is Some(visible_wire) &&
                original.authored_submit_refusal_report(
                  submission, input, scope, environment, visible_wire, terminal,
                  code,
                )
                is Some(_)
              // The durable reply carries the input category. Do not give its
              // first delivery a report that lookup cannot read back.
              (
                if visible {
                  Some(
                    (@host.client_authored_query_input_problem, "invalid_input"),
                  )
                } else {
                  refusal
                },
                None,
              )
            }
            _ => (refusal, None)
          }
        } else {
          (refusal, None)
        }
        if prepared is Err(_) || prepared is Ok((_, _, _, Some(_))) {
          require_installed_local_submission(submission.close_request())
        }
        let resumed = journal
          .resume_original_read_after_preparation()
          .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
        if resumed is Ok(_) && checked_order_visible {
          let problem = if policy.site_diagnostic_visibility_current(
              journal, scope,
            ) {
            (
              @host.client_authored_query_refusal_code(
                "ClientProgramOrderUnresolved",
              ),
              "operation_failed",
            )
          } else {
            ("ClientProgramRejected", "operation_failed")
          }
          return record_preparation_refusal(problem, None)
        }
        if resumed is Ok(_) && refusal is Some(problem) {
          let (problem, refusal_report) = if context.source.bind(source => {
              source.resident()
            })
            is Some(source) &&
            @host.client_submission_problem_after_source_visibility(problem)
            is Some(disclosed_problem) {
            let visible = policy.source_diagnostic_visibility(journal)
            let disclosed = refusal_report is Some(_) &&
              source.settings.query_aliases
              .iter()
              .all(entry => visible(connection, entry.source_ref))
            // Lookup can reproduce the admitted category without reopening the
            // Catalog. The diagnostic from the complete publication stays private.
            (if disclosed { disclosed_problem } else { problem }, None)
          } else {
            (problem, refusal_report)
          }
          return record_preparation_refusal(problem, refusal_report)
        }
        let (preparation, authoring, selected, input_problem) = require_installed_local_submission(
          prepared.bind(value => resumed.map(_ => value)),
        )
        match
          submission.run_computation(
            host,
            journal,
            runtime,
            original,
            original.root_primitives,
            (assets, contracts),
            policy,
            installation,
            input,
            submitted,
            preparation,
            authoring,
            selected,
            environment,
            configured,
            physical,
            yield_turn,
            scope,
            now,
            input_problem~,
            adopted_sources=context.source,
          ) {
          Err(Journal(Journal(RequestCancelled))) =>
            installed_local_preparation_problem_reply(
              submitted,
              input.intent(),
              @host.client_cancelled_submission_problem,
              "already_satisfied",
            )
          reply => reply
        }
      } catch {
        InstalledLocalSubmissionStop(issue) => Err(issue)
      }
    },
    retained_metadata=metadata,
  )
  if entered_slot.val is None {
    ignore(journal.return_original_read_metadata(metadata))
  }
  let reply = match submitted {
    Err(issue) => Err(Adoption(issue))
    Ok(reply) => reply.map_err(issue => Submission(issue))
  }
  if reply is Err(Submission(Intake(SnapshotCapacityExceeded(_, refusal)))) &&
    original.run_observer.bind(observer => {
      observer.preparation_capacity_refused()
    })
    is Some(emit) {
    let diagnostic : Json = {
      "phase": Json::string(refusal.phase),
      "dimension": Json::string(refusal.dimension),
      "requiredRetentionBytes": Json::string(
        refusal.required_retention.to_string(),
      ),
      "requiredExecutionBytes": Json::string(
        refusal.required_execution.to_string(),
      ),
      "availableRetentionBytes": Json::string(
        refusal.available_retention.to_string(),
      ),
      "availableExecutionBytes": Json::string(
        refusal.available_execution.to_string(),
      ),
    }
    emit(diagnostic.stringify())
  }
  if entered_slot.val is Some(slot) {
    let submission = slot.work
    if reply is Ok(_) &&
      original.retained_carrier_cleanup() is None &&
      submission.work_failure is Some(failure) &&
      failure.retained_carrier_run_definition() is Some(_) {
      // Only the physical return is still pending. Keep the exact submission
      // owner for close and release the foreground submission slot for Reads.
      if submission.publication_store.operation is Some(operation) &&
        operation.suspend_retained_carrier_journal() is Err(issue) {
        slot.stage = ReturnBlocked
        journal.notify_original_read_return()
        return Err(Submission(StoreOperation(issue)))
      }
      slot.stage = Returning
      journal.notify_original_read_return()
      return reply
    }
    let cleanup = submission.close_after_physical_children()
    if cleanup is Ok(_) {
      original.forget_submission(submission)
      if submission.model.submitted_capacity_reply is Some(confirmed) {
        return confirmed.map_err(issue => Submission(issue))
      }
    } else {
      slot.stage = ReturnBlocked
      journal.notify_original_read_return()
    }
    if reply is Ok(_) && cleanup is Err(issue) {
      return Err(Submission(issue))
    }
  }
  reply
}

///|
fn InstalledLocalSubmission::admit_submit_intent(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  input : InstalledLocalSubmissionInput,
  wire : Ref[String?],
  limits : @resources.LedgerLimits,
  grow_window~ : Bool = false,
  http_body_returned~ : Bool = false,
) -> Result[InstalledLocalSubmissionReference, InstalledLocalSubmissionIssue] {
  let units = wire.val.map_or(0, String::length)
  guard units > 0 && units.to_int64() * 3L < 2147483519L else {
    return Err(InvalidInput)
  }
  try {
    require_installed_local_submission(
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Journal(issue)),
    )
    let parent = match self.parent {
      Some(parent) => Ok(parent)
      None =>
        self.begin_request_preparation(
          input,
          @client.client_local_resource_policy(),
          limits,
          grow_window~,
        )
    }
    let admitted = parent.bind(parent => {
      self
      .with_request_scope(() => {
        take_installed_local_request_input(parent, input, wire).bind(pair => {
          let (intent, reference, control_geometry) = pair
          @client.finish_request_native_intake_wire(
            parent,
            input,
            intent,
            control_geometry~,
            http_body_returned~,
          )
          .map_err(issue => Request(issue))
          .map(_ => {
            input.admitted_intent = Some(intent)
            reference
          })
        })
      })
      .bind(result => result)
    })
    let returned = journal
      .resume_original_read_after_preparation()
      .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    admitted.bind(reference => returned.map(_ => reference))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
// Keep the serialized request only until the common constructor takes it.
// The waiting submission retains the admitted Intent and its reference.
fn take_installed_local_request_input(
  parent : @client.ClientRequestPreparation[InstalledLocalSubmissionInput],
  input : InstalledLocalSubmissionInput,
  pending_wire : Ref[String?],
) -> Result[
  (
    @host.ClientSubmittedIntent,
    InstalledLocalSubmissionReference,
    (Int64, Int64),
  ),
  InstalledLocalSubmissionIssue,
] {
  guard pending_wire.val is Some(wire) else { return Err(InvalidInput) }
  pending_wire.val = None
  @client.reserve_request_installed_submission_intake(parent, input, wire)
  .map_err(issue => Intake(issue))
  .bind(limits => installed_local_request_input(wire, limits))
}

///|
fn InstalledLocalSubmission::begin_request_preparation(
  self : Self,
  input : InstalledLocalSubmissionInput,
  policy : @client.ClientLocalResourcePolicy,
  limits : @resources.LedgerLimits,
  grow_window~ : Bool = false,
) -> Result[
  @client.ClientRequestPreparation[InstalledLocalSubmissionInput],
  InstalledLocalSubmissionIssue,
] {
  let bootstrap_bytes = 1048576L
  guard @client.client_local_request_window(limits, concurrent=grow_window)
    is Some((initial_bytes, grow_window)) else {
    return Err(Configuration)
  }
  self.scope
  .acquire(
    initial_bytes,
    limits,
    {
      bootstrap_retained: bootstrap_bytes,
      bootstrap_execution: bootstrap_bytes,
    },
    grow_in_process_window=grow_window,
  )
  .map_err(issue => RequestScope(issue))
  .bind(pair => {
    @client.begin_backed_request_preparation(
      pair.1,
      input,
      policy,
      memory=Some((limits.retained_bytes, limits.execution_bytes)),
    ).map_err(issue => Request(issue))
  })
  .map(parent => {
    self.parent = Some(parent)
    parent
  })
}

///|
fn new_installed_local_submission(
  connection : @host.ClientLocalConnectionLease,
  request_scope : @installed_arena.InstalledLocalRequestScope[
    InstalledLocalSubmissionInput,
  ],
) -> InstalledLocalSubmission {
  {
    connection,
    scope: request_scope,
    parent: None,
    body: None,
    entered: false,
    read_metadata: None,
    publication_store: local_store_access(),
    managed: None,
    model: installed_local_model_ownership(),
    resident: @installed_host.NativeLocalResidentSourceRun::new(),
    file: @installed_host.NativeLocalFileRun::new(),
    work: None,
    work_failure: None,
    registered_target: None,
    effect_work: None,
    pending: None,
    terminal_content: None,
    terminal_save: Unpublished,
    preparation_failure: None,
    contexts: None,
  }
}

///|
fn InstalledLocalSubmission::retain_publication_stage(
  self : Self,
  stage : @installed_host.NativeLocalValuesPublicationStage,
) -> Unit {
  match stage {
    ResultContexts(contexts) => self.contexts = Some(contexts)
    ObservedCapacityFailure(_) =>
      self.model.acknowledged_capacity_failure = true
    PreparedSave(pending) => self.pending = Some(pending)
    GeneratedTerminalContent(content) => self.terminal_content = Some(content)
    AbandonedTerminalContent => self.terminal_content = None
    CommitEntered if self.terminal_content is Some(_) =>
      self.terminal_save = Unconfirmed
    CommitObserved(Published(_)) => {
      self.pending = None
      if self.terminal_content is Some(_) {
        self.terminal_save = PublishedContent
      }
    }
    CommitObserved(RecordedIndexOnly(_)) => self.pending = None
    CommitObserved(SaveCancellationConfirmed) => {
      self.pending = None
      self.terminal_save = Unpublished
    }
    CommitObserved(SaveCancellationCleanupPending) =>
      self.terminal_save = Unpublished
    _ => ()
  }
}

///|
fn installed_local_terminal_request_issue(
  issue : @installed_host.NativeLocalTerminalRequestIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    TerminalRequestLimits(original)
    | TerminalRequestGraph(original)
    | TerminalRequestCompilation(original) => Compilation(original)
    TerminalRequestBody(original) | TerminalRequestComplete(original) =>
      Request(original)
    TerminalRequestBodyReturn(original) => RequestBody(original)
    TerminalRequestRun(original) => Managed(original)
    TerminalRequestOriginal | TerminalRequestCeiling | TerminalRequestPlan =>
      PublicationUnavailable
  }
}

///|
fn InstalledLocalSubmission::original_terminal_content_execution(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  prepared : @host.PreparedClientProgram,
  normalization : @host.ClientLocalNormalization,
  input : InstalledLocalSubmissionInput,
  contracts : @client.ClientInstalledSequenceContracts,
  result_policy : String,
  selection : @installed_host.NativeLocalValuesRunSelection,
  ports : @installed_host.NativeLocalValuesRunPorts[
    String,
    InstalledLocalSubmissionIssue,
  ],
) -> @installed_host.NativeLocalSpecialRun[
  String,
  InstalledLocalSubmissionIssue,
] {
  let policy = (
    "sha256:" + @sha.hex(@utf8.encode(result_policy)),
    result_policy,
  )
  {
    source_free_result_policy: Some(policy),
    compile: _ => {
      self.compile_computation_request(
        input,
        prepared,
        journal,
        contracts,
        terminal_policy=Some(policy),
      )
    },
    adopt: run => {
      self
      .adopt_run(input, journal, contracts, selection.request, run, None)
      .map(managed => Some(managed))
      .map_err(issue => CallbackFailed(issue))
    },
    infer_materials: None,
    model_project_source: None,
    prepare: (_, _, _) => {
      guard self.managed is Some(managed) else { return Err(Configuration) }
      Ok(execution => {
        ports
        .authoring_evidence(prepared)
        .bind(authoring => {
          journal
          .publish_original_terminal_content(
            execution,
            prepared,
            managed,
            @installed_host.native_client_submitted_intent_reference(
              selection.original,
            ),
            selection.attempt,
            selection.result_payload_bytes,
            normalization,
            authoring,
            () => ports.publication_time(),
            ports.clock,
            ports.retain,
          )
          .map_err(issue => self.publication_issue(issue))
          .bind(saved => (ports.finish)(execution.accepted, saved, None))
        })
      })
    },
  }
}
