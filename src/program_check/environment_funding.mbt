///|
/// The caller funds each phase on its existing reservation. The retained
/// increment stays live beside every subsequent phase. Execution describes
/// this phase's peak, including its own retained increment.
pub type SourceCatalogFunding = (
  @environment.RegistryConstructionExtent,
  @environment.RegistryConstructionExtent,
) -> Bool

///|
let empty_environment_extent : @environment.RegistryConstructionExtent = {
  record_headers: 0L,
  reference_slots: 0L,
  scalar_words: 0L,
  owned_utf16_units: 0L,
  owned_wire_bytes: 0L,
}

///|
fn fund_environment_inspection(
  fund : SourceCatalogFunding,
  inspection : @environment.RegistryConstructionExtent,
) -> Unit raise EnvironmentFailure {
  if !fund(empty_environment_extent, inspection) {
    raise BudgetExceeded
  }
}

///|
fn fund_environment_construction(
  fund : SourceCatalogFunding,
  retained : @environment.RegistryConstructionExtent?,
  execution : @environment.RegistryConstructionExtent?,
) -> Unit raise EnvironmentFailure {
  guard retained is Some(retained) && execution is Some(execution) else {
    raise BudgetExceeded
  }
  // The reader's typed result, budget/caps, observations and remaining
  // continuation frames are a fixed addition to the physical backing quote.
  // The new stage's backing already includes its own retained objects.
  if !fund(retained, {
      ..execution,
      record_headers: execution.record_headers + 16L,
      reference_slots: execution.reference_slots + 16L,
      scalar_words: execution.scalar_words + 24L,
    }) {
    raise BudgetExceeded
  }
}

///|
// The public Catalog handle retains its usage and nominal Environment.
// Identity budgets, bounded result/closure carriers and the scalar
// registry/Catalog/reference/policy inspectors use fixed scratch.
fn fund_environment_entry(
  fund : SourceCatalogFunding,
) -> Unit raise EnvironmentFailure {
  fund_environment_construction(
    fund,
    Some({
      ..empty_environment_extent,
      record_headers: 3L,
      reference_slots: 5L,
      scalar_words: 5L,
    }),
    Some({
      ..empty_environment_extent,
      record_headers: 48L,
      reference_slots: 48L,
      scalar_words: 72L,
    }),
  )
}
