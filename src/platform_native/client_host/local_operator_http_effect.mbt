///|
/// The exact nonsecret installation inputs for a current Operator Run. These
/// are configuration originals; the Effect's existing policy, claim and
/// dispatch Write still decide whether a request can be sent.
pub struct NativeLocalOperatorHttpEffectOriginal {
  run : NativeClientOriginalRunSelection
  profile : (Bytes, String)
  site : (Bytes, String)
  publication : (Bytes, String)
  issuer : String?
  missing_target_read : @installed_effect.InstalledHttpEffectMissingTarget?
  priv read_resources : (String, @connector_io.Request)?
  priv custody : NativeLocalOperatorHttpEffectCustody
}

///|
priv struct NativeOperatorEffectReadResources {
  target : (String, @connector_io.Request)?
  missing_target : @installed_effect.InstalledHttpEffectMissingTarget?
}

///|
let default_operator_effect_read_resources : NativeOperatorEffectReadResources = {
  target: None,
  missing_target: None,
}

///|
priv enum NativeOperatorEffectProfile {
  OperatorProfilePath(String?)
  AdoptedRegisteredProfile(
    NativeRegisteredEffectProfileSelection,
    NativeLocalSavedEffectApprovalOriginal,
    NativeRegisteredEffectHttpRow,
    Int32,
  )
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::selected_files(
  self : Self,
) -> ((Bytes, String), (Bytes, String), (Bytes, String)) {
  (self.profile, self.site, self.publication)
}

///|
pub fn NativeLocalOperatorHttpEffectOriginal::run(
  self : Self,
) -> NativeClientOriginalRunSelection {
  self.run
}

///|
fn local_operator_http_effect_file(
  installation_files : Array[String],
  source_path : String,
  path : String,
) -> String? {
  installation_files.iter().find_first(name => path == source_path + "/" + name)
}

///|
fn select_local_operator_http_effect_profile(
  effects : Array[NativeLocalHttpEffectFiles],
  installation_files : Array[String],
  source_path : String,
  profile_path : String?,
) -> NativeLocalHttpEffectFiles? {
  match profile_path {
    Some(path) =>
      local_operator_http_effect_file(installation_files, source_path, path).bind(name => {
          effects.iter().find_first(effect => effect.profile == name)
        },
      )
    None =>
      match effects {
        [effect] => Some(effect)
        _ => None
      }
  }
}

///|
fn local_operator_http_effect_cursor(
  body : Bytes,
  fund : (Int64, Int64) -> Bool,
  max_input_bytes~ : Int32 = 65536,
  max_nodes~ : Int32 = 8192,
  invalid_document~ : NativeLocalAdoptionIssue = ConfigurationLimit,
) -> Result[@decode.Cursor, NativeLocalAdoptionIssue] {
  let size = body.length().to_int64()
  let input = local_account_file_read_construction(size, false).execution
  guard local_account_construction_cost(input) is Some(bytes) && fund(0L, bytes) else {
    return Err(ConfigurationLimit)
  }
  try {
    let wire = @utf8.decode(body)
    Ok(
      native_local_operator_settings_cursor(
        Some(fund),
        wire,
        max_input_bytes~,
        max_nodes~,
      ),
    )
  } catch {
    NativeLocalOperatorSettingsIssue("LocalInputNotAdmitted") =>
      Err(invalid_document)
    NativeLocalOperatorSettingsIssue(_) => Err(ConfigurationLimit)
    _ => Err(Encoding)
  }
}

///|
fn select_local_operator_linked_effect_source(
  effect : NativeLocalHttpEffectFiles,
  settings : NativeLocalConfigurationSelection,
  source_path : String,
  account : Bytes,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[NativeLocalLinkedEffectSource?, NativeLocalAdoptionIssue] {
  let fund = (retained, execution) => {
    prepare({
      retained: {
        ..local_account_construction_zero,
        owned_wire_bytes: retained,
      },
      execution: {
        ..local_account_construction_zero,
        owned_wire_bytes: execution,
      },
    })
  }
  select_local_operator_http_effect_originals(
    effect, settings, source_path, account, fund,
  ).map(selection => selection.custody.linked_source())
}

///|
/// Resolve the requested profile and its references solely against the files
/// admitted by this Operator's current original Read. It is not a filesystem
/// lookup, a new manifest or a way to authorize a Run from configuration.
pub fn NativeLocalJournalCapture::read_adopted_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  profile_path? : String,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.read_selected_operator_http_effect_in_original_read(
    policy,
    run_id,
    OperatorProfilePath(profile_path),
  )
}

///|
fn NativeLocalJournalCapture::read_selected_operator_http_effect_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  run_id : String,
  selection : NativeOperatorEffectProfile,
) -> Result[NativeLocalOperatorHttpEffectOriginal, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, operations) => {
    guard self.retained_operator_settings() is Some((settings, _, _)) &&
      settings.effect_http_installation is Some(effects) &&
      settings.principal == policy.principal &&
      settings.connection == policy.connection &&
      policy.current_in_original_read(self, None, false) else {
      return Err(CustodyLost)
    }
    let effect = match selection {
      OperatorProfilePath(path) => {
        guard select_local_operator_http_effect_profile(
            effects,
            settings.installation_files,
            host.session.source_path,
            path,
          )
          is Some(value) else {
          return Err(CustodyLost)
        }
        value
      }
      AdoptedRegisteredProfile(profile, _, _, _) => {
        let documents = profile.documents
        guard physical_equal(
            documents.settings_original,
            host.session.settings.original,
          ) &&
          effects.any(effect => physical_equal(effect, documents.selected)) else {
          return Err(CustodyLost)
        }
        documents.selected
      }
    }
    guard local_http_effect_files_selected(settings.installation_files, effect) else {
      return Err(CustodyLost)
    }
    guard operations.reads.http_effect_original_funding() is Some(fund) else {
      return Err(ConfigurationLimit)
    }
    let originals = match
      select_local_operator_http_effect_originals(
        effect,
        host.session.settings,
        host.session.source_path,
        host.session.source_body,
        fund,
        issuer_subject=Some((settings.principal, settings.connection)),
        retained_linked=host.session.linked_effect_sources
          .iter()
          .find_first(linked => linked.matches(effect)),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let { profile, site, publication, custody, } = originals
    let reads = if selection
      is AdoptedRegisteredProfile(registered, approval, row, ordinal) {
      if registered.saved_mutation_row is Some(saved) {
        guard saved(ordinal) is Some(prepared) &&
          row.matches_prepared_mutation(prepared) else {
          return Err(CustodyLost)
        }
      }
      let checked = validate_registered_effect_profile(
        self,
        registered,
        approval.materials.prepared,
        row,
        originals,
        settings.principal,
        fund,
        operations.reads,
      )
      match checked {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    } else {
      default_operator_effect_read_resources
    }
    let run = match
      host.lookup_submitted_run_original_by_id_with_operations(
        self.crypto,
        settings.principal,
        settings.connection,
        run_id,
        operations~,
        capture=Some(self),
      ) {
      Ok(value) => value
      Err(Journal(issue)) => return Err(Journal(issue))
      Err(_) => return Err(CustodyLost)
    }
    guard policy.current_in_original_read(self, Some(run.request), false) else {
      return Err(CustodyLost)
    }
    Ok({
      run,
      profile: (profile.body, profile.content_cid),
      site: (site.body, site.content_cid),
      publication: (publication.body, publication.content_cid),
      issuer: effect.issuer,
      missing_target_read: reads.missing_target,
      read_resources: if selection
        is AdoptedRegisteredProfile(registered, _, row, _) &&
        registered.documents.registration == row.registration {
        reads.target
      } else {
        None
      },
      custody,
    })
  })
}

