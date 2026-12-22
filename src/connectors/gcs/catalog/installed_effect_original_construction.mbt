///|
type GcsEffectOriginalFunding = (Int64, Int64) -> Bool

///|
fn gcs_effect_construction_units(
  extent : @environment.RegistryConstructionExtent,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: extent.owned_utf16_units,
    owned_wire_bytes: extent.owned_wire_bytes,
  }
}

///|
fn gcs_effect_fund_environment_phase(
  fund : GcsEffectOriginalFunding?,
  retained : @environment.RegistryConstructionExtent?,
  peak : @environment.RegistryConstructionExtent?,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  guard retained is Some(kept) &&
    peak is Some(work) &&
    @execution.preparation_representation_cost(
      gcs_effect_construction_units(kept),
    )
    is Some(r) &&
    @execution.preparation_representation_cost(
      gcs_effect_construction_units(work),
    )
    is Some(e) else {
    return false
  }
  reserve(r, Int64::max(r, e))
}

///|
fn gcs_effect_fund_profile(
  fund : GcsEffectOriginalFunding?,
  profile : @decode.Cursor,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  // The enclosing Read already owns the profile cursor. Only the closed
  // field view and its required-string/length/error controls are new here.
  let fields = @decode.object_length(profile)
  guard @decode.closed_object_field_construction_extent(fields, 10, 0L)
    is Some(keys) &&
    @execution.preparation_representation_cost({
      record_headers: keys.record_headers + 32L,
      reference_slots: keys.reference_slots + 48L,
      scalar_words: keys.scalar_words + 24L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) else {
    return false
  }
  reserve(0L, bytes)
}

///|
fn gcs_effect_fund_account(
  fund : GcsEffectOriginalFunding?,
  bytes : Int32,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  guard @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 2L,
      scalar_words: 4L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 2L * bytes.to_int64(),
    })
    is Some(peak) else {
    return false
  }
  reserve(0L, peak)
}

