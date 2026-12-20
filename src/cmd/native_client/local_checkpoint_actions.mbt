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
// The exact public selector reaches only the original Host-owned Checkpoint.
// No caller-supplied body, resolution ID, key, Boolean or signature is accepted.
fn LocalCommandPreparationOriginal::answer_checkpoint_by_id_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  operation : String,
  child : @argparse.Matches,
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  if operation != "approve" && child.flags.get("wait").unwrap_or(false) {
    stop("LocalCheckpointContinuationUnavailable")
  }
  let settings = configuration.settings
  let id = required(child, "checkpoint-id")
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
  let signer = optional(child, "signer")
  if selected.checkpoint_kind() == @checkpoint.ModelInvocation {
    return self.answer_model_checkpoint_in_original_read(
      capture,
      configuration,
      selected,
      signer,
      operation == "approve",
      model_resume,
    )
  }
  if signer is Some(_) {
    stop("LocalConfiguredCheckpointSignerUnavailable")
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
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  guard configuration.model_authorization is Some(authorization) &&
    self.host is Some(host) &&
    self.pair is Some(pair) else {
    stop("LocalModelAuthorizationOriginalNotSelected")
  }
  let (run, managed) = local_original_model_store_selection(
    capture, configuration,
  )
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
  model_resume.val = continuation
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
fn LocalCommandPreparationOriginal::reconcile_saved_file_by_ref(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  input_root : String,
  child : @argparse.Matches,
  model_resume : Ref[@local_host.NativeLocalCheckpointSelection?],
) -> String raise ClientStop {
  let reference = json_file(input_root, required(child, "ref-file"), 4096L)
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
  if self.reconcile_cancelled_effect_save(
      capture, configuration, scope, namespace_id, definition,
    )
    is Some(wire) {
    return wire
  }
  let settings = configuration.settings
  let selected = local_host_result(
    capture.lookup_resuming_checkpoint_for_run_in_original_read(
      settings.principal,
      settings.connection,
      scope,
      definition,
      @env.now().to_double(),
    ),
  )
  if selected.checkpoint_kind() == @checkpoint.ModelInvocation {
    model_resume.val = Some(selected)
    return ""
  }
  guard selected.checkpoint_kind() == @checkpoint.EffectSet else {
    stop(local_host_issue(Journal(ForeignRun)))
  }
  self.run_saved_checkpoint_effect(capture, configuration, selected, Reconcile)
}

///|
// The actual cold command retains its original reader BEFORE restoration. It
// opens only the already existing bound Store, never Program/Model inputs or
// a replacement Run. Signing/admission remain separate from this read step.
fn LocalCommandPreparationOriginal::restore_checkpoint_review(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
) -> Unit raise ClientStop {
  native_timing_begin(38)
  defer native_timing_end(38)
  guard self.journal is Some(actual) &&
    physical_equal(actual, capture) &&
    self.run_observation is Some(observation) &&
    observation.saved_effect_review is None &&
    self.host is Some(host) &&
    self.pair is Some(pair) &&
    self.runtime is Some(runtime) &&
    self.saved_observation_business_disjoint() &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed else {
    stop("LocalCheckpointReadUnavailable")
  }
  let settings = configuration.settings
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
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
  let body = local_host_result(
    capture.selected_configuration_in_original_read(run_file),
  )
  let installation = configuration.run_installation(run_file, body)
  let managed = local_host_result(capture.managed_root_path_in_original_read()).unwrap_or_else(() => {
      stop("LocalManagedRootRequired")
    },
  )
  let sqlite = host
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalCheckpointReadUnavailable"))
  let store = self.open_run_observation_store(sqlite, managed, installation)
  local_host_result(
    capture.restore_saved_effect_review_in_original_read(
      store,
      selected,
      settings.principal,
      settings.connection,
      installation.namespace_id,
      () => @env.now().to_double(),
      review => observation.saved_effect_review = Some(review),
    ),
  )
  |> ignore
}

///|
fn local_saved_effect_answer_issue(
  issue : @local_host.NativeLocalSavedEffectAnswerIssue,
) -> LocalCommandPreparationIssue {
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
  action : @local_host.NativeLocalEffectCheckpointAction,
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
  )
  match answer {
    Ok(wire) => wire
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
