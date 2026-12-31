///|
/// Failures while issuing evidence for one exact checked Result occurrence.
/// The output identity and schema are supplied by the completed Relation
/// export; this API never accepts an adapter-produced replacement body.
#derive(Eq, Debug)
pub(all) enum ResultEvidenceIssuanceIssue {
  IssuanceWrongDefinition
  IssuanceInvalidIdentity
  IssuanceEmptyIssuer
  IssuanceDuplicateInput
  IssuanceEncoding
  IssuanceContract(PublicationContractIssue)
  IssuanceEvidence(ResultOrderingEvidenceIssue)
}

///|
fn issuance_cids(
  values : Array[String],
) -> Result[Array[String], ResultEvidenceIssuanceIssue] {
  let sorted = values.copy()
  sorted.sort()
  for index, value in sorted {
    if !valid_cid(value) {
      return Err(IssuanceInvalidIdentity)
    }
    if index > 0 && sorted[index - 1] == value {
      return Err(IssuanceDuplicateInput)
    }
  }
  Ok(sorted)
}

///|
fn emit_derivation_evidence_body(
  definition_cid : String,
  logical_value_cid : String,
  result_schema_cid : String,
  computation_contract_cid : String,
  input_relation_cids : ArrayView[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  issuer_id : String,
  authority_scope_cid : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "authority_scope_cid")
  @encode.string_value(writer, authority_scope_cid)
  @encode.key(writer, "computation_contract_cid")
  @encode.string_value(writer, computation_contract_cid)
  @encode.key(writer, "effective_data_policy_cid")
  @encode.string_value(writer, effective_data_policy_cid)
  @encode.key(writer, "input_relation_cids")
  @encode.begin_array(writer)
  for cid in input_relation_cids {
    @encode.string_value(writer, cid)
  }
  @encode.end_array(writer)
  @encode.key(writer, "issuer_id")
  @encode.string_value(writer, issuer_id)
  @encode.key(writer, "logical_value_cid")
  @encode.string_value(writer, logical_value_cid)
  @encode.key(writer, "ordering")
  @encode.begin_object(writer)
  @encode.key(writer, "kind")
  @encode.string_value(writer, "occurrence")
  @encode.key(writer, "terms")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.end_object(writer)
  @encode.key(writer, "producer_contract_cid")
  @encode.string_value(writer, definition_cid)
  @encode.key(writer, "relation_schema_cid")
  @encode.string_value(writer, result_schema_cid)
  @encode.key(writer, "scope_cid")
  @encode.string_value(writer, scope_cid)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-acquisition-derivation-evidence/0.1")
  @encode.end_object(writer)
}

///|
fn emit_ordering_evidence_body(
  definition_cid : String,
  derivation_cid : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_occurrence_ordering_evidence_body(
    definition_cid, derivation_cid, "derivation", writer,
  )
}

///|
fn emit_occurrence_ordering_evidence_body(
  definition_cid : String,
  derivation_cid : String,
  witness_kind : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "kind")
  @encode.string_value(writer, "occurrence")
  @encode.key(writer, "producer_contract_cid")
  @encode.string_value(writer, definition_cid)
  @encode.key(writer, "terms")
  @encode.begin_array(writer)
  @encode.end_array(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-acquisition-ordering/0.1")
  @encode.key(writer, "witness_evidence")
  @encode.begin_array(writer)
  @encode.begin_object(writer)
  @encode.key(writer, "cid")
  @encode.string_value(writer, derivation_cid)
  @encode.key(writer, "kind")
  @encode.string_value(writer, witness_kind)
  @encode.end_object(writer)
  @encode.end_array(writer)
  @encode.end_object(writer)
}

