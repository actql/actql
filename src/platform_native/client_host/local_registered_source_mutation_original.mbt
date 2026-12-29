///|
priv struct NativeRegisteredSourceMutationOriginal {
  effect : @decode.Cursor
  site : NativeLocalRegisteredEffectSite
  source : @local.InstalledHttpSourceAdoption
}

///|
fn read_linked_registered_effect_site(
  linked : NativeLocalLinkedEffectSource,
  source : @decode.Cursor,
  read_site : () -> Result[@decode.Cursor, NativeLocalAdoptionIssue],
) -> Result[(NativeLocalRegisteredEffectSite, String), NativeLocalAdoptionIssue] {
  guard @decode.lookup_original_field(source, "version")
    .bind(value => @decode.text(value).to_option())
    .bind(@http_sources.installed_http_source_registration)
    is Some(registered) &&
    registered.name == linked.registration else {
    return Err(CustodyLost)
  }
  read_site()
  .bind(site => {
    admit_local_registered_effect_site(
      registered,
      linked.connector_id,
      source,
      site,
    )
  })
  .bind(site => {
    guard site.site.secret is Environment(secret) &&
      secret == linked.original_site.credential_environment &&
      site.connection == linked.original_site.connection &&
      site.site.origin == linked.original_site.origin &&
      site.site.credential.issuer == linked.original_site.authority else {
      return Err(CustodyLost)
    }
    Ok((site, secret))
  })
}

///|
fn read_registered_source_mutation(
  documents : NativeRegisteredEffectDocumentsRead,
  linked : NativeLocalLinkedEffectSource,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredSourceMutationOriginal, NativeLocalAdoptionIssue] {
  let metadata = documents.files.2
  documents
  .profile_in_read(fund)
  .bind(effect => {
    documents
    .linked_profile_in_read(linked, fund)
    .bind(source => {
      read_linked_registered_effect_site(linked, source, () => {
        documents.site_in_read(fund)
      }).bind(binding => {
        let (site, _) = binding
        guard local_account_construction_cost(
            local_account_file_read_construction(
              metadata.body.length().to_int64(),
              true,
            ).retained,
          )
          is Some(bytes) &&
          fund(bytes, bytes) else {
          return Err(ConfigurationLimit)
        }
        documents
        .publication_in_read(fund)
        .bind(cursor => {
          let wire = @utf8.decode(metadata.body) catch {
            _ => return Err(Encoding)
          }
          Ok({
            effect,
            site,
            source: {
              profile: @local.installed_http_source_profile(source),
              origin: site.site.origin,
              site_fields: site.fields,
              files: Map([(linked.publication_path, { wire, cursor, })]),
              project_store_command: None,
              fund,
            },
          })
        })
      })
    })
  })
}

///|
fn registered_source_mutation_material(
  documents : NativeRegisteredEffectDocumentsRead,
  linked : NativeLocalLinkedEffectSource,
  registration : @http_effects.InstalledLinkedSourceMutation,
  environment : @environment.WireEnvironment,
  kind : String,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeRegisteredMutationOriginal?, NativeLocalAdoptionIssue] {
  let prefix = "connector://" + linked.connector_id + "/"
  if !target.has_prefix(prefix) {
    return Ok(None)
  }
  let resource = target.unsafe_substring(
    start=prefix.length(),
    end=target.length(),
  )
  let selection : @installed_effect.InstalledEffectMappingSelection = {
    resource,
    mapping_ref,
    mapping_cid,
  }
  registered_effect_original_mapping(
    environment,
    mapping_ref,
    mapping_cid,
    target,
    documents.files.0.body.length(),
    fund,
  ).bind(mapping => {
    read_registered_source_mutation(documents, linked, fund).bind(original => {
      let site = original.site.site
      guard effect_mutation_binding_units(mapping, selection, [
          linked.connector_id,
          linked.site_scope,
          original.site.connection,
          site.origin,
        ])
        is Some(binding_units) else {
        return Err(ConfigurationLimit)
      }
      (registration.delivery)(
        original.effect,
        linked.path,
        original.source,
        linked.read_resources.0,
        kind,
        selection,
      )
      .map_err(local_effect_declaration_issue)
      .bind(codec => {
        guard codec.site_scope == linked.site_scope else {
          return Err(CustodyLost)
        }
        Ok(
          Some({
            installation: documents.document,
            connector_id: linked.connector_id,
            selection,
            binding_units: binding_units.to_int64(),
            publication_cid: Some(documents.files.2.content_cid),
            command_permissions: None,
            codec,
            authentication: (registration.authentication)(),
            site: {
              origin: site.origin,
              connection: original.site.connection,
              credential: site.credential,
              certificate_authority_path: site.ca_path,
              credential_environment: Some(
                linked.original_site.credential_environment,
              ),
              credential_command: None,
            },
          }),
        )
      })
    })
  })
}
