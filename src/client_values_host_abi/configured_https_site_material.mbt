///|
priv struct InstalledSiteEffectDeclaration {
  environments : FixedArray[@checked.CheckEnvironment]
  publication_environment : @checked.CheckEnvironment
  publication : @source_publication.PreparedPublishedQueryEnvironment
}

///|
#external
priv type InstalledEffectMappingBorrow

///|
extern "js" fn NodeConfiguredHttpsSite::borrow_effect_mapping(
  site : NodeConfiguredHttpsSite,
  visible : (String, String) -> Bool,
  checking~ : Bool = false,
) -> InstalledEffectMappingBorrow = "(site, visible, checking) => site?.borrowEffectMapping?.(visible, checking)"

///|
extern "js" fn InstalledEffectMappingBorrow::supplied(
  value : InstalledEffectMappingBorrow,
) -> Bool = "value => value != null"

///|
extern "js" fn InstalledEffectMappingBorrow::original(
  value : InstalledEffectMappingBorrow,
) -> InstalledSiteEffectDeclaration? =
  #| value => {try {return value.original();} catch {return undefined;}}

///|
/// Project the single selected Mapping directly from the checked Run.
priv struct InstalledEffectMappingSelection {
  kind : String
  target : String
  mappingRef : String
  mappingCid : String
  effectId : String
}

