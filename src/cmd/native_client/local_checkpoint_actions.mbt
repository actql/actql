///|
// Exact public selection only. It neither grants resolution nor supplies a
// signing use, and it never aliases a Run ID or discovers a Checkpoint.
fn local_checkpoint_action_selected(
  matches : @argparse.Matches,
  operation : String,
) -> Bool raise ClientStop {
  guard (operation == "approve" || operation == "reject") &&
    matches.subcommand is Some((actual, child)) &&
    actual == operation else {
    return false
  }
  match optional(child, "checkpoint-id") {
    Some(id) => !id.is_empty() && id.length() <= 65536
    None => false
  }
}

///|
priv enum LocalCommandCheckpointComputation {
  ResumeModel(@local_host.NativeLocalCheckpointSelection)
  ResumeReadAccess(@local_host.NativeLocalCheckpointSelection)
}

///|
priv enum LocalCommandCheckpointContinuation {
  ResumeComputation(LocalCommandCheckpointComputation)
  ResumePreparation(@local_host.NativeLocalPreparationSelection)
  ObserveReconciliation(LocalCommonStatusSelection)
  RunRegisteredEffect
}

///|
// A registered Effect borrows its answer in the same Read. Earlier
// checkpoints return the Read before entering the original computation.
async fn LocalCommandPreparationOriginal::execute_original_checkpoint_command(
  self : Self,
  runtime : LocalPackagedRuntime?,
  operation : String,
  input_root : String,
  child : @argparse.Matches,
  select : (@local_host.NativeLocalJournalCapture) -> LocalCommandConfiguration raise ClientStop,
) -> String raise ClientStop {
  let preparation : Ref[
    (LocalCommandConfiguration, @local_host.NativeLocalPreparationSelection)?,
  ] = Ref(None)
  let computation : Ref[
    (LocalCommandConfiguration, LocalCommandCheckpointComputation)?,
  ] = Ref(None)
  let approve_waits = operation == "approve" &&
    child.flags.get("wait").unwrap_or(false)
  let return_run_state = operation == "reconcile" || approve_waits
  let waited_effect : Ref[LocalCommandConfiguration?] = Ref(None)
  let observation : Ref[
    (LocalCommandConfiguration, LocalCommonStatusSelection)?,
  ] = Ref(None)
  let reply = self.present_command((_, capture) => {
    let configuration = select(capture)
    let continuation = Ref(None)
    let body = if operation == "reconcile" {
      self.reconcile_saved_run(
        capture, configuration, input_root, child, continuation,
      )
    } else {
      self.answer_checkpoint_by_id_in_original_read(
        capture, configuration, operation, child, continuation,
      )
    }
    match self.recover_command_observations(capture) {
      Ok(_) => ()
      Err(message) => stop(message)
    }
    match continuation.val {
      Some(RunRegisteredEffect) => {
        let state = self.continue_registered_effect_in_original_read(
          capture, configuration,
        )
        if return_run_state {
          self.run_reply = Some(RunJson)
        }
        if approve_waits &&
          state.has_published_manifest() &&
          state.owner_observation()
          is Some({ status: @publication.Succeeded, .. }) {
          waited_effect.val = Some(configuration)
        }
        PresentedCommand(state.wire())
      }
      Some(ResumePreparation(selected)) => {
        preparation.val = Some((configuration, selected))
        PresentedCommand(body)
      }
      Some(ResumeComputation(resuming)) => {
        computation.val = Some((configuration, resuming))
        PresentedCommand(body)
      }
      Some(ObserveReconciliation(selected)) => {
        observation.val = Some((configuration, selected))
        PresentedCommand(body)
      }
      None => PresentedCommand(body)
    }
  })
  if observation.val is Some((configuration, selected)) {
    command_preparation_result(
      self.close_run_observation(mode=ReturnObservationForContinuation),
    )
    self.reply_outcome = None
    self.run_reply = Some(RunJson)
    let current = self.complete_observed_model(
      configuration, selected, input_root, operation, child,
    )
    return self.present_command((host, capture) => {
      let saved = self.observe_reconciliation_in_original_read(
        host,
        capture,
        configuration,
        current.authority,
        current.original,
        current.namespace_id,
      )
      PresentedCommand(saved.wire())
    })
  }
  if preparation.val is Some((configuration, selected)) {
    command_preparation_result(
      self.close_run_observation(mode=ReturnObservationForContinuation),
    )
    self.reply_outcome = None
    return self.resume_approved_preparation(
      runtime.unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable")),
      configuration,
      selected,
      input_root,
      operation,
      child,
    )
  }
  let (configuration, checkpoint) = if computation.val
    is Some((configuration, continuation)) {
    command_preparation_result(
      self.close_run_observation(mode=ReturnObservationForContinuation),
    )
    self.reply_outcome = None
    match continuation {
      ResumeReadAccess(selected) =>
        return self.resume_original_target_read(
          runtime.unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable")),
          configuration,
          selected,
          input_root,
          operation,
          child,
        )
      ResumeModel(selected) => {
        let (wire, observation) = self.resume_original_model(
          configuration,
          selected,
          input_root,
          operation,
          child,
          observe_after_return=return_run_state,
        )
        guard observation is Some(checkpoint) else { return wire }
        (configuration, checkpoint)
      }
    }
  } else if waited_effect.val is Some(configuration) {
    guard self.registered_effect_stop is Some((_, checkpoint)) else {
      stop("LocalCheckpointContinuationUnavailable")
    }
    let stopped = command_preparation_result(self.close_run_work())
    guard stopped is Some(state) else {
      stop("LocalOriginalRunStateUnavailable")
    }
    guard state.has_published_manifest() &&
      state.owner_observation()
      is Some(
        { status: @publication.Succeeded, physical_stop_confirmed: true, .. },
      ) else {
      self.reply_outcome = Some(Ok(state.wire()))
      return state.wire()
    }
    (configuration, checkpoint)
  } else {
    return reply
  }
  self.observe_checkpoint_after_return(
    runtime, configuration, input_root, child, checkpoint,
  )
}

