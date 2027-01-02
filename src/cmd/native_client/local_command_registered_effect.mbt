///|
async fn LocalCommandPreparationOriginal::continue_registered_effect_in_original_read(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @local_host.NativeClientSavedRunState raise ClientStop {
  guard self.run_observation is Some(observation) &&
    observation.saved_effect_answer is Some(saved) &&
    observation.store is Some(store) else {
    stop("LocalCheckpointContinuationUnavailable")
  }
  guard self.runtime is Some(runtime) &&
    configuration.settings.run_file is Some(run_file) else {
    stop("LocalCheckpointContinuationUnavailable")
  }
  let policy = local_registered_checkpoint_policy(capture, configuration)
  let run = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  command_preparation_result(
    saved
    .continue_application_in_original_read(
      capture,
      observation.operation,
      store,
      policy,
      run,
      () => @env.now().to_double(),
      Some(
        self.registered_create_transport(
          capture,
          runtime,
          observation.operation,
        ),
      ),
    )
    .map_err(local_saved_effect_answer_issue),
    stage=Some("saved-effect-application"),
  )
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
  // The native HTTP write callback appends into one reallocating body.
  {
    secret_bytes: @run_host.client_standard_program_preparation_limits().checking.input.tree.max_string_bytes,
    response_header_bytes: @connector_io.CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES,
    response_buffer: Contiguous,
    may_use_credential_command: true,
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
        close,
        operation,
      )
    },
    unsent: @http.Closed,
    return_transport: () => {
      if returned.val is None {
        true
      } else {
        let confirmed = operation.return_original_work_http_transport(close)
        if returned.val is None {
          self.http_sources.acknowledge_returned(close)
        }
        confirmed
      }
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
  close : () -> Bool,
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
  let command = physical.credential_command.map(plan => {
    @local_host.native_local_http_source_command_credential(
      plan,
      secret_bytes,
      () => local_monotonic_now().to_double(),
      async fn(executable, arguments, environment) noraise {
        @credential_command.run(
          executable,
          arguments,
          environment,
          @local_host.SOURCE_CREDENTIAL_COMMAND_OUTPUT_BYTES,
          @local_host.SOURCE_CREDENTIAL_COMMAND_TIMEOUT_MS,
        ).to_option()
      },
      @http.clear_native_http_credential,
    )
  })
  fn perform(
    request : @raw_resource.NativeLocalCredentialExchangeRequest,
    current : () -> Bool,
    token : @local_host.NativeLocalHttpSourceToken?,
  ) -> Result[
    @http.NativeHttpResponse,
    @effect.EffectSendFailure[@http.NativeHttpIssue],
  ] {
    guard returned.val is None else {
      return Err(@effect.DefinitelyNotSent(@http.Closed))
    }
    let acquired = library.create_authenticated_client_with_custody(
      "",
      RequestBearer,
      physical.max_response_bytes.to_int64(),
      5000,
      30000,
      system_roots=true,
    )
    returned.val = match acquired {
      Ok(client) => Some(() => client.close_checked() is Ok(_))
      Err(CleanupRequired(pending)) =>
        Some(() => pending.retry_cleanup() is Ok(_))
      Err(RefusedBeforeAcquisition(issue)) =>
        return Err(@effect.DefinitelyNotSent(issue))
    }
    self.http_sources.retain(close)
    guard acquired is Ok(client) else {
      return Err(@effect.DefinitelyNotSent(@http.Closed))
    }
    @raw_resource.native_credential_http_exchange(
      client,
      secret_bytes,
      adopted_ca=ca,
      direct_origin=true,
      authentication=physical.authentication,
      resolve_secret=physical.credential_environment.map(name => {
        local_http_environment_bearer(name, secret_bytes)
      }),
      acquired_secret=token.map(value => value.bytes),
    )(request, current)
  }
  Ok(async fn(request, current) noraise {
    guard request.credential is HostResolver && current() else {
      return Err(@effect.DefinitelyNotSent(@http.CredentialUnavailable))
    }
    let token = match command {
      Some(resolve) => {
        guard resolve() is Some(token) else {
          return Err(@effect.DefinitelyNotSent(@http.CredentialUnavailable))
        }
        Some(token)
      }
      None => None
    }
    defer (if token is Some(value) { (value.clear)() })
    guard current() else {
      return Err(@effect.DefinitelyNotSent(@http.CredentialUnavailable))
    }
    let entered = Ref(false)
    let with_read = operation.with_original_work_read(
      _ => {
        let reply = perform(
          request,
          () => {
            let admitted = current()
            entered.val = entered.val || admitted
            admitted
          },
          token,
        )
        (Ok(reply) : Result[_, Unit])
      },
      _ => Ok(()),
      () => (),
    )
    match with_read {
      Ok((Ok(reply), Ok(_))) => {
        if reply is Ok(response) &&
          response.status == 401 &&
          token is Some(value) {
          (value.authentication_refused)()
        }
        reply
      }
      _ if entered.val => Err(@effect.PossiblySent(@http.Closed))
      _ => Err(@effect.DefinitelyNotSent(@http.Closed))
    }
  })
}
