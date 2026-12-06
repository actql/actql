///|
/// The same live validated preparation and admitted schema rows as the
/// existing commit. This plan can offer rows but cannot make them visible.
struct CommittedPublicationPlan {
  original : PublicationCommitStoreRows
  head : CommittedPublicationHead
  limits : CommittedPublicationLimits
}

///|
pub(all) enum CommittedPublicationRow {
  ResultRecord(String, Bytes)
  PublicationHead(String, Bytes)
}

///|
/// The selected projection is bound to a checked publication plan. The Host
/// separately binds its original Read and physical Store before egress.
struct CommittedResultSelection {
  record : CommittedResultRecord
  schema : String
}

///|
pub fn PublicationCommitStoreRows::prepare_committed_publication(
  self : PublicationCommitStoreRows,
  request : PublicationRequestContext,
  context_cid : String,
  limits : CommittedPublicationLimits,
) -> Result[CommittedPublicationPlan, CommittedPublicationIssue] {
  let inputs = match self.preparation.read_view_inputs(self.view) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationValidation(issue))
  }
  let index = inputs.index_entry
  let chain = inputs.computation
  guard valid_contract_cid(context_cid) &&
    request.publication_request_cid == inputs.request.identity &&
    request.run_definition_cid == chain.run_definition.identity &&
    contract_string(index, "namespace_id") is Some(namespace_id) &&
    contract_string(index, "authority_scope_cid") is Some(authority_scope_cid) &&
    contract_string(index, "committed_at") is Some(committed_at) &&
    request.namespace_id == namespace_id &&
    request.authority_scope_cid == authority_scope_cid else {
    return Err(CommittedPublicationOriginal)
  }
  guard inputs.retentions.get(0) is Some(retention) &&
    committed_metadata(retention) is Some(metadata) else {
    return Err(CommittedPublicationRetention)
  }
  let head = CommittedPublicationHead::{
    root: {
      namespace_id,
      authority_scope_cid,
      run_definition_cid: chain.run_definition.identity,
      index_cid: index.identity,
      invocation_cid: chain.invocation.identity,
      manifest_cid: chain.manifest.identity,
    },
    receipt_cid: chain.receipt.identity,
    capture_cid: chain.captured_run.identity,
    request_cid: inputs.request.identity,
    attempt_cid: inputs.attempt.identity,
    committed_at,
    result_count: inputs.bindings.length(),
    metadata,
    context_cid,
  }
  Ok({ original: self, head, limits, })
}

///|
fn prepare_committed_result_record(
  head : CommittedPublicationHead,
  definition : PublicationContract,
  artifact : PublicationContract,
  binding : PublicationContract,
  retention : PublicationContract,
) -> Result[CommittedResultRecord, CommittedPublicationIssue] {
  guard contract_string(definition, "result_name") is Some(result_name) &&
    contract_string(definition, "program_definition_cid")
    is Some(program_definition_cid) &&
    committed_result_artifact(artifact.value) is Some(art) else {
    return Err(CommittedPublicationOriginal)
  }
  let completeness = match contract_string(artifact, "actual_completeness") {
    Some("complete") => CompleteResult
    Some("partial") => PartialResult
    _ => return Err(CommittedPublicationOriginal)
  }
  let result = match
    project_committed_result_binding(
      head.root.run_definition_cid,
      head.root.invocation_cid,
      result_name,
      art,
      binding,
    ) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationDelivery(issue))
  }
  if committed_metadata(retention) != Some(head.metadata) {
    return Err(CommittedPublicationRetention)
  }
  Ok({
    root: head.root,
    result,
    program_definition_cid,
    completeness,
    retention,
    context_cid: head.context_cid,
  })
}

///|
/// Derive each private record from the live plan. The existing contract and
/// schema rows precede these rows, and the head stays the last offer.
pub fn CommittedPublicationPlan::visit(
  self : CommittedPublicationPlan,
  consume : (CommittedPublicationRow) -> Result[Unit, CommittedPublicationIssue],
) -> Result[Unit, CommittedPublicationIssue] {
  let original = self.original
  let inputs = match original.preparation.read_view_inputs(original.view) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationValidation(issue))
  }
  let chain = inputs.computation
  let definitions = Map::from_array(
    chain.definitions.map(contract => (contract.identity, contract)),
  )
  let artifacts : Map[String, PublicationContract] = Map([])
  for artifact in chain.artifacts {
    guard contract_string(artifact, "result_definition_cid") is Some(key) else {
      return Err(CommittedPublicationOriginal)
    }
    artifacts[key] = artifact
  }
  let retentions = Map::from_array(
    inputs.retentions.map(contract => (contract.identity, contract)),
  )
  for binding in inputs.bindings {
    guard contract_string(binding, "result_definition_cid") is Some(id) &&
      definitions.get(id) is Some(definition) &&
      artifacts.get(id) is Some(artifact) &&
      contract_string(binding, "effective_retention_policy_cid")
      is Some(retention_id) &&
      retentions.get(retention_id) is Some(retention) else {
      return Err(CommittedPublicationOriginal)
    }
    let record = match
      prepare_committed_result_record(
        self.head,
        definition,
        artifact,
        binding,
        retention,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let offered = committed_result_record_key(
      self.head.root.index_cid,
      record.result.result_name,
      self.limits,
    ).bind(key => {
      record.encode(self.limits).bind(body => consume(ResultRecord(key, body)))
    })
    if offered is Err(issue) {
      return Err(issue)
    }
  }
  if original.preparation.read_view_inputs(original.view) is Err(issue) {
    return Err(CommittedPublicationValidation(issue))
  }
  let root = self.head.root
  let key = match
    publication_index_scope_storage_key(
      root.namespace_id,
      root.authority_scope_cid,
      root.run_definition_cid,
      self.limits.wire_bytes,
      self.limits.nodes,
      self.limits.depth,
    ) {
    Ok(key) => key
    Err(_) => return Err(CommittedPublicationBounds)
  }
  self.head
  .encode(self.limits)
  .bind(body => consume(PublicationHead(key, body)))
}

