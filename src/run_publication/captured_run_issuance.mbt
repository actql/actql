///|
/// Exact logical rows and field order for one Result occurrence captured from
/// the same immutable export that issued its Result Artifact. This is private
/// Run evidence, not a caller-authored replacement for a retained Result.
struct CapturedResultSnapshot {
  name : String
  definition : PublicationContract
  artifact : PublicationContract
  rows : @json.CanonicalValue
  fields : Array[String]
  // Exact bare-row extent from the original successful logical hash.
  row_wire_bytes : Int32
  row_nodes : Int32
  row_depth : Int32
}

///|
/// A private Effect-source artifact and an independent Store holding. The
/// artifact describes the checked Stage Result, not a published Program
/// Result. Store availability is checked separately at publication commit.
struct CapturedEffectSourceArtifact {
  effect_id : String
  artifact : PublicationContract
  holding_cid : String
  context_binding : CapturedEffectSourceContext?
}

///|
// Only the two whole-context admission entrances may issue this immutable
// association. It borrows exact originals, never an availability verdict.
priv struct CapturedEffectSourceContext {
  captured : PublicationContract
  preview : EffectPreviewIdentity
  invocation : PublicationContract
  artifact : PublicationContract
  store_authority_cid : String
  member_index : Int32
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
pub fn captured_effect_source_holding_cid(
  source : CapturedEffectSourceArtifact,
) -> String {
  source.holding_cid
}

///|
pub fn captured_effect_source_artifact_cid(
  source : CapturedEffectSourceArtifact,
) -> String {
  source.artifact.identity
}

///|
pub fn captured_effect_source_store_authority_cid(
  source : CapturedEffectSourceArtifact,
) -> String {
  contract_string(source.artifact, "store_authority_cid").unwrap()
}

///|
/// Compare facts established by one completed export across the local
/// semantic Artifact and the Run-bound physical Effect source. The caller
/// must also prove that the local Artifact has the exact checked owner.
pub fn captured_effect_source_matches_result_facts(
  source : CapturedEffectSourceArtifact,
  result : PublicationContract,
  result_name : String,
) -> Bool {
  effect_source_contract_matches_result_facts(
    source.artifact,
    result,
    result_name,
  )
}

///|
fn effect_source_contract_matches_result_facts(
  physical : PublicationContract,
  result : PublicationContract,
  result_name : String,
) -> Bool {
  effect_source_contract_matches_relation_facts(
    physical,
    result,
    Result(result_name),
  )
}

///|
/// Match semantic export facts only in the private Table input namespace.
/// A matching name or content in the ordinary Result namespace is insufficient.
pub fn captured_effect_source_matches_table_input_facts(
  source : CapturedEffectSourceArtifact,
  artifact : PublicationContract,
  table_input : String,
) -> Bool {
  effect_source_contract_matches_relation_facts(
    source.artifact,
    artifact,
    TableInput(table_input),
  )
}

///|
fn effect_source_contract_matches_relation_facts(
  physical : PublicationContract,
  result : PublicationContract,
  source : EffectPreviewRelationSource,
) -> Bool {
  if physical.name != "effect_source_artifact" ||
    result.name != "result_artifact" ||
    effect_source_artifact_relation_source(physical) != Some(source) ||
    contract_string(physical, "actual_completeness") != Some("complete") ||
    contract_string(result, "actual_completeness") != Some("complete") {
    return false
  }
  for
    field in [
      "logical_result_cid", "result_schema_cid", "effective_data_policy_cid", "effective_retention_policy_cid",
    ] {
    if contract_string(physical, field) != contract_string(result, field) {
      return false
    }
  }
  contract_count(physical, "actual_row_count") ==
  contract_count(result, "actual_row_count")
}

///|
/// One admitted source-state update staged by the captured observation. It is
/// embedded only after its ObservationSet and checkpoint value identity agree.
struct PendingSourceStateAdvance {
  value : @json.CanonicalValue
}

///|
#derive(Eq, Debug)
pub(all) enum CapturedRunIssuanceIssue {
  CaptureIssuanceWrongContract(String)
  CaptureIssuanceReferenceMismatch(String)
  CaptureIssuanceInventoryMismatch(String)
  CaptureIssuanceInvalidRows(String)
  CaptureIssuanceInvalidFields(String)
  CaptureIssuanceInvalidSourceAdvance
  CaptureIssuanceEncoding
  CaptureIssuanceContract(PublicationContractIssue)
  CaptureIssuanceChain(RunEvidenceChainIssue)
}

///|
fn captured_relation_cid(
  rows : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> String? {
  let writer = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return None
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "sort")
    @encode.string_value(writer, "relation")
    @encode.key(writer, "value")
    @json.emit_value(rows, writer)
    @encode.end_object(writer)
    let (digest, _, _) = @encode.finish_hash_usage(writer)
    Some("sha256:" + digest)
  } catch {
    _ => None
  }
}

