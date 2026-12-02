///|
// Original declaration DATA only. The actual Source owner must separately
// open the retained payload locator under its checked Request/current scope.
priv struct LocalProjectMockSourceDeclaration {
  _retained_provider_namespace : String
  _retained_connection : String
  _retained_entry : Json
  _retained_scope_cid : String
  _retained_declaration : @row_host.RowDeclaration
  _retained_files : Array[LocalProjectMockFileBinding]
  _retained_rows : Array[LocalProjectMockRowBinding]
  _retained_writes : Array[LocalProjectMockWriteDeclaration]
}

///|
// Original adapter writer/parser ceilings, also read by its construction quote.
let local_project_mock_relation_wire_bytes : Int32 = 4000000

///|
let local_project_mock_relation_wire_nodes : Int32 = 400000

///|
let local_project_mock_relation_wire_depth : Int32 = 64

///|
// Mechanical adapter encoding under the existing Relation declaration bounds.
// Common remains the only schema/acquisition/correlation/contract checker.
fn local_project_mock_relation_wire(
  value : Json,
) -> Result[String, @row_host.RowHostIssue] {
  try {
    let canonical = @canonical.from_json(
      value,
      local_project_mock_relation_wire_nodes,
      local_project_mock_relation_wire_depth,
      local_project_mock_relation_wire_bytes,
      data_keys=true,
    )
    Ok(
      @canonical.stringify_value(
        canonical, local_project_mock_relation_wire_bytes, local_project_mock_relation_wire_nodes,
        local_project_mock_relation_wire_depth,
      ),
    )
  } catch {
    _ => Err(@row_host.RowHostIssue::InvalidSpecification)
  }
}

///|
// Preserve every original view field, translating only the public document
// form into the EXISTING Relation restore API. Unknown fields reach that
// same strict Common reader; the Host introduces no field/type allowlist.
fn local_project_mock_relation_input(
  entry : Json,
) -> Result[String, @row_host.RowHostIssue] {
  @row_host.project_relation_declaration_input(
    entry, local_project_mock_relation_wire_bytes, local_project_mock_relation_wire_nodes,
    local_project_mock_relation_wire_depth,
  )
}

///|
// These selections already share the Project's one exact data file. Compare
// structural path components without building another inventory or joining key
// strings. Equal paths and either prefix describe overlapping collections.
fn local_project_mock_collection_overlaps(
  selected : Array[String],
  previous : Array[String],
) -> Bool {
  for index in 0..<Int32::min(selected.length(), previous.length()) {
    if selected[index] != previous[index] {
      return false
    }
  }
  true
}

///|
fn local_project_mock_conflicts_with_writes(
  path : Array[String],
  rows : Array[LocalProjectMockRowBinding],
  writes : Array[LocalProjectMockWriteDeclaration],
  end : Int32,
) -> Bool {
  if writes.is_empty() {
    return false
  }
  for index in 0..<end {
    let row = rows[index]
    if local_project_mock_collection_overlaps(
        path,
        row._retained_selection.items_path,
      ) &&
      writes.any(write => write.mapping.resource == row.view.resource) {
      return true
    }
  }
  false
}

///|
// The caller retains all preceding admitted source selections. This scan
// borrows only their existing bounded Catalog data, before Account or I/O.
fn local_project_mock_check_writable_collections(
  rows : Array[LocalProjectMockRowBinding],
  writes : Array[LocalProjectMockWriteDeclaration],
  previous : Array[LocalProjectMockSourceDeclaration],
) -> Bool {
  if writes.is_empty() {
    return true
  }
  for index in 0..<rows.length() {
    let row = rows[index]
    if writes.any(write => write.mapping.resource == row.view.resource) {
      let path = row._retained_selection.items_path
      if local_project_mock_conflicts_with_writes(path, rows, writes, index) {
        return false
      }
      for source in previous {
        if local_project_mock_conflicts_with_writes(
            path,
            source._retained_rows,
            source._retained_writes,
            source._retained_rows.length(),
          ) {
          return false
        }
      }
    }
  }
  true
}

///|
// Assemble the checked Relation File declarations shared by Project and
// installed File selection. The caller retains the catalog, connection and
// locator originals and separately owns any Mapping or physical Read.
fn local_native_file_source_declaration(
  connection : String,
  provider : String,
  catalog_wire : String,
  entry_wire : String,
  data_file : String,
) -> Result[
  (Json, @row_host.RowDeclaration, Array[LocalProjectMockFileBinding], String),
  @row_host.RowHostIssue,
] {
  // The caller owns the original entry from the admitted Common catalog.
  let entry = @json.parse(entry_wire) catch {
    _ => return Err(InvalidSpecification)
  }
  let input = match local_project_mock_relation_input(entry) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match
    @row_host.restore_relation_row_declaration(
      connection,
      "declared_file",
      "declared_file/0.1",
      input,
      None,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let files = match
    local_project_mock_file_bindings(connection, entry, declaration, data_file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  local_project_mock_file_declaration(
    connection, provider, catalog_wire, entry, data_file, declaration, files,
  ).map(result => (entry, result.0, result.1, result.2))
}

///|
fn LocalProjectMockDeclarations::prepare_source_declarations(
  self : Self,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[Unit, LocalProjectMockModelIssue] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.sources_started {
    return Err(AlreadyPreparing)
  }
  self.sources_started = true
  if self._retained_catalog.count() != self._retained_connections.count() {
    self.model_failure = Some(
      Source(@row_host.RowHostIssue::InvalidSpecification),
    )
    return Err(self.model_failure.unwrap())
  }
  for index in 0..<self._retained_catalog.count() {
    let (connection, wire) = self._retained_catalog.at(index).unwrap()
    let mut selected = None
    for connection_index in 0..<self._retained_connections.count() {
      if self._retained_connections.at(connection_index).unwrap().0 ==
        connection {
        selected = Some(
          self._retained_connections.at(connection_index).unwrap().1,
        )
      }
    }
    guard selected is Some(provider) else {
      self.model_failure = Some(ForeignOriginal)
      return Err(ForeignOriginal)
    }
    let (entry, declaration, files, scope) = match
      local_native_file_source_declaration(
        connection,
        provider,
        self._retained_catalog.original_wire(),
        wire,
        self._retained_data_file,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Source(issue))
        return Err(Source(issue))
      }
    }
    let writes = match
      local_project_mock_write_declarations(entry, declaration) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Mapping(issue))
        return Err(Mapping(issue))
      }
    }
    let rows = match
      local_project_mock_row_bindings(
        entry,
        declaration,
        files,
        self._retained_data_file,
        fund_ordered~,
      ) {
      Ok(value) => value
      Err(issue) => {
        self.model_failure = Some(Source(issue))
        return Err(Source(issue))
      }
    }
    if !local_project_mock_check_writable_collections(
        rows,
        writes,
        self.sources,
      ) {
      self.model_failure = Some(OverlappingWritableCollections)
      return Err(OverlappingWritableCollections)
    }
    // Keep the same declaration before constructing the next sibling. These
    // are contracts, not installation members, physical Sources or read grants.
    self.sources.push({
      _retained_provider_namespace: provider,
      _retained_connection: connection,
      _retained_entry: entry,
      _retained_scope_cid: scope,
      _retained_declaration: declaration,
      _retained_files: files,
      _retained_rows: rows,
      _retained_writes: writes,
    })
  }
  Ok(())
}
