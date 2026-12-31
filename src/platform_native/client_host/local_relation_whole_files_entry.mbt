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
fn NativeRelationFileWholeSource::matches_plan_slot(
  self : Self,
  plan : @local.ClientInstalledManagedCapturePlan,
  occurrence : Int32,
) -> Bool {
  @local.prepared_installed_managed_whole_source_capacity(plan, occurrence)
  is Some(original) &&
  physical_equal(original, self.capacity) &&
  self.matches_original(@local.installed_whole_source_acquisition(original))
}

///|
fn NativeLocalWorkSourceOriginal::managed_file_owner(
  self : Self,
) -> @local.ClientInstalledManagedRun? {
  match self {
    ManagedRelationFiles(owner, _, _)
    | ManagedWholeRelationFiles(owner, _, _) => Some(owner)
    _ => None
  }
}

///|
fn NativeLocalWorkSourceOriginal::managed_keyed_source(
  self : Self,
) -> NativeLocalSiteKeyedPlan? {
  match self {
    ManagedRelationFiles(_, _, keyed)
    | ManagedWholeRelationFiles(_, _, keyed) => keyed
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
    ManagedRelationFiles(owner, inputs, _) =>
      managed_relation_file_sources_match(owner, prepared, request, inputs)
    ManagedWholeRelationFiles(owner, inputs, _) =>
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
  for index, input in sources {
    guard input.matches_plan_slot(plan, index) else { return false }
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
