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
/// Original input and empty material token for the installed Site constructor.
pub struct ConfiguredHttpsSiteMaterial {
  input : NodeConfiguredHttpsSiteMaterialInput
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
/// Lend the adopted Site to the installed constructor inside its original
/// Read. The constructor must keep its token on failure until cleanup returns.
#export_name("clientInitializeInstalledSiteMaterial")
pub fn client_initialize_installed_site_material(
  original : InstalledLocalRuntime,
  runtime_window : Int64,
  observe_runtime : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
  construct : (ConfiguredHttpsSiteMaterial, String) -> @js_async.Promise[Bool],
  close : () -> @js_async.Promise[Bool],
) -> @js_async.Promise[Result[Bool, String]] {
  @js_async.Promise::from_async(async fn() noraise {
    guard original.runtime is Some(runtime) &&
      original.journal is Some(journal) &&
      original.submission is None &&
      original.site_close is None &&
      original.site_material is None else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    if !original.retained
      .map(owner => owner.has_operator_site())
      .unwrap_or(false) {
      return Ok(false)
    }
    journal
    .with_original_read_async(async fn(_) noraise {
      guard journal.adopted_sdk_source_in_original_read(site_material=true)
        is Ok(context) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      guard context is Some(adopted) && adopted.https_site is Some(input) else {
        return Ok(false)
      }
      guard input.installation.registration is Some(registration) else {
        return Err("InvalidInstalledSourceProfile")
      }
      guard runtime.installed_assets() is Ok((assets, _)) &&
        journal.configured_https_site_base_in_original_read(
          assets.environment,
          adopted,
        )
        is Ok(base_environment) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      let runtime_cid = match
        original.observe_configured_https_runtime(
          runtime_window, observe_runtime,
        ) {
        Ok(cid) => cid
        Err(issue) => return Err(issue)
      }
      let physical_input = NodeConfiguredHttpsSiteMaterialInput::from_original(
        input,
      )
      guard journal.managed_root_path_in_original_read() is Ok(Some(root)) &&
        original.prepare_configured_https_site(physical_input)
        is Ok((owner, capacity)) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      let environment_cid = @checked.checking_environment_cid(
        adopted.environment,
      )
      original.site_close = Some(close)
      let retained = construct(
        {
          input: physical_input,
          capacity,
          root,
          registration,
          base_environment_wire: base_environment,
          accept_cleanup: () => owner.accept_cleanup(),
          prepare_publication: loaded => {
            guard @checked.checking_environment_cid(loaded) == environment_cid else {
              return Err("ForeignInstalledEnvironmentOriginal")
            }
            input
            .prepare_publication(loaded)
            .map_err(_ => "InvalidPublicSourcePublication")
          },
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
  })
}
