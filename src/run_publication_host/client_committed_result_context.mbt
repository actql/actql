///|
/// The original accepted Run, Policy, adoption and read selection are bound
/// to this installed Publication Store. Current authorization is independent.
struct CommittedReadContext {
  store : ClientLocalPublicationStoreOriginal
  request : @publication.PublicationRequestContext
  identity : String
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
  first : ClientLocalNodeValuesFirstWrite,
  request : @publication.PublicationContract,
  limits : @publication.CommittedPublicationLimits,
) -> Result[CommittedReadContext, @publication.CommittedPublicationIssue] {
  if first.publication.body != store.binding {
    return Err(CommittedPublicationOriginal)
  }
  bind_client_committed_context(
    store,
    first.original.request,
    @publication.publication_contract_identity(first.original.definition),
    @sha.hex_bytes(first.policy_digest),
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
  )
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
    Ok({ store, request: original, identity, })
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
  rows.prepare_committed_publication(self.request, self.identity, limits)
}

///|
pub fn[E] CommittedReadContext::admit_stored_publication(
  self : CommittedReadContext,
  preparation : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  limits : @publication.CommittedPublicationLimits,
  invalid : (@publication.CommittedPublicationIssue) -> E,
  read : (String, String, Int64) -> Result[Bytes?, E],
) -> Result[@publication.AdmittedCommittedPublication, E] {
  preparation.admit_stored_publication(
    view,
    self.request,
    self.identity,
    limits,
    invalid,
    read,
  )
}

///|
pub fn CommittedReadContext::admit_selected_result(
  self : CommittedReadContext,
  store : ClientLocalPublicationStoreOriginal,
  head : @publication.CommittedPublicationHead,
  exact_result_name : String,
  record : @publication.CommittedResultRecord,
  schema : Bytes?,
  limits : @publication.CommittedPublicationLimits,
) -> Result[AdmittedCommittedResult, @publication.CommittedPublicationIssue] {
  if !physical_equal(self.store, store) {
    return Err(CommittedPublicationOriginal)
  }
  head
  .select_result(
    self.request,
    self.identity,
    exact_result_name,
    record,
    schema,
    limits,
  )
  .map(selected => { selected, })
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
