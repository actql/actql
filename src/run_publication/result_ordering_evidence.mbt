///|
/// Result-bound ordering proof accepted by publication. The concrete witness
/// remains a closed acquisition derivation contract; a bare CID cannot create
/// this value or satisfy a Result Artifact dependency.
struct ResultOrderingEvidence {
  derivation : PublicationContract
  ordering : PublicationContract
}

///|
#derive(Eq, Debug)
pub(all) enum ResultOrderingEvidenceIssue {
  WrongDefinition
  WrongDerivation
  WrongOrdering
  ProducerMismatch
  LogicalValueMismatch
  SchemaMismatch
  PolicyMismatch
  OrderingMismatch
  WitnessMismatch
  Encoding
}

///|
#derive(Eq, Debug)
pub(all) enum ResultArtifactEvidenceIssue {
  ArtifactWrongContract
  ArtifactDefinitionMismatch
  ArtifactLogicalValueMismatch
  ArtifactSchemaMismatch
  ArtifactOrderingMismatch
  ArtifactPolicyMismatch
  ArtifactRetentionMismatch
  ArtifactMissingDerivation
  ArtifactEncoding
}

///|
#derive(Eq, Debug)
pub(all) enum ResultEvidenceSetIssue {
  ResultEvidenceCount
  ResultEvidenceMissingDefinition
  ResultEvidenceMissingDerivation
  ResultEvidenceMissingOrdering
  ResultEvidenceMissingRetention
  ResultEvidenceDuplicate
  ResultEvidenceArtifact(ResultArtifactEvidenceIssue)
  ResultEvidenceOrdering(ResultOrderingEvidenceIssue)
}

///|
#derive(Eq, Debug)
pub(all) enum ResultArtifactIssuanceIssue {
  ArtifactIssuanceWrongContract
  ArtifactIssuancePolicyMismatch
  ArtifactIssuanceInvalidRows
  ArtifactIssuanceEncoding
  ArtifactIssuanceContract(PublicationContractIssue)
  ArtifactIssuanceEvidence(ResultArtifactEvidenceIssue)
}

///|
fn exact_occurrence_order(value : @json.CanonicalValue) -> Bool {
  guard object_fields(value) is Ok(fields) else { return false }
  guard field_value(fields, "terms") is Some(@json.Array(values)) else {
    return false
  }
  fields.length() == 2 &&
  optional_string(field_value(fields, "kind")) == Some("occurrence") &&
  @json.array_count(values) == 0
}

///|
fn exact_derivation_witness(value : @json.CanonicalValue, cid : String) -> Bool {
  guard value is @json.Array(values) else { return false }
  if @json.array_count(values) != 1 {
    return false
  }
  guard object_fields(@json.array_at(values, 0).unwrap()) is Ok(fields) else {
    return false
  }
  fields.length() == 2 &&
  optional_string(field_value(fields, "kind")) == Some("derivation") &&
  optional_string(field_value(fields, "cid")) == Some(cid)
}

///|
/// Admit the initial Result publication ordering profile. It deliberately
/// supports occurrence order only: the exact checked Result export establishes
/// the sequence, and a bound derivation witness proves where that sequence came
/// from. Key-order publication can be added without changing Artifact shape.
pub fn validate_result_occurrence_ordering_evidence(
  definition : PublicationContract,
  derivation : PublicationContract,
  ordering : PublicationContract,
  logical_value_cid : String,
  result_schema_cid : String,
  effective_data_policy_cid : String,
) -> Result[ResultOrderingEvidence, ResultOrderingEvidenceIssue] {
  if definition.name != "result_definition" {
    return Err(WrongDefinition)
  }
  validate_result_occurrence_ordering_for_producer(
    definition.identity,
    derivation,
    ordering,
    logical_value_cid,
    result_schema_cid,
    effective_data_policy_cid,
  )
}

