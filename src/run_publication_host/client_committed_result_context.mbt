///|
/// The original accepted Run, Policy, adoption and read selection are bound
/// to this installed Publication Store. Current authorization is independent.
struct CommittedReadContext {
  store : ClientLocalPublicationStoreOriginal
  request : @publication.PublicationRequestContext
  identity : String
  effect_retention : (() -> Result[
    @publication.PublicationContract,
    @publication.CommittedPublicationIssue,
  ])?
}

///|
/// The selected projection passed the original Store and context checks.
/// The live Host still owns physical scope return and current authorization.
struct AdmittedCommittedResult {
  selected : @publication.CommittedResultSelection
}

///|
pub fn bind_client_committed_read_context(
  store : ClientLocalPublicationStoreOriginal,
  saved : ClientSavedRunOriginal,
  policy : ClientLocalRunPolicyOriginal,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  guard policy.run_definition_cid ==
    @publication.publication_contract_identity(saved.run.definition) &&
    saved.run.request == policy.request &&
    saved.evidence.policy == policy.body &&
    saved.run.publication_binding == Some(store.binding) else {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_context(
    store,
    saved.run.request,
    policy.run_definition_cid,
    @sha.hex(policy.body),
    request,
    limits,
  )
}

///|
pub fn ClientLocalSavedRunOriginal::committed_read_context(
  self : ClientLocalSavedRunOriginal,
  store : ClientLocalPublicationStoreOriginal,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  bind_client_committed_read_context(
    store,
    self.original,
    self.policy,
    request,
    limits,
  )
}

///|
/// Use the policy already accepted in the original first Run Write.
pub fn bind_client_committed_node_write_context(
  store : ClientLocalPublicationStoreOriginal,
  original : ClientLocalNodeValuesPublicationOriginal,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  if original.binding != store.binding {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_context(
    store,
    original.request,
    @publication.publication_contract_identity(original.definition),
    original.policy_digest,
    request,
    limits,
  )
}

///|
/// The original Run Write already admitted these saved operands. Keep the
/// same preimage as the read-side binding without decoding the policy again.
pub fn bind_client_committed_run_write_context(
  store : ClientLocalPublicationStoreOriginal,
  accepted : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  policy_wire : String,
  binding : String?,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  guard binding == Some(store.binding) &&
    !policy_wire.is_empty() &&
    @sha.text_hex(policy_wire) is Ok(digest) else {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_context(
    store,
    accepted,
    @publication.publication_contract_identity(definition),
    digest,
    request,
    limits,
  ).map(context => {
    ..context,
    effect_retention: Some(() => {
      client_saved_run_retention(
        @utf8.encode(policy_wire),
        accepted,
        definition,
      ).map_err(_ => CommittedPublicationRetention)
    }),
  })
}

///|
fn bind_client_committed_context(
  store : ClientLocalPublicationStoreOriginal,
  accepted : ClientRequestIdentity,
  run_definition_cid : String,
  policy_digest : String,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  guard @publication.project_publication_request_context(request)
    is Ok(original) &&
    original.namespace_id == store.namespace_id &&
    original.publication_target_cid == store.authority_cid &&
    original.run_definition_cid == run_definition_cid &&
    original.authority_scope_cid == client_request_authority_scope_cid(accepted) else {
    return Err(CommittedPublicationOriginal)
  }
  try {
    let writer = @encode.writer(limits.wire_bytes, limits.nodes, limits.depth)
    @encode.begin_array(writer)
    for
      value in [
        original.publication_request_cid,
        client_request_scope_cid(accepted),
        policy_digest,
        @sha.hex(store.installation.initialization),
        store.binding,
      ] {
      @encode.string_value(writer, value)
    }
    @encode.end_array(writer)
    let identity = "sha256:" + @sha.hex(@utf8.encode(@encode.finish(writer)))
    Ok({ store, request: original, identity, effect_retention: None, })
  } catch {
    _ => Err(CommittedPublicationBounds)
  }
}

///|
pub fn CommittedReadContext::prepare_publication(
  self : CommittedReadContext,
  rows : @publication.PublicationCommitStoreRows,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  @publication.CommittedPublicationPlan,
  @publication.CommittedPublicationIssue,
] {
  let effect_retention = if rows.effect_without_results() {
    guard self.effect_retention is Some(retention) else {
      return Err(CommittedPublicationRetention)
    }
    match retention() {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  rows.prepare_committed_publication(
    self.request,
    self.identity,
    limits,
    effect_retention~,
  )
}

///|
pub fn CommittedReadContext::publication_request(
  self : CommittedReadContext,
) -> @publication.PublicationRequestContext {
  self.request
}

///|
/// Verify the exact saved Run's retention before the Store retires a payload.
/// The saved write context carries the original policy; this path issues no read grant.
pub fn[E] CommittedReadContext::select_maintenance_result(
  self : Self,
  head : @publication.CommittedPublicationHead,
  name : String,
  body : Bytes,
  read : (String, String) -> Result[Bytes?, E],
  limits : @publication.CommittedPublicationLimits,
  invalid : (@publication.CommittedPublicationIssue) -> E,
) -> Result[@publication.CommittedResultSelection, E] {
  guard self.effect_retention is Some(retention) && retention() is Ok(original) else {
    return Err(invalid(CommittedPublicationRetention))
  }
  @publication.select_stored_committed_result(
    head,
    self.request,
    self.identity,
    name,
    body,
    read,
    _ => Ok(None),
    limits,
    invalid,
  ).bind(selected => {
    if selected.matches_retention(
        original,
        limits,
        data_policy_cid=selected.material().effective_data_policy_cid,
      ) {
      Ok(selected)
    } else {
      Err(invalid(CommittedPublicationRetention))
    }
  })
}

///|
pub fn AdmittedCommittedResult::selected(
  self : AdmittedCommittedResult,
) -> @publication.CommittedResultSelection {
  self.selected
}

///|
pub fn AdmittedCommittedResult::describe(
  self : AdmittedCommittedResult,
  format : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[String, @publication.DeliveryIssuanceIssue] {
  self.selected.describe(format, limits)
}

///|
pub fn AdmittedCommittedResult::issue_manifest_grant(
  self : AdmittedCommittedResult,
  terms : @publication.PublicationReadGrantTerms,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  @publication.PublicationContract,
  @publication.DeliveryIssuanceIssue,
] {
  self.selected.issue_manifest_grant(terms, limits)
}

///|
pub fn AdmittedCommittedResult::issue_result_grant(
  self : AdmittedCommittedResult,
  formats : FixedArray[String],
  terms : @publication.PublicationReadGrantTerms,
  egress_admission_cid : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  @publication.PublicationContract,
  @publication.DeliveryIssuanceIssue,
] {
  self.selected.issue_result_grant(formats, terms, egress_admission_cid, limits)
}

///|
pub fn AdmittedCommittedResult::issue_attempt(
  self : AdmittedCommittedResult,
  grant : @publication.PublicationContract,
  format : String,
  attempt_id : String,
  requested_at : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[
  @publication.PublicationContract,
  @publication.DeliveryIssuanceIssue,
] {
  self.selected.issue_attempt(grant, format, attempt_id, requested_at, limits)
}
