///|
priv struct InstalledLocalSubmissionInput {
  intent : @host.ClientSubmittedIntent
}

///|
priv struct InstalledLocalSubmissionReference {
  reference : @installed_host.NativeClientSubmissionReference
  attempt : String
}

///|
priv struct InstalledLocalSubmission {
  scope : @installed_arena.InstalledLocalRequestScope[
    InstalledLocalSubmissionInput,
  ]
  mut parent : @client.ClientRequestPreparation[InstalledLocalSubmissionInput]?
  mut body : @installed_host.NativeClientSubmittedRequestBody?
  mut entered : Bool
  publication_store : InstalledLocalStoreAccess
  mut managed : @client.ClientInstalledManagedRun?
  mut work : @installed_host.NativeClientValuesWork?
  mut work_failure : @installed_host.NativeClientValuesWorkFailure?
  mut pending : @local_publication.NativePreparedCapturedRunPublication?
  mut preparation_failure : @installed_host.NativeClientValuesPublicationIssue?
  mut contexts : Array[
    @local_publication.NativeCapturedResultPublicationContext,
  ]?
}

///|
pub(all) enum InstalledLocalSubmissionIssue {
  InvalidInput
  Environment
  Configuration
  RequestScope(@installed_arena.InstalledLocalRequestScopeIssue)
  Request(@client.ClientRequestPreparationIssue)
  RequestBody(@resources.PreparationCapacityIssue)
  Preparation(@installed_host.NativeClientSubmittedPreparationIssue)
  Compilation(@client.ClientRequestProgramPlanIssue)
  UnsupportedProfile
  Journal(@installed_host.NativeLocalAdoptionIssue)
  Reference(@installed_host.NativeClientRunJournalIssue)
  StoreOperation(@installed_host.NativeLocalStoreOperationIssue)
  Store(@local_store.NativePublicationStoreIssue)
  Capacity(@client.ClientLocalRequirementsIssue)
  Managed(@client.ClientInstalledManagedRunIssue)
  Publisher(@installed_host.NativeLocalPublisherBindingIssue)
  Work(@installed_host.NativeClientValuesWorkIssue)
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
  try {
    if self.pending is Some(pending) {
      guard !pending.local_commit_requires_reconciliation() &&
        pending.cancel() is Ok(true) else {
        return Err(PublicationUnavailable)
      }
      self.pending = None
    }
    if self.preparation_failure
      is Some(Publication(PrepareCleanup(_, failures))) {
      guard self.contexts is Some(contexts) &&
        self.publication_store.store is Some(store) else {
        return Err(PublicationUnavailable)
      }
      for failure in failures {
        guard contexts.get(failure.result) is Some(context) else {
          return Err(PublicationUnavailable)
        }
        require_installed_local_submission(
          store
          .reclaim_payload(context.material_generation_cid)
          .map_err(issue => Store(issue)),
        )
        |> ignore
      }
      self.preparation_failure = None
    }
    if self.publication_store.operation is Some(operation) {
      require_installed_local_submission(
        operation.retry_scope_cleanup().map_err(issue => StoreOperation(issue)),
      )
    }
    if self.parent is Some(_) ||
      self.managed is Some(_) ||
      self.work is Some(_) ||
      self.work_failure is Some(_) {
      if !self.entered {
        require_installed_local_submission(
          self.scope.enter().map_err(issue => RequestScope(issue)),
        )
        self.entered = true
      }
      if self.work_failure is Some(work) {
        if !work.close() {
          return Err(PublicationUnavailable)
        }
        self.work_failure = None
      }
      if self.work is Some(work) {
        if !work.close() {
          return Err(PublicationUnavailable)
        }
        self.work = None
      }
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
      if self.parent is Some(parent) {
        require_installed_local_submission(
          @client.retire_backed_request_preparation_payload(parent).map_err(issue => {
            Request(issue)
          }),
        )
        self.parent = None
      }
      if self.managed is Some(managed) {
        // The retained execution's original issuer acknowledges physical
        // retirement only after this Read leaves.
        @client.retire_installed_managed_run(managed) |> ignore
        self.managed = None
      }
    }
    if self.entered {
      require_installed_local_submission(
        self.scope.leave().map_err(issue => RequestScope(issue)),
      )
      self.entered = false
    }
    require_installed_local_submission(self.publication_store.close())
    self.scope.close().map_err(issue => RequestScope(issue))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn installed_local_request_input(
  wire : String,
) -> Result[
  (InstalledLocalSubmissionInput, InstalledLocalSubmissionReference),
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
      65536,
      8192,
      64,
    )
    is Ok(intent) &&
    @host.client_submitted_intent_cid(intent) == expected else {
    return Err(InvalidInput)
  }
  @installed_host.admit_native_client_submission_reference(
    reference.stringify(),
  )
  .map(reference => ({ intent, }, { reference, attempt, }))
  .map_err(issue => Reference(issue))
}

///|
fn InstalledLocalSubmission::prepare(
  self : Self,
  input : InstalledLocalSubmissionInput,
  environment : @checked.CheckEnvironment,
) -> Result[
  (
    @installed_host.NativeClientSubmittedPreparation,
    @host.ClientAuthoringContextPreparation,
  ),
  InstalledLocalSubmissionIssue,
] {
  let policy = @client.client_local_resource_policy()
  guard @client.client_local_preparation_initial_limits(policy) is Some(limits) else {
    return Err(Configuration)
  }
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  guard @source_publication.prepare_published_query_environment(
      environment, wire,
    )
    is Ok(publication) else {
    return Err(Environment)
  }
  try {
    let (_, initial) = require_installed_local_submission(
      self.scope
      .acquire(limits.retained_bytes + limits.execution_bytes, limits, {
        bootstrap_retained: 1048576L,
        bootstrap_execution: 1048576L,
      })
      .map_err(issue => RequestScope(issue)),
    )
    let parent = require_installed_local_submission(
      @client.begin_backed_request_preparation(initial, input, policy).map_err(issue => {
        Request(issue)
      }),
    )
    self.parent = Some(parent)
    require_installed_local_submission(
      self.scope.enter().map_err(issue => RequestScope(issue)),
    )
    self.entered = true
    let mut authoring = None
    let (prepared, body) = require_installed_local_submission(
      @installed_host.prepare_native_client_submitted_request_input(
        parent,
        input,
        input.intent,
        environment,
        publication,
        before_program_borrow=Some(() => {
          @installed_host.prepare_native_local_request_authoring(parent, input).map(result => {
              authoring = Some(result.1)
            },
          )
        }),
      ).map_err(issue => Preparation(issue)),
    )
    self.body = Some(body)
    guard @installed_host.native_client_submitted_preparation(prepared)
      is Computation(program) &&
      @installed_host.native_client_local_values_profile_supported(program) &&
      authoring is Some(authoring) else {
      return Err(UnsupportedProfile)
    }
    require_installed_local_submission(
      self.scope.leave().map_err(issue => RequestScope(issue)),
    )
    self.entered = false
    Ok((prepared, authoring))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalSubmission::compile(
  self : Self,
  input : InstalledLocalSubmissionInput,
  journal : @installed_host.NativeLocalJournalCapture,
  contracts : @client.ClientInstalledSequenceContracts,
) -> Result[@host.ClientRunCompilation, InstalledLocalSubmissionIssue] {
  guard self.parent is Some(parent) else { return Err(Configuration) }
  try {
    require_installed_local_submission(
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Journal(issue)),
    )
    require_installed_local_submission(
      self.scope.enter().map_err(issue => RequestScope(issue)),
    )
    self.entered = true
    let compiled = try {
      let limits = @client.request_program_compilation_limits(parent, input)
      Ok(
        @installed_host.compile_native_local_request(
          parent, input, contracts, limits,
        ),
      )
    } catch {
      issue => Err(InstalledLocalSubmissionIssue::Compilation(issue))
    }
    require_installed_local_submission(
      self.scope.leave().map_err(issue => RequestScope(issue)),
    )
    self.entered = false
    let resumed = journal
      .resume_original_read_after_preparation()
      .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    compiled.bind(value => resumed.map(_ => value))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn installed_local_ready_reply(
  admitted : @installed_host.NativeClientSubmittedRunAdmission,
  submitted : InstalledLocalSubmissionReference,
  intent : @host.ClientSubmittedIntent,
  namespace_id : String,
  scope : String,
  kind : String,
) -> Result[String, InstalledLocalSubmissionIssue] {
  let reference = @json.parse(
    @installed_host.native_client_submission_reference_wire(submitted.reference),
  ) catch {
    _ => return Err(InvalidInput)
  }
  let run = @installed_host.native_client_submitted_run_definition_cid(admitted)
  let revision = @installed_host.native_client_submitted_run_admission_revision(
    admitted,
  )
  let reply : Json = {
    "kind": kind,
    "attemptRef": { "operation": "submit", "attemptId": submitted.attempt },
    "outcome": {
      "kind": "ready",
      "submissionRef": reference,
      "intentCid": @host.client_submitted_intent_cid(intent),
      "admission": {
        "ref": {
          "namespaceId": namespace_id,
          "authorityScopeCid": scope,
          "runDefinitionCid": run,
        },
        "durability": "durable",
        "revision": revision.to_double(),
      },
    },
  }
  Ok(reply.stringify())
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
) -> Result[String?, InstalledLocalSubmissionIssue] {
  let (principal, connection) = policy.subjects()
  match
    journal.lookup_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      submitted.reference,
      now,
    ) {
    Ok(Submitted(record)) => {
      guard @installed_host.native_client_submitted_run_admission(record)
        is Some(admission) else {
        return Ok(None)
      }
      let intent = @installed_host.native_client_submitted_intent(record)
      if @host.client_submitted_intent_cid(intent) !=
        @host.client_submitted_intent_cid(input.intent) {
        return Err(InvalidInput)
      }
      installed_local_ready_reply(
        admission, submitted, intent, namespace_id, scope, "already_satisfied",
      ).map(value => Some(value))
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
) -> Result[@client.ClientInstalledManagedRun, InstalledLocalSubmissionIssue] {
  guard self.parent is Some(parent) else { return Err(Configuration) }
  try {
    require_installed_local_submission(
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Journal(issue)),
    )
    let plan = try {
      require_installed_local_submission(
        self.scope.enter().map_err(issue => RequestScope(issue)),
      )
      self.entered = true
      let limits = @client.request_program_compilation_limits(parent, input)
      @client.prepare_request_program_module_body(
        parent,
        input,
        contracts,
        manifests=@installed_host.native_local_request_compilation_manifests(),
        compilation_limits=limits,
        retained_output=false,
        provider_factory=@installed_host.native_local_request_provider_factory(),
        runtime_compilation_limits=Some(limits),
      )
      let original = require_installed_local_submission(
        @client.begin_request_program_managed_run(parent, request).map_err(issue => {
          Managed(issue)
        }),
      )
      self.managed = Some(original)
      self.parent = None
      Ok(original)
    } catch {
      InstalledLocalSubmissionStop(issue) => Err(issue)
      @client.ClientRequestProgramPlanIssue::Preparation(_) as issue =>
        Err(Compilation(issue))
      _ => Err(PublicationUnavailable)
    }
    if self.entered {
      require_installed_local_submission(
        self.scope.leave().map_err(issue => RequestScope(issue)),
      )
      self.entered = false
    }
    let resumed = journal
      .resume_original_read_after_preparation()
      .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    plan.bind(value => resumed.map(_ => value))
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn InstalledLocalSubmission::run_values(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  root_opener : @local_filesystem.LocalRootOpener,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  submitted : InstalledLocalSubmissionReference,
  preparation : @installed_host.NativeClientSubmittedPreparation,
  authoring : @host.ClientAuthoringContextPreparation,
  assets : @host.ClientLocalProductAssets,
  contracts : @client.ClientInstalledSequenceContracts,
  scope : String,
  now : Double,
) -> Result[String, InstalledLocalSubmissionIssue] {
  guard @installed_host.native_client_submitted_preparation(preparation)
    is Computation(prepared) &&
    @values.epoch_milliseconds_timestamp(now.to_int64()) is Some(observed_at) else {
    return Err(Configuration)
  }
  let (principal, connection) = policy.subjects()
  let reference = submitted.reference
  try {
    require_installed_local_submission(
      @installed_host.check_native_client_submission_journal_capacity(
        @installed_host.native_client_submitted_preparation(preparation),
        reference,
        input.intent,
      ).map_err(issue => JournalCapacity(issue)),
    )
    let original = require_installed_local_submission(
      journal
      .record_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        input.intent,
        now,
      )
      .map_err(issue => Journal(issue)),
    )
    if @installed_host.native_client_submitted_run_admission(original)
      is Some(existing) {
      return installed_local_ready_reply(
        existing,
        submitted,
        input.intent,
        installation.namespace_id,
        scope,
        "already_satisfied",
      )
    }
    guard @installed_host.native_client_submitted_preparation_problem(original)
      is None &&
      @host.prepare_source_free_client_request_identity(
        prepared,
        scope,
        @installed_host.native_client_submission_request_id(reference),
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
    let policy_cid = "sha256:" + @sha.hex(@utf8.encode(assets.result_policy))
    journal.run_original_local_values(
      host,
      policy,
      prepared,
      {
        reference,
        attempt: submitted.attempt,
        preparation,
        request,
        namespace_id: installation.namespace_id,
        result_policy_cid: policy_cid,
        result_policy_wire: assets.result_policy,
        result_payload_bytes: installation.result_payload_bytes,
        installation_name: @host.client_local_product_sdk_settings().compute,
        sdk_policy: Some(policy),
      },
      {
        issue_time: observed_at,
        clock: () => @env.now().to_double(),
        publication_time: () => observed_at,
        compile: _ => self.compile(input, journal, contracts),
        adopt: _ => {
          self.adopt_run(input, journal, contracts, request).map(_ => ())
        },
        observe: observe_accepted,
        selection_current: None,
        open_store: () => {
          self.publication_store
          .open(
            runtime,
            journal,
            installation,
            root_opener,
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
        open_work: (run, operation, store) => {
          guard self.managed is Some(managed) else { return Err(Configuration) }
          self.open_values_work(
            host,
            operation,
            principal,
            connection,
            request,
            prepared,
            run.compiled,
            run.definition,
            contracts,
            assets,
            managed,
            store,
          )
        },
        authoring: () => {
          @host.prepared_client_authoring_context_evidence(
            prepared, authoring, 65536, 8192, 64,
          ).map_err(_ => InstalledLocalSubmissionIssue::PublicationUnavailable)
        },
        retain: stage => {
          match stage {
            ResultContexts(contexts) => self.contexts = Some(contexts)
            PreparedSave(pending) => self.pending = Some(pending)
            CommitObserved(
              Published(_)
              | RecordedIndexOnly(_)
              | SaveCancellationConfirmed,
            ) => self.pending = None
            _ => ()
          }
        },
        finish: (accepted, _) => {
          guard @installed_host.native_client_submitted_run_admission(accepted)
            is Some(admitted) else {
            return Err(PublicationUnavailable)
          }
          installed_local_ready_reply(
            admitted,
            submitted,
            input.intent,
            installation.namespace_id,
            scope,
            "recorded",
          )
        },
        refuse: issue => {
          match issue {
            PolicyPreparation(original)
            | Acceptance(original)
            | RetainPolicy(original)
            | CancellationBinding(original) => Journal(original)
            Authority => Journal(@installed_host.Journal(AuthorizationDenied))
            CompiledRunUnavailable
            | ResultPolicyUnavailable
            | DefinitionUnavailable => UnsupportedProfile
            Publisher(original) => Publisher(original)
            Publication(original) => self.publication_issue(original)
            CancellationInstallation | RetentionUnavailable =>
              PublicationUnavailable
          }
        },
      },
    )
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
    CancelledTerminal(original) => Journal(original)
    TerminalObservation(original) => Observation(original)
    Generation(_)
    | Preparation(Limits)
    | ConfirmedIndexOnly
    | TerminalMissing => PublicationUnavailable
  }
}

///|
fn InstalledLocalSubmission::open_values_work(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  managed : @client.ClientInstalledManagedRun,
  store : @local_store.Store,
) -> Result[
  @installed_host.NativeClientValuesWork,
  InstalledLocalSubmissionIssue,
] {
  let requirements = match
    @client.prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capacity(issue))
  }
  guard requirements.finalization_round_limit(prepared) is Some(rounds) else {
    return Err(PublicationUnavailable)
  }
  match
    host.open_original_values_work(
      operation,
      principal,
      connection,
      request,
      prepared,
      compiled,
      definition,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      rounds,
      requirements=Some(requirements),
      managed=Some(managed),
      decision_store=Some(store),
    ) {
    Ok(work) => {
      self.work = Some(work)
      Ok(work)
    }
    Err(failure) => {
      self.work_failure = Some(failure)
      Err(
        Work(@installed_host.native_client_values_work_failure_issue(failure)),
      )
    }
  }
}

///|
#export_name("clientInstalledLocalSubmit")
pub fn client_installed_local_submit(
  original : InstalledLocalRuntime,
  wire : String,
  now : Double,
) -> Result[String, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.runtime is Some(runtime) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  let submitted = journal.with_original_read(host => {
    try {
      let (input, submitted) = require_installed_local_submission(
        installed_local_request_input(wire),
      )
      let policy = require_installed_local_submission(
        journal
        .bind_adopted_sdk_run_policy_in_original_read()
        .map_err(issue => Journal(issue)),
      )
      let (principal, connection) = policy.subjects()
      let scope = require_installed_local_submission(
        journal
        .authority_scope_cid_in_original_read(principal, connection)
        .map_err(issue => Journal(issue)),
      )
      guard policy.sdk_publication_store() is Some(installation) else {
        return Err(Configuration)
      }
      let existing = require_installed_local_submission(
        installed_local_observe_accepted_reply(
          journal,
          policy,
          submitted,
          input,
          installation.namespace_id,
          scope,
          now,
        ),
      )
      if existing is Some(reply) {
        return Ok(reply)
      }
      guard runtime.installed_assets() is Ok((assets, contracts)) else {
        return Err(Environment)
      }
      let descriptor = @json.parse(assets.environment) catch {
        _ => return Err(Environment)
      }
      guard descriptor is Object(fields) &&
        fields.get("evidence_bundle_cid") is Some(String(evidence)) &&
        @host.admit_local_relation_check_environment(
          assets.environment,
          evidence,
        )
        is Some(environment) else {
        return Err(Environment)
      }
      guard original.read.prepare_local_request_scope(input)
        is Some(request_scope) else {
        return Err(Configuration)
      }
      let submission : InstalledLocalSubmission = {
        scope: request_scope,
        parent: None,
        body: None,
        entered: false,
        publication_store: local_store_access(),
        managed: None,
        work: None,
        work_failure: None,
        pending: None,
        preparation_failure: None,
        contexts: None,
      }
      original.submission = Some(submission)
      require_installed_local_submission(
        journal
        .suspend_original_read_for_preparation()
        .map_err(issue => Journal(issue)),
      )
      let prepared = submission.prepare(input, environment)
      let resumed = journal
        .resume_original_read_after_preparation()
        .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
      prepared
      .bind(value => resumed.map(_ => value))
      .bind(parts => {
        let (preparation, authoring) = parts
        submission.run_values(
          host,
          journal,
          runtime,
          original.root_opener,
          policy,
          installation,
          input,
          submitted,
          preparation,
          authoring,
          assets,
          contracts,
          scope,
          now,
        )
      })
    } catch {
      InstalledLocalSubmissionStop(issue) => Err(issue)
    }
  })
  let reply = match submitted {
    Err(issue) => Err(Adoption(issue))
    Ok(reply) => reply.map_err(issue => Submission(issue))
  }
  if original.submission is Some(submission) {
    let cleanup = submission.close()
    if cleanup is Ok(_) {
      original.submission = None
    }
    if reply is Ok(_) && cleanup is Err(issue) {
      return Err(Submission(issue))
    }
  }
  reply
}
