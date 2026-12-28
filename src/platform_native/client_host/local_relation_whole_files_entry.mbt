///|
/// Original complete input plus immutable physical locator/provider DATA.
/// Capacity is the checked Whole-family object, never a Query substitute.
pub(all) struct NativeRelationFileWholeSource {
  declaration : @rows.RowDeclaration?
  capacity : @local.ClientInstalledWholeSourceCapacity
  physical : NativeRelationWholePhysical
}

///|
pub(all) enum NativeRelationWholePhysical {
  FileInput(
    @row_file.NativeRelationFilePreparedProvider,
    @row_file.NativeRelationFileSelection,
    @row_file.NativeRelationFileLimits,
    @row_file.NativeRelationFileListingProvider?,
  )
  SiteInput(
    String,
    NativeLocalSiteSourceAuthority,
    NativeLocalSiteRead,
    @execution.ExecutionCapacity?,
  )
  CatalogInput(NativeLocalResidentWholeSource)
  CapturedCatalogInput(String, String)
}

///|
fn NativeRelationFileWholeSource::matches_capacity(
  self : Self,
  acquisition : @rows.RowInputAcquisition,
) -> Bool {
  let listing = @rows.row_input_acquisition_is_listing(acquisition)
  if self.physical is CatalogInput(binding) {
    let facts = @rows.row_input_acquisition_facts(acquisition)
    return self.declaration is None &&
      !listing &&
      facts.source_ref == binding.source.source_ref &&
      facts.source_contract_cid == binding.source.source_contract_cid
  }
  if self.physical is CapturedCatalogInput(source_ref, contract_cid) {
    let facts = @rows.row_input_acquisition_facts(acquisition)
    return self.declaration is None &&
      !listing &&
      facts.source_ref == source_ref &&
      facts.source_contract_cid == contract_cid
  }
  guard self.declaration is Some(declaration) else { return false }
  let provider = match self.physical {
    FileInput(provider, _, _, Some(selected)) => {
      guard listing &&
        selected.matches_original(
          declaration,
          @rows.row_input_acquisition_target_resource(acquisition),
          provider,
        ) else {
        return false
      }
      selected.capacity()
    }
    FileInput(provider, _, _, None) if !listing => provider.capacity()
    SiteInput(_, _, _, Some(provider)) => provider
    SiteInput(_, _, _, None) if listing =>
      return @local.check_installed_whole_listing_capacity(
        self.capacity,
        acquisition,
      )
    _ => return false
  }
  @local.check_installed_whole_source_capacity(
    self.capacity,
    acquisition,
    provider,
  )
}

///|
fn NativeRelationFileWholeSource::matches_original(
  self : Self,
  acquisition : @rows.RowInputAcquisition,
) -> Bool {
  self.matches_capacity(acquisition) &&
  (match self.declaration {
    Some(declaration) =>
      @rows.check_row_input_acquisition_original(
        acquisition,
        declaration,
        @local.installed_whole_source_original(self.capacity),
      )
      is Ok(_)
    None => self.physical is (CatalogInput(_) | CapturedCatalogInput(_, _))
  })
}

///|
fn managed_relation_file_originals_match(
  original : NativeLocalWorkSourceOriginal,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
) -> Bool {
  match original {
    ManagedRelationFiles(owner, inputs) =>
      managed_relation_file_sources_match(owner, prepared, request, inputs)
    ManagedWholeRelationFiles(owner, inputs) =>
      managed_whole_relation_file_sources_match(
        owner, prepared, request, inputs,
      )
    _ => false
  }
}

///|
fn managed_whole_relation_file_sources_match(
  managed : @local.ClientInstalledManagedRun,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  sources : Array[NativeRelationFileWholeSource],
) -> Bool {
  if sources.is_empty() {
    return false
  }
  let plan = match
    @local.installed_managed_capture_plan(managed, prepared, request) {
    Ok(value) => value
    Err(_) => return false
  }
  if @local.prepared_installed_managed_whole_source_capacity(
      plan,
      sources.length(),
    )
    is Some(_) {
    return false
  }
  for index in 0..<sources.length() {
    let input = sources[index]
    let acquisition = @local.installed_whole_source_acquisition(input.capacity)
    guard @local.prepared_installed_managed_whole_source_capacity(plan, index)
      is Some(stored) &&
      physical_equal(stored, input.capacity) &&
      input.matches_original(acquisition) else {
      return false
    }
  }
  @local.installed_managed_preparation_admission_original(
    managed, prepared, request,
  )
  is Some(_)
}

///|
fn snapshot_managed_whole_relation_file_sources(
  inputs : Array[NativeRelationFileWholeSource],
) -> Array[NativeRelationFileWholeSource] {
  inputs.map(input => NativeRelationFileWholeSource::{
    declaration: input.declaration,
    capacity: input.capacity,
    physical: match input.physical {
      FileInput(provider, selection, limits, listing) =>
        FileInput(
          provider,
          {
            ..selection,
            items_path: selection.items_path.copy(),
            key_path: selection.key_path.map(path => path.copy()),
          },
          limits,
          listing,
        )
      SiteInput(_, _, _, _) | CatalogInput(_) | CapturedCatalogInput(_, _) =>
        input.physical
    },
  })
}

///|
/// One prepared Work entry for the SAME finite complete-input inventory. Input paths
/// are snapshotted only after its already-quoted original Read/Work frontier.
pub fn NativeLocalHostConnection::prepare_original_managed_whole_relation_files_work_entry(
  self : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  inputs : Array[NativeRelationFileWholeSource],
  publisher~ : NativeLocalPublisherBinding? = None,
) -> Result[
  NativeClientRelationFileWorkEntry,
  NativeClientRelationFileWorkFailure,
]? {
  self.prepare_original_managed_file_work_entry(
    operation,
    principal,
    connection,
    request,
    prepared,
    compiled,
    definition,
    managed,
    WholeSet(inputs),
    publisher,
  )
}
