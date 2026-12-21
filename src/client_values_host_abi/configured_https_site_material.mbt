///|
/// The existing JS Source constructor takes an opaque physical input. Keep
/// the original documents and the generic capacity's input representation.
#external
pub type NodeConfiguredHttpsSiteMaterialInput

///|
extern "js" fn NodeConfiguredHttpsSiteMaterialInput::from_original(
  input : @installed_host.NativeLocalAdoptedHttpsSiteDocuments,
) -> NodeConfiguredHttpsSiteMaterialInput = "input => input"

///|
extern "js" fn NodeConfiguredHttpsSiteMaterialInput::from_effect(
  input : @installed_host.NativeLocalAdoptedHttpsEffectDocuments,
) -> NodeConfiguredHttpsSiteMaterialInput = "input => input"

///|
/// Original input and empty material token for the installed Site constructor.
pub struct ConfiguredHttpsSiteMaterial {
  input : NodeConfiguredHttpsSiteMaterialInput
  has_source : Bool
  effect : @installed_host.NativeLocalAdoptedHttpsEffectDocuments?
  capacity : @resources.PreparationCapacity[
    NodeConfiguredHttpsSiteMaterialInput,
    Unit,
  ]
  root : String
  registration : String
  base_environment_wire : String
  accept_cleanup : () -> Unit
  prepare_publication : (@checked.CheckEnvironment) -> Result[
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ]
}

///|
fn InstalledLocalRuntime::prepare_configured_https_site(
  self : Self,
  input : NodeConfiguredHttpsSiteMaterialInput,
) -> Result[
  (
    @installed_host.NativeLocalInstalledSiteMaterial[
      NodeConfiguredHttpsSiteMaterialInput,
    ],
    @resources.PreparationCapacity[NodeConfiguredHttpsSiteMaterialInput, Unit],
  ),
  String,
] {
  let failure = "InstalledSourceInitializationUnavailable"
  guard self.site_material is None &&
    self.site_limits is Some(limits) &&
    @installed_host.prepare_native_local_installed_site_material(
      self.read,
      input,
    )
    is Some(owner) else {
    return Err(failure)
  }
  self.site_material = Some(owner)
  match owner.acquire(limits) {
    Some(capacity) => Ok((owner, capacity))
    None => Err(failure)
  }
}

///|
/// The installed Host owns the same startup order for both Node entrances.
/// Physical callbacks construct the adopted Site and lend diagnostics and I/O.
#export_name("clientInitializeInstalledLocalPorts")
pub fn client_initialize_installed_local_ports(
  original : InstalledLocalRuntime,
  loaded_host_component_cid : String,
  runtime_window : Int64,
  observe_runtime : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
  construct : (ConfiguredHttpsSiteMaterial, String) -> @js_async.Promise[Bool],
  close : () -> @js_async.Promise[Bool],
  observe : () -> InstalledLocalRunObserver,
  prepare_model : InstalledLocalModelHttpPrepare,
) -> @js_async.Promise[Result[Bool, String]] {
  @js_async.Promise::from_async(() => {
    original
    .initialize_site_material(runtime_window, observe_runtime, construct, close)
    .bind(site => {
      let observer = observe()
      if observer.enabled() && !original.install_run_observer(observer) {
        return Err("LocalHostOpeningUnavailable")
      }
      if !original.install_model_http(prepare_model) {
        return Err("LocalHostOpeningUnavailable")
      }
      if !loaded_host_component_cid.is_empty() {
        original.host_component_cid = Some(loaded_host_component_cid)
      }
      Ok(site)
    })
  })
}

///|
async fn InstalledLocalRuntime::initialize_site_material(
  original : Self,
  runtime_window : Int64,
  observe_runtime : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
  construct : (ConfiguredHttpsSiteMaterial, String) -> @js_async.Promise[Bool],
  close : () -> @js_async.Promise[Bool],
) -> Result[Bool, String] noraise {
  guard original.runtime is Some(runtime) &&
    original.journal is Some(journal) &&
    original.submission is None &&
    original.site_close is None &&
    original.site_material is None else {
    return Err("InstalledSourceInitializationUnavailable")
  }
  if !original.retained
    .map(owner => owner.has_operator_site() || owner.has_operator_http_effect())
    .unwrap_or(false) {
    return Ok(false)
  }
  journal
  .with_original_read_async(async fn(_) noraise {
    guard journal.adopted_sdk_source_in_original_read(site_material=true)
      is Ok(context) else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    guard journal.adopted_sdk_https_effect_in_original_read() is Ok(effect) else {
      return Err("InstalledEffectInitializationUnavailable")
    }
    let source = context.bind(adopted => adopted.https_site)
    if source is None && effect is None {
      return Ok(false)
    }
    guard runtime.installed_assets() is Ok((assets, _)) else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    let (physical_input, registration, base_environment, prepare_publication) = match
      (context, source, effect) {
      (Some(adopted), Some(input), _) => {
        guard input.installation.registration is Some(registration) else {
          return Err("InvalidInstalledSourceProfile")
        }
        guard journal.configured_https_site_base_in_original_read(
            assets.environment,
            adopted,
          )
          is Ok(base_environment) else {
          return Err("InstalledSourceInitializationUnavailable")
        }
        let environment_cid = @checked.checking_environment_cid(
          adopted.environment,
        )
        let prepare = loaded => {
          guard @checked.checking_environment_cid(loaded) == environment_cid else {
            return Err("ForeignInstalledEnvironmentOriginal")
          }
          input
          .prepare_publication(loaded)
          .map_err(_ => "InvalidPublicSourcePublication")
        }
        (
          NodeConfiguredHttpsSiteMaterialInput::from_original(input),
          registration,
          base_environment,
          prepare,
        )
      }
      (_, None, Some(input)) => {
        let prepare = loaded => {
          @installed_host.native_local_file_source_publication(loaded, [], [])
          .map(original => original.0)
          .map_err(_ => "InvalidPublicSourcePublication")
        }
        (
          NodeConfiguredHttpsSiteMaterialInput::from_effect(input),
          input.registration,
          assets.environment,
          prepare,
        )
      }
      _ => return Err("InstalledSourceInitializationUnavailable")
    }
    let runtime_cid = match
      original.observe_configured_https_runtime(runtime_window, observe_runtime) {
      Ok(cid) => cid
      Err(issue) => return Err(issue)
    }
    guard journal.managed_root_path_in_original_read() is Ok(Some(root)) &&
      original.prepare_configured_https_site(physical_input)
      is Ok((owner, capacity)) else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    original.site_close = Some(close)
    let retained = construct(
      {
        input: physical_input,
        has_source: source is Some(_),
        effect,
        capacity,
        root,
        registration,
        base_environment_wire: base_environment,
        accept_cleanup: () => owner.accept_cleanup(),
        prepare_publication,
      },
      runtime_cid,
    ).wait() catch {
      _ => false
    }
    if owner.finish_construction(retained) {
      Ok(true)
    } else {
      Err("InstalledSourceInitializationUnavailable")
    }
  })
  .map_err(_ => "InstalledSourceInitializationUnavailable")
  .bind(value => value)
}