///|
// Observe the same Run after the writer returns. The saved checkpoint owns
// its waiting state and only the retained control can confirm a stop.
async fn LocalCommandPreparationOriginal::observe_checkpoint_after_return(
  self : Self,
  runtime : LocalPackagedRuntime?,
  configuration : LocalCommandConfiguration,
  input_root : String,
  child : @argparse.Matches,
  checkpoint : @local_host.NativeLocalCheckpointSelection,
) -> String raise ClientStop {
  guard runtime is Some(runtime) else {
    stop("LocalCheckpointContinuationUnavailable")
  }
  command_preparation_result(self.close_publication_entrance())
  // The applied state was only an intermediate reply. Reopen the same
  // command's Journal Read before presenting the authorized observation.
  self.reply_outcome = None
  command_preparation_result(self.prepare_run_observation_operation())
  let failure : Ref[String?] = Ref(None)
  let selected = match
    self.status_read_scope((_, capture) => {
      select_common_status_in_original_read(
        capture,
        configuration,
        input_root,
        "status",
        child,
        failure,
        admitted_checkpoint=Some(checkpoint),
      )
    }) {
    Ok(selected) => selected
    Err(issue) => stop(local_common_status_failure(issue, failure.val))
  }
  let (sample, _) = self.common_status_sample(
    configuration,
    runtime,
    selected,
    by_reference=false,
  )
  guard self.current_selected_status(selected.authority) else {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  let wire = local_status_watch_sample_json(sample)
  self.reply_outcome = Some(Ok(wire))
  wire
}

///|
// The exact public selector reaches only the original Host-owned Checkpoint.
// No caller-supplied body, resolution ID, key, Boolean or signature is accepted.
fn LocalCommandPreparationOriginal::answer_checkpoint_by_id_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  operation : String,
  child : @argparse.Matches,
  pending_resume : Ref[LocalCommandCheckpointContinuation?],
) -> String raise ClientStop {
  if operation != "approve" && child.flags.get("wait").unwrap_or(false) {
    stop("LocalCheckpointContinuationUnavailable")
  }
  let settings = configuration.settings
  let id = required(child, "checkpoint-id")
  let signer = optional(child, "signer")
  if settings.run_file is Some(file) && configuration.run_original is Some(_) {
    let run = configuration.run_installation(
      file,
      local_host_result(capture.selected_configuration_in_original_read(file)),
    )
    if local_host_result(
        capture.lookup_preparation_by_id_in_original_read(
          settings.principal,
          settings.connection,
          run.namespace_id,
          id,
        ),
      )
      is Some(selected) {
      if signer is Some(_) {
        stop("LocalConfiguredCheckpointSignerUnavailable")
      }
      let policy = local_registered_checkpoint_policy(capture, configuration)
      let runtime = self.runtime.unwrap_or_else(() => {
        stop("LocalCheckpointReadUnavailable")
      })
      local_host_result(
        capture.bind_adopted_sdk_runtime_in_original_read(runtime, policy),
      )
      |> ignore
      let (store, _) = self.open_admitted_run_observation_store(capture, run)
      let (wire, pending) = command_preparation_result(
        capture
        .answer_preparation_in_original_read(
          policy,
          selected,
          store,
          if operation == "approve" {
            Approve
          } else {
            Reject
          },
          Ref(false),
        )
        .map_err(issue => CommandSavedResolution(issue)),
      )
      pending_resume.val = pending.map(original => ResumePreparation(original))
      return wire
    }
  }
  let lookup = local_host_result(
    capture.lookup_original_checkpoint_by_id_in_original_read(
      settings.principal,
      settings.connection,
      id,
      @env.now().to_double(),
    ),
  )
  let selected = match lookup {
    Ok(Some(value)) => value
    Ok(None) => stop("LocalOriginalCheckpointUnavailable")
    Err(_) => stop("LocalCheckpointReadUnavailable")
  }
  if selected.checkpoint_kind() == @checkpoint.ModelInvocation {
    return self.answer_model_checkpoint_in_original_read(
      capture,
      configuration,
      selected,
      signer,
      operation == "approve",
      pending_resume,
    )
  }
  let project_file_store_only = self.project is None &&
    settings.effect_http_installation is None
  if self.project is None &&
    selected.checkpoint_kind() != @checkpoint.EffectSet &&
    (
      project_file_store_only ||
      selected.checkpoint_kind() != @checkpoint.ReadAccess
    ) {
    stop("LocalCheckpointContinuationUnavailable")
  }
  self.run_saved_checkpoint_effect(
    capture,
    configuration,
    selected,
    if operation == "approve" {
      Approve
    } else {
      Reject
    },
    pending_resume,
    signer~,
    project_file_store_only~,
  )
}

