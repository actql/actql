///|
type GcsEffectOriginalFunding = (Int64, Int64) -> Bool

///|
fn gcs_effect_fund_environment_phase(
  fund : GcsEffectOriginalFunding?,
  retained : @environment.RegistryConstructionExtent?,
  peak : @environment.RegistryConstructionExtent?,
) -> Bool {
  guard fund is Some(reserve) else { return true }
  guard retained is Some(kept) &&
    peak is Some(work) &&
    @execution.preparation_retained_capacity([
      @execution.preparation_registry_units(kept),
    ])
    is Some(output) &&
    @execution.preparation_retained_capacity([
      @execution.preparation_registry_units(work),
    ])
    is Some(construction) &&
    @execution.preparation_branch_capacity(
      [output, construction],
      outputs=Some([output]),
    )
    is Some(quote) else {
    return false
  }
  reserve(
    @execution.execution_capacity_retained_bytes(quote),
    @execution.execution_capacity_execution_bytes(quote),
  )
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
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=32L, references=48L, words=24L),
        Instances(n, field, copies=18L),
        Instances(n, child, copies=6L),
        Records(n, headers=24L, references=32L, words=24L),
      ],
      [
        OwnedText(connector_units.to_int64(), copies=1L),
        OwnedText(12L, copies=1L),
        OwnedText(connector_units.to_int64(), copies=6L * n),
        OwnedText(104L, copies=n),
      ],
    )
    is Some(lookups) &&
    @execution.preparation_representation_cost(lookups) is Some(peak) else {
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
  guard @execution.preparation_data_json_emission_units(
      [(nodes.to_int64(), copies)],
      bytes,
      nodes,
      [
        OwnedText(bytes.to_int64(), copies~),
        OwnedText(retained_units, copies=1L),
        OwnedWire(bytes.to_int64(), copies=1L),
      ],
      depth,
    )
    is Some(working) &&
    @environment.wire_hash_construction_extent(1) is Some(hash) &&
    @execution.preparation_closed_capacity(
      [working, @execution.preparation_registry_units(hash)],
      [
        {
          record_headers: 12L,
          reference_slots: 24L,
          scalar_words: 12L,
          owned_utf16_units: retained_units,
          owned_wire_bytes: 0L,
        },
      ],
    )
    is Some(quote) else {
    return false
  }
  reserve(
    @execution.execution_capacity_retained_bytes(quote),
    @execution.execution_capacity_execution_bytes(quote),
  )
}
