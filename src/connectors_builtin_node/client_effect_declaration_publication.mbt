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
  guard declaration.catalog_cid == publication.catalog_cid() &&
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
  let mappings = match
    @http_effects.publish_installed_http_create_mappings(
      registration, profile, declaration,
    ) {
    Ok(mappings) => mappings
    Err(InvalidSpecification) =>
      return http_create_publication_failure(
        "RowSourceMappingInvalidSpecification",
      )
    Err(Mapping(issue)) =>
      return http_create_publication_failure(
        "RowSourceMapping" + client_row_mapping_issue_name(issue),
      )
    Err(NotWritable) =>
      return http_create_publication_failure("RowSourceMappingNotWritable")
  }
  publication.with_mappings(
    @http_effects.published_http_create_mappings(
      declaration.connector_id,
      mappings,
    ).stringify(),
  )
}
