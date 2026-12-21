///|
/// The configured Local File producer can issue evidence for its own Site
/// generation and use the independently granted route to the destination.
struct NativeLocalFileProducer {
  binding : @remote_site.SiteJournalBinding
  manifest : @bundle.RemoteBundleManifest
  trust : Array[@runtime_bundle.NativeRuntimeBundleTrust]
  runtime_store : @host.ClientHostFileProducerStoreSelection?
  movement : @resident_site.ResidentRetainedInputDelegation
  budget : @remote_site.RemoteDispatchBudget
  destination : @remote_site.RemoteRetainedInputDestination
}

///|
fn admit_original_file_producer(
  source : NativeLocalExecutionSite,
  destination : NativeLocalExecutionSite,
  selected : @host.ClientHostFileProducerSelection,
  coordinator_authority : String,
) -> Result[NativeLocalFileProducer, NativeLocalAdoptionIssue] {
  if source.binding.site_key == destination.binding.site_key {
    return Err(InvalidInput)
  }
  let binding = source.binding
  let (connector_registration, connector_revision, strategy_revision) = @bundle.bundle_manifest_registration(
    source.manifest,
  )
  let destination : @remote_site.RemoteRetainedInputDestination = {
    site_key: destination.binding.site_key,
    site_generation: destination.binding.site_generation,
    runtime_bundle_cid: destination.binding.runtime_revision,
  }
  Ok({
    binding,
    manifest: source.manifest,
    trust: source.trust,
    runtime_store: selected.runtime_store,
    budget: selected.budget,
    movement: {
      dispatch: {
        coordinator_authority,
        site_key: binding.site_key,
        runtime_bundle_cid: binding.runtime_revision,
        connector_registration,
        connector_revision,
        strategy_revision,
        grant_cid: selected.operation_capability_cid,
        evidence_issuer_capability_cid: selected.evidence_issuer_capability_cid,
        budget_cids: [@remote_site.remote_dispatch_budget_cid(selected.budget)],
      },
      source_grant_cid: selected.source_grant_cid,
      destination_grant_cid: selected.destination_grant_cid,
      route_capability_cid: selected.route_capability_cid,
      destination: Some(destination),
    },
    destination,
  })
}

///|
fn NativeLocalFileProducer::dispatch_registration(
  self : Self,
) -> @host.ClientCapturedSiteRegistration {
  let { binding, movement, .. } = self
  let dispatch = movement.dispatch
  {
    destination: {
      site_key: binding.site_key,
      site_generation: binding.site_generation,
      runtime_bundle_cid: binding.runtime_revision,
    },
    connector_registration: dispatch.connector_registration,
    connector_revision: dispatch.connector_revision,
    strategy_revision: dispatch.strategy_revision,
    budget_cid: @remote_site.remote_dispatch_budget_cid(self.budget),
    evidence_issuer_capability_cid: dispatch.evidence_issuer_capability_cid,
    grant_cid: dispatch.grant_cid,
  }
}

///|
fn NativeLocalFileProducer::admits_dispatch(
  self : Self,
  request : @remote_site.DispatchRequest,
) -> Bool {
  @resident_site.check_resident_dispatch_delegation(
    self.movement.dispatch,
    request,
    self.binding.site_generation,
  )
  is Ok(_)
}

///|
/// Derive movement roles from the adopted producer for this Work's exact edge.
fn NativeLocalFileProducer::prepare_transfer_intent(
  self : Self,
  producer : @host.ClientRetainedInputProducer,
  transfer_attempt : String,
  expires_unix_ms : Int64,
  max_bytes : Int64,
) -> Result[
  @remote_site.RemoteRetainedInputIntent,
  @host.ClientRetainedTaskInputIssue,
] {
  let request = @host.client_retained_input_producer_dispatch(producer)
  if !self.admits_dispatch(request) {
    return Err(AuthorizationUnavailable)
  }
  @host.prepare_client_retained_input_intent(
    producer,
    {
      source_grant_cid: self.movement.source_grant_cid,
      destination_grant_cid: self.movement.destination_grant_cid,
      route_capability_cid: self.movement.route_capability_cid,
      transfer_attempt,
      transfer_expires_unix_ms: expires_unix_ms,
      transfer_max_bytes: max_bytes,
    },
    destination=Some(self.destination),
  )
}

///|
fn NativeLocalFileProducer::admits_transfer(
  self : Self,
  producer_request : @remote_site.DispatchRequest,
  request : @transfer.RemoteTransferRequest,
) -> Bool {
  @resident_site.check_resident_retained_input_delegation(
    self.movement,
    producer_request,
    request,
    self.binding.site_generation,
  )
  is Ok(_)
}
