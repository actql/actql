///|
/// The complete local semantic Result evidence embedded alongside one
/// Run-bound physical Effect source. It does not grant current Store access.
struct CapturedLocalEffectSourceEvidence {
  effect_id : String
  value : @json.CanonicalValue
}

///|
pub(all) enum CapturedLocalEffectSourceIssue {
  InvalidLocalContract(String)
  InvalidLocalReference(String)
  InvalidLocalResultEvidence
  InvalidPhysicalSource
  InvalidEncoding
} derive(Eq, Debug)

///|
fn exact_local_object(
  value : @json.CanonicalValue,
  version : String,
  identity_field : String,
  fields : Array[String],
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  guard object_fields(value) is Ok(entries) &&
    entries.length() == fields.length() &&
    evidence_string(value, "version") == Some(version) &&
    evidence_identity_valid(
      value, identity_field, max_wire_bytes, max_nodes, max_depth,
    ) else {
    return false
  }
  for (name, _) in entries {
    if !fields.contains(name) {
      return false
    }
  }
  true
}

///|
fn admitted_nested_local_contract(
  value : @json.CanonicalValue,
  field : String,
  name : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> PublicationContract? {
  guard @json.object_field(value, field) is Some(nested) &&
    canonical_value_wire(nested, max_wire_bytes, max_nodes, max_depth)
    is Some(wire) else {
    return None
  }
  match
    admit_publication_contract(name, wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(contract) => Some(contract)
    Err(_) => None
  }
}

///|
/// A private producer has its own closed version and name slot. Equal name
/// text or Artifact shape never changes an ordinary Result into a Table input.
fn captured_local_definition_source(
  definition : @json.CanonicalValue,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> EffectPreviewRelationSource? {
  let (version, name_field, table) = match
    evidence_string(definition, "version") {
    Some("actql-local-result-definition/0.1") =>
      ("actql-local-result-definition/0.1", "result_name", false)
    Some("actql-local-table-input-definition/0.1") =>
      ("actql-local-table-input-definition/0.1", "table_input_name", true)
    _ => return None
  }
  guard exact_local_object(
      definition,
      version,
      "self_cid",
      ["version", "unit_definition_cid", name_field, "self_cid"],
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) &&
    evidence_string(definition, "unit_definition_cid") is Some(unit) &&
    valid_contract_cid(unit) &&
    evidence_string(definition, name_field) is Some(name) &&
    !name.is_empty() else {
    return None
  }
  Some(if table { TableInput(name) } else { Result(name) })
}

///|
/// Validate both namespaces before using either map. Private-only Manifests
/// may have no public Results, but an empty private map is not an extension.
fn captured_local_manifest_valid(
  manifest : @json.CanonicalValue,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  let fields = [
    "version", "unit_definition_cid", "local_invocation_cid", "results", "self_cid",
  ]
  let private_map = @json.object_field(manifest, "table_inputs")
  if private_map is Some(_) {
    fields.push("table_inputs")
  }
  guard exact_local_object(
      manifest, "actql-local-result-manifest/0.1", "self_cid", fields, max_wire_bytes,
      max_nodes, max_depth,
    ) &&
    @json.object_field(manifest, "results") is Some(results) &&
    object_fields(results) is Ok(entries) else {
    return false
  }
  let private_entries = match private_map {
    None => []
    Some(map) => {
      guard object_fields(map) is Ok(items) && !items.is_empty() else {
        return false
      }
      items
    }
  }
  if entries.is_empty() && private_entries.is_empty() {
    return false
  }
  for map in [entries, private_entries] {
    for (name, value) in map {
      guard !name.is_empty() &&
        string_value(value) is Some(cid) &&
        valid_contract_cid(cid) else {
        return false
      }
    }
  }
  true
}

///|
fn validate_captured_local_effect_source_value(
  value : @json.CanonicalValue,
  physical : PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[Unit, CapturedLocalEffectSourceIssue] {
  guard object_fields(value) is Ok(fields) && fields.length() == 7 else {
    return Err(InvalidLocalContract("inventory"))
  }
  for
    name in [
      "artifact", "definition", "derivation", "invocation", "manifest", "ordering",
      "retention",
    ] {
    if @json.object_field(value, name) is None {
      return Err(InvalidLocalContract(name))
    }
  }
  guard @json.object_field(value, "definition") is Some(definition) &&
    captured_local_definition_source(
      definition, max_wire_bytes, max_nodes, max_depth,
    )
    is Some(source) else {
    return Err(InvalidLocalContract("definition"))
  }
  guard @json.object_field(value, "invocation") is Some(invocation) &&
    exact_local_object(
      invocation,
      "actql-local-computation-semantics/0.1",
      "self_cid",
      [
        "version", "unit_definition_cid", "used_values_cid", "local_contracts_cid",
        "observation_cids", "policy_cid", "self_cid",
      ],
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) else {
    return Err(InvalidLocalContract("invocation"))
  }
  guard @json.object_field(value, "manifest") is Some(manifest) &&
    captured_local_manifest_valid(
      manifest, max_wire_bytes, max_nodes, max_depth,
    ) else {
    return Err(InvalidLocalContract("manifest"))
  }
  guard evidence_string(definition, "self_cid") is Some(definition_cid) &&
    evidence_string(definition, "unit_definition_cid") is Some(unit_cid) &&
    valid_contract_cid(unit_cid) &&
    evidence_string(invocation, "self_cid") is Some(invocation_cid) &&
    evidence_string(invocation, "unit_definition_cid") == Some(unit_cid) &&
    evidence_string(manifest, "unit_definition_cid") == Some(unit_cid) &&
    evidence_string(manifest, "local_invocation_cid") == Some(invocation_cid) else {
    return Err(InvalidLocalReference("local_semantics"))
  }
  let (map_name, name) = match source {
    Result(name) => ("results", name)
    TableInput(name) => ("table_inputs", name)
  }
  guard @json.object_field(manifest, map_name) is Some(results) else {
    return Err(InvalidLocalReference("manifest." + map_name))
  }
  guard admitted_nested_local_contract(
      value, "artifact", "result_artifact", max_wire_bytes, max_nodes, max_depth,
    )
    is Some(artifact) &&
    admitted_nested_local_contract(
      value, "derivation", "derivation_evidence", max_wire_bytes, max_nodes, max_depth,
    )
    is Some(derivation) &&
    admitted_nested_local_contract(
      value, "ordering", "ordering_evidence", max_wire_bytes, max_nodes, max_depth,
    )
    is Some(ordering) &&
    admitted_nested_local_contract(
      value, "retention", "result_retention_policy", max_wire_bytes, max_nodes, max_depth,
    )
    is Some(retention) else {
    return Err(InvalidLocalContract("result_evidence"))
  }
  if evidence_string(results, name) != Some(artifact.identity) ||
    contract_string(artifact, "result_definition_cid") != Some(definition_cid) ||
    contract_string(artifact, "invocation_cid") != Some(invocation_cid) {
    return Err(InvalidLocalReference("result_artifact"))
  }
  let evidence = match
    validate_result_occurrence_ordering_for_producer(
      definition_cid,
      derivation,
      ordering,
      contract_string(artifact, "logical_result_cid").unwrap_or(""),
      contract_string(artifact, "result_schema_cid").unwrap_or(""),
      contract_string(artifact, "effective_data_policy_cid").unwrap_or(""),
    ) {
    Ok(evidence) => evidence
    Err(_) => return Err(InvalidLocalResultEvidence)
  }
  if validate_local_result_artifact_evidence(
      definition_cid, artifact, evidence, retention,
    )
    is Err(_) {
    return Err(InvalidLocalResultEvidence)
  }
  if !effect_source_contract_matches_relation_facts(physical, artifact, source) {
    return Err(InvalidPhysicalSource)
  }
  Ok(())
}

///|
/// A source member can name either its physical contract or its embedded
/// semantic Result. Both references require the complete local evidence;
/// neither changes the physical holding identity or grants Store access.
fn captured_local_effect_source_matches_preview(
  preview : EffectPreviewIdentity,
  member_index : Int,
  physical : PublicationContract,
  local_value : @json.CanonicalValue,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  if validate_captured_local_effect_source_value(
      local_value, physical, max_wire_bytes, max_nodes, max_depth,
    )
    is Err(_) {
    return false
  }
  captured_local_effect_source_preview_facts_match(
    preview, member_index, physical, local_value,
  )
}

///|
// Only after the same immutable local/physical pair passed complete admission
// in this synchronous source inventory. This compares Preview references;
// callers needing admission use the original validating wrapper above.
fn captured_local_effect_source_preview_facts_match(
  preview : EffectPreviewIdentity,
  member_index : Int,
  physical : PublicationContract,
  local_value : @json.CanonicalValue,
) -> Bool {
  guard effect_preview_member_result_artifact_cid(preview, member_index)
    is Some(expected) &&
    effect_source_artifact_relation_source(physical) ==
    effect_preview_member_relation_source(preview, member_index) else {
    return false
  }
  if expected == physical.identity {
    return true
  }
  // Complete admission of this exact immutable pair already established the
  // nested artifact identity. Read its fact without a second parse/hash.
  guard @json.object_field(local_value, "artifact") is Some(artifact) else {
    return false
  }
  evidence_string(artifact, "result_artifact_cid") == Some(expected)
}

///|
pub fn captured_effect_source_matches_preview(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  source : CapturedEffectSourceArtifact,
  local_evidence : CapturedLocalEffectSourceEvidence,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  if local_evidence.effect_id != source.effect_id ||
    !captured_local_effect_source_matches_preview(
      preview,
      member_index,
      source.artifact,
      local_evidence.value,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    return false
  }
  guard effect_preview_member_result_artifact_cid(preview, member_index)
    is Some(expected) &&
    admit_captured_effect_source_binding(
      preview,
      member_index,
      invocation,
      source.artifact,
      expected,
      store_authority_cid,
    )
    is Ok(admitted) else {
    return false
  }
  admitted.effect_id == source.effect_id &&
  admitted.holding_cid == source.holding_cid
}

///|
/// Restore the exact source from the admitted capture inventory. The caller
/// separately validates the complete Run chain and reconciles the physical
/// Store holding; this admission is not custody, permission or a fresh send.
pub fn admit_captured_effect_source_from_capture(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  artifact : PublicationContract,
  captured : PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  guard captured.name == "captured_run" &&
    invocation.name == "run_invocation" &&
    effect_preview_member_effect_id(preview, member_index) is Some(_) &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    evidence_identity_valid(
      context, "effect_context_cid", max_wire_bytes, max_nodes, max_depth,
    ) &&
    effect_context_preview_inventory_matches(
      context,
      preview,
      invocation.identity,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_capture"))
  }
  captured_effect_source_from_checked_context(
    preview, member_index, invocation, artifact, captured, context, store_authority_cid,
    max_wire_bytes, max_nodes, max_depth,
  )
}

///|
// Only the original whole-context validator or its exact prepared proof may
// enter here. Keep every selected member/Artifact/binding check unchanged.
fn captured_effect_source_from_checked_context(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  artifact : PublicationContract,
  captured : PublicationContract,
  context : @json.CanonicalValue,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  guard effect_preview_member_effect_id(preview, member_index)
    is Some(effect_id) &&
    @json.object_field(context, "effect_source_artifacts") is Some(artifacts) &&
    @json.object_field(artifacts, effect_id) is Some(stored) &&
    evidence_contract_equal(
      stored, artifact, max_wire_bytes, max_nodes, max_depth,
    ) &&
    effect_preview_member_result_artifact_cid(preview, member_index)
    is Some(expected) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_capture"))
  }
  admit_captured_effect_source_binding(
    preview,
    member_index,
    invocation,
    artifact,
    expected,
    store_authority_cid,
    context_binding=captured.wire_usage.map(usage => {
      let (bytes, nodes, depth) = usage
      {
        captured,
        preview,
        invocation,
        artifact,
        store_authority_cid,
        member_index,
        max_bytes: bytes,
        max_nodes: nodes,
        max_depth: depth,
      }
    }),
  )
}

///|
// The complete immutable context was admitted when this SAME source was
// issued. A smaller explicit policy still takes the original full validator.
// No Store custody, permission or original-current decision is represented.
fn captured_effect_source_context_matches(
  source : CapturedEffectSourceArtifact,
  captured : PublicationContract,
  preview : EffectPreviewIdentity,
  invocation : PublicationContract,
  member_index : Int,
  store_authority_cid : String,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Bool {
  guard source.context_binding is Some(binding) else { return false }
  physical_equal(binding.captured, captured) &&
  physical_equal(binding.preview, preview) &&
  physical_equal(binding.invocation, invocation) &&
  physical_equal(binding.artifact, source.artifact) &&
  binding.member_index == member_index &&
  binding.store_authority_cid == store_authority_cid &&
  binding.max_bytes > 0 &&
  binding.max_nodes > 0 &&
  binding.max_depth > 0 &&
  max_bytes >= binding.max_bytes &&
  max_nodes >= binding.max_nodes &&
  max_depth >= binding.max_depth
}

///|
/// Project the semantic Result only through the exact captured source/member.
/// This immutable view never restores Compute or grants physical Store custody.
pub fn captured_effect_source_result_from_capture(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  source : CapturedEffectSourceArtifact,
  captured : PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  guard effect_preview_member_relation_source(preview, member_index)
    is Some(Result(_)) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_result"))
  }
  captured_effect_source_relation_artifact_from_capture(
    preview, member_index, invocation, source, captured, store_authority_cid, max_wire_bytes,
    max_nodes, max_depth,
  )
}

///|
/// A funded inverse of one already admitted capture uses that original's
/// measured complete extent. Command-row or Content-reference limits do not
/// describe this whole context. The caller must re-enter the SAME Read's
/// constructor before entry; this function grants no Resource or Store access.
pub fn captured_effect_source_result_from_original_capture(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  source : CapturedEffectSourceArtifact,
  captured : PublicationContract,
  store_authority_cid : String,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  guard captured.wire_usage is Some((bytes, nodes, depth)) &&
    bytes > 0 &&
    nodes > 0 &&
    depth > 0 else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_capture"))
  }
  captured_effect_source_result_from_capture(
    preview, member_index, invocation, source, captured, store_authority_cid, bytes,
    nodes, depth,
  )
}

///|
/// Restore the private semantic Artifact only for its exact Table member.
/// This projection is not an ordinary Result and does not restore live custody.
pub fn captured_effect_source_table_input_from_capture(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  source : CapturedEffectSourceArtifact,
  captured : PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  guard effect_preview_member_relation_source(preview, member_index)
    is Some(TableInput(_)) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_table_input"))
  }
  captured_effect_source_relation_artifact_from_capture(
    preview, member_index, invocation, source, captured, store_authority_cid, max_wire_bytes,
    max_nodes, max_depth,
  )
}

