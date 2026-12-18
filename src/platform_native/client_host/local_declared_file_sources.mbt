///|
pub struct NativeLocalDeclaredFileSources {
  declarations : Array[LocalProjectMockSourceDeclaration]
  listings : Array[LocalProjectMockFileSource]?
}

///|
pub fn native_local_project_file_sources(
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
) -> NativeLocalDeclaredFileSources {
  { declarations, listings, }
}

///|
pub fn NativeLocalDeclaredFileSources::retire(self : Self) -> Unit {
  if self.listings is Some(listings) {
    for listing in listings {
      listing.retire()
    }
  }
}

///|
pub fn NativeLocalDeclaredFileSources::verify_request_value_policy(
  self : Self,
  subject : String,
) -> String? {
  local_verify_file_source_request_policy(self.declarations, subject)
}

///|
pub enum NativeLocalFilePreparationIssue {
  OriginalUnavailable
  Installation
  Layout
  Environment
  Publication(@source_publication.PublicationIssue)
  InputOriginalUnavailable
  Funding
  Authority(NativeLocalAdoptionIssue)
  Selection
  MissingQueryContracts
  Capacity
  FileInputs(@local.ClientRequestNativeFileSourceIssue)
  Requirement(@local.ClientLocalQueryIssue)
  DeclarationRow(@rows.RowHostIssue)
  SelectionRow(@rows.RowHostIssue)
  AcquisitionRow(@rows.RowHostIssue)
  WholeCapacity(@local.ClientInstalledManagedRunIssue)
  Capture(Bool, @local.ClientRequestCapturePlanIssue)
}

///|
priv suberror LocalFilePreparationStop {
  FilePreparationStop(NativeLocalFilePreparationIssue)
}

///|
fn[T] native_local_file_preparation_result(
  result : Result[T, NativeLocalFilePreparationIssue],
) -> T raise LocalFilePreparationStop {
  match result {
    Ok(value) => value
    Err(issue) => raise FilePreparationStop(issue)
  }
}

///|
pub fn NativeLocalJournalCapture::declared_file_source_current(
  self : Self,
  original : NativeLocalDeclaredFileSourceOriginal,
) -> Bool {
  self.selected_configuration_in_original_read(original.name) is Ok(body) &&
  original.select(original.name, body) is Some(_)
}

///|
// Construct the locators in the retained, selected original Read.
pub fn NativeLocalJournalCapture::prepare_declared_file_sources(
  self : Self,
  original : NativeLocalDeclaredFileSourceOriginal,
  principal : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalDeclaredFileSources, NativeLocalFilePreparationIssue] {
  guard self.declared_file_source_current(original) else {
    return Err(OriginalUnavailable)
  }
  self.prepare_selected_declared_file_sources(original, principal, fund)
}

///|
fn NativeLocalJournalCapture::prepare_selected_declared_file_sources(
  self : Self,
  original : NativeLocalDeclaredFileSourceOriginal,
  principal : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalDeclaredFileSources, NativeLocalFilePreparationIssue] {
  let sources = try {
    let (connections, catalog, data_file) = original.material
    if catalog.count() == 0 || catalog.count() != connections.count() {
      raise FilePreparationStop(Installation)
    }
    let declarations = []
    let listings = []
    let sources : NativeLocalDeclaredFileSources = {
      declarations,
      listings: Some(listings),
    }
    let mut prepared = false
    defer (if !prepared { sources.retire() })
    for index in 0..<catalog.count() {
      let (connection, wire) = catalog.at(index).unwrap()
      let mut selected = None
      for position in 0..<connections.count() {
        let (id, provider, _) = connections.at(position).unwrap()
        if id == connection {
          selected = Some(provider)
          break
        }
      }
      guard selected is Some(provider) else {
        raise FilePreparationStop(OriginalUnavailable)
      }
      guard @rows.relation_public_projection_construction_inventory(wire)
        is Some(projection) &&
        @execution.preparation_representation_cost(projection) is Some(bytes) else {
        raise FilePreparationStop(Layout)
      }
      if !fund(bytes, bytes) {
        raise FilePreparationStop(Funding)
      }
      let (entry, declaration, files, scope) = native_local_file_preparation_result(
        local_native_file_source_declaration(
          connection,
          provider,
          catalog.original_wire(),
          wire,
          data_file,
        ).map_err(issue => DeclarationRow(issue)),
      )
      let rows = native_local_file_preparation_result(
        local_project_mock_row_bindings(entry, declaration, files, data_file).map_err(issue => {
            DeclarationRow(issue)
          },
        ),
      )
      let source : LocalProjectMockSourceDeclaration = {
        _retained_provider_namespace: provider,
        _retained_connection: connection,
        _retained_entry: entry,
        _retained_scope_cid: scope,
        _retained_declaration: declaration,
        _retained_files: files,
        _retained_rows: rows,
        _retained_writes: [],
      }
      declarations.push(source)
      if !files.is_empty() {
        let authority = native_local_file_preparation_result(
          self
          .authority_scope_cid_in_original_read(principal, connection)
          .map_err(issue => Authority(issue)),
        )
        let listing = native_local_file_preparation_result(
          local_project_mock_file_source(source, authority).map_err(issue => {
            DeclarationRow(issue)
          }),
        )
        listings.push(listing)
      }
    }
    if !self.declared_file_source_current(original) {
      raise FilePreparationStop(OriginalUnavailable)
    }
    prepared = true
    sources
  } catch {
    FilePreparationStop(issue) => return Err(issue)
  }
  Ok(sources)
}
