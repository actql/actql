///|
/// Host-selected physical Site coordinates. Selection does not grant Site
/// access; current authority, grant, budget and movement checks remain with
/// the installing Host and the common Remote runtime.
pub(all) struct ClientValuesSiteSelection {
  site_key : String
  site_generation : Int32
  runtime_bundle_cid : String
  connector_registration : String
  connector_revision : String
  strategy_revision : String
  obligations_cid : String
  budget_cid : String
  evidence_issuer_capability_cid : String
  grant_cid : String
}

///|
/// A placement offer from the adopted Site inventory. The estimate comes
/// from the existing task/Transfer planner. Eligibility still depends on the
/// original registered implementation and current Site authority.
pub(all) struct ClientRemoteTaskPlacementOffer {
  key : String
  site : ClientCapturedSiteRegistration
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
  RetainedInput(ClientRetainedTaskDispatchIssue)
  Delivery(@remote.DispatchIssue)
}

///|
pub struct ClientCapturedSiteDispatch {
  admission : @remote.CoordinatorDispatchIntentAdmission
  input : @remote.RemoteInputBinding
  wire : String
  destination : @remote.RemoteRetainedInputDestination
}

///|
/// The common planner's choice for one original Run and checked task.
/// A Transfer may be committed to this destination before dispatch is issued.
struct ClientCapturedSitePlacement {
  original : ClientCapturedTaskRunMaterials
  run : ClientTaskRunBinding
  edge : ClientRetainedInputEdge
  selected : ClientCapturedSiteRegistration
  obligations_cid : String
}

///|
pub fn ClientCapturedSitePlacement::destination(
  self : Self,
) -> @remote.RemoteRetainedInputDestination {
  self.selected.destination
}

///|
/// An installed Site registration before a checked task supplies its output
/// obligations. A placement can select this registration without issuing work.
pub(all) struct ClientCapturedSiteRegistration {
  destination : @remote.RemoteRetainedInputDestination
  connector_registration : String
  connector_revision : String
  strategy_revision : String
  budget_cid : String
  evidence_issuer_capability_cid : String
  grant_cid : String
}

///|
pub fn ClientCapturedSiteRegistration::site_admission_scope(
  self : Self,
  coordinator_authority : String,
) -> @remote.RemoteSiteAdmissionScope {
  {
    coordinator_authority,
    site_key: self.destination.site_key,
    site_generation: self.destination.site_generation,
    runtime_bundle_cid: self.destination.runtime_bundle_cid,
    connector_registration: self.connector_registration,
    connector_revision: self.connector_revision,
    strategy_revision: self.strategy_revision,
  }
}