///|
fn captured_effect_source_relation_artifact_from_capture(
  preview : EffectPreviewIdentity,
  member_index : Int,
  invocation : PublicationContract,
  source : CapturedEffectSourceArtifact,
  captured : PublicationContract,
  store_authority_cid : String,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  let matches = if captured_effect_source_context_matches(
      source, captured, preview, invocation, member_index, store_authority_cid, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    true
  } else {
    match
      admit_captured_effect_source_from_capture(
        preview,
        member_index,
        invocation,
        source.artifact,
        captured,
        store_authority_cid,
        max_wire_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(expected) =>
        expected.effect_id == source.effect_id &&
        expected.holding_cid == source.holding_cid
      Err(_) => false
    }
  }
  guard matches &&
    @json.object_field(captured.value, "effect_context") is Some(context) &&
    @json.object_field(context, "effect_source_local_inventory")
    is Some(inventory) &&
    @json.object_field(inventory, source.effect_id) is Some(local_value) &&
    admitted_nested_local_contract(
      local_value, "artifact", "result_artifact", max_wire_bytes, max_nodes, max_depth,
    )
    is Some(result) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_result"))
  }
  Ok(result)
}

///|
// The ordered seven-field Local Source body shared by exact measurement and
// final materialization. All children belong to the current source admission.
fn emit_captured_local_effect_source(
  writer : @encode.Writer,
  definition : @json.CanonicalValue,
  invocation : @json.CanonicalValue,
  manifest : @json.CanonicalValue,
  artifact : PublicationContract,
  derivation : PublicationContract,
  ordering : PublicationContract,
  retention : PublicationContract,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_ordered_object(writer)
  @encode.ordered_key(writer, "artifact")
  @json.emit_value(artifact.value, writer)
  @encode.ordered_key(writer, "definition")
  @json.emit_value(definition, writer)
  @encode.ordered_key(writer, "derivation")
  @json.emit_value(derivation.value, writer)
  @encode.ordered_key(writer, "invocation")
  @json.emit_value(invocation, writer)
  @encode.ordered_key(writer, "manifest")
  @json.emit_value(manifest, writer)
  @encode.ordered_key(writer, "ordering")
  @json.emit_value(ordering.value, writer)
  @encode.ordered_key(writer, "retention")
  @json.emit_value(retention.value, writer)
  @encode.end_object(writer)
}

