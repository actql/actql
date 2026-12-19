///|
/// A placement offer from the adopted Site inventory. The estimate comes
/// from the existing task/Transfer planner. Eligibility still depends on the
/// original registered implementation and current Site authority.
pub(all) struct ClientRemoteTaskPlacementOffer {
  key : String
  site : ClientValuesSiteSelection
  capability : @remote.RemoteExecutionCapability
  issuer : @remote.RemoteEvidenceIssuer
  estimate : @strategy.SiteCandidatePlanResult
}

///|
pub(all) enum ClientCapturedSiteDispatchIssue {
  NoEligibleRemoteSite
  InvalidPlacement
  ForeignSiteRegistration
  TaskDispatch(ClientTaskDispatchIssue)
  Delivery(@remote.DispatchIssue)
}

///|
pub struct ClientCapturedSiteDispatch {
  admission : @remote.CoordinatorDispatchIntentAdmission
  wire : String
}

///|
/// Choose among the already estimated, current adopted offers and prepare one
/// exact delivery for the captured Run. No source-free request is reconstructed
/// and no caller-provided Run, input or delivery wire can replace the original.
/// The existing Coordinator must still save the delivery before physical I/O.
pub fn prepare_client_captured_site_dispatch(
  original : ClientCapturedTaskRunMaterials,
  coordinator : @remote.CoordinatorDispatchJournal,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  offers : ArrayView[ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
) -> Result[ClientCapturedSiteDispatch, ClientCapturedSiteDispatchIssue] {
  let estimates = []
  let keys = []
  let sites = []
  for offer in offers {
    guard offer.estimate is @strategy.SiteCandidateAccepted(duration) else {
      continue
    }
    let site = offer.site
    guard site_current(
      site.site_key,
      site.site_generation,
      site.runtime_bundle_cid,
    ) else {
      continue
    }
    let scope = @remote.remote_managed_runtime_registration_scope(
      offer.capability,
      offer.issuer,
    )
    guard scope is Ok(installed) &&
      installed ==
      [
        site.site_key,
        site.site_generation.to_string(),
        site.runtime_bundle_cid,
        site.connector_registration,
        site.connector_revision,
        site.strategy_revision,
        site.grant_cid,
        site.evidence_issuer_capability_cid,
      ] else {
      return Err(ForeignSiteRegistration)
    }
    estimates.push(duration)
    keys.push(offer.key)
    sites.push(site)
  }
  let selected = match @strategy.plan_placement_index(estimates[:], keys[:]) {
    -1 => return Err(NoEligibleRemoteSite)
    index if index >= 0 => sites[index]
    _ => return Err(InvalidPlacement)
  }
  let prepared = original.compiled.owner
  guard original.compiled.compilation is Tasks(compilation) else {
    return Err(TaskDispatch(UnsupportedTask))
  }
  let run = match
    bind_client_task_run(
      prepared,
      compilation,
      original.compiled.admission,
      original.definition,
    ) {
    Ok(value) => value
    Err(issue) => return Err(TaskDispatch(Binding(issue)))
  }
  let (request, input) = match
    build_client_task_dispatch(
      prepared,
      compilation,
      run,
      original.request,
      task,
      task_attempt,
      dispatch_id,
      selected,
      () => prepare_client_task_input_binding(prepared, task),
    ) {
    Ok(value) => value
    Err(issue) => return Err(TaskDispatch(issue))
  }
  let admission = match
    @remote.prepare_coordinator_dispatch_intent(coordinator, request) {
    Ok(value) => value
    Err(issue) => return Err(Delivery(issue))
  }
  @remote.remote_poll_dispatch_materials_json(request, input, original.wire)
  .map(wire => { admission, wire, })
  .map_err(issue => Delivery(issue))
}