///|
fn NativeRegisteredEffectRecoveryMember::saved_target(
  self : Self,
  row : NativeRegisteredEffectHttpRow,
) -> @installed_effect.InstalledHttpEffectSavedTarget {
  {
    kind: self.kind,
    target: self.target,
    mapping_ref: self.mapping,
    mapping_cid: self.mapping_cid,
    resource: row.resource,
    operation: row.operation.operation,
    request_operation: row.request.operation,
    request_method: row.request.verb,
    request_body_empty: row.request.body.is_empty(),
  }
}

///|
fn registered_effect_original_mapping(
  environment : @environment.WireEnvironment,
  mapping_ref : String,
  mapping_cid : String,
  target : String,
  profile_units : Int32,
  fund : (Int64, Int64) -> Bool,
  command~ : Bool = false,
) -> Result[@decode.Cursor, NativeLocalAdoptionIssue] {
  let group : @environment.Section = if command {
    CommandContracts
  } else {
    MappingContracts
  }
  let count = @environment.member_count(environment, group)
  let working = operator_metadata_price(
    operator_metadata_units(
      8L * count.to_int64(),
      24L * count.to_int64(),
      0L,
      0L,
    ),
  ) catch {
    _ => return Err(ConfigurationLimit)
  }
  let text = local_account_file_read_construction(
      profile_units.to_int64(),
      false,
    ).execution
  guard local_account_construction_cost(text) is Some(bytes) &&
    fund(0L, working + bytes) else {
    return Err(ConfigurationLimit)
  }
  for index in 0..<count {
    guard @environment.member_at(environment, group, index) is Some(mapping) else {
      continue
    }
    let body = @environment.member_body(mapping)
    guard @decode.open_object(body) is Ok(fields) else { continue }
    let matches = if command {
      epoch_text(fields, "contract_cid") == Some(mapping_cid) &&
      epoch_text(fields, "command_id") == Some(mapping_ref) &&
      @decode.lookup(fields, "target").bind(value => {
        @decode.lookup_original_field(value, "resource_kind").bind(kind => {
          @decode.text(kind).to_option()
        })
      }) ==
      Some(target)
    } else {
      epoch_text(fields, "mapping_contract_cid") == Some(mapping_cid) &&
      epoch_text(fields, "mapping_ref") == Some(mapping_ref) &&
      epoch_text(fields, "target_ref") == Some(target)
    }
    if matches {
      return Ok(body)
    }
  }
  Err(CustodyLost)
}

