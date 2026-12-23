///|
async fn LocalCommandPreparationOriginal::resume_original_registered_effect(
  self : Self,
  configuration : LocalCommandConfiguration,
  selected : @local_host.NativeLocalCheckpointSelection,
) -> String raise ClientStop {
  command_preparation_result(self.prepare_run_observation_operation())
  self.present_command((_, capture) => {
    guard configuration.adopted_sdk() is Some(adopted) &&
      self.host is Some(host) &&
      self.runtime is Some(runtime) &&
      self.business is Some(business) &&
      self.run_observation is Some(observation) &&
      observation.saved_effect_answer is None &&
      configuration.settings.run_file is Some(run_file) else {
      stop("LocalCheckpointContinuationUnavailable")
    }
    let policy = adopted.policy
    local_host_result(
      capture.bind_adopted_sdk_runtime_in_original_read(runtime, policy),
    )
    |> ignore
    let run = configuration.run_installation(
      run_file,
      local_host_result(
        capture.selected_configuration_in_original_read(run_file),
      ),
    )
    let (store, operation) = self.open_admitted_run_observation_store(
      capture, run,
    )
    let saved = @local_host.NativeLocalSavedEffectAnswer::new(
      host.prepare_local_request_scope(()),
    )
    observation.saved_effect_answer = Some(saved)
    let when = () => @env.now().to_double()
    let original = command_preparation_result(
      saved
      .restore_application_in_original_read(
        business.profile.limits,
        capture,
        operation,
        store,
        runtime,
        policy,
        run,
        selected,
        when(),
      )
      .map_err(local_saved_effect_answer_issue),
    )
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
    let state = command_preparation_result(
      saved
      .continue_application_in_original_read(
        capture,
        operation,
        store,
        policy,
        run,
        original,
        when,
        input => {
          let documents = capture
            .adopted_sdk_https_effects_in_original_read()
            .map_err(issue => @local_host.HostAttestationOriginal(issue))
          let sizing : @local_host.NativeSavedCreateTransportSizing = {
            secret_bytes: @local_values.installed_source_reader_policy()[0],
            response_header_bytes: @connector_io.CREDENTIAL_MAX_RESPONSE_HEADERS_BYTES,
            response_read_quantum: 1,
          }
          documents.bind(documents => {
            input.prepare_saved_create(
              documents,
              sizing,
              material => {
                self.lend_registered_effect_http(
                  capture,
                  runtime,
                  material,
                  sizing.secret_bytes,
                  returned,
                )
              },
              @http.Closed,
              () => close(),
            )
          })
        },
      )
      .map_err(local_saved_effect_answer_issue),
    )
    PresentedCommand(state.wire())
  })
}

///|
fn LocalCommandPreparationOriginal::lend_registered_effect_http(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  material : @local_host.NativeRegisteredEffectSavedCreateMaterial,
  secret_bytes : Int32,
  returned : Ref[(() -> Bool)?],
) -> Result[
  @raw_resource.NativeLocalCredentialExchange[@http.NativeHttpIssue],
  @local_host.NativeLocalInitialHostAttestationIssue,
] {
  let ceiling = self.profile.diagnostic_ceiling
  let origin = material.codec
  let ca = match origin.ca_path {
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
  let maximum = Int32::max(
    origin.recipe.write.max_response_bytes,
    origin.recipe.target_read.max_response_bytes,
  )
  Ok(fn(request, current) {
    guard returned.val is None else {
      return Err(@effect.DefinitelyNotSent(@http.Closed))
    }
    let client = match
      library.create_authenticated_client_with_custody(
        "",
        RequestBearer,
        maximum.to_int64(),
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
        guard @env.get_env_var(origin.credential_environment) is Some(value) &&
          @scalar.admit_utf8_length(value, secret_bytes) is Ok(_) else {
          return None
        }
        Some(@utf8.encode(value))
      }),
    )(request, current)
  })
}
