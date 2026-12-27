///|
// A metadata wire is already owned by its admitted original. UTF-8 occupies
// at most three bytes per UTF-16 code unit; every JSON value/container needs
// at least one byte. This fallback does not parse or copy the metadata wire.
fn capture_metadata_extent(wire : String) -> (Int64, Int64, Int64) {
  let bytes = wire.length().to_int64() * 3L
  (bytes, bytes, bytes)
}

///|
fn capture_contract_extent(
  value : PublicationContract,
) -> (Int64, Int64, Int64) {
  match value.wire_usage {
    Some((b, n, d)) => (b.to_int64(), n.to_int64(), d.to_int64())
    None => capture_metadata_extent(publication_contract_json(value))
  }
}

///|
fn capture_evidence_extent(value : RunEvidenceValue) -> (Int64, Int64, Int64) {
  match value.wire_usage {
    Some((b, n, d)) => (b.to_int64(), n.to_int64(), d.to_int64())
    None => capture_metadata_extent(value.wire)
  }
}

///|
// Exact field names and empty container kinds mirror EffectContextPreparation;
// retaining the placeholders is conservative when adding the real children.
let capture_context_extent_skeleton : String =
  #|{"authoring_context":null,"effect_dependency_inventory":[],"effect_plan_logical_cids":{},"effect_plans":{},"effect_source_artifacts":{},"effect_source_holding_cids":{},"effect_source_local_inventory":{},"effects":{},"model_invocation_evidence":[],"model_invocation_evidence_cids":[],"pending_source_state_advances":[],"result_artifacts":{},"result_fields":{},"result_payloads":{},"version":"actql-run-effect-context/0.1"}

///|
let captured_result_payload_wire_bound : Int64 = {
  let wire =
    #|{"byte_length":9007199254740991,"logical_relation_cid":"sha256:0000000000000000000000000000000000000000000000000000000000000000","physical_sha256":"0000000000000000000000000000000000000000000000000000000000000000","row_count":9007199254740991}
  wire.length().to_int64()
}

///|
let capture_outer_extent_skeleton : String =
  #|{"effect_context":null,"encryption_required":true,"receipt":null,"retention_class":"run-evidence","sensitivity":"private","version":"actql-captured-run/0.1"}

///|
// CID fields added by the two existing identity issuers; no new identity.
let capture_context_identity_extent : String =
  #|,"effect_context_cid":"sha256:0000000000000000000000000000000000000000000000000000000000000000"

///|
let capture_outer_identity_extent : String =
  #|,"captured_run_cid":"sha256:0000000000000000000000000000000000000000000000000000000000000000"

///|
fn capture_content_generation_extent(
  generations : Array[BoundContentGeneration],
  work : (Int32) -> Bool,
) -> (Int64, Int64, Int32)? {
  if generations.is_empty() {
    return Some((0L, 0L, 0))
  }
  // Generated field name and array, then five fixed keys per observation.
  let mut bytes = 24L
  let mut nodes = 1L
  let mut depth = 0
  for generation in generations {
    if !work(1) {
      return None
    }
    bytes += 3L + 5L * 30L
    nodes += 1L
    for field in 0..<5 {
      guard content_generation_capture_field_data(generation, field)
        is Some(value) &&
        capture_value_construction_extent(value, work) is Some(extent) else {
        return None
      }
      bytes += extent.bytes.to_int64()
      nodes += extent.nodes.to_int64()
      depth = Int32::max(depth, extent.depth + 4)
    }
    if bytes > 2147483647L || nodes > 2147483647L {
      return None
    }
  }
  Some((bytes, nodes, depth))
}

