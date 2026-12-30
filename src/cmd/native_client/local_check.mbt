///|
// One command's private reporting context. These are the original adopted
// Host and selected files, not a Run, authorization grant or public hash.
priv struct LocalCheckContext {
  host : @local_host.NativeLocalHostConnection
  capture : @local_host.NativeLocalJournalCapture?
  crypto : @local_crypto.Library
  key : Bytes
  configuration_name : String
  configuration_body : Bytes
  environment_name : String
  environment_body : Bytes
  environment : @checked.CheckEnvironment
  registered_effect : @local_host.NativeLocalRegisteredEffectCheck
  audience : String
  connection : String
}

///|
priv struct LocalCheckInput {
  document : String
  format : @frontend.Format
  declarations : String?
  parameters : String?
}

///|
fn local_check_original_text(body : Bytes) -> String raise ClientStop {
  @utf8.decode(body) catch {
    _ => stop("LocalCheckContextUnavailable")
  }
}

///|
// Read only an original selected by this physical Host. The reporting key is
// fresh for this command lifetime; no epoch/signing key is reused or persisted.
fn local_check_context(
  host : @local_host.NativeLocalHostConnection,
  crypto : @local_crypto.Library,
  configuration_name : String,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
  configuration~ : LocalCommandConfiguration? = None,
  runtime~ : @local_host.NativeLocalPackagedRuntime? = None,
) -> LocalCheckContext raise ClientStop {
  let selected = fn(name : String) {
    match capture {
      None => host.selected_configuration(name)
      Some(original) => original.selected_configuration_in_original_read(name)
    }
  }
  let (
    configuration_body,
    settings,
    environment_name,
    environment_body,
    environment,
  ) = match configuration {
    Some(original) => {
      guard capture is Some(_) &&
        original.configuration_name == configuration_name else {
        stop("LocalCheckContextUnavailable")
      }
      (
        original.configuration_body,
        original.settings,
        original.environment_name,
        original.environment_body,
        original.checked_environment(),
      )
    }
    None => {
      let body = local_host_result(selected(configuration_name))
      let text = local_check_original_text(body)
      let settings = local_host_settings(text, configuration_name~)
      let (environment_name, evidence) = local_configuration(text)
      let environment_body = local_host_result(selected(environment_name))
      let environment = local_admitted_check_environment(
        local_check_original_text(environment_body),
        evidence,
      ).unwrap_or_else(() => stop("LocalCheckContextUnavailable"))
      (body, settings, environment_name, environment_body, environment)
    }
  }
  let account = local_host_result(
    match capture {
      None => host.configuration()
      Some(original) => original.configuration_in_original_read()
    },
  )
  if account.account_id() != settings.account_id {
    stop("LocalCheckContextUnavailable")
  }
  if command_preparation_invocation.val is Some(owner) &&
    configuration is Some(configuration) &&
    capture is Some(capture) {
    owner.prepare_declared_file_sources(configuration, capture)
  }
  let key = crypto
    .random_bytes(32)
    .unwrap_or_else(() => stop("LocalCheckContextUnavailable"))
  let environment = local_command_project_source_environment(
    environment, capture, settings,
  )
  let effect = match capture {
    None =>
      @local_host.NativeLocalRegisteredEffectCheck::without_mappings(
        environment,
      )
    Some(original) => {
      guard runtime is Some(runtime) else {
        stop("LocalCheckContextUnavailable")
      }
      local_command_registered_effect_check(
        original,
        runtime,
        settings,
        environment,
        observing=true,
      )
    }
  }
  let context : LocalCheckContext = {
    host,
    capture,
    crypto,
    key,
    configuration_name,
    configuration_body,
    environment_name,
    environment_body,
    environment: effect.environment,
    registered_effect: effect,
    audience: settings.principal,
    connection: settings.connection,
  }
  if !context.current() {
    stop("LocalCheckContextUnavailable")
  }
  context
}

///|
fn LocalCheckContext::current(self : LocalCheckContext) -> Bool {
  match self.capture {
    None =>
      self.host.check_binding() is Ok(_) &&
      self.host.selected_configuration(self.configuration_name)
      is Ok(configuration) &&
      configuration == self.configuration_body &&
      self.host.selected_configuration(self.environment_name) is Ok(environment) &&
      environment == self.environment_body
    Some(original) =>
      original.check_current_in_original_read() is Ok(_) &&
      original.selected_configuration_in_original_read(self.configuration_name)
      is Ok(configuration) &&
      configuration == self.configuration_body &&
      original.selected_configuration_in_original_read(self.environment_name)
      is Ok(environment) &&
      environment == self.environment_body
  }
}

///|
fn LocalCheckContext::observation(
  self : Self,
  input : LocalCheckInput,
  publication_wire : String,
  namespace_evidence~ : @local_host.NativeLocalCheckNamespaceEvidence? = None,
) -> @local_values.LocalBoundCheckObservation raise ClientStop {
  let authority = match self.capture {
    Some(capture) =>
      local_host_result(
        capture.authority_scope_cid_in_original_read(
          self.audience,
          self.connection,
        ),
      )
    None =>
      Json::array([Json::string(self.audience), Json::string(self.connection)]).stringify()
  }
  @local_host.native_local_check_observation(
    self.crypto,
    self.key,
    authority,
    "bound_input",
    self.environment,
    {
      document: input.document,
      format: input.format,
      declarations: input.declarations,
      parameters: input.parameters,
    },
    publication_wire,
    namespace_evidence~,
    registered_mappings=self.registered_effect.registered_mappings,
  ).unwrap_or_else(() => stop("LocalCheckContextUnavailable"))
}