///|
fn validate_registered_effect_profile(
  capture : NativeLocalJournalCapture,
  registered : NativeRegisteredEffectProfileSelection,
  prepared : @host.PreparedClientEffectComputation,
  row : NativeRegisteredEffectHttpRow,
  original : NativeLocalOperatorHttpEffectSelection,
  principal : String,
  fund : (Int64, Int64) -> Bool,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeOperatorEffectReadResources, NativeLocalAdoptionIssue] {
  let registration = registered.documents.registration
  let saved_member = registered.saved_member
  guard row.registration == registration &&
    @http_effects.select_installed_http_effect_mapping(
      registration,
      saved_member.kind,
      saved_member.target,
    )
    is Some((_, operation)) else {
    return Err(CustodyLost)
  }
  let input : NativeRegisteredEffectTargetRead = {
    capture,
    registered,
    prepared,
    row,
    original,
    principal,
    fund,
    reads,
  }
  (native_registered_http_effect_contract(operation).verify_target)(input)
}

///|
/// Each adopted publication owns the Mapping of its selected member. The
/// complete set is prepared before dispatch, including members at other Sites.
fn NativeRegisteredEffectRecoveryMember::matches_publication_descriptor(
  self : Self,
  descriptor : (
    Int32,
    String,
    String,
    String,
    String,
    String,
    String?,
    String,
    String?,
  ),
) -> Bool {
  let (index, id, kind, target, reference, cid, result, _, _) = descriptor
  index == self.member_index &&
  id == self.effect_id &&
  kind == self.kind &&
  target == self.target &&
  reference == self.mapping &&
  cid == self.mapping_cid &&
  result is Some(_)
}

