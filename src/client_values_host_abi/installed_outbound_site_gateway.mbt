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
      startup.receiver_destination() is Some(destination) &&
      output.transfer_route() is @transfer.DirectStream else {
      return Ok(false)
    }
    // The adopted bundle catalog requires its original Store lock. Detect an
    // absent physical lock port before retaining Store or listener cleanup.
    guard original.root_primitives.open_advisory_lock is Some(_) else {
      return Err(Adoption(Filesystem(@local_filesystem.UnsupportedTarget)))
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
      Err(RefusedBeforeAcquisition(_)) =>
        return Err(Adoption(OriginalResourceScopePending))
      Err(CleanupRequired(failure)) => {
        pending_producer_cleanup.val = Some(() => {
          failure.retry_cleanup() is Ok(_)
        })
        return Err(Adoption(OriginalResourceScopePending))
      }
    }
    bundle_store.val = Some(bundles)
    let runtime = match
      startup.open_producer_runtime(
        site,
        bundles,
        observed_process_component_cid,
        maximum,
        process_component=@runtime_bundle.NodeHostModule,
      ) {
      Ok(value) => value
      Err(failure) => {
        pending_producer_cleanup.val = failure.cleanup
        return Err(Adoption(OriginalResourceScopePending))
      }
    }
    producer.val = Some(runtime)
    let ports = construct(material).wait() catch {
      _ => return Err(Adoption(OriginalResourceScopePending))
    }
    journal
    .install_file_site_placement(
      startup,
      runtime,
      ports.original(destination),
      admission=Some(ports.transport().admission()),
    )
    .map_err(issue => Adoption(issue))
    .map(_ => true)
  })
}
