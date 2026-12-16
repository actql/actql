///|
pub(all) struct CommittedPublicationLimits {
  wire_bytes : Int32
  nodes : Int32
  depth : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum CommittedPublicationIssue {
  CommittedPublicationBounds
  CommittedPublicationWire
  CommittedPublicationOriginal
  CommittedPublicationRetention
  CommittedPublicationValidation(PublicationCommitIssue)
  CommittedPublicationDelivery(DeliveryIssuanceIssue)
}

///|
#derive(Eq)
priv struct CommittedPublicationRoot {
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  index_cid : String
  invocation_cid : String
  manifest_cid : String
}

///|
#derive(Eq)
priv struct CommittedMetadataRetention {
  policy_cid : String
  delete_by : String
  clock_cid : String
}

///|
/// Private storage data. Only its original Store owner can establish visibility.
#derive(Eq)
struct CommittedPublicationHead {
  root : CommittedPublicationRoot
  receipt_cid : String
  capture_cid : String
  request_cid : String
  attempt_cid : String
  committed_at : String
  result_count : Int32
  metadata : CommittedMetadataRetention
  context_cid : String
}

///|
priv enum CommittedResultCompleteness {
  CompleteResult
  PartialResult
}

///|
/// One selected Result. The retention contract is the exact original body.
struct CommittedResultRecord {
  root : CommittedPublicationRoot
  result : CommittedResultRead
  program_definition_cid : String
  completeness : CommittedResultCompleteness
  retention : PublicationContract
  context_cid : String
}

///|
const COMMITTED_PUBLICATION_HEAD_FORMAT : String = "committed-publication-head-v1"

///|
const COMMITTED_RESULT_RECORD_FORMAT : String = "committed-result-record-v1"

///|
fn committed_wire(
  limits : CommittedPublicationLimits,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Result[Bytes, CommittedPublicationIssue] {
  try {
    let writer = @encode.writer(limits.wire_bytes, limits.nodes, limits.depth)
    emit(writer)
    Ok(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => Err(CommittedPublicationBounds)
  }
}

///|
fn committed_decode(
  body : Bytes,
  limits : CommittedPublicationLimits,
) -> Result[@json.CanonicalValue, CommittedPublicationIssue] {
  if body.length() > limits.wire_bytes || limits.nodes < 1 || limits.depth < 1 {
    return Err(CommittedPublicationBounds)
  }
  let node = match
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: limits.wire_bytes,
      max_nodes: limits.nodes,
      max_depth: limits.depth,
    }) {
    Ok(node) => node
    Err(
      { issue: @source.InputLimit | @source.NodeLimit | @source.DepthLimit, .. },
    ) => return Err(CommittedPublicationBounds)
    Err(_) => return Err(CommittedPublicationWire)
  }
  try {
    let value = @json.from_source(
      node,
      limits.nodes,
      limits.depth,
      limits.wire_bytes,
    )
    let canonical = @json.stringify_value(
      value,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    if @utf8.encode(canonical) != body {
      return Err(CommittedPublicationWire)
    }
    Ok(value)
  } catch {
    _ => Err(CommittedPublicationWire)
  }
}

///|
fn committed_emit_root(
  writer : @encode.Writer,
  root : CommittedPublicationRoot,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  for
    item in [
      root.namespace_id,
      root.authority_scope_cid,
      root.run_definition_cid,
      root.index_cid,
      root.invocation_cid,
      root.manifest_cid,
    ] {
    @encode.string_value(writer, item)
  }
  @encode.end_array(writer)
}

///|
fn committed_decode_root(
  value : @json.CanonicalValue,
) -> CommittedPublicationRoot? {
  guard value is @json.Array(items) &&
    @json.array_values(items)
    is [
      @json.String(namespace_id),
      @json.String(authority_scope_cid),
      @json.String(run_definition_cid),
      @json.String(index_cid),
      @json.String(invocation_cid),
      @json.String(manifest_cid),
    ] &&
    !namespace_id.is_empty() &&
    [
      authority_scope_cid, run_definition_cid, index_cid, invocation_cid, manifest_cid,
    ].all(valid_contract_cid) else {
    return None
  }
  Some({
    namespace_id,
    authority_scope_cid,
    run_definition_cid,
    index_cid,
    invocation_cid,
    manifest_cid,
  })
}

///|
fn committed_metadata(
  retention : PublicationContract,
) -> CommittedMetadataRetention? {
  guard retention.name == "result_retention_policy" &&
    result_retention_intervals_valid(retention) &&
    contract_string(retention, "metadata_retention_policy_cid")
    is Some(policy_cid) &&
    contract_string(retention, "metadata_delete_by") is Some(delete_by) &&
    contract_string(retention, "clock_contract_cid") is Some(clock_cid) else {
    return None
  }
  Some({ policy_cid, delete_by, clock_cid, })
}

///|
pub fn CommittedPublicationHead::encode(
  head : CommittedPublicationHead,
  limits : CommittedPublicationLimits,
) -> Result[Bytes, CommittedPublicationIssue] {
  committed_wire(limits, writer => {
    @encode.begin_array(writer)
    @encode.string_value(writer, COMMITTED_PUBLICATION_HEAD_FORMAT)
    committed_emit_root(writer, head.root)
    for
      item in [
        head.receipt_cid,
        head.capture_cid,
        head.request_cid,
        head.attempt_cid,
        head.committed_at,
        head.metadata.policy_cid,
        head.metadata.delete_by,
        head.metadata.clock_cid,
        head.context_cid,
      ] {
      @encode.string_value(writer, item)
    }
    @encode.number_value(writer, head.result_count.to_double())
    @encode.end_array(writer)
  })
}

///|
pub fn decode_committed_publication_head(
  body : Bytes,
  limits : CommittedPublicationLimits,
  effect_audit~ : Bool = false,
) -> Result[CommittedPublicationHead, CommittedPublicationIssue] {
  let value = match committed_decode(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard value is @json.Array(items) &&
    @json.array_values(items)
    is [
      @json.String(format),
      root,
      @json.String(receipt_cid),
      @json.String(capture_cid),
      @json.String(request_cid),
      @json.String(attempt_cid),
      @json.String(committed_at),
      @json.String(policy_cid),
      @json.String(delete_by),
      @json.String(clock_cid),
      @json.String(context_cid),
      count,
    ] &&
    format == COMMITTED_PUBLICATION_HEAD_FORMAT &&
    committed_decode_root(root) is Some(root) &&
    [
      receipt_cid, capture_cid, request_cid, attempt_cid, policy_cid, clock_cid,
      context_cid,
    ].all(valid_contract_cid) &&
    valid_timestamp(committed_at) &&
    valid_timestamp(delete_by) &&
    delivery_optional_count(Some(count)) is Some(result_count) &&
    (result_count > 0L || (effect_audit && result_count == 0L)) &&
    result_count <= 2147483647L else {
    return Err(CommittedPublicationWire)
  }
  Ok({
    root,
    receipt_cid,
    capture_cid,
    request_cid,
    attempt_cid,
    committed_at,
    result_count: result_count.to_int(),
    metadata: { policy_cid, delete_by, clock_cid, },
    context_cid,
  })
}

///|
pub fn CommittedPublicationHead::has_results(self : Self) -> Bool {
  self.result_count > 0
}

///|
pub fn CommittedPublicationHead::index_cid(
  self : CommittedPublicationHead,
) -> String {
  self.root.index_cid
}

///|
/// A public index key can locate an original Run for a maintenance pass.
/// Its publication Request, saved Run and Store must still be admitted.
pub fn CommittedPublicationHead::maintenance_run_definition(
  head : Self,
  key : String,
  namespace_id : String,
  authority_scope_cid : String,
  limits : CommittedPublicationLimits,
) -> String? {
  match head.maintenance_locator(key, namespace_id, limits) {
    Some((scope, definition)) if scope == authority_scope_cid =>
      Some(definition)
    _ => None
  }
}

///|
/// Recover the scope and Run references of an exact key for Store maintenance.
/// The calling Store still has to bind the retained Run and its originals.
pub fn CommittedPublicationHead::maintenance_locator(
  head : Self,
  key : String,
  namespace_id : String,
  limits : CommittedPublicationLimits,
) -> (String, String)? {
  let root = head.root
  guard root.namespace_id == namespace_id &&
    publication_index_scope_storage_key(
      namespace_id,
      root.authority_scope_cid,
      root.run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    ) ==
    Ok(key) else {
    return None
  }
  Some((root.authority_scope_cid, root.run_definition_cid))
}

///|
pub fn CommittedPublicationHead::request_cid(
  self : CommittedPublicationHead,
) -> String {
  self.request_cid
}

///|
pub fn CommittedPublicationHead::attempt_cid(
  self : CommittedPublicationHead,
) -> String {
  self.attempt_cid
}

///|
pub fn CommittedResultRecord::schema_cid(
  self : CommittedResultRecord,
) -> String {
  self.result.result_schema_cid
}

///|
/// The hash is over the canonical two-string tuple, preserving exact name bytes.
pub fn committed_result_record_key(
  public_index_entry_cid : String,
  exact_result_name : String,
  limits : CommittedPublicationLimits,
) -> Result[String, CommittedPublicationIssue] {
  if !valid_contract_cid(public_index_entry_cid) || exact_result_name.is_empty() {
    return Err(CommittedPublicationWire)
  }
  committed_wire(limits, writer => {
    @encode.begin_array(writer)
    @encode.string_value(writer, public_index_entry_cid)
    @encode.string_value(writer, exact_result_name)
    @encode.end_array(writer)
  }).map(@sha.hex)
}

///|
pub fn CommittedResultRecord::encode(
  record : CommittedResultRecord,
  limits : CommittedPublicationLimits,
) -> Result[Bytes, CommittedPublicationIssue] {
  let value = record.result
  committed_wire(limits, writer => {
    @encode.begin_array(writer)
    @encode.string_value(writer, COMMITTED_RESULT_RECORD_FORMAT)
    committed_emit_root(writer, record.root)
    for
      item in [
        value.result_name,
        value.result_definition_cid,
        record.program_definition_cid,
        value.result_artifact_cid,
        value.logical_result_cid,
        value.result_schema_cid,
        value.ordering_evidence_cid,
        value.effective_data_policy_cid,
        value.effective_retention_policy_cid,
        value.durable_result_binding_cid,
        value.material_generation_cid,
        value.store_authority_cid,
        value.codec_contract_cid,
        value.physical_sha256,
        record.context_cid,
        publication_contract_json(record.retention),
      ] {
      @encode.string_value(writer, item)
    }
    @encode.string_value(
      writer,
      match record.completeness {
        CompleteResult => "complete"
        PartialResult => "partial"
      },
    )
    @encode.decimal_number_value(writer, value.row_count.to_string())
    @encode.decimal_number_value(writer, value.byte_count.to_string())
    @encode.begin_array(writer)
    for field in value.result_fields {
      @encode.string_value(writer, field)
    }
    @encode.end_array(writer)
    @encode.end_array(writer)
  })
}

///|
pub fn decode_committed_result_record(
  body : Bytes,
  limits : CommittedPublicationLimits,
) -> Result[CommittedResultRecord, CommittedPublicationIssue] {
  let value = match committed_decode(body, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard value is @json.Array(items) &&
    @json.array_values(items)
    is [
      @json.String(format),
      root,
      @json.String(result_name),
      @json.String(result_definition_cid),
      @json.String(program_definition_cid),
      @json.String(result_artifact_cid),
      @json.String(logical_result_cid),
      @json.String(result_schema_cid),
      @json.String(ordering_evidence_cid),
      @json.String(effective_data_policy_cid),
      @json.String(effective_retention_policy_cid),
      @json.String(durable_result_binding_cid),
      @json.String(material_generation_cid),
      @json.String(store_authority_cid),
      @json.String(codec_contract_cid),
      @json.String(physical_sha256),
      @json.String(context_cid),
      @json.String(retention_wire),
      @json.String(completeness),
      rows,
      bytes,
      fields,
    ] &&
    format == COMMITTED_RESULT_RECORD_FORMAT &&
    committed_decode_root(root) is Some(root) &&
    !result_name.is_empty() &&
    [
      result_definition_cid, program_definition_cid, result_artifact_cid, logical_result_cid,
      result_schema_cid, ordering_evidence_cid, effective_data_policy_cid, effective_retention_policy_cid,
      durable_result_binding_cid, material_generation_cid, store_authority_cid, codec_contract_cid,
      context_cid,
    ].all(valid_contract_cid) &&
    valid_digest(physical_sha256) &&
    delivery_optional_count(Some(rows)) is Some(row_count) &&
    delivery_optional_count(Some(bytes)) is Some(byte_count) &&
    row_count >= 0L &&
    byte_count >= 0L &&
    fields is @json.Array(field_items) else {
    return Err(CommittedPublicationWire)
  }
  let result_fields = []
  let seen : Map[String, Unit] = Map([])
  for field in @json.array_values(field_items) {
    guard field is @json.String(name) &&
      !name.is_empty() &&
      !seen.contains(name) else {
      return Err(CommittedPublicationWire)
    }
    seen[name] = ()
    result_fields.push(name)
  }
  let completeness = match completeness {
    "complete" => CompleteResult
    "partial" => PartialResult
    _ => return Err(CommittedPublicationWire)
  }
  guard admit_publication_contract(
      "result_retention_policy",
      retention_wire,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(retention) &&
    retention.identity == effective_retention_policy_cid &&
    contract_string(retention, "effective_data_policy_cid") ==
    Some(effective_data_policy_cid) &&
    committed_metadata(retention) is Some(_) else {
    return Err(CommittedPublicationRetention)
  }
  Ok({
    root,
    program_definition_cid,
    completeness,
    retention,
    context_cid,
    result: {
      result_name,
      result_definition_cid,
      result_artifact_cid,
      logical_result_cid,
      result_schema_cid,
      ordering_evidence_cid,
      effective_data_policy_cid,
      effective_retention_policy_cid,
      durable_result_binding_cid,
      material_generation_cid,
      store_authority_cid,
      codec_contract_cid,
      result_fields,
      row_count,
      byte_count,
      physical_sha256,
    },
  })
}
