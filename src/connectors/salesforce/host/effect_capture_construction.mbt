///|
/// Historical whole-Catalog recovery retains the original listing, all its
/// selected metadata and the exact observation. The bounded raw inventory is
/// cumulative across responses. It is not S independent full Describe bodies.
fn sf_effect_catalog_recovery_capacity(
  list : @catalog.ListLimits,
  describe : @catalog.DescribeLimits,
  raw_bytes : Int32,
  observation_bytes : Int32,
  binding_units : Int32,
) -> @execution.ExecutionCapacity? {
  if list.max_bytes < 1 ||
    list.max_nodes < 1 ||
    list.max_depth < 1 ||
    list.max_selected < 1 ||
    list.max_resources < list.max_selected ||
    list.max_name_units < 1 ||
    describe.max_bytes < 1 ||
    describe.max_nodes < 1 ||
    describe.max_depth < 1 ||
    describe.max_fields < 1 ||
    describe.max_name_units < 1 ||
    raw_bytes < 1 ||
    observation_bytes < 1 ||
    binding_units < 0 {
    return None
  }
  guard @admitted.canonical_base64_wire_length(raw_bytes) is Some(encoded_units) else {
    return None
  }
  let b = raw_bytes.to_int64()
  let selected = list.max_selected.to_int64()
  let resources = list.max_resources.to_int64()
  // One refused/current field can precede the complete23-byte field proof.
  let fields = Int64::min(
    selected * describe.max_fields.to_int64(),
    b / 23L + selected,
  )
  let references = Int64::min(b, selected * describe.max_nodes.to_int64())
  guard sf_read_metadata_construction_inventory(
      fields, references, b, observation_bytes, encoded_units,
    )
    is Some(metadata) &&
    @execution.preparation_layout_units(
      [
        // Listing/selected copies, Sync entries/alternatives, observation and
        // original JS recovery vectors/Binding carriers. Count listed Resource
        // controls too, before the selected-count and observation comparisons.
        Records(1L, headers=32L, references=128L, words=64L),
        Records(resources, headers=24L, references=96L, words=32L),
        Records(selected, headers=24L, references=96L, words=32L),
        ReferenceArrays(1L, arrays=16L, items=0L),
        ReferenceArrays(resources, arrays=0L, items=24L),
        ReferenceArrays(selected, arrays=0L, items=24L),
        ScalarArrays(1L, arrays=2L, items=0L),
        ScalarArrays(selected, arrays=0L, items=2L),
        Maps(1L, maps=3L, entries=0L),
        Maps(resources, maps=0L, entries=2L),
        Maps(selected, maps=0L, entries=1L),
      ],
      [
        // The listing and each selected resource keep additional binding
        // and identity evidence. Whole-Catalog recovery also owns the input.
        OwnedText(list.max_name_units.to_int64(), copies=2L),
        OwnedText(binding_units.to_int64(), copies=1L),
        OwnedText(8L * 71L, copies=selected),
        OwnedWire(b, copies=1L),
      ],
    )
    is Some(carriers) &&
    @execution.preparation_indexed_json_parse_units(
      Int32::min(raw_bytes, list.max_bytes),
      Int32::min(raw_bytes, list.max_nodes),
      list.max_depth,
      true,
    )
    is Some(list_parse) &&
    @execution.preparation_indexed_json_bytes_units(
      Int32::min(raw_bytes, describe.max_bytes),
      Int32::min(raw_bytes, describe.max_nodes),
      describe.max_depth,
    )
    is Some(describe_parse) &&
    @execution.preparation_json_writer_units(
      observation_bytes,
      Int32::min(raw_bytes, list.max_nodes),
      Int32::max(list.max_depth, 4),
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(hash) &&
    @execution.compose_preparation_representation([metadata, carriers])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      list_parse,
      describe_parse,
      writer,
      hash,
      {
        ..@execution.empty_preparation_units(),
        owned_utf16_units: observation_bytes.to_int64(),
        owned_wire_bytes: observation_bytes.to_int64(),
      },
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_storage_capacity({ retained, workspace, })
}

///|
/// The original Salesforce driver supplies the same four typed constructor
/// entries consumed by the existing described-record composer. These are
/// implementation quantities only; no member, row, grant or Plan is issued.
pub fn effect_construction_profile(
  body : @catalog.WriteBodyLimits,
  request : @catalog.WriteRequestLimits,
  target : @catalog.TargetObservationLimits,
  response : @catalog.WriteCollectionResponseLimits,
  describe : @catalog.DescribeLimits,
  observation_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  let request_output = body.max_bytes.to_int64() +
    6L * request.max_target_bytes.to_int64() +
    130L
  let target_output = target.max_bytes.to_int64() +
    6L * target.max_identity_bytes.to_int64() +
    130L
  let metadata_output = Int64::min(
    observation_bytes.to_int64(),
    1024L + 6L * (binding_units.to_int64() + resource_units.to_int64()),
  )
  if request_output < 1L ||
    request_output > 2147483647L ||
    target_output < 1L ||
    target_output > 2147483647L ||
    body.max_nodes < 1 ||
    body.max_nodes > 2147483643 ||
    target.max_nodes < 1 ||
    target.max_nodes > 2147483643 ||
    metadata_output < 1L {
    return None
  }
  guard effect_request_construction_capacity(
      body, request, fields, field_name_units, api_units, resource_units,
    )
    is Some(request_capacity) &&
    effect_target_construction_capacity(target, fields) is Some(target_capacity) &&
    effect_response_construction_capacity(
      response,
      target.max_identity_bytes,
      fields,
    )
    is Some(response_capacity) &&
    named_describe_construction_capacity(
      describe, observation_bytes, binding_units, resource_units,
    )
    is Some(metadata_capacity) else {
    return None
  }
  Some([
    (
      request_capacity,
      None,
      Some({
        max_input_bytes: request_output.to_int(),
        max_nodes: body.max_nodes + 4,
        max_depth: Int32::max(body.max_depth, 1),
      }),
    ),
    (
      target_capacity,
      None,
      Some({
        max_input_bytes: target_output.to_int(),
        max_nodes: target.max_nodes + 4,
        max_depth: Int32::max(target.max_depth, 1),
      }),
    ),
    (
      response_capacity,
      None,
      Some({
        max_input_bytes: response.max_bytes,
        max_nodes: response.max_nodes,
        max_depth: response.max_depth,
      }),
    ),
    (
      metadata_capacity,
      None,
      Some({
        max_input_bytes: metadata_output.to_int(),
        max_nodes: 32,
        max_depth: 4,
      }),
    ),
  ])
}

///|
/// Warm capability/footprint/recovery-wire material and historical request
/// reconstruction are part of the SAME capture occurrence. The original
/// Store object limit bounds each inner recovery wire before this callback;
/// it grants no memory and does not replace the independent raw-byte limit.
/// Fixed, checked-row and Effect-id capacities stay opaque for Core's fold.
pub fn effect_capture_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  preview : @source.ParseLimits,
  list : @catalog.ListLimits,
  describe : @catalog.DescribeLimits,
  observation_bytes : Int32,
  raw_bytes : Int32,
  recovery_bytes : Int32,
  binding_units : Int32,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
  recovery_input_bytes~ : Int32 = -1,
  recovery_source_nodes~ : Int32? = None,
  recovery_preflight~ : Bool = false,
  named_source_geometry~ : @source.JsonSourceGeometry? = None,
) -> Array[@execution.ExecutionCapacity]? {
  if recovery_input_bytes < -1 {
    return None
  }
  let warm = recovery_input_bytes == 0
  if recovery_source_nodes is Some(nodes) &&
    (nodes < 1 || recovery_input_bytes < 1) {
    return None
  }
  // This is the original already-owned wire extent, not a replacement codec
  // limit. Every nested JSON spelling and retained base64 body fits inside it.
  let actual = if recovery_input_bytes > 0 {
    recovery_input_bytes
  } else {
    recovery_bytes
  }
  let recovery_bytes = Int32::min(recovery_bytes, actual)
  let raw_bytes = Int32::min(raw_bytes, actual)
  // In recovery, observationJson is an inner String of the already-owned
  // saved wire. Its decoded spelling cannot exceed that wire's encoded bytes.
  // Preserve the configured codec limit; only this constructor uses the bound.
  let observation_bytes = if recovery_input_bytes > 0 {
    Int32::min(observation_bytes, actual)
  } else {
    observation_bytes
  }
  let preview = if recovery_input_bytes > 0 {
    {
      ..preview,
      max_input_bytes: Int32::min(preview.max_input_bytes, actual),
      max_nodes: Int32::min(preview.max_nodes, actual),
    }
  } else {
    preview
  }
  let zero = @execution.empty_preparation_units()
  guard original is Some(entries) &&
    entries.length() == 4 &&
    recovery_bytes > 0 &&
    fields > 0 &&
    field_name_units > 0 &&
    api_units > 0 &&
    resource_units > 0 &&
    binding_units >= 0 &&
    @catalog.write_capability_construction_limits(preview.max_input_bytes)
    is Some(capability_limits) &&
    // The writer emits only its fixed root/binding and selected field
    // metadata. Each field has at most describe.max_fields reference names.
    // Retain the writer's original byte/depth ceilings and rejection policy.
    @catalog.write_capability_generated_construction_limits(
      capability_limits,
      fields,
      describe.max_fields,
    )
    is Some(capability_limits) &&
    @execution.preparation_json_writer_units(
      capability_limits.max_input_bytes,
      capability_limits.max_nodes,
      capability_limits.max_depth,
    )
    is Some(capability_writer) &&
    @catalog.write_target_digest_construction_inventory().map(
      @execution.preparation_hash_units,
    )
    is Some(target_hash) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(body_hash) &&
    (if warm {
      Some(zero)
    } else {
      @execution.preparation_json_input_units(
        recovery_bytes,
        recovery_source_nodes.unwrap_or(recovery_bytes),
        recovery_source_nodes.unwrap_or(recovery_bytes),
        SourceLiteral,
      )
    })
    is Some(recovery_json) &&
    @execution.preparation_json_input_units(
      capability_limits.max_input_bytes,
      capability_limits.max_nodes,
      capability_limits.max_depth,
      SourceLiteral,
    )
    is Some(capability_json) &&
    (if warm {
      Some(zero)
    } else {
      @execution.preparation_json_input_units(
        preview.max_input_bytes,
        preview.max_nodes,
        preview.max_depth,
        SourceLiteral,
      )
    })
    is Some(preview_json) &&
    (if warm {
      @execution.execution_capacity(0L, 0L)
    } else {
      effect_recovery_preview_construction_capacity(
        preview.max_input_bytes,
        preview.max_nodes,
        preview.max_depth,
      )
    })
    is Some(preview_capacity) &&
    (if warm {
      @execution.execution_capacity(0L, 0L)
    } else {
      guard sf_effect_catalog_recovery_capacity(
          list, describe, raw_bytes, observation_bytes, binding_units,
        )
        is Some(complete) else {
        return None
      }
      // Keep the original full retained allowance on this SAME member. Only
      // private scratch is staged: first the funded outer JSON/binary/Source
      // preflight, then this exact body's complete native Catalog constructor.
      let selected = if recovery_preflight {
        sf_read_describe_preflight_capacity(raw_bytes)
      } else if named_source_geometry is Some(geometry) {
        if geometry.input_bytes > raw_bytes {
          return None
        }
        named_describe_construction_capacity(
          {
            ..describe,
            max_bytes: geometry.input_bytes,
            max_nodes: Int32::min(describe.max_nodes, geometry.input_bytes),
          },
          observation_bytes,
          binding_units,
          resource_units,
          source_geometry=Some(geometry),
        )
      } else {
        Some(complete)
      }
      guard selected is Some(selected) else { return None }
      @execution.add_execution_capacity(
        @execution.project_preparation_capacity(complete, RetainedOnly),
        @execution.project_preparation_capacity(selected, WorkspaceOnly),
      )
    })
    is Some(catalog_capacity) &&
    @shape.collection_layout_extent([
      // Original CapabilityEvidence/field Map, Host owner/attestation/scope
      // copies and parsed binding; recovery member/index/option/return views.
      Records(1L, headers=40L + 8L, references=128L, words=48L),
      ReferenceArrays(1L, arrays=16L, items=32L),
      ReferenceArrays(fields.to_int64(), arrays=0L, items=4L),
      ScalarArrays(1L, arrays=1L, items=0L),
      ScalarArrays(list.max_selected.to_int64(), arrays=0L, items=1L),
      Maps(1L, maps=3L, entries=0L),
      Maps(fields.to_int64(), maps=0L, entries=1L),
      Maps(list.max_selected.to_int64(), maps=0L, entries=2L),
    ])
    is Some(controls) else {
    return None
  }
  // Base64 stays unescaped. Only the nested observation and the original
  // field names, API version and resource can acquire JSON escapes.
  guard sf_observation_writer_bound(
      observation_bytes, binding_units, resource_units,
    )
    is Some(observation) &&
    @admitted.canonical_base64_wire_length(describe.max_bytes)
    is Some(encoded_units) &&
    @execution.preparation_count([(4096L, 1L), (encoded_units, 1L)], escaped_utf16=[
      (observation.to_int64(), 1L),
      (field_name_units.to_int64(), 1L),
      (api_units.to_int64(), 1L),
      (resource_units.to_int64(), 1L),
    ])
    is Some(generated_saved_wire) else {
    return None
  }
  // Warm capture generates this wire from metadata. Cold recovery borrows the
  // original entry.wire inside the same input instead of generating it again.
  let saved_wire = if recovery_input_bytes > 0 {
    Int64::min(generated_saved_wire, actual.to_int64())
  } else {
    generated_saved_wire
  }
  guard @execution.preparation_layout_units(
      [],
      [
        // The capability identity, parsed binding and saved wire escape.
        OwnedText(saved_wire, copies=1L),
        OwnedText(binding_units.to_int64(), copies=1L),
        OwnedText(71L, copies=4L),
      ],
      base=@execution.preparation_collection_units(controls),
    )
    is Some(output) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=8L, references=0L, words=0L)],
      [
        // The outer saved profile and its nested observation can coexist.
        OwnedText(saved_wire, copies=2L),
        OwnedText(71L, copies=4L),
        OwnedWire(
          if warm {
            0L
          } else {
            preview.max_input_bytes.to_int64()
          },
          copies=1L,
        ),
      ],
    )
    is Some(profile) &&
    @execution.preparation_workspace_capacity(output, [
      recovery_json, preview_json, capability_json, capability_writer, target_hash,
      body_hash, profile,
    ])
    is Some(fixed) &&
    @execution.add_execution_capacity(fixed, catalog_capacity) is Some(fixed) &&
    // recoverCapturedSalesforceSingleRequests completes its member Catalog
    // projections and clears the outer JS Preview tree BEFORE entering the
    // native Preview identity constructor. The parsed member-profile frames
    // have returned too. Their escaped Strings and Catalogs remain retained;
    // they are not private forests which overlap the next native parse.
    // A failed preceding constructor stops here with its complete peak held.
    @execution.preparation_shared_output_capacity(fixed, preview_capacity)
    is Some(fixed) &&
    @execution.preparation_layout_units(
      [
        // Original request/result/CID carriers, request/currents arrays and
        // per-row target identity/footprint entries. Payload stays with the
        // SAME rebuilt request/Catalog; no copy of each full Catalog per row.
        Records(1L, headers=12L, references=24L, words=8L),
        ReferenceArrays(1L, arrays=4L, items=8L),
      ],
      [OwnedText(71L, copies=4L)],
    )
    is Some(row) &&
    @execution.preparation_storage_capacity({
      retained: row,
      workspace: target_hash,
    })
    is Some(row) &&
    @execution.execution_capacity(0L, 0L) is Some(effect_id) else {
    return None
  }
  // Core adds its SAME original request constructor, including Host output
  // parsing, to the row quantity before admitting the capture. Effect IDs
  // are borrowed from the common checked member. This provider
  // neither encodes them again nor gives their spelling a second byte rate.
  Some([fixed, row, effect_id])
}