///|
/// Match the exact stored projection to the already checked publication.
/// This is the comparison used by cold admission, before a Store publishes
/// its nominal admission fact. The borrowed schema is already in the plan.
pub fn CommittedPublicationPlan::confirm_selected(
  self : CommittedPublicationPlan,
  request : PublicationRequestContext,
  context_cid : String,
  exact_result_name : String,
  head : Bytes,
  record : Bytes,
  schema : Bytes,
) -> Result[CommittedResultSelection, CommittedPublicationIssue] {
  let original = self.original
  let inputs = match original.preparation.read_view_inputs(original.view) {
    Ok(value) => value
    Err(issue) => return Err(CommittedPublicationValidation(issue))
  }
  let root = self.head.root
  if self.head.context_cid != context_cid ||
    self.head.request_cid != request.publication_request_cid ||
    root.namespace_id != request.namespace_id ||
    root.authority_scope_cid != request.authority_scope_cid ||
    root.run_definition_cid != request.run_definition_cid ||
    self.head.encode(self.limits) != Ok(head) {
    return Err(CommittedPublicationOriginal)
  }
  let chain = inputs.computation
  guard chain.definitions
    .iter()
    .find_first(contract => {
      contract_string(contract, "result_name") == Some(exact_result_name)
    })
    is Some(definition) &&
    chain.artifacts
    .iter()
    .find_first(contract => {
      contract_string(contract, "result_definition_cid") ==
      Some(definition.identity)
    })
    is Some(artifact) &&
    inputs.bindings
    .iter()
    .find_first(contract => {
      contract_string(contract, "result_definition_cid") ==
      Some(definition.identity)
    })
    is Some(binding) &&
    contract_string(binding, "effective_retention_policy_cid")
    is Some(retention_cid) &&
    observed_result_read_original(inputs.retentions, retention_cid)
    is Some(retention) else {
    return Err(CommittedPublicationOriginal)
  }
  let selected = match
    prepare_committed_result_record(
      self.head,
      definition,
      artifact,
      binding,
      retention,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if selected.encode(self.limits) != Ok(record) {
    return Err(CommittedPublicationOriginal)
  }
  let expected_schema = selected.result.result_schema_cid
  if !original.schemas.any(row => row.0 == expected_schema && row.1 == schema) {
    return Err(
      CommittedPublicationDelivery(
        DeliveryIssuanceReferenceMismatch("binding.result_schema"),
      ),
    )
  }
  let schema = @utf8.decode(schema) catch {
    _ => return Err(CommittedPublicationWire)
  }
  Ok({ record: selected, schema, })
}

///|
pub fn CommittedResultSelection::issue_manifest_grant(
  self : CommittedResultSelection,
  terms : PublicationReadGrantTerms,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  issue_manifest_grant_to(self.record.root.delivery_grant_root(), terms, limits)
}

///|
pub fn CommittedResultSelection::issue_result_grant(
  self : CommittedResultSelection,
  formats : FixedArray[String],
  terms : PublicationReadGrantTerms,
  egress_admission_cid : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  if formats.length() == 0 || terms.max_bytes < 0 || terms.max_uses < 1 {
    return Err(DeliveryIssuanceInvalidLimit)
  }
  let result = self.record.result
  issue_result_grant_to(
    self.record.root.delivery_grant_root(),
    [{ name: result.result_name, artifact_cid: result.result_artifact_cid, }],
    formats.iter().collect(),
    terms,
    egress_admission_cid,
    limits,
  )
}

///|
pub fn CommittedResultSelection::issue_attempt(
  self : CommittedResultSelection,
  grant : PublicationContract,
  format : String,
  attempt_id : String,
  requested_at : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  let result = self.record.result
  issue_delivery_attempt_to(
    self.record.root.delivery_grant_root(),
    grant,
    result.result_name,
    Some(result.result_artifact_cid),
    format,
    attempt_id,
    requested_at,
    limits,
  )
}

///|
pub fn CommittedResultSelection::issue_attempt_in_scope(
  self : Self,
  grant : PublicationContract,
  scope : DeliveryAttemptLookupScope,
  format : String,
  observed_at : String,
  limits : CommittedPublicationLimits,
) -> Result[PublicationContract, DeliveryIssuanceIssue] {
  let root = self.record.root
  if (root.namespace_id, root.authority_scope_cid, root.run_definition_cid) !=
    (scope.namespace_id, scope.authority_scope_cid, scope.run_definition_cid) ||
    self.record.result.result_name != scope.result_name ||
    contract_string(grant, "principal_id") != Some(scope.principal_id) ||
    contract_string(grant, "purpose") != Some(scope.purpose) {
    return Err(DeliveryIssuanceReferenceMismatch("delivery_scope"))
  }
  self.issue_attempt(grant, format, scope.attempt_id, observed_at, limits)
}

///|
/// Transfer the selected sealed-generation references and their bounds together.
pub fn CommittedResultSelection::material(self : Self) -> CommittedResultRead {
  self.record.result
}
