///|
/// The adopted planner stays with the registered Source.
pub struct RegisteredNativeQueryPlanning {
  original : @physical.InstalledDuckDBPlanning
}

///|
pub(all) enum RegisteredNativeQueryIssue {
  Deferred
  Unsupported
  InvalidContracts
  Selection
}

///|
fn select_registered_native_query(
  task : Int32,
  source : @source.ResidentSourceConfiguration,
  requirement : @planning.QueryRequirement,
  contracts : @planning.QueryEvidenceContracts,
  planning : RegisteredNativeQueryPlanning?,
) -> Result[
  (@local.ClientInstalledCaptureCapacity, @source.ResidentPhysicalSourceInput),
  RegisteredNativeQueryIssue,
] {
  let profile : @physical.ClientInstalledDuckDBProfile = {
    database_schema: source.database_schema,
    table: source.table,
    query_contract_body: source.query_contract_body,
    evidence_contract_body: source.evidence_contract_body,
  }
  let selected = match
    @physical.prepare_client_resident_duckdb_acquisition(
      requirement,
      profile,
      installed_planning?=planning.map(plan => {
        (source.database_path, plan.original)
      }),
      admitted=contracts,
    ) {
    Ok(chosen) => chosen
    Err(Deferred) => return Err(Deferred)
    Err(NoCandidates) => return Err(Unsupported)
    Err(InvalidContracts) => return Err(InvalidContracts)
    Err(_) => return Err(Selection)
  }
  guard @physical.configured_capture_capacity(selected) is Some(quote) &&
    @local.installed_selected_query_capture_capacity(
      requirement,
      quote.retained_bytes,
      quote.execution_bytes,
    )
    is Some(capacity) &&
    @source.prepare_resident_catalog_query(
      task, source, requirement, capacity, selected,
    )
    is Ok(physical) else {
    return Err(Selection)
  }
  Ok((capacity, physical))
}
