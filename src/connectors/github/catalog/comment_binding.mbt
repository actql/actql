///|
pub(all) struct CommentSiteBinding {
  context_cid : String
  origin : String
  repository_node_id : String
  repository_id : Int64
  owner : String
  repo : String
  site_key : String
  site_generation : Int64
  namespace_id : String
  environment : String
  credential_authority_id : String
  credential_key_id : String
}

///|
/// The installed Effect binding and the narrower provider write boundary
/// use different domains. Both refer to the original published repository.
pub fn comment_binding_cids(binding : CommentSiteBinding) -> (String, String)? {
  let context = @text.normalize_nfc(binding.context_cid)
  let origin = @text.normalize_nfc(binding.origin)
  let repository_node = @text.normalize_nfc(binding.repository_node_id)
  let owner = @text.normalize_nfc(binding.owner)
  let repo = @text.normalize_nfc(binding.repo)
  let site_key = @text.normalize_nfc(binding.site_key)
  let namespace_id = @text.normalize_nfc(binding.namespace_id)
  let environment = @text.normalize_nfc(binding.environment)
  let authority = @text.normalize_nfc(binding.credential_authority_id)
  let key = @text.normalize_nfc(binding.credential_key_id)
  guard context is Ok(context) &&
    origin is Ok(origin) &&
    repository_node is Ok(repository_node) &&
    owner is Ok(owner) &&
    repo is Ok(repo) &&
    site_key is Ok(site_key) &&
    namespace_id is Ok(namespace_id) &&
    environment is Ok(environment) &&
    authority is Ok(authority) &&
    key is Ok(key) else {
    return None
  }
  let bound : Json = {
    "version": "actql-installed-github-effect-binding/0.1",
    "contextCid": Json(context),
    "apiOrigin": Json(origin),
    "repository": {
      "id": Json::number(binding.repository_id.to_double()),
      "node_id": Json(repository_node),
    },
    "owner": Json(owner),
    "repo": Json(repo),
    "siteKey": Json(site_key),
    "siteGeneration": Json::number(binding.site_generation.to_double()),
    "namespaceId": Json(namespace_id),
    "environment": Json(environment),
    "credentialAuthorityId": Json(authority),
    "credentialKeyId": Json(key),
  }
  try {
    let units = bound.stringify().length()
    let installed = @canonical.from_json(bound, 16, 2, units)
    let exact = @canonical.cid_value(installed, 3 * units, 32, 2)
    comment_boundary_cid(origin, repository_node, binding.repository_id).map(boundary => {
      (exact, boundary)
    })
  } catch {
    _ => None
  }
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
