///|
priv struct LocalProjectFileEnvironmentShape {
  members : Int
  snapshots : Int
  catalogs : Int
  manifest_entries : Int
  root_fields : Int
}

///|
fn LocalProjectFileInputs::environment_declaration(
  self : Self,
  entry : LocalProjectFileInput,
) -> @row_host.RowDeclaration? {
  guard self.owns_file(entry) &&
    entry.declaration is Some((declaration, _, _)) &&
    declaration.connector_id == entry.name &&
    @row_host.local_file_store_target_identity(declaration) is Some(target) &&
    target.root == entry.root else {
    return None
  }
  Some(declaration)
}

///|
fn local_project_registry_cost(
  extent : @compiler_environment.RegistryConstructionExtent,
) -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: extent.record_headers,
    reference_slots: extent.reference_slots,
    scalar_words: extent.scalar_words,
    owned_utf16_units: extent.owned_utf16_units,
    owned_wire_bytes: extent.owned_wire_bytes,
  })
}

///|
fn local_project_file_environment_assembly_quote(
  base : @compiler_environment.WireEnvironment,
  files : LocalProjectFileInputs,
  supply_lookup : Bool,
) -> Int64? {
  let (initial_bytes, initial_nodes, initial_members) = @compiler_environment.usage(
    base,
  )
  // The shape is the base plus exact retained declarations. The two new
  // evidence members per view come from the existing 4,096 B, 64-node writers.
  let mut bytes = initial_bytes.to_int64() + 256L
  let mut nodes = initial_nodes.to_int64() + 8L
  if supply_lookup {
    // Reserve the missing member's bounded wire and parse geometry.
    bytes += 384L
    nodes += 16L
  }
  let mut members = initial_members.to_int64()
  for entry in files.files {
    guard files.environment_declaration(entry) is Some(declaration) &&
      @row_host.local_file_store_declaration_wires(declaration)
      is Some((command, mapping, _)) else {
      return None
    }
    let count = declaration.views.length().to_int64()
    bytes += 2L * count * 4096L
    nodes += 2L * count * 64L
    members += 2L * count +
      declaration.contracts.length().to_int64() +
      declaration.view_bodies.length().to_int64() +
      4L
    for
      wire in [
        declaration.catalog,
        declaration.manifest_entry,
        command,
        mapping,
        ..declaration.contracts,
        ..declaration.view_bodies,
      ] {
      guard @scalar.admit_utf8_length(wire, 4000000) is Ok(width) else {
        return None
      }
      bytes += width.to_int64() + 1L
      // Every JSON node has a separate byte in these sealed inputs.
      nodes += width.to_int64()
    }
  }
  guard bytes > 0L &&
    bytes <= 4000000L &&
    nodes > 0L &&
    nodes <= 400000L &&
    @source.json_literal_construction_extent(bytes.to_int(), nodes.to_int(), 64)
    is Some(parsed) &&
    @encode.text_writer_construction_inventory(
      bytes.to_int(),
      nodes.to_int(),
      64,
    )
    is Some(writer) else {
    return None
  }
  // Parsed member forest and copied section arrays survive the member
  // canonicalization/sorting. Retained member texts bound at most one complete
  // output's bytes. One active canonical tree and writer serve both final emits.
  @execution.preparation_representation_cost({
    record_headers: 2L * parsed.record_headers +
    writer.record_headers +
    8L * members +
    32L,
    reference_slots: 2L * parsed.reference_slots +
    writer.reference_slots +
    16L * members +
    64L,
    scalar_words: 2L * parsed.scalar_words +
    writer.scalar_words +
    5L * members +
    32L,
    owned_utf16_units: 2L * parsed.owned_utf16_units +
    writer.owned_utf16_units +
    3L * bytes +
    71L * members,
    owned_wire_bytes: bytes + 256L,
  })
}

