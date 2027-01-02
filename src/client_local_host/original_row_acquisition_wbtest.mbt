///|
// Reuse independently authored Source/Model contracts and Program input. The
// constructor derives a real checked QueryRequirement without provider I/O.
fn original_row_requirement(
  prepared : @publication_host.PreparedClientProgram,
) -> @planning.QueryRequirement {
  let source_contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  prepare_local_query_requirement(
    prepared,
    0,
    0,
    source_contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
}

///|
fn original_row_acquisition_fixture(
  requirement : @planning.QueryRequirement,
) -> @row_source_host.RowAcquisition {
  let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
  let view = @row_source_host.declared_row_view(
    "r",
    facts.source_ref,
    facts.source_contract_cid,
    ["id", "amount"],
    facts.carrier_schema_contract_cid,
    facts.source_data_policy_cid,
  )
  let source = @row_source_host.prepare_declared_row_source(
    requirement, "crm/main", view,
  ).unwrap()
  @row_source_host.prepare_declared_row_acquisition(
    source,
    "fixture-original-source",
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    read_limits=None,
  ).unwrap()
}
