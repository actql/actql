///|
// Original declaration DATA only. The actual Source owner must separately
// open the retained payload locator under its checked Request/current scope.
pub(all) struct LocalProjectMockSourceDeclaration {
  _retained_provider_namespace : String
  _retained_connection : String
  _retained_entry : Json
  _retained_scope_cid : String
  _retained_declaration : @rows.RowDeclaration
  _retained_files : Array[LocalProjectMockFileBinding]
  _retained_rows : Array[LocalProjectMockRowBinding]
  _retained_writes : Array[LocalProjectMockWriteDeclaration]
}

///|
// Original adapter writer/parser ceilings, also read by its construction quote.
pub let local_project_mock_relation_wire_bytes : Int32 = 4000000

///|
pub let local_project_mock_relation_wire_nodes : Int32 = 400000

///|
pub let local_project_mock_relation_wire_depth : Int32 = 64

///|
// Mechanical adapter encoding under the existing Relation declaration bounds.
// Common remains the only schema/acquisition/correlation/contract checker.
pub fn local_project_mock_relation_wire(
  value : Json,
) -> Result[String, @rows.RowHostIssue] {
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
    _ => Err(@rows.RowHostIssue::InvalidSpecification)
  }
}

///|
// Preserve every original view field, translating only the public document
// form into the EXISTING Relation restore API. Unknown fields reach that
// same strict Common reader; the Host introduces no field/type allowlist.
pub fn local_project_mock_relation_input(
  entry : Json,
) -> Result[String, @rows.RowHostIssue] {
  @rows.project_relation_declaration_input(
    entry, local_project_mock_relation_wire_bytes, local_project_mock_relation_wire_nodes,
    local_project_mock_relation_wire_depth,
  )
}

