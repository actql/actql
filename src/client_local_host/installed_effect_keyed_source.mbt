///|
// Observe the existing managed parent's current admission, then validate the
// same checked Source binding after that callback. Historical receipt DATA
// and an equal request wire cannot replace this original keyed request.
fn installed_effect_keyed_source_ledger(
  value : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  original : @publication_host.ClientEffectKeyedOriginal,
  request : @publication_host.ClientKeyedRequest,
) -> Result[@resources.Ledger, ClientInstalledSourceReadIssue] {
  let ledger = match require_installed_managed_run(value) {
    Err(issue) => return Err(ManagedRun(issue))
    Ok(value) => value
  }
  guard value.preparation is Some(PlannedEffectManaged(_, selected)) &&
    physical_equal(selected, plan) &&
    plan.model is None &&
    physical_equal(value.request, plan.request) &&
    plan.keyed_original is Some(retained) &&
    physical_equal(retained, original) &&
    @publication_host.client_effect_keyed_request_retained_parent(
      request, original, ledger,
    ) else {
    return Err(ForeignOriginal)
  }
  Ok(ledger)
}
