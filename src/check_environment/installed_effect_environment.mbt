///|
/// With no declaration, emit the Site constructor's seed from the adopted
/// policy. With an admitted Site declaration, add its connector evidence to
/// the adopted inventory. The result is DATA for the ordinary wire reader.
pub fn project_installed_effect_environment(
  adopted : WireEnvironment,
  declaration : WireEnvironment?,
  limits : Limits,
) -> Result[(String, String), Issue] {
  try {
    let preimage = @encode.hashing_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_installed_effect_environment(
      adopted,
      declaration,
      None,
      limits,
      preimage,
    )
    let cid = "sha256:" + @encode.finish_hash_metrics(preimage).0
    let writer = @encode.writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_installed_effect_environment(
      adopted,
      declaration,
      Some(cid),
      limits,
      writer,
    )
    Ok((@encode.finish(writer), cid))
  } catch {
    @encode.OutputLimit => Err(BudgetExceeded)
    _ => Err(InvalidEnvelope)
  }
}

///|
/// Quote the two sequential outer writers and the manifest-entry writer that
/// can run while either is open. All input cursors are already admitted DATA.
pub fn installed_effect_environment_projection_extent(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  manifest_merge~ : Bool,
) -> RegistryConstructionExtent? {
  guard wire_text_construction_extent(bytes, nodes, depth) is Some(text) &&
    @encode.hash_writer_construction_inventory(nodes, depth) is Some(hash) else {
    return None
  }
  let traversal = wire_traversal_construction_extent(depth + 1)
  let count = if manifest_merge { 2L } else { 1L }
  Some({
    record_headers: text.record_headers +
    count * (hash.record_headers + traversal.record_headers),
    reference_slots: text.reference_slots +
    count * (hash.reference_slots + traversal.reference_slots),
    scalar_words: text.scalar_words +
    count * (hash.scalar_words + traversal.scalar_words),
    owned_utf16_units: text.owned_utf16_units +
    count * (hash.owned_utf16_units + 142L),
    owned_wire_bytes: count * hash.owned_wire_bytes,
  })
}

///|
fn emit_installed_effect_environment(
  adopted : WireEnvironment,
  declaration : WireEnvironment?,
  identity : String?,
  limits : Limits,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "command_contracts")
  emit_installed_effect_members(adopted, declaration, CommandContracts, writer)
  @encode.key(writer, "connector_capabilities")
  emit_installed_effect_members(
    adopted,
    declaration,
    ConnectorCapabilities,
    writer,
  )
  @encode.key(writer, "connector_catalogs")
  emit_installed_effect_members(adopted, declaration, ConnectorCatalogs, writer)
  if declaration is Some(effect) {
    @encode.key(writer, "connector_manifest")
    emit_installed_effect_manifest(adopted, effect, limits, writer)
  }
  @encode.key(writer, "contract_registry")
  emit_installed_effect_members(adopted, declaration, ContractRegistry, writer)
  if identity is Some(cid) {
    @encode.key(writer, "evidence_bundle_cid")
    @encode.string_value(writer, cid)
  }
  @encode.key(writer, "host_policy_profile")
  emit_host_policy(adopted, writer)
  @encode.key(writer, "mapping_contracts")
  emit_installed_effect_members(adopted, declaration, MappingContracts, writer)
  @encode.key(writer, "model_task_contracts")
  emit_installed_effect_members(
    adopted,
    declaration,
    ModelTaskContracts,
    writer,
  )
  @encode.key(writer, "schema_snapshots")
  emit_installed_effect_members(adopted, declaration, SchemaSnapshots, writer)
  @encode.key(writer, "source_views")
  emit_installed_effect_members(adopted, declaration, SourceViews, writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-check-environment/0.1")
  @encode.end_object(writer)
}

///|
fn emit_installed_effect_members(
  adopted : WireEnvironment,
  declaration : WireEnvironment?,
  section : Section,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  if declaration is Some(effect) {
    let original = adopted.sections[position(section)]
    let added = match section {
      CommandContracts | ModelTaskContracts => []
      _ => effect.sections[position(section)]
    }
    let mut index = 0
    for entry in original {
      while index < added.length() && added[index].cid < entry.cid {
        emit_cursor(added[index].cursor, writer, false)
        index += 1
      }
      // Canonical member digests order/deduplicate DATA only. The caller
      // constructs a fresh checker and publication from the completed wire.
      if index < added.length() && added[index].cid == entry.cid {
        index += 1
      }
      emit_cursor(entry.cursor, writer, false)
    }
    for next in index..<added.length() {
      emit_cursor(added[next].cursor, writer, false)
    }
  }
  @encode.end_array(writer)
}

///|
/// An installed row Effect declaration carries its one registration entry.
/// Other installed connectors in the adopted manifest stay selected.
fn emit_installed_effect_manifest(
  adopted : WireEnvironment,
  declaration : WireEnvironment,
  limits : Limits,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  guard declaration.manifest is Some(manifest) &&
    @decode.lookup_original_field(manifest, "connectors") is Some(entries) &&
    @decode.array_length(entries) == Some(1) &&
    @decode.element_at(entries, 0) is Some(added) else {
    raise @encode.InvalidStructure
  }
  let added_cid = hash(added, limits, false).0
  @encode.begin_object(writer)
  @encode.key(writer, "connectors")
  @encode.begin_array(writer)
  let mut inserted = false
  if adopted.manifest is Some(manifest) &&
    @decode.lookup_original_field(manifest, "connectors") is Some(entries) {
    for index in 0..<@decode.array_length(entries).unwrap() {
      let entry = @decode.element_at(entries, index).unwrap()
      if !inserted {
        let cid = hash(entry, limits, false).0
        if added_cid < cid {
          emit_cursor(added, writer, false)
        }
        inserted = added_cid <= cid
      }
      emit_cursor(entry, writer, false)
    }
  }
  if !inserted {
    emit_cursor(added, writer, false)
  }
  @encode.end_array(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-connectors/0.1")
  @encode.end_object(writer)
}
