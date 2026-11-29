///|
// The selected connection ordinal and original Root remain bound to the
// adopted Command Read. Each physical Source still needs its checked Request.
priv struct LocalProjectFileInputs {
  connections : @run_host.ClientProjectConnections
  files : Array[LocalProjectFileInput]
  mut capture : @local_host.NativeLocalJournalCapture?
  selected_name : String
  mut publication : LocalProjectFilePublication?
}

///|
priv struct LocalProjectFilePublication {
  environment : @checked.CheckEnvironment
  runtime : @local_host.NativeLocalPackagedRuntime
  principal : String
  stores : Array[LocalProjectFileStoreInstallation]
}

///|
priv struct LocalProjectFileInput {
  connections : @run_host.ClientProjectConnections
  ordinal : Int
  name : String
  root : String
  content_version : Bool
  mut declaration : (@row_host.RowDeclaration, String, String)?
}

///|
fn LocalProjectFileInputs::owns_file(
  self : Self,
  entry : LocalProjectFileInput,
) -> Bool {
  self.files.get(entry.ordinal) is Some(original) &&
  physical_equal(original, entry) &&
  physical_equal(entry.connections, self.connections) &&
  self.connections.at(entry.ordinal) is Some((entry_name, "local", _)) &&
  entry_name == entry.name &&
  self.connections.local_file_at(entry.ordinal)
  is @run_host.LocalFile(_, version) &&
  version == entry.content_version &&
  entry.root.has_prefix("/")
}

///|
fn LocalProjectFileInputs::matches_original(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  name : String,
) -> Bool {
  self.holds_journal(capture) &&
  self.selected_name == name &&
  self.files.length() == self.connections.count() &&
  self.files.iter().all(entry => self.owns_file(entry))
}

