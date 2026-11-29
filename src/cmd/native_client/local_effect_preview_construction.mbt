///|
// The caller funds the original draft before encoding. Seal that draft and
// reserve its exact row-key geometry on the same capture operation.
fn LocalNativeMockEffectImportConstruction::prepare_measured_effect_preview(
  construction : Self,
  draft_body : (String, Int, Int, Int),
  binding : (String, String),
  row_count : Int,
  limits : (Int, Int, Int),
  command_only : Bool,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> @publication.AuthoredEffectPreview raise ClientStop {
  let (draft, draft_bytes, draft_nodes, draft_depth) = draft_body
  let (run_cid, authoring_cid) = binding
  let (max_bytes, max_nodes, max_depth) = limits
  let (key_bytes, key_nodes, key_depth) = @effect.effect_dispatch_key_codec_limits()
  // Member/row/digest placeholders use the same 71 ASCII units as their
  // issued CIDs. The emitted shape adds only row_order strings to this
  // draft; row_count is the number of changes already constructed.
  construction
  .prepare_body_result(
    @publication.effect_preview_semantic_authoring_construction_inventory(
      draft_bytes, draft_nodes, draft_depth, row_count, max_bytes, max_nodes,
    ).bind(inventory => {
      @execution.preparation_representation_cost({
        // The authored and later completion carriers stay paid here.
        record_headers: inventory.record_headers + 5L,
        reference_slots: inventory.reference_slots + 7L,
        scalar_words: inventory.scalar_words + 9L,
        owned_utf16_units: inventory.owned_utf16_units +
        draft.length().to_int64(),
        owned_wire_bytes: inventory.owned_wire_bytes,
      }).bind(bytes => @execution.execution_capacity(0L, bytes))
    }),
  )
  .native_effect_proposal_with_cause(report)
  let authored = @publication.prepare_authored_effect_preview(
      draft, run_cid, authoring_cid, max_bytes, max_nodes, max_depth,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewBody(issue))
    .native_effect_proposal_with_cause(report)
  let identity = @publication.authored_effect_preview_identity(authored)
  let capacity = native_effect_preview_dispatch_capacity(
    command_only, identity, key_bytes, key_nodes, key_depth,
  ).native_effect_proposal_with_cause(report)
  construction
  .prepare_body_result(Some(capacity))
  .native_effect_proposal_with_cause(report)
  authored
}

///|
fn prepare_native_effect_preview_keys(
  identity : @publication.EffectPreviewIdentity,
  scope : @effect.LogicalRequestScope,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> (Array[Array[@effect.EffectDispatchKey]], Array[Array[String]]) raise ClientStop {
  let (key_bytes, key_nodes, key_depth) = @effect.effect_dispatch_key_codec_limits()
  let keys : Array[Array[@effect.EffectDispatchKey]] = []
  let key_cids : Array[Array[String]] = []
  for index in 0..<@publication.effect_preview_member_count(identity) {
    let row_keys = []
    let row_cids = []
    for
      row in 0..<@publication.effect_preview_row_count(identity, index).unwrap() {
      let key = @effect.prepare_effect_preview_row_dispatch_key(
          identity, scope, index, row, key_bytes, key_nodes, key_depth,
        )
        .map_err(issue => {
          LocalNativeMockEffectProposalIssue::PreviewDispatch(issue)
        })
        .native_effect_proposal_with_cause(report)
      row_keys.push(key)
      row_cids.push(@effect.effect_dispatch_key_cid(key))
    }
    keys.push(row_keys)
    key_cids.push(row_cids)
  }
  (keys, key_cids)
}

///|
fn LocalNativeMockEffectImportConstruction::complete_measured_effect_preview(
  construction : Self,
  original : @publication.AuthoredEffectPreview,
  key_cids : Array[Array[String]],
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Result[
  (String, @publication.EffectPreviewIdentity),
  @publication.EffectPreviewIdentityIssue,
] raise ClientStop {
  let prepared = @publication.prepare_effect_preview_dispatch_completion(
      original, key_cids,
    )
    .map_err(issue => LocalNativeMockEffectProposalIssue::PreviewBody(issue))
    .native_effect_proposal_with_cause(report)
  construction
  .prepare_body_result(
    native_effect_preview_admission_capacity(prepared, key_cids),
  )
  .native_effect_proposal_with_cause(report)
  @publication.admit_prepared_effect_preview_dispatch(prepared)
}

///|
// Keep both row-key vectors beside one bounded codec and the exact
// correlation geometry of each admitted member.
fn native_effect_preview_dispatch_capacity(
  command_only : Bool,
  preview : @publication.EffectPreviewIdentity,
  max_key_bytes : Int,
  max_key_nodes : Int,
  max_key_depth : Int,
) -> Result[@execution.ExecutionCapacity, LocalNativeMockEffectProposalIssue] {
  let members = @publication.effect_preview_member_count(preview)
  let mut rows = 0L
  let mut text = 0L
  let mut new_correlation_workspace = 0L
  let mut largest = 1
  for index in 0..<members {
    let kind = @publication.effect_preview_member_kind(preview, index)
    guard (if command_only {
        kind == Some("command")
      } else {
        kind is Some("create" | "update" | "delete" | "upsert")
      }) &&
      @publication.effect_preview_row_count(preview, index) is Some(count) else {
      return Err(PreviewDispatch(InvalidRowKey))
    }
    rows += count.to_int64()
    if command_only && count > 1 {
      // Multiple rows in one collection share a target. The existing key
      // issuer instead wraps each admitted row CID in canonical quotes.
      let units = @effect.effect_command_dispatch_correlation_retained_units()
      if units > max_key_bytes.to_int64() {
        return Err(PreviewDispatch(InvalidRowKey))
      }
      largest = Int::max(largest, units.to_int())
      text += count.to_int64() * units
      new_correlation_workspace = @effect.effect_command_dispatch_correlation_workspace_units()
      continue
    }
    for row in 0..<count {
      guard @publication.effect_preview_row_correlation_wire(
          preview, index, row,
        )
        is Some(correlation) &&
        @scalar.admit_utf8_length(correlation, max_key_bytes) is Ok(bytes) &&
        bytes > 0 else {
        return Err(PreviewDispatch(InvalidRowKey))
      }
      largest = Int::max(largest, bytes)
      text += correlation.length().to_int64()
    }
  }
  let nodes = Int::min(largest, max_key_nodes)
  let depth = Int::min(nodes, max_key_depth)
  let levels = depth.to_int64()
  let arrays = members.to_int64() + 1L
  let slots = members.to_int64() + rows
  // The dispatch wrapper opens one unordered object of four fields.
  // Its canonical correlation uses ordered objects and a growing parent
  // stack, with one cursor and one parent variant per open container.
  let stack = @shape.collection_construction_extent({
    // Keep both completion carriers' control allowance beside the codec.
    records: 9L + 2L * levels,
    record_references: 15L + 2L * levels,
    record_words: 17L + 2L * levels,
    reference_arrays: 1L,
    reference_items: levels,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  })
  guard @execution.preparation_array_representation(arrays, slots, true)
    is Some(vectors) &&
    @execution.preparation_representation_cost({
      ..vectors,
      record_headers: vectors.record_headers + 3L * rows,
      reference_slots: vectors.reference_slots + 4L * rows,
      owned_utf16_units: text + 71L * rows,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost(vectors)
    is Some(temporary_vectors) &&
    @local_values.installed_effect_contract_response_construction_capacity(
      largest, nodes, depth,
    )
    is Some(parser) &&
    @encode.hash_writer_live_key_inventory(4, depth + 1) is Some(hash) &&
    stack is Some(stack) &&
    @execution.preparation_representation_cost({
      record_headers: hash.record_headers + stack.record_headers,
      reference_slots: hash.reference_slots + stack.reference_slots,
      scalar_words: hash.scalar_words + stack.scalar_words,
      owned_utf16_units: hash.owned_utf16_units + new_correlation_workspace,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(hash_workspace) &&
    @execution.checked_preparation_add_product(retained, temporary_vectors, 1L)
    .bind(bytes => {
      @execution.checked_preparation_add_product(
        bytes,
        @execution.execution_capacity_execution_bytes(parser),
        1L,
      )
    })
    .bind(bytes => {
      @execution.checked_preparation_add_product(bytes, hash_workspace, 1L)
    })
    .bind(bytes => @execution.execution_capacity(retained, bytes))
    is Some(capacity) else {
    return Err(Managed(InsufficientCapacity))
  }
  Ok(capacity)
}

///|
// The emitter and its parsed semantic tree have returned. The completed wire
// and the caller's CID-only vectors can still coexist with the full validator.
// The original warm basis continues to own the authored and returned Preview
// representations; this quote independently covers the validator's peak.
fn native_effect_preview_admission_capacity(
  prepared : @publication.PreparedEffectPreviewDispatch,
  keys : Array[Array[String]],
) -> @execution.ExecutionCapacity? {
  let (bytes, nodes, depth) = @publication.prepared_effect_preview_dispatch_usage(
    prepared,
  )
  let members = keys.length().to_int64()
  let mut slots = members
  for row_keys in keys {
    slots += row_keys.length().to_int64()
  }
  guard @publication.effect_preview_identity_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(admission) &&
    @execution.preparation_array_representation(members + 1L, slots, true)
    is Some(vectors) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: admission.record_headers + vectors.record_headers + 6L,
    reference_slots: admission.reference_slots + vectors.reference_slots + 7L,
    scalar_words: admission.scalar_words + vectors.scalar_words + 9L,
    owned_utf16_units: admission.owned_utf16_units + bytes.to_int64(),
    owned_wire_bytes: admission.owned_wire_bytes,
  }).bind(bytes => @execution.execution_capacity(0L, bytes))
}
