///|
/// The Node read profile retains its original authorization preimage order
/// and independent named-read clock. Store custody and latest Account
/// evaluation still come from this authorized public operation.
fn node_values_sdk_read_hash(wire : String) -> (String, String) {
  (wire, "sha256:" + @sha.hex(@utf8.encode(wire)))
}

///|
fn node_values_sdk_read_authorization_wire(
  attempt_id : String,
) -> Result[String, LocalSDKReadOriginalsIssue] {
  try {
    let writer = @encode.writer(16384, 8, 3)
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-local-read/0.1")
    @encode.key(writer, "attemptId")
    @encode.string_value(writer, attempt_id)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(Codec(CapacityExceeded))
    _ => Err(Codec(Encoding))
  }
}

///|
/// The physical scope has reobserved the authorized Run and Publisher.
fn observe_node_values_sdk_read_materials(
  saved : @host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  max_results : Int32,
  captured_retention : String?,
) -> Result[
  (@host.ClientRequestIdentity, @publication.ObservedResultReadMaterials),
  LocalSDKReadOriginalsIssue,
] {
  let (snapshot, policy, _) = saved.originals()
  guard @host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) &&
    saved.publication_binding() is Some(_) &&
    !result_name.is_empty() else {
    return Err(InvalidOriginal)
  }
  let materials = match
    owner.observed_result_read_materials(view, result_name, max_results) {
    Ok(value) => value
    Err(issue) => return Err(StoredChain(issue))
  }
  let index = match @publication.project_public_index_read(materials.index) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  let original_retention = @host.client_local_run_policy_original_retention(
    policy,
  )
  let same_retention = match captured_retention {
    Some(cid) =>
      @publication.publication_contract_identity(materials.retention) == cid
    None =>
      @publication.publication_contract_json(materials.retention) ==
      @publication.publication_contract_json(original_retention)
  }
  guard index.run_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    index.authority_scope_cid ==
    @host.client_request_authority_scope_cid(request) &&
    same_retention else {
    return Err(InvalidOriginal)
  }
  Ok((request, materials))
}

///|
fn node_values_sdk_read_ceiling() -> (String, String) {
  node_values_sdk_read_hash("{\"version\":\"actql-local-read-ceiling/0.1\"}")
}

///|
fn node_values_sdk_read_preimages(
  attempt_id : String,
) -> Result[
  ((String, String), (String, String), (String, String)),
  LocalSDKReadOriginalsIssue,
] {
  node_values_sdk_read_authorization_wire(attempt_id).map(wire => {
    (
      node_values_sdk_read_hash(wire),
      node_values_sdk_read_ceiling(),
      node_values_sdk_read_hash("{\"version\":\"actql-local-egress/0.1\"}"),
    )
  })
}