///|
fn LocalCommandPreparationOriginal::answer_model_checkpoint_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  signer : String?,
  approve : Bool,
  pending_resume : Ref[LocalCommandCheckpointContinuation?],
) -> String raise ClientStop {
  guard configuration.model_authorization is Some(authorization) &&
    self.host is Some(host) &&
    self.pair is Some(pair) else {
    stop("LocalModelAuthorizationOriginalNotSelected")
  }
  let (run, managed) = local_original_model_store_selection(
    capture, configuration,
  )
  // SDK result settings already bind their Runtime in this Read. The
  // explicit operator path must attach its original before Store activation.
  if configuration.adopted_sdk() is None {
    let runtime = self.runtime.unwrap_or_else(() => {
      stop("LocalCheckpointReadUnavailable")
    })
    configuration.bind_original_model_operator_runtime(
      capture,
      runtime,
      configuration.settings.run_file.unwrap(),
    )
  }
  let library = host
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  let store = self.open_run_observation_store(library, managed, run)
  let settings = configuration.settings
  let answered = capture
    .answer_registered_model_checkpoint(
      selected,
      authorization,
      settings.principal,
      settings.connection,
      run.namespace_id,
      store,
      signer,
      approve,
    )
    .map_err(issue => {
      match issue {
        @local_host.RegisteredModelAnswerOriginal(original)
        | @local_host.RegisteredModelAnswerCommitUnconfirmed(original) =>
          self.retain_primary(CommandAdoption(original))
        _ => ()
      }
      "LocalCheckpointResolutionUnavailable"
    })
  let answer = match answered {
    Ok(value) => value
    Err(message) => stop(message)
  }
  let (_, continuation) = local_host_result(
    selected.project_configured_answer(answer),
  )
  pending_resume.val = continuation.map(value => {
    ResumeComputation(ResumeModel(value))
  })
  if continuation is Some(_) {
    return ""
  }
  match answer {
    @run_host.CommittedCheckpointAnswer(decision) => decision.state.wire
    @run_host.DuplicateCheckpointAnswer(_, _, _, _, _, _) =>
      stop("LocalCheckpointAlreadyAnswered")
    @run_host.ConflictingCheckpointAnswer =>
      stop("LocalCheckpointAnswerConflict")
    @run_host.ExpiredCheckpointAnswer => stop("LocalCheckpointExpired")
  }
}