///|
/// Issue the Source predecessor that was already fixed by the checked edge.
pub fn ClientCapturedSitePlacement::prepare_producer_dispatch(
  self : Self,
  coordinator : @remote.CoordinatorDispatchJournal,
  producer : ClientCapturedSiteRegistration,
  task_attempt : Int32,
) -> Result[ClientCapturedSiteDispatch, ClientCapturedSiteDispatchIssue] {
  let original = self.original
  let selected = match
    checked_dispatch_site(
      original.compiled.owner,
      self.edge.producer_task,
      producer,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let input = match
    prepare_client_acquisition_task_input(
      original.compiled.owner,
      self.edge.producer_task,
    ) {
    Ok(value) => value.binding
    Err(issue) => return Err(TaskDispatch(issue))
  }
  build_original_task_dispatch(
    self.run,
    original.request,
    self.edge.producer,
    task_attempt,
    // Sibling consumers of this Source share one Coordinator attempt.
    self.edge.run_definition_cid +
    "/" +
    self.edge.producer.node_id +
    "/" +
    task_attempt.to_string(),
    selected,
    input,
  )
  .map_err(issue => TaskDispatch(issue))
  .bind(request => {
    admit_original_site_delivery(
      original, coordinator, selected, request, input,
    )
  })
}

///|
fn ClientCapturedSiteRegistration::dispatch_selection(
  self : Self,
  obligations_cid : String,
) -> ClientValuesSiteSelection {
  let site = self.destination
  {
    site_key: site.site_key,
    site_generation: site.site_generation,
    runtime_bundle_cid: site.runtime_bundle_cid,
    connector_registration: self.connector_registration,
    connector_revision: self.connector_revision,
    strategy_revision: self.strategy_revision,
    obligations_cid,
    budget_cid: self.budget_cid,
    evidence_issuer_capability_cid: self.evidence_issuer_capability_cid,
    grant_cid: self.grant_cid,
  }
}

///|
fn checked_dispatch_site(
  prepared : PreparedClientProgram,
  task : Int32,
  registration : ClientCapturedSiteRegistration,
) -> Result[ClientValuesSiteSelection, ClientCapturedSiteDispatchIssue] {
  checked_placed_client_task_obligations_cid(prepared, task)
  .map(cid => registration.dispatch_selection(cid))
  .map_err(_ => TaskDispatch(UnsupportedTask))
}

///|
/// Bind the placed edge to the accepted producer attempt from the
/// Coordinator's Read. Future handoffs still borrow its current custody.
pub fn ClientCapturedSitePlacement::prepare_retained_producer(
  self : Self,
  request : @remote.DispatchRequest,
  evidence : @remote.RemoteExecutionEvidence,
  subject : @remote.RemoteManagedOutputSubject,
  measurement : @remote.RemoteManagedOutputMeasurement,
  snapshot : @remote.CoordinatorDispatchIntentRecord,
  current : () -> @remote.CoordinatorDispatchIntentRecord?,
) -> Result[ClientRetainedInputProducer, ClientRetainedInputIssue] {
  prepare_client_coordinator_retained_input_producer_with_snapshot(
    self.edge,
    request,
    evidence,
    subject,
    measurement,
    () => Some(snapshot),
    current,
  )
}

///|
fn selected_site_destination(
  selected : ClientValuesSiteSelection,
) -> @remote.RemoteRetainedInputDestination {
  {
    site_key: selected.site_key,
    site_generation: selected.site_generation,
    runtime_bundle_cid: selected.runtime_bundle_cid,
  }
}

///|
pub fn[T] plan_client_captured_site_placement(
  original : ClientCapturedTaskRunMaterials,
  task : Int32,
  offers : ArrayView[ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  borrow : (ClientCapturedSiteRegistration) -> T?,
  admit_registration~ : ((ClientCapturedSiteRegistration) -> Bool)? = None,
) -> Result[(ClientCapturedSitePlacement, T), ClientCapturedSiteDispatchIssue] {
  if offers.is_empty() {
    return Err(NoEligibleRemoteSite)
  }
  let compiled = original.compiled
  guard compiled.compilation is Tasks(compilation) &&
    client_task_compilation_infer(compilation) is None else {
    return Err(TaskDispatch(UnsupportedTask))
  }
  let run = match
    bind_client_task_run(
      compiled.owner,
      compilation,
      compiled.admission,
      original.definition,
    ) {
    Ok(value) => value
    Err(issue) => return Err(TaskDispatch(Binding(issue)))
  }
  // The retained Transfer profile admits one checked input. Resolve that
  // edge before offering a destination, so no unsupported task starts I/O.
  let edge = match
    prepare_client_retained_dispatch_edge(compiled.owner, run, task) {
    Ok(value) => value
    Err(issue) => return Err(RetainedInput(issue))
  }
  guard checked_placed_client_task_obligations_cid(compiled.owner, task)
    is Ok(obligations_cid) else {
    return Err(TaskDispatch(UnsupportedTask))
  }
  choose_client_captured_site(offers, site_current, borrow, admit_registration~).map(candidate => {
      let (selected, original_registration) = candidate
      (
        { original, run, edge, selected, obligations_cid, },
        original_registration,
      )
    },
  )
}

///|
/// A local execution policy can require identities the Resident cannot
/// reconstruct from the original checked graph. Detect that before Transfer.
pub fn ClientCapturedSitePlacement::accepts_obligations(
  self : Self,
  obligations : @execution.ManagedObligations,
) -> Bool {
  @execution.managed_obligations_cid(obligations) == Ok(self.obligations_cid)
}

///|
/// Issue the same placement after the Transfer has supplied its committed
/// receipt. A receipt for another destination cannot choose a replacement Site.
pub fn prepare_placed_client_site_dispatch(
  placement : ClientCapturedSitePlacement,
  coordinator : @remote.CoordinatorDispatchJournal,
  task_attempt : Int32,
  dispatch_id : String,
  producer : ClientRetainedInputProducer,
  receipt : ClientRetainedTransferReceipt,
  transfer_destination : @remote.RemoteRetainedInputDestination,
  transfer_authority : ClientRetainedTransferAuthority,
  authority : () -> String,
  authorize_route~ : ((@transfer.RemoteTransferRequest) -> Bool)? = None,
) -> Result[
  (ClientCapturedSiteDispatch, ClientRetainedTaskHandoff),
  ClientCapturedSiteDispatchIssue,
] {
  let original = placement.original
  let selected = placement.selected.dispatch_selection(
    placement.obligations_cid,
  )
  prepare_current_client_retained_task_handoff(
    producer,
    receipt,
    transfer_authority,
    authority,
    Some(transfer_destination),
    authorize_route~,
  )
  .map_err(issue => RetainedInput(Input(issue)))
  .bind(pair => {
    let (handoff, input) = pair
    validate_client_retained_dispatch_edge(
      placement.edge,
      original.request,
      selected,
      input,
      handoff.current,
    )
    .map_err(issue => RetainedInput(issue))
    .bind(_ => {
      build_original_task_dispatch(
        placement.run,
        original.request,
        placement.edge.consumer,
        task_attempt,
        dispatch_id,
        selected,
        input.binding,
      )
      .map_err(issue => TaskDispatch(issue))
      .bind(request => {
        admit_original_site_delivery(
          original,
          coordinator,
          selected,
          request,
          input.binding,
        ).map(delivery => (delivery, handoff))
      })
    })
  })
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
  let selected = match
    choose_client_captured_site(offers, site_current, _ => Some(())) {
    Ok((value, _)) =>
      match checked_dispatch_site(original.compiled.owner, task, value) {
        Ok(selected) => selected
        Err(issue) => return Err(issue)
      }
    Err(issue) => return Err(issue)
  }
  issue_client_captured_site_dispatch(
    original, coordinator, task, task_attempt, dispatch_id, selected,
  )
}

///|
fn[T] choose_client_captured_site(
  offers : ArrayView[ClientRemoteTaskPlacementOffer],
  site_current : (String, Int32, String) -> Bool,
  borrow : (ClientCapturedSiteRegistration) -> T?,
  admit_registration~ : ((ClientCapturedSiteRegistration) -> Bool)? = None,
) -> Result[
  (ClientCapturedSiteRegistration, T),
  ClientCapturedSiteDispatchIssue,
] {
  let estimates = []
  let keys = []
  let sites = []
  for offer in offers {
    guard @strategy.site_candidate_accepted_duration(offer.estimate)
      is Some(duration) else {
      continue
    }
    let site = offer.site
    if admit_registration is Some(admit) && !admit(site) {
      continue
    }
    let destination = site.destination
    guard site_current(
      destination.site_key,
      destination.site_generation,
      destination.runtime_bundle_cid,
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
        destination.site_key,
        destination.site_generation.to_string(),
        destination.runtime_bundle_cid,
        site.connector_registration,
        site.connector_revision,
        site.strategy_revision,
        site.grant_cid,
        site.evidence_issuer_capability_cid,
      ] else {
      return Err(ForeignSiteRegistration)
    }
    guard borrow(site) is Some(original) else { continue }
    estimates.push(duration)
    keys.push(offer.key)
    sites.push((site, original))
  }
  match @strategy.plan_placement_index(estimates[:], keys[:]) {
    -1 => Err(NoEligibleRemoteSite)
    index if index >= 0 => Ok(sites[index])
    _ => Err(InvalidPlacement)
  }
}

///|
fn issue_client_captured_site_dispatch(
  original : ClientCapturedTaskRunMaterials,
  coordinator : @remote.CoordinatorDispatchJournal,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  selected : ClientValuesSiteSelection,
) -> Result[ClientCapturedSiteDispatch, ClientCapturedSiteDispatchIssue] {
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
  )
  .map_err(issue => TaskDispatch(issue))
  .bind(dispatch => {
    admit_original_site_delivery(
      original,
      coordinator,
      selected,
      dispatch.0,
      dispatch.1,
    )
  })
}

///|
fn admit_original_site_delivery(
  original : ClientCapturedTaskRunMaterials,
  coordinator : @remote.CoordinatorDispatchJournal,
  selected : ClientValuesSiteSelection,
  request : @remote.DispatchRequest,
  input : @remote.RemoteInputBinding,
) -> Result[ClientCapturedSiteDispatch, ClientCapturedSiteDispatchIssue] {
  let admission = match
    @remote.prepare_coordinator_dispatch_intent(coordinator, request) {
    Ok(value) => value
    Err(issue) => return Err(Delivery(issue))
  }
  @remote.remote_poll_dispatch_materials_json(request, input, original.wire)
  .map(wire => {
    admission,
    input,
    wire,
    destination: selected_site_destination(selected),
  })
  .map_err(issue => Delivery(issue))
}