///|
/// Issue the finite occurrence-order evidence profile from identities already
/// established by the exact completed Result export. Context CIDs still have
/// to resolve through the surrounding publication chain; sealing them here
/// does not establish those referenced contracts or Host authority.
pub fn issue_result_occurrence_evidence(
  definition : PublicationContract,
  logical_value_cid : String,
  result_schema_cid : String,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  issuer_id : String,
  authority_scope_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ResultOrderingEvidence, ResultEvidenceIssuanceIssue] {
  if definition.name != "result_definition" {
    return Err(IssuanceWrongDefinition)
  }
  issue_occurrence_evidence_for_producer(
    definition.identity,
    logical_value_cid,
    result_schema_cid,
    computation_contract_cid,
    input_relation_cids,
    scope_cid,
    effective_data_policy_cid,
    issuer_id,
    authority_scope_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Build evidence for a checked local Result producer. The caller must retain
/// its typed local Definition and resolve the returned references in the
/// local Stage registry; a producer CID alone is not execution evidence.
pub fn issue_local_result_occurrence_evidence(
  local_definition_cid : String,
  logical_value_cid : String,
  result_schema_cid : String,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  issuer_id : String,
  authority_scope_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[ResultOrderingEvidence, ResultEvidenceIssuanceIssue] {
  if !valid_cid(local_definition_cid) {
    return Err(IssuanceInvalidIdentity)
  }
  issue_occurrence_evidence_for_producer(
    local_definition_cid,
    logical_value_cid,
    result_schema_cid,
    computation_contract_cid,
    input_relation_cids,
    scope_cid,
    effective_data_policy_cid,
    issuer_id,
    authority_scope_cid,
    max_wire_bytes,
    max_nodes,
    max_depth,
    before_body?,
  )
}

///|
fn issue_occurrence_evidence_for_producer(
  producer_cid : String,
  logical_value_cid : String,
  result_schema_cid : String,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  effective_data_policy_cid : String,
  issuer_id : String,
  authority_scope_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body? : (Int32, Int32, Int32) -> Bool,
) -> Result[ResultOrderingEvidence, ResultEvidenceIssuanceIssue] {
  if issuer_id.is_empty() {
    return Err(IssuanceEmptyIssuer)
  }
  for
    cid in [
      logical_value_cid, result_schema_cid, computation_contract_cid, scope_cid,
      effective_data_policy_cid, authority_scope_cid,
    ] {
    if !valid_cid(cid) {
      return Err(IssuanceInvalidIdentity)
    }
  }
  let inputs = match issuance_cids(input_relation_cids) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let emit = writer => {
    emit_derivation_evidence_body(
      producer_cid, logical_value_cid, result_schema_cid, computation_contract_cid,
      inputs, scope_cid, effective_data_policy_cid, issuer_id, authority_scope_cid,
      writer,
    )
  }
  if before_body is Some(reserve) {
    let (bytes, nodes, depth) = measure_publication_contract_body(
      "derivation_evidence", max_wire_bytes, max_nodes, max_depth, emit,
    ) catch {
      _ => return Err(IssuanceEncoding)
    }
    if !reserve(bytes, nodes, depth) {
      return Err(IssuanceEncoding)
    }
  }
  let derivation_writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(IssuanceEncoding)
  }
  emit(derivation_writer) catch {
    _ => return Err(IssuanceEncoding)
  }
  let derivation_body = @encode.finish(derivation_writer) catch {
    _ => return Err(IssuanceEncoding)
  }
  let derivation = match
    seal_publication_contract(
      "derivation_evidence", derivation_body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(IssuanceContract(issue))
  }
  let emit = writer => {
    emit_ordering_evidence_body(producer_cid, derivation.identity, writer)
  }
  if before_body is Some(reserve) {
    let (bytes, nodes, depth) = measure_publication_contract_body(
      "ordering_evidence", max_wire_bytes, max_nodes, max_depth, emit,
    ) catch {
      _ => return Err(IssuanceEncoding)
    }
    if !reserve(bytes, nodes, depth) {
      return Err(IssuanceEncoding)
    }
  }
  let ordering_writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(IssuanceEncoding)
  }
  emit(ordering_writer) catch {
    _ => return Err(IssuanceEncoding)
  }
  let ordering_body = @encode.finish(ordering_writer) catch {
    _ => return Err(IssuanceEncoding)
  }
  let ordering = match
    seal_publication_contract(
      "ordering_evidence", ordering_body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(IssuanceContract(issue))
  }
  match
    validate_result_occurrence_ordering_for_producer(
      producer_cid, derivation, ordering, logical_value_cid, result_schema_cid, effective_data_policy_cid,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(IssuanceEvidence(issue))
  }
}

///|
/// Variable metadata bodies for one completed local Result, before their
/// writers/trees are constructed. Reuse the actual three emitters; this DATA
/// neither issues contracts nor proves an original Result or capacity. Future
/// derivation/ordering identity positions use a checked ASCII CID solely for
/// their fixed wire width. No placeholder identity escapes as wire or evidence.
pub fn local_result_metadata_construction_geometry(
  definition_cid : String,
  invocation_cid : String,
  logical_value_cid : String,
  result_schema_cid : String,
  computation_contract_cid : String,
  input_relation_cids : Array[String],
  scope_cid : String,
  policy_cid : String,
  issuer_id : String,
  authority_scope_cid : String,
  retention_cid : String,
  row_count : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  Array[@encode.EncodingConstructionGeometry],
  ResultEvidenceIssuanceIssue,
] {
  if row_count < 0 || !valid_cid(definition_cid) {
    return Err(IssuanceInvalidIdentity)
  }
  let mut active : @encode.Writer? = None
  try {
    let writer = @encode.construction_measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    active = Some(writer)
    emit_derivation_evidence_body(
      definition_cid, logical_value_cid, result_schema_cid, computation_contract_cid,
      input_relation_cids, scope_cid, policy_cid, issuer_id, authority_scope_cid,
      writer,
    )
    let derivation = @encode.finish_construction_measurement(writer)
    let writer = @encode.construction_measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    active = Some(writer)
    emit_ordering_evidence_body(definition_cid, definition_cid, writer)
    let ordering = @encode.finish_construction_measurement(writer)
    let writer = @encode.construction_measuring_writer(
      max_wire_bytes, max_nodes, max_depth,
    )
    active = Some(writer)
    emit_complete_result_artifact_body(
      definition_cid,
      invocation_cid,
      logical_value_cid,
      result_schema_cid,
      definition_cid,
      row_count.to_int64(),
      policy_cid,
      retention_cid,
      definition_cid,
      writer,
    )
    let artifact = @encode.finish_construction_measurement(writer)
    Ok([derivation, ordering, artifact])
  } catch {
    _ => {
      if active is Some(writer) {
        @encode.cancel_writer(writer)
      }
      Err(IssuanceEncoding)
    }
  }
}