///|
// Assemble the checked Relation File declarations shared by Project and
// installed File selection. The caller retains the catalog, connection and
// locator originals and separately owns any Mapping or physical Read.
pub fn local_native_file_source_declaration(
  connection : String,
  provider : String,
  catalog_wire : String,
  entry_wire : String,
  data_file : String,
) -> Result[
  (Json, @rows.RowDeclaration, Array[LocalProjectMockFileBinding], String),
  @rows.RowHostIssue,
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
    @rows.restore_relation_row_declaration(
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
// Immutable physical roles for one existing declared file Source. This is
// neither a ResourceRef issuer nor Content custody. The same Native reader
// must consume this retained declaration, selection and limits after admission.
pub(all) struct LocalProjectMockFileBinding {
  listing : @rows.RowDeclaredView
  content : @rows.RowDeclaredView
  _retained_physical : @rows.RowDeclaration
  _retained_provider : @row_file.NativeRelationFilePreparedProvider
  _retained_read_profile : @row_file.NativeRelationFileKeyedReadProfile
  _retained_selection : @row_file.NativeRelationFileSelection
  _retained_limits : @row_file.NativeRelationFileLimits
  _retained_identity : String
  _retained_name : String
  _retained_version : String
  _retained_media_type : String
  _retained_content_utf8 : String
  _retained_path : String?
}

///|
pub fn local_project_mock_file_text(value : Json, name : String) -> String? {
  guard value is Object(fields) &&
    fields.get(name) is Some(String(text)) &&
    !text.is_empty() &&
    !text.contains("\u{0000}") else {
    return None
  }
  Some(text)
}

///|
pub fn local_project_mock_file_path(
  value : Json,
  name : String,
) -> Array[String]? {
  guard value is Object(fields) && fields.get(name) is Some(Array(path)) else {
    return None
  }
  let result = []
  for item in path {
    guard item is String(text) && !text.is_empty() && !text.contains("\u{0000}") else {
      return None
    }
    result.push(text)
  }
  Some(result)
}

///|
// Keep the existing declared Mock file profile. These are physical decoder
// ceilings, not the Project metadata Reader's 64 KiB limit or a Run grant.
// Both the file transport and response builder must enforce this SAME record.
pub fn local_project_mock_file_limits() -> @row_file.NativeRelationFileLimits {
  let max_nodes = 4096
  {
    // Every input row occupies at least one node in the complete file.
    page: { max_bytes: 1048576, max_nodes, max_depth: 32, max_rows: max_nodes, },
    max_work: 16777216,
    chunk_bytes: 8192,
    diagnostic_ceiling: 4096,
  }
}

///|
// The public file contract selects exact non-null Text roles. Common still
// admits the complete original schema and owns all Value/row validation.
fn local_project_mock_file_text_field(schema : Json, name : String) -> Bool {
  schema is Object(fields) &&
  fields.get(name) is Some(Object(field)) &&
  field.get("type") == Some(Json::string("string")) &&
  field.get("nullable") == Some(Json::boolean(false))
}

///|
pub fn local_project_mock_file_bindings(
  connection : String,
  entry : Json,
  declaration : @rows.RowDeclaration,
  data_file : String,
) -> Result[Array[LocalProjectMockFileBinding], @rows.RowHostIssue] {
  guard entry is Object(fields) else { return Err(InvalidSpecification) }
  let bindings = match fields.get("file_bindings") {
    None => return Ok([])
    Some(Array(values)) => values
    _ => return Err(InvalidSpecification)
  }
  guard fields.get("data") is Some(Array(data)) else {
    return Err(InvalidSpecification)
  }
  let result : Array[LocalProjectMockFileBinding] = []
  for binding in bindings {
    guard binding is Object(body) else { return Err(InvalidSpecification) }
    let required = [
      "listing_resource", "content_resource", "data_resource", "identity_field",
      "name_field", "version_field", "media_type_field", "content_utf8_field",
    ]
    if body.length() !=
      required.length() + (if body.contains("path_field") { 1 } else { 0 }) {
      return Err(InvalidSpecification)
    }
    let selected : Array[String] = []
    for name in required {
      guard local_project_mock_file_text(binding, name) is Some(value) else {
        return Err(InvalidSpecification)
      }
      selected.push(value)
    }
    let listing_resource = selected[0]
    let content_resource = selected[1]
    let data_resource = selected[2]
    let identity = selected[3]
    if listing_resource == content_resource ||
      result.any(previous => {
        previous.listing.resource == listing_resource ||
        previous.content.resource == listing_resource ||
        previous.listing.resource == content_resource ||
        previous.content.resource == content_resource
      }) {
      return Err(InvalidSpecification)
    }
    // Public roles name resources, not the full sourceRef accepted by the
    // generic sourceRef lookup. Keep the SAME original declared view objects.
    let mut listing = None
    let mut content = None
    for view in declaration.views {
      if view.resource == listing_resource {
        listing = Some(view)
      }
      if view.resource == content_resource {
        content = Some(view)
      }
    }
    guard listing is Some(listing) && content is Some(content) else {
      return Err(InvalidSpecification)
    }
    let mut physical_data = None
    for candidate in data {
      if local_project_mock_file_text(candidate, "resource") ==
        Some(data_resource) {
        if physical_data is Some(_) {
          return Err(InvalidSpecification)
        }
        physical_data = Some(candidate)
      }
    }
    guard physical_data is Some(Object(physical)) &&
      physical.get("schema") is Some(schema) &&
      local_project_mock_file_text(Json::object(physical), "primary_identity") ==
      Some(identity) &&
      local_project_mock_file_path(Json::object(physical), "items_path")
      is Some(items_path) &&
      local_project_mock_file_path(Json::object(physical), "key_path")
      is Some(key_path) else {
      return Err(InvalidSpecification)
    }
    for name in selected[3:] {
      if !local_project_mock_file_text_field(schema, name) {
        return Err(InvalidSpecification)
      }
    }
    let path = match body.get("path_field") {
      None => None
      Some(String(name)) => {
        if name.is_empty() ||
          !(schema is Object(fields) &&
          fields.get(name) is Some(Object(field)) &&
          field.get("type") == Some(Json::string("string"))) {
          return Err(InvalidSpecification)
        }
        Some(name)
      }
      _ => return Err(InvalidSpecification)
    }
    let physical_view : Json = {
      "views": [
        {
          "resource": data_resource,
          "resource_kind": "file",
          "schema": schema,
          "facts": { "relation_keys": { "candidate_keys": [[identity]] } },
        },
      ],
    }
    let input = match local_project_mock_relation_input(physical_view) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let physical = match
      @rows.restore_relation_row_declaration(
        connection,
        "declared_file_data",
        "declared_file_data/0.1",
        input,
        None,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard native_local_input_file_location("/", data_file)
      is Some((directory, name)) else {
      return Err(InvalidSpecification)
    }
    let selection : @row_file.NativeRelationFileSelection = {
      directory,
      name,
      resource: data_resource,
      items_path,
      key_path: Some(key_path),
      primary_identity: identity,
    }
    let limits = local_project_mock_file_limits()
    let provider = match
      @row_file.prepare_native_relation_file_provider(
        physical,
        selection,
        limits,
        response_measured=true,
      ) {
      Ok(value) => value
      Err(_) => return Err(InvalidSpecification)
    }
    let read_profile = match
      @row_file.prepare_native_relation_file_keyed_read_profile(
        declaration,
        content.source_ref,
        provider,
        {
          name: selected[4],
          version: selected[5],
          media_type: selected[6],
          path,
        },
        selected[7],
      ) {
      Ok(value) => value
      Err(_) => return Err(InvalidSpecification)
    }
    result.push({
      listing,
      content,
      _retained_physical: physical,
      _retained_provider: provider,
      _retained_read_profile: read_profile,
      _retained_selection: selection,
      _retained_limits: limits,
      _retained_identity: identity,
      _retained_name: selected[4],
      _retained_version: selected[5],
      _retained_media_type: selected[6],
      _retained_content_utf8: selected[7],
      _retained_path: path,
    })
  }
  Ok(result)
}

///|
// One selected declared-file protocol duration, shared by listing facts and
// the Host's keyed lookup policy. Actual admission/current/cleanup is separate.
pub fn local_project_mock_file_duration_ms() -> Int64 {
  30000L
}

///|
// This is the declared-file implementation's static identity, not the adopted
// Account authority scope. Keep the exact original catalogue wire and locator
// in the same preimage used by the existing declared Project implementation.
pub fn local_project_mock_file_cid(
  value : Json,
) -> Result[String, @rows.RowHostIssue] {
  local_project_mock_relation_wire(value).map(wire => {
    "sha256:" + @sha.hex(@utf8.encode(wire))
  })
}

///|
// Bind the existing File protocol facts to the SAME admitted schema and real
// physical reader limits. This constructs no reader, reference or permission.
// Common alone checks the completed facts and correlation declarations.
fn local_project_mock_file_declaration(
  connection : String,
  provider : String,
  original_wire : String,
  entry : Json,
  data_file : String,
  initial : @rows.RowDeclaration,
  files : Array[LocalProjectMockFileBinding],
) -> Result[
  (@rows.RowDeclaration, Array[LocalProjectMockFileBinding], String),
  @rows.RowHostIssue,
] {
  guard entry is Object(body) else { return Err(InvalidSpecification) }
  let scope = match
    local_project_mock_file_cid({
      "connection": Json::string(connection),
      "connector": Json::string(provider),
      "dataPath": Json::string(data_file),
      "catalog": Json::string(original_wire),
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if files.is_empty() {
    return Ok((initial, files, scope))
  }
  guard body.get("views") is Some(Array(views)) &&
    body.get("data") is Some(Array(data)) else {
    return Err(InvalidSpecification)
  }
  let selected = views.map(view => {
    match view {
      Object(fields) => Json::object(Map(fields.to_array()))
      _ => view
    }
  })
  for file in files {
    guard data
      .iter()
      .find_first(candidate => {
        local_project_mock_file_text(candidate, "resource") ==
        Some(file._retained_selection.resource)
      })
      is Some(physical) else {
      return Err(InvalidSpecification)
    }
    let version = match
      local_project_mock_file_cid({
        "scope": Json::string(scope),
        "physical": physical,
        "version_field": Json::string(file._retained_version),
        "representation": Json::string("exact_stored_bytes"),
      }) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let limits = file._retained_limits
    let version_capability : Json = {
      "contract_cid": Json::string(version),
      "required_nonnull": true,
    }
    for view in selected {
      guard view is Object(fields) &&
        fields.get("resource") is Some(String(resource)) else {
        return Err(InvalidSpecification)
      }
      if resource == file.listing.resource {
        fields["facts"] = {
          "file_listing": {
            "version": "actql-file-list/0.1",
            "kind": "file_listing",
            "selectable": [],
            "allow_unfiltered_listing": true,
            "admitted_scope_contract_cid": Json::string(scope),
            "listing_schema_contract_cid": Json::string(
              file.listing.carrier_schema_cid,
            ),
            "version_capability": version_capability,
            "max_listing_items": Json::number(limits.page.max_rows.to_double()),
            "max_examined_items": Json::number(limits.page.max_rows.to_double()),
            "max_listing_pages": 1,
            "max_request_attempts": 1,
            "max_listing_bytes": Json::number(limits.page.max_bytes.to_double()),
            "max_listing_duration_ms": Json::number(
              local_project_mock_file_duration_ms().to_double(),
            ),
            "maximum_path_length": 4096,
          },
        }
      } else if resource == file.content.resource {
        fields["facts"] = {
          "file_content": {
            "version": "actql-file-content/0.1",
            "kind": "file_content",
            "admitted_scope_contract_cid": Json::string(scope),
            "content_schema_contract_cid": Json::string(
              file.content.carrier_schema_cid,
            ),
            "version_capability": version_capability,
            "representation": "exact_stored_bytes",
          },
          "lookup_capacity": {
            "version": "actql-lookup-capacity/0.1",
            "completeness": "complete_per_requested_key",
            "max_rows_per_key": 1,
            "max_pages_per_request": 1,
            "max_response_bytes_per_page": Json::number(
              limits.page.max_bytes.to_double(),
            ),
          },
        }
      }
    }
  }
  let input = match
    local_project_mock_relation_input({ "views": Json::array(selected) }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match
    @rows.restore_relation_row_declaration(
      connection,
      "declared_file",
      "declared_file/0.1",
      input,
      None,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let rebound : Array[LocalProjectMockFileBinding] = []
  for file in files {
    guard declaration.views
      .iter()
      .find_first(view => view.resource == file.listing.resource)
      is Some(listing) &&
      declaration.views
      .iter()
      .find_first(view => view.resource == file.content.resource)
      is Some(content) else {
      return Err(InvalidSpecification)
    }
    // The facts above change the SourceView identity. Bind the implementation
    // descriptor to that final admitted declaration as well; retaining the
    // initial descriptor would name a different view in the first Model Plan.
    // The physical provider/selection/limits are the SAME retained originals.
    let read_profile = match
      @row_file.prepare_native_relation_file_keyed_read_profile(
        declaration,
        content.source_ref,
        file._retained_provider,
        {
          name: file._retained_name,
          version: file._retained_version,
          media_type: file._retained_media_type,
          path: file._retained_path,
        },
        file._retained_content_utf8,
      ) {
      Ok(value) => value
      Err(_) => return Err(InvalidSpecification)
    }
    rebound.push({
      ..file,
      listing,
      content,
      _retained_read_profile: read_profile,
    })
  }
  Ok((declaration, rebound, scope))
}

///|
// Same immutable declaration/path/provider selected by the Project metadata
// Read. The actual managed Source still owns opening, current and retirement.
pub(all) struct LocalProjectMockRowBinding {
  view : @rows.RowDeclaredView
  _retained_selection : @row_file.NativeRelationFileSelection
  limits : @row_file.NativeRelationFileLimits
  provider : @row_file.NativeRelationFilePreparedProvider
}

///|
pub fn local_project_mock_row_bindings(
  entry : Json,
  declaration : @rows.RowDeclaration,
  files : Array[LocalProjectMockFileBinding],
  data_file : String,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[Array[LocalProjectMockRowBinding], @rows.RowHostIssue] {
  guard entry is Object(body) else { return Err(InvalidSpecification) }
  let data = match body.get("data") {
    None => return Ok([])
    Some(Array(values)) => values
    _ => return Err(InvalidSpecification)
  }
  guard native_local_input_file_location("/", data_file)
    is Some((directory, name)) else {
    return Err(InvalidSpecification)
  }
  let result : Array[LocalProjectMockRowBinding] = []
  for value in data {
    guard local_project_mock_file_text(value, "resource") is Some(resource) else {
      return Err(InvalidSpecification)
    }
    // File carriers use their existing checked physical row declaration and
    // original ResourceRef issuer; they must never enter the raw row reader.
    if files.any(file => file._retained_selection.resource == resource) {
      continue
    }
    // The public Mock catalogue admits four fields here. A separate schema
    // is reserved for the already selected file-data branch above.
    guard value is Object(fields) &&
      fields.length() == 4 &&
      local_project_mock_file_path(value, "items_path") is Some(items_path) &&
      local_project_mock_file_path(value, "key_path") is Some(key_path) &&
      fields.get("primary_identity") is Some(original_key) &&
      declaration.views.iter().find_first(view => view.resource == resource)
      is Some(view) &&
      !result.any(prior => prior.view.resource == resource) else {
      return Err(InvalidSpecification)
    }
    // The same installed file profile supplies the ordinary read limits.
    let limits = local_project_mock_file_limits()
    let (identity, ordered_fields) = match original_key {
      String(_) => {
        guard local_project_mock_file_text(value, "primary_identity")
          is Some(identity) else {
          return Err(InvalidSpecification)
        }
        (identity, None)
      }
      Object(tuple) => {
        guard tuple.length() == 2 &&
          tuple.get("kind") == Some(Json::string("tuple")) &&
          tuple.get("fields") is Some(Array(names)) &&
          fund_ordered is Some(fund) &&
          @rows.relation_document_key_metadata_capacity(
            declaration,
            resource,
            limits.page,
            names.length(),
          )
          is Some(quote) &&
          fund(quote) else {
          return Err(InvalidSpecification)
        }
        guard local_project_mock_write_names(tuple.get("fields"))
          is Some(fields) &&
          fields.get(0) is Some(identity) else {
          return Err(InvalidSpecification)
        }
        (identity, Some(fields))
      }
      _ => return Err(InvalidSpecification)
    }
    let selection : @row_file.NativeRelationFileSelection = {
      directory,
      name,
      resource,
      items_path,
      key_path: Some(key_path),
      primary_identity: identity,
    }
    let provider = match
      @row_file.prepare_native_relation_file_provider(
        declaration,
        selection,
        limits,
        response_measured=true,
        ordered_fields~,
        measure_flat_read=true,
      ) {
      Ok(value) => value
      Err(_) => return Err(InvalidSpecification)
    }
    result.push({ view, _retained_selection: selection, limits, provider, })
  }
  Ok(result)
}

///|
// Original declared write DATA and Common's Mapping, not an installed grant.
// Observe and write permissions retain their separate authored meanings.
pub(all) struct LocalProjectMockWriteDeclaration {
  mapping : @rows.RowMapping
  operation : String
  writable_fields : Array[String]
  aliases : Array[String]
  _retained_observe_permission : String
}

///|
pub fn local_project_mock_write_names(value : Json?) -> Array[String]? {
  guard value is Some(Array(values)) else { return None }
  let names : Array[String] = []
  for value in values {
    guard value is String(name) &&
      !name.is_empty() &&
      !name.contains("\u{0000}") &&
      !names.contains(name) else {
      return None
    }
    names.push(name)
  }
  Some(names)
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
pub(all) enum NativeLocalFileSourceDeclarationIssue {
  Source(@rows.RowHostIssue)
  Mapping(@rows.RowMappingIssue)
  OverlappingWritableCollections
}

///|
/// Build the selected declaration and row locators. A writable Project also
/// admits its mappings and ensures their target collections are disjoint.
pub fn prepare_local_project_file_declaration(
  connection : String,
  provider : String,
  catalog : String,
  wire : String,
  data_file : String,
  previous_writable_sources~ : Array[LocalProjectMockSourceDeclaration]? = None,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[
  LocalProjectMockSourceDeclaration,
  NativeLocalFileSourceDeclarationIssue,
] {
  let (entry, declaration, files, scope) = match
    local_native_file_source_declaration(
      connection, provider, catalog, wire, data_file,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let writes = match previous_writable_sources {
    Some(_) =>
      match local_project_mock_write_declarations(entry, declaration) {
        Ok(value) => value
        Err(issue) => return Err(Mapping(issue))
      }
    None => []
  }
  let rows = match
    local_project_mock_row_bindings(
      entry,
      declaration,
      files,
      data_file,
      fund_ordered~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  if previous_writable_sources is Some(previous) &&
    !local_project_mock_check_writable_collections(rows, writes, previous) {
    return Err(OverlappingWritableCollections)
  }
  Ok({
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
