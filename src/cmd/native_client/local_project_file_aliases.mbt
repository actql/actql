///|
fn visit_project_file_aliases(
  files : LocalProjectFileInputs,
  visit : (String, String, @row_host.RowDeclaredView) -> Unit raise,
) -> Unit raise {
  for entry in files.files {
    guard files.environment_declaration(entry) is Some(declaration) else {
      stop("InvalidProjectBindings")
    }
    // Catalog order is independent of the published relation names.
    let mut listing = None
    let mut content = None
    for view in declaration.views {
      match view.resource {
        "files" if listing is None => listing = Some(view)
        "contents" if content is None => content = Some(view)
        _ => stop("InvalidProjectBindings")
      }
    }
    guard listing is Some(listing) && content is Some(content) else {
      stop("InvalidProjectBindings")
    }
    visit(entry.name, "", listing)
    visit(entry.name, ".files", listing)
    visit(entry.name, ".contents", content)
  }
}

///|
fn emit_project_file_publication(
  writer : @encode.Writer,
  files : LocalProjectFileInputs,
  environment_cid : String,
  aliases : Array[Json],
  updates : Array[Json],
) -> Unit raise {
  @encode.begin_ordered_object(writer)
  @encode.ordered_key(writer, "aliases")
  @encode.begin_array(writer)
  for entry in aliases {
    @encode.emit_json(entry, writer)
  }
  visit_project_file_aliases(files, (name, suffix, view) => {
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "name")
    @encode.string_value(
      writer,
      if suffix.is_empty() {
        name
      } else {
        name + suffix
      },
    )
    @encode.ordered_key(writer, "schemaContractCid")
    @encode.string_value(writer, view.carrier_schema_cid)
    @encode.ordered_key(writer, "sourceRef")
    @encode.string_value(writer, view.source_ref)
    @encode.ordered_key(writer, "sourceViewContractCid")
    @encode.string_value(writer, view.view_cid)
    @encode.end_object(writer)
  })
  @encode.end_array(writer)
  @encode.ordered_key(writer, "environmentCid")
  @encode.string_value(writer, environment_cid)
  guard files.publication is Some(publication) &&
    publication.stores.length() == files.files.length() else {
    stop("InvalidProjectBindings")
  }
  if !publication.stores.is_empty() {
    @encode.ordered_key(writer, "storeTargets")
    @encode.begin_array(writer)
    for index, installed in publication.stores {
      guard installed.file.ordinal == index &&
        files.environment_declaration(installed.file) is Some(declaration) &&
        physical_equal(declaration, installed.declaration) &&
        @row_host.local_file_store_target_identity(declaration) is Some(target) &&
        physical_equal(target, installed.target) else {
        stop("InvalidProjectBindings")
      }
      @encode.begin_ordered_object(writer)
      @encode.ordered_key(writer, "installationBindingCid")
      @encode.string_value(writer, installed.binding_cid)
      @encode.ordered_key(writer, "installationOwnerCid")
      @encode.string_value(writer, installed.owner_cid)
      @encode.ordered_key(writer, "name")
      @encode.string_value(writer, installed.file.name + ".files")
      @encode.ordered_key(writer, "targetRef")
      @encode.string_value(writer, target.target_ref)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
  }
  if !updates.is_empty() {
    @encode.ordered_key(writer, "updateTargets")
    @encode.begin_array(writer)
    for update in updates {
      @encode.emit_json(update, writer)
    }
    @encode.end_array(writer)
  }
  @encode.end_object(writer)
}

///|
fn project_file_publication_extent(
  bytes : Int,
  keys : Int,
  depth : Int,
) -> Int64? {
  @encode.text_writer_live_key_inventory(bytes, keys, depth).bind(writer => {
    let frames = depth.to_int64()
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers + 16L + 8L * frames,
      reference_slots: writer.reference_slots + 24L + 12L * frames,
      scalar_words: writer.scalar_words + 16L + 8L * frames,
      // One installed alias name (128 UTF-8 bytes plus a fixed suffix)
      // and the current escape/iteration objects, before the next alias.
      owned_utf16_units: writer.owned_utf16_units + 160L,
      owned_wire_bytes: 0L,
    })
  })
}

