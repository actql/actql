///|
const ACCOUNT_OPERATION = "hubspot:account:details"

///|
const PROPERTIES_OPERATION = "hubspot:properties:read"

///|
const OBJECTS_OPERATION = "hubspot:objects:list"

///|
fn hubspot_objects_path(segment : String) -> String {
  "/crm/v3/objects/" + segment
}

///|
fn hubspot_read_headers() -> Array[(String, String)] {
  [("accept", "application/json")]
}

///|
priv struct HubSpotInstalledReadRoutes {
  views : Array[@rows.RowRelationViewSpec]
  operations : FixedArray[@local.InstalledHttpSourceOperation]
  segments : Map[String, String]
}

///|
fn hubspot_relation_views(
  originals : Array[HubSpotInstalledObject],
) -> Array[@rows.RowRelationViewSpec] {
  originals.map(original => {
    resource: original.resource,
    resource_kind: "object",
    schema_wire: original.schema_wire,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(original.schema_wire)),
    request_schema_wire: None,
    facts_wire: Some(@catalog.object_relation_facts_wire()),
    acquisition_wire: None,
  })
}

///|
fn prepare_hubspot_read_routes(
  profile : @local.InstalledHttpSourceProfile,
  originals : Array[HubSpotInstalledObject],
) -> Result[
  HubSpotInstalledReadRoutes,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let account_path = @catalog.account_details_http_read_path()
  let properties_paths = Map([])
  let objects_paths = Map([])
  let segments = Map([])
  for original in originals {
    let segment = match
      @local.installed_http_source_route_component(
        profile,
        original.catalog.object_type,
      ) {
      Ok(segment) => segment
      Err(issue) => return Err(issue)
    }
    segments[original.resource] = segment
    properties_paths[original.resource] = @catalog.object_properties_http_read_path(
      segment,
    )
    objects_paths[original.resource] = hubspot_objects_path(segment)
  }
  let operation = (name, route, metadata) => @local.InstalledHttpSourceOperation::{
    name,
    route,
    verb: Get,
    metadata,
    request_headers: hubspot_read_headers(),
    response_headers: [],
  }
  Ok({
    views: hubspot_relation_views(originals),
    operations: [
      operation(
        ACCOUNT_OPERATION,
        FixedPath(account_path, ExactPath),
        ConfiguredMetadataResource,
      ),
      operation(
        PROPERTIES_OPERATION,
        SelectedExactPath(properties_paths),
        ConfiguredMetadataResource,
      ),
      operation(
        OBJECTS_OPERATION,
        SelectedExactPath(objects_paths),
        NoMetadataAuthorization,
      ),
    ],
    segments,
  })
}
