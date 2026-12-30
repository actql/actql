///|
// Only actual CLI outcomes: an authenticated accepted original is observed
// through its existing lookup. A newly saved waiting checkpoint is still
// neither approval nor a completed mutation.
priv enum LocalEffectPreflightStatus {
  AlreadyAccepted
  AuthoritySupplierUnavailable
}

///|
fn[T] local_effect_compilation_result(
  result : Result[T, @local_host.NativeLocalEffectCompilationIssue],
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) =>
      stop(
        match issue {
          PreparationRequired => "LocalEffectPreparationRequired"
          RequestUnavailable => "LocalEffectRequestIdentityUnavailable"
          NormalizationProfileNotInstalled | ModelRegistrationConflict =>
            issue.submission_refusal().unwrap().0
          NormalizationUnavailable => "LocalOriginalNormalizationNotInstalled"
          CompilationUnavailable | Compilation(_) =>
            "LocalEffectCompilationNotReady"
          RunUnavailable => "LocalEffectRunNotReady"
          DefinitionUnavailable => "LocalEffectRunDefinitionNotReady"
          MaterialsCapacity | MaterialPreparation(_) =>
            issue
            .submission_refusal()
            .map(problem => problem.0)
            .unwrap_or("LocalEffectOriginalMaterialsUnavailable")
          MaterialsUnavailable => "LocalEffectOriginalMaterialsUnavailable"
          ModelWorkUnavailable => "LocalOriginalModelWorkUnavailable"
          EffectModelPreparation(_) =>
            issue
            .submission_refusal()
            .map(problem => problem.0)
            .unwrap_or("LocalOriginalModelWorkUnavailable")
        },
      )
  }
}

///|
fn LocalCommandPreparationOriginal::effect_preparation_stop(
  self : Self,
  issue : @local_host.NativeLocalEffectPreparationIssue,
) -> Bool raise ClientStop {
  match issue {
    Compilation(EffectModelPreparation(cause)) =>
      stop(self.effect_model_plan_stop(cause))
    Compilation(cause) => local_effect_compilation_result(Err(cause))
    Original => stop("LocalBusinessOriginalUnavailable")
    Runtime => stop("LocalOriginalEffectPlanUnavailable")
    SourceSelection(cause) =>
      self.require_effect_sources(Err(cause.managed_issue()))
    ModelWork(cause) => {
      self.retain_primary(CommandBusinessModel(cause))
      stop("LocalOriginalModelWorkUnavailable")
    }
    Construction(TargetUnavailable) =>
      stop("LocalOriginalEffectImplementationUnavailable")
    Construction(CapacityUnavailable | ModelDemand(ExecutionCapacity)) =>
      stop("LocalOriginalEffectCapacityUnavailable")
    Construction(ModelDemand(PublicationCapacity)) =>
      stop("LocalOriginalModelPublicationCapacityUnavailable")
    Construction(HttpSourceUnavailable) =>
      stop("LocalOriginalModelHttpEffectUnavailable")
    Construction(Managed(cause))
    | RegisteredPlan(cause)
    | Adoption(Plan(cause)) => {
      self.retain_primary(CommandBusinessEffectProposals(Managed(cause)))
      stop("LocalOriginalEffectPlanUnavailable")
    }
    Adoption(ModelBounds) => stop("LocalOriginalModelBoundsUnavailable")
    Adoption(ModelScope(_)) => stop("LocalOriginalModelScopeUnavailable")
    Construction(ModelUnavailable | ModelDemand(Managed)) | Adoption(_) =>
      stop("LocalOriginalEffectPlanUnavailable")
  }
}

///|
fn local_effect_request_identity(
  preparation : @local_host.NativeClientSubmittedPreparation,
  scope : String,
  request_id : String,
  submitted_input_cid~ : String? = None,
) -> @run_host.ClientRequestIdentity raise ClientStop {
  local_effect_compilation_result(
    @local_host.native_local_effect_request_identity(
      preparation,
      scope,
      request_id,
      submitted_input_cid~,
    ),
  )
}

///|
// AlreadyAccepted means only authenticated retained acceptance requiring lookup.
// AuthoritySupplierUnavailable records completed preflight, never admission or
// a retry permit; other unsupported/refused conditions still raise.
// Called by the actual CLI Effect preparation branch. The installed Native
// Model path accepts the same originals and captures its actual file Sources.
// Other profiles remain preflight-only. No branch issues approval or a grant.
async fn local_effect_prepare_start(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  preparation : @local_host.NativeClientSubmittedPreparation,
  reference : @local_host.NativeClientSubmissionReference,
  submitted : @local_host.NativeClientSubmittedIntentRecord,
  run : LocalRunInstallation,
  scope : String,
  business~ : LocalCommandBusinessPreparation,
  target_recovery~ : @local_host.NativeLocalTargetReadRecovery? = None,
) -> LocalEffectPreflightStatus raise ClientStop {
  let submitted_cid = @run_host.client_submitted_intent_cid(
    @local_host.native_client_submitted_intent(submitted),
  )
  let submitted_reference = @local_host.native_client_submitted_intent_reference(
    submitted,
  )
  if submitted_cid !=
    @local_host.native_client_submitted_preparation_intent_cid(preparation) ||
    @local_host.native_client_submission_reference_wire(submitted_reference) !=
    @local_host.native_client_submission_reference_wire(reference) {
    stop("LocalEffectRequestIdentityUnavailable")
  }
  // Verify the selected Request before choosing its Effect material identity.
  // Direct setup has its own preparation from the same Submission.
  if !physical_equal(business.preparation, preparation) ||
    @run_host.client_submitted_intent_cid(business.intent) != submitted_cid {
    stop("LocalEffectRequestIdentityUnavailable")
  }
  local_effect_prepare_start_with_clocks(
    host,
    settings,
    crypto,
    preparation,
    reference,
    run,
    scope,
    local_utc_now,
    () => @env.now().to_double(),
    business~,
    submitted_input_cid=submitted_cid,
    submitted~,
    target_recovery~,
  )
}

