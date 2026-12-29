///|
pub(all) enum InstalledCreatePublicationIssue {
  InvalidSpecification
  Mapping(@rows.RowMappingIssue)
  NotWritable
}

///|
pub fn publish_installed_http_create_mappings(
  registration : String,
  profile : @decode.Cursor,
  declaration : @rows.RowDeclaration,
  site_version : String,
  site_fields : Array[String],
) -> Result[Array[@rows.RowMapping], InstalledCreatePublicationIssue] {
  guard declaration.connector_registration == registration &&
    installed_create_registration(registration) is Some(handler) &&
    handler.site_version == site_version &&
    handler.site_fields == site_fields else {
    return Err(InvalidSpecification)
  }
  (handler.publish_mappings)(profile, declaration)
  .map_err(issue => Mapping(issue))
  .bind(mappings => {
    for mapping in mappings {
      guard select_installed_http_effect_operation(
          registration,
          "create",
          mapping.resource,
        )
        is Some((_, Create(_))) else {
        return Err(NotWritable)
      }
    }
    Ok(mappings)
  })
}

///|
pub fn published_http_create_mappings(
  connector_id : String,
  mappings : Array[@rows.RowMapping],
) -> Json {
  Json::array(
    mappings.map(mapping => {
      "resource": Json(mapping.resource),
      "kind": Json("create"),
      "target": Json("connector://" + connector_id + "/" + mapping.resource),
      "mappingRef": Json(mapping.mapping_ref),
      "mappingCid": Json(mapping.mapping_cid),
    }),
  )
}
