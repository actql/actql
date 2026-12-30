///|
fn NativeLocalJournalCapture::runtime_binding_access(
  self : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  https_authority : NativeLocalPolicyAuthority?,
) -> NativeLocalRuntimeBindingAccess {
  {
    runtime_current: runtime => {
      if self.read_operation.may_reuse() {
        runtime.local_runtime_require_live() is Ok(_)
      } else {
        runtime.check_current() is Ok(_)
      }
    },
    scope: (principal, connection) => {
      if https_authority is Some(authority) {
        if authority.principal == principal &&
          authority.connection == connection &&
          authority.belongs_to_original_read(self) {
          Ok(authority.scope)
        } else {
          Err(Journal(AuthorizationDenied))
        }
      } else {
        self.operation_scope(host, material, principal, connection)
      }
    },
    read_allowed: (principal, connection) => {
      if https_authority is Some(authority) {
        if authority.principal != principal ||
          authority.connection != connection ||
          !authority.belongs_to_original_read(self) {
          return false
        }
        // This predicate admits only Runtime originals. An installed Source
        // submission can use them under its named write without RunRead.
        return match authority.purpose {
          ReadRunMaterials | ReadResultPolicy(_) => true
          WriteConfiguredHttps(_, _, _) =>
            authority.configured_https_write_current()
          _ => false
        }
      }
      if self.read_transfer is Some(read) {
        return self.observed_run_allowed(
            host,
            material,
            principal,
            connection,
            read.subject,
            read.scope,
          )
          is Ok(true)
      }
      self.operation_account(host, material, {
        principal,
        connection,
        resource: "run",
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
    },
    selected: name => {
      // The current original above admitted this immutable settings
      // list in the same command. No caller callback or mutation is
      // dispatched between that observation and this pure selection.
      match
        host.session.settings.files.iter().find_first(file => file.name == name) {
        Some(file) => Ok(file)
        None => Err(CustodyLost)
      }
    },
  }
}

///|
// Runtime binding consumes the existing command's admitted material. Its
// closed getters project scope, Account and selected-file facts without SQL.
// Actual Runtime/Read lifetime remains checked by the retained original port.
fn[T] NativeLocalJournalCapture::with_runtime_binding_access(
  self : NativeLocalJournalCapture,
  operation : (
    NativeLocalHostConnection,
    NativeLocalRuntimeBindingAccess,
    NativeClientJournalOperationAccess,
  ) -> Result[T, NativeClientRunJournalIssue],
  https_authority~ : NativeLocalPolicyAuthority? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  let result = self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let observe = () => {
      let access = self.runtime_binding_access(host, material, https_authority)
      with_local_runtime_binding_frame(
        access,
        () => {
          match self.check_original_read_lifetime() {
            Ok(_) => true
            Err(issue) => {
              if self.read_operation_issue is None {
                self.read_operation_issue = Some(issue)
              }
              false
            }
          }
        },
        retained => operation(host, retained, operations),
      )
    }
    let observed = if self.read_operation.may_reuse() &&
      host.journal.operation_active {
      match
        host.journal.check_transaction_context(reads=Some(operations.reads)) {
        Ok(_) => observe()
        Err(issue) => Err(issue)
      }
    } else {
      // Preserve the unscoped entrance's original snapshot semantics.
      host.journal.transaction_with_reads(observe, reads=Some(operations.reads))
    }
    observed.map_err(issue => Journal(issue))
  })
  match result {
    Err(issue) => Err(issue)
    Ok(value) =>
      // Preserve actual Read lifetime/return failure. Trusted metadata work
      // did not create a new configuration or Account observation boundary.
      self.check_current_in_original_read().map(_ => value)
  }
}

///|
/// Bind the same captured Runtime using this acquired Journal's original
/// current material and Account read decision. Success includes the existing
/// no-historical-witness restriction, without checking the same binding again.
/// This neither migrates an old cohort nor prepares or dispatches a Run.
pub fn NativeLocalJournalCapture::bind_packaged_runtime_in_original_read(
  self : NativeLocalJournalCapture,
  current : NativeLocalPackagedRuntime,
  principal : String,
  connection : String,
  environment_file : String,
  run_file : String,
  runtime_file : String,
  capacity_policy~ : Json? = None,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  admitted_environment~ : @checked.CheckEnvironment? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.with_runtime_binding_access(
    (host, access, operations) => {
      match
        host.bind_packaged_runtime_with_access(
          current,
          principal,
          connection,
          environment_file,
          run_file,
          runtime_file,
          access,
          operations~,
          capacity_policy~,
          checked_wire=admitted_environment.map(
            @checked.checking_environment_wire,
          ),
        ) {
        Err(issue) => Err(issue)
        Ok(_) =>
          match host.packaged_runtime {
            None => Err(CustodyLost)
            Some(binding) =>
              match binding.pair {
                None => Ok(())
                Some(_) => require_local_historical_runtime_implementation()
              }
          }
      }
    },
    https_authority~,
  )
}