///|
fn captured_fields_valid(
  rows : Array[@json.CanonicalValue],
  fields : Array[String],
) -> Bool {
  guard captured_canonical_fields(fields) is Some(expected) else {
    return false
  }
  rows.all(row => captured_row_fields_match(row, expected))
}

///|
fn captured_canonical_fields(fields : Array[String]) -> Array[String]? {
  let expected = fields.copy()
  expected.sort_by(@canonical.compare_utf16)
  let mut previous = None
  for field in expected {
    guard !field.is_empty() &&
      previous != Some(field) &&
      @canonical.normalize_nfc_lf(field) is Ok(normalized) &&
      normalized == field else {
      return None
    }
    previous = Some(field)
  }
  Some(expected)
}

///|
fn captured_row_fields_match(
  row : @json.CanonicalValue,
  expected : Array[String],
) -> Bool {
  guard row is @json.Object(fields) &&
    @json.array_count(fields) == expected.length() else {
    return false
  }
  for index, name in expected {
    guard @json.array_at(fields, index) is Some((actual, _)) && actual == name else {
      return false
    }
  }
  true
}

///|
// The caller lends one original canonical row array in bounded physical
// windows. Retain only its field inventory, partial frame and hash.
fn[E] inspect_stored_captured_rows(
  fields : Array[String],
  byte_count : Int64,
  row_count : Int64,
  max_row_bytes : Int32,
  max_frame_bytes : Int32,
  max_depth : Int32,
  read : () -> Result[Bytes?, E],
  emit : (Bytes) -> Unit raise @sha.HashFailure,
) -> Result[String, StoredPublicationReadIssue[E]] {
  guard captured_canonical_fields(fields) is Some(expected) else {
    return Err(References)
  }
  let frames = match
    prepare_growing_durable_result_row_frames(
      byte_count, row_count, max_row_bytes, max_depth, max_frame_bytes,
    ) {
    Ok(frames) => { ..frames, separating_whitespace: true, }
    Err(_) => return Err(Bounds)
  }
  defer cancel_durable_result_row_frames(frames)
  let hash = @sha.hasher()
  let mut emitted = 0L
  let mut previous : (String, Bytes)? = None
  fn append(bytes : Bytes) -> Unit raise @sha.HashFailure {
    @sha.update(hash, bytes)
    emit(bytes)
  }
  try {
    @sha.update(hash, b"{\"sort\":\"relation\",\"value\":")
    append(b"[")
    while true {
      let block = match read() {
        Ok(Some(block)) if !block.is_empty() => block
        Ok(Some(_)) => return Err(References)
        Ok(None) => break
        Err(issue) => return Err(Read(issue))
      }
      let rows = match
        durable_result_row_frame_growth(frames, block.length())
        .bind(size => grow_durable_result_row_frame_buffer(frames, size))
        .bind(_ => feed_durable_result_row_frames(frames, block)) {
        Ok(rows) => rows
        Err(_) => return Err(References)
      }
      for row in rows {
        let canonical = if previous is Some((original, canonical)) &&
          row == original {
          canonical
        } else {
          guard parse_contract_wire(
              row,
              max_row_bytes,
              max_row_bytes,
              max_depth,
              data_keys=true,
            )
            is Ok(value) &&
            captured_row_fields_match(value, expected) else {
            return Err(References)
          }
          let wire = @json.stringify_value(
            value, max_row_bytes, max_row_bytes, max_depth,
          )
          let canonical = @utf8.encode(wire)
          previous = Some((row, canonical))
          canonical
        }
        if emitted > 0L {
          append(b",")
        }
        append(canonical)
        emitted += 1L
      }
    }
    guard finish_durable_result_row_frames(frames) is Ok(summary) &&
      summary.bytes == byte_count &&
      summary.rows == row_count else {
      return Err(References)
    }
    append(b"]")
    @sha.update(hash, b"}")
    Ok("sha256:" + @sha.finish_hex(hash))
  } catch {
    _ => Err(Bounds)
  }
}