///|
fn local_project_file_environment_wire(
  base : @checked.CheckEnvironment,
  files : LocalProjectFileInputs,
  lookup : Json?,
) -> (String, String, LocalProjectFileEnvironmentShape) raise {
  let members = local_project_source_environment_members(base, lookup)
  let commands = match members.body.get("command_contracts") {
    None => []
    Some(Array(values)) => values.copy()
    _ => stop("InvalidProjectBindings")
  }
  for entry in files.files {
    guard files.environment_declaration(entry) is Some(declaration) &&
      @row_host.local_file_store_declaration_wires(declaration)
      is Some((command, mapping, _)) else {
      stop("InvalidProjectBindings")
    }
    members.add_declaration(declaration, _ => ())
    commands.push(local_project_mock_json(command))
    members.mappings.push(local_project_mock_json(mapping))
  }
  // Command Registry membership is separate from the Catalog entry and the
  // Mapping. Reuse the environment's existing member ordering and refusal.
  members.body["command_contracts"] = local_project_mock_members(commands).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  let shape = {
    members: members.catalogs.length() +
    members.contracts.length() +
    members.views.length() +
    members.schemas.length() +
    members.capabilities.length() +
    members.mappings.length() +
    commands.length() +
    @compiler_environment.member_count(
      @checked.checking_environment_wire(base),
      ModelTaskContracts,
    ),
    snapshots: members.schemas.length(),
    catalogs: members.catalogs.length(),
    manifest_entries: members.entries.length(),
    root_fields: members.body.length() +
    (if members.body.contains("connector_manifest") { 0 } else { 1 }),
  }
  let (wire, cid) = members.finish()
  (wire, cid, shape)
}

