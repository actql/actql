///|
#export_name("githubCommentBindingCids")
pub fn github_comment_binding_cids(
  context_cid : String,
  origin : String,
  repository_node_id : String,
  repository_id : Double,
  owner : String,
  repo : String,
  site_key : String,
  site_generation : Double,
  namespace_id : String,
  environment : String,
  credential_authority_id : String,
  credential_key_id : String,
) -> FixedArray[String] {
  match
    @catalog.comment_binding_cids({
      context_cid,
      origin,
      repository_node_id,
      repository_id: repository_id.to_int64(),
      owner,
      repo,
      site_key,
      site_generation: site_generation.to_int64(),
      namespace_id,
      environment,
      credential_authority_id,
      credential_key_id,
    }) {
    Some((binding, boundary)) => [binding, boundary]
    None => []
  }
}
