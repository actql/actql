///|
priv enum NativeRunPolicyAccess {
  ReadRunPolicy
  LookupOriginalCancellation
  PrepareRunPolicy
  AcceptRunPolicy
}

///|
// Current Policy authority is observed from this same captured adoption and
// entered Read. The original profile remains DATA, not an issuer or grant.
fn NativeLocalRunPolicyBinding::current_in_original_read(
  self : NativeLocalRunPolicyBinding,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity?,
  new_submission : Bool,
) -> Bool {
  let access = if new_submission { AcceptRunPolicy } else { ReadRunPolicy }
  self.current_run_policy_authority(capture, request, access)
}

///|
fn NativeLocalRunPolicyBinding::current_run_policy_authority(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity?,
  access : NativeRunPolicyAccess,
) -> Bool {
  if self.https_write is Some(write) &&
    access is (PrepareRunPolicy | AcceptRunPolicy) {
    return (
        request is None ||
        (
          request is Some(original) &&
          @host.client_request_authority_scope_cid(original) == self.scope
        )
      ) &&
      write.current(capture, self.principal, self.connection, self.scope)
  }
  self.local_run_policy_account(capture, request, access) is Some(_)
}

///|
fn NativeLocalRunPolicyBinding::current_local_account_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity?,
  new_submission : Bool,
) -> @authorization.AdmittedAccountConfiguration? {
  let access = if new_submission { AcceptRunPolicy } else { ReadRunPolicy }
  self.local_run_policy_account(capture, request, access)
}

///|
fn NativeLocalRunPolicyBinding::local_run_policy_account(
  self : Self,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity?,
  access : NativeRunPolicyAccess,
) -> @authorization.AdmittedAccountConfiguration? {
  capture
  .with_current_adoption_material_in_original_read((host, material, _operations) => {
    if !physical_equal(host, self.host) ||
      !physical_equal(host.journal, self.host.journal) ||
      !(self.origin is Selected) ||
      (
        request is Some(original) &&
        @host.client_request_authority_scope_cid(original) != self.scope
      ) {
      return Err(CustodyLost)
    }
    if !(capture.operation_scope(
        host,
        material,
        self.principal,
        self.connection,
      )
      is Ok(scope) &&
      scope == self.scope) {
      return Err(CustodyLost)
    }
    for file in self.files {
      let selected = if capture.read_operation.may_reuse() {
        // The scope check already observed these immutable originals.
        host.session.settings.files.any(original => {
          original.name == file.name && original.body == file.body
        })
      } else {
        capture.selected_configuration_in_original_read(file.name) is Ok(body) &&
        body == file.body
      }
      if !selected {
        return Err(CustodyLost)
      }
    }
    if access is ReadRunPolicy && capture.read_transfer is Some(read) {
      return capture
        .observed_run_allowed(
          host,
          material,
          self.principal,
          self.connection,
          read.subject,
          self.scope,
        )
        .bind(allowed => {
          if allowed {
            Ok(material.account)
          } else {
            Err(Journal(AuthorizationDenied))
          }
        })
    }
    let operations = match access {
      ReadRunPolicy => ["read"]
      LookupOriginalCancellation =>
        return capture
          .original_run_operation_allowed(
            host,
            material,
            self.principal,
            self.connection,
            self.scope,
            "cancel",
          )
          .bind(allowed => {
            if allowed {
              Ok(material.account)
            } else {
              Err(Journal(AuthorizationDenied))
            }
          })
      PrepareRunPolicy => ["submit", "publish"]
      AcceptRunPolicy => ["submit", "publish", "read"]
    }
    for operation in operations {
      match
        capture.operation_account(host, material, {
          principal: self.principal,
          connection: self.connection,
          resource: "run",
          operation,
        }) {
        Ok(@authorization.Allow(_)) => ()
        Ok(_) => return Err(Journal(AuthorizationDenied))
        Err(issue) => return Err(issue)
      }
    }
    // Retained Account evaluation and file selection are synchronous. In
    // other scopes they may observe physical originals, so check on return.
    if capture.read_operation.may_reuse() {
      Ok(material.account)
    } else {
      capture.check_current_in_original_read().map(_ => material.account)
    }
  })
  .to_option()
}