///|
/// Check the acquisition witnesses against an exact local producer CID.
/// Resolving that CID to a checked local Definition remains the caller's
/// separate obligation.
pub fn validate_result_occurrence_ordering_for_producer(
  producer : String,
  derivation : PublicationContract,
  ordering : PublicationContract,
  logical_value_cid : String,
  result_schema_cid : String,
  effective_data_policy_cid : String,
) -> Result[ResultOrderingEvidence, ResultOrderingEvidenceIssue] {
  if !valid_cid(producer) {
    return Err(WrongDefinition)
  }
  if derivation.name != "derivation_evidence" {
    return Err(WrongDerivation)
  }
  if ordering.name != "ordering_evidence" {
    return Err(WrongOrdering)
  }
  if contract_string(derivation, "producer_contract_cid") != Some(producer) ||
    contract_string(ordering, "producer_contract_cid") != Some(producer) {
    return Err(ProducerMismatch)
  }
  if contract_string(derivation, "logical_value_cid") != Some(logical_value_cid) {
    return Err(LogicalValueMismatch)
  }
  if contract_string(derivation, "relation_schema_cid") !=
    Some(result_schema_cid) {
    return Err(SchemaMismatch)
  }
  if contract_string(derivation, "effective_data_policy_cid") !=
    Some(effective_data_policy_cid) {
    return Err(PolicyMismatch)
  }
  guard @json.object_field(derivation.value, "ordering")
    is Some(derivation_order) else {
    return Err(Encoding)
  }
  if !exact_occurrence_order(derivation_order) ||
    contract_string(ordering, "kind") != Some("occurrence") {
    return Err(OrderingMismatch)
  }
  guard @json.object_field(ordering.value, "terms")
    is Some(@json.Array(ordering_terms)) else {
    return Err(Encoding)
  }
  if @json.array_count(ordering_terms) != 0 {
    return Err(OrderingMismatch)
  }
  guard @json.object_field(ordering.value, "witness_evidence")
    is Some(witnesses) else {
    return Err(Encoding)
  }
  if !exact_derivation_witness(witnesses, derivation.identity) {
    return Err(WitnessMismatch)
  }
  Ok({ derivation, ordering, })
}

///|
/// Verify that already admitted ordering evidence belongs to this producer
/// and output. The same typed evidence may come from a different task.
pub fn result_ordering_evidence_matches_output(
  evidence : ResultOrderingEvidence,
  producer_cid : String,
  logical_value_cid : String,
  relation_schema_cid : String,
) -> Bool {
  contract_string(evidence.derivation, "producer_contract_cid") ==
  Some(producer_cid) &&
  contract_string(evidence.derivation, "logical_value_cid") ==
  Some(logical_value_cid) &&
  contract_string(evidence.derivation, "relation_schema_cid") ==
  Some(relation_schema_cid)
}

///|
pub fn result_ordering_evidence_cid(value : ResultOrderingEvidence) -> String {
  value.ordering.identity
}

///|
pub fn result_ordering_derivation_cid(value : ResultOrderingEvidence) -> String {
  value.derivation.identity
}

///|
pub fn result_ordering_evidence_contract(
  value : ResultOrderingEvidence,
) -> PublicationContract {
  value.ordering
}

///|
pub fn result_ordering_derivation_contract(
  value : ResultOrderingEvidence,
) -> PublicationContract {
  value.derivation
}

///|
/// Close the Result Artifact dependency edge before Manifest construction.
/// This check intentionally takes admitted opaque contracts rather than CID
/// strings so an adapter cannot substitute an unrelated ordering or policy.
pub fn validate_result_artifact_evidence(
  definition : PublicationContract,
  artifact : PublicationContract,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
) -> Result[Unit, ResultArtifactEvidenceIssue] {
  if definition.name != "result_definition" {
    return Err(ArtifactDefinitionMismatch)
  }
  validate_result_artifact_for_producer(
    definition.identity,
    artifact,
    evidence,
    retention,
  )
}

///|
/// Re-admit a local Result Artifact using its typed semantic Definition CID.
/// The checked Unit and exact local Definition are verified by the caller.
pub fn validate_local_result_artifact_evidence(
  definition_cid : String,
  artifact : PublicationContract,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
) -> Result[Unit, ResultArtifactEvidenceIssue] {
  validate_result_artifact_for_producer(
    definition_cid, artifact, evidence, retention,
  )
}