///|
/// Inspect a bounded, canonical ordered-row payload at its physical holder.
/// This establishes a logical Relation CID from bytes; the caller must still
/// bind the checked fields, schema, Result Definition and Store custody before
/// issuing any publication or read grant.
pub fn inspect_canonical_result_rows(
  rows_wire : String,
  fields : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, Int32), CapturedRunIssuanceIssue] {
  let rows = match
    parse_contract_wire(
      rows_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(CaptureIssuanceInvalidRows("payload"))
  }
  guard rows is @json.Array(frozen) else {
    return Err(CaptureIssuanceInvalidRows("payload"))
  }
  let row_values = @json.array_values(frozen)
  let canonical = @json.stringify_value(
    rows, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(CaptureIssuanceEncoding)
  }
  if canonical != rows_wire {
    return Err(CaptureIssuanceInvalidRows("payload"))
  }
  if !captured_fields_valid(row_values, fields) {
    return Err(CaptureIssuanceInvalidFields("payload"))
  }
  guard captured_relation_cid(rows, max_wire_bytes, max_nodes, max_depth)
    is Some(logical_cid) else {
    return Err(CaptureIssuanceEncoding)
  }
  Ok((logical_cid, row_values.length()))
}

///|
/// Admit the exact canonical row array produced by a checked Result export.
/// The logical Relation CID and row count must equal the already issued
/// Artifact, so arbitrary JSON cannot become Captured Run evidence.
pub fn admit_captured_result_snapshot(
  definition : PublicationContract,
  artifact : PublicationContract,
  rows_wire : String,
  fields : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] {
  // Explicit synchronous callers drain the same owner; environments poll it.
  finish_captured_result_snapshot_preparation(
    start_captured_result_snapshot(
      definition, artifact, rows_wire, fields, max_wire_bytes, max_nodes, max_depth,
      2147483647,
    ),
  )
}

