///|
pub struct NodeOutboundSiteGatewayPeer {
  fingerprint : String
  site_key : String
  site_generation : Int32
}

///|
pub struct NodeOutboundSiteGatewayMaterial {
  host : String
  port : Int32
  key : String
  cert : String
  ca : String
  peers : FixedArray[NodeOutboundSiteGatewayPeer]
}

///|
#external
pub type NodePlacedFileSiteStartupInput

///|
pub struct NodePlacedFileSiteStartup {
  original : @installed_host.NativeLocalFileSiteInstallation
  material : NodeOutboundSiteGatewayMaterial
}

///|
extern "js" fn NodePlacedFileSiteStartupInput::present(
  startup : NodePlacedFileSiteStartup,
) -> NodePlacedFileSiteStartupInput = "startup => startup"

///|
extern "js" fn NodePlacedFileSiteStartupInput::absent() -> NodePlacedFileSiteStartupInput = "() => undefined"

///|
/// Lend one captured adoption to the physical listener after its Read.
#export_name("clientPrepareInstalledFileSite")
pub fn client_prepare_installed_file_site(
  original : InstalledLocalRuntime,
  fingerprint : (String) -> String,
) -> Result[NodePlacedFileSiteStartupInput, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.submission is None &&
    original.https_body is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  journal
  .prepare_file_site_installation(cert => {
    let value = fingerprint(cert)
    if value.is_empty() {
      None
    } else {
      Some(value)
    }
  })
  .map_err(issue => Adoption(issue))
  .map(startup => {
    match startup {
      None => NodePlacedFileSiteStartupInput::absent()
      Some(original) => {
        let gateway = original.gateway
        guard gateway.listener is Some(listener) &&
          gateway.output_transfer is Some(_) else {
          return NodePlacedFileSiteStartupInput::absent()
        }
        NodePlacedFileSiteStartupInput::present({
          original,
          material: {
            host: listener.host,
            port: listener.port,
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
          },
        })
      }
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
extern "js" fn NodePlacedFileSitePortsInput::original(
  self : Self,
) -> @installed_host.NativeLocalFileSitePorts[NodePlacedFileOutputMaterial] = "value => value"

///|
/// Lend the selected physical ports to the same original Journal used by Local
/// and HTTPS submissions. The shared Journal owns the placement decision.
#export_name("clientInstallPlacedFileSite")
pub fn client_install_placed_file_site(
  original : InstalledLocalRuntime,
  startup : @installed_host.NativeLocalFileSiteInstallation,
  ports : NodePlacedFileSitePortsInput,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard original.journal is Some(journal) &&
    original.submission is None &&
    original.https_body is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  journal
  .install_file_site_placement(startup, ports.original())
  .map_err(issue => Adoption(issue))
}