///|
fn installed_effect_mapping_selection(
  prepared : @host.PreparedClientEffectComputation,
) -> InstalledEffectMappingSelection? {
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  guard @syntax.effect_header_count(headers) == 1 &&
    @syntax.effect_header_at(headers, 0) is Some(header) &&
    @host.client_effect_member_descriptor(
      prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok((_, effect_id, kind, target, mapping, cid, _, _, _)) else {
    return None
  }
  Some({
    kind,
    target,
    mappingRef: mapping,
    mappingCid: cid,
    effectId: effect_id,
  })
}

///|
extern "js" fn InstalledEffectMappingBorrow::prepare_registered_plan(
  value : InstalledEffectMappingBorrow,
  prepared : @host.PreparedClientEffectComputation,
  identity : @host.ClientRequestIdentity,
  compilation : @host.ClientEffectCompilation,
  installed_contracts : @client.ClientInstalledSequenceContracts,
  values : String,
  fragment : String,
  ordered : String?,
  select : () -> InstalledEffectMappingSelection?,
  prepare : (FixedArray[@client.ClientInstalledEffectOperationDemand]) -> Result[
    @client.ClientInstalledEffectManagedPlan,
    @client.ClientInstalledManagedRunIssue,
  ],
) -> Result[
  @client.ClientInstalledEffectManagedPlan,
  @client.ClientInstalledManagedRunIssue,
]? =
  #| (loan, prepared, identity, compilation, installedContracts, values, fragment, ordered, select, prepareOnOriginal) => {
  #|   try {
  #|     return loan.prepareOnOriginal(Object.freeze({prepared, identity, compilation}),
  #|       Object.freeze({installedContracts, values, fragment, ordered, prepareOnOriginal}), select);
  #|   } catch {return undefined;}
  #| }

///|
/// A returned child can leave siblings on the original Site. The Resource
/// Bool observes that aggregate, while a thrown refusal means this loan is pending.
extern "js" fn InstalledEffectMappingBorrow::release(
  value : InstalledEffectMappingBorrow,
) -> Bool =
  #| value => {try {value.release(); return true;} catch {return false;}}

///|
extern "js" fn InstalledEffectMappingBorrow::return_targets(
  value : InstalledEffectMappingBorrow,
) -> @js_async.Promise[Bool] = "value => value.returnTargets()"

///|
/// An absent target is a definitive preparation refusal. Physical return
/// is still confirmed separately by the original target loan.
extern "js" fn InstalledEffectMappingBorrow::observe_create_target(
  self : Self,
  input : @installed_host.NativeLocalRegisteredEffectTargetInput,
  observed : (@installed_host.NativeLocalRegisteredEffectPreviewTarget) -> Result[
    @installed_host.NativeLocalRegisteredEffectPreviewTarget,
    @installed_host.NativeLocalFileEffectTargetIssue,
  ],
  rejected : () -> Result[
    @installed_host.NativeLocalRegisteredEffectPreviewTarget,
    @installed_host.NativeLocalFileEffectTargetIssue,
  ],
  construction_refused : (@client.ClientInstalledManagedRunIssue) -> Result[
    @installed_host.NativeLocalRegisteredEffectPreviewTarget,
    @installed_host.NativeLocalFileEffectTargetIssue,
  ],
  write_refused : (String, String, String) -> Result[
    @installed_host.NativeLocalRegisteredEffectPreviewTarget,
    @installed_host.NativeLocalFileEffectTargetIssue,
  ],
) -> @js_async.Promise[
  Result[
    @installed_host.NativeLocalRegisteredEffectPreviewTarget,
    @installed_host.NativeLocalFileEffectTargetIssue,
  ],
] =
  #| async (loan, input, accept, reject, constructionRefused, writeRefused) => {
  #|   const target = loan.borrowCreateTargets({
  #|     prepared: input.prepared, identity: input.request, compilation: input.compilation,
  #|     managed: input.managed, plan: input.plan, invocation: input.invocation,
  #|     proposals: input.proposal_wires.map(({_0: selectorWire, _1: changesWire}) => ({selectorWire, changesWire})), current: input.current,
  #|     lendLocalDescribe: input.lend_local_describe,
  #|   });
  #|   const observed = await target.observe();
  #|   if (observed === undefined) return reject();
  #|   if (observed.constructionIssue !== undefined) return constructionRefused(observed.constructionIssue);
  #|   if (observed.writeRefusal !== undefined) {
  #|     const {field, kind, expected_type} = observed.writeRefusal;
  #|     if (typeof field !== 'string' || typeof kind !== 'string' || typeof expected_type !== 'string') {
  #|       throw new TypeError('InvalidEffectWriteValueRefusal');
  #|     }
  #|     return writeRefused(field, kind, expected_type);
  #|   }
  #|   return accept({
  #|     binding: observed.bindingCid, connection: observed.connection, resource: observed.descriptor.resource,
  #|     permissions: observed.permissions,
  #|     capability: observed.capabilityCid, footprint: observed.footprintWire,
  #|     rows: observed.rows.map(row => ({identity_wire: row.identityWire, proposal_wire: row.proposalWire,
  #|       before_wire: row.beforeWire, version_cid: row.versionCid})),
  #|   });
  #| }

///|
extern "js" fn InstalledEffectMappingBorrow::retain_recovery(
  self : Self,
  keys : FixedArray[@effect.EffectDispatchKey],
) -> @js_async.Promise[@effect_review.EffectConnectorRecovery] =
  #| async (loan, keys) => {
  #|   const recovery = await loan.retainRecovery(keys);
  #|   return {kind: recovery.kind, observation_cid: recovery.observationCid, wire: recovery.wire};
  #| }

///|
/// The adopted Request owns its Site loan until the checker and its children
/// return. A denied Mapping uses the same base catalog as an absent Mapping.
fn borrow_effect_check_context(
  site : NodeConfiguredHttpsSite?,
  context : @installed_host.NativeLocalAdoptedRequestEnvironment,
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  retain : (InstalledEffectMappingBorrow) -> Unit,
  read_visibility~ : ((String, String) -> Bool)? = None,
  checking~ : Bool = false,
  observe_creates~ : ((Array[String]) -> Unit)? = None,
) -> Result[@installed_host.NativeLocalAdoptedRequestEnvironment, String] {
  let visible = match read_visibility {
    Some(visible) => visible
    None => policy.source_diagnostic_visibility(journal)
  }
  let context = match
    journal.registered_effect_request_environment_in_original_read(
      context,
      visible,
      observe_creates~,
    ) {
    Ok(context) => context
    Err(_) => return Err("ClientHostFailure")
  }
  guard site is Some(site) &&
    (
      context.source is None ||
      context.source.bind(source => source.https_site()) is Some(_)
    ) else {
    return Ok(context)
  }
  let loan = site.borrow_effect_mapping(visible, checking~)
  guard loan.supplied() else { return Ok(context) }
  retain(loan)
  guard loan.original() is Some(original) &&
    @source_publication.prepared_published_query_environment_matches(
      original.publication,
      original.publication_environment,
    ) else {
    return Err("ClientHostFailure")
  }
  let mut selected = context
  for environment in original.environments {
    match
      journal.admit_effect_check_environment_in_original_read(
        selected, environment,
      ) {
      Ok(next) => selected = next
      Err(_) => return Err("ClientHostFailure")
    }
  }
  Ok(selected)
}

///|
/// A role projection of the checked package catalog used by the Site loader.
pub(all) struct InstalledSourceProfile {
  profile_version : String
  registration : String
}

///|
fn configured_https_source_registration(
  catalog : FixedArray[InstalledSourceProfile],
  version : String,
) -> String? {
  let mut registration = None
  for profile in catalog {
    if profile.profile_version == version {
      guard registration is None && !profile.registration.is_empty() else {
        return None
      }
      registration = Some(profile.registration)
    }
  }
  registration
}

///|
/// The existing JS Source constructor takes an opaque physical input. Keep
/// the original documents and the generic capacity's input representation.
#external
pub type NodeConfiguredHttpsSiteMaterialInput

///|
extern "js" fn NodeConfiguredHttpsSiteMaterialInput::from_sources(
  principal : String,
  sources : FixedArray[@installed_host.NativeLocalAdoptedHttpsSiteDocuments],
  registrations : FixedArray[String],
  selected_files : FixedArray[
    FixedArray[@installed_host.NativeLocalHttpSourceSelectedDocument],
  ],
) -> NodeConfiguredHttpsSiteMaterialInput =
  #|(principal, sources, registrations, selectedFiles) => ({principal, sources: sources.map(
  #|  ({profile, site_file, site, principal}, index) => ({profile, site_file, site, principal,
  #|    registration: registrations[index], selected_files: selectedFiles[index]}))})

///|
extern "js" fn NodeConfiguredHttpsSiteMaterialInput::from_principal(
  principal : String,
) -> NodeConfiguredHttpsSiteMaterialInput = "principal => ({principal})"

///|
/// Original input and empty material token for the installed Site constructor.
pub struct ConfiguredHttpsSiteMaterial {
  input : NodeConfiguredHttpsSiteMaterialInput
  effects : FixedArray[@installed_host.NativeLocalAdoptedHttpsEffectDocuments]
  capacity : @resources.PreparationCapacity[
    NodeConfiguredHttpsSiteMaterialInput,
    Unit,
  ]
  root : String
  base_environment_wire : String
  effect_base_environment_wire : String?
  shared_publication_environment : @checked.CheckEnvironment?
  accept_cleanup : () -> Unit
  prepare_publication : (
    @checked.CheckEnvironment,
    String,
    @checked.CheckEnvironment?,
  ) -> Result[@source_publication.PreparedPublishedQueryEnvironment, String]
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
  borrow_source_catalog : () -> FixedArray[InstalledSourceProfile],
  observe_runtime : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
  construct : (ConfiguredHttpsSiteMaterial, String) -> @js_async.Promise[Bool],
  close : () -> @js_async.Promise[Bool],
  observe : () -> @js_async.Promise[InstalledLocalRunObserver],
  prepare_model : InstalledLocalModelHttpPrepare,
  initialize_file_site : () -> @js_async.Promise[Bool],
  prepare_http_source : JsPrepareInstalledHttpSource,
  resolve_http_source : JsResolveInstalledHttpSource,
  run_source_credential_command : JsRunSourceCredentialCommand?,
  decode_http_source_body : JsDecodeInstalledHttpSourceBody,
) -> @js_async.Promise[Result[Bool, String]] {
  @js_async.Promise::from_async(() => {
    let site = match
      original.initialize_site_material(
        runtime_window, borrow_source_catalog, observe_runtime, construct, close,
        prepare_http_source, resolve_http_source, run_source_credential_command,
        decode_http_source_body,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !loaded_host_component_cid.is_empty() {
      original.host_component_cid = Some(loaded_host_component_cid)
    }
    if !(initialize_file_site().wait() catch { _ => false }) {
      return Err("LocalHostOpeningUnavailable")
    }
    let observer = observe().wait() catch {
      _ => return Err("InvalidDiagnosticObserver")
    }
    if observer.enabled() && !original.install_run_observer(observer) {
      return Err("LocalHostOpeningUnavailable")
    }
    if !original.install_model_http(prepare_model) {
      return Err("LocalHostOpeningUnavailable")
    }
    Ok(site)
  })
}

///|
async fn InstalledLocalRuntime::initialize_site_material(
  original : Self,
  runtime_window : Int64,
  borrow_source_catalog : () -> FixedArray[InstalledSourceProfile],
  observe_runtime : (ConfiguredHttpsRuntimeIo) -> @js_async.Promise[
    ConfiguredHttpsRuntimeObservation,
  ],
  construct : (ConfiguredHttpsSiteMaterial, String) -> @js_async.Promise[Bool],
  close : () -> @js_async.Promise[Bool],
  prepare_http_source : JsPrepareInstalledHttpSource,
  resolve_http_source : JsResolveInstalledHttpSource,
  run_source_credential_command : JsRunSourceCredentialCommand?,
  decode_http_source_body : JsDecodeInstalledHttpSourceBody,
) -> Result[Bool, String] noraise {
  guard original.runtime is Some(runtime) &&
    original.journal is Some(journal) &&
    original.foreground_submission() is None &&
    original.site_close is None &&
    original.site_material is None else {
    return Err("InstalledSourceInitializationUnavailable")
  }
  let configured = original.retained
    .map(owner => owner.has_operator_site() || owner.has_operator_http_effect())
    .unwrap_or(false)
  journal
  .with_original_installation_read(async fn(_) noraise {
    let project_selection = match
      journal.project_source_selection_in_original_read() {
      Ok(value) => value
      Err(_) => return Err("InstalledSourceInitializationUnavailable")
    }
    if !configured && project_selection is None {
      return Ok(false)
    }
    guard journal.adopted_sdk_source_in_original_read(site_material=true)
      is Ok(context) else {
      return Err("InstalledSourceInitializationUnavailable")
    }
    guard journal.adopted_sdk_https_effects_in_original_read() is Ok(effects) else {
      return Err("InstalledEffectInitializationUnavailable")
    }
    let has_registered_effect = effects.any(document => {
      document.uses_installed_create()
    })
    let effects = effects.filter(document => !document.uses_installed_create())
    let sources = context.bind(adopted => adopted.https_sites).unwrap_or([])
    let effect = effects.get(0)
    let authored = if project_selection is Some(selection) {
      guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) &&
        journal.bind_adopted_sdk_runtime_in_original_read(
          runtime,
          policy,
          capacity_policy=original.capacity_policy,
        )
        is Ok(_) else {
        return Err("InstalledSourceInitializationUnavailable")
      }
      let environment = match context {
        Some(value) => value.environment
        None =>
          match
            journal.adopted_sdk_request_environment_in_original_read(policy) {
            Ok(value) => value.environment
            Err(_) => return Err("InstalledSourceInitializationUnavailable")
          }
      }
      let (principal, _) = policy.subjects()
      match
        journal.prepare_selected_project_http_sources_in_original_read(
          selection, environment, principal,
        ) {
        Ok(value) => value
        Err(ProjectSourceConnection(issue)) =>
          return Err(
            @installed_host.local_project_source_connection_code(issue),
          )
        Err(HttpSourceConfiguration(issue)) =>
          return Err(
            @installed_host.local_http_source_configuration_code(issue),
          )
        Err(ConfigurationLimit) => return Err("ConfigurationLimit")
        Err(_) => return Err("InstalledSourceInitializationUnavailable")
      }
    } else {
      None
    }
    if sources.is_empty() && effect is None && authored is None {
      if has_registered_effect {
        original.site_close = Some(close)
      }
      return Ok(has_registered_effect)
    }
    let shared = match context {
      Some(context) =>
        match journal.prepare_shared_http_sources_in_original_read(context) {
          Ok(originals) => originals
          Err(HttpSourceConfiguration(issue)) =>
            return Err(
              @installed_host.local_http_source_configuration_code(issue),
            )
          Err(Configuration(_)) => return Err("Configuration")
          Err(ConfigurationLimit) => return Err("ConfigurationLimit")
          Err(_) => return Err("InstalledSourceInitializationUnavailable")
        }
      None => []
    }
    if authored is Some(project) {
      shared.append(project.originals)
    }
    if !shared.is_empty() {
      original.site_close = Some(close)
    }
    if original.bind_configured_http_sources(
        journal, shared, runtime, prepare_http_source, resolve_http_source, run_source_credential_command,
        decode_http_source_body,
      )
      is Err(_) {
      return Err("InstalledSourceInitializationUnavailable")
    }
    original.project_http = authored
    let node_sources = []
    let node_selected_files = []
    let mut shared_index = 0
    for source in sources {
      if source.uses_shared_http_source() {
        let original = shared[shared_index]
        shared_index += 1
        if source.keeps_http_source_discovery() {
          node_sources.push(source)
          node_selected_files.push(original.discovery_files)
        }
      } else {
        node_sources.push(source)
        node_selected_files.push([])
      }
    }
    if node_sources.is_empty() && effect is None {
      if has_registered_effect {
        original.site_close = Some(close)
      }
      return Ok(has_registered_effect || authored is Some(_))
    }
    let runtime_cid = match
      original.observe_configured_https_runtime(runtime_window, observe_runtime) {
      Ok(cid) => cid
      Err(issue) => return Err(issue)
    }
    let publish_sources = (environment, sources) => {
      @installed_host.native_local_request_source_publication(
        environment,
        None,
        installed=sources,
        journal=Some(journal),
      )
      .map(pair => pair.0)
      .map_err(_ => "InvalidPublicSourcePublication")
    }
    let (physical_input, base_environment, prepare_publication) = match
      (context, node_sources, effect) {
      (Some(adopted), [first, ..], _) => {
        guard adopted.source.bind(source => source.https_site()) is Some(_) else {
          return Err("InvalidInstalledSourceProfile")
        }
        let catalog = borrow_source_catalog()
        let registrations = FixedArray::make(node_sources.length(), "")
        for index in 0..<node_sources.length() {
          guard node_sources[index].profile_version is Some(version) &&
            configured_https_source_registration(catalog, version)
            is Some(registration) else {
            return Err("InvalidInstalledSourceProfile")
          }
          registrations[index] = registration
        }
        guard runtime.installed_assets() is Ok((assets, _)) &&
          journal.configured_https_site_base_in_original_read(
            assets.environment,
            adopted,
          )
          is Ok(base_environment) else {
          return Err("InstalledSourceInitializationUnavailable")
        }
        let prepare = (loaded, wire, effect_original) => {
          if effect_original is Some(effect_original) &&
            !@environment.shared_connector_catalogs_match(
              @checked.checking_environment_wire(loaded),
              @checked.checking_environment_wire(effect_original),
            ) {
            return Err("InstalledCheckEnvironmentConflict")
          }
          guard journal.configured_https_source_environment_current(
            adopted,
            loaded,
            wire,
            shared_sources=shared,
          ) else {
            return Err("ForeignInstalledEnvironmentOriginal")
          }
          publish_sources(
            if shared.is_empty() {
              loaded
            } else {
              adopted.environment
            },
            adopted.source,
          )
        }
        (
          NodeConfiguredHttpsSiteMaterialInput::from_sources(
            first.principal,
            FixedArray::from_array(node_sources),
            registrations,
            FixedArray::from_array(node_selected_files),
          ),
          base_environment,
          prepare,
        )
      }
      (_, [], Some(input)) => {
        guard journal.configured_effect_site_seed_in_original_read() is Ok(seed) else {
          return Err("InstalledEffectInitializationUnavailable")
        }
        let prepare = (loaded, _, _) => {
          match context {
            Some(adopted) if !shared.is_empty() &&
              adopted.source.bind(source => source.https_site()) is Some(_) => {
              guard @environment.shared_connector_catalogs_match(
                @checked.checking_environment_wire(adopted.environment),
                @checked.checking_environment_wire(loaded),
              ) else {
                return Err("InstalledCheckEnvironmentConflict")
              }
              publish_sources(adopted.environment, adopted.source)
            }
            _ =>
              @installed_host.native_local_file_source_publication(loaded, [], [])
              .map(pair => pair.0)
              .map_err(_ => "InvalidPublicSourcePublication")
          }
        }
        (
          NodeConfiguredHttpsSiteMaterialInput::from_principal(input.principal),
          seed,
          prepare,
        )
      }
      _ => return Err("InstalledSourceInitializationUnavailable")
    }
    let effect_base_environment_wire = if node_sources.get(0) is Some(source) &&
      effect is Some(effect) {
      guard effect.principal == source.principal &&
        journal.configured_effect_site_seed_in_original_read() is Ok(seed) else {
        return Err("InstalledEffectInitializationUnavailable")
      }
      Some(seed)
    } else {
      None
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
        effects: FixedArray::from_array(effects),
        capacity,
        root,
        base_environment_wire: base_environment,
        effect_base_environment_wire,
        shared_publication_environment: if shared.is_empty() {
          None
        } else {
          context.map(value => value.environment)
        },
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