///|
fn validate_result_artifact_for_producer(
  producer_cid : String,
  artifact : PublicationContract,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
) -> Result[Unit, ResultArtifactEvidenceIssue] {
  let check = start_result_artifact_check(
    producer_cid, artifact, evidence, retention,
  )
  while true {
    match check.step() {
      Err(issue) => {
        check.cancel()
        return Err(issue)
      }
      Ok(true) => {
        check.cancel()
        return Ok(())
      }
      Ok(false) => ()
    }
  } nobreak {
    Ok(())
  }
}

///|
fn validate_result_artifact_fields(
  producer_cid : String,
  artifact : PublicationContract,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
) -> Result[Unit, ResultArtifactEvidenceIssue] {
  if artifact.name != "result_artifact" {
    return Err(ArtifactWrongContract)
  }
  if !valid_cid(producer_cid) {
    return Err(ArtifactDefinitionMismatch)
  }
  if retention.name != "result_retention_policy" {
    return Err(ArtifactRetentionMismatch)
  }
  if contract_string(artifact, "result_definition_cid") != Some(producer_cid) ||
    contract_string(evidence.derivation, "producer_contract_cid") !=
    Some(producer_cid) ||
    contract_string(evidence.ordering, "producer_contract_cid") !=
    Some(producer_cid) {
    return Err(ArtifactDefinitionMismatch)
  }
  if contract_string(artifact, "logical_result_cid") !=
    contract_string(evidence.derivation, "logical_value_cid") {
    return Err(ArtifactLogicalValueMismatch)
  }
  if contract_string(artifact, "result_schema_cid") !=
    contract_string(evidence.derivation, "relation_schema_cid") {
    return Err(ArtifactSchemaMismatch)
  }
  if contract_string(artifact, "ordering_evidence_cid") !=
    Some(evidence.ordering.identity) {
    return Err(ArtifactOrderingMismatch)
  }
  let policy = contract_string(evidence.derivation, "effective_data_policy_cid")
  if contract_string(artifact, "effective_data_policy_cid") != policy ||
    contract_string(retention, "effective_data_policy_cid") != policy {
    return Err(ArtifactPolicyMismatch)
  }
  if contract_string(artifact, "effective_retention_policy_cid") !=
    Some(retention.identity) {
    return Err(ArtifactRetentionMismatch)
  }
  Ok(())
}

///|
fn emit_complete_result_artifact_body(
  definition_cid : String,
  invocation_cid : String,
  logical_value_cid : String,
  result_schema_cid : String,
  ordering_evidence_cid : String,
  actual_row_count : Int64,
  effective_data_policy_cid : String,
  retention_cid : String,
  derivation_cid : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "actual_completeness")
  @encode.string_value(writer, "complete")
  @encode.key(writer, "actual_row_count")
  @encode.number_value(writer, actual_row_count.to_double())
  @encode.key(writer, "effective_data_policy_cid")
  @encode.string_value(writer, effective_data_policy_cid)
  @encode.key(writer, "effective_retention_policy_cid")
  @encode.string_value(writer, retention_cid)
  @encode.key(writer, "invocation_cid")
  @encode.string_value(writer, invocation_cid)
  @encode.key(writer, "logical_result_cid")
  @encode.string_value(writer, logical_value_cid)
  @encode.key(writer, "ordering_evidence_cid")
  @encode.string_value(writer, ordering_evidence_cid)
  @encode.key(writer, "provenance_evidence_cids")
  @encode.begin_array(writer)
  @encode.string_value(writer, derivation_cid)
  @encode.end_array(writer)
  @encode.key(writer, "result_definition_cid")
  @encode.string_value(writer, definition_cid)
  @encode.key(writer, "result_schema_cid")
  @encode.string_value(writer, result_schema_cid)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-result-artifact/0.1")
  @encode.end_object(writer)
}

