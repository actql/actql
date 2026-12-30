///|
// Measured lexical geometry of the retained Project and Relation wires. The
// environment writer's existing 4M/400k/64 profile remains independent.
priv struct MockCheckGeometry {
  mut bytes : Int64
  mut nodes : Int64
  mut bodies : Int64
  mut largest_original_text : Int32
}

///|
fn MockCheckGeometry::include_wire(self : Self, wire : String) -> Bool {
  guard client_project_admission_geometry(wire, 4000000, max_nodes=400000)
    is Some((bytes, nodes, _)) else {
    return false
  }
  self.bytes += bytes.to_int64()
  self.nodes += nodes.to_int64()
  self.bodies += 1L
  self.largest_original_text = Int32::max(
    self.largest_original_text,
    wire.length(),
  )
  true
}

///|
// Fund the original bounded literal parser, canonical forest and writer,
// including the branch which refuses after constructing its partial tree.
fn mock_check_codec_inventories(
  bytes : Int32,
  nodes : Int32,
  bodies : Int64,
  normalization_text? : Int32,
) -> Array[@execution.PreparationRepresentationUnits]? {
  guard @source.json_literal_construction_extent(bytes, nodes, 64)
    is Some(literal) &&
    @canonical.source_conversion_construction_extent(
      nodes,
      nodes,
      nodes,
      nodes,
      64,
      normalization_text.unwrap_or(bytes),
    )
    is Some(canonical) &&
    @canonical_value.nfc_lf_retained_output_units(bytes.to_int64())
    is Some(canonical_text) &&
    @encode.text_writer_construction_inventory(bytes, nodes, 64) is Some(writer) &&
    @encode.text_writer_construction_inventory(0, 1, 64) is Some(control) else {
    return None
  }
  // Each duplicate check can keep its encoded body until the final writer.
  // Per-body containers/writer frames and UTF-8/hash copies accompany the
  // aggregate literal/canonical geometry, including discarded members.
  let n = nodes.to_int64()
  let fixed = bodies + 1L
  Some([
    {
      record_headers: literal.record_headers,
      reference_slots: literal.reference_slots,
      scalar_words: literal.scalar_words,
      owned_utf16_units: literal.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    {
      record_headers: canonical.retained.record_headers,
      reference_slots: canonical.retained.reference_slots,
      scalar_words: canonical.retained.scalar_words,
      owned_utf16_units: canonical_text,
      owned_wire_bytes: 0L,
    },
    {
      record_headers: canonical.scratch.record_headers,
      reference_slots: canonical.scratch.reference_slots,
      scalar_words: canonical.scratch.scalar_words,
      owned_utf16_units: canonical.scratch_utf16_units,
      owned_wire_bytes: 0L,
    },
    {
      record_headers: writer.record_headers,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    {
      record_headers: control.record_headers * fixed + 12L * n + 48L * fixed,
      reference_slots: control.reference_slots * fixed + 28L * n + 128L * fixed,
      scalar_words: control.scalar_words * fixed + 12L * n + 256L * fixed,
      owned_utf16_units: control.owned_utf16_units * fixed +
      96L * n +
      128L * fixed,
      owned_wire_bytes: bytes.to_int64() + 128L * fixed,
    },
  ])
}

///|
fn mock_check_repeated_codec_inventory(
  bytes : Int32,
  nodes : Int32,
  bodies : Int64,
) -> @execution.PreparationRepresentationUnits? {
  guard mock_check_codec_inventories(bytes, nodes, bodies) is Some(codec) else {
    return None
  }
  @execution.compose_preparation_representation([..codec, ..codec])
}

///|
fn[T] project_check_assembly_inventory(
  base : @checked.CheckEnvironment,
  sources : Array[T],
  declaration : (T) -> @row_host.RowDeclaration,
  write_bodies : (T) -> Iter[String],
  lookup_policy : Json?,
) -> (
  @execution.PreparationRepresentationUnits,
  @execution.PreparationRepresentationUnits,
)? {
  let (base_bytes, base_nodes, _) = @environment.emission_geometry(
    @checked.checking_environment_wire(base),
  )
  let geometry : MockCheckGeometry = {
    bytes: base_bytes.to_int64(),
    nodes: base_nodes.to_int64(),
    bodies: 1L,
    // Static keys, literals and the newly issued SHA-256 CID.
    largest_original_text: Int32::max(71, base_bytes),
  }
  if lookup_policy is Some(policy) {
    guard client_project_mock_wire(policy) is Ok(wire) &&
      geometry.include_wire(wire) else {
      return None
    }
  }
  for source in sources {
    let original = declaration(source)
    if !geometry.include_wire(original.catalog) ||
      !geometry.include_wire(original.manifest_entry) {
      return None
    }
    if @row_host.local_file_store_declaration_wires(original)
      is Some((command, _, _)) &&
      !geometry.include_wire(command) {
      return None
    }
    for wires in [original.contracts, original.view_bodies] {
      for wire in wires {
        if !geometry.include_wire(wire) {
          return None
        }
      }
    }
    for mapping in write_bodies(source) {
      if !geometry.include_wire(mapping) {
        return None
      }
      // The private audience context also borrows this Mapping's SHA256 CID.
      geometry.bytes += 74L
      geometry.nodes += 1L
    }
    for view in original.views {
      guard @row_host.row_declaration_evidence_view_emission(original, view)
        is Some((bytes, nodes, largest_text)) else {
        return None
      }
      geometry.bytes += bytes + 512L
      geometry.nodes += nodes + 16L
      geometry.bodies += 2L
      geometry.largest_original_text = Int32::max(
        geometry.largest_original_text,
        largest_text,
      )
    }
  }
  // The member decoder and coalescer use the original document forest.
  // Final emission adds the enclosing Environment and evidence fields.
  let bytes = 6L * geometry.bytes + 128L * geometry.nodes + 1024L
  let member_nodes = geometry.nodes + 128L
  let environment_nodes = 3L * geometry.nodes + 128L
  if bytes > 2147483647L || environment_nodes > 2147483647L {
    return None
  }
  let bodies = 3L * geometry.bodies
  let normalization_text = geometry.largest_original_text
  guard mock_check_codec_inventories(
      bytes.to_int(),
      member_nodes.to_int(),
      bodies,
      normalization_text~,
    )
    is Some(members) &&
    mock_check_codec_inventories(
      bytes.to_int(),
      environment_nodes.to_int(),
      bodies,
      normalization_text~,
    )
    is Some(environment) else {
    return None
  }
  // Keep parsed and coalesced members through final emission. The two
  // client_project_mock_wire calls construct their canonical forest and
  // writer synchronously. Only the first call's returned preimage and
  // its digest can reach the second call, with no retained codec state.
  let preimage : @execution.PreparationRepresentationUnits = {
    record_headers: 8L,
    reference_slots: 8L,
    scalar_words: 8L,
    owned_utf16_units: bytes + 71L,
    owned_wire_bytes: bytes,
  }
  let inventories = [..members, ..environment, preimage]
  guard @execution.compose_preparation_representation(inventories)
    is Some(total) else {
    return None
  }
  // The parser tree, canonical forest, conversion scratch, writer and
  // coalescing containers have separate backing. Keep their co-held costs
  // above, but bound a single Native allocation by the largest per-component
  // extent. Taking each field's maximum also bounds records containing both
  // references and scalars.
  let placement : @execution.PreparationRepresentationUnits = inventories.fold(
    (peak, units) => {
      record_headers: Int64::max(peak.record_headers, units.record_headers),
      reference_slots: Int64::max(peak.reference_slots, units.reference_slots),
      scalar_words: Int64::max(peak.scalar_words, units.scalar_words),
      owned_utf16_units: Int64::max(
        peak.owned_utf16_units,
        units.owned_utf16_units,
      ),
      owned_wire_bytes: Int64::max(
        peak.owned_wire_bytes,
        units.owned_wire_bytes,
      ),
    },
    init=preimage,
  )
  Some((total, placement))
}

///|
// The original lexical preflight observes the completed canonical wire
// before its actual reader. The member and root widths use upper quantities
// of this SAME input. No second parser or typed Environment is constructed.
fn project_wire_admission_geometry(
  wire : String,
) -> @environment.WireAdmissionConstructionGeometry? {
  let limits : @source.ParseLimits = {
    max_input_bytes: 4000000,
    max_nodes: 400000,
    max_depth: 64,
  }
  guard @source.start_json_source_preflight(wire, limits) is Ok(preflight) else {
    return None
  }
  defer @source.cancel_json_source_preflight(preflight)
  guard @source.advance_json_source_preflight(preflight, wire.length() + 1)
    is Ok(JsonSourceReady(shape, ..)) else {
    return None
  }
  Some(client_project_wire_source_geometry(shape))
}

///|
/// The original Environment inventory also accepts an already measured
/// wire, so recovery need not repeat its Source preflight.
pub fn client_project_wire_source_geometry(
  shape : @source.JsonSourceGeometry,
) -> @environment.WireAdmissionConstructionGeometry {
  {
    bytes: shape.input_bytes,
    nodes: shape.node_upper,
    depth: shape.depth_upper,
    fields: shape.fields,
    objects: shape.objects,
    arrays: shape.arrays,
    root_fields: shape.fields.min(12),
    max_fields: shape.fields,
    key_utf16_units: shape.quoted_raw_utf16_units,
    max_key_utf16_units: shape.longest_quoted_raw_utf16,
    members: shape.node_upper,
    snapshots: shape.node_upper,
    catalogs: shape.node_upper,
    manifest_entries: shape.node_upper,
  }
}

///|
/// Use the original wire-admission inventory and the exact returned
/// publication. The two representations coexist through the Checker.
pub fn mock_project_check_admission_inventory(
  environment : String,
  publication : String,
) -> @execution.PreparationRepresentationUnits? {
  guard project_wire_admission_geometry(environment) is Some(shape) &&
    @environment.wire_admission_construction_extent(shape) is Some(checked) &&
    client_project_admission_geometry(publication, 4000000, max_nodes=400000)
    is Some((pbytes, pnodes, _)) &&
    @decode.preserving_json_admission_construction_inventory(pbytes, pnodes, 64)
    is Some(pub_reader) &&
    mock_check_repeated_codec_inventory(pbytes, pnodes, pnodes.to_int64())
    is Some(declared) else {
    return None
  }
  let wrapper = client_check_environment_wrapper_construction_extent(true)
  @execution.compose_preparation_representation([
    declared,
    {
      record_headers: checked.record_headers +
      pub_reader.record_headers +
      wrapper.record_headers +
      64L,
      reference_slots: checked.reference_slots +
      pub_reader.reference_slots +
      wrapper.reference_slots +
      128L,
      scalar_words: checked.scalar_words +
      pub_reader.scalar_words +
      wrapper.scalar_words +
      128L,
      owned_utf16_units: checked.owned_utf16_units +
      pub_reader.owned_utf16_units,
      owned_wire_bytes: checked.owned_wire_bytes + pbytes.to_int64(),
    },
  ])
}

///|
/// Only the successfully returned WireEnvironment index, empty ModelTask
/// wrapper, and the publication and context strings survive construction.
pub fn mock_project_check_retained_inventory(
  environment : @checked.CheckEnvironment,
  body : String,
  publication : String,
  task_inventory~ : @environment.RegistryConstructionExtent? = None,
) -> @execution.PreparationRepresentationUnits? {
  let wire = @checked.checking_environment_wire(environment)
  let tasks = match task_inventory {
    Some(_) => task_inventory
    None => @environment.empty_model_tasks_retained_extent(wire)
  }
  guard project_wire_admission_geometry(body) is Some(shape) &&
    @environment.wire_admission_retained_extent(shape) is Some(index) &&
    tasks is Some(tasks) else {
    return None
  }
  let wrapper = client_check_environment_wrapper_construction_extent(false)
  Some({
    record_headers: index.record_headers +
    tasks.record_headers +
    wrapper.record_headers +
    8L,
    reference_slots: index.reference_slots +
    tasks.reference_slots +
    wrapper.reference_slots +
    16L,
    scalar_words: index.scalar_words +
    tasks.scalar_words +
    wrapper.scalar_words +
    8L,
    owned_utf16_units: index.owned_utf16_units +
    publication.length().to_int64() +
    71L,
    owned_wire_bytes: index.owned_wire_bytes,
  })
}
