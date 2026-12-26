///|
// Both the Query requirements and the physical configuration are the originals
// supplied to this Run's resident entry. The captured file body identifies the
// installed binding, independently of the checked logical Source and Query.
fn configured_resident_source_acquisition_original(
  requirement : @planning.QueryRequirement,
  coordinates : (Int32, Int32, Int32),
  installation : NativeLocalCooperativeResidentSourceInstallation,
  tuple : @authorization.AccessTuple,
) -> @host.ClientSourceAcquisitionOriginal? {
  let source = installation.source
  let binding = installation.original
  guard @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) &&
    facts.source_ref == source.source_ref &&
    facts.source_contract_cid == source.source_contract_cid &&
    (installation.engine.binding_cid)(source) is Some(physical_binding_cid) else {
    return None
  }
  let binding_cid = "sha256:" + @sha.hex(binding.body)
  source_acquisition_original(
    facts,
    coordinates,
    tuple,
    source_query_selection(requirement),
    physical_binding_cid,
    installation.engine.connector_id,
    binding.name,
    binding_cid,
    binding_cid,
  )
}

///|
fn resident_source_delegation_matches_work(
  original : @host.ClientSourceDelegationOriginal,
  request : @host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @host.PreparedClientProgram,
  managed : @local.ClientInstalledManagedRun,
  installations : Array[NativeLocalCooperativeResidentSourceInstallation],
  principal : String,
  connection : String,
) -> Bool {
  guard original.mutation_for(request, definition) is Some(_) &&
    @local.installed_managed_catalog_query_requirements_original(
      managed, prepared, request,
    )
    is Some(requirements) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    @host.client_direct_acquisition_occurrence_count(occurrences) ==
    requirements.length() else {
    return false
  }
  for index, requirement in requirements {
    let (resource, _) = @planning.query_requirement_source(requirement)
    let tuple : @authorization.AccessTuple = {
      principal,
      connection,
      resource,
      operation: "read",
    }
    guard installations
      .iter()
      .find_first(item => item.original.source_ref == resource)
      is Some(installation) &&
      @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      configured_resident_source_acquisition_original(
        requirement, coordinates, installation, tuple,
      )
      is Some(source) &&
      original.matches_acquisition(index, source) else {
      return false
    }
  }
  true
}
