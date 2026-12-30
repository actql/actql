///|
pub struct NativeLocalDeclaredFileSources {
  priv mut publication : (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?
  declarations : Array[LocalProjectMockSourceDeclaration]
  effect_writes : Array[LocalProjectMockWriteInstallation]
  listings : Array[LocalProjectMockFileSource]?
}

///|
pub fn native_local_project_file_sources(
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
  effect_writes~ : Array[LocalProjectMockWriteInstallation] = [],
) -> NativeLocalDeclaredFileSources {
  { declarations, effect_writes, listings, publication: None, }
}

///|
pub fn NativeLocalDeclaredFileSources::retire(self : Self) -> Unit {
  self.publication = None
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
  LocalIcebergUnsupported(String)
  Publication(@source_publication.PublicationIssue)
  InputOriginalUnavailable
  Funding
  Authority(NativeLocalAdoptionIssue)
  Selection
  MissingQueryContracts
  AcquisitionDeferred
  AcquisitionUnsupported
  Capacity
  FileInputs(@local.ClientRequestNativeFileSourceIssue)
  Requirement(@local.ClientLocalQueryIssue)
  DeclarationRow(@rows.RowHostIssue)
  SelectionRow(@rows.RowHostIssue)
  AcquisitionRow(@rows.RowHostIssue)
  WholeCapacity(@local.ClientInstalledManagedRunIssue)
  ResidentInstallationCapacity(@resources.LedgerIssue)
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
/// Bind the adopted File document to the existing Project declarations. The
/// same declarations continue to own any listing and writer already borrowed.
pub fn NativeLocalJournalCapture::bind_reused_file_source_in_original_read(
  self : Self,
  original : NativeLocalDeclaredFileSourceOriginal,
  project : (@host.ClientProjectConnections, @host.ClientProjectCatalog, String),
  sources : NativeLocalDeclaredFileSources,
) -> Bool {
  guard self.declared_file_source_current(original) else { return false }
  let (connections, catalog, data_file) = original.material
  let (project_connections, project_catalog, project_data_file) = project
  guard connections.original_wire() == project_connections.original_wire() &&
    catalog.original_wire() == project_catalog.original_wire() &&
    data_file == project_data_file &&
    sources.declarations.length() == catalog.count() else {
    return false
  }
  NativeLocalSourceInstallation::from_file(original).bind_file_declarations(
    sources.declarations[:],
  )
}

///|
fn NativeLocalSourceInstallation::bind_file_declarations(
  self : Self,
  declarations : ArrayView[LocalProjectMockSourceDeclaration],
) -> Bool {
  guard declarations
    .iter()
    .all(source => {
      match source.installation {
        None => true
        Some(current) =>
          current.original_configuration() == self.original_configuration()
      }
    }) else {
    return false
  }
  for source in declarations {
    if source.installation is None {
      source.installation = Some(self)
    }
  }
  true
}

///|
// Construct the locators in the retained, selected original Read.
pub fn NativeLocalJournalCapture::prepare_declared_file_sources(
  self : Self,
  original : NativeLocalDeclaredFileSourceOriginal,
  principal : String,
  fund : (Int64, Int64) -> Bool,
  effect_runtime~ : NativeLocalPackagedRuntime? = None,
) -> Result[NativeLocalDeclaredFileSources, NativeLocalFilePreparationIssue] {
  guard self.declared_file_source_current(original) else {
    return Err(OriginalUnavailable)
  }
  self.prepare_selected_declared_file_sources(
    [original],
    principal,
    fund,
    effect_runtime~,
  )
}

///|
fn NativeLocalJournalCapture::prepare_selected_declared_file_sources(
  self : Self,
  originals : Array[NativeLocalDeclaredFileSourceOriginal],
  principal : String,
  fund : (Int64, Int64) -> Bool,
  effect_runtime~ : NativeLocalPackagedRuntime? = None,
) -> Result[NativeLocalDeclaredFileSources, NativeLocalFilePreparationIssue] {
  let sources = try {
    let declarations = []
    let listings = []
    let effect_writes = []
    let mut effect_runtime_cid = None
    let sources : NativeLocalDeclaredFileSources = {
      declarations,
      effect_writes,
      publication: None,
      listings: Some(listings),
    }
    let mut prepared = false
    defer (if !prepared { sources.retire() })
    for original in originals {
      let installation = NativeLocalSourceInstallation::from_file(original)
      let (connections, catalog, data_file) = original.material
      if catalog.count() == 0 || catalog.count() != connections.count() {
        raise FilePreparationStop(Installation)
      }
      for index in 0..<catalog.count() {
        guard catalog.mock_source_at(connections, index)
          is Some((connection, provider, wire)) else {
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
        let source = native_local_file_preparation_result(
          prepare_local_project_file_declaration(
            connection,
            provider,
            catalog.original_wire(),
            wire,
            data_file,
            fund_ordered=Some(ordered_file_key_funder(fund)),
            previous_writable_sources=if effect_runtime is Some(_) {
              Some(declarations)
            } else {
              None
            },
          ).map_err(issue => {
            match issue {
              Source(cause) => DeclarationRow(cause)
              Mapping(_) | OverlappingWritableCollections => Layout
            }
          }),
        )
        declarations.push(source)
        guard installation.bind_file_declarations(
          declarations[declarations.length() - 1:],
        ) else {
          raise FilePreparationStop(OriginalUnavailable)
        }
        if effect_runtime is Some(runtime) &&
          effect_runtime_cid is None &&
          !source._retained_writes.is_empty() {
          guard runtime.runtime_bundle_cid() is Ok(cid) else {
            raise FilePreparationStop(OriginalUnavailable)
          }
          effect_runtime_cid = Some(cid)
        }
        let (listing, writes) = native_local_file_preparation_result(
          self
          .prepare_file_installation_ports(
            source,
            principal,
            include_listings=true,
            effect_runtime_cid~,
          )
          .map_err(issue => {
            match issue {
              Listing(cause) => DeclarationRow(cause)
              Authority(cause) => Authority(cause)
              _ => Installation
            }
          }),
        )
        if listing is Some(listing) {
          listings.push(listing)
        }
        effect_writes.append(writes)
      }
      if !self.declared_file_source_current(original) {
        raise FilePreparationStop(OriginalUnavailable)
      }
    }
    prepared = true
    sources
  } catch {
    FilePreparationStop(issue) => return Err(issue)
  }
  Ok(sources)
}

///|
fn ordered_file_key_funder(
  fund : (Int64, Int64) -> Bool,
) -> (@execution.ExecutionCapacity) -> Bool {
  cost => {
    fund(
      @execution.execution_capacity_retained_bytes(cost),
      @execution.execution_capacity_execution_bytes(cost),
    )
  }
}