///|
priv struct NativeRegisteredCreateSite {
  origin : String
  connection : String
  credential : @credential.InstalledCredentialSite
  certificate_authority_path : String?
  credential_environment : String?
  credential_command : @local.InstalledHttpSourceCommandCredential?
}

///|
fn NativeRegisteredCreateSite::mutation_credential(
  self : Self,
) -> @credential_resource.NativeCredentialMaterial {
  match self.credential_environment {
    Some(name) => SecretFile(name)
    None => HostResolver
  }
}

///|
fn NativeRegisteredCreateSite::matches_registered_row(
  self : Self,
  row : NativeRegisteredEffectHttpRow,
) -> Bool {
  self.credential.issuer == row.authority &&
  self.connection == row.connection &&
  self.origin == row.operation.resource_origin
}

///|
fn registered_effect_profile_account_matches(
  profile : @decode.Cursor,
  expected : Bytes,
) -> Bool {
  @decode.lookup_original_field(profile, "accountConfigurationWire").bind(value => {
    @decode.text(value).to_option()
  })
  is Some(account) &&
  !account.is_empty() &&
  @utf8.encode(account) == expected
}

///|
fn select_native_registered_create_site(
  create : @http_effects.InstalledCreateRegistration,
  registration : String,
  profile : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[
  (NativeRegisteredCreateSite, Map[String, @decode.Cursor]),
  NativeLocalAdoptionIssue,
] {
  let admitted = match
    @local.admit_installed_http_source_site_with_fields(
      site,
      create.site_version,
      create.site_fields,
    ) {
    Ok(value) => value
    Err(issue) => return Err(HttpSourceConfiguration(issue))
  }
  guard admitted.secret is Environment(credential_environment) else {
    return Err(HttpSourceConfiguration(Site))
  }
  let fields = Map([])
  for name in create.site_fields {
    guard @decode.lookup_original_field(site, name) is Some(value) else {
      return Err(HttpSourceConfiguration(Site))
    }
    fields[name] = value
  }
  guard @decode.lookup_original_field(profile, "connectorId").bind(value => {
      @decode.text(value).to_option()
    })
    is Some(connector_id) &&
    !connector_id.is_empty() else {
    return Err(HttpSourceConfiguration(Profile))
  }
  guard adopted_http_source_connection_subject(
      create.connection,
      admitted,
      fields,
      connector_id,
      profile,
    )
    is Some(subject) else {
    return Err(HttpSourceConfiguration(Site))
  }
  Ok(
    (
      {
        origin: admitted.origin,
        connection: registration + ":" + subject,
        credential: admitted.credential,
        certificate_authority_path: admitted.ca_path,
        credential_environment: Some(credential_environment),
        credential_command: None,
      },
      fields,
    ),
  )
}

///|
priv struct NativeRegisteredCreateOriginal {
  installation : NativeLocalAdoptedHttpsEffectDocuments
  codec : @installed_effect.InstalledHttpEffectCreate
  site : NativeRegisteredCreateSite
  binding_cid : String
}

///|
/// Bind the provider recipe to the exact admitted Site and credential identity
/// so both preparation and recovery keep the original binding domain.
fn native_registered_site_binding_cid(
  provider : Map[String, Json],
  site : @credential.InstalledCredentialSite,
) -> String? {
  if provider.contains("siteGeneration") {
    return None
  }
  let site_fields = [
    ("siteKey", site.site_key),
    ("namespaceId", site.namespace_id),
    ("environment", site.environment),
    ("credentialAuthorityId", site.issuer),
    ("credentialKeyId", site.signing_key),
  ]
  let bound = Map(provider.to_array())
  bound["siteGeneration"] = Json::number(site.site_generation.to_double())
  for (name, value) in site_fields {
    guard !provider.contains(name) &&
      @canonical_value.normalize_nfc(value) is Ok(value) else {
      return None
    }
    bound[name] = Json(value)
  }
  @installed_effect.installed_http_effect_value_cid(Json::object(bound))
}

///|
/// Select the portable contract from the original Mapping in the checked
/// computation and the matching adopted documents.
fn NativeRegisteredEffectMappingRead::admit_static_row_original(
  self : Self,
  create : @http_effects.InstalledCreateRegistration,
) -> Result[NativeRegisteredCreateOriginal?, NativeLocalAdoptionIssue] {
  guard self.capture.managed_root_path_in_original_read()
    is Ok(Some(installation_root)) else {
    return Err(CustodyLost)
  }
  let { original, environment, target, mapping_ref, mapping_cid, fund, .. } = self
  let mapping = registered_effect_original_mapping(
    environment,
    mapping_ref,
    mapping_cid,
    target,
    original.files.0.body.length(),
    fund,
  )
  mapping.bind(mapping => {
    guard original.account_profile(self.host.session.source_body)
      is Some(profile) else {
      return Ok(None)
    }
    original
    .site_in_read(fund)
    .bind(site => {
      let (site, fields) = match
        select_native_registered_create_site(
          create,
          original.document.registration,
          profile,
          site,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      original
      .publication_in_read(fund)
      .bind(publication => {
        match
          (create.admit)({
            profile,
            site: { origin: site.origin, fields, },
            publication,
            installation_root,
            registration: original.document.registration,
            principal: original.document.principal,
            selected_target: target,
            mapping,
          }) {
          Some((binding, codec)) => {
            guard native_registered_site_binding_cid(binding, site.credential)
              is Some(binding_cid) else {
              return Err(CustodyLost)
            }
            let recipe = {
              ..codec.recipe,
              metadata_units: codec.recipe.metadata_units +
              site.connection.length().to_int64() +
              site.credential_environment
              .map(name => name.length().to_int64())
              .unwrap_or(0L) +
              site.credential.issuer.length().to_int64(),
            }
            Ok(
              Some({
                installation: original.document,
                codec: { ..codec, recipe, },
                binding_cid,
                site,
              }),
            )
          }
          None => Ok(None)
        }
      })
    })
  })
}

///|
pub struct NativeRegisteredCreatePlan {
  installation : NativeLocalAdoptedHttpsEffectDocuments
  codec : @installed_effect.InstalledHttpEffectCreate
  priv site : NativeRegisteredCreateSite
  demand : @local.ClientInstalledEffectOperationDemand
  mapping_cid : String
  priv binding_cid : String
  priv mapping_policy : @environment.MappingPermissionSelection
}

///|
fn prepare_registered_row_write(
  prepared : @host.PreparedClientEffectComputation,
  sizing : NativeSavedCreateTransportSizing,
  descriptor : NativeRegisteredEffectDescriptor,
  original : NativeRegisteredCreateOriginal,
) -> Result[NativeRegisteredCreatePlan, NativeLocalAdoptionIssue] {
  let { stage, id, mapping_cid, .. } = descriptor
  let { installation, codec, site, binding_cid, } = original
  let max_work = @host.client_standard_effect_computation_limits().effects.max_work
  let mapping_policy = match
    @host.client_effect_member_mapping_policy(prepared, stage, id, max_work) {
    Ok(policy) => policy
    Err(WorkLimit) => return Err(ConfigurationLimit)
    Err(_) => return Err(CustodyLost)
  }
  prepare_registered_create_operation_demand(
    prepared,
    stage,
    id,
    codec,
    native_checkpoint_limits(),
    sizing,
  )
  .map(demand => {
    installation,
    codec,
    site,
    demand,
    mapping_cid,
    binding_cid,
    mapping_policy,
  })
  .map_err(_ => ConfigurationLimit)
}
