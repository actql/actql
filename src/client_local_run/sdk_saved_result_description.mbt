///|
pub(all) enum LocalSavedResultDescriptionIssue {
  DescriptionUnavailable
  DescriptionInvalidClock
  DescriptionTooLarge
  DescriptionGrantDenied
}

///|
pub fn sdk_manifest_read_terms(
  principal : String,
  purpose : String,
  attempt_id : String,
  expires_at : String,
  maximum_bytes : Int64,
) -> Result[
  @publication.PublicationReadGrantTerms,
  LocalSavedResultDescriptionIssue,
] {
  let authorization = match
    node_values_sdk_read_authorization_wire(attempt_id) {
    Ok(wire) => node_values_sdk_read_hash(wire)
    Err(_) => return Err(DescriptionGrantDenied)
  }
  let ceiling = node_values_sdk_read_ceiling()
  Ok({
    principal_id: principal,
    purpose,
    data_ceiling_cid: ceiling.1,
    max_bytes: maximum_bytes,
    max_uses: 1,
    expires_at,
    authorization_context_cid: authorization.1,
  })
}

///|
/// Project the same committed metadata and issue its single-use Manifest
/// grant. The requesting Host supplies the terms of its current Read.
pub fn[Issue] prepare_local_saved_result_description(
  original : @host.ClientCommittedResultRead,
  format : String,
  observed_at : String,
  contract_limits : @publication.CommittedPublicationLimits,
  reply_limits : @publication.CommittedPublicationLimits,
  read_terms : (String) -> Result[@publication.PublicationReadGrantTerms, Issue],
  failure : (LocalSavedResultDescriptionIssue) -> Issue,
) -> Result[(String, @publication.PublicationContract), Issue] {
  let selected = original.selected.selected()
  guard selected.metadata_retained_at(observed_at) else {
    return Err(failure(DescriptionUnavailable))
  }
  guard @host.select_client_local_node_read_clock(observed_at) is Some(clock) else {
    return Err(failure(DescriptionInvalidClock))
  }
  let (_, expires_at) = clock.selection()
  let terms = match read_terms(expires_at) {
    Ok(terms) => terms
    Err(issue) => return Err(issue)
  }
  let (wire, bytes) = match
    selected.describe_reply(
      original.request,
      format,
      contract_limits,
      reply_limits,
    ) {
    Ok(reply) => reply
    Err(@publication.DeliveryIssuanceEncoding) =>
      return Err(failure(DescriptionTooLarge))
    Err(_) => return Err(failure(DescriptionUnavailable))
  }
  match selected.issue_manifest_grant(terms, contract_limits) {
    Ok(grant) if @publication.manifest_read_grant_allows_bytes(
        grant,
        bytes.to_int64(),
      ) => Ok((wire, grant))
    _ => Err(failure(DescriptionGrantDenied))
  }
}