///|
fn captured_plain_run_construction_extent(
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  content_generations~ : Array[BoundContentGeneration] = [],
) -> CapturedRunConstructionExtent? {
  let (receipt_bytes, receipt_nodes, receipt_depth) = capture_contract_extent(
    receipt,
  )
  let (authoring_bytes, authoring_nodes, authoring_depth) = capture_evidence_extent(
    authoring,
  )
  let mut bytes = capture_context_extent_skeleton.length().to_int64() +
    capture_outer_extent_skeleton.length().to_int64() +
    capture_context_identity_extent.length().to_int64() +
    capture_outer_identity_extent.length().to_int64() +
    receipt_bytes +
    authoring_bytes
  // Context root+15 fields; outer root+6 fields; two identity String values.
  let mut nodes = 16L + 7L + 2L + receipt_nodes + authoring_nodes
  let mut metadata_nodes = nodes
  let mut total_fields = 0L
  let mut max_fields = 0
  let mut depth = Int64::max(
    3L,
    Int64::max(receipt_depth + 1L, authoring_depth + 2L),
  )
  for snapshot in snapshots {
    if snapshot.row_wire_bytes < 2 ||
      snapshot.row_nodes < 1 ||
      snapshot.row_depth < 1 {
      return None
    }
    let (artifact_bytes, artifact_nodes, artifact_depth) = capture_contract_extent(
      snapshot.artifact,
    )
    // The same Result name occurs in the artifact, fields and payload maps.
    // Each map key uses quote/colon/comma plus escaped UTF-16 text.
    bytes += 3L * (4L + 6L * snapshot.name.length().to_int64()) +
      artifact_bytes +
      captured_result_payload_wire_bound +
      2L
    metadata_nodes += artifact_nodes + 6L + snapshot.fields.length().to_int64()
    total_fields += snapshot.fields.length().to_int64()
    max_fields = Int32::max(max_fields, snapshot.fields.length())
    nodes += artifact_nodes + 6L
    depth = Int64::max(depth, Int64::max(artifact_depth, 1L) + 3L)
    for field in snapshot.fields {
      bytes += 3L + 6L * field.length().to_int64()
      nodes += 1L
    }
    if bytes > 2147483647L || nodes > 2147483647L || depth > 2147483647L {
      return None
    }
  }
  for model in models {
    let (b, n, d) = capture_evidence_extent(model)
    bytes += b + 1L + 3L + 6L * model.identity.length().to_int64()
    nodes += n + 1L
    metadata_nodes += n + 1L
    depth = Int64::max(depth, d + 3L)
    if bytes > 2147483647L || nodes > 2147483647L || depth > 2147483647L {
      return None
    }
  }
  guard capture_content_generation_extent(content_generations, _ => true)
    is Some((content_bytes, content_nodes, content_depth)) else {
    return None
  }
  bytes += content_bytes
  nodes += content_nodes
  metadata_nodes += content_nodes
  depth = Int64::max(depth, content_depth.to_int64())
  if bytes > 2147483647L || nodes > 2147483647L || depth > 2147483647L {
    return None
  }
  if metadata_nodes > 2147483647L || total_fields > 2147483647L {
    return None
  }
  Some({
    max_wire_bytes: bytes.to_int(),
    max_nodes: nodes.to_int(),
    max_depth: depth.to_int(),
    metadata_nodes: metadata_nodes.to_int(),
    results: snapshots.length(),
    total_fields: total_fields.to_int(),
    max_fields,
    models: models.length(),
    source_work: 0L,
  })
}

///|
fn captured_plain_run_extent(
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
) -> (Int32, Int32, Int32)? {
  match
    captured_plain_run_construction_extent(
      receipt, snapshots, authoring, models,
    ) {
    Some(value) =>
      Some((value.max_wire_bytes, value.max_nodes, value.max_depth))
    None => None
  }
}

///|
/// Limits of this original preparation, not a separately supplied grant.
pub fn captured_run_preparation_limits(
  preparation : CapturedRunIssuancePreparation,
) -> (Int32, Int32, Int32)? {
  if preparation.closed {
    return None
  }
  match preparation.inputs {
    Some(inputs) =>
      Some((inputs.max_wire_bytes, inputs.max_nodes, inputs.max_depth))
    None =>
      match preparation.completed {
        Some(original) =>
          Some(
            (original.max_wire_bytes, original.max_nodes, original.max_depth),
          )
        None => None
      }
  }
}

///|
/// Ordinary publication's nominal-input projection. The explicit-limit issuer
/// remains available unchanged for low-level bounded callers; both delegate
/// to the same preparation and semantic validation engine.
pub fn start_original_effect_free_captured_run(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_workspace : Int32,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> CapturedRunIssuancePreparation {
  // Plain/current Model evidence has owned wire extents. Source advances and
  // generated Content still use their existing guarded issuer until their
  // original constructors expose extents; never infer those families as zero.
  let (max_wire_bytes, max_nodes, max_depth, max_workspace) = if advances.is_empty() &&
    content_generations.is_empty() {
    match captured_plain_run_extent(receipt, snapshots, authoring, models) {
      Some((b, n, d)) =>
        (b, n, d, Int32::max(max_workspace, publication_evidence_workspace(n)))
      None => (0, 0, 0, max_workspace)
    }
  } else {
    (max_wire_bytes, max_nodes, max_depth, max_workspace)
  }
  start_effect_free_captured_run(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    advances,
    authoring,
    models,
    max_wire_bytes,
    max_nodes,
    max_depth,
    max_workspace,
    content_generations~,
  )
}