///|
// The existing public ref commits only matched already-held publication
// evidence. A ref supplies identity and never approves or dispatches a row.
fn LocalCommandPreparationOriginal::reconcile_saved_run(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  input_root : String,
  child : @argparse.Matches,
  pending_resume : Ref[LocalCommandCheckpointContinuation?],
) -> String raise ClientStop {
  let reference = match optional(child, "run") {
    Some(id) => {
      let settings = configuration.settings
      let (authority, original) = local_host_result(
        capture.lookup_retained_run_id_in_original_read(
          settings.principal,
          settings.connection,
          id,
        ),
      )
      local_original_run_reference(
        original.definition(),
        authority.run_read_scope(),
      )
    }
    None => json_file(input_root, required(child, "ref-file"), 4096L)
  }
  guard wire_run_ref_shape(reference) &&
    reference is Object(fields) &&
    json_text(fields, "namespaceId") is Some(namespace_id) &&
    json_text(fields, "authorityScopeCid") is Some(scope) &&
    json_text(fields, "runDefinitionCid") is Some(definition) &&
    configuration.settings.run_file is Some(run_file) else {
    stop("LocalOriginalRunReferenceMismatch")
  }
  let run = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  if run.namespace_id != namespace_id {
    stop("LocalOriginalRunReferenceMismatch")
  }
  let settings = configuration.settings
  let ports : @local_host.NativeLocalRunReconciliationPorts[
    () -> String raise ClientStop,
  ] = {
    stopped: saved => () => saved.wire(),
    observe: () => {
      fn() raise ClientStop {
        let failure = Ref(None)
        let observation = match
          select_common_status_in_original_read(
            capture,
            configuration,
            input_root,
            "reconcile",
            child,
            failure,
            admitted_reference=Some(reference),
          ) {
          Ok(value) => value
          Err(issue) => stop(local_common_status_failure(issue, failure.val))
        }
        pending_resume.val = Some(ObserveReconciliation(observation))
        ""
      }
    },
    model: checkpoint => {
      () => {
        pending_resume.val = Some(ResumeComputation(ResumeModel(checkpoint)))
        ""
      }
    },
    read_access: checkpoint => {
      () => {
        pending_resume.val = Some(
          ResumeComputation(ResumeReadAccess(checkpoint)),
        )
        ""
      }
    },
    effect: checkpoint => {
      fn() raise ClientStop {
        self.run_saved_checkpoint_effect(
          capture,
          configuration,
          checkpoint,
          Reconcile,
          pending_resume,
          project_file_store_only=false,
        )
      }
    },
  }
  match
    capture.reconcile_original_run_in_original_read(
      (settings.principal, settings.connection),
      namespace_id,
      scope,
      definition,
      @env.now().to_double(),
      self.reconciliation_recovery_ports(capture, configuration, namespace_id),
      ports,
    ) {
    Ok(continue_run) => continue_run()
    Err(issue) => raise issue
  }
}

