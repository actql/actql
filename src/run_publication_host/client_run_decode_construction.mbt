///|
// Shared logical constructor geometry for the exact Run-row codec. These
// PreparationRepresentationUnits use the existing backend-independent cost
// policy; Native raw allocation/layout bounds remain in the Native owner.

///|
// Run rows do not contain a Submitted intent. Their only nested admission is
// the existing bounded request/Definition identity pair. Keep those dimensions
// independent of the potentially large observation String.
fn client_run_decode_units(
  headers : Int64,
  references : Int64,
  words : Int64,
  text : Int64,
  wire : Int64,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: headers,
    reference_slots: references,
    scalar_words: words,
    owned_utf16_units: text,
    owned_wire_bytes: wire,
  }
}

///|
fn client_run_decode_request_construction() -> @execution.PreparationRepresentationUnits? {
  guard @decode.preserving_json_admission_construction_inventory(4096, 32, 2)
    is Some(parser) &&
    @canonical_value.nfc_lf_construction_extent(256) is Some(caller) &&
    @encode.hash_writer_construction_inventory(4, 1) is Some(scope) &&
    @encode.text_writer_construction_inventory(1024, 5, 1) is Some(intent) &&
    @encode.hash_writer_construction_inventory(0, 0) is Some(digest) &&
    @encode.text_writer_construction_inventory(4096, 32, 2) is Some(record) &&
    @shape.collection_construction_extent({
      // request and scope records; two copied CID Strings/UInt16 arrays;
      // seven field tuples and their Array; returned pair/Result carriers.
      records: 2L + 2L + 7L + 4L,
      record_references: 7L + 3L + 2L + 14L + 8L,
      record_words: 4L,
      reference_arrays: 1L,
      reference_items: 7L,
      scalar_arrays: 2L,
      scalar_items: 2L * 71L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(records) else {
    return None
  }
  @execution.compose_preparation_representation([
    client_run_decode_units(
      parser.record_headers,
      parser.reference_slots,
      parser.scalar_words,
      parser.owned_utf16_units,
      4096L,
    ),
    client_run_decode_units(
      caller.record_headers,
      caller.reference_slots,
      caller.scalar_words,
      caller.owned_utf16_units,
      3L * 256L,
    ),
    client_run_decode_units(
      scope.record_headers,
      scope.reference_slots,
      scope.scalar_words,
      scope.owned_utf16_units,
      scope.owned_wire_bytes,
    ),
    client_run_decode_units(
      intent.record_headers,
      intent.reference_slots,
      intent.scalar_words,
      intent.owned_utf16_units,
      1024L,
    ),
    // One-shot SHA uses the same Hasher/digest/hex family, no input copy.
    client_run_decode_units(
      digest.record_headers,
      digest.reference_slots,
      digest.scalar_words,
      digest.owned_utf16_units,
      digest.owned_wire_bytes,
    ),
    client_run_decode_units(
      record.record_headers,
      record.reference_slots,
      record.scalar_words,
      record.owned_utf16_units,
      0L,
    ),
    client_run_decode_units(
      records.record_headers,
      records.reference_slots,
      records.scalar_words,
      4L * 71L,
      0L,
    ),
  ])
}

///|
fn client_journal_nested_json_preflight(
  wire : String,
  max_input_bytes~ : Int32,
  max_nodes~ : Int32,
  max_depth~ : Int32,
  data_keys~ : Bool = false,
) -> (Int32, Int32, Int32, Int32)? {
  guard @source.start_json_source_preflight(
      wire,
      { max_input_bytes, max_nodes, max_depth, },
      data_keys~,
    )
    is Ok(scan) else {
    return None
  }
  defer @source.cancel_json_source_preflight(scan)
  while true {
    match @source.advance_json_source_preflight(scan, 256) {
      Ok(@source.JsonSourceContinue(..)) => ()
      Ok(@source.JsonSourceReady(shape, ..)) =>
        return Some(
          (
            shape.input_bytes,
            shape.longest_quoted_raw_utf16,
            // The scan bounds malformed prefixes as well. Its temporary
            // accounting of a key as a value can exceed the parser policy.
            Int32::min(max_nodes, Int32::max(1, shape.node_upper)),
            Int32::min(max_depth, Int32::max(1, shape.depth_upper)),
          ),
        )
      _ => return None
    }
  } nobreak {
    None
  }
}

///|
fn client_run_decode_definition_construction(
  bytes~ : Int32 = 65536,
  longest~ : Int32 = 65536,
  output_bytes~ : Int32 = 65536,
  nodes~ : Int32 = 4096,
  depth~ : Int32 = 64,
) -> @execution.PreparationRepresentationUnits? {
  // The original parser limits still own malformed-input refusal. The
  // lexical geometry sizes that same parser and its refusal prefix.
  let n = nodes.to_int64()
  let d = depth.to_int64() + 1L
  guard @source.json_source_grammar_construction_extent(bytes, nodes, depth)
    is Some(parser) &&
    @canonical_value.nfc_lf_retained_output_units(longest.to_int64())
    is Some(longest_parsed) &&
    @canonical_value.nfc_lf_retained_output_units(bytes.to_int64())
    is Some(parsed_text) &&
    @canonical_value.nfc_lf_construction_extent(
      Int64::min(output_bytes.to_int64(), longest_parsed).to_int(),
    )
    is Some(keys) &&
    @canonical_value.nfc_lf_retained_output_units(
      Int64::min(output_bytes.to_int64(), parsed_text),
    )
    is Some(normalized_text) &&
    @encode.hash_writer_construction_inventory(nodes, depth) is Some(identity) &&
    @encode.text_writer_construction_inventory(output_bytes, nodes, depth)
    is Some(wire) &&
    @shape.collection_construction_extent({
      // from_source: value/field tuple, recursive control carriers, sorted
      // FrozenArray backing and one active duplicate-key Map per object.
      records: 2L * n + 8L * d + 1L,
      record_references: 4L * n + 16L * d,
      record_words: 3L * n + 12L * d,
      reference_arrays: 2L * n + 1L,
      reference_items: 3L * n,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: Int64::min(n, d),
      map_entries: n,
    })
    is Some(canonical) &&
    @shape.collection_construction_extent({
      // contract_spec's nine field/rule records, spec, detached object_fields,
      // allowed keys, identity preimage and returned PublicationContract.
      // Copies before shape rejection use n; successful preimage <=11 fields.
      records: 9L + 9L + 1L + n + 11L + 1L,
      record_references: 3L * 9L + 9L + 4L + 2L * n + 2L * 11L + 5L,
      record_words: 9L + 4L,
      reference_arrays: 4L,
      reference_items: 9L + n + 11L + 11L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(validation) else {
    return None
  }
  @execution.compose_preparation_representation([
    client_run_decode_units(
      parser.record_headers,
      parser.reference_slots,
      parser.scalar_words,
      parser.owned_utf16_units,
      0L,
    ),
    client_run_decode_units(
      canonical.record_headers,
      canonical.reference_slots,
      canonical.scalar_words,
      0L,
      0L,
    ),
    // Canonical conversion normalizes keys again, sequentially. Sum retained
    // normalized keys plus one maximum workspace, not one workspace per node.
    client_run_decode_units(
      keys.record_headers + n,
      keys.reference_slots,
      keys.scalar_words,
      keys.owned_utf16_units + normalized_text,
      0L,
    ),
    client_run_decode_units(
      validation.record_headers,
      validation.reference_slots,
      validation.scalar_words,
      0L,
      0L,
    ),
    client_run_decode_units(
      identity.record_headers,
      identity.reference_slots,
      identity.scalar_words,
      identity.owned_utf16_units,
      identity.owned_wire_bytes,
    ),
    client_run_decode_units(
      wire.record_headers,
      wire.reference_slots,
      wire.scalar_words,
      wire.owned_utf16_units,
      0L,
    ),
  ])
}

///|
// The exact identity route only compares the borrowed Run Definition and
// emits the existing canonical request record. It cannot admit a new one.
fn client_run_retained_request_wire_construction() -> @execution.PreparationRepresentationUnits? {
  guard @encode.text_writer_construction_inventory(4096, 32, 2) is Some(writer) else {
    return None
  }
  Some(
    client_run_decode_units(
      writer.record_headers + 20L,
      writer.reference_slots + 40L,
      writer.scalar_words + 12L,
      writer.owned_utf16_units,
      0L,
    ),
  )
}

///|
pub fn client_run_journal_decode_construction(
  stage : ClientRunJournalConstruction,
  require_retained_identity~ : Bool = false,
) -> (Int64, Int64)? {
  let (bytes, text, nodes, depth, parsing) = match stage {
    RunJournalParse(bytes) => (bytes, 0L, 32, 4, true)
    RunJournalCanonical(bytes, text, nodes, depth) =>
      (bytes, text, nodes, depth, false)
    RunJournalDefinition(bytes, _, _, _, _) =>
      (bytes, 2L * bytes.to_int64(), 32, 4, false)
    RunJournalRetained(bytes, text, nodes, depth) =>
      (bytes, text, nodes, depth, false)
  }
  let handoff = stage is RunJournalRetained(_, _, _, _)
  if bytes <= 0 ||
    bytes >= 2147483519 ||
    nodes < 1 ||
    nodes > 32 ||
    depth < 0 ||
    depth > 4 ||
    text < 0L ||
    text > 2L * bytes.to_int64() {
    return None
  }
  guard @decode.preserving_json_admission_construction_inventory(bytes, 32, 4)
    is Some(outer) &&
    @encode.text_writer_construction_inventory(bytes, 32, 4) is Some(comparison) &&
    (if require_retained_identity {
      client_run_retained_request_wire_construction()
    } else {
      client_run_decode_request_construction()
    })
    is Some(request) &&
    (match stage {
      RunJournalDefinition(_, definition_bytes, longest, nodes, depth) => {
        if require_retained_identity ||
          definition_bytes <= 0 ||
          definition_bytes > 65536 ||
          definition_bytes > bytes ||
          longest < 0 ||
          longest > definition_bytes ||
          nodes < 1 ||
          nodes > 4096 ||
          depth < 1 ||
          depth > 64 {
          return None
        }
        client_run_decode_definition_construction(
          bytes=definition_bytes,
          longest~,
          nodes~,
          depth~,
        )
      }
      _ => {
        // Fund the borrowed Definition's lexical scan before it begins.
        // The exact-identity route instead keeps its existing small carrier.
        let scan = @source.json_source_preflight_control_extent()
        Some(
          if require_retained_identity {
            client_run_decode_units(4L, 8L, 16L, 0L, 0L)
          } else {
            client_run_decode_units(
              scan.record_headers,
              scan.reference_slots,
              scan.scalar_words,
              0L,
              0L,
            )
          },
        )
      }
    })
    is Some(definition) else {
    return None
  }
  // Accepted definition is a flat object of <=11 strings. Input/source rows
  // and request/definition returned text remain alive beside the row writer.
  // The head adds at most one typed record with its borrowed String and Int64.
  let head_record = if parsing { 0L } else { 1L }
  let peak_units = client_run_decode_units(
    32L + 3L * 32L + 2L * 32L + 2L * 12L + head_record,
    64L + 4L * 32L + 4L * 32L + 4L * 12L + head_record,
    32L + 8L * 32L + 6L * 32L + 2L * head_record,
    2L * bytes.to_int64() +
    (if parsing || require_retained_identity {
      0L
    } else {
      4096L + 65536L + 4L * 71L
    }),
    bytes.to_int64(),
  )
  // The whole-row UTF16 wire is a decoder local. After canonical equality,
  // only the selected field Strings and typed identities escape; keep their
  // independent bounds plus the raw Bytes retained by the row-admission slot.
  // The completed handoff must not permanently charge that temporary wire.
  let retained_units = if handoff {
    {
      ..peak_units,
      owned_utf16_units: peak_units.owned_utf16_units - bytes.to_int64(),
    }
  } else {
    peak_units
  }
  let outer_units = client_run_decode_units(
    outer.record_headers,
    outer.reference_slots,
    outer.scalar_words,
    outer.owned_utf16_units,
    0L,
  )
  let scratch = if parsing {
    Some(outer_units)
  } else {
    @execution.compose_preparation_representation([
      outer_units,
      request,
      definition,
      client_run_decode_units(
        comparison.record_headers + 1L,
        comparison.reference_slots + 3L,
        comparison.scalar_words + 2L,
        comparison.owned_utf16_units + 10L, // bounded head revision rendering
        bytes.to_int64(),
      ),
    ])
  }
  guard scratch is Some(scratch) &&
    @execution.preparation_representation_cost(retained_units) is Some(retained) &&
    @execution.compose_preparation_representation([peak_units, scratch])
    is Some(total) &&
    @execution.preparation_representation_cost(total) is Some(execution) else {
    return None
  }
  Some((retained, execution))
}
