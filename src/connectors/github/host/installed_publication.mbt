///|
pub fn prepare_github_repository_publication(
  connector_id : String,
  origin : String,
  site : @decode.Cursor,
) -> Result[@local.InstalledHttpSourcePublication, String] {
  guard origin.has_prefix("https://") &&
    @decode.open_object(site) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "owner") is Some(owner) &&
    @decode.nonempty_text_field(fields, "repo") is Some(repo) &&
    @catalog.repository_access_valid(owner, repo) else {
    return Err("InvalidGitHubRepository")
  }
  let name = owner + "/" + repo
  let max_response_bytes = 1000000
  Ok({
    connection: "github:" + origin[8:].to_owned() + "/" + name,
    resource: "issues",
    revision: "github/0.1",
    views: @catalog.installed_read_view_document(),
    request: {
      operation: @github.graphql_read_operation,
      verb: Post,
      path: @github.graphql_read_target,
      headers: @catalog.request_headers(),
      response_headers: @github.acquisition_response_headers,
      body: @utf8.encode(@catalog.repository_request(owner, repo)),
      max_request_bytes: 16384,
      max_response_bytes,
    },
    observe: (catalog_cid, response) => {
      guard response.accepted && response.status == 200 else {
        return Err("GitHubRepositoryUnavailable")
      }
      match
        @catalog.project_installed_repository_discovery(
          response.body,
          max_response_bytes,
          name,
        ) {
        Ok(repository) =>
          try {
            let original = @catalog.installed_repository_publication_bytes(
              origin, owner, repo, connector_id, catalog_cid, repository,
            )
            let document : Json = {
              "version": @catalog.installed_repository_publication_version,
              "apiOrigin": origin,
              "owner": owner,
              "repo": repo,
              "connectorId": connector_id,
              "catalogCid": catalog_cid,
              "repository": {
                "id": Json::number(repository.database_id.to_double()),
                "node_id": repository.node_id,
              },
            }
            Ok({ original, document, })
          } catch {
            InvalidText => Err("InvalidCanonicalText")
            Encoding(_) => Err("GitHubPublicationEncodingFailure")
          }
        Err(RepositoryUnavailable) => Err("GitHubRepositoryUnavailable")
        Err(RepositoryUnverified) => Err("GitHubRepositoryUnverified")
        Err(BindingChanged) => Err("GitHubRepositoryBindingChanged")
      }
    },
  })
}