///|
fn LocalCommandPreparationOriginal::target_resume_status_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  namespace_id : String,
  scope : String,
  definition : String,
) -> String raise ClientStop {
  let settings = configuration.settings
  let authority = match
    capture.admit_run_read_in_original_read(
      settings.principal,
      settings.connection,
    ) {
    Ok(authority) => authority
    Err(RunReadScope(issue)) => stop(local_host_issue(issue))
    Err(RunReadDenied) => stop("LocalRunStateReadAuthorizationDenied")
    Err(RunReadUnavailable) => stop("LocalOriginalRunStateUnavailable")
  }
  let (original, _) = local_host_result(
    capture.lookup_retained_local_run_in_original_read(
      authority, namespace_id, scope, definition,
    ),
  )
  guard capture.original_host() is Some(host) else {
    stop("LocalOriginalRunStateUnavailable")
  }
  self
  .observe_reconciliation_in_original_read(
    host, capture, configuration, authority, original, namespace_id,
  )
  .wire()
}

///|
fn LocalCommandPreparationOriginal::observe_reconciliation_in_original_read(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  authority : @local_host.NativeLocalPolicyAuthority,
  original : @local_host.NativeClientOriginalRunSelection,
  namespace_id : String,
) -> @local_host.NativeClientSavedRunState raise ClientStop {
  let observation = @local_host.native_saved_run_status_observation(
    local_host_result(
      capture.restore_status_original_in_original_read(
        authority,
        original,
        @env.now().to_double(),
        reconcile_unobserved_start=true,
      ),
    ),
  )
  match observation {
    Ok(
      @local_host.RetainedStatus(saved)
      | @local_host.ReadPublishedStatus(saved),
    ) => saved
    Ok(@local_host.ReadModelTerminalStatus) => {
      guard self.runtime is Some(physical) else {
        stop("LocalOriginalRunStateUnavailable")
      }
      self.read_model_terminal_observation_state(
        host,
        capture,
        configuration,
        local_packaged_runtime_from_physical(physical),
        authority,
        original,
        namespace_id,
      )
    }
    Err(issue) => stop(local_saved_state_issue(issue))
  }
}

///|
fn local_saved_effect_answer_issue(
  issue : @local_host.NativeLocalSavedEffectAnswerIssue,
) -> LocalCommandPreparationIssue {
  if issue.public_application_refusal() is Some(refusal) {
    return CommandSavedEffectRefusal(refusal)
  }
  match issue {
    SavedEffectAnswerAdoption(cause) => CommandAdoption(cause)
    SavedEffectAnswerRequestScope(Host(cause)) => CommandHost(cause)
    SavedEffectAnswerRequestScope(Domain(cause)) => CommandDomain(cause)
    SavedEffectAnswerRequestScope(Execution(cause)) =>
      CommandRetainedExecution(cause)
    SavedEffectAnswerStoreOperation(cause) => CommandStoreOperation(cause)
    SavedEffectAnswerSigning(cause) => CommandSavedResolution(cause)
    SavedEffectAnswerEntry(EffectEntry(cause)) => CommandSavedFileEntry(cause)
    SavedEffectAnswerEntry(_) => CommandUnavailable
    SavedEffectAnswerResume(cause) => CommandSavedFileResume(cause)
    SavedEffectAnswerApplication(cause) =>
      match cause {
        Journal(original) => CommandStoreOperation(original)
        Publication(original) => CommandSavedEffectPublication(original)
        Preflight(_) => CommandUnavailable
        Resume(original) => CommandSavedFileResume(original)
        Entry(original) => CommandSavedFileEntry(original)
        Physical(original) => CommandBusinessSource(original)
        Resource(original) => CommandSavedFileResource(original)
      }
    SavedEffectAnswerPublication(cause) => CommandSavedEffectPublication(cause)
    SavedEffectAnswerOutput(cause) => CommandSavedEffectOutput(cause)
    SavedEffectAnswerCompletion(cause) => CommandSavedEffectCompletion(cause)
  }
}

