///|
pub let installed_repository_publication_version : String = "actql-github-publication/0.1"

///|
pub(all) enum InstalledRepositoryPublicationIssue {
  InvalidPublication
  BindingChanged
}

///|
pub struct InstalledRepositoryPublication {
  database_id : Int64
  node_id : String
  catalog_cid : String
}

///|
pub fn installed_read_view_document() -> String {
  installed_comment_source_views
}

///|
fn installed_repository_text(
  object : @decode.ObjectView,
  key : String,
) -> String? {
  @decode.required(object, key).bind(@decode.text).to_option()
}

///|
/// Validate the published repository against the selected Site and connector.
/// This only consumes retained data and does not observe a repository.
pub fn read_installed_repository_publication(
  cursor : @decode.Cursor,
  api_origin : String,
  owner : String,
  repo : String,
  connector_id : String,
) -> Result[InstalledRepositoryPublication, InstalledRepositoryPublicationIssue] {
  guard @decode.open_object(cursor) is Ok(object) &&
    installed_repository_text(object, "version") ==
    Some(installed_repository_publication_version) &&
    installed_repository_text(object, "connectorId") == Some(connector_id) else {
    return Err(InvalidPublication)
  }
  if installed_repository_text(object, "apiOrigin") != Some(api_origin) ||
    installed_repository_text(object, "owner") != Some(owner) ||
    installed_repository_text(object, "repo") != Some(repo) {
    return Err(BindingChanged)
  }
  guard installed_repository_text(object, "catalogCid") is Some(catalog_cid) &&
    @decode.required(object, "repository").bind(@decode.open_object)
    is Ok(repository) &&
    @decode.required(repository, "id").bind(@decode.safe_integer)
    is Ok(database_id) &&
    database_id > 0L &&
    installed_repository_text(repository, "node_id") is Some(node_id) else {
    return Err(InvalidPublication)
  }
  Ok({ database_id, node_id, catalog_cid, })
}
