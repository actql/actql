///|
pub struct NodeOutboundSiteGatewayPeer {
  fingerprint : String
  site_key : String
  site_generation : Int32
}

///|
pub struct NodeOutboundSiteGatewayMaterial {
  key : String
  cert : String
  ca : String
  peers : FixedArray[NodeOutboundSiteGatewayPeer]
}

///|
#external
pub type NodeOutboundSiteGatewayInput

///|
extern "js" fn NodeOutboundSiteGatewayInput::of_material(
  material : NodeOutboundSiteGatewayMaterial,
) -> NodeOutboundSiteGatewayInput = "material => material"

///|
extern "js" fn NodeOutboundSiteGatewayInput::absent() -> NodeOutboundSiteGatewayInput = "() => undefined"

///|
/// Return the adopted material after its Read has closed. Starting a listener
/// is the caller's physical operation and never holds this Read.
#export_name("clientBorrowInstalledOutboundSiteGateway")
pub fn client_borrow_installed_outbound_site_gateway(
  original : InstalledLocalRuntime,
  fingerprint : (String) -> String,
) -> Result[NodeOutboundSiteGatewayInput, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) && original.submission is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  journal
  .with_original_read(_ => {
    journal.site_gateway_in_original_read(cert => {
      let value = fingerprint(cert)
      if value.is_empty() {
        None
      } else {
        Some(value)
      }
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(result => result.map_err(issue => Adoption(issue)))
  .map(gateway => {
    match gateway {
      None => NodeOutboundSiteGatewayInput::absent()
      Some(gateway) =>
        NodeOutboundSiteGatewayInput::of_material({
          key: gateway.key,
          cert: gateway.cert,
          ca: gateway.ca,
          peers: FixedArray::makei(gateway.peers.length(), index => {
            let peer = gateway.peers[index]
            {
              fingerprint: peer.fingerprint,
              site_key: peer.binding.site_key,
              site_generation: peer.binding.site_generation,
            }
          }),
        })
    }
  })
}

///|
#external
pub type NodePlacedFileOutputMaterial

///|
#external
pub type NodePlacedFileSitePortsInput

///|
extern "js" fn NodePlacedFileSitePortsInput::is_absent(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodePlacedFileSitePortsInput::original(
  self : Self,
) -> @installed_host.NativeLocalFileSitePorts[NodePlacedFileOutputMaterial] = "value => value"

///|
/// Lend the selected physical ports to the same original Journal used by Local
/// and HTTPS submissions. The shared Journal owns the placement decision.
#export_name("clientInstallPlacedFileSite")
pub fn client_install_placed_file_site(
  original : InstalledLocalRuntime,
  borrow : (
    @installed_host.NativeLocalExecutionSite,
    @remote.CoordinatorDispatchJournal,
  ) -> NodePlacedFileSitePortsInput,
) -> Result[Bool, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.submission is None &&
    original.https_body is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  journal
  .install_file_site_placement((site, coordinator) => {
    let selected = borrow(site, coordinator)
    if selected.is_absent() {
      None
    } else {
      Some(selected.original())
    }
  })
  .map_err(issue => Adoption(issue))
}
