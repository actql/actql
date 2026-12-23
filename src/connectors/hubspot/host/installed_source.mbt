///|
const SITE_VERSION = "actql-installed-hubspot-site/0.1"

///|
fn read_hubspot_source_site(
  original : @decode.Cursor,
) -> Result[
  @local.InstalledHttpSourceSite,
  @local.InstalledHttpSourceInstallationIssue,
] {
  @local.admit_installed_http_source_site(original, SITE_VERSION)
}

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
  let site = match read_hubspot_source_site(adoption.site) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let originals = match
    load_hubspot_source_original(profile, adoption, site.origin) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let routes = match
    prepare_hubspot_read_routes(profile, site.origin, originals) {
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
  let original_input = @local.installed_row_input_policy(
    profile.max_rows,
    profile.page_limits.max_bytes,
    profile.page_limits.max_nodes,
    profile.page_limits.max_depth,
    profile.page_limits.max_rows,
  )
  let input_limits : @rows.RowInputLimits = {
    ..original_input,
    wire: {
      ..original_input.wire,
      max_columns: profile.page_limits.max_columns,
    },
  }
  let catalogs : Map[String, @catalog.PropertyCatalog] = Map([])
  for original in originals {
    catalogs[original.resource] = original.catalog
  }
  Ok({
    site: site.credential,
    origin: site.origin,
    ca_path: site.ca_path,
    public_key_path: site.public_key_path,
    secret: site.secret,
    authentication: @http.rest_bearer_auth(),
    connection: "hubspot:" + profile.connector_id,
    registration: "hubspot",
    revision: "hubspot/0.1",
    profile_site_path: profile.site_path,
    account_wire: profile.account_wire,
    declaration,
    capacity,
    input_limits,
    bounds: {
      page: input_limits.page,
      max_rows: profile.max_rows,
      max_pages: profile.max_pages,
      max_responses: profile.max_requests,
      transfer_bytes: routes.transfer_bytes,
      execution_bytes: profile.metadata_limits.max_bytes.to_int64(),
    },
    max_secret_bytes: profile.secret_bytes,
    // The existing CA file reader funds the observed file. Bound only by
    // the Bytes index range, independently of response and secret limits.
    max_ca_bytes: 2147483647,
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
