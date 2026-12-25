///|
priv struct PublicationTarget {
  api_origin : String
  owner : String
  repo : String
  connector_id : String
}

///|
priv suberror PublicationFailure {
  RepositoryUnavailable
  RepositoryUnverified
  BindingChanged
  InvalidPublicationText
  PublicationEncodingFailure(@encode.EncodeFailure)
}

///|
let publication_version = @catalog.installed_repository_publication_version

///|
#export_name("installedHttpSourcePublicationDefinition")
pub fn installed_http_source_publication_definition() -> String {
  let headers : Array[Json] = @catalog.request_headers().map(pair => {
    [Json(pair.0), Json(pair.1)]
  })
  let definition : Json = {
    "siteVersion": "actql-installed-github-site/0.1",
    "siteFields": ["owner", "repo"],
    "invalidSiteCode": "InvalidInstalledGitHubSite",
    "invalidBindingCode": "InvalidGitHubRepository",
    "subjectVersion": "actql-github-publication-read/0.1",
    "operation": @github.graphql_read_operation,
    "path": @github.graphql_read_target,
    "method": "POST",
    "resource": "issues",
    "useSuffix": "-repository",
    "headers": Json::array(headers),
    "maxRequestBytes": Json(16384),
    "maxResponseBytes": Json(1000000),
    "views": @catalog.installed_read_view_document(),
  }
  definition.stringify()
}

///|
#export_name("installedHttpSourcePublicationRequest")
pub fn installed_http_source_publication_request(
  fields : FixedArray[String],
) -> String? {
  guard fields is [owner, repo] && @catalog.repository_access_valid(owner, repo) else {
    return None
  }
  Some(@catalog.repository_request(owner, repo))
}

///|
extern "js" fn publication_result(
  bytes : Bytes,
  document : PublicationOutput,
) -> PublicationOutput = "(bytes, document) => ({bytes, document})"

///|
extern "js" fn throw_publication(
  cause : @journal.HostError,
) -> PublicationOutput = "cause => { throw cause; }"

///|
#export_name("installedHttpSourcePublicationObserved")
pub fn installed_http_source_publication_observed(
  api_origin : String,
  fields : FixedArray[String],
  connector_id : String,
  catalog_cid : String,
  accepted : Bool,
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
) -> PublicationOutput {
  fn observe() -> PublicationOutput raise PublicationFailure {
    guard accepted && status == 200 && fields is [owner, repo] else {
      raise RepositoryUnavailable
    }
    let repository = match
      @catalog.project_installed_repository_discovery(
        body,
        max_bytes,
        owner + "/" + repo,
      ) {
      Ok(repository) => repository
      Err(RepositoryUnavailable) => raise RepositoryUnavailable
      Err(RepositoryUnverified) => raise RepositoryUnverified
      Err(BindingChanged) => raise BindingChanged
    }
    let target = { api_origin, owner, repo, connector_id, }
    publication_result(
      publication_bytes(target, catalog_cid, repository),
      published_repository(target, catalog_cid, repository),
    )
  }
  observe() catch {
    failure => throw_publication(publication_error_value(failure))
  }
}
