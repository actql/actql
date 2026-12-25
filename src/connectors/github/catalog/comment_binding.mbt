///|
fn installed_comment_provider_binding(
  context : String,
  origin : String,
  node : String,
  repository : Int64,
  owner : String,
  repo : String,
) -> (Map[String, Json], String)? {
  guard @text.normalize_nfc(context) is Ok(context) &&
    @text.normalize_nfc(origin) is Ok(origin) &&
    @text.normalize_nfc(node) is Ok(node) &&
    @text.normalize_nfc(owner) is Ok(owner) &&
    @text.normalize_nfc(repo) is Ok(repo) &&
    comment_boundary_cid(origin, node, repository) is Some(boundary) else {
    return None
  }
  Some(
    (
      {
        "version": "actql-installed-github-effect-binding/0.1",
        "contextCid": Json(context),
        "apiOrigin": Json(origin),
        "repository": {
          "id": Json::number(repository.to_double()),
          "node_id": Json(node),
        },
        "owner": Json(owner),
        "repo": Json(repo),
      },
      boundary,
    ),
  )
}

///|
/// Use the same narrower write boundary when restoring a saved mutation.
fn comment_boundary_cid(
  origin : String,
  repository_node : String,
  repository_id : Int64,
) -> String? {
  let boundary : Json = {
    "version": "actql-github-comment-boundary/0.1",
    "api_origin": Json(origin),
    "repository_id": Json::number(repository_id.to_double()),
    "repository_node_id": Json(repository_node),
  }
  try {
    let units = boundary.stringify().length()
    let write = @canonical.from_json(boundary, 6, 1, units)
    Some(@canonical.cid_value(write, 3 * units, 12, 1))
  } catch {
    _ => None
  }
}