///|
fn LocalProjectFileInputs::holds_journal(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> Bool {
  self.capture is Some(original) && physical_equal(original, capture)
}

///|
// The File carrier can outlive its command slot. Release its exact Journal
// borrow after the original descriptor acknowledgement, inside Host Read cleanup.
fn LocalProjectFileInputs::return_journal_after_cleanup(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
) -> Bool {
  guard self.holds_journal(capture) && capture.descriptor_cleanup_acknowledged() else {
    return false
  }
  self.capture = None
  true
}

///|
fn LocalCommandPreparationOriginal::admit_project_connections(
  self : Self,
  wire : String,
) -> @run_host.ClientProjectConnections raise ClientStop {
  let cost = @run_host.client_project_connections_admission_construction_inventory(
      wire,
    )
    .bind(@execution.preparation_representation_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  let funded = self.prepare_host_metadata(0L, cost)
  if funded is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(funded, stage=Some("project-connections"))
  let admitted = @run_host.admit_client_project_connections(wire).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  // An empty declaration returns only the existing source-free facts. Only
  // the nonempty nominal original escapes this constructor into Project input.
  if admitted.count() > 0 {
    let retained = local_project_connections_retained_extent(admitted).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    let funded = self.prepare_host_metadata(retained, retained)
    if funded is Err(issue) {
      self.retain_primary(issue)
    }
    command_preparation_result(funded, stage=Some("project-connections-retain"))
  }
  admitted
}

///|
fn local_project_connections_retained_extent(
  original : @run_host.ClientProjectConnections,
) -> Int64? {
  let count = original.count().to_int64()
  let mut text = 0L
  for index in 0..<original.count() {
    guard original.at(index) is Some((name, connector, span)) else {
      return None
    }
    text += name.length().to_int64() +
      connector.length().to_int64() +
      span.length().to_int64()
    if original.local_file_at(index) is @run_host.LocalFile(root, _) {
      text += root.length().to_int64()
    }
  }
  // The exact input wire is already funded by its Reader. The new records,
  // entry array (including growth slack), and span/value texts escape; the
  // parser, encoder and indexing scratch have returned before retention grows.
  @execution.preparation_representation_cost({
    record_headers: 4L + 6L * count,
    reference_slots: 4L + 9L * count,
    scalar_words: 4L + 4L * count,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  })
}

///|
fn local_project_file_path_extent(
  parent : String,
  authored : String,
) -> (Int64, Int64)? {
  let units = parent.length().to_int64() + authored.length().to_int64() + 1L
  let mut components = 2L
  for part in [parent, authored] {
    for unit in part.iter() {
      if unit == '/' {
        components += 1L
      }
    }
  }
  // The retained exact name tuple and resolved String alias the admitted
  // name. During resolution, the joined input, split pieces, array growth,
  // joined result, and its existing path validation may all still be live.
  guard @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 9L,
      scalar_words: 4L,
      owned_utf16_units: units,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: 8L + 6L * components,
      reference_slots: 17L + 16L * components,
      scalar_words: 8L + 4L * components,
      owned_utf16_units: 8L * units,
      owned_wire_bytes: 0L,
    })
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
fn LocalCommandPreparationOriginal::select_project_file_inputs(
  self : Self,
  parent : String,
  capture : @local_host.NativeLocalJournalCapture,
  selected_name : String,
  connections : @run_host.ClientProjectConnections,
) -> LocalProjectFileInputs raise ClientStop {
  let count = connections.count()
  guard count > 0 &&
    count <= 128 &&
    @execution.preparation_array_representation(1L, count.to_int64(), false)
    is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      record_headers: array.record_headers + 2L,
      reference_slots: array.reference_slots + 7L,
    })
    is Some(bytes) else {
    stop("LocalProjectBindingsUnavailable")
  }
  let funded = self.prepare_host_metadata(bytes, bytes)
  if funded is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(funded, stage=Some("project-file-selection"))
  let files : Array[LocalProjectFileInput] = Array(capacity=count)
  for ordinal in 0..<count {
    match connections.local_file_at(ordinal) {
      @run_host.LocalFile(root, content) => {
        guard connections.at(ordinal) is Some((name, "local", _)) &&
          @scalar.admit_utf8_length(name, 128) is Ok(_) &&
          local_project_file_path_extent(parent, root) is Some((r, e)) else {
          stop("InvalidProjectBindings")
        }
        let funded = self.prepare_host_metadata(r, e)
        if funded is Err(issue) {
          self.retain_primary(issue)
        }
        command_preparation_result(funded, stage=Some("project-file-root"))
        let absolute = local_project_absolute_path(
          parent,
          root,
          ordinary_file=true,
          ordinary_directory=true,
        )
        if @scalar.admit_utf8_length(absolute, 4096) is Err(_) {
          stop("InvalidProjectConfigurationPath")
        }
        files.push({
          connections,
          ordinal,
          name,
          root: absolute,
          content_version: content,
          declaration: None,
        })
      }
      // Other live suppliers remain unavailable until they have their own
      // installed admission. They cannot use a different Local connection.
      @run_host.NotLocal => stop("LocalProjectBindingsUnavailable")
      @run_host.InvalidRoot | @run_host.UnsupportedVersion =>
        stop("InvalidProjectBindings")
    }
  }
  {
    connections,
    files,
    capture: Some(capture),
    selected_name,
    publication: None,
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_adopted_file_inputs(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  root : String,
  selected : String?,
  principal : String,
) -> Unit raise ClientStop {
  guard selected is Some(name) else { return }
  guard self.journal is Some(original) &&
    physical_equal(original, capture) &&
    self.file_inputs is None &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    stop("LocalFileConnectionsOriginalNotSelected")
  }
  let body = local_host_result(
    capture.selected_configuration_in_original_read(name),
  )
  let bytes = local_host_metadata_price(
    local_host_metadata_units(1L, 1L, 2L, body.length().to_int64()),
  )
  let funded = self.prepare_host_metadata(bytes, bytes)
  if funded is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(funded, stage=Some("project-file-settings"))
  let wire = @utf8.decode(body) catch { _ => stop("InvalidProjectBindings") }
  let connections = self.admit_project_connections(wire)
  let files = self.select_project_file_inputs(root, capture, name, connections)
  guard self.file_inputs is None &&
    files.matches_original(capture, name) &&
    self.journal is Some(current) &&
    physical_equal(current, capture) &&
    capture.selected_configuration_in_original_read(name) is Ok(current_body) &&
    physical_equal(current_body, body) else {
    stop("LocalFileConnectionsOriginalNotSelected")
  }
  self.file_inputs = Some(files)
  command_preparation_result(self.prepare_project_file_declarations(files))
  let authority = check_project_file_catalog_read(files, principal, tuple => {
    capture.authorize_in_original_read(tuple)
  })
  if authority is Err(issue) {
    self.retain_primary(issue)
  }
  command_preparation_result(authority, stage=Some("project-file-account"))
}

