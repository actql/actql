///|
fn publication_text(value : String) -> String raise PublicationFailure {
  match @canonical_value.normalize_nfc(value) {
    Ok(normalized) => normalized
    Err(_) => raise InvalidPublicationText
  }
}

///|
fn publication_bytes(
  target : PublicationTarget,
  catalog_cid : String,
  repository : @catalog.GraphqlRepository,
) -> Bytes raise PublicationFailure {
  // The old Host canonicalJson used NFC for durable text. The Catalog has
  // already limited owner and repo to ASCII, which is already NFC.
  let api_origin = publication_text(target.api_origin)
  let catalog_cid = publication_text(catalog_cid)
  let connector_id = publication_text(target.connector_id)
  let node_id = publication_text(repository.node_id)
  encode_publication(
    target.owner,
    target.repo,
    api_origin,
    catalog_cid,
    connector_id,
    repository.database_id,
    node_id,
  ) catch {
    failure => raise PublicationEncodingFailure(failure)
  }
}

///|
fn encode_publication(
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
  @encode.string_value(output, publication_version)
  @encode.end_object(output)
  @utf8.encode(@encode.finish(output))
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

///|
fn publication_member(object : @decode.ObjectView, key : String) -> String? {
  guard @decode.lookup(object, key) is Some(field) &&
    @decode.text(field) is Ok(value) else {
    return None
  }
  Some(value)
}

///|
fn decode_publication(
  wire : String,
  target : PublicationTarget,
) -> PublicationOutput raise PublicationFailure {
  let max_nodes = 1024
  let max_depth = 32
  let node = match
    @source.parse_json(wire, {
      max_input_bytes: publication_limit,
      max_nodes,
      max_depth,
    }) {
    Ok(node) => node
    Err(issue) =>
      raise MissingPublication(
        publication_syntax_error(@debug.to_string(issue)),
      )
  }
  guard @decode.admit(node, {
      max_nodes,
      max_depth,
      max_string_bytes: publication_limit,
      max_total_string_bytes: publication_limit,
    })
    is Ok(root) &&
    @decode.open_object(root) is Ok(object) else {
    raise InvalidPublication
  }
  if publication_member(object, "version") != Some(publication_version) ||
    publication_member(object, "connectorId") != Some(target.connector_id) {
    raise InvalidPublication
  }
  if publication_member(object, "apiOrigin") != Some(target.api_origin) ||
    publication_member(object, "owner") != Some(target.owner) ||
    publication_member(object, "repo") != Some(target.repo) {
    raise BindingChanged
  }
  guard publication_member(object, "catalogCid") is Some(catalog_cid) &&
    @decode.lookup(object, "repository") is Some(repository) &&
    @decode.open_object(repository) is Ok(repository) &&
    @decode.lookup(repository, "id") is Some(id) &&
    @decode.safe_integer(id) is Ok(id) &&
    id > 0L &&
    publication_member(repository, "node_id") is Some(node_id) else {
    raise InvalidPublication
  }
  published_repository_result(
    publication_version,
    target.api_origin,
    target.owner,
    target.repo,
    id.to_double(),
    node_id,
    catalog_cid,
    target.connector_id,
  )
}