///|
// Current Local Source construction funds the grammar before taking the same
// parser that performed the Unicode preflight. Its access to prior successfully
// decoded views is retained through origin-owned temporary workspace.
fn parse_captured_local_source_input(
  wire : String,
  limits : @source.ParseLimits,
  field : String,
  prior : EffectPreviewIdentityConstructionInventory,
  fund : ((EffectPreviewIdentityConstructionInventory) -> Bool)?,
) -> Result[
  (@json.CanonicalValue, EffectPreviewIdentityConstructionInventory),
  CapturedLocalEffectSourceIssue,
] {
  let invalid = InvalidLocalContract(field)
  if limits.max_input_bytes < 1 || limits.max_nodes < 1 || limits.max_depth < 1 {
    return Err(invalid)
  }
  let controls = @source.json_source_preflight_control_extent()
  let preflight : EffectPreviewIdentityConstructionInventory = {
    record_headers: controls.record_headers,
    reference_slots: controls.reference_slots,
    scalar_words: controls.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  if fund is Some(admit) {
    guard publication_inventory_add(prior, preflight) is Some(peak) &&
      admit(peak) else {
      return Err(invalid)
    }
  }
  let original = match @source.start_json_source_preflight(wire, limits) {
    Ok(original) => original
    Err(_) => return Err(invalid)
  }
  defer @source.cancel_json_source_preflight(original)
  let scanned = while true {
    match @source.advance_json_source_preflight(original, 4096) {
      Ok(@source.JsonSourceReady(geometry, ..)) => break geometry
      Ok(@source.JsonSourceContinue(..)) => ()
      _ => return Err(invalid)
    }
  } nobreak {
    return Err(invalid)
  }
  let mut kept = prior
  if fund is Some(admit) {
    let geometry : @encode.EncodingConstructionGeometry = {
      bytes: scanned.input_bytes,
      nodes: scanned.node_upper,
      depth: Int::max(1, scanned.depth_upper),
      arrays: scanned.arrays,
      objects: scanned.objects,
      fields: scanned.fields,
      largest_object: scanned.fields,
      strings: Int::min(scanned.quoted_tokens, scanned.node_upper),
      text_units: scanned.input_utf16_units,
    }
    guard publication_local_source_parse_inventory(geometry)
      is Some((retained, workspace)) &&
      publication_inventory_add(prior, retained) is Some(prefix) &&
      publication_inventory_add(preflight, workspace) is Some(active) &&
      publication_inventory_add(prefix, active) is Some(peak) &&
      admit(peak) else {
      return Err(invalid)
    }
    kept = prefix
  }
  let parser = match @source.take_json_source_parser(original) {
    Ok(parser) => parser
    Err(_) => return Err(invalid)
  }
  defer @source.cancel_json_parse(parser)
  let parsed = while true {
    match @source.advance_json_parse(parser, 4096) {
      Ok(@source.JsonParseComplete(parsed, ..)) => break parsed
      Ok(@source.JsonParseContinue(..)) => ()
      _ => return Err(invalid)
    }
  } nobreak {
    return Err(invalid)
  }
  let value = @json.from_source(
    parsed.node,
    limits.max_nodes,
    limits.max_depth,
    limits.max_input_bytes,
  ) catch {
    _ => return Err(invalid)
  }
  Ok((value, kept))
}

///|
pub fn admit_captured_local_effect_source(
  source : CapturedEffectSourceArtifact,
  definition_wire : String,
  invocation_wire : String,
  manifest_wire : String,
  artifact : PublicationContract,
  derivation : PublicationContract,
  ordering : PublicationContract,
  retention : PublicationContract,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
  funding? : ((
    EffectPreviewIdentityConstructionInventory,
    EffectPreviewIdentityConstructionInventory,
  ) -> Bool)? = None,
) -> Result[CapturedLocalEffectSourceEvidence, CapturedLocalEffectSourceIssue] {
  let empty = publication_local_source_empty_inventory
  let before_input = funding.map(admit => workspace => admit(empty, workspace))
  // The intermediate inputs and emission workspace return together. Their
  // lifetime does not extend through the final parse or strict validation.
  let (wire, measured) = {
    let limits : @source.ParseLimits = {
      max_input_bytes: max_wire_bytes,
      max_nodes,
      max_depth,
    }
    let (definition, prefix) = match
      parse_captured_local_source_input(
        definition_wire, limits, "definition", publication_local_source_empty_inventory,
        before_input,
      ) {
      Ok(decoded) => decoded
      Err(issue) => return Err(issue)
    }
    let (invocation, prefix) = match
      parse_captured_local_source_input(
        invocation_wire, limits, "invocation", prefix, before_input,
      ) {
      Ok(decoded) => decoded
      Err(issue) => return Err(issue)
    }
    let (manifest, prefix) = match
      parse_captured_local_source_input(
        manifest_wire, limits, "manifest", prefix, before_input,
      ) {
      Ok(decoded) => decoded
      Err(issue) => return Err(issue)
    }
    let measured = match funding {
      None => None
      Some(admit) => {
        guard effectful_publication_measurement_construction_inventory(
            max_depth,
          )
          is Some(measurement) &&
          publication_inventory_add(prefix, measurement) is Some(peak) &&
          admit(empty, peak) else {
          return Err(InvalidEncoding)
        }
        let shape = try {
          let measuring = @encode.construction_measuring_writer(
            max_wire_bytes, max_nodes, max_depth,
          )
          emit_captured_local_effect_source(
            measuring, definition, invocation, manifest, artifact, derivation, ordering,
            retention,
          )
          @encode.finish_construction_measurement(measuring)
        } catch {
          _ => return Err(InvalidEncoding)
        }
        guard @encode.text_writer_live_key_inventory(shape.bytes, 0, max_depth)
          is Some(text) &&
          publication_inventory_add(measurement, {
            record_headers: text.record_headers,
            reference_slots: text.reference_slots,
            scalar_words: text.scalar_words,
            owned_utf16_units: text.owned_utf16_units,
            owned_wire_bytes: 0L,
          })
          is Some(writing) &&
          publication_inventory_add(prefix, writing) is Some(peak) &&
          admit(empty, peak) else {
          return Err(InvalidEncoding)
        }
        Some(shape)
      }
    }
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
      _ => return Err(InvalidEncoding)
    }
    emit_captured_local_effect_source(
      writer, definition, invocation, manifest, artifact, derivation, ordering, retention,
    ) catch {
      _ => return Err(InvalidEncoding)
    }
    let wire = @encode.finish(writer) catch { _ => return Err(InvalidEncoding) }
    (wire, measured)
  }
  if funding is Some(admit) {
    guard measured is Some(geometry) &&
      publication_local_source_parse_inventory(geometry)
      is Some((retained_value, parsing)) &&
      publication_inventory_add(retained_value, {
        // The returned evidence borrows effect_id and owns its value.
        record_headers: 1L,
        reference_slots: 2L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      is Some(retained) &&
      publication_inventory_add(parsing, {
        // The exact emitted String is still live during the final parse.
        record_headers: 1L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: geometry.bytes.to_int64(),
        owned_wire_bytes: 0L,
      })
      is Some(peak) &&
      admit(retained, peak) else {
      return Err(InvalidEncoding)
    }
  }
  let value = match
    parse_contract_wire(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(_) => return Err(InvalidEncoding)
  }
  if funding is Some(admit) {
    guard effectful_publication_measurement_construction_inventory(max_depth)
      is Some(measurement) &&
      admit(empty, measurement) &&
      publication_local_source_member_validation_inventory(
        source.artifact.value,
        value,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Some(validating) &&
      admit(empty, validating) else {
      return Err(InvalidEncoding)
    }
  }
  match
    validate_captured_local_effect_source_value(
      value,
      source.artifact,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  Ok({ effect_id: source.effect_id, value, })
}

///|
pub fn captured_local_effect_source_json(
  evidence : CapturedLocalEffectSourceEvidence,
  max_wire_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> String? {
  canonical_value_wire(evidence.value, max_wire_bytes, max_nodes, max_depth)
}

///|
/// Count the original admitted tree without recreating its canonical wire.
/// The awaiting Capture owns this complete tree until it transfers or closes.
pub fn captured_local_effect_source_representation_extent(
  evidence : CapturedLocalEffectSourceEvidence,
  max_nodes : Int,
  max_depth : Int,
  max_utf16_units : Int,
) -> @json.CanonicalRepresentationExtent? {
  match
    @json.representation_extent(
      evidence.value,
      max_nodes,
      max_depth,
      max_utf16_units,
    ) {
    Ok(extent) => Some(extent)
    Err(_) => None
  }
}
