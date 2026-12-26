///|
#external
pub type InstalledHttpCreatePublication

///|
extern "js" fn InstalledHttpCreatePublication::catalog_cid(
  self : Self,
) -> String = "publication => publication.catalogCid"

///|
extern "js" fn InstalledHttpCreatePublication::with_mappings(
  self : Self,
  mappings : String,
) -> Self =
  #|(publication, mappings) => Object.freeze({...publication,
  #|  mappings: Object.freeze(JSON.parse(mappings).map(mapping => Object.freeze(mapping)))})

///|
extern "js" fn http_create_publication_failure(
  code : String,
) -> InstalledHttpCreatePublication = "code => {throw Object.assign(new Error(code), {code});}"

///|
/// The publication returns the same Catalog declaration used for the Site
/// request. The registered Create handler constructs Mappings against it.
#export_name("clientInstalledHttpCreatePublication")
pub fn client_installed_http_create_publication(
  registration : String,
  profile_wire : String,
  declaration : @client_row_source_host.RowDeclaration,
  publication : InstalledHttpCreatePublication,
) -> InstalledHttpCreatePublication {
  let extent = 1024 * 1024
  let nodes = 8192
  let depth = 32
  guard declaration.connector_registration == registration &&
    declaration.catalog_cid == publication.catalog_cid() &&
    @http_effects.installed_create_registration(registration) is Some(handler) &&
    @source.parse_json(profile_wire, {
      max_input_bytes: extent,
      max_nodes: nodes,
      max_depth: depth,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: nodes,
      max_depth: depth,
      max_string_bytes: extent,
      max_total_string_bytes: extent,
    })
    is Ok(profile) else {
    return http_create_publication_failure(
      "RowSourceMappingInvalidSpecification",
    )
  }
  let mappings = match (handler.publish_mappings)(profile, declaration) {
    Ok(mappings) => mappings
    Err(issue) =>
      return http_create_publication_failure(
        "RowSourceMapping" + client_row_mapping_issue_name(issue),
      )
  }
  let output : Array[Json] = []
  for mapping in mappings {
    let resource = mapping.resource
    guard @http_effects.select_installed_http_effect_operation(
        registration, "create", resource,
      )
      is Some((_, Create(_))) else {
      return http_create_publication_failure("RowSourceMappingNotWritable")
    }
    output.push(
      Json::object({
        "resource": Json(resource),
        "kind": Json("create"),
        "target": Json(
          "connector://" + declaration.connector_id + "/" + resource,
        ),
        "mappingRef": Json(mapping.mapping_ref),
        "mappingCid": Json(mapping.mapping_cid),
      }),
    )
  }
  publication.with_mappings(Json::array(output).stringify())
}