///|
fn LocalCommandPreparationOriginal::run_saved_checkpoint_effect(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  action : @local_host.NativeLocalConfiguredEffectAction,
  pending_resume : Ref[LocalCommandCheckpointContinuation?],
  signer~ : String? = None,
  project_file_store_only~ : Bool,
) -> String raise ClientStop {
  guard self.host is Some(host) &&
    self.runtime is Some(runtime) &&
    self.business is Some(business) &&
    self.run_observation is Some(observation) &&
    observation.saved_effect_answer is None &&
    configuration.settings.run_file is Some(run_file) else {
    stop("LocalCheckpointReadUnavailable")
  }
  let settings = configuration.settings
  let policy = match configuration.adopted_sdk() {
    Some(adopted) => {
      local_host_result(
        capture.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          adopted.policy,
        ),
      )
      |> ignore
      Some(adopted.policy)
    }
    None if self.project is None && settings.effect_http_installation is Some(_) => {
      let policy = local_registered_checkpoint_policy(capture, configuration)
      // A saved approval skips Program checking. Bind the Site runtime to the
      // selected Environment bytes and evidence from this same adoption Read.
      let admitted = if action is Approve &&
        configuration.sources.https_site() is Some(_) {
        Some(local_resume_base_environment(capture, configuration))
      } else {
        None
      }
      local_host_result(
        capture.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          policy,
          admitted_environment=admitted,
        ),
      )
      |> ignore
      Some(policy)
    }
    None => {
      local_host_result(
        capture.bind_packaged_runtime_in_original_read(
          runtime,
          settings.principal,
          settings.connection,
          configuration.environment_name,
          run_file,
          "runtime.json",
        ),
      )
      |> ignore
      None
    }
  }
  let installation = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  let (store, operation) = self.open_admitted_run_observation_store(
    capture, installation,
  )
  let file_writes = match
    self.project.bind(project => project.mock_declarations) {
    Some(mock) => {
      if action is (Approve | Reconcile) {
        self.bind_project_mock_runtime(runtime, capture, settings.principal)
      }
      Some(
        (
          mock.live_write_installations(),
          Some(subject => mock.verify_restored_static_request_policy(subject)),
        ),
      )
    }
    None => if policy is Some(_) { None } else { Some(([], None)) }
  }
  let saved = @local_host.NativeLocalSavedEffectAnswer::new(
    host.prepare_local_request_scope(()),
  )
  observation.saved_effect_answer = Some(saved)
  let answer = saved.configured_action(
    business.profile.limits,
    capture,
    operation,
    store,
    runtime,
    {
      subjects: (settings.principal, settings.connection),
      run_file,
      installation,
      policy,
      physical_domain_bytes: Some(business.profile.domain_bytes),
      file_writes,
      observe_publication: receipt => {
        business.run_receipt_original = Some(FreshRunReceipt(receipt))
      },
    },
    selected,
    action,
    @env.now().to_double(),
    signer~,
    project_file_store_only~,
  )
  match answer {
    Ok(SavedEffectAnswered(wire)) => wire
    Ok(SavedEffectApprovedForDispatch(wire, original)) => {
      pending_resume.val = if original.checkpoint_kind() ==
        @checkpoint.ReadAccess {
        Some(ResumeComputation(ResumeReadAccess(original)))
      } else {
        self.registered_effect_stop = Some((saved, original))
        Some(RunRegisteredEffect)
      }
      wire
    }
    Ok(SavedEffectReviewerRejected) =>
      stop("LocalCheckpointResolutionUnavailable")
    Err(SavedEffectAnswerAdoption(Journal(ForeignRun))) if project_file_store_only =>
      stop("LocalCheckpointContinuationUnavailable")
    Err(SavedEffectAnswerSigning(SavedResolutionUnavailable)) if signer
      is Some(_) => stop("LocalConfiguredCheckpointSignerUnavailable")
    Err(SavedEffectAnswerSigning(cause)) => {
      self.retain_primary(CommandSavedResolution(cause))
      stop(
        if action is Reconcile {
          "LocalPublicationNeedsReconciliation"
        } else {
          "LocalCheckpointResolutionUnavailable"
        },
      )
    }
    Err(issue) =>
      command_preparation_result(Err(local_saved_effect_answer_issue(issue)))
  }
}

