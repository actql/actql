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