///|
priv enum NativeAdoptedSdkRuntimePurpose {
  ObserveInstalledRuntime
  PrepareInstalledSubmission
}

///|
/// Join the packaged Runtime to the exact SDK originals already selected by
/// the current adoption. The ordinary Store borrows this same runtime binding.
pub fn NativeLocalJournalCapture::bind_adopted_sdk_runtime_in_original_read(
  self : NativeLocalJournalCapture,
  current : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  capacity_policy~ : Json? = None,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  admitted_environment~ : @checked.CheckEnvironment? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.bind_adopted_sdk_runtime(
    current,
    policy,
    ObserveInstalledRuntime,
    capacity_policy,
    https_authority,
    admitted_environment,
  )
}

///|
/// Bind installation metadata for a connection that can prepare a submission.
/// This does not lend a saved Run or Result or authorize checkpoint recovery.
pub fn NativeLocalJournalCapture::bind_adopted_sdk_runtime_for_submission_in_original_read(
  self : Self,
  current : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  capacity_policy~ : Json?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.bind_adopted_sdk_runtime(
    current,
    policy,
    PrepareInstalledSubmission,
    capacity_policy,
    None,
    None,
  )
}

///|
fn NativeLocalJournalCapture::bind_adopted_sdk_runtime(
  self : Self,
  current : NativeLocalPackagedRuntime,
  policy : NativeLocalRunPolicyBinding,
  purpose : NativeAdoptedSdkRuntimePurpose,
  capacity_policy : Json?,
  https_authority : NativeLocalPolicyAuthority?,
  admitted_environment : @checked.CheckEnvironment?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let https_authority = match https_authority {
    Some(_) => https_authority
    None => policy.https_write.map(write => write.authority)
  }
  if self.retained_operator_settings() is Some((settings, environment, _)) {
    guard settings.run_file is Some(run) &&
      self.opening is JournalAcquired(host) &&
      physical_equal(host, policy.host) else {
      return Err(CustodyLost)
    }
    return self.bind_packaged_runtime_in_original_read(
      current,
      settings.principal,
      settings.connection,
      environment,
      run,
      "runtime.json",
      capacity_policy~,
      https_authority~,
      admitted_environment~,
    )
  }
  self.with_runtime_binding_access(
    (host, access, _) => {
      guard physical_equal(host, policy.host) &&
        policy.sdk_read is Some(_) &&
        (
          (access.read_allowed)(policy.principal, policy.connection) ||
          (
            purpose is PrepareInstalledSubmission &&
            https_authority is None &&
            policy.current_run_policy_authority(self, None, PrepareRunPolicy)
          )
        ) &&
        (access.runtime_current)(current) &&
        current.installed_assets() is Ok(installed_assets) else {
        return Err(AuthorizationDenied)
      }
      let roles = @host.client_local_product_sdk_settings()
      guard (access.selected)(roles.environment) is Ok(environment) &&
        (access.selected)(roles.compute) is Ok(compute) &&
        (access.selected)(roles.result_policy) is Ok(result_policy) &&
        physical_equal(compute, policy.run_file) else {
        return Err(CustodyLost)
      }
      let (assets, contracts) = installed_assets
      let selected_environment = @utf8.decode(environment.body) catch {
        _ => return Err(CustodyLost)
      }
      guard @host.client_local_product_sdk_environment_matches(
          assets.environment,
          selected_environment,
        ) &&
        result_policy.body == @utf8.encode(assets.result_policy) &&
        @local.admit_client_local_shared_compute_original(
          compute.body,
          assets.registry,
          assets.values,
          assets.fragment,
          assets.ordered,
          Some(contracts),
        )
        is Ok(_) else {
        return Err(CustodyLost)
      }
      if capacity_policy is Some(requested) &&
        !local_runtime_selected_capacity_matches(
          selected_environment, requested,
        ) {
        return Err(RuntimeBinding(CapacityPolicyMismatch))
      }
      host.retain_packaged_runtime_original(
        {
          current,
          installed_assets: (
            { ..assets, environment: selected_environment, },
            contracts,
          ),
          files: [environment, compute, result_policy],
          pair: None,
          principal: policy.principal,
          connection: policy.connection,
          scope: policy.scope,
        },
        access,
      )
    },
    https_authority~,
  )
}