///|
fn local_project_file_environment_geometry(
  wire : String,
  shape : LocalProjectFileEnvironmentShape,
) -> @compiler_environment.WireAdmissionConstructionGeometry raise ClientStop {
  let preflight = @source.start_json_source_preflight(
    wire,
    { max_input_bytes: 4000000, max_nodes: 400000, max_depth: 64, },
    data_keys=true,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  defer @source.cancel_json_source_preflight(preflight)
  while true {
    match @source.advance_json_source_preflight(preflight, 4096).unwrap() {
      @source.JsonSourceContinue(..) => ()
      @source.JsonSourceFailed(_) => stop("InvalidProjectBindings")
      @source.JsonSourceReady(g, ..) =>
        return {
          bytes: g.input_bytes,
          nodes: g.node_upper,
          depth: g.depth_upper,
          fields: g.fields,
          objects: g.objects,
          arrays: g.arrays,
          root_fields: shape.root_fields,
          max_fields: g.fields,
          key_utf16_units: g.quoted_raw_utf16_units,
          max_key_utf16_units: g.longest_quoted_raw_utf16,
          members: shape.members,
          snapshots: shape.snapshots,
          catalogs: shape.catalogs,
          manifest_entries: shape.manifest_entries,
        }
    }
  }
  stop("InvalidProjectBindings")
}

///|
fn local_project_file_lookup_omitted(
  base : @compiler_environment.WireEnvironment,
) -> Bool raise ClientStop {
  let policy = @compiler_environment.host_policy(base)
  let count = @decode.object_length(policy).unwrap_or_else(() => {
    stop("InvalidProjectBindings")
  })
  for index in 0..<count {
    guard @decode.field_at(policy, index) is Some((key, _)) else {
      stop("InvalidProjectBindings")
    }
    if key == "lookup_execution" {
      return false
    }
  }
  true
}

///|
fn local_project_file_lookup_policy(
  transfer_ceiling : Int64?,
) -> Json raise ClientStop {
  let service = local_project_file_declaration_limits
  let page = service.max_page_bytes.to_int64()
  let total = @execution.checked_preparation_add_product(
      0L,
      service.max_files.to_int64(),
      service.max_pages.to_int64(),
    )
    .bind(pages => @execution.checked_preparation_add_product(0L, pages, page))
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let response = match transfer_ceiling {
    Some(value) if value > 0L => Int64::min(total, value)
    Some(_) => stop("InvalidProjectBindings")
    None => total
  }
  local_file_lookup_policy_wire(
    page,
    total,
    response,
    service.max_duration_ms.to_int64(),
  )
}

///|
// Raw aggregate wire and its writer/preflight state end in this frame.
// Only the original typed WireEnvironment escapes to checker admission.
fn local_project_file_admit_environment_wire(
  base : @checked.CheckEnvironment,
  files : LocalProjectFileInputs,
  supply_lookup : Bool,
  transfer_ceiling : Int64?,
) -> @compiler_environment.WireEnvironment raise ClientStop {
  let base_wire = @checked.checking_environment_wire(base)
  let peak = local_project_file_environment_assembly_quote(
    base_wire, files, supply_lookup,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  local_host_metadata_prepare(0L, peak)
  let lookup = if supply_lookup {
    Some(local_project_file_lookup_policy(transfer_ceiling))
  } else {
    None
  }
  let (wire, cid, shape) = local_project_file_environment_wire(
    base, files, lookup,
  ) catch {
    _ => stop("InvalidProjectBindings")
  }
  local_host_metadata_prepare(0L, local_host_metadata_entry_bytes)
  let geometry = local_project_file_environment_geometry(wire, shape)
  let retained = @compiler_environment.wire_admission_retained_extent(geometry)
    .bind(local_project_registry_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let parser = @compiler_environment.wire_admission_construction_extent(
      geometry,
    )
    .bind(local_project_registry_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  // The emitted wire survives beside the wire admission's parser. It is
  // constructor scratch and dies when the original typed admission returns.
  let parsing = @execution.checked_preparation_add_product(
    parser,
    wire.length().to_int64(),
    2L,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  local_host_metadata_prepare(retained, Int64::max(retained, parsing))
  native_timing_count(21)
  @run_host.admit_client_check_environment_wire(wire, cid).unwrap_or_else(() => {
    stop("InvalidProjectBindings")
  })
}

///|
fn local_project_file_environment_owner_current(
  owner : LocalCommandPreparationOriginal,
  files : LocalProjectFileInputs,
) -> Bool {
  command_preparation_invocation.val is Some(active) &&
  physical_equal(active, owner) &&
  owner.file_inputs is Some(selected) &&
  physical_equal(selected, files) &&
  owner.journal is Some(capture) &&
  files.matches_original(capture, files.selected_name) &&
  owner.journal_read_open &&
  !owner.closing &&
  !owner.closed &&
  owner.primary is None
}

///|
fn LocalCommandPreparationOriginal::prepare_project_file_check_environment(
  self : Self,
  files : LocalProjectFileInputs,
  base : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
  lookup_runtime~ : @local_host.NativeLocalPackagedRuntime?,
) -> @checked.CheckEnvironment raise ClientStop {
  guard local_project_file_environment_owner_current(self, files) &&
    files.holds_journal(capture) &&
    self.runtime is Some(_) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let authorized = check_project_file_catalog_read(files, principal, tuple => {
    capture.authorize_in_original_read(tuple)
  })
  if authorized is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(authorized, stage=Some("project-file-account"))
  // A static check has no executable provider. Start instead retains the
  // original packaged Query driver, under the same installation and Read.
  let provider_selected = match lookup_runtime {
    None => false
    Some(selected) => {
      guard self.runtime is Some(original) && physical_equal(original, selected) else {
        stop("LocalBusinessOriginalUnavailable")
      }
      local_host_metadata_prepare(0L, local_host_metadata_entry_bytes)
      if !local_project_file_lookup_omitted(
          @checked.checking_environment_wire(base),
        ) ||
        !files.files
        .iter()
        .any(file => {
          !file.content_version &&
          files.environment_declaration(file) is Some(_)
        }) {
        false
      } else {
        match selected.query_contract_assets() {
          Err(issue) => {
            self.retain_primary(CommandRuntime(issue))
            stop("PackagedLocalRuntimeChanged")
          }
          Ok(Some(_)) => true
          Ok(None) => false
        }
      }
    }
  }
  let transfer_ceiling = self.business.map(original => {
    original.profile.limits.transfer_bytes
  })
  let admitted = local_project_file_admit_environment_wire(
    base, files, provider_selected, transfer_ceiling,
  )
  let retained = @compiler_environment.empty_model_tasks_retained_extent(
      admitted,
    )
    .bind(local_project_registry_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let execution = @compiler_environment.empty_model_tasks_construction_extent(
      admitted,
    )
    .bind(local_project_registry_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  local_host_metadata_prepare(retained, Int64::max(retained, execution))
  let environment = @run_host.admit_local_relation_check_environment_from_wire(
    admitted,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  if capture.check_current_in_original_read() is Err(issue) {
    self.retain_primary(CommandAdoption(issue))
    stop("LocalProjectBindingsUnavailable")
  }
  environment
}
