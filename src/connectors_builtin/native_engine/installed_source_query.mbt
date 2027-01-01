///|
/// The adopted planner stays with the registered Source.
pub struct RegisteredNativeQueryPlanning {
  original : @physical.InstalledDuckDBPlanning
  review : Json
}

///|
/// Receiving limits borrowed from the selected Source's adopted dispatch settings.
pub struct RegisteredNativeQueryReceive {
  original : @physical.ClientQueryReceiveLimits
}

///|
fn registered_native_query_receive(
  settings : RegisteredNativeComputeSettings,
) -> RegisteredNativeQueryReceive {
  let dispatch = settings.dispatch
  {
    original: @physical.ClientQueryReceiveLimits::from_source(
      dispatch.capacity.max_rows,
      dispatch.native.physical,
      dispatch.transport,
      dispatch.native.retention,
    ),
  }
}

///|
pub fn RegisteredNativeQueryReceive::max_rows(self : Self) -> Int32 {
  self.original.max_rows
}

///|
pub fn RegisteredNativeQueryReceive::limits(
  self : Self,
) -> @physical.ClientQueryReceiveLimits {
  self.original
}

///|
pub(all) enum RegisteredNativeQueryIssue {
  Deferred
  Unsupported
  InvalidContracts
  Selection
}

///|
pub(all) struct RegisteredNativeQueryTarget {
  database : String
  schema : String
  table : String
  contracts : (String, String)
}

///|
/// A checked provider choice and its receiving budget, before any physical
/// reader is supplied. The receiving port borrows this exact choice.
pub struct RegisteredNativeQueryDecision {
  priv target : RegisteredNativeQueryTarget
  priv requirement : @planning.QueryRequirement
  priv selected : @physical.CaptureConfiguration
  priv capacity : @local.ClientInstalledCaptureCapacity
}

///|
pub fn RegisteredNativeQueryDecision::database_path(self : Self) -> String {
  self.target.database
}

///|
fn select_registered_native_query(
  target : RegisteredNativeQueryTarget,
  requirement : @planning.QueryRequirement,
  contracts : @planning.QueryEvidenceContracts,
  planning : RegisteredNativeQueryPlanning?,
  receive : RegisteredNativeQueryReceive,
) -> Result[RegisteredNativeQueryDecision, RegisteredNativeQueryIssue] {
  let profile : @physical.ClientInstalledDuckDBProfile = {
    database_schema: target.schema,
    table: target.table,
    query_contract_body: target.contracts.0,
    evidence_contract_body: target.contracts.1,
  }
  let selected = match
    @physical.prepare_client_resident_duckdb_acquisition(
      requirement,
      profile,
      installed_planning?=planning.map(plan => (target.database, plan.original)),
      admitted=contracts,
      receive=receive.original,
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
    is Some(capacity) else {
    return Err(Selection)
  }
  Ok({ target, requirement, selected, capacity, })
}

///|
pub fn RegisteredNativeQueryDecision::bind(
  self : Self,
  task : Int32,
  source : @source.ResidentSourceConfiguration,
) -> Result[
  (@local.ClientInstalledCaptureCapacity, @source.ResidentPhysicalSourceInput),
  RegisteredNativeQueryIssue,
] {
  let target = self.target
  guard source.database_path == target.database &&
    source.database_schema == target.schema &&
    source.table == target.table &&
    source.query_contract_body == target.contracts.0 &&
    source.evidence_contract_body == target.contracts.1 else {
    return Err(Selection)
  }
  @source.prepare_resident_catalog_query(
    task,
    source,
    self.requirement,
    self.capacity,
    self.selected,
  )
  .map(physical => (self.capacity, physical))
  .map_err(_ => Selection)
}