///|
fn sf_effect_describe_input_capacity(
  describe : @catalog.DescribeLimits,
  observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  response_bytes : Int32,
  source_geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  if response_bytes < 0 || response_bytes > describe.max_bytes {
    return None
  }
  let bytes = Int32::max(1, response_bytes)
  named_describe_construction_capacity(
    {
      ..describe,
      max_bytes: bytes,
      max_nodes: Int32::min(describe.max_nodes, bytes),
    },
    observation_bytes,
    binding_units,
    resource_units,
    source_geometry~,
  )
}

///|
/// Grow the SAME metadata occurrence for its already-owned HTTP response.
/// Actual bytes bound the parser's forest, as in the existing Source reader;
/// field/name/depth policy and all other original constructors stay unchanged.
pub fn effect_metadata_input_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  describe : @catalog.DescribeLimits,
  observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  response_bytes : Int32,
  source_geometry~ : @source.JsonSourceGeometry? = None,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  guard original is Some(entries) && entries.length() == 4 else { return None }
  guard sf_effect_describe_input_capacity(
      describe, observation_bytes, binding_units, resource_units, response_bytes,
      source_geometry,
    )
    is Some(capacity) &&
    sf_read_describe_preflight_capacity(describe.max_bytes) is Some(preflight) else {
    return None
  }
  guard @execution.preparation_sequence_capacity([
      capacity,
      @execution.project_preparation_capacity(preflight, PeakAsWorkspace),
    ])
    is Some(capacity) else {
    return None
  }
  let (_, input, output) = entries[3]
  let selected = entries.copy()
  selected[3] = (capacity, input, output)
  Some(selected)
}

///|
pub fn effect_target_input_construction_profile(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  target : @catalog.TargetObservationLimits,
  fields : Int32,
  response_bytes : Int32,
) -> Array[
  (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
]? {
  if response_bytes < 0 || response_bytes > target.max_bytes {
    return None
  }
  guard original is Some(entries) &&
    entries.length() == 4 &&
    entries[1].2 is Some(output) else {
    return None
  }
  let bytes = Int32::max(1, response_bytes)
  let nodes = Int32::min(target.max_nodes, bytes)
  guard effect_target_construction_capacity(
      { ..target, max_bytes: bytes, max_nodes: nodes, },
      fields,
    )
    is Some(capacity) else {
    return None
  }
  guard @execution.preparation_writer_bound(
      output.max_input_bytes,
      [(bytes.to_int64(), 1L), (130L, 1L)],
      escaped_utf16=[(target.max_identity_bytes.to_int64(), 1L)],
    )
    is Some(output_bytes) else {
    return None
  }
  let selected = entries.copy()
  selected[1] = (
    capacity,
    None,
    Some({
      ..output,
      max_input_bytes: output_bytes,
      max_nodes: Int32::min(output.max_nodes, nodes + 4),
    }),
  )
  Some(selected)
}
