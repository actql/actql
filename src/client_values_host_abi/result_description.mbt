///|
pub fn client_values_host_describe_committed_result(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  result_name : String,
  bindings : Array[@publication.PublicationContract],
  definition : @publication.PublicationContract,
  schema_wire : String,
  format : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> String? {
  match
    @publication.describe_committed_result(
      index, manifest, result_name, bindings, definition, schema_wire, format, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(wire) => Some(wire)
    Err(_) => None
  }
}

///|
#export_name("clientValuesHostResultMetadataRetentionState")
pub fn client_values_host_result_metadata_retention_state(
  retention : @publication.PublicationContract,
  observed_at : String,
) -> String? {
  match @publication.result_metadata_retention_state(retention, observed_at) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
#export_name("clientValuesHostIssueManifestReadGrant")
pub fn client_values_host_issue_manifest_read_grant(
  index : @publication.PublicationContract,
  manifest : @publication.PublicationContract,
  principal_id : String,
  purpose : String,
  data_ceiling_cid : String,
  max_bytes : Int32,
  max_uses : Int32,
  expires_at : String,
  authorization_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @publication.PublicationContract raise ClientValuesHostDeliveryIssue {
  match
    @publication.issue_manifest_read_grant(
      index, manifest, principal_id, purpose, data_ceiling_cid, max_bytes, max_uses,
      expires_at, authorization_context_cid, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => raise Rejected
  }
}

///|
#export_name("clientValuesHostManifestReadGrantValidAt")
pub fn client_values_host_manifest_read_grant_valid_at(
  grant : @publication.PublicationContract,
  at : String,
) -> Bool {
  @publication.manifest_read_grant_valid_at(grant, at)
}

///|
#export_name("clientValuesHostManifestReadGrantAllowsBytes")
pub fn client_values_host_manifest_read_grant_allows_bytes(
  grant : @publication.PublicationContract,
  bytes : Int32,
) -> Bool {
  @publication.manifest_read_grant_allows_bytes(grant, bytes)
}

///|
#export_name("clientValuesHostDescribeCommittedResult")
pub fn client_values_host_describe_committed_result__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : String,
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : Int32,
  js_arg_9 : Int32,
) -> String? {
  let js_boundary_export_result = client_values_host_describe_committed_result(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
  )
  js_boundary_export_result
}