///|
/// A target read unlocks computation only. The resumed Effect still needs its
/// own proposal, Preview and approval. No command input can replace the intent.
async fn LocalCommandPreparationOriginal::resume_original_target_read(
  self : Self,
  runtime : LocalPackagedRuntime,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  self.present_command((host, capture) => {
    guard self.inner_library is Some(crypto) &&
      self.publication_entrance is Some(_) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    let settings = configuration.settings
    let (run, _) = local_original_model_store_selection(capture, configuration)
    let (original, target_read) = if configuration.adopted_sdk() is None &&
      settings.effect_http_installation is Some(_) {
      let (submitted, target) = local_host_result(
        capture.read_target_resume_preparation_in_original_read(
          selected,
          settings.principal,
          settings.connection,
          run.namespace_id,
        ),
      )
      (submitted, Some(target))
    } else {
      let (submitted, _) = local_host_result(
        capture.read_target_resume_input_in_original_read(
          selected,
          settings.principal,
          settings.connection,
          run.namespace_id,
        ),
      )
      (submitted, None)
    }
    guard self.prepare_business_submission(
        host,
        capture,
        configuration,
        runtime,
        input_root,
        operation,
        child,
        resumed_input=Some(original),
        target_read~,
      )
      is Ok(business) else {
      stop("LocalSubmissionAcceptanceUnknown")
    }
    local_effect_prepare_start(
      host,
      settings,
      crypto,
      business.preparation,
      selected.reference(),
      original,
      business.run_installation,
      business.scope,
      business~,
      target_recovery=Some({
        selected,
        answer_origin: @local_host.AdoptedLocalCheckpointAnswer,
      }),
    )
    PresentedCommand(
      self.target_resume_status_in_original_read(
        capture,
        configuration,
        run.namespace_id,
        business.scope,
        selected.run_definition_cid(),
      ),
    )
  })
}

///|
/// Resume through the ordinary computation path with the original receipt.
/// The CLI cannot supply input, a new nonce or a second preparation attempt.
async fn LocalCommandPreparationOriginal::resume_approved_preparation(
  self : Self,
  runtime : LocalPackagedRuntime,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalPreparationSelection,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  self.present_command((host, capture) => {
    guard self.inner_library is Some(crypto) &&
      self.host is Some(physical) &&
      self.pair is Some(pair) &&
      self.publication_entrance is Some(_) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    let settings = configuration.settings
    let (run, _) = local_original_model_store_selection(capture, configuration)
    let approved = local_host_result(
      capture.read_preparation_resume_input_in_original_read(
        selected,
        settings.principal,
        settings.connection,
        run.namespace_id,
      ),
    )
    let sqlite = physical
      .borrow_local_host_sqlite(pair)
      .unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
    guard self.prepare_business_submission(
        host,
        capture,
        configuration,
        runtime,
        input_root,
        operation,
        child,
        resumed_input=Some(approved.submitted()),
      )
      is Ok(business) else {
      stop("LocalSubmissionAcceptanceUnknown")
    }
    PresentedCommand(
      local_submission_start(
        host,
        settings,
        crypto,
        sqlite,
        business.environment,
        child,
        business,
        approved_preparation=Some(approved),
      ),
    )
  })
}
