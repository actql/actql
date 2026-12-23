///|
const ACCOUNT_OPERATION = "hubspot:account:details"

///|
const PROPERTIES_OPERATION = "hubspot:properties:read"

///|
const OBJECTS_OPERATION = "hubspot:objects:list"

///|
fn hubspot_read_headers() -> Array[(String, String)] {
  [("accept", "application/json")]
}

///|
pub struct HubSpotInstalledReadRoutes {
  views : Array[@rows.RowRelationViewSpec]
  operations : FixedArray[@local.InstalledHttpSourceOperation]
  transfer_bytes : Int64
  target_bytes : Int32
  columns : Int32
}

///|
pub fn prepare_hubspot_read_routes(
  profile : HubSpotInstalledProfile,
  origin : String,
  originals : Array[HubSpotInstalledObject],
) -> Result[
  HubSpotInstalledReadRoutes,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let mut object_units = 0
  let mut field_units = 0L
  let mut columns = 0
  for original in originals {
    object_units = Int32::max(
      object_units,
      original.catalog.object_type.length(),
    )
    field_units = Int64::max(field_units, original.field_units)
    columns = Int32::max(columns, original.columns)
  }
  guard @catalog.source_read_sequence_bounds(
      profile.max_requests,
      profile.metadata_limits.max_bytes,
      origin.length(),
      profile.portal_id.length(),
      object_units,
      field_units,
    )
    is Some((transfer_bytes, target_bytes)) else {
    return Err(Limits)
  }
  let specs : Array[@rows.RowRelationViewSpec] = originals.map(original => {
    resource: original.resource,
    resource_kind: "object",
    schema_wire: original.schema_wire,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(original.schema_wire)),
    request_schema_wire: None,
    facts_wire: Some(@catalog.object_relation_facts_wire()),
    acquisition_wire: None,
  })
  let account_path = @catalog.account_details_http_read_path()
  let properties_paths = Map([])
  let objects_paths = Map([])
  for original in originals {
    guard @http.encode_async_query_component(
        original.catalog.object_type,
        target_bytes,
      )
      is Some(segment) else {
      return Err(Profile)
    }
    properties_paths[original.resource] = @catalog.object_properties_http_read_path(
      segment,
    )
    objects_paths[original.resource] = @catalog.object_list_http_read_path(
      segment,
    )
  }
  let operation = (name, route, metadata_resource, max_responses) => @local.InstalledHttpSourceOperation::{
    name,
    route,
    metadata_resource,
    verb: Get,
    max_responses,
    retry: NoRetry,
    request_headers: hubspot_read_headers(),
    response_headers: [],
  }
  Ok({
    views: specs,
    operations: [
      operation(
        ACCOUNT_OPERATION,
        FixedPath(account_path, ExactPath),
        Some(profile.account_resource),
        1,
      ),
      operation(
        PROPERTIES_OPERATION,
        SelectedExactPath(properties_paths),
        Some(profile.properties_resource),
        2,
      ),
      operation(
        OBJECTS_OPERATION,
        SelectedExactPath(objects_paths),
        None,
        profile.max_pages,
      ),
    ],
    transfer_bytes: transfer_bytes.to_int64(),
    target_bytes,
    columns,
  })
}