///|
fn gcs_effect_fund_site(
  fund : GcsEffectOriginalFunding?,
  site : Bytes,
  limits : @environment.Limits,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  let bytes = site.length()
  let nodes = Int32::min(bytes, limits.max_nodes)
  let depth = Int32::min(nodes, limits.max_depth)
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(parser) &&
    @encode.hash_writer_construction_inventory(0, 0) is Some(hash) &&
    @decode.closed_object_field_construction_extent(Some(nodes - 1), 10, 0L)
    is Some(keys) &&
    @execution.preparation_representation_cost({
      record_headers: parser.record_headers +
      hash.record_headers +
      keys.record_headers +
      32L,
      reference_slots: parser.reference_slots +
      hash.reference_slots +
      keys.reference_slots +
      48L,
      scalar_words: parser.scalar_words +
      hash.scalar_words +
      keys.scalar_words +
      24L,
      // The UTF8 decoder has its own buffer and returned Site text. Only
      // the checked issuer-authority String survives semantic admission.
      owned_utf16_units: parser.owned_utf16_units +
      hash.owned_utf16_units +
      bytes.to_int64() +
      256L,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(peak) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 256L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) else {
    return false
  }
  reserve(retained, peak)
}

///|
fn gcs_effect_fund_catalog_selection(
  fund : GcsEffectOriginalFunding?,
  members : Int32,
  connector_units : Int32,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  let field = @decode.indexed_field_construction_extent()
  let child = @decode.indexed_child_construction_extent()
  let n = members.to_int64()
  // Fixed lookup controls plus the two DATA policy/Catalog lookups and
  // the field access chain of each original member. Their locator Strings
  // borrow original fields, except the constructed target and facts IDs.
  guard @execution.preparation_representation_cost({
      record_headers: 32L +
      n * (18L * field.record_headers + 6L * child.record_headers + 24L),
      reference_slots: 48L +
      n * (18L * field.reference_slots + 6L * child.reference_slots + 32L),
      scalar_words: 24L +
      n * (18L * field.scalar_words + 6L * child.scalar_words + 24L),
      owned_utf16_units: connector_units.to_int64() +
      12L +
      n * (6L * connector_units.to_int64() + 104L),
      owned_wire_bytes: 0L,
    })
    is Some(peak) else {
    return false
  }
  reserve(0L, peak)
}

///|
fn gcs_effect_wire_geometry(
  publication : Bytes,
  limits : @environment.Limits,
  reserve : GcsEffectOriginalFunding,
) -> Result[
  @environment.WireAdmissionConstructionGeometry,
  GcsInstalledEffectOriginalIssue,
] {
  guard publication.length() > 0 && publication.length() <= limits.max_bytes else {
    return Err(InvalidPublication)
  }
  guard @execution.json_source_preflight_capacity(publication.length())
    is Some(preflight_capacity) &&
    reserve(
      0L,
      @execution.execution_capacity_execution_bytes(preflight_capacity),
    ) else {
    return Err(ConstructionLimit)
  }
  let wire = @utf8.decode(publication) catch {
    _ => return Err(InvalidPublication)
  }
  guard @source.start_json_source_preflight(wire, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(preflight) else {
    return Err(InvalidPublication)
  }
  defer @source.cancel_json_source_preflight(preflight)
  guard @source.advance_json_source_preflight(preflight, wire.length() + 1)
    is Ok(JsonSourceReady(shape, ..)) else {
    return Err(InvalidPublication)
  }
  Ok({
    bytes: shape.input_bytes,
    nodes: shape.node_upper,
    depth: shape.depth_upper,
    fields: shape.fields,
    objects: shape.objects,
    arrays: shape.arrays,
    root_fields: Int32::min(12, shape.fields),
    max_fields: shape.fields,
    key_utf16_units: shape.quoted_raw_utf16_units,
    max_key_utf16_units: shape.longest_quoted_raw_utf16,
    members: shape.node_upper,
    snapshots: shape.node_upper,
    catalogs: shape.node_upper,
    manifest_entries: shape.node_upper,
  })
}

///|
fn gcs_effect_fund_publication(
  fund : GcsEffectOriginalFunding?,
  publication : Bytes,
  limits : @environment.Limits,
) -> Result[Unit, GcsInstalledEffectOriginalIssue] {
  guard fund is Some(reserve) else { return Ok(()) }
  gcs_effect_wire_geometry(publication, limits, reserve).bind(geometry => {
    if gcs_effect_fund_environment_phase(
        fund,
        @environment.wire_admission_retained_extent(geometry),
        @environment.wire_admission_construction_extent(geometry),
      ) {
      Ok(())
    } else {
      Err(ConstructionLimit)
    }
  })
}

///|
fn gcs_effect_fund_emission(
  fund : GcsEffectOriginalFunding?,
  nodes : Int32,
  bytes : Int32,
  depth : Int32,
  copies : Int64,
  retained_units : Int64,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  // The existing GCS writer's same data-key conversion and emission. Each
  // completed String can overlap its UTF8 hash input. Scratch is per writer.
  guard upload_emission_inventory(
      copies * nodes.to_int64(),
      bytes,
      nodes,
      copies * bytes.to_int64() + retained_units,
      bytes.to_int64(),
      depth,
    )
    is Some(working) &&
    @environment.wire_hash_construction_extent(1) is Some(hash) &&
    @execution.compose_preparation_representation([
      working,
      gcs_effect_construction_units(hash),
    ])
    is Some(peak) &&
    @execution.preparation_representation_cost(peak) is Some(e) &&
    @execution.preparation_representation_cost({
      record_headers: 12L,
      reference_slots: 24L,
      scalar_words: 12L,
      owned_utf16_units: retained_units,
      owned_wire_bytes: 0L,
    })
    is Some(r) else {
    return false
  }
  reserve(r, e)
}
