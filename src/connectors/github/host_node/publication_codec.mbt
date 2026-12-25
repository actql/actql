///|
fn publication_bytes(
  target : PublicationTarget,
  catalog_cid : String,
  repository : @catalog.GraphqlRepository,
) -> Bytes raise PublicationFailure {
  @catalog.installed_repository_publication_bytes(
    target.api_origin,
    target.owner,
    target.repo,
    target.connector_id,
    catalog_cid,
    repository,
  ) catch {
    InvalidText => raise InvalidPublicationText
    Encoding(failure) => raise PublicationEncodingFailure(failure)
  }
}

///|
extern "js" fn published_repository_result(
  version : String,
  api_origin : String,
  owner : String,
  repo : String,
  id : Double,
  node_id : String,
  catalog_cid : String,
  connector_id : String,
) -> PublicationOutput =
  #|(version, apiOrigin, owner, repo, id, node_id, catalogCid, connectorId) =>
  #|  Object.freeze({version, apiOrigin, owner, repo, repository: {id, node_id}, catalogCid, connectorId})

///|
fn published_repository(
  target : PublicationTarget,
  catalog_cid : String,
  repository : @catalog.GraphqlRepository,
) -> PublicationOutput {
  // The return value keeps the observed spelling; only durable bytes use NFC.
  published_repository_result(
    publication_version,
    target.api_origin,
    target.owner,
    target.repo,
    repository.database_id.to_double(),
    repository.node_id,
    catalog_cid,
    target.connector_id,
  )
}
