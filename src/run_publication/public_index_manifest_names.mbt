///|
/// Names from this exact admitted index/manifest pair. This validates the
/// original Run and invocation references before using the existing bounded
/// manifest projection. It grants no read, egress, retention or Store custody.
pub fn public_index_manifest_result_names_json(
  index : PublicationContract,
  manifest : PublicationContract,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, DeliveryIssuanceIssue] {
  match validate_public_read_root(index, manifest) {
    Ok(_) =>
      manifest_result_names_json(manifest, max_wire_bytes, max_nodes, max_depth)
    Err(issue) => Err(issue)
  }
}

///|
/// Pure membership in the SAME checked index/manifest pair, not another
/// Result identity, authorization or payload read. No name vector is copied.
pub fn public_index_manifest_has_original_result(
  index : PublicationContract,
  manifest : PublicationContract,
  name : String,
) -> Result[Bool, DeliveryIssuanceIssue] {
  match validate_public_read_root(index, manifest) {
    Err(issue) => Err(issue)
    Ok(_) => Ok(manifest_result_artifact_cid(manifest, name) is Some(_))
  }
}