///|
fn prepare_project_file_alias_wire(
  files : LocalProjectFileInputs,
  environment_cid : String,
  aliases : Array[Json],
  updates : Array[Json],
  reserve : (Int64, Int64) -> Unit raise ClientStop,
) -> String raise ClientStop {
  let (limits, _) = @source_publication.source_publication_input_limits()
  // New aliases have ordered fixed keys. Borrowed legacy aliases can contain
  // nested request values, so the measuring frame retains their key ceiling.
  let inherited = !aliases.is_empty() || !updates.is_empty()
  let depth = if inherited { limits.max_depth } else { 4 }
  let keys = if inherited { limits.max_nodes } else { 0 }
  let measurement = project_file_publication_extent(0, keys, depth).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  reserve(0L, measurement)
  try {
    let (bytes, nodes, actual_depth) = {
      let measure = @encode.measuring_writer(
        limits.max_input_bytes,
        limits.max_nodes,
        depth,
      )
      emit_project_file_publication(
        measure, files, environment_cid, aliases, updates,
      )
      @encode.finish_measurement_usage(measure)
    }
    let execution = project_file_publication_extent(
      bytes,
      if inherited {
        nodes
      } else {
        0
      },
      actual_depth,
    ).unwrap_or_else(() => stop("InvalidProjectBindings"))
    let retained = local_host_metadata_price(
      local_host_metadata_units(1L, 0L, 1L, bytes.to_int64()),
    )
    reserve(retained, Int64::max(retained, execution))
    let writer = @encode.writer(bytes, nodes, actual_depth)
    emit_project_file_publication(
      writer, files, environment_cid, aliases, updates,
    )
    @encode.finish(writer)
  } catch {
    ClientStop(reason) => stop(reason)
    _ => stop("InvalidProjectBindings")
  }
}

///|
fn LocalCommandPreparationOriginal::require_project_file_publication(
  self : Self,
  files : LocalProjectFileInputs,
  environment : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
) -> Unit raise ClientStop {
  guard local_project_file_environment_owner_current(self, files) &&
    files.holds_journal(capture) &&
    files.publication is Some(selected) &&
    physical_equal(selected.environment, environment) &&
    self.runtime is Some(runtime) &&
    physical_equal(selected.runtime, runtime) &&
    selected.principal == principal else {
    stop("LocalBusinessOriginalUnavailable")
  }
  if capture.check_current_in_original_read() is Err(issue) {
    self.retain_primary(CommandAdoption(issue))
    stop("LocalProjectBindingsUnavailable")
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_project_file_publication(
  self : Self,
  files : LocalProjectFileInputs,
  environment : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
  aliases : Array[Json],
  updates : Array[Json],
) -> (@source_publication.PreparedPublishedQueryEnvironment, String) raise ClientStop {
  self.require_project_file_publication(files, environment, capture, principal)
  let authorized = check_project_file_catalog_read(files, principal, tuple => {
    capture.authorize_in_original_read(tuple)
  })
  if authorized is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(
    authorized,
    stage=Some("project-file-lookup-account"),
  )
  let wire = prepare_project_file_alias_wire(
    files,
    @checked.checking_environment_cid(environment),
    aliases,
    updates,
    local_host_metadata_prepare,
  )
  let result = @source_publication.prepare_published_query_environment(
    environment,
    wire,
    construction_funding=Some((retained, execution) => {
      guard local_project_registry_cost(retained) is Some(hold) &&
        local_project_registry_cost(execution) is Some(peak) else {
        return false
      }
      match self.prepare_host_metadata(hold, Int64::max(hold, peak)) {
        Ok(_) => true
        Err(issue) => {
          self.retain_primary(issue)
          false
        }
      }
    }),
  )
  let prepared = match result {
    Ok(value) => value
    Err(issue) => {
      self.retain_primary(CommandProjectMock(Publication(issue)))
      stop("InvalidProjectBindings")
    }
  }
  self.require_project_file_publication(files, environment, capture, principal)
  (prepared, wire)
}
