///|
pub struct InstalledLocalSiteRefusal {
  code : String
  cause : String?
}

///|
fn site_refused(
  code : String,
  cause? : String,
) -> Result[Bool, InstalledLocalSiteRefusal] {
  Err({ code, cause, })
}

///|
/// The installed Host owns the same startup order for both Node entrances.
/// Physical callbacks lend diagnostics and I/O to the adopted Site.
#export_name("clientInitializeInstalledLocalPorts")
pub fn client_initialize_installed_local_ports(
  original : InstalledLocalRuntime,
  loaded_host_component_cid : String,
  close : () -> @js_async.Promise[Bool],
  observe : () -> @js_async.Promise[InstalledLocalRunObserver],
  prepare_model : InstalledLocalModelHttpPrepare,
  initialize_file_site : () -> @js_async.Promise[Bool],
  prepare_http_source : JsPrepareInstalledHttpSource,
  resolve_http_source : JsResolveInstalledHttpSource,
  run_source_credential_command : JsRunSourceCredentialCommand?,
  decode_http_source_body : JsDecodeInstalledHttpSourceBody,
) -> @js_async.Promise[Result[Bool, InstalledLocalSiteRefusal]] {
  @js_async.Promise::from_async(() => {
    let site = match
      original.initialize_site_material(
        close, prepare_http_source, resolve_http_source, run_source_credential_command,
        decode_http_source_body,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !loaded_host_component_cid.is_empty() {
      original.host_component_cid = Some(loaded_host_component_cid)
    }
    if !(initialize_file_site().wait() catch { _ => false }) {
      return site_refused("LocalHostOpeningUnavailable")
    }
    let observer = observe().wait() catch {
      _ => return site_refused("InvalidDiagnosticObserver")
    }
    if observer.enabled() && !original.install_run_observer(observer) {
      return site_refused("LocalHostOpeningUnavailable")
    }
    if !original.install_model_http(prepare_model) {
      return site_refused("LocalHostOpeningUnavailable")
    }
    Ok(site)
  })
}

///|
async fn InstalledLocalRuntime::initialize_site_material(
  original : Self,
  close : () -> @js_async.Promise[Bool],
  prepare_http_source : JsPrepareInstalledHttpSource,
  resolve_http_source : JsResolveInstalledHttpSource,
  run_source_credential_command : JsRunSourceCredentialCommand?,
  decode_http_source_body : JsDecodeInstalledHttpSourceBody,
) -> Result[Bool, InstalledLocalSiteRefusal] noraise {
  guard original.runtime is Some(runtime) &&
    original.journal is Some(journal) &&
    original.foreground_submission() is None &&
    original.site_close is None else {
    return site_refused("InstalledSourceInitializationUnavailable")
  }
  let configured = original.retained
    .map(owner => owner.has_operator_site() || owner.has_operator_http_effect())
    .unwrap_or(false)
  journal
  .with_original_installation_read(fn(_) {
    let project_selection = match
      journal.project_source_selection_in_original_read() {
      Ok(value) => value
      Err(_) => return site_refused("InstalledSourceInitializationUnavailable")
    }
    if !configured && project_selection is None {
      return Ok(false)
    }
    let context = match
      journal.adopted_sdk_source_in_original_read(site_material=true) {
      Ok(context) => context
      // Local saved Run reads may retain a missing Source. Do not install
      // live Site ports or lend an epoch on the strength of that record.
      Err(SourceOriginalUnavailable) if original.configured_https_scope is None &&
        project_selection is None => return Ok(false)
      Err(_) => return site_refused("InstalledSourceInitializationUnavailable")
    }
    guard journal.adopted_sdk_https_effects_in_original_read() is Ok(effects) else {
      return site_refused("InstalledEffectInitializationUnavailable")
    }
    let has_registered_effect = effects.any(document => {
      document.uses_shared_effect()
    })
    let authored = if project_selection is Some(selection) {
      guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) &&
        journal.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          policy,
          capacity_policy=original.capacity_policy,
          admitted_environment=context.map(value => value.environment),
        )
        is Ok(_) else {
        return site_refused("InstalledSourceInitializationUnavailable")
      }
      let environment = match context {
        Some(value) => value.environment
        None =>
          match
            journal.adopted_sdk_request_environment_in_original_read(policy) {
            Ok(value) => value.environment
            Err(_) =>
              return site_refused("InstalledSourceInitializationUnavailable")
          }
      }
      let (principal, _) = policy.subjects()
      match
        journal.prepare_selected_project_http_sources_in_original_read(
          selection,
          environment,
          principal,
          decode_page=original.project_rest_decoders.unwrap_or(_ => None),
        ) {
        Ok(value) => value
        Err(ProjectSourceConnection(issue)) =>
          return site_refused(
            @installed_host.local_project_source_connection_code(issue),
          )
        Err(HttpSourceConfiguration(issue)) =>
          return site_refused(
            @installed_host.local_http_source_configuration_code(issue),
          )
        Err(ConfigurationLimit) => return site_refused("ConfigurationLimit")
        Err(_) =>
          return site_refused("InstalledSourceInitializationUnavailable")
      }
    } else {
      None
    }
    let shared = match context {
      Some(context) =>
        match
          journal.prepare_shared_http_sources_in_original_read(
            context,
            Installing(effects, runtime),
          ) {
          Ok(originals) => originals
          Err(CheckEnvironmentConflict(reason)) =>
            return site_refused(
              "InstalledCheckEnvironmentConflict",
              cause=match reason {
                ConnectorBinding => "ConnectorBinding"
                ConflictingSelector => "ConflictingSelector"
              },
            )
          Err(HttpSourceConfiguration(issue)) =>
            return site_refused(
              @installed_host.local_http_source_configuration_code(issue),
            )
          Err(Configuration(_)) => return site_refused("Configuration")
          Err(ConfigurationLimit) => return site_refused("ConfigurationLimit")
          Err(_) =>
            return site_refused("InstalledSourceInitializationUnavailable")
        }
      None => []
    }
    if authored is Some(project) {
      shared.append(project.originals)
    }
    if !shared.is_empty() || has_registered_effect {
      original.site_close = Some(close)
    }
    if original.bind_configured_http_sources(
        journal, shared, runtime, prepare_http_source, resolve_http_source, run_source_credential_command,
        decode_http_source_body,
      )
      is Err(_) {
      return site_refused("InstalledSourceInitializationUnavailable")
    }
    if !shared.is_empty() && context is Some(context) {
      match
        journal.retain_adopted_sdk_site_check_wire_in_original_read(
          context.environment,
        ) {
        Ok(_) => ()
        Err(ConfigurationLimit) => return site_refused("ConfigurationLimit")
        Err(_) =>
          return site_refused("InstalledSourceInitializationUnavailable")
      }
    }
    original.project_http = authored
    Ok(has_registered_effect)
  })
  .map_err(_ => {
    (
      { code: "InstalledSourceInitializationUnavailable", cause: None, } :
      InstalledLocalSiteRefusal)
  })
  .bind(value => value)
}
