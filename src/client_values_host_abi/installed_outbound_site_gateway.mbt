///|
pub struct NodeOutboundSiteGatewayPeer {
  fingerprint : String
  site_key : String
  site_generation : Int32
}

///|
pub struct NodeOutboundSiteOutputMaterial {
  origin : String
  route : String
  destination_site_key : String
  destination_site_generation : Int32
  source_site_key : String
  source_site_generation : Int32
}

///|
pub struct NodeOutboundSiteGatewayMaterial {
  host : String
  port : Int32
  key : String
  cert : String
  ca : String
  peers : FixedArray[NodeOutboundSiteGatewayPeer]
  output : NodeOutboundSiteOutputMaterial
}

///|
#external
pub type NodePlacedFileOutputMaterial

///|
#external
pub type NodePlacedFileSitePortsInput

///|
/// Place the physical listener under the same Host lifetime before opening it.
/// The adopted Read has returned before any listener or transport is acquired.
/// Failed startup retains its close operation until the original Host returns it.
#export_name("clientInitializeInstalledFileSite")
pub fn client_initialize_installed_file_site(
  original : InstalledLocalRuntime,
  fingerprint : (String) -> String,
  construct : (NodeOutboundSiteGatewayMaterial) -> @js_async.Promise[
    NodePlacedFileSitePortsInput,
  ],
  close : () -> @js_async.Promise[Bool],
) -> @js_async.Promise[Result[Bool, InstalledLocalRuntimeIssue]] {
  @js_async.Promise::from_async(async fn() noraise {
    original.close_turn.acquire()
    defer original.close_turn.release()
    guard original.journal is Some(journal) &&
      original.submission is None &&
      original.https_body is None &&
      original.placed_file_site_close is None else {
      return Err(Adoption(OriginalResourceScopePending))
    }
    let startup = match
      journal.prepare_file_site_installation(cert => {
        let value = fingerprint(cert)
        if value.is_empty() {
          None
        } else {
          Some(value)
        }
      }) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(false)
      Err(issue) => return Err(Adoption(issue))
    }
    let gateway = startup.gateway
    guard gateway.listener is Some(listener) &&
      gateway.output_transfer is Some(output) &&
      startup.site.receiver_registration is Some({ budget: Some(_), .. }) else {
      return Ok(false)
    }
    original.placed_file_site_close = Some(close)
    let material : NodeOutboundSiteGatewayMaterial = {
      host: listener.host,
      port: listener.port,
      key: gateway.key,
      cert: gateway.cert,
      ca: gateway.ca,
      output: {
        origin: output.origin,
        route: match output.route {
          @transfer.DirectStream => "direct"
          @transfer.TransferStore => "store"
        },
        destination_site_key: output.destination_site_key,
        destination_site_generation: output.destination_site_generation,
        source_site_key: startup.site.binding.site_key,
        source_site_generation: startup.site.binding.site_generation,
      },
      peers: FixedArray::makei(gateway.peers.length(), index => {
        let peer = gateway.peers[index]
        {
          fingerprint: peer.fingerprint,
          site_key: peer.binding.site_key,
          site_generation: peer.binding.site_generation,
        }
      }),
    }
    let ports = construct(material).wait() catch {
      _ => return Err(Adoption(OriginalResourceScopePending))
    }
    journal
    .install_file_site_placement(startup, ports.original())
    .map_err(issue => Adoption(issue))
    .map(_ => true)
  })
}
