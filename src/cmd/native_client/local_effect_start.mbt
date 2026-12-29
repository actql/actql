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
          CompilationUnavailable => "LocalEffectCompilationNotReady"
          RunUnavailable => "LocalEffectRunNotReady"
          DefinitionUnavailable => "LocalEffectRunDefinitionNotReady"
          MaterialsUnavailable => "LocalEffectOriginalMaterialsUnavailable"
          ModelWorkUnavailable => "LocalOriginalModelWorkUnavailable"
        },
      )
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
fn local_effect_first_compilation(
  preparation : @local_host.NativeClientSubmittedPreparation,
  scope : String,
  configuration_cid : String,
  namespace_id : String,
  request_id : String,
  now : String,
  until : String,
  infers~ : Array[@run_host.ClientInferPlanGraph] = [],
  models~ : Array[@local_host.NativeLocalEffectModelInput] = [],
  request~ : @run_host.ClientRequestIdentity? = None,
  source_inputs~ : Array[LocalProjectMockEffectSourceInput] = [],
  registered_mapping~ : Bool = false,
  values~ : @local_values.ClientLocalValuesInstallationData? = None,
) -> @local_host.NativeLocalEffectCompilation raise ClientStop {
  local_effect_compilation_result(
    @local_host.compile_native_local_effect(
      preparation,
      scope,
      configuration_cid,
      namespace_id,
      request_id,
      now,
      until,
      request~,
      infers~,
      models~,
      source_inputs~,
      registered_mapping~,
      values~,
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
  business~ : LocalCommandBusinessPreparation? = None,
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
  let submitted_input_cid = business.map(original => {
    if !physical_equal(original.preparation, preparation) ||
      @run_host.client_submitted_intent_cid(original.intent) != submitted_cid {
      stop("LocalEffectRequestIdentityUnavailable")
    }
    submitted_cid
  })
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
    submitted_input_cid~,
    submitted=Some(submitted),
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
  business~ : LocalCommandBusinessPreparation? = None,
  target_recovery~ : @local_host.NativeLocalTargetReadRecovery? = None,
  submitted_input_cid~ : String? = None,
  submitted~ : @local_host.NativeClientSubmittedIntentRecord? = None,
) -> LocalEffectPreflightStatus raise ClientStop {
  if !local_submit_allowed(host, settings, crypto, scope, business~) {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let request_id = @local_host.native_client_submission_request_id(reference)
  let request = local_effect_request_identity(
    preparation,
    scope,
    request_id,
    submitted_input_cid~,
  )
  let observed_at = utc_now()
  // The existing Owner looks up this exact request before issuing a Policy.
  // A concurrent accepted request selects its saved original, not this clock.
  let policy = local_run_policy_binding(host, settings, crypto, business~)
  let selected = match (policy, business) {
    (None, _) =>
      Ok(
        @local_host.NativeLocalRunPolicyPreparation::Pending(
          installed.retention,
          observed_at,
        ).compiled_run_preparation(),
      )
    (Some(binding), None) =>
      binding
      .prepare_submission_policy(
        reference,
        preparation,
        request,
        observed_at,
        epoch_now(),
      )
      .map(candidate => candidate.compiled_run_preparation())
    (Some(binding), Some(original)) =>
      local_business_policy_result(
        original,
        original.capture.prepare_local_compiled_run_in_original_read(
          binding,
          reference,
          preparation,
          request,
          observed_at,
          epoch_now(),
          target_recovery~,
        ),
      )
  }
  let (run, now, until) = match selected {
    Ok(ObserveAcceptedRun) => {
      if !local_submit_allowed(host, settings, crypto, scope, business~) {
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
    match business {
      None => host.configuration()
      Some(original) => original.capture.configuration_in_original_read()
    },
  ).configuration_cid()
  let registered_effect = match
    (business, @local_host.native_client_submitted_preparation(preparation)) {
    (Some(selected), EffectComputation(prepared)) =>
      local_host_result(
        selected.capture.prepare_registered_effect_in_original_read(
          prepared,
          Some(native_registered_create_sizing()),
          store_principal=Some(settings.principal),
        ),
      )
    _ => None
  }
  let registered_inputs = match
    (
      business,
      registered_effect,
      @local_host.native_client_submitted_preparation(preparation),
    ) {
    (Some(selected), Some(_), EffectComputation(prepared)) =>
      Some(selected.select_registered_effect_inputs(prepared))
    _ => None
  }
  let original = match business {
    None =>
      local_effect_first_compilation(
        preparation,
        scope,
        configuration_cid,
        run.namespace_id,
        request_id,
        now,
        until,
        request=Some(request),
      )
    Some(original) =>
      match
        original.compile_effect_first(
          scope,
          configuration_cid,
          run.namespace_id,
          request_id,
          now,
          until,
          request,
          utc_now,
          settings.model_http_installations,
          registered_effect~,
          registered_inputs~,
          values=run.source_free,
        ) {
        Err(issue) if target_recovery is None &&
          submitted is Some(record) &&
          policy is Some(binding) &&
          issue.submission_refusal() is Some(problem) => {
          // Compilation has returned the Request loan. Now persist the
          // refusal against the exact preparing Submission.
          let failure : @local_host.NativeLocalCompiledRunIssue = match
            original.capture.record_local_preparation_refusal_in_original_read(
              binding, record, problem, epoch_now,
            ) {
            Ok(_) => SourcePreparationRefused(problem)
            Err(cause) => SourceRefusalWrite(cause)
          }
          raise local_compiled_run_failure(
            original,
            failure,
            ordinary_values=false,
          )
        }
        outcome => local_effect_compilation_result(outcome)
      }
  }
  if original.request != request {
    stop("LocalEffectSourceExecutionProfileNotSupported")
  }
  let native_effect = match business {
    Some(selected) if registered_effect is Some(plan) &&
      registered_inputs is Some(sources) =>
      selected.prepare_registered_effect_plan(original, plan, sources)
    Some(selected) if original.can_prepare_file_effect(run.source_free) &&
      selected.original.project is Some(project) &&
      project.mock_declarations is Some(_) => {
      selected.prepare_mock_effect_plan(original, run)
      true
    }
    _ => false
  }
  if !local_submit_allowed(host, settings, crypto, scope, business~) {
    stop("LocalSubmissionAuthorizationDenied")
  }
  if native_effect && business is Some(selected) && policy is Some(binding) {
    let submission : @local_host.NativeLocalFileEffectSubmission = {
      reference,
      preparation,
      issued_at: now,
      now: epoch_now(),
    }
    selected.run_file_effect(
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
  capture : @local_host.NativeLocalJournalCapture?,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
  observing~ : Bool = false,
  runtime~ : @local_host.NativeLocalPackagedRuntime? = None,
  preparing~ : @local_host.NativeLocalRunPolicyBinding? = None,
) -> @local_host.NativeLocalRegisteredEffectCheck raise ClientStop {
  guard capture is Some(original) else {
    return @local_host.NativeLocalRegisteredEffectCheck::without_mappings(
      environment,
    )
  }
  local_host_result(
    local_command_registered_effect_check_in_original_read(
      original,
      settings,
      environment,
      observing~,
      runtime~,
      preparing~,
    ),
  )
}

///|
fn local_command_registered_effect_check_in_original_read(
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
  observing~ : Bool = false,
  runtime~ : @local_host.NativeLocalPackagedRuntime? = None,
  preparing~ : @local_host.NativeLocalRunPolicyBinding? = None,
) -> Result[
  @local_host.NativeLocalRegisteredEffectCheck,
  @local_host.NativeLocalAdoptionIssue,
] {
  capture.registered_effect_check_in_original_read(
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
    source_runtime=runtime,
  )
}