///|
// Match the installed Local files/contents declaration service profile. The
// physical Source and each accepted Request own their independent bounds.
let local_project_file_declaration_limits : @row_host.LocalFileSourceDeclarationLimits = {
  max_files: 1000,
  max_entries: 10000,
  max_pages: 64,
  max_attempts: 64,
  max_listing_bytes: 16777216,
  max_duration_ms: 30000,
  max_path_bytes: 4096,
  max_page_bytes: 1048576,
}

///|
fn local_project_file_declaration_retained_extent(
  declaration : @row_host.RowDeclaration,
  scope : String,
  version : String,
) -> Int64? {
  // The declaration's exact escaped text and view/field arrays leave the
  // constructor. Parser, writer, hash and carrier geometry are temporary.
  let mut text = declaration.catalog.length().to_int64() +
    declaration.catalog_cid.length().to_int64() +
    declaration.manifest_entry.length().to_int64() +
    declaration.manifest_entry_cid.length().to_int64() +
    scope.length().to_int64() +
    version.length().to_int64()
  let mut body_count = declaration.contracts.length().to_int64() +
    declaration.view_bodies.length().to_int64()
  guard @row_host.local_file_store_declaration_wires(declaration)
    is Some((command, mapping, identity)) &&
    @row_host.local_file_store_target_identity(declaration) is Some(target) else {
    return None
  }
  body_count += 3L
  text += command.length().to_int64() +
    mapping.length().to_int64() +
    identity.length().to_int64() +
    target.target_ref.length().to_int64() +
    target.resource_identity_cid.length().to_int64() +
    target.mapping_cid.length().to_int64() +
    target.command_cid.length().to_int64()
  for wire in declaration.contracts {
    text += wire.length().to_int64()
  }
  for wire in declaration.view_bodies {
    text += wire.length().to_int64()
  }
  let mut fields = 0L
  for view in declaration.views {
    text += view.source_ref.length().to_int64() +
      view.view_cid.length().to_int64() +
      view.carrier_schema_cid.length().to_int64() +
      view.data_policy_cid.length().to_int64()
    fields += view.fields.length().to_int64()
    for field in view.fields {
      text += field.length().to_int64()
    }
  }
  let views = declaration.views.length().to_int64()
  @execution.preparation_representation_cost({
    // The original Root is already paid by its connection selection.
    record_headers: 27L + 12L * views + body_count + fields,
    reference_slots: 42L + 16L * views + 2L * (body_count + fields),
    scalar_words: 16L + 8L * views,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  })
}

