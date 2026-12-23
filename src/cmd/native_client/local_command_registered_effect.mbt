///|
async fn LocalCommandPreparationOriginal::resume_original_registered_effect(
  self : Self,
  configuration : LocalCommandConfiguration,
) -> String raise ClientStop {
  guard self.run_observation is Some(observation) &&
    observation.saved_effect_answer is Some(saved) &&
    observation.store is Some(store) else {
    stop("LocalCheckpointContinuationUnavailable")
  }
  // The committed answer retained its continuation and execution. Enter
  // another Read of the same Store to drive it before returning its children.
  self.present_command((_, capture) => {
    guard self.runtime is Some(runtime) &&
      configuration.settings.run_file is Some(run_file) else {
      stop("LocalCheckpointContinuationUnavailable")
    }
    let policy = local_registered_checkpoint_policy(capture, configuration)
    let run = configuration.run_installation(
      run_file,
      local_host_result(
        capture.selected_configuration_in_original_read(run_file),
      ),
    )
    let state = command_preparation_result(
      saved
      .continue_application_in_original_read(
        capture,
        observation.operation,
        store,
        policy,
        run,
        () => @env.now().to_double(),
        self.registered_create_transport(
          capture,
          runtime,
          observation.operation,
        ),
      )
      .map_err(local_saved_effect_answer_issue),
    )
    PresentedCommand(state.wire())
  })
}

///|
fn local_registered_checkpoint_policy(
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @local_host.NativeLocalRunPolicyBinding raise ClientStop {
  match configuration.adopted_sdk() {
    Some(adopted) => adopted.policy
    None =>
      local_host_result(capture.bind_adopted_sdk_run_policy_in_original_read())
  }
}

///|
fn native_registered_create_sizing() -> @local_host.NativeSavedCreateTransportSizing {
  {
    secret_bytes: @run_host.client_standard_program_preparation_limits().checking.input.tree.max_string_bytes,
    response_header_bytes: @connector_io.CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES,
    response_read_quantum: 1,
  }
}

///|
fn LocalCommandPreparationOriginal::registered_create_transport(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  operation : @local_host.NativeLocalStoreOperation,
) -> @local_host.NativeRegisteredCreateTransport[@http.NativeHttpIssue] {
  let returned = Ref(None)
  let close = () => {
    match returned.val {
      None => true
      Some(action) if action() => {
        returned.val = None
        true
      }
      Some(_) => false
    }
  }
  self.http_sources.retain(close)
  let sizing = native_registered_create_sizing()
  {
    sizing,
    lend: physical => {
      self.lend_registered_effect_http(
        capture,
        runtime,
        physical,
        sizing.secret_bytes,
        returned,
        operation,
      )
    },
    unsent: @http.Closed,
    return_transport: () => {
      returned.val is None ||
      operation.with_original_work_read(
        _ => {
          let closed : Result[Bool, Unit] = Ok(close())
          closed
        },
        _ => Ok(()),
        () => (),
      )
      is Ok((Ok(true), Ok(_)))
    },
  }
}

///|
fn LocalCommandPreparationOriginal::lend_registered_effect_http(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  physical : @local_host.NativeRegisteredCreateHttp,
  secret_bytes : Int32,
  returned : Ref[(() -> Bool)?],
  operation : @local_host.NativeLocalStoreOperation,
) -> Result[
  @raw_resource.NativeLocalCredentialExchange[@http.NativeHttpIssue],
  @local_host.NativeLocalInitialHostAttestationIssue,
] {
  let ceiling = self.profile.diagnostic_ceiling
  let ca = match physical.certificate_authority_path {
    None => None
    Some(path) =>
      match
        self.http_sources.read_configured_file(capture, path, None, ceiling) {
        Ok(bytes) if !bytes.is_empty() => Some(bytes)
        Ok(_) => return Err(HostAttestationOriginal(InvalidInput))
        Err(issue) => return Err(HostAttestationOriginal(issue))
      }
  }
  let library = match runtime.borrow_model_http_library(ceiling) {
    Ok(library) => library
    Err(_) => return Err(HostAttestationUnavailable)
  }
  fn perform(
    request : @raw_resource.NativeLocalCredentialExchangeRequest,
    current : () -> Bool,
  ) -> Result[
    @http.NativeHttpResponse,
    @effect.EffectSendFailure[@http.NativeHttpIssue],
  ] {
    guard returned.val is None else {
      return Err(@effect.DefinitelyNotSent(@http.Closed))
    }
    let client = match
      library.create_authenticated_client_with_custody(
        "",
        RequestBearer,
        physical.max_response_bytes.to_int64(),
        5000,
        30000,
        system_roots=true,
      ) {
      Ok(value) => value
      Err(CleanupRequired(pending)) => {
        returned.val = Some(() => pending.retry_cleanup() is Ok(_))
        return Err(@effect.DefinitelyNotSent(@http.Closed))
      }
      Err(RefusedBeforeAcquisition(issue)) =>
        return Err(@effect.DefinitelyNotSent(issue))
    }
    returned.val = Some(() => client.close_checked() is Ok(_))
    @raw_resource.native_credential_http_exchange(
      client,
      secret_bytes,
      adopted_ca=ca,
      direct_origin=true,
      resolve_secret=Some(() => {
        guard @env.get_env_var(physical.credential_environment) is Some(value) &&
          @scalar.admit_utf8_length(value, secret_bytes) is Ok(_) else {
          return None
        }
        Some(@utf8.encode(value))
      }),
    )(request, current)
  }
  Ok(fn(request, current) {
    let entered = Ref(false)
    let with_read = operation.with_original_work_read(
      _ => {
        let reply = perform(request, () => {
          let admitted = current()
          entered.val = entered.val || admitted
          admitted
        })
        (Ok(reply) : Result[_, Unit])
      },
      _ => Ok(()),
      () => (),
    )
    match with_read {
      Ok((Ok(reply), Ok(_))) => reply
      _ if entered.val => Err(@effect.PossiblySent(@http.Closed))
      _ => Err(@effect.DefinitelyNotSent(@http.Closed))
    }
  })
}