///|
/// The unchanged cohort needs no migration. Historical operational witnesses
/// remain unavailable, just as at the original binding entrance; a scalar pair
/// or caller label cannot select an unsupported upgrade through this route.
pub fn NativeLocalJournalCapture::require_packaged_runtime_upgrade_in_original_read(
  self : NativeLocalJournalCapture,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.with_runtime_binding_access((host, access, _) => {
    match host.packaged_runtime {
      None => Ok(())
      Some(binding) => {
        if !local_runtime_binding_current_with_access(binding, access) {
          return Err(CustodyLost)
        }
        match binding.pair {
          None => Ok(())
          Some(_) => require_local_historical_runtime_implementation()
        }
      }
    }
  })
}

///|
/// The original selected cohort needs no historical replacement pair. Keep
/// the existing pure no-pair result after actual Runtime/current observation;
/// historical pair routes still require their unsupported original witness.
pub fn NativeLocalJournalCapture::runtime_submission_assets_in_original_read(
  self : NativeLocalJournalCapture,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  max_work : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[NativeLocalRuntimeSubmission, NativeLocalAdoptionIssue] {
  self.with_runtime_binding_access(
    (host, access, _) => {
      guard host.packaged_runtime is Some(binding) &&
        local_runtime_binding_current_with_access(binding, access) else {
        return Err(CustodyLost)
      }
      if binding.pair is Some(_) {
        return Err(UnsupportedPreparation)
      }
      // This exact existing branch performs no SQL, epoch or Runtime acquisition.
      host.packaged_runtime_assets_for_submission(
        reference, preparation, max_work,
      )
    },
    https_authority=https_write.map(write => write.authority),
  )
}

///|
pub fn admit_native_local_check_environment(
  body : String,
  evidence : String,
) -> @checked.CheckEnvironment? {
  @host.admit_local_relation_check_environment(
    body,
    evidence,
    graph=@installed_families.has_graph(),
    tea=true,
  )
}

///|
pub struct NativeLocalAdoptedHttpsSiteDocuments {
  priv installation : NativeLocalSourceInstallation
  profile : String
  profile_version : String?
  site_file : String
  site : Bytes
  principal : String
  priv capture : NativeLocalJournalCapture
}

///|
pub struct NativeLocalAdoptedRequestEnvironment {
  source : NativeLocalInstalledSources?
  environment : @checked.CheckEnvironment
  https_sites : Array[NativeLocalAdoptedHttpsSiteDocuments]?
  registered_effect : NativeLocalRegisteredEffectCheck?
}

///|
/// The CLI and SDK retain their selected Source originals on the Session.
/// The Site documents and Check Environment belong to the same adopted Host
/// and Read. Only Site construction borrows the documents. Request admission
/// uses the selected installation and Environment.
pub fn NativeLocalJournalCapture::adopted_sdk_source_in_original_read(
  self : Self,
  site_material~ : Bool = false,
) -> Result[NativeLocalAdoptedRequestEnvironment?, NativeLocalAdoptionIssue] {
  if self.authorize_source_access(RequireSourceOriginal) is Err(issue) {
    return Err(issue)
  }
  guard self.opening is JournalAcquired(host) &&
    host.session.source_originals is Some(source) &&
    !source.originals.is_empty() &&
    host.session.operator_settings is Some((settings, name, evidence)) else {
    return Ok(None)
  }
  self
  .read_adopted_source_material(source, settings.principal, site_material)
  .bind(https_sites => {
    self
    .read_adopted_sdk_check_environment_in_original_read(
      name,
      evidence,
      graph=host.graph_snapshot_store_selected(),
    )
    .map(environment => {
      Some({
        source: Some(source),
        environment,
        https_sites,
        registered_effect: None,
      })
    })
  })
}

///|
/// An explicit Operator command already admits its Check Environment.
pub fn NativeLocalJournalCapture::adopted_operator_https_source_in_original_read(
  self : Self,
  source : NativeLocalInstalledSources,
  principal : String,
  environment : @checked.CheckEnvironment,
) -> Result[NativeLocalAdoptedRequestEnvironment?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    host.session.source_originals is Some(selected) &&
    physical_equal(selected, source) else {
    return Ok(None)
  }
  self
  .read_adopted_source_material(source, principal, true)
  .map(https_sites => {
    Some({
      source: Some(source),
      environment,
      https_sites,
      registered_effect: None,
    })
  })
}

///|
fn NativeLocalJournalCapture::read_adopted_source_material(
  self : Self,
  source : NativeLocalInstalledSources,
  principal : String,
  site_material : Bool,
) -> Result[
  Array[NativeLocalAdoptedHttpsSiteDocuments]?,
  NativeLocalAdoptionIssue,
] {
  for original in source.originals {
    let (name, bytes) = original.original_configuration()
    match self.selected_configuration_in_original_read(name) {
      Ok(body) if body == bytes => ()
      Ok(_) => return Err(SourceChanged)
      Err(issue) => return Err(issue)
    }
  }
  if !site_material {
    return Ok(None)
  }
  self.read_adopted_site_material(source, () => Ok(principal), _ => true)
}

///|
/// Borrow Site documents after the adopted Source files have been checked on
/// this Read. A consumer asks only for the profiles it will inspect.
fn NativeLocalJournalCapture::read_adopted_site_material(
  self : Self,
  source : NativeLocalInstalledSources,
  principal : () -> Result[String, NativeLocalAdoptionIssue],
  selected_profile : (String?) -> Bool,
) -> Result[
  Array[NativeLocalAdoptedHttpsSiteDocuments]?,
  NativeLocalAdoptionIssue,
] {
  let count = source.originals.fold(init=0, (count, original) => {
    if original.profile is SiteProfile(selection) {
      count +
      selection.sites.fold(init=0, (count, site) => {
        count + (if selected_profile(site.profile_version) { 1 } else { 0 })
      })
    } else {
      count
    }
  })
  if count == 0 {
    return Ok(None)
  }
  let principal = match principal() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if count > 1 {
    let count = count.to_int64()
    let metadata = operator_metadata_price(
      operator_metadata_units(count + 2L, 8L * count, 0L, 0L),
    ) catch {
      _ => return Err(ConfigurationLimit)
    }
    guard self.fund_saved_result_read_metadata(metadata, metadata) else {
      return Err(ConfigurationLimit)
    }
  }
  let sites = Array(capacity=count)
  for original in source.originals {
    if original.profile is SiteProfile(selection) {
      for selected in selection.sites {
        guard selected_profile(selected.profile_version) else { continue }
        match self.selected_configuration_in_original_read(selected.site_file) {
          Err(issue) => return Err(issue)
          Ok(site) =>
            sites.push({
              installation: original,
              profile: selected.profile_wire,
              profile_version: selected.profile_version,
              site_file: selected.site_file,
              site,
              principal,
              capture: self,
            })
        }
      }
    }
  }
  Ok(Some(sites))
}

///|
/// Resolve the installed Request's checking environment under its original Read.
pub fn NativeLocalJournalCapture::adopted_sdk_request_environment_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
) -> Result[NativeLocalAdoptedRequestEnvironment, NativeLocalAdoptionIssue] {
  self
  .adopted_sdk_source_in_original_read()
  .bind(original => {
    if original is Some(context) {
      return Ok(context)
    }
    self.request_environment_without_installed_source(policy)
  })
}

