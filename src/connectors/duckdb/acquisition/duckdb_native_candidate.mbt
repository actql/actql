///|
/// Two-receipt work scopes. Validation and query transfers are distinct, even
/// when the two row sets happen to be equal. Retention is not a receipt discount.
#derive(Eq, Debug)
pub(all) enum DuckDBNativeWork {
  SessionAndCatalog
  ValidationScan
  ValidationTransfer
  ValidationAdmission
  SqlFilterSelect
  NativeTransfer
  NativeAdmission
  DemandMeasurement
  ObservationCapture
  Retention
  Cleanup
}

///|
pub fn duckdb_native_work_at(index : Int32) -> DuckDBNativeWork? {
  match index {
    0 => Some(SessionAndCatalog)
    1 => Some(ValidationScan)
    2 => Some(ValidationTransfer)
    3 => Some(ValidationAdmission)
    4 => Some(SqlFilterSelect)
    5 => Some(NativeTransfer)
    6 => Some(NativeAdmission)
    7 => Some(DemandMeasurement)
    8 => Some(ObservationCapture)
    9 => Some(Retention)
    10 => Some(Cleanup)
    _ => None
  }
}

///|
/// Exact compiled realization, not a discharged source-validation obligation.
/// It does not select the Local residual's fragment contract.
struct DuckDBNativePreparation {
  requirement : @planning.QueryRequirement
  scan : @duckdb.NativeScan
  root : @duckdb.NativeRootGuard
}

///|
pub(all) enum DuckDBNativeCandidateIssue {
  Unsupported(DuckDBNativeIssue)
  Planning(@planning.QueryPlanningIssue)
}

///|
pub fn duckdb_native_candidate(
  registration : @connector.CapabilityRegistration,
  prepared : DuckDBQueryPreparation,
  estimates : Array[@cost.SerialEstimateLine],
  quantities : @connector.QueryQuantities,
  max_entries : Int32,
) -> Result[
  @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    DuckDBNativePreparation,
  ],
  DuckDBNativeCandidateIssue,
] {
  let (scan, root) = match prepared.native {
    Ok(value) => value
    Err(issue) => return Err(Unsupported(issue))
  }
  if !@connector.valid_quantity(quantities.transfer_bytes) ||
    !@connector.valid_quantity(quantities.retained_bytes) ||
    !@connector.valid_quantity(quantities.money_units) {
    return Err(Planning(NegativeQuantity))
  }
  let duration = match @cost.assess_serial(11, estimates, max_entries) {
    Ok(duration) => duration
    Err(issue) => return Err(Planning(Cost(issue)))
  }
  @planning.bind_acquisition_candidate(
    registration,
    prepared.requirement,
    { requirement: prepared.requirement, scan, root, },
    duration,
    quantities,
  ).map_err(issue => Planning(issue))
}

///|
pub fn duckdb_native_preparation_scan(
  value : DuckDBNativePreparation,
) -> @duckdb.NativeScan {
  value.scan
}
