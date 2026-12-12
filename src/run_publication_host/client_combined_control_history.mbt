///|
pub(all) enum ClientCombinedControlHistoryIssue {
  ForeignControlHistoryRun
}

///|
fn combined_control_text(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
/// Validate the reference against the authorized Saved Run. The combined
/// Journal has no original control operation receipt to return.
pub fn read_client_combined_control_history(
  definition : @publication.PublicationContract,
  authority_scope_cid : String,
  operation_wire : String,
  current : () -> Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  String,
  @publication.ControlHistoryReadIssue[ClientCombinedControlHistoryIssue],
] {
  let definition_cid = @publication.publication_contract_identity(definition)
  let observed = @publication.read_control_operation_history(
    operation_wire,
    current,
    expected => {
      guard @canonical.object_field(expected, "run_ref") is Some(expected_run) &&
        combined_control_text(expected_run, "namespaceId") ==
        @publication.run_definition_namespace(definition) &&
        combined_control_text(expected_run, "authorityScopeCid") ==
        Some(authority_scope_cid) &&
        combined_control_text(expected_run, "runDefinitionCid") ==
        Some(definition_cid) else {
        return Err(ForeignControlHistoryRun)
      }
      Ok(@publication.ControlOperationUnobserved)
    },
    max_bytes,
    max_nodes,
    max_depth,
  )
  guard current() else { return Err(@publication.ControlHistoryReadDenied) }
  observed
}