///|
fn NativeLocalJournalCapture::request_environment_without_installed_source(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
) -> Result[NativeLocalAdoptedRequestEnvironment, NativeLocalAdoptionIssue] {
  let graph = self.graph_snapshot_store_selected()
  if !policy.is_sdk_product() {
    return self
      .adopted_operator_environment_in_original_read(graph~)
      .map(environment => {
        source: None,
        environment,
        https_sites: None,
        registered_effect: None,
      })
  }
  guard self.opening is JournalAcquired(host) &&
    physical_equal(host, policy.host) &&
    host.packaged_runtime is Some(binding) else {
    return Err(CustodyLost)
  }
  let environment_original = binding.installed_assets.0.environment
  let descriptor = @json.parse(environment_original) catch {
    _ => return Err(Encoding)
  }
  guard descriptor is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(evidence)) &&
    @host.admit_local_relation_check_environment(
      environment_original,
      evidence,
      graph~,
      tea=true,
    )
    is Some(environment) else {
    return Err(Encoding)
  }
  Ok({ source: None, environment, https_sites: None, registered_effect: None, })
}

///|
/// Lend the adopted Operator environment for checking, submission and recovery.
fn NativeLocalJournalCapture::adopted_operator_environment_in_original_read(
  self : Self,
  graph~ : Bool = false,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  guard self.retained_operator_settings() is Some((_, name, evidence)) else {
    return Err(CustodyLost)
  }
  self.read_adopted_sdk_check_environment_in_original_read(
    name,
    evidence,
    graph~,
  )
}