///|
fn LocalCommandPreparationOriginal::prepare_project_file_declarations(
  self : Self,
  files : LocalProjectFileInputs,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard self.file_inputs is Some(owned) &&
    physical_equal(owned, files) &&
    self.journal is Some(capture) &&
    files.matches_original(capture, files.selected_name) &&
    capture.check_current_in_original_read() is Ok(_) &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    return Err(CommandUnavailable)
  }
  for entry in files.files {
    guard entry.declaration is None &&
      files.matches_original(capture, files.selected_name) else {
      return Err(CommandUnavailable)
    }
    let mut funding_issue = None
    let (declaration, scope, version) = match
      @row_host.issue_local_file_source_declaration(
        entry.name,
        entry.root,
        entry.content_version,
        local_project_file_declaration_limits,
        before_construction=Some(peak => {
          match self.prepare_host_metadata(0L, peak) {
            Ok(_) => Ok(())
            Err(issue) => {
              funding_issue = Some(issue)
              Err(@row_host.InvalidState)
            }
          }
        }),
      ) {
      Ok(value) => value
      Err(issue) =>
        return Err(funding_issue.unwrap_or(CommandBusinessQueryRow(issue)))
    }
    guard local_project_file_declaration_retained_extent(
        declaration, scope, version,
      )
      is Some(retained) else {
      return Err(CommandUnavailable)
    }
    // The physical Content reader uses the existing installed row profile
    // on the same checked view. The profiled declaration keeps the original
    // Catalog, view and STORE target objects.
    guard declaration.views
      .iter()
      .find_first(view => view.resource == "contents")
      is Some(contents) &&
      @row_host.installed_row_read_profile_binding_construction_inventory(
        declaration,
      ).bind(@execution.preparation_representation_cost)
      is Some(working) &&
      @execution.checked_preparation_add_product(retained, working, 1L)
      is Some(peak) else {
      return Err(CommandUnavailable)
    }
    match self.prepare_host_metadata(0L, peak) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    guard entry.declaration is None &&
      files.matches_original(capture, files.selected_name) else {
      return Err(CommandUnavailable)
    }
    let profiled = match
      @row_host.bind_installed_row_read_profile(
        declaration,
        contents.source_ref,
      ) {
      Ok(value) => value
      Err(issue) => return Err(CommandBusinessSource(Mapping(issue)))
    }
    guard @row_host.row_declaration_file_read_profile(
        profiled,
        contents.source_ref,
      )
      is Some(profile) &&
      @publication.publication_contract_representation_extent(
        profile, 32, 2, 8192,
      )
      is Ok(extent) &&
      @execution.canonical_preparation_retained_bytes(
        extent.canonical,
        extent.contract_records + extent.contract_strings + 4L,
        8L * extent.contract_records + extent.contract_strings + 16L,
        4L * extent.contract_records + 4L,
        extent.contract_text_utf16_units,
      )
      is Some(profile_bytes) &&
      @execution.checked_preparation_add_product(retained, profile_bytes, 1L)
      is Some(combined) else {
      return Err(CommandUnavailable)
    }
    match self.prepare_host_metadata(combined, combined) {
      Ok(_) if entry.declaration is None &&
        files.matches_original(capture, files.selected_name) =>
        entry.declaration = Some((profiled, scope, version))
      Ok(_) => return Err(CommandUnavailable)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
// Structured Programs can resolve a declared View directly from Catalog.
// Admit every added View before constructing that Catalog; alias filtering
// alone cannot enforce this boundary.
fn check_project_file_catalog_read(
  files : LocalProjectFileInputs,
  principal : String,
  authorize : (@authorization.AccessTuple) -> Result[
    @authorization.AccountOutcome,
    @local_host.NativeLocalAdoptionIssue,
  ],
) -> Result[Unit, LocalCommandPreparationIssue] {
  for entry in files.files {
    guard files.owns_file(entry) &&
      entry.declaration is Some((declaration, _, _)) else {
      return Err(CommandUnavailable)
    }
    for view in declaration.views {
      match
        authorize({
          principal,
          connection: entry.name,
          resource: view.resource,
          operation: "read",
        }) {
        Ok(@authorization.Allow(_)) => ()
        Ok(_) =>
          return Err(CommandApplication("LocalProjectBindingsUnavailable"))
        Err(issue) => return Err(CommandAdoption(issue))
      }
    }
  }
  Ok(())
}
