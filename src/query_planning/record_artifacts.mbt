///|
/// Bounded canonical material only. This handle cannot issue evidence, publish
/// capture, or supply consumer input. QueryEvidenceCustody verifies the exact
/// live issuer and attempt, retained rows, transport and issued-set identity.
struct QueryRecordArtifacts {
  requirement : QueryRequirement
  payload : QueryRecordPayload
  documents : Array[@encode.EncodedDocument]
  cids : Array[String]
  bytes : Int32
  nodes : Int32
}

///|
pub(all) enum QueryArtifactIssue {
  InvalidLimits
  InvalidRetainedLayout
  FieldLimit
  WorkLimit
  ForeignMaterial
  Encoding(@encode.EncodeFailure)
}

///|
pub fn build_query_record_artifacts(
  requirement : QueryRequirement,
  received : @execution.RowWireIdentity,
  output : @execution.RowWireIdentity,
  schema : @schema.Schema,
  issuer : String,
  attempt : String,
  limits : QueryMaterialLimits,
) -> Result[QueryRecordArtifacts, QueryArtifactIssue] {
  let (bytes, _, rows) = @execution.row_wire_usage(received)
  let receipt : QueryReceiptMaterial = {
    rows_cid: @execution.row_wire_cid(received),
    rows,
    bytes,
  }
  let output : QueryOutputIdentity = {
    contract_cid: requirement.output_contract_cid,
    rows_cid: @execution.row_wire_cid(output),
    row_count: @execution.row_wire_usage(output).2,
  }
  build_query_record_artifacts_for_receipt(
    requirement,
    receipt,
    output,
    @schema.field_count(schema),
    index => {
      @schema.reference_name(@schema.field_at(schema, index).unwrap().name)
    },
    issuer,
    attempt,
    limits,
  )
}

///|
pub(all) struct QueryReceiptMaterial {
  rows_cid : String
  rows : Int32
  bytes : Int32
}

///|
/// Build canonical artifacts without issuing them. A Host that executes the
/// exact native query already has the identity of its received result; it
/// need not reconstruct or hash the same rows to serialize evidence.
pub fn build_native_query_record_artifacts(
  requirement : QueryRequirement,
  receipt : QueryReceiptMaterial,
  field_count : Int32,
  field_at : (Int32) -> String,
  issuer : String,
  attempt : String,
  limits : QueryMaterialLimits,
) -> Result[QueryRecordArtifacts, QueryArtifactIssue] {
  build_query_record_artifacts_for_receipt(
    requirement,
    receipt,
    {
      contract_cid: requirement.output_contract_cid,
      rows_cid: receipt.rows_cid,
      row_count: receipt.rows,
    },
    field_count,
    field_at,
    issuer,
    attempt,
    limits,
  )
}

///|
fn build_query_record_artifacts_for_receipt(
  requirement : QueryRequirement,
  received : QueryReceiptMaterial,
  output : QueryOutputIdentity,
  field_count : Int32,
  field_at : (Int32) -> String,
  issuer : String,
  attempt : String,
  limits : QueryMaterialLimits,
) -> Result[QueryRecordArtifacts, QueryArtifactIssue] {
  if limits.max_work < 0 ||
    limits.max_fields < 0 ||
    limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  let budget : QueryMaterialBudget = {
    work: limits.max_work,
    bytes: limits.max_bytes,
    nodes: limits.max_nodes,
    depth: limits.max_depth,
  }
  let payload = match
    query_record_payload(
      requirement, received, output, field_count, field_at, limits, budget,
    ) {
    Ok(payload) => payload
    Err(issue) =>
      return Err(
        match issue {
          InvalidRetainedLayout => InvalidRetainedLayout
          FieldLimit => FieldLimit
          WorkLimit => WorkLimit
          Encoding(issue) => Encoding(issue)
        },
      )
  }
  let documents = []
  let cids = []
  try {
    for role in [SourceValidation, Filter, Select] {
      let (document, cid) = query_record_document(budget, writer => {
        emit_query_record(payload, issuer, attempt, role, writer)
      })
      documents.push(document)
      cids.push(cid)
    }
    Ok({
      requirement,
      payload,
      documents,
      cids,
      bytes: limits.max_bytes - budget.bytes,
      nodes: limits.max_nodes - budget.nodes,
    })
  } catch {
    issue => Err(Encoding(issue))
  }
}

///|
pub fn query_record_artifact_at(
  value : QueryRecordArtifacts,
  index : Int32,
) -> (@encode.EncodedDocument, String)? {
  guard value.documents.get(index) is Some(document) &&
    value.cids.get(index) is Some(cid) else {
    return None
  }
  Some((document, cid))
}

///|
pub fn query_record_artifact_usage(
  value : QueryRecordArtifacts,
) -> (Int32, Int32) {
  (value.bytes, value.nodes)
}

///|
/// Continues the artifact byte/node budget; it never resets it at capture.
/// Serialization does not establish live provenance or grant publication.
pub fn build_query_observation_artifact(
  value : QueryRecordArtifacts,
  limits : QueryEvidenceLimits,
) -> Result[(@encode.EncodedDocument, String, Int32, Int32), QueryArtifactIssue] {
  if limits.max_bytes < 0 || limits.max_nodes < 0 || limits.max_depth < 0 {
    return Err(InvalidLimits)
  }
  if value.bytes > limits.max_bytes || value.nodes > limits.max_nodes {
    return Err(Encoding(@encode.OutputLimit))
  }
  let budget : QueryMaterialBudget = {
    work: 0,
    bytes: limits.max_bytes - value.bytes,
    nodes: limits.max_nodes - value.nodes,
    depth: limits.max_depth,
  }
  try {
    let material = value.requirement.material
    let request_cid = material_hash(budget, writer => {
      @encode.emit_document(writer, material.request)
    })
    if request_cid != material.request_cid {
      return Err(ForeignMaterial)
    }
    let (document, cid) = query_record_document(budget, writer => {
      emit_query_observation(
        value.requirement,
        value.payload,
        value.cids,
        writer,
      )
    })
    Ok(
      (
        document,
        cid,
        limits.max_bytes - budget.bytes,
        limits.max_nodes - budget.nodes,
      ),
    )
  } catch {
    issue => Err(Encoding(issue))
  }
}