///|
/// Bind only explicitly selected profile/role originals under this capture's
/// current Read. Missing legacy roles remain unavailable; no upgrade or new
/// Policy is issued by this observation.
pub fn NativeLocalJournalCapture::bind_run_policy_profile_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
  https_authority~ : NativeLocalPolicyAuthority? = None,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  self.bind_selected_run_policy(
    principal,
    connection,
    profile_file,
    read_file,
    run_file,
    ReadRunPolicy,
    https_authority~,
  )
}

///|
/// Select the retained Policy for private preparation under the current submit
/// and publish permissions. Run admission and disclosure authorize separately.
pub fn NativeLocalJournalCapture::bind_run_policy_profile_for_submission_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  self.bind_selected_run_policy(
    principal,
    connection,
    profile_file,
    read_file,
    run_file,
    PrepareRunPolicy,
    https_authority=None,
  )
}

///|
fn NativeLocalJournalCapture::bind_selected_run_policy(
  self : Self,
  principal : String,
  connection : String,
  profile_file : String,
  read_file : String,
  run_file : String,
  access : NativeRunPolicyAccess,
  https_authority~ : NativeLocalPolicyAuthority?,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  match self.check_current_in_original_read() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.opening is JournalAcquired(host) else { return Err(CustodyLost) }
  let read = match host.session.selected_configuration(read_file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let wire = @utf8.decode(read) catch { _ => return Err(Encoding) }
  let selection = match admit_native_local_read_purpose(wire) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  guard selection.expiry is AcceptedRunProfile(roles) &&
    roles.run_file == run_file &&
    selection.principal == principal &&
    selection.connection == connection else {
    return Err(CustodyLost)
  }
  if !(host.session.settings.files
    .iter()
    .find_first(file => file.name == profile_file)
    is Some(original) &&
    original.content_cid == roles.profile_cid) {
    return Err(CustodyLost)
  }
  host
  .bind_run_policy_profile_with_capture(
    self.crypto,
    principal,
    connection,
    profile_file,
    read_file,
    roles.run_file,
    roles.retention_file,
    roles.store_file,
    access,
    capture=Some(self),
    https_authority~,
  )
  .map_err(issue => Journal(issue))
}

///|
/// Bind the installed SDK metadata only after the retained adoption has been
/// verified by the same Journal Read. The current CLI caller and Grant are
/// checked independently before a Result is delivered.
pub fn NativeLocalJournalCapture::bind_adopted_sdk_run_policy_in_original_read(
  self : NativeLocalJournalCapture,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  local_source_answer~ : NativeLocalSourceHostAnswer? = None,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  self.bind_adopted_sdk_policy(
    ReadRunPolicy,
    https_authority,
    local_source_answer,
  )
}

///|
pub fn NativeLocalJournalCapture::bind_adopted_sdk_run_policy_for_submission_in_original_read(
  self : Self,
  local_source_answer~ : NativeLocalSourceHostAnswer?,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  self.bind_adopted_sdk_policy(PrepareRunPolicy, None, local_source_answer)
}

///|
fn NativeLocalJournalCapture::bind_adopted_sdk_policy(
  self : Self,
  access : NativeRunPolicyAccess,
  https_authority : NativeLocalPolicyAuthority?,
  local_source_answer : NativeLocalSourceHostAnswer?,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  if self.retained_operator_settings() is Some((settings, _, _)) {
    guard settings.run_policy_profile_file is Some(profile) &&
      settings.read_file is Some(read) &&
      settings.run_file is Some(run) else {
      return Err(CustodyLost)
    }
    return self
      .bind_selected_run_policy(
        settings.principal,
        settings.connection,
        profile,
        read,
        run,
        access,
        https_authority~,
      )
      .bind(policy => {
        guard policy.host.session.operator_run is Some(original) &&
          original.select(run, policy.run_file.body) is Some(store) else {
          return Err(CustodyLost)
        }
        Ok({ ..policy, sdk_store: Some(store), local_source_answer, })
      })
  }
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    host
    .bind_adopted_sdk_run_policy(self, operations.reads, access)
    .map_err(issue => Journal(issue))
  })
}