///|
fn NativeLocalJournalCapture::read_adopted_sdk_check_environment_in_original_read(
  self : Self,
  name : String,
  evidence : String,
  graph~ : Bool = false,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  self
  .read_adopted_check_wire_in_original_read(name, evidence)
  .bind(wire => self.admit_adopted_check_wire_in_original_read(wire, graph~))
}

///|
/// Retain the wire already constructed on this Host's installation Read.
/// Each later Read still selects its own current Account and file original.
pub fn NativeLocalJournalCapture::retain_adopted_sdk_site_check_wire_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
  original_catalog? : @environment.CatalogContents,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.async_read is Some(installing) &&
    installing.entry.ownership is HostInstallation &&
    self.retained_operator_settings() is Some((_, name, evidence)) &&
    self.opening is JournalAcquired(host) else {
    return Err(CustodyLost)
  }
  let body = self.selected_configuration_in_original_read(name)
  guard body is Ok(body) else { return body.map(_ => ()) }
  if body.length() <= local_runtime_environment_max_bytes {
    return Ok(())
  }
  let wire = @checked.checking_environment_wire(environment)
  guard host.session.settings.files.iter().find_first(file => file.name == name)
    is Some(file) &&
    file.body == body &&
    @environment.cid(wire) == evidence &&
    local_runtime_check_environment_is_original(wire, file) else {
    return Err(CustodyLost)
  }
  if original_catalog is Some(catalog) &&
    !physical_equal(
      wire,
      @environment.contract_registry_environment(
        @environment.catalog_registry(catalog),
      ),
    ) {
    return Err(CustodyLost)
  }
  if self.installed_source_check_wire is Some(current) {
    guard physical_equal(current.wire, wire) &&
      current.file.generation == file.generation &&
      current.file.content_cid == file.content_cid &&
      (
        original_catalog is None ||
        (
          original_catalog is Some(catalog) &&
          current.catalog is Some(saved) &&
          physical_equal(catalog, saved)
        )
      ) else {
      return Err(CustodyLost)
    }
    return Ok(())
  }
  guard @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 3L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    self.fund_saved_result_read_metadata(bytes, bytes) else {
    return Err(ConfigurationLimit)
  }
  self.installed_source_check_wire = Some({
    file,
    wire,
    catalog: original_catalog,
  })
  Ok(())
}

///|
fn NativeLocalJournalCapture::read_adopted_check_wire_in_original_read(
  self : Self,
  name : String,
  evidence : String,
) -> Result[@environment.WireEnvironment, NativeLocalAdoptionIssue] {
  self
  .selected_configuration_in_original_read(name)
  .bind(body => {
    if self.installed_source_check_wire is Some(saved) &&
      saved.file.name == name {
      return self
        .match_installed_source_check_original(saved, body, evidence)
        .map(_ => saved.wire)
    }
    let utf16 = body.length().to_int64() * 2L
    if !self.fund_saved_result_read_metadata(utf16, utf16) {
      return Err(ConfigurationLimit)
    }
    let text = @utf8.decode(body) catch { _ => return Err(Encoding) }
    self.admit_adopted_wire_text_in_original_read(
      text,
      evidence,
      original_body=body,
    )
  })
}

