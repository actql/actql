///|
pub(all) enum LocalSavedResultDescriptionIssue {
  DescriptionUnavailable
  DescriptionInvalidClock
  DescriptionTooLarge
  DescriptionGrantDenied
}

///|
/// Issue the ordinary metadata grant from the selected committed record. The
/// original Store retains the grant and use, independently of payload delivery.
pub fn prepare_local_saved_result_description(
  original : @host.ClientCommittedResultRead,
  principal : String,
  purpose : String,
  attempt_id : String,
  format : String,
  observed_at : String,
  maximum_bytes : Int64,
  contract_limits : @publication.CommittedPublicationLimits,
  reply_limits : @publication.CommittedPublicationLimits,
) -> Result[
  (String, @publication.PublicationContract),
  LocalSavedResultDescriptionIssue,
] {
  let selected = original.selected.selected()
  guard selected.metadata_retained_at(observed_at) else {
    return Err(DescriptionUnavailable)
  }
  guard @host.select_client_local_node_read_clock(observed_at) is Some(clock) else {
    return Err(DescriptionInvalidClock)
  }
  let (_, expires_at) = clock.selection()
  let context = node_values_sdk_read_hash(
      "{\"version\":\"actql-local-read/0.1\",\"attemptId\":" +
      @host.client_manifest_attempt_json(attempt_id) +
      "}",
    ).1
  let ceiling = node_values_sdk_read_hash(
      "{\"version\":\"actql-local-read-ceiling/0.1\"}",
    ).1
  let grant = match
    selected.issue_manifest_grant(
      {
        principal_id: principal,
        purpose,
        data_ceiling_cid: ceiling,
        max_bytes: maximum_bytes,
        max_uses: 1,
        expires_at,
        authorization_context_cid: context,
      },
      contract_limits,
    ) {
    Ok(grant) => grant
    Err(_) => return Err(DescriptionGrantDenied)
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
      return Err(DescriptionTooLarge)
    Err(_) => return Err(DescriptionUnavailable)
  }
  if !@publication.manifest_read_grant_allows_bytes(grant, bytes.to_int64()) {
    return Err(DescriptionGrantDenied)
  }
  Ok((wire, grant))
}