///|
// Only the decoder can pair a selected file with its typed Run settings.
// The pair carries no authority and is rechecked on the current policy Read.
pub struct NativeLocalOperatorRunOriginal {
  name : String
  body : Bytes
  installation : @local.ClientLocalRunInstallationData
}

///|
pub fn NativeLocalOperatorRunOriginal::admit(
  name : String,
  body : Bytes,
  installed~ : @local.ClientInstalledSequenceContracts? = None,
  funding~ : ((Int64, Int64) -> Bool)? = None,
) -> Result[
  NativeLocalOperatorRunOriginal,
  @local.ClientLocalRunInstallationDataIssue,
] raise {
  let wire = @utf8.decode(body)
  let cursor = native_local_operator_settings_cursor(
    funding,
    wire,
    max_input_bytes=65536,
    max_nodes=8192,
  )
  native_timing_count(31)
  @local.admit_client_local_run_installation_data(cursor, installed~).map(installation => {
    name,
    body,
    installation,
  })
}

///|
pub fn NativeLocalOperatorRunOriginal::select(
  self : Self,
  name : String,
  body : Bytes,
) -> @local.ClientLocalRunInstallationData? {
  if self.name == name && self.body == body {
    Some(self.installation)
  } else {
    None
  }
}

///|
fn NativeLocalJournalCapture::retained_operator_settings(
  self : Self,
) -> (LocalHostSettings, String, String)? {
  match self.opening {
    JournalAcquired(host) => host.session.operator_settings
    _ => None
  }
}

///|
pub fn NativeLocalJournalCapture::bind_configured_https_read_policy_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  guard authority.configured_read_account is Some(_) &&
    authority.purpose is (ReadRunMaterials | ReadResultPolicy(_)) &&
    authority.belongs_to_original_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  self.bind_configured_https_policy_in_original_read(authority)
}

///|
/// A checked HTTPS write uses the same admitted profile, retention and Store
/// as the read path. Its current authority cannot be used for Result access.
pub fn NativeLocalJournalCapture::bind_configured_https_write_policy_in_original_read(
  self : Self,
  write : NativeLocalConfiguredHttpsWrite,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  guard write.authority.belongs_to_original_read(self) else {
    return Err(Journal(AuthorizationDenied))
  }
  self
  .bind_configured_https_policy_in_original_read(write.authority)
  .map(policy => { ..policy, https_write: Some(write), })
}

///|
fn NativeLocalJournalCapture::bind_configured_https_policy_in_original_read(
  self : Self,
  authority : NativeLocalPolicyAuthority,
) -> Result[NativeLocalRunPolicyBinding, NativeLocalAdoptionIssue] {
  if self.retained_operator_settings() is Some(_) {
    return self.bind_adopted_sdk_run_policy_in_original_read(
      https_authority=Some(authority),
    )
  }
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    let roles = @host.client_local_product_sdk_settings()
    host
    .bind_run_policy_profile_with_capture(
      self.crypto,
      authority.principal,
      authority.connection,
      roles.profile,
      roles.sdk_read,
      roles.compute,
      roles.retention,
      roles.store,
      ReadRunPolicy,
      capture=Some(self),
      reads=Some(operations.reads),
      sdk_roles=Some(roles),
      https_authority=Some(authority),
    )
    .map_err(issue => Journal(issue))
  })
}

///|
fn NativeLocalHostConnection::bind_adopted_sdk_run_policy(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  reads : NativeClientJournalReadAccess,
  access : NativeRunPolicyAccess,
) -> Result[NativeLocalRunPolicyBinding, NativeClientRunJournalIssue] {
  let roles = @host.client_local_product_sdk_settings()
  let (principal, connection) = @host.client_local_product_default_control()
  let expected_files = roles.file_names(
    include_file_read=self.session.settings.files.any(file => {
      file.name == roles.file_read
    }),
  )
  guard self.session.canonical_journal is Some(_) &&
    self.session.settings.files.length() == expected_files.length() &&
    expected_files.all(name => {
      self.session.settings.files.any(file => file.name == name)
    }) else {
    return Err(CustodyLost)
  }
  self.bind_run_policy_profile_with_capture(
    capture.crypto,
    principal,
    connection,
    roles.profile,
    roles.sdk_read,
    roles.compute,
    roles.retention,
    roles.store,
    access,
    capture=Some(capture),
    reads=Some(reads),
    sdk_roles=Some(roles),
  )
}

