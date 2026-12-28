///|
fn read_registered_saved_mutation_site(
  installation : NativeLocalAdoptedHttpsEffectDocuments,
  registration : @http_effects.InstalledSavedMutationRegistration,
  profile_file : NativeLocalSelectedFile,
  site_file : NativeLocalSelectedFile,
  account : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@decode.ObjectView, String, NativeLocalRegisteredEffectSite),
  NativeLocalAdoptionIssue,
] {
  local_operator_http_effect_cursor(profile_file.body, fund).bind(cursor => {
    guard @decode.closed_object_without(cursor, registration.profile_fields, [
        "version", "accountConfigurationWire", "siteProfilePath", "publicationPath",
      ])
      is Ok(profile) &&
      @decode.nonempty_text_field(profile, "connectorId") is Some(connector_id) &&
      registered_effect_profile_account_matches(cursor, account) &&
      @http_sources.installed_http_source_registration(
        registration.source_profile,
      )
      is Some(registered) &&
      registered.name == installation.registration else {
      return Err(CustodyLost)
    }
    local_operator_http_effect_cursor(site_file.body, fund)
    .bind(site => {
      admit_local_registered_effect_site(registered, connector_id, cursor, site)
    })
    .map(binding => (profile, connector_id, binding))
  })
}

///|
fn registered_saved_mutation_material(
  installation : NativeLocalAdoptedHttpsEffectDocuments,
  registration : @http_effects.InstalledSavedMutationRegistration,
  environment : @environment.WireEnvironment,
  profile_file : NativeLocalSelectedFile,
  site_file : NativeLocalSelectedFile,
  publication : NativeLocalSelectedFile,
  account : Bytes,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredMutationOriginal?, NativeLocalAdoptionIssue] {
  let (profile, connector_id, binding) = match
    read_registered_saved_mutation_site(
      installation, registration, profile_file, site_file, account, fund,
    ) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  let prefix = "connector://" + connector_id + "/"
  if !target.has_prefix(prefix) {
    return Ok(None)
  }
  let site = binding.site
  guard site.secret is Environment(credential_environment) else {
    return Err(CustodyLost)
  }
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource: target.unsafe_substring(
      start=prefix.length(),
      end=target.length(),
    ),
    mapping_ref,
    mapping_cid,
  }
  registered_effect_original_mapping(
    environment,
    mapping_ref,
    mapping_cid,
    target,
    profile_file.body.length(),
    fund,
  ).bind(mapping => {
    guard effect_mutation_binding_units(mapping, selection, [
        connector_id,
        installation.principal,
        binding.connection,
        site.origin,
      ])
      is Some(binding_units) &&
      binding_units <= 2147482623 &&
      @local.installed_effect_normalized_dependency_capacity(
        1024 + binding_units,
        24,
        4,
      )
      is Some(capacity) &&
      fund(capacity.retained_bytes, capacity.execution_bytes) &&
      @installed_effect.installed_http_effect_value_cid({
        "version": "actql-installed-effect-original/0.1",
        "registration": Json(installation.registration),
        "principal": Json(installation.principal),
        "connection": Json(binding.connection),
        "siteOriginalCid": Json(site_file.content_cid),
        "profileOriginalCid": Json(profile_file.content_cid),
      })
      is Some(installation_cid) else {
      return Err(ConfigurationLimit)
    }
    (registration.delivery)(
      profile,
      publication.body,
      installation_cid,
      target,
      selection,
      fund,
    )
    .map_err(local_effect_declaration_issue)
    .map(codec => {
      Some({
        installation,
        connector_id,
        binding_units: binding_units.to_int64(),
        publication_cid: Some(publication.content_cid),
        command_permissions: None,
        codec,
        authentication: @connector_io.rest_bearer_auth(),
        selection,
        site: {
          origin: site.origin,
          connection: binding.connection,
          credential: site.credential,
          certificate_authority_path: site.ca_path,
          credential_environment: Some(credential_environment),
          credential_command: None,
        },
      })
    })
  })
}