///|
fn NativeLocalJournalCapture::match_installed_source_check_original(
  self : Self,
  saved : NativeLocalInstalledSourceCheckOriginal,
  body : Bytes,
  evidence : String,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let original = saved.file
  guard self.opening is JournalAcquired(host) &&
    host.session.settings.files
    .iter()
    .find_first(file => file.name == original.name)
    is Some(file) &&
    file.generation == original.generation &&
    file.content_cid == original.content_cid &&
    body == original.body &&
    @environment.cid(saved.wire) == evidence &&
    local_runtime_check_environment_is_original(saved.wire, file) else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::installed_source_catalog_in_original_read(
  self : Self,
  environment : @checked.CheckEnvironment,
) -> Result[@environment.CatalogContents?, NativeLocalAdoptionIssue] {
  guard self.installed_source_check_wire is Some(saved) &&
    saved.catalog is Some(catalog) &&
    physical_equal(saved.wire, @checked.checking_environment_wire(environment)) else {
    return Ok(None)
  }
  guard self.retained_operator_settings() is Some((_, name, evidence)) &&
    name == saved.file.name else {
    return Err(CustodyLost)
  }
  self
  .selected_configuration_in_original_read(name)
  .bind(body => {
    self
    .match_installed_source_check_original(saved, body, evidence)
    .map(_ => Some(catalog))
  })
}

///|
fn NativeLocalJournalCapture::admit_adopted_wire_text_in_original_read(
  self : Self,
  text : String,
  evidence : String,
  original_body? : Bytes,
) -> Result[@environment.WireEnvironment, NativeLocalAdoptionIssue] {
  if original_body is Some(body) &&
    body.length() > local_runtime_environment_max_bytes {
    guard @execution.json_source_preflight_capacity(
        body.length(),
        object_width_depth=64,
      )
      is Some(preflight) &&
      self.fund_saved_result_read_metadata(
        0L,
        @execution.execution_capacity_execution_bytes(preflight),
        retain_output=false,
      ) &&
      local_runtime_source_wire_read_geometry(body, text) is Some(geometry) &&
      @environment.wire_admission_construction_extent(geometry).bind(extent => {
        @execution.preparation_representation_cost(
          native_model_http_metadata_units(extent),
        )
      })
      is Some(execution) &&
      @environment.wire_admission_retained_extent(geometry).bind(extent => {
        @execution.preparation_representation_cost(
          native_model_http_metadata_units(extent),
        )
      })
      is Some(retained) &&
      self.fund_saved_result_read_metadata(retained, execution) else {
      return Err(ConfigurationLimit)
    }
  } else {
    guard @host.client_project_model_environment_read_inventory(text).bind(
        @execution.preparation_representation_cost,
      )
      is Some(bytes) &&
      self.fund_saved_result_read_metadata(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
  }
  match @host.admit_client_check_environment_wire(text, evidence) {
    Some(wire) => Ok(wire)
    None => Err(CustodyLost)
  }
}

///|
fn NativeLocalJournalCapture::fund_adopted_checker_in_original_read(
  self : Self,
  wire : @environment.WireEnvironment,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard @environment.model_tasks_admission_construction_extent(wire).bind(extent => {
      @execution.preparation_representation_cost(
        native_model_http_metadata_units(extent),
      )
    })
    is Some(task_bytes) &&
    @execution.preparation_representation_cost(
      native_model_http_metadata_units(
        @host.client_check_environment_wrapper_construction_extent(true),
      ),
    )
    is Some(wrapper_bytes) &&
    self.fund_saved_result_read_metadata(
      task_bytes + wrapper_bytes,
      task_bytes + wrapper_bytes,
    ) else {
    return Err(ConfigurationLimit)
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::extend_adopted_checker_in_original_read(
  self : Self,
  original : @checked.CheckEnvironment,
  wire : @environment.WireEnvironment,
  admit_model_tasks~ : Bool = false,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  self
  .fund_adopted_checker_in_original_read(wire)
  .bind(_ => {
    match
      @checked.checking_environment_with_extended_wire(
        original,
        wire,
        admit_model_tasks~,
      ) {
      Some(environment) => Ok(environment)
      None => Err(CustodyLost)
    }
  })
}

///|
fn NativeLocalJournalCapture::admit_adopted_check_wire_in_original_read(
  self : Self,
  wire : @environment.WireEnvironment,
  graph~ : Bool,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  if self.fund_adopted_checker_in_original_read(wire) is Err(issue) {
    return Err(issue)
  }
  if self
    .retained_operator_settings()
    .bind(selected => selected.0.calendar_table)
    is Some(table) {
    guard self.opening is JournalAcquired(host) else { return Err(CustodyLost) }
    return self
      .selected_configuration_in_original_read("host.json")
      .bind(operator => {
        admit_native_local_calendar_environment(
          wire,
          host.session.source_root,
          table,
          operator,
          (retained, execution) => {
            self.fund_saved_result_read_metadata(retained, execution)
          },
          graph~,
        )
      })
  }
  match
    @host.admit_local_relation_check_environment_from_wire(
      wire,
      graph~,
      tea=true,
    ) {
    Some(environment) => Ok(environment)
    None => Err(CustodyLost)
  }
}