///|
pub fn admit_captured_result_snapshot_from_view(
  definition : PublicationContract,
  artifact : PublicationContract,
  rows_wire : String,
  fields : ArrayView[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] {
  finish_captured_result_snapshot_preparation(
    start_captured_result_snapshot_selected(
      definition,
      artifact,
      rows_wire,
      FieldView(fields),
      max_wire_bytes,
      max_nodes,
      max_depth,
      2147483647,
    ),
  )
}

///|
fn finish_captured_result_snapshot_preparation(
  selected : Result[CapturedResultSnapshotPreparation, CapturedRunIssuanceIssue],
) -> Result[CapturedResultSnapshot, CapturedRunIssuanceIssue] {
  let preparation = match selected {
    Ok(preparation) => preparation
    Err(issue) => return Err(issue)
  }
  while true {
    match preparation.advance(64) {
      Err(issue) => return Err(issue)
      Ok((true, _)) => return preparation.finish()
      Ok((false, _)) => ()
    }
  } nobreak {
    Err(CaptureIssuanceEncoding)
  }
}

///|
/// Bind one retained Stage Result artifact to the exact Preview member. This
/// admission does not turn a caller-supplied CID into physical Store custody.
pub fn admit_captured_effect_source_artifact(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  invocation : PublicationContract,
  artifact : PublicationContract,
  store_authority_cid : String,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  admit_captured_effect_source_binding(
    preview,
    member_index,
    invocation,
    artifact,
    artifact.identity,
    store_authority_cid,
  )
}

///|
/// A Preview may name the checked semantic Result Artifact while its private
/// holding retains the Run-bound physical Effect-source Artifact. Their exact
/// logical content/schema/measurement must agree; a matching CID is not custody.
pub fn admit_captured_effect_source_from_result(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  invocation : PublicationContract,
  artifact : PublicationContract,
  result : PublicationContract,
  store_authority_cid : String,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  guard effect_preview_member_source_result(preview, member_index) is Some(name) &&
    effect_source_contract_matches_result_facts(artifact, result, name) else {
    return Err(
      CaptureIssuanceReferenceMismatch("effect_source_result_artifact"),
    )
  }
  admit_captured_effect_source_binding(
    preview,
    member_index,
    invocation,
    artifact,
    result.identity,
    store_authority_cid,
  )
}

///|
/// The private semantic Artifact is admitted under its checked producer and
/// owner by the Host. This binding preserves the typed Preview source and all
/// export facts; it is not proof of durable capture or current Store custody.
pub fn admit_captured_effect_source_from_table_input(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  invocation : PublicationContract,
  artifact : PublicationContract,
  table_artifact : PublicationContract,
  store_authority_cid : String,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  guard effect_preview_member_source_table_input(preview, member_index)
    is Some(name) &&
    effect_source_contract_matches_relation_facts(
      artifact,
      table_artifact,
      TableInput(name),
    ) else {
    return Err(
      CaptureIssuanceReferenceMismatch("effect_source_table_input_artifact"),
    )
  }
  admit_captured_effect_source_binding(
    preview,
    member_index,
    invocation,
    artifact,
    table_artifact.identity,
    store_authority_cid,
  )
}

///|
fn admit_captured_effect_source_binding(
  preview : EffectPreviewIdentity,
  member_index : Int32,
  invocation : PublicationContract,
  artifact : PublicationContract,
  preview_artifact_cid : String,
  store_authority_cid : String,
  context_binding~ : CapturedEffectSourceContext? = None,
) -> Result[CapturedEffectSourceArtifact, CapturedRunIssuanceIssue] {
  guard effect_preview_member_effect_id(preview, member_index)
    is Some(effect_id) &&
    effect_preview_member_relation_source(preview, member_index) is Some(source) &&
    effect_preview_member_source_binding_cid(preview, member_index)
    is Some(source_binding_cid) &&
    effect_preview_member_result_artifact_cid(preview, member_index)
    is Some(artifact_cid) else {
    return Err(CaptureIssuanceInventoryMismatch("effect_source_artifacts"))
  }
  if invocation.name != "run_invocation" ||
    artifact.name != "effect_source_artifact" ||
    preview_artifact_cid != artifact_cid ||
    contract_string(artifact, "store_authority_cid") !=
    Some(store_authority_cid) ||
    effect_source_artifact_relation_source(artifact) != Some(source) ||
    contract_string(artifact, "source_binding_cid") != Some(source_binding_cid) ||
    contract_string(artifact, "invocation_cid") != Some(invocation.identity) {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_artifact"))
  }
  guard effect_source_artifact_holding_cid(
      artifact,
      effect_id,
      preview.run_identity_cid,
      store_authority_cid,
    )
    is Some(holding_cid) else {
    return Err(CaptureIssuanceReferenceMismatch("effect_source_holding"))
  }
  Ok({ effect_id, artifact, holding_cid, context_binding, })
}

///|
/// Admit one exact pending checkpoint update. This does not commit source
/// state; it only fixes the evidence later consumed by the source-state CAS.
pub fn admit_pending_source_state_advance(
  complete_wire : String,
  observation : RunEvidenceValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PendingSourceStateAdvance, CapturedRunIssuanceIssue] {
  if observation.name != "observation_set" {
    return Err(CaptureIssuanceWrongContract("observation_set"))
  }
  let value = match
    parse_contract_wire(complete_wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(_) => return Err(CaptureIssuanceInvalidSourceAdvance)
  }
  let canonical = @json.stringify_value(
    value, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(CaptureIssuanceEncoding)
  }
  if canonical != complete_wire {
    return Err(CaptureIssuanceInvalidSourceAdvance)
  }
  guard object_fields(value) is Ok(fields) && fields.length() == 6 else {
    return Err(CaptureIssuanceInvalidSourceAdvance)
  }
  for
    field in [
      "requirement_cid", "checkpoint_contract_cid", "next_checkpoint_value_cid",
      "observation_set_cid",
    ] {
    guard optional_string(@json.object_field(value, field)) is Some(cid) &&
      valid_contract_cid(cid) else {
      return Err(CaptureIssuanceInvalidSourceAdvance)
    }
  }
  guard @json.object_field(value, "previous_generation")
    is Some(previous_generation) &&
    valid_safe_count(previous_generation) &&
    @json.object_field(value, "next_checkpoint_value") is Some(next_value) else {
    return Err(CaptureIssuanceInvalidSourceAdvance)
  }
  let expected = @json.cid_value(
    next_value, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(CaptureIssuanceEncoding)
  }
  if optional_string(@json.object_field(value, "next_checkpoint_value_cid")) !=
    Some(expected) ||
    optional_string(@json.object_field(value, "observation_set_cid")) !=
    Some(observation.identity) {
    return Err(CaptureIssuanceReferenceMismatch("source_state_advance"))
  }
  Ok({ value, })
}

///|
/// Issue a private Effect-free Captured Run from exact Result snapshots and
/// admitted evidence. The issuer never accepts a preassembled Effect context.
pub fn issue_effect_free_captured_run(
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
  content_generations~ : Array[BoundContentGeneration] = [],
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  issue_captured_computation_run(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    [],
    [],
    advances,
    authoring,
    models,
    None,
    [],
    max_wire_bytes,
    max_nodes,
    max_depth,
    content_generations~,
  )
}

///|
/// Issue the Effectful computation capture without claiming apply authority.
/// Plan values are bounded context observations; the physical Plan payload
/// still requires an exact checked output proof before any mutation.
pub fn issue_effectful_captured_run(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  sources : Array[CapturedEffectSourceArtifact],
  local_sources : Array[CapturedLocalEffectSourceEvidence],
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  preview : EffectPreviewIdentity,
  plan_values : Array[(String, String)],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  dependency_inventory~ : CapturedEffectDependencyInventory? = None,
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  issue_captured_computation_run(
    run_definition,
    invocation,
    definitions,
    artifacts,
    manifest,
    receipt,
    snapshots,
    sources,
    local_sources,
    advances,
    authoring,
    models,
    Some(preview),
    plan_values,
    max_wire_bytes,
    max_nodes,
    max_depth,
    dependency_inventory~,
  )
}

///|
fn prepare_captured_effect_sources(
  inputs : CapturedRunIssuanceInputs,
) -> Result[
  (
    Array[CapturedEffectSourceArtifact],
    Array[CapturedLocalEffectSourceEvidence],
  ),
  CapturedRunIssuanceIssue,
] {
  let {
    sources,
    local_sources,
    preview,
    max_wire_bytes,
    max_nodes,
    max_depth,
    ..
  } = inputs
  let ordered_sources = sources.copy()
  ordered_sources.sort_by((left, right) => {
    @canonical.compare_utf16(left.effect_id, right.effect_id)
  })
  let ordered_local_sources = local_sources.copy()
  ordered_local_sources.sort_by((left, right) => {
    @canonical.compare_utf16(left.effect_id, right.effect_id)
  })
  if ordered_sources.length() != ordered_local_sources.length() {
    return Err(
      CaptureIssuanceInventoryMismatch("effect_source_local_inventory"),
    )
  }
  for index in 0..<ordered_sources.length() {
    if (
        index > 0 &&
        ordered_sources[index - 1].effect_id == ordered_sources[index].effect_id
      ) ||
      ordered_sources[index].effect_id != ordered_local_sources[index].effect_id ||
      validate_captured_local_effect_source_value(
        ordered_local_sources[index].value,
        ordered_sources[index].artifact,
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Err(_) {
      return Err(
        CaptureIssuanceInventoryMismatch("effect_source_local_inventory"),
      )
    }
  }
  let mut expected_source_count = 0
  match preview {
    None =>
      if !ordered_sources.is_empty() {
        return Err(CaptureIssuanceInventoryMismatch("effect_source_artifacts"))
      }
    Some(identity) => {
      for index in 0..<identity.member_effect_ids.length() {
        if effect_preview_member_relation_source(identity, index) is Some(_) {
          expected_source_count += 1
          let position = captured_source_position(
            ordered_sources,
            identity.member_effect_ids[index],
          )
          if position is None ||
            !captured_local_effect_source_preview_facts_match(
              identity,
              index,
              ordered_sources[position.unwrap()].artifact,
              ordered_local_sources[position.unwrap()].value,
            ) {
            return Err(
              CaptureIssuanceInventoryMismatch("effect_source_artifacts"),
            )
          }
        }
      }
      if ordered_sources.length() != expected_source_count {
        return Err(CaptureIssuanceInventoryMismatch("effect_source_artifacts"))
      }
    }
  }
  Ok((ordered_sources, ordered_local_sources))
}

///|
fn prepare_captured_context_inputs(
  inputs : CapturedRunIssuanceInputs,
  ordered_snapshots : Array[CapturedResultSnapshot],
  ordered_sources : Array[CapturedEffectSourceArtifact],
  ordered_local_sources : Array[CapturedLocalEffectSourceEvidence],
  ordered_models : Array[RunEvidenceValue],
  work~ : ((Int32) -> Bool)? = None,
) -> Result[EffectContextInputs, CapturedRunIssuanceIssue] {
  let {
    advances,
    authoring,
    preview,
    plan_values,
    max_wire_bytes,
    max_nodes,
    max_depth,
    dependency_inventory,
    ..
  } = inputs
  let plans : Array[(String, @json.CanonicalValue)] = []
  let members : Map[String, Int32] = Map([])
  let seen : Map[String, Bool] = Map([])
  if preview is Some(identity) {
    for index in 0..<identity.member_effect_ids.length() {
      let name = identity.member_effect_ids[index]
      if !captured_issuance_work(work, name.length().to_int64() + 1L) {
        return Err(CaptureIssuanceEncoding)
      }
      if members.contains(name) {
        return Err(CaptureIssuanceInventoryMismatch("effect_plans"))
      }
      members[name] = index
    }
  }
  for (name, wire) in plan_values {
    if !captured_issuance_work(
        work,
        8L * wire.length().to_int64() + name.length().to_int64() + 1L,
      ) {
      return Err(CaptureIssuanceEncoding)
    }
    guard preview is Some(identity) && members.get(name) is Some(index) else {
      return Err(CaptureIssuanceInventoryMismatch("effect_plans"))
    }
    if identity.member_effect_plan_cids[index] is None || seen.contains(name) {
      return Err(CaptureIssuanceInventoryMismatch("effect_plans"))
    }
    seen[name] = true
    let value = match
      parse_contract_wire(wire, max_wire_bytes, max_nodes, max_depth) {
      Ok(value) => value
      Err(_) => return Err(CaptureIssuanceInvalidRows("effect_plans"))
    }
    plans.push((name, value))
  }
  if preview is Some(identity) {
    let mut expected_plans = 0
    for cid in identity.member_effect_plan_cids {
      if cid is Some(_) {
        expected_plans += 1
      }
    }
    if identity.member_effect_ids.is_empty() || expected_plans != plans.length() {
      return Err(CaptureIssuanceInventoryMismatch("effect_plans"))
    }
  }
  let mut levels = 0L
  let mut width = plans.length()
  while width > 1 {
    levels += 1L
    width = width / 2 + width % 2
  }
  for (name, _) in plans {
    if !captured_issuance_work(
        work,
        2L * levels * name.length().to_int64() + 1L,
      ) {
      return Err(CaptureIssuanceEncoding)
    }
  }
  plans.sort_by(fn(left, right) { @canonical.compare_utf16(left.0, right.0) })
  let dependencies = match dependency_inventory {
    Some(value) => {
      if !captured_effect_dependency_sources_match(
          ordered_local_sources, value, max_wire_bytes, max_nodes, max_depth,
        ) {
        return Err(
          CaptureIssuanceInventoryMismatch("effect_dependency_inventory"),
        )
      }
      value
    }
    None =>
      match
        admit_effect_context_dependencies(
          ordered_local_sources.map(source => source.value),
          match dependency_inventory {
            Some(value) => value.wire
            None => "[]"
          },
          max_wire_bytes,
          max_nodes,
          max_depth,
        ) {
        Ok(value) => value
        Err(_) =>
          return Err(
            CaptureIssuanceInventoryMismatch("effect_dependency_inventory"),
          )
      }
  }
  Ok({
    snapshots: ordered_snapshots,
    sources: ordered_sources,
    local_sources: ordered_local_sources,
    dependencies,
    advances,
    authoring,
    models: ordered_models,
    content_generations: inputs.content_generations,
    preview,
    plans,
  })
}

///|
fn issue_captured_computation_run(
  run_definition : PublicationContract,
  invocation : PublicationContract,
  definitions : Array[PublicationContract],
  artifacts : Array[PublicationContract],
  manifest : PublicationContract,
  receipt : PublicationContract,
  snapshots : Array[CapturedResultSnapshot],
  sources : Array[CapturedEffectSourceArtifact],
  local_sources : Array[CapturedLocalEffectSourceEvidence],
  advances : Array[PendingSourceStateAdvance],
  authoring : RunEvidenceValue,
  models : Array[RunEvidenceValue],
  preview : EffectPreviewIdentity?,
  plan_values : Array[(String, String)],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  dependency_inventory~ : CapturedEffectDependencyInventory? = None,
  content_generations~ : Array[BoundContentGeneration] = [],
) -> Result[PublicationContract, CapturedRunIssuanceIssue] {
  let workspace = publication_evidence_workspace(max_nodes)
  let preparation = start_captured_computation_preparation(
    {
      run_definition,
      invocation,
      definitions,
      artifacts,
      manifest,
      receipt,
      snapshots,
      sources,
      local_sources,
      advances,
      authoring,
      models,
      content_generations,
      preview,
      plan_values,
      max_wire_bytes,
      max_nodes,
      max_depth,
      dependency_inventory,
    },
    workspace,
  )
  while true {
    match preparation.advance(256) {
      Err(issue) => return Err(issue)
      Ok((true, _)) => return preparation.finish()
      Ok((false, _)) => ()
    }
  } nobreak {
    Err(CaptureIssuanceEncoding)
  }
}

///|
fn captured_source_position(
  sources : Array[CapturedEffectSourceArtifact],
  name : String,
) -> Int32? {
  let mut lower = 0
  let mut upper = sources.length()
  while lower < upper {
    let middle = lower + (upper - lower) / 2
    let order = @canonical.compare_utf16(sources[middle].effect_id, name)
    if order == 0 {
      return Some(middle)
    }
    if order < 0 {
      lower = middle + 1
    } else {
      upper = middle
    }
  }
  None
}
