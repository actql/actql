///|
/// Original complete input plus immutable physical locator/provider DATA.
/// Capacity is the checked Whole-family object, never a Query substitute.
pub struct NativeRelationFileWholeSource {
  source_ref : String
  contract_cid : String
  declaration : @rows.RowDeclaration?
  authority : NativeLocalSiteSourceAuthority?
  capacity : @local.ClientInstalledWholeSourceCapacity
  provider : @execution.ExecutionCapacity?
  // A restored capture has no permission to open a physical reader.
  read : NativeLocalSiteRead?
}

///|
fn NativeRelationFileWholeSource::matches_capacity(
  self : Self,
  acquisition : @rows.RowInputAcquisition,
) -> Bool {
  let facts = @rows.row_input_acquisition_facts(acquisition)
  guard facts.source_ref == self.source_ref &&
    facts.source_contract_cid == self.contract_cid else {
    return false
  }
  let listing = @rows.row_input_acquisition_is_listing(acquisition)
  match (self.declaration, self.authority, self.provider) {
    (None, None, None) => !listing
    (Some(_), Some(_), Some(provider)) =>
      @local.check_installed_whole_source_capacity(
        self.capacity,
        acquisition,
        provider,
      )
    (Some(_), Some(_), None) if listing =>
      @local.check_installed_whole_listing_capacity(self.capacity, acquisition)
    _ => false
  }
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
    None => true
  })
}

///|
fn NativeLocalWorkSourceOriginal::managed_file_owner(
  self : Self,
) -> @local.ClientInstalledManagedRun? {
  match self {
    ManagedRelationFiles(owner, _) | ManagedWholeRelationFiles(owner, _) =>
      Some(owner)
    _ => None
  }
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
  inputs.copy()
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
