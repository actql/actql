///|
pub fn admit_hubspot_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = match read_hubspot_source_profile(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let originals = match
    load_hubspot_source_original(profile, adoption, adoption.origin) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let routes = match prepare_hubspot_read_routes(adoption.profile, originals) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match
    hubspot_row_declaration(
      profile,
      routes.views,
      adoption.fund,
      adopted=adoption.profile.adopted_relation_catalog(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let catalogs : Map[String, @catalog.PropertyCatalog] = Map([])
  for original in originals {
    catalogs[original.resource] = original.catalog
  }
  @local.admit_installed_prepared_http_list(
    adoption,
    {
      catalog: AdoptedDeclaration(declaration),
      authentication: @http.rest_bearer_auth(),
      operations: routes.operations,
      quota_refusal: None,
      max_page_size: None,
    },
    selection => {
      guard selection.target_resource() is Some(resource) &&
        catalogs.get(resource) is Some(catalog) &&
        routes.segments.get(resource) is Some(segment) &&
        selection.columns() is Some(columns) else {
        return Err(InvalidResponse)
      }
      installed_hubspot_read_preparation(profile, catalog, columns, segment)
    },
    metadata_limit_fields=hubspot_metadata_limit_fields,
  )
}

///|
fn hubspot_row_declaration(
  profile : HubSpotInstalledProfile,
  views : Array[@rows.RowRelationViewSpec],
  fund : (Int64, Int64) -> Bool,
  adopted~ : @rows.AdoptedRelationCatalogRead? = None,
) -> Result[@rows.RowDeclaration, @local.InstalledHttpSourceInstallationIssue] {
  if adopted.bind(original => {
      original.generate(profile.connector_id, "hubspot", "hubspot/0.1", views)
    })
    is Some(declaration) {
    return declaration.map_err(issue => {
      match issue {
        Physical(ExecutionLimit) =>
          @local.InstalledHttpSourceInstallationIssue::Limits
        _ => @local.InstalledHttpSourceInstallationIssue::Profile
      }
    })
  }
  @rows.generate_funded_relation_row_declaration(
    profile.connector_id,
    "hubspot",
    "hubspot/0.1",
    views,
    units => {
      guard @execution.preparation_representation_cost(units) is Some(bytes) &&
        fund(bytes, bytes) else {
        return Err(@local.InstalledHttpSourceInstallationIssue::Limits)
      }
      Ok(())
    },
    _ => @local.InstalledHttpSourceInstallationIssue::Profile,
  )
}