///|
/// Issue one complete Run-bound Artifact from the already established export
/// evidence. Invocation and retention are admitted contracts rather than CID
/// strings, so the adapter cannot substitute a differently typed reference.
pub fn issue_complete_result_artifact(
  definition : PublicationContract,
  invocation : PublicationContract,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
  actual_row_count : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, ResultArtifactIssuanceIssue] {
  if definition.name != "result_definition" ||
    invocation.name != "run_invocation" ||
    retention.name != "result_retention_policy" {
    return Err(ArtifactIssuanceWrongContract)
  }
  issue_complete_artifact_for_producer(
    definition.identity,
    invocation.identity,
    evidence,
    retention,
    actual_row_count,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Issue the shared Artifact wire shape for a local semantic Result. Its two
/// identities must be resolved to checked local Definition and Invocation
/// owners before this value is accepted into a Stage inventory.
pub fn issue_complete_local_result_artifact(
  local_definition_cid : String,
  local_invocation_cid : String,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
  actual_row_count : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, ResultArtifactIssuanceIssue] {
  if !valid_cid(local_definition_cid) ||
    !valid_cid(local_invocation_cid) ||
    retention.name != "result_retention_policy" {
    return Err(ArtifactIssuanceWrongContract)
  }
  issue_complete_artifact_for_producer(
    local_definition_cid, local_invocation_cid, evidence, retention, actual_row_count,
    max_wire_bytes, max_nodes, max_depth,
  )
}

///|
fn issue_complete_artifact_for_producer(
  producer_cid : String,
  invocation_cid : String,
  evidence : ResultOrderingEvidence,
  retention : PublicationContract,
  actual_row_count : Int64,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, ResultArtifactIssuanceIssue] {
  if !valid_publication_wire_count(actual_row_count) {
    return Err(ArtifactIssuanceInvalidRows)
  }
  let logical = contract_string(evidence.derivation, "logical_value_cid").unwrap()
  let schema = contract_string(evidence.derivation, "relation_schema_cid").unwrap()
  let policy = contract_string(evidence.derivation, "effective_data_policy_cid").unwrap()
  if contract_string(retention, "effective_data_policy_cid") != Some(policy) {
    return Err(ArtifactIssuancePolicyMismatch)
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(ArtifactIssuanceEncoding)
  }
  emit_complete_result_artifact_body(
    producer_cid,
    invocation_cid,
    logical,
    schema,
    evidence.ordering.identity,
    actual_row_count,
    policy,
    retention.identity,
    evidence.derivation.identity,
    writer,
  ) catch {
    _ => return Err(ArtifactIssuanceEncoding)
  }
  let body = @encode.finish(writer) catch {
    _ => return Err(ArtifactIssuanceEncoding)
  }
  let artifact = match
    seal_publication_contract(
      "result_artifact", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ArtifactIssuanceContract(issue))
  }
  match
    validate_result_artifact_for_producer(
      producer_cid, artifact, evidence, retention,
    ) {
    Ok(_) => Ok(artifact)
    Err(issue) => Err(ArtifactIssuanceEvidence(issue))
  }
}

///|
fn ordering_derivation_cid(ordering : PublicationContract) -> String? {
  guard @json.object_field(ordering.value, "witness_evidence")
    is Some(@json.Array(values)) else {
    return None
  }
  if @json.array_count(values) != 1 {
    return None
  }
  guard object_fields(@json.array_at(values, 0).unwrap()) is Ok(fields) else {
    return None
  }
  if optional_string(field_value(fields, "kind")) != Some("derivation") {
    return None
  }
  optional_string(field_value(fields, "cid"))
}

///|
/// Resolve every Artifact dependency from the exact supplied evidence set.
/// Result-bound derivation and ordering contracts remain one-to-one with the
/// declared Result occurrence. A content-addressed retention contract may be
/// shared by several Results, but every supplied contract must be referenced
/// and duplicate evidence entries are rejected.
pub fn validate_result_evidence_set(
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  derivations : Array[PublicationContract],
  orderings : Array[PublicationContract],
  retentions : Array[PublicationContract],
) -> Result[Unit, ResultEvidenceSetIssue] {
  // This explicit blocking entry point drains the same inventory as the
  // budgeted commit owner, without adding a workspace limit to its API.
  let check = start_result_evidence_preparation(
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    None,
  )
  while true {
    match check.advance(256) {
      Err(CommitResultEvidence(issue)) => return Err(issue)
      Err(_) => abort("Unbounded Result evidence check violated its lifecycle")
      Ok((true, _)) => {
        check.cancel()
        return Ok(())
      }
      Ok((false, _)) => ()
    }
  } nobreak {
    Ok(())
  }
}
