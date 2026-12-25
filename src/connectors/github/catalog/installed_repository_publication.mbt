///|
pub let installed_site_version : String = "actql-installed-github-site/0.1"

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

///|
pub(all) enum InstalledRepositoryDiscoveryIssue {
  RepositoryUnavailable
  RepositoryUnverified
  BindingChanged
}

///|
/// Decode the accepted discovery body for the requested repository.
pub fn project_installed_repository_discovery(
  body : Bytes,
  max_bytes : Int32,
  name : String,
) -> Result[GraphqlRepository, InstalledRepositoryDiscoveryIssue] {
  match
    project_repository_response(body, {
      max_bytes,
      max_nodes: 20000,
      max_depth: 32,
      max_rows: 1,
    }) {
    Ok(repository) if repository.name_with_owner == name => Ok(repository)
    Ok(_) => Err(BindingChanged)
    Err(RepositoryUnavailable) => Err(RepositoryUnavailable)
    Err(_) => Err(RepositoryUnverified)
  }
}

///|
pub(all) suberror InstalledRepositoryPublicationEncodingIssue {
  InvalidText
  Encoding(@encode.EncodeFailure)
}

///|
fn normalize_installed_repository_text(
  value : String,
) -> String raise InstalledRepositoryPublicationEncodingIssue {
  match @text.normalize_nfc(value) {
    Ok(normalized) => normalized
    Err(_) => raise InvalidText
  }
}

///|
/// The durable publication format retains its canonical field order and NFC
/// spelling. The provider response itself retains its original spelling.
pub fn installed_repository_publication_bytes(
  api_origin : String,
  owner : String,
  repo : String,
  connector_id : String,
  catalog_cid : String,
  repository : GraphqlRepository,
) -> Bytes raise InstalledRepositoryPublicationEncodingIssue {
  let api_origin = normalize_installed_repository_text(api_origin)
  let catalog_cid = normalize_installed_repository_text(catalog_cid)
  let connector_id = normalize_installed_repository_text(connector_id)
  let node_id = normalize_installed_repository_text(repository.node_id)
  encode_installed_repository_publication(
    owner,
    repo,
    api_origin,
    catalog_cid,
    connector_id,
    repository.database_id,
    node_id,
  ) catch {
    failure => raise Encoding(failure)
  }
}

///|
fn encode_installed_repository_publication(
  owner : String,
  repo : String,
  api_origin : String,
  catalog_cid : String,
  connector_id : String,
  database_id : Int64,
  node_id : String,
) -> Bytes raise @encode.EncodeFailure {
  let output = @encode.writer(2147483647, 10, 2)
  @encode.begin_ordered_object(output)
  @encode.ordered_key(output, "apiOrigin")
  @encode.string_value(output, api_origin)
  @encode.ordered_key(output, "catalogCid")
  @encode.string_value(output, catalog_cid)
  @encode.ordered_key(output, "connectorId")
  @encode.string_value(output, connector_id)
  @encode.ordered_key(output, "owner")
  @encode.string_value(output, owner)
  @encode.ordered_key(output, "repo")
  @encode.string_value(output, repo)
  @encode.ordered_key(output, "repository")
  @encode.begin_ordered_object(output)
  @encode.ordered_key(output, "id")
  @encode.number_value(output, database_id.to_double())
  @encode.ordered_key(output, "node_id")
  @encode.string_value(output, node_id)
  @encode.end_object(output)
  @encode.ordered_key(output, "version")
  @encode.string_value(output, installed_repository_publication_version)
  @encode.end_object(output)
  @utf8.encode(@encode.finish(output))
}
