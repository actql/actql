///|
/// The selected standard Effect constructor consumes the SAME native provider
/// capacity and the existing byte-JSON parser/index/key-admission inventory.
/// This is constructor DATA only: Host request/response/secret/failed-child and
/// saved-body controls must still be added to a complete implementation extent.
/// No Source acquisition/capacity/permission is reused or issued here.
pub fn installed_json_effect_request_construction_capacity(
  provider : @execution.ExecutionCapacity,
  max_input_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @execution.ExecutionCapacity? {
  if max_input_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return None
  }
  guard installed_source_response_preserving_workspace(
      max_input_bytes, max_nodes, max_depth,
    )
    is Some(decoded) else {
    return None
  }
  // Same parse_json_bytes_preserving/decode.admit family as the reader's
  // private constructor inventory, NOT its normalizing alternative or its
  // transport/Run allowance. Data-key Preview admission preserves original
  // text; Native/configuration normalization belongs to its own provider.
  // Keep the whole decoding envelope beside retained native values so String
  // backing is never assumed severed merely because the decoder returned.
  // The mapper additionally owns its input JSON String and encoded Bytes.
  guard @execution.compose_preparation_representation([
      decoded,
      {
        record_headers: 2L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: max_input_bytes.to_int64(),
        owned_wire_bytes: max_input_bytes.to_int64(),
      },
    ])
    is Some(retained) &&
    @execution.preparation_execution_capacity({
      retained,
      workspace: {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(json) else {
    return None
  }
  @execution.add_execution_capacity(provider, json)
}

///|
/// SAME byte parser/index/key-normalization construction over an already
/// received response. The original received Bytes remain with the physical
/// child; this does not encode another input String/Bytes or fund transport,
/// credentials, JS projection, saved response custody or their overlap.
pub fn installed_json_effect_response_construction_capacity(
  provider : @execution.ExecutionCapacity,
  max_response_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> @execution.ExecutionCapacity? {
  if max_response_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return None
  }
  guard installed_source_response_workspace(
      max_response_bytes, max_nodes, max_depth,
    )
    is Some(decoded) &&
    @canonical.nfc_lf_construction_scratch_extent(max_response_bytes)
    is Some(scratch) &&
    decoded.record_headers >= scratch.record_headers &&
    decoded.reference_slots >= scratch.reference_slots &&
    decoded.scalar_words >= scratch.scalar_words &&
    decoded.owned_utf16_units >= scratch.owned_utf16_units &&
    @execution.preparation_execution_capacity({
      // Keep every original Source/index/key/output backing. The Unicode
      // Owner alone identifies the scalar arrays and intermediate text that
      // cannot escape its synchronous normalization. Failed construction
      // still retains this SAME complete execution peak until cleanup.
      retained: {
        record_headers: decoded.record_headers - scratch.record_headers,
        reference_slots: decoded.reference_slots - scratch.reference_slots,
        scalar_words: decoded.scalar_words - scratch.scalar_words,
        owned_utf16_units: decoded.owned_utf16_units - scratch.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      workspace: {
        record_headers: scratch.record_headers,
        reference_slots: scratch.reference_slots,
        scalar_words: scratch.scalar_words,
        owned_utf16_units: scratch.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(json) else {
    return None
  }
  @execution.add_execution_capacity(provider, json)
}

///|
// The closed Ledger/PublicationContract codecs return canonical values and
// their bounded wire/identity fields, never Source Nodes or decoder Cursors.
// Their successful canonical wire bounds the complete returned text, including
// normalized keys. Keep a whole span-free tree, another complete wire and the
// Ledger/contract carriers. The public response constructor above also serves
// Cursor consumers and must keep its original larger retained inventory.
// Only this closed contract caller can move the remaining parser/index/key
// families to workspace. The complete old execution/refusal peak is unchanged.
pub fn installed_effect_contract_response_construction_capacity(
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> @execution.ExecutionCapacity? {
  guard installed_json_effect_response_construction_capacity(
      @execution.execution_capacity(0L, 0L).unwrap(),
      bytes,
      nodes,
      depth,
    )
    is Some(peak) &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    @execution.preparation_representation_cost({
      record_headers: tree.record_headers + 3L,
      reference_slots: tree.reference_slots + 24L,
      scalar_words: tree.scalar_words + 8L,
      owned_utf16_units: tree.owned_utf16_units + bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    standard_create_saved_receipt_capacity(bytes, nodes, depth) is Some(family) else {
    return None
  }
  // The original control frame also retains the Receipt/Ledger siblings.
  // Keep its unchanged family floor when deriving nested E-R scratch; treating
  // only this codec's canonical tree as the whole returned family would charge
  // that already retained overlap a second time on every nested entry.
  @execution.execution_capacity(
    Int64::max(retained, @execution.execution_capacity_retained_bytes(family)),
    @execution.execution_capacity_execution_bytes(peak),
  )
}

///|
// Project only a proven span-free Host JSON/semantic capture result. The
// complete old parser/index/key peak stays on failure and construction. Some
// capture callers also retain semantic wire/String projections; preserve the
// old complete text envelope there instead of assuming those aliases retire.
fn installed_host_json_retained_roles(
  peak : @execution.PreparationRepresentationUnits,
  bytes : Int,
  nodes : Int,
  keep_full_text~ : Bool,
) -> (
  @execution.PreparationRepresentationUnits,
  @execution.PreparationRepresentationUnits,
)? {
  guard @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    peak.record_headers >= tree.record_headers &&
    peak.reference_slots >= tree.reference_slots &&
    peak.scalar_words >= tree.scalar_words &&
    peak.owned_utf16_units >= tree.owned_utf16_units else {
    return None
  }
  let text = if keep_full_text {
    peak.owned_utf16_units
  } else {
    tree.owned_utf16_units
  }
  Some(
    (
      {
        record_headers: tree.record_headers,
        reference_slots: tree.reference_slots,
        scalar_words: tree.scalar_words,
        owned_utf16_units: text,
        owned_wire_bytes: peak.owned_wire_bytes,
      },
      {
        record_headers: peak.record_headers - tree.record_headers,
        reference_slots: peak.reference_slots - tree.reference_slots,
        scalar_words: peak.scalar_words - tree.scalar_words,
        owned_utf16_units: peak.owned_utf16_units - text,
        owned_wire_bytes: 0L,
      },
    ),
  )
}

///|
// Proposal/selector JSON is exported by the original checked Core before the
// Host parses it. The returned Host rows and retained semantic wire aliases
// have no Source spans, parser stack or decoder-key maps. Preserve the whole
// original input String/Bytes and full text envelope; move only those proven
// nonescaping structural families from retained to constructor workspace.
fn installed_standard_host_capture_row_capacity(
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> @execution.ExecutionCapacity? {
  guard installed_source_response_preserving_workspace(bytes, nodes, depth)
    is Some(original) &&
    installed_host_json_retained_roles(
      original,
      bytes,
      nodes,
      keep_full_text=true,
    )
    is Some((retained, workspace)) &&
    @execution.compose_preparation_representation([
      retained,
      {
        record_headers: 2L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: bytes.to_int64(),
        owned_wire_bytes: bytes.to_int64(),
      },
    ])
    is Some(retained) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Complete transient decoder inventory for the original writer's next
/// emitted row. Projection outputs need independent retention after decode.
pub fn installed_effect_capture_row_decode_workspace(
  bytes : Int,
  nodes : Int,
  depth : Int,
) -> @execution.ExecutionCapacity? {
  installed_standard_host_capture_row_capacity(bytes, nodes, depth).bind(row => {
    @execution.execution_capacity(
      0L,
      @execution.execution_capacity_execution_bytes(row),
    )
  })
}

///|
/// One checked field-only Mapping row. The input and the returned output
/// Strings have separate owners. This reserves the projected pair array,
/// the in-place-sorted changes array and variants, plus the one synchronous
/// canonical emitter and measuring Writer before either output is measured.
pub fn installed_effect_capture_field_projection_workspace(
  fields : Int,
  depth : Int,
) -> @execution.ExecutionCapacity? {
  if fields < 0 || fields > 2147483645 {
    return None
  }
  let count = fields.to_int64()
  guard @shape.collection_construction_extent({
      // Per field: source pair (2R), changes pair (2R), Projected (1R).
      // Fixed inventory includes the row, sort view/comparator, current
      // Option/Result/tuple controls, and the two closed funding closures.
      records: 12L + 3L * count,
      record_references: 24L + 5L * count,
      record_words: 16L,
      reference_arrays: 2L,
      reference_items: 2L * count,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(projection) &&
    compilation_canonical_emitter_layout(depth) is Some(emitter) &&
    // Nested canonical objects emit ordered keys. Only state/value and
    // the mapped field names can be in unordered writer maps together.
    // Zero output retains scalar spelling/key controls without a row sink.
    @encode.text_writer_live_key_inventory(0, fields + 2, depth)
    is Some(measuring) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: projection.record_headers +
    emitter.record_headers +
    measuring.record_headers,
    reference_slots: projection.reference_slots +
    emitter.reference_slots +
    measuring.reference_slots,
    scalar_words: projection.scalar_words +
    emitter.scalar_words +
    measuring.scalar_words,
    owned_utf16_units: measuring.owned_utf16_units,
    owned_wire_bytes: 0L,
  }).bind(bytes => @execution.execution_capacity(0L, bytes))
}

///|
// The Host parses the SAME native-produced valid JSON String, not an input
// document or a second Source parser. Keep the existing complete literal
// constructor peak as a conservative envelope. Only its returned tree can
// survive the synchronous parse. The original Source tree Owner (including
// spans/Value/Field carriers) also bounds the smaller bare Host JSON result;
// no new shape-price table or VM/GC assertion is introduced here.
fn installed_standard_host_json_output_capacity(
  limits : @source.ParseLimits,
) -> @execution.ExecutionCapacity? {
  guard @source.json_literal_construction_extent(
      limits.max_input_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(peak) &&
    @source.json_tree_retained_construction_extent(
      limits.max_nodes,
      limits.max_nodes - 1,
      limits.max_nodes,
      0,
      limits.max_input_bytes.to_int64(),
      keep_spans=false,
    )
    is Some(tree) &&
    peak.record_headers >= tree.record_headers &&
    peak.reference_slots >= tree.reference_slots &&
    peak.scalar_words >= tree.scalar_words &&
    peak.owned_utf16_units >= tree.owned_utf16_units else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: tree.record_headers,
      reference_slots: tree.reference_slots,
      scalar_words: tree.scalar_words,
      owned_utf16_units: tree.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: peak.record_headers - tree.record_headers,
      reference_slots: peak.reference_slots - tree.reference_slots,
      scalar_words: peak.scalar_words - tree.scalar_words,
      owned_utf16_units: peak.owned_utf16_units - tree.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Compose the SAME native JSON export with its actual Host JSON.parse
/// constructor. Optional byte-JSON input uses the existing indexed decoder
/// inventory; a present output uses the original returned-tree role and borrows the
/// already-owned native String. An absent output is the actual no-native-JSON
/// request phase, not a fabricated empty JSON document or spare allowance.
/// No request/response/secret/transport/failed-child allowance
/// or permission can be inferred from this constructor-only result.
pub fn installed_standard_create_constructor_capacities(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
) -> Result[Array[@execution.ExecutionCapacity], ClientInstalledManagedRunIssue] {
  guard original is Some(entries) &&
    (entries.length() == 2 || entries.length() == 4 || entries.length() == 7) else {
    return Err(Unsupported)
  }
  let capacities = []
  for (native, input, output) in entries {
    let capacity = match
      installed_standard_create_constructor_capacity(native, input, output) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    capacities.push(capacity)
  }
  Ok(capacities)
}

///|
// The same per-entry constructor fold used by the profile reader. A caller
// selecting one original entry must not rebuild every sibling's quote.
fn installed_standard_create_constructor_capacity(
  native : @execution.ExecutionCapacity,
  input : @source.ParseLimits?,
  output : @source.ParseLimits?,
) -> Result[@execution.ExecutionCapacity, ClientInstalledManagedRunIssue] {
  let combined = match output {
    None => native
    Some(output) => {
      guard installed_standard_host_json_output_capacity(output) is Some(host) &&
        // Native returns its original String before Host JSON.parse begins.
        // Every returned native/Host holder stays summed; their private
        // synchronous constructor scratch does not coexist. A failed phase
        // still keeps this SAME complete combined peak until cleanup.
        standard_create_sum_capacities(
          [native, host],
          sequential_workspace=true,
        )
        is Some(combined) else {
        return Err(Unsupported)
      }
      combined
    }
  }
  let capacity = match input {
    None => combined
    Some(limits) =>
      match
        installed_json_effect_response_construction_capacity(
          combined,
          limits.max_input_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Some(value) => value
        None => return Err(Unsupported)
      }
  }
  let capacity = match (input, output) {
    (Some(limits), Some(_)) => {
      // This original profile promises a native JSON String, then Host JSON.
      // Neither output can retain the native input's Source/index/ancestry.
      // Keep a whole span-free input tree and ALL old retained input text as
      // a conservative alias envelope, alongside every native/Host output.
      // Only private structural roles change lifetime; the exact old full
      // construction/failure peak remains on the same reservation.
      guard installed_source_response_workspace(
          limits.max_input_bytes,
          limits.max_nodes,
          limits.max_depth,
        )
        is Some(peak) &&
        @canonical.nfc_lf_construction_scratch_extent(limits.max_input_bytes)
        is Some(scratch) &&
        peak.record_headers >= scratch.record_headers &&
        peak.reference_slots >= scratch.reference_slots &&
        peak.scalar_words >= scratch.scalar_words &&
        peak.owned_utf16_units >= scratch.owned_utf16_units &&
        installed_host_json_retained_roles(
          {
            record_headers: peak.record_headers - scratch.record_headers,
            reference_slots: peak.reference_slots - scratch.reference_slots,
            scalar_words: peak.scalar_words - scratch.scalar_words,
            owned_utf16_units: peak.owned_utf16_units -
            scratch.owned_utf16_units,
            owned_wire_bytes: 0L,
          },
          limits.max_input_bytes,
          limits.max_nodes,
          keep_full_text=true,
        )
        is Some((_, completed)) &&
        @execution.preparation_representation_cost(completed)
        is Some(private_structures) &&
        @execution.execution_capacity_retained_bytes(capacity) >=
        private_structures &&
        @execution.execution_capacity(
          @execution.execution_capacity_retained_bytes(capacity) -
          private_structures,
          @execution.execution_capacity_execution_bytes(capacity),
        )
        is Some(projected) else {
        return Err(Unsupported)
      }
      projected
    }
    // An opaque/Cursor result has no returned-wire lifetime proof.
    _ => capacity
  }
  Ok(capacity)
}

///|
// The digest-verified expanded File wire uses the preserving contract codec,
// with a canonical tree and original Preview identity surviving into the
// chain. Keep the entire standard saved Receipt/Ledger allowance as another
// floor for the same body and its later validation.
fn installed_file_effect_restoration_body_capacity(
  geometry : @source.JsonSourceGeometry,
  preview : Bool,
) -> @execution.ExecutionCapacity? {
  guard @publication.file_effect_restoration_codec_construction_inventory(
      geometry, preview,
    )
    is Some((retained, peak)) &&
    installed_effect_publication_inventory_bytes(retained)
    is Some(retained_bytes) &&
    installed_effect_publication_inventory_bytes(peak) is Some(peak_bytes) &&
    standard_create_saved_receipt_capacity(
      geometry.input_bytes,
      geometry.node_upper,
      geometry.depth_upper,
    )
    is Some(family) else {
    return None
  }
  let retained = Int64::max(
    retained_bytes,
    @execution.execution_capacity_retained_bytes(family),
  )
  let execution = Int64::max(
    peak_bytes,
    @execution.execution_capacity_execution_bytes(family),
  )
  @execution.execution_capacity(retained, Int64::max(retained, execution))
}

///|
/// Typed materials escape their constructor before Capture or Preview intake.
/// The preserving Capture parser returns its canonical value before the
/// Preview parser starts. The later evidence chain borrows both returns and
/// uses the captured body's saved-family workspace; it does not parse the
/// Preview again. Co-hold all three retained inventories, including Preview
/// identities. Only those sequential constructor workspaces can overlap
/// the resulting retained sum one at a time.
pub fn installed_file_effect_restoration_capacity(
  material : @execution.ExecutionCapacity,
  capture : @source.JsonSourceGeometry,
  preview : @source.JsonSourceGeometry,
) -> @execution.ExecutionCapacity? {
  guard installed_file_effect_restoration_body_capacity(capture, false)
    is Some(captured) &&
    installed_file_effect_restoration_body_capacity(preview, true)
    is Some(review) &&
    standard_create_sequence_pair_capacity(captured, review) is Some(contracts) else {
    return None
  }
  standard_create_sequence_pair_capacity(material, contracts)
}