///|
/// Reuse the existing lookup/first-issuance transaction with its actual
/// original Read/SQL exchange. Accepted lifetimes are never resampled.
pub fn NativeLocalJournalCapture::prepare_run_policy_in_original_read(
  self : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  observed_at : String,
  now : Double,
  replay_unstarted~ : Bool = false,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> Result[NativeLocalRunPolicyPreparation, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    if !physical_equal(host, binding.host) {
      return Err(CustodyLost)
    }
    // The same write may inspect its pending intent before a Run exists.
    // Reading an admitted Run and accepting work use their own checks.
    let current_submission = () => {
      binding.current_in_original_read(self, Some(request), true)
    }
    binding
    .prepare_submission_policy_with_operations(
      reference,
      preparation,
      request,
      observed_at,
      now,
      if binding.https_write is Some(_) {
        current_submission
      } else {
        () => binding.current_in_original_read(self, Some(request), false)
      },
      () => {
        binding.current_run_policy_authority(
          self,
          Some(request),
          PrepareRunPolicy,
        )
      },
      current_submission,
      operations~,
      replay_unstarted~,
      target_recovery~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
pub(all) enum NativeLocalCompiledRunPreparation {
  ObserveAcceptedRun
  RetentionUnavailable
  PrepareCompiledRun(@publication.PublicationContract, String, String)
}

///|
pub fn NativeLocalRunPolicyPreparation::compiled_run_preparation(
  self : Self,
) -> NativeLocalCompiledRunPreparation {
  match self {
    Accepted(_) => ObserveAcceptedRun
    Pending(retention, issued_at) =>
      if @publication.result_retention_interval_state(retention, issued_at)
        is Ok("available") &&
        @host.client_local_run_definition_until(issued_at) is Some(until) {
        PrepareCompiledRun(retention, issued_at, until)
      } else {
        RetentionUnavailable
      }
  }
}

///|
/// A previously admitted Run is observed under its original retention.
/// A target recovery recompiles under the same accepted policy and endpoints.
/// It cannot cause a first issuance or extend the result lifetime.
pub fn NativeLocalJournalCapture::prepare_local_compiled_run_in_original_read(
  self : Self,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  observed_at : String,
  now : Double,
  target_recovery~ : NativeLocalTargetReadRecovery? = None,
) -> Result[NativeLocalCompiledRunPreparation, NativeLocalAdoptionIssue] {
  self
  .prepare_run_policy_in_original_read(
    binding,
    reference,
    preparation,
    request,
    observed_at,
    now,
    target_recovery~,
  )
  .map(candidate => {
    match (target_recovery, candidate) {
      (Some(_), Accepted(saved)) => {
        let retention = @host.client_local_run_policy_original_retention(
          saved.original,
        )
        let issued_at = @host.client_local_run_policy_original_issued_at(
          saved.original,
        )
        if @publication.result_retention_interval_state(retention, observed_at)
          is Ok("available") {
          NativeLocalRunPolicyPreparation::Pending(retention, issued_at).compiled_run_preparation()
        } else {
          RetentionUnavailable
        }
      }
      (Some(_), _) => RetentionUnavailable
      _ => candidate.compiled_run_preparation()
    }
  })
}

///|
/// Accept only the original checked Program and exact issued Policy packet.
/// Routing does not issue authority, dispatch work or replace an unknown Run.
fn NativeLocalJournalCapture::accept_policy_run_in_original_read(
  self : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  original : @host.ClientLocalRunPolicyOriginal,
  now : Double,
  managed~ : @local.ClientInstalledManagedRun? = None,
  infer_materials~ : @host.ClientLocalNodeInferFirstWriteMaterials? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
  captured_task_materials~ : @host.ClientLocalNodeCapturedTaskFirstWriteMaterials? = None,
) -> Result[NativeClientSubmittedIntentRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    if !physical_equal(host, binding.host) {
      return Err(CustodyLost)
    }
    binding
    .accept_submitted_run_with_operations(
      reference,
      preparation,
      request,
      compiled,
      definition,
      original,
      now,
      () => binding.current_in_original_read(self, Some(request), true),
      operations~,
      managed~,
      infer_materials~,
      source_delegation~,
      captured_task_materials~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
pub(all) enum NativeLocalCompiledRunAcceptance {
  AcceptedCompiledRun(NativeClientSubmittedIntentRecord)
  ObserveWinningRun
}

///|
/// A racing accept may only observe the saved Policy for the same request.
/// No other failure permits a fresh candidate or another execution.
pub fn NativeLocalJournalCapture::accept_local_compiled_run_in_original_read(
  self : Self,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  retention : @publication.PublicationContract,
  issued_at : String,
  now : () -> Double,
  managed~ : @local.ClientInstalledManagedRun? = None,
  infer_materials~ : @host.ClientLocalNodeInferFirstWriteMaterials? = None,
  source_delegation~ : @host.ClientSourceDelegationOriginal? = None,
  project_source_selection~ : String? = None,
  captured_task_materials~ : @host.ClientLocalNodeCapturedTaskFirstWriteMaterials? = None,
) -> Result[NativeLocalCompiledRunAcceptance, NativeLocalAdoptionIssue] {
  let original = match
    binding.issued_policy_original(
      reference,
      request,
      definition,
      retention,
      issued_at,
      project_source_selection~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match
    self.accept_policy_run_in_original_read(
      binding,
      reference,
      preparation,
      request,
      compiled,
      definition,
      original,
      now(),
      managed~,
      infer_materials~,
      source_delegation~,
      captured_task_materials~,
    ) {
    Ok(accepted) => Ok(AcceptedCompiledRun(accepted))
    Err(Journal(ForeignRun | ChangedIntent)) =>
      self
      .lookup_run_policy_in_original_read(binding, reference, request, now())
      .map(_ => ObserveWinningRun)
    Err(issue) => Err(issue)
  }
}

///|
/// Restore only the saved original Policy packet under current read authority.
/// Missing custody never becomes a fresh issuance candidate.
pub fn NativeLocalJournalCapture::lookup_run_policy_in_original_read(
  self : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeLocalAdoptionIssue] {
  self.lookup_run_policy_in_original_read_for_sink(
    binding,
    reference,
    request,
    now,
    None,
  )
}

///|
fn NativeLocalJournalCapture::lookup_run_policy_in_original_read_for_sink(
  self : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  sink : NativeLocalReadSink?,
  https_authority~ : NativeLocalPolicyAuthority? = None,
  retained_result_reference~ : Bool = false,
  describe~ : Bool = false,
) -> Result[@host.ClientLocalRunPolicyOriginal, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    if !physical_equal(host, binding.host) {
      return Err(CustodyLost)
    }
    binding
    .lookup_submitted_run_policy_with_operations(
      reference,
      request,
      now,
      () => {
        match https_authority {
          Some(authority) =>
            authority.belongs_to_original_read(self) &&
            @host.client_request_authority_scope_cid(request) == binding.scope &&
            self.check_current_in_original_read() is Ok(_)
          None => binding.current_in_original_read(self, Some(request), false)
        }
      },
      operations~,
      stdout_restore=if sink is Some(Stdout) { Some(self) } else { None },
      require_published_result=sink is Some(_) && !describe,
      retained_result_reference~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Bind the permitted Effect graph, original Source inventory and each
/// Model's selected sequence before lending the Host result policy.
fn NativeLocalEffectCompilation::registered_model_result_policy(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Result[
  @publication.CapturedEffectDependencyBody?,
  NativeClientSubmittedEffectMaterialsIssue,
] {
  let compilation = self.allowed.compilation
  let prepared = self.materials.prepared
  let graph = @strategy.checked_effect_computation_graph(
    @host.prepared_client_effect_computation_graph(prepared),
  )
  let source_free = native_effect_uses_host_result_policy(prepared)
  guard physical_equal(compilation.owner, prepared) &&
    physical_equal(self.materials.compilation, compilation) else {
    return Err(ForeignPreparation)
  }
  match
    @local.prepared_installed_effect_source_occurrences(
      plan,
      prepared,
      self.request,
    ) {
    Ok(None) if source_free && self._retained_sources.is_empty() => ()
    Ok(Some(_)) if !source_free => ()
    Ok(None) if !source_free &&
      @strategy_view.graph_keyed_source_plan_input(graph) is Some(_) => ()
    _ => return Err(ForeignPreparation)
  }
  guard @host.prepared_client_effect_infer_count(prepared) ==
    Some(self._retained_models.length()) else {
    return Err(ForeignPreparation)
  }
  if self._retained_models.is_empty() {
    return Ok(None)
  }
  guard self.model_compiled is Some(compiled) &&
    @host.client_compiled_run_matches_effect(compiled, prepared, compilation) &&
    @host.client_effect_compilation_infer_originals(compilation)
    is Some(originals) &&
    originals.length() == self._retained_models.length() else {
    return Err(ForeignPreparation)
  }
  for index, (model, _) in originals {
    if !physical_equal(self._retained_models[index].graph, model) ||
      @local.prepared_installed_effect_model_sequence(plan, model) is Err(_) {
      return Err(ForeignPreparation)
    }
  }
  if !source_free {
    return Ok(None)
  }
  guard native_effect_values_policy_inputs(self.allowed, graph) &&
    @host.client_compiled_run_source_free_result_policy_body(compiled)
    is Some(policy) else {
    return Err(ForeignPreparation)
  }
  Ok(Some(policy))
}

///|
/// Accept the retained Effect compilation under the selected finite Policy.
pub fn NativeLocalEffectCompilation::accept_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  retention : @publication.PublicationContract,
  issued_at : String,
  now : Double,
  project_source_selection~ : String?,
  plan~ : @local.ClientInstalledEffectManagedPlan,
) -> Result[
  Result[
    NativeClientSubmittedIntentRecord,
    NativeClientSubmittedEffectMaterialsIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  guard self.issued is Some(issued) else { return Err(Journal(CustodyLost)) }
  let model_result_policy = match self.registered_model_result_policy(plan) {
    Ok(value) => value
    Err(issue) => return Ok(Err(issue))
  }
  journal.accept_issued_effect_policy_run_in_original_read(
    binding,
    reference,
    preparation,
    self.request,
    self.allowed,
    self.definition,
    issued,
    retention,
    issued_at,
    now,
    project_source_selection~,
    source_free=native_effect_uses_host_result_policy(self.materials.prepared),
    model_result_policy~,
  )
}

///|
/// Bind the already selected finite Policy to the SAME first Effect originals.
/// This uses the existing acceptance transaction and preserves its inner
/// material result separately from the captured Read's return/current result.
fn NativeLocalJournalCapture::accept_issued_effect_policy_run_in_original_read(
  self : NativeLocalJournalCapture,
  binding : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
  preparation : NativeClientSubmittedPreparation,
  request : @host.ClientRequestIdentity,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  issued : @host.ClientEffectIssuedNormalizationMaterials,
  retention : @publication.PublicationContract,
  issued_at : String,
  now : Double,
  project_source_selection~ : String?,
  source_free~ : Bool = false,
  model_result_policy~ : @publication.CapturedEffectDependencyBody? = None,
) -> Result[
  Result[
    NativeClientSubmittedIntentRecord,
    NativeClientSubmittedEffectMaterialsIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  let original = match
    binding.issued_policy_original(
      reference,
      request,
      definition,
      retention,
      issued_at,
      project_source_selection~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  self.accept_submitted_effect_material_with_policy_in_original_read(
    binding.principal,
    binding.connection,
    binding.scope,
    reference,
    preparation,
    request,
    allowed,
    definition,
    issued,
    now,
    local_policy=Some((binding, original)),
    source_free_run_file=if source_free {
      Some(binding.run_file.name)
    } else {
      None
    },
    model_result_policy~,
  )
}

///|
/// Borrow only the exact retention originals retained by this binding under
/// its original captured Read. No selected filename is guessed and no Policy,
/// Store custody or physical holding is created by this projection.
pub fn NativeLocalRunPolicyBinding::retention_dependency_bodies_in_original_read(
  self : NativeLocalRunPolicyBinding,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
) -> Result[
  Array[@publication.CapturedEffectDependencyBody],
  NativeLocalAdoptionIssue,
] {
  if !self.current_in_original_read(capture, Some(request), false) {
    return Err(CustodyLost)
  }
  @host.client_local_run_policy_retention_bodies(
    self.profile,
    self.retention_file.body,
  ).map_err(_ => CustodyLost)
}
