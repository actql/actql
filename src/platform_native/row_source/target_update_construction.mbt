///|
/// Same prepared provider and already retained changes, not a new limit or
/// permission. Zero selects the pre-response frame; the original observation
/// supplies the next size BEFORE Reader/buffer/document construction. Other
/// than closed Text projections retain their original maximum projection.
pub fn native_relation_file_target_update_construction(
  provider : NativeRelationFilePreparedProvider,
  writable_fields : Int32,
  response_bytes : Int32,
  changes_wire : String,
) -> (@execution.ExecutionCapacity, Int64)? {
  native_relation_file_target_write_construction(
    provider,
    writable_fields,
    response_bytes,
    changes_wire.length(),
    false,
  )
}

///|
/// The same locked child, original document and bounded placement as UPDATE.
/// A deletion carries no mapped field wire and can only shrink the file.
pub fn native_relation_file_target_delete_construction(
  provider : NativeRelationFilePreparedProvider,
  response_bytes : Int32,
) -> (@execution.ExecutionCapacity, Int64)? {
  native_relation_file_target_write_construction(
    provider, 0, response_bytes, 0, true,
  )
}

///|
/// Back the original locked insertion in two phases. Before observation only
/// transport custody is live. Once the same file size is known, include its
/// document and the Common insertion workspace before opening the Reader.
pub fn native_relation_file_target_insert_construction(
  provider : NativeRelationFilePreparedProvider,
  observed_bytes : Int32?,
  mapped_wire : String?,
) -> (@execution.ExecutionCapacity, Int64)? {
  native_relation_file_target_insert_construction_original(
    provider,
    observed_bytes,
    mapped_wire.map(String::length),
    None,
  )
}

