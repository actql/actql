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
  let routes = match
    prepare_hubspot_read_routes(profile, adoption.origin, originals) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match
    @rows.generate_funded_relation_row_declaration(
      profile.connector_id,
      "hubspot",
      "hubspot/0.1",
      routes.views,
      units => {
        if @execution.preparation_representation_cost(units) is Some(bytes) &&
          (adoption.fund)(bytes, bytes) {
          Ok(())
        } else {
          Err(@local.InstalledHttpSourceInstallationIssue::Limits)
        }
      },
      _ => @local.InstalledHttpSourceInstallationIssue::Profile,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let sizing = hubspot_reader_sizing(profile, routes)
  guard sizing.initial_capacity() is Some(capacity) else { return Err(Limits) }
  let catalogs : Map[String, @catalog.PropertyCatalog] = Map([])
  for original in originals {
    catalogs[original.resource] = original.catalog
  }
  Ok({
    connector_id: profile.connector_id,
    authentication: @http.rest_bearer_auth(),
    declaration,
    capacity,
    operations: routes.operations,
    codec: selection => {
      guard selection.target_resource().bind(resource => catalogs.get(resource))
        is Some(catalog) &&
        selection.columns() is Some(columns) else {
        return Err(InvalidResponse)
      }
      prepare_hubspot_source_read(
        profile,
        catalog,
        columns,
        routes.target_bytes,
      ).bind(read => read.codec(sizing))
    },
  })
}
