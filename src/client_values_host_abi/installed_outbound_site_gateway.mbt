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
pub struct NodeOutboundSiteInputMaterial {
  origin : String
  key : String
  cert : String
  ca : String
  peer_fingerprint : String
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
  input : NodeOutboundSiteInputMaterial
}

///|
#external
pub type NodePlacedFileSitePortsInput

///|
/// Retain the physical observation on this Runtime before placement can open.
#export_name("clientBindInstalledHostComponent")
pub fn client_bind_installed_host_component(
  original : InstalledLocalRuntime,
  component_cid : String,
) -> Unit {
  if original.journal is Some(_) &&
    original.host_component_cid is None &&
    original.placed_file_site_close is None {
    original.host_component_cid = Some(component_cid)
  }
}

///|
type NodeOpenAdoptedFileProducer = (String) -> Result[
  Unit,
  @remote_runtime.NativeRemoteRuntimeIssue,
]

///|
/// Place the physical listener under the same Host lifetime before opening it.
/// The adopted Read has returned before any listener or transport is acquired.
/// Failed startup retains its close operation until the original Host returns it.
#export_name("clientInitializeInstalledFileSite")
pub fn client_initialize_installed_file_site(
  original : InstalledLocalRuntime,
  fingerprint : (String) -> String,
  construct : (NodeOutboundSiteGatewayMaterial, NodeOpenAdoptedFileProducer) -> @js_async.Promise[
    NodePlacedFileSitePortsInput,
  ],
  close : () -> @js_async.Promise[Bool],
  open_bundle_journal : @installed_host.NativeLocalJournalOpen,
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
    guard original.host_component_cid is Some(observed_process_component_cid) &&
      startup.adopts_placed_file_producer() &&
      gateway.listener is Some(listener) &&
      gateway.output_transfer is Some(output) &&
      gateway.input_transfer is Some(input) &&
      startup.site.receiver_registration is Some({ budget: Some(_), .. }) else {
      return Ok(false)
    }
    let producer : Ref[@installed_host.NativeLocalFileProducerRuntime?] = Ref(
      None,
    )
    let bundle_store : Ref[@runtime_bundle.NativeRuntimeBundleStore?] = Ref(
      None,
    )
    let pending_producer_cleanup : Ref[(() -> Bool)?] = Ref(None)
    original.placed_file_site_close = Some(() => {
      @js_async.Promise::from_async(async fn() noraise {
        if producer.val is Some(runtime) {
          if !runtime.close() {
            return false
          }
          producer.val = None
        }
        if pending_producer_cleanup.val is Some(release) {
          if !release() {
            return false
          }
          pending_producer_cleanup.val = None
        }
        if bundle_store.val is Some(store) {
          if !(store.close_checked() is Ok(_)) {
            return false
          }
          bundle_store.val = None
        }
        close().wait() catch {
          _ => false
        }
      })
    })
    let material : NodeOutboundSiteGatewayMaterial = {
      host: listener.host,
      port: listener.port,
      key: gateway.key,
      cert: gateway.cert,
      ca: gateway.ca,
      input: {
        origin: input.credentials.origin,
        key: input.credentials.key,
        cert: input.credentials.cert,
        ca: input.credentials.ca,
        peer_fingerprint: input.destination.fingerprint,
      },
      output: {
        origin: output.origin,
        route: match output.transfer_route() {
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
    let producer_open_available = Ref(true)
    defer {
      producer_open_available.val = false
    }
    let open_producer : NodeOpenAdoptedFileProducer = process_hold_id => {
      if !producer_open_available.val {
        return Err(@remote_runtime.Closed)
      }
      producer_open_available.val = false
      let physical_store : @runtime_bundle.NativeRuntimeBundleOpenPorts = {
        root: path => {
          @local_filesystem.open_root_in_current_read_context_with_custody(
            path,
            original.diagnostic_ceiling,
            private_root=true,
            primitives=original.root_primitives,
          )
        },
        database: (path, maximum) => {
          open_bundle_journal(path, false, maximum).map_err(issue => {
            @runtime_bundle.DatabaseRefused(issue)
          })
        },
      }
      let (site, bundles, maximum) = match
        startup.open_adopted_producer_site(physical_store) {
        Ok(value) => value
        Err(RefusedBeforeAcquisition(issue)) =>
          return Err(@remote_runtime.Bundle(issue))
        Err(CleanupRequired(original)) => {
          pending_producer_cleanup.val = Some(() => {
            original.retry_cleanup() is Ok(_)
          })
          return Err(@remote_runtime.Bundle(original.issue()))
        }
      }
      bundle_store.val = Some(bundles)
      startup
      .open_producer_runtime(
        site, bundles, observed_process_component_cid, process_hold_id, maximum,
      )
      .map(runtime => producer.val = Some(runtime))
      .map_err(original => {
        pending_producer_cleanup.val = original.cleanup
        original.issue
      })
    }
    let ports = construct(material, open_producer).wait() catch {
      _ => return Err(Adoption(OriginalResourceScopePending))
    }
    guard producer.val is Some(runtime) else {
      return Err(Adoption(OriginalResourceScopePending))
    }
    journal
    .install_file_site_placement(startup, runtime, ports.original())
    .map_err(issue => Adoption(issue))
    .map(_ => true)
  })
}