///|
fn native_relation_file_target_insert_construction_original(
  provider : NativeRelationFilePreparedProvider,
  observed_bytes : Int32?,
  mapped_units : Int32?,
  key : @rows.RelationDocumentPreparedKey?,
) -> (@execution.ExecutionCapacity, Int64)? {
  let limits = provider.limits
  let response_bytes = observed_bytes.unwrap_or(0)
  guard response_bytes >= 0 &&
    response_bytes < limits.page.max_bytes &&
    file_capture_metadata_capacity(
      provider.selection,
      limits,
      prepared_provider=Some(provider),
    )
    is Some(controls) &&
    file_target_filesystem_capacity(provider, true)
    is Some((fixed_transport, filesystem, span)) else {
    return None
  }
  let empty : @execution.PreparationRepresentationUnits = {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let (document, document_units, insertion) = if observed_bytes is None {
    (0L, empty, empty)
  } else {
    guard mapped_units is Some(mapped_units) &&
      mapped_units > 0 &&
      mapped_units <= limits.page.max_bytes else {
      return None
    }
    let contract = @rows.relation_document_prepared_contract(
      provider.prepared_contract,
    )
    guard file_capture_provider_construction(
        provider.selection,
        limits,
        contract,
        prepared_contract=Some(provider.prepared_contract),
        response_bytes=Some(response_bytes),
        ordered_projection=key is Some(_) && response_bytes != 0,
      )
      is Some((extent, units)) else {
      return None
    }
    let insertion = if response_bytes == 0 {
      // Empty input still reaches the bounded original document refusal.
      empty
    } else {
      let path_depth = provider.selection.items_path.length()
      let workspace = match key {
        None =>
          @rows.relation_target_insert_workspace_inventory(
            provider.prepared_contract,
            path_depth,
            response_bytes,
            mapped_units,
          )
        Some(key) =>
          @rows.relation_target_ordered_insert_workspace_inventory(
            key, path_depth, response_bytes, mapped_units,
          )
      }
      guard workspace is Some(workspace) else { return None }
      workspace
    }
    (@execution.execution_capacity_execution_bytes(extent), units, insertion)
  }
  let carrier : @execution.PreparationRepresentationUnits = {
    // Staging, lock, typed insertion variant, callback and original ACK.
    record_headers: 22L,
    reference_slots: 54L,
    scalar_words: 28L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard @execution.compose_preparation_representation([carrier, insertion])
    is Some(write) &&
    @execution.preparation_representation_cost(write) is Some(write_bytes) &&
    @execution.checked_preparation_add_product(
      controls +
      filesystem +
      (if observed_bytes is None { fixed_transport } else { document }),
      write_bytes,
      1L,
    )
    is Some(total) &&
    @execution.execution_capacity(total, total) is Some(capacity) &&
    @execution.compose_preparation_representation([
      document_units,
      write,
      {
        ..empty,
        owned_wire_bytes: limits.chunk_bytes.to_int64() +
        2L * response_bytes.to_int64(),
      },
    ])
    is Some(raw_units) &&
    target_update_native_placement(raw_units, span) is Some(raw) else {
    return None
  }
  Some((capacity, raw))
}

///|
fn native_relation_file_target_write_construction(
  provider : NativeRelationFilePreparedProvider,
  writable_fields : Int32,
  response_bytes : Int32,
  change_units : Int32,
  deleting : Bool,
) -> (@execution.ExecutionCapacity, Int64)? {
  let limits = provider.limits
  let contract = @rows.relation_document_prepared_contract(
    provider.prepared_contract,
  )
  guard (deleting || writable_fields > 0) &&
    writable_fields <= limits.page.max_nodes &&
    change_units >= 0 &&
    change_units <= limits.page.max_bytes &&
    file_capture_response_backing_page(limits.page, Some(response_bytes))
    is Some(page) &&
    file_capture_projection_backing_page(
      contract,
      limits.page,
      Some(response_bytes),
    )
    is Some(projected) &&
    file_capture_provider_construction(
      provider.selection,
      limits,
      contract,
      prepared_contract=Some(provider.prepared_contract),
      response_bytes=Some(response_bytes),
      writable_fields~,
      ordered_projection=provider.has_ordered_key() && response_bytes != 0,
    )
    is Some((document, document_units)) else {
    return None
  }
  // The original String has not been encoded again merely to quote it. UTF8
  // needs at most three bytes per UTF16 unit; both original guards stay below.
  let encoded_change_bytes = 3L * change_units.to_int64()
  let change_bytes = Int64::min(
    limits.page.max_bytes.to_int64(),
    encoded_change_bytes,
  ).to_int()
  let change_bytes = Int32::max(1, change_bytes)
  let change_nodes = Int32::min(limits.page.max_nodes, change_bytes)
  let change_depth = Int32::min(limits.page.max_depth, change_nodes)
  guard @local.installed_json_effect_response_construction_capacity(
      document, change_bytes, change_nodes, change_depth,
    )
    is Some(construction) &&
    @decode.preserving_json_admission_construction_inventory(
      change_bytes, change_nodes, change_depth,
    )
    is Some(request) &&
    @canonical.nfc_lf_construction_scratch_extent(change_bytes)
    is Some(normalizing) &&
    @canonical.nfc_lf_retained_output_units(change_bytes.to_int64())
    is Some(text) &&
    @execution.checked_preparation_add_product(128L, text, 6L) is Some(encoded) else {
    return None
  }
  let text_profile = file_capture_text_contract_nodes(contract) is Some(_)
  // Numeric/reference/nested Contracts retain their full original output
  // envelope. Only the existing closed Text law bounds rendering by text.
  let value_bytes = if deleting {
    1
  } else if text_profile {
    Int64::min(limits.page.max_bytes.to_int64(), encoded).to_int()
  } else {
    limits.page.max_bytes
  }
  let value_nodes = if deleting || text_profile {
    change_nodes
  } else {
    limits.page.max_nodes
  }
  let value_depth = if deleting || text_profile {
    change_depth
  } else {
    limits.page.max_depth
  }
  let output_bytes = Int64::min(
    limits.page.max_bytes.to_int64(),
    response_bytes.to_int64() +
    (if deleting { 0L } else { value_bytes.to_int64() }),
  )
  guard file_capture_metadata_capacity(
      provider.selection,
      limits,
      prepared_provider=Some(provider),
    )
    is Some(controls) &&
    native_relation_target_observation_capacity(
      provider,
      writable_fields,
      page=Some(projected),
    )
    is Some(observation) &&
    file_target_filesystem_capacity(provider, false)
    is Some((_, filesystem, span)) &&
    @encode.text_writer_construction_inventory(
      projected.max_bytes,
      projected.max_nodes,
      projected.max_depth,
    )
    is Some(before) &&
    @encode.text_writer_construction_inventory(
      value_bytes, value_nodes, value_depth,
    )
    is Some(value_writer) &&
    @execution.compose_preparation_representation([
      document_units,
      {
        record_headers: request.record_headers,
        reference_slots: request.reference_slots,
        scalar_words: request.scalar_words,
        owned_utf16_units: request.owned_utf16_units,
        owned_wire_bytes: encoded_change_bytes,
      },
      {
        record_headers: normalizing.record_headers,
        reference_slots: normalizing.reference_slots,
        scalar_words: normalizing.scalar_words,
        owned_utf16_units: normalizing.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      {
        record_headers: before.record_headers,
        reference_slots: before.reference_slots,
        scalar_words: before.scalar_words,
        owned_utf16_units: before.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      {
        record_headers: value_writer.record_headers,
        reference_slots: value_writer.reference_slots,
        scalar_words: value_writer.scalar_words,
        owned_utf16_units: value_writer.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      {
        // Include the typed write variant and the ACK operation flag.
        record_headers: 9L,
        reference_slots: 19L,
        scalar_words: 10L,
        owned_utf16_units: text,
        owned_wire_bytes: page.max_bytes.to_int64() + output_bytes,
      },
    ])
    is Some(raw_units) else {
    return None
  }
  guard @execution.preparation_representation_cost({
      record_headers: value_writer.record_headers,
      reference_slots: value_writer.reference_slots,
      scalar_words: value_writer.scalar_words,
      owned_utf16_units: value_writer.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(emitter) else {
    return None
  }
  guard @execution.preparation_representation_cost({
      // Same generation/ACK/predecessor, plus callback/Result controls. The
      // complete changes buffer and replacement overlap remain held on error.
      record_headers: 13L,
      reference_slots: 35L,
      scalar_words: 18L,
      owned_utf16_units: 0L,
      owned_wire_bytes: output_bytes + encoded_change_bytes,
    })
    is Some(carriers) &&
    @execution.execution_capacity(
      controls + observation + filesystem + carriers + emitter,
      controls + observation + filesystem + carriers + emitter,
    )
    is Some(extra) &&
    @execution.add_execution_capacity(construction, extra) is Some(capacity) &&
    target_update_native_placement(raw_units, span) is Some(raw) else {
    return None
  }
  Some((capacity, raw))
}

///|
#cfg(target="native")
fn file_target_filesystem_capacity(
  provider : NativeRelationFilePreparedProvider,
  inserting : Bool,
) -> (Int64, Int64, Int64)? {
  let limits = provider.limits
  guard @files.native_filesystem_write_layout() is Some(writer) &&
    @files.native_filesystem_read_layout() is Some(reader) else {
    return None
  }
  let writers = 2L *
    (writer.writer_payload_bytes + writer.external_object_overhead_bytes)
  let paths = provider.selection.name.length().to_int64()
  let diagnostic = limits.diagnostic_ceiling.to_int64()
  if inserting {
    // The measured document quote already includes transport after observation.
    guard file_capture_transport_capacity(
        provider.selection,
        { ..limits, page: { ..limits.page, max_bytes: 0, }, chunk_bytes: 0, },
        reader,
      )
      is Some(fixed) else {
      return None
    }
    let filesystem = writers +
      8L * paths +
      8L * 64L +
      10L * 17L +
      10L * diagnostic +
      2L
    Some((fixed, filesystem, fixed + filesystem))
  } else {
    let filesystem = reader.root_payload_bytes +
      reader.reader_payload_bytes +
      reader.observation_payload_bytes +
      2L * reader.acquisition_payload_bytes +
      5L * reader.external_object_overhead_bytes +
      12L * provider.selection.directory.length().to_int64() +
      writers +
      16L * paths +
      8L * 64L +
      10L * 17L +
      8L +
      16L * diagnostic +
      6L
    Some((0L, filesystem, filesystem))
  }
}

///|
#cfg(target="js")
fn file_target_filesystem_capacity(
  provider : NativeRelationFilePreparedProvider,
  inserting : Bool,
) -> (Int64, Int64, Int64)? {
  let limits = provider.limits
  guard @files.node_file_custody_io_layout(
      provider.selection.directory,
      limits.diagnostic_ceiling,
      limits.chunk_bytes,
    )
    is Some(layout) &&
    @execution.preparation_representation_cost({
      // The replacement Writer and exclusive marker each retain a name,
      // descriptor and ownership. The staged body uses the original quote.
      record_headers: 2L * layout.record_headers,
      reference_slots: 2L * layout.reference_slots,
      scalar_words: 2L * layout.scalar_words,
      owned_utf16_units: 2L * layout.owned_utf16_units +
      4L *
      (
        provider.selection.name.length().to_int64() +
        64L +
        layout.diagnostic_bytes.to_int64()
      ),
      owned_wire_bytes: 0L,
    })
    is Some(filesystem) else {
    return None
  }
  if inserting {
    local_file_read_transport_capacity(provider.selection, {
      ..limits,
      page: { ..limits.page, max_bytes: 0, },
      chunk_bytes: 0,
    }).map(fixed => (fixed, filesystem, 0L))
  } else {
    Some((0L, filesystem, 0L))
  }
}

///|
// Native conversion of actual constructor families, never logical tariff
// bytes or spare capacity. Sum simultaneous arrays/text to bound the largest
// individual allocation; retain doubling/terminator/header and fixed FS data.
fn target_update_native_placement(
  units : @execution.PreparationRepresentationUnits,
  native : Int64,
) -> Int64? {
  guard @resources.managed_allocator_geometry()
    is Some((header, width, _, array_header, pointer)) else {
    return Some(native)
  }
  let text = units.owned_utf16_units
  guard text >= 0L &&
    text <= 2147483647L &&
    @execution.checked_preparation_add_product(
      units.reference_slots,
      units.scalar_words,
      1L,
    )
    is Some(slots) &&
    slots >= 0L &&
    @execution.checked_preparation_add_product(1L, slots, 2L) is Some(slots) &&
    @execution.checked_preparation_add_product(array_header, slots, pointer)
    is Some(array) &&
    @execution.checked_preparation_add_product(
      array_header,
      units.owned_wire_bytes,
      1L,
    )
    is Some(bytes) else {
    return None
  }
  let mut backing = 1L
  while backing < text {
    backing *= 2L
  }
  guard @execution.checked_preparation_add_product(header, backing + 1L, width)
    is Some(string) else {
    return None
  }
  Some(Int64::max(native, Int64::max(string, Int64::max(array, bytes))))
}

///|
/// Quote the same writer before an actual target document or mapped value
/// exists. The second capacity is a rejection bound only. Opening the Reader
/// requires a fresh measurement of the original child on its existing token.
pub fn native_relation_file_target_replacement_bounds(
  provider : NativeRelationFilePreparedProvider,
  writable_fields : Int32,
  inserting~ : Bool,
) -> (@execution.ExecutionCapacity, @execution.ExecutionCapacity)? {
  let page = provider.limits.page
  guard writable_fields >= 0 && page.max_bytes > 1 else { return None }
  let key = provider.ordered_key
  let changing = writable_fields > 0
  let (initial, maximum) = if inserting {
    (
      native_relation_file_target_insert_construction_original(
        provider,
        None,
        None,
        key,
      ),
      native_relation_file_target_insert_construction_original(
        provider,
        Some(page.max_bytes - 1),
        Some(page.max_bytes),
        key,
      ),
    )
  } else {
    (
      native_relation_file_target_write_construction(
        provider,
        writable_fields,
        0,
        0,
        !changing,
      ),
      native_relation_file_target_write_construction(
        provider,
        writable_fields,
        page.max_bytes,
        if changing {
          page.max_bytes
        } else {
          0
        },
        !changing,
      ),
    )
  }
  guard initial is Some((initial, _)) && maximum is Some((maximum, _)) else {
    return None
  }
  match key {
    None => Some((initial, maximum))
    Some(key) =>
      ordered_target_key_capacity(key, page.max_bytes).bind(extra => {
        @execution.add_execution_capacity(maximum, extra.0).map(upper => {
          (initial, upper)
        })
      })
  }
}
