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
  source_ref : String
  source_contract_cid : String
  database : String
  memory_bytes : Int64
  ledger : @resources.LedgerLimits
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
/// Borrow the capacity and placement retained by the checked choice.
pub fn RegisteredNativeQueryDecision::capacity(
  self : Self,
) -> @local.ClientInstalledCaptureCapacity {
  self.capacity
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
    selected.query_placement() is Some(placement) &&
    @local.installed_selected_query_capture_capacity(
      requirement,
      quote.retained_bytes,
      quote.execution_bytes,
      placement,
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
  physical : @source.ResidentSourcePhysical,
  fragment_contract_body : String,
) -> Result[
  (@source.ResidentPhysicalSourceInput, @source.ResidentSourceConfiguration),
  RegisteredNativeQueryIssue,
] {
  let target = self.target
  let source : @source.ResidentSourceConfiguration = {
    source_ref: target.source_ref,
    source_contract_cid: target.source_contract_cid,
    physical,
    retained_output_root: None,
    database_path: target.database,
    memory_bytes: target.memory_bytes,
    database_schema: target.schema,
    table: target.table,
    query_contract_body: target.contracts.0,
    evidence_contract_body: target.contracts.1,
    fragment_contract_body,
    ledger: target.ledger,
  }
  @source.prepare_resident_catalog_query(
    task,
    source,
    self.requirement,
    self.capacity,
    self.selected,
  )
  .map(input => (input, source))
  .map_err(_ => Selection)
}