///|
// Same trusted CLI clock ports, made explicit for controlled Source tests.
// No public option, new clock source or execution authority is introduced.
async fn local_effect_prepare_start_with_clocks(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  preparation : @local_host.NativeClientSubmittedPreparation,
  reference : @local_host.NativeClientSubmissionReference,
  installed : LocalRunInstallation,
  scope : String,
  utc_now : () -> String,
  epoch_now : () -> Double,
  business~ : LocalCommandBusinessPreparation,
  target_recovery~ : @local_host.NativeLocalTargetReadRecovery? = None,
  submitted_input_cid~ : String,
  submitted~ : @local_host.NativeClientSubmittedIntentRecord,
) -> LocalEffectPreflightStatus raise ClientStop {
  let submit_allowed = () => {
    local_submit_allowed(host, settings, crypto, scope, business=Some(business))
  }
  if !submit_allowed() {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let request_id = @local_host.native_client_submission_request_id(reference)
  let request = local_effect_request_identity(
    preparation,
    scope,
    request_id,
    submitted_input_cid=Some(submitted_input_cid),
  )
  let observed_at = utc_now()
  // The existing Owner looks up this exact request before issuing a Policy.
  // A concurrent accepted request selects its saved original, not this clock.
  let binding = local_run_policy_binding(settings, business)
  let selected = local_business_policy_result(
    business,
    business.capture.prepare_local_compiled_run_in_original_read(
      binding,
      reference,
      preparation,
      request,
      observed_at,
      epoch_now(),
      target_recovery~,
    ),
  )
  let (run, now, until) = match selected {
    Ok(ObserveAcceptedRun) => {
      if !submit_allowed() {
        stop("LocalSubmissionAuthorizationDenied")
      }
      return AlreadyAccepted
    }
    Ok(PrepareCompiledRun(retention, issued_at, until)) =>
      ({ ..installed, retention, }, issued_at, until)
    Ok(RetentionUnavailable) => stop("LocalResultRetentionUnavailable")
    Err(_) => stop("LocalRunPolicyPreparationUnavailable")
  }
  let configuration_cid = local_host_result(
    business.capture.configuration_in_original_read(),
  ).configuration_cid()
  let submitted_preparation = @local_host.native_client_submitted_preparation(
    preparation,
  )
  let registered_effect = match submitted_preparation {
    EffectComputation(prepared) =>
      local_host_result(
        business.capture.prepare_registered_effect_in_original_read(
          prepared,
          Some(native_registered_create_sizing()),
          store_principal=Some(settings.principal),
        ),
      )
    _ => None
  }
  let selection = match (registered_effect, submitted_preparation) {
    (Some(_), EffectComputation(prepared)) =>
      business
      .select_registered_effect_inputs(prepared)
      .map(value => Some(value))
    _ => Ok(None)
  }
  let (prepared_effect, registered_inputs) = match selection {
    Ok(inputs) =>
      (
        business.prepare_effect_first(
          configuration_cid,
          now,
          until,
          request,
          utc_now,
          settings.model_http_installations,
          registered_effect,
          inputs,
          run,
        ),
        inputs,
      )
    Err(issue) => (Err(issue), None)
  }
  let native_effect = match prepared_effect {
    Ok(EffectAdopted) => true
    Ok(EffectImplementationUnavailable) => false
    Err(issue) => {
      let origin : @local_host.NativeLocalEffectPreparationSubmission = if target_recovery
        is Some(_) {
        RetainedEffectRun
      } else {
        OriginalEffectSubmission(submitted)
      }
      match
        business.capture.record_effect_preparation_refusal(
          binding, origin, issue, epoch_now,
        ) {
        Ok(Some(record)) =>
          raise local_compiled_run_failure(
            business,
            binding,
            SourcePreparationRefused(record),
            ordinary_values=false,
          )
        Err(failure) =>
          raise local_compiled_run_failure(
            business,
            binding,
            SourceRefusalWrite(failure),
            ordinary_values=false,
          )
        Ok(None) => business.original.effect_preparation_stop(issue)
      }
    }
  }
  if !submit_allowed() {
    stop("LocalSubmissionAuthorizationDenied")
  }
  if native_effect {
    let submission : @local_host.NativeLocalFileEffectSubmission = {
      reference,
      preparation,
      issued_at: now,
      now: epoch_now(),
    }
    business.run_file_effect(
      run,
      binding,
      submission,
      registered_effect~,
      registered_inputs~,
      target_recovery~,
    )
    return AlreadyAccepted
  }
  AuthoritySupplierUnavailable
}

///|
fn local_command_registered_effect_check(
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
  observing~ : Bool = false,
  preparing~ : @local_host.NativeLocalRunPolicyBinding? = None,
) -> @local_host.NativeLocalRegisteredEffectCheck raise ClientStop {
  local_host_result(
    capture.registered_effect_check_in_original_read(
      runtime,
      environment,
      match preparing {
        Some(policy) => policy.effect_preparation_visibility(capture)
        None =>
          (connection, resource) => {
            capture.authorize_in_original_read({
              principal: settings.principal,
              connection,
              resource,
              operation: "read",
            })
            is Ok(Allow(_))
          }
      },
      observing~,
    ),
  )
}
