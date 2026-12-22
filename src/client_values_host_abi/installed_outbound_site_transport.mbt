///|
#external
pub type NodePlacedFileSiteTransport

///|
extern "js" fn node_placed_file_epoch_ms() -> Int64 = "() => BigInt(Date.now())"

///|
extern "js" fn NodePlacedFileSitePortsInput::transport(
  self : Self,
) -> NodePlacedFileSiteTransport = "ports => ports.transport"

///|
extern "js" fn NodePlacedFileSiteTransport::is_open(self : Self) -> Bool = "port => port.isOpen()"

///|
extern "js" fn NodePlacedFileSiteTransport::observe_site_admission(
  self : Self,
  site : String,
  generation : Int32,
  request_cid : String,
  envelope : String,
  timeout : Int32,
  admit : (String) -> Bool,
) -> @js_async.Promise[Bool] = "(port, site, generation, cid, envelope, timeout, admit) => port.observeSiteAdmission(site, generation, cid, envelope, timeout, admit)"

///|
fn NodePlacedFileSiteTransport::admission(
  self : Self,
) -> @installed_host.NativePlacedFileSiteAdmission {
  {
    observe: async fn(site, generation, cid, envelope, timeout, admit) noraise {
      self
      .observe_site_admission(site, generation, cid, envelope, timeout, admit)
      .wait() catch {
        _ => false
      }
    },
  }
}

///|
#external
pub type NodePlacedFileTransportObservation

///|
extern "js" fn NodePlacedFileTransportObservation::borrow(
  self : Self,
  absent : @installed_host.NativePlacedFileObservation?,
  accept : (@installed_host.NativePlacedFileObservation) -> @installed_host.NativePlacedFileObservation?,
) -> @installed_host.NativePlacedFileObservation? = "(value, absent, accept) => value === undefined ? absent : accept(value)"

///|
#external
pub type NodePlacedFileHttpReply

///|
extern "js" fn NodePlacedFileHttpReply::status(self : Self) -> Int32 = "reply => reply.status"

///|
extern "js" fn NodePlacedFileHttpReply::body(self : Self) -> Bytes = "reply => reply.body"

///|
extern "js" fn NodePlacedFileSitePortsInput::exchange_input(
  self : Self,
  url : String,
  verb : String,
  headers : FixedArray[@physical_http.NativeHttpHeader],
  body : Bytes,
) -> @js_async.Promise[NodePlacedFileHttpReply] = "(port, url, method, headers, body) => port.exchangeInput({url, method, headers, body})"

///|
extern "js" fn NodePlacedFileSiteTransport::send(
  self : Self,
  envelope : String,
  receive : @installed_host.NativePlacedFileReceive,
  current : @installed_host.NativePlacedFileConsumerCurrent,
) -> @js_async.Promise[NodePlacedFileTransportObservation] = "(port, envelope, receive, current) => port.send(envelope, receive, current)"

///|
extern "js" fn NodePlacedFileSiteTransport::observe(
  self : Self,
  request : @remote.DispatchRequest,
  receive : @installed_host.NativePlacedFileReceive,
  current : @installed_host.NativePlacedFileConsumerCurrent,
) -> @js_async.Promise[NodePlacedFileTransportObservation] = "(port, request, receive, current) => port.observe(request, receive, current)"

///|
type NodeSealStoredOutput = (@installed_host.NativePlacedFileOutputDelivery) -> Result[
  Unit,
  @installed_host.NativeLocalFileTransferIssue,
]

///|
extern "js" fn NodePlacedFileSiteTransport::prepare_cleanup(
  self : Self,
  request : @remote.DispatchRequest,
  release_output : Bool,
  receive : @installed_host.NativePlacedFileReceive,
  confirmed : (@installed_host.NativePlacedFileObservation) -> Bool,
) -> (Bool) -> @js_async.Promise[Bool] =
  #| (port, request, release, receive, confirmed) => {
  #|   const offer = port.prepareCleanup(request, release, receive, confirmed);
  #|   return alreadyRetired => offer(undefined, alreadyRetired);
  #| }

///|
extern "js" fn NodePlacedFileSiteTransport::borrow_store_output(
  self : Self,
  absent : NodeSealStoredOutput?,
  present : (NodeSealStoredOutput) -> NodeSealStoredOutput?,
) -> NodeSealStoredOutput? =
  #| (port, absent, present) => typeof port.sealStoredOutput === "function"
  #|   ? present(delivery => port.sealStoredOutput(delivery))
  #|   : absent

///|
extern "js" fn NodePlacedFileSiteTransport::plan_output(
  self : Self,
  poll : @installed_host.NativePlacedFileOutputPlanPoll,
) -> @js_async.Promise[@installed_host.NativePlacedFileOutputDelivery] = "(port, poll) => port.planOutput(poll)"

///|
extern "js" fn NodePlacedFileSiteTransport::report_output(
  self : Self,
  poll : @installed_host.NativePlacedFileOutputReportPoll,
) -> @js_async.Promise[@installed_host.NativePlacedFileOutputAcknowledgement] = "(port, poll) => port.reportOutput(poll)"

///|
async fn NodePlacedFileSitePortsInput::original_http_exchange(
  self : Self,
  url : String,
  verb : @physical_http.NativeHttpMethod,
  headers : FixedArray[@physical_http.NativeHttpHeader],
  body : Bytes,
) -> Result[@physical_http.NativeHttpResponse, @physical_http.NativeHttpIssue] noraise {
  let wire_verb = match verb {
    @physical_http.Get => "GET"
    @physical_http.Post => "POST"
    @physical_http.Put => "PUT"
    @physical_http.Patch => "PATCH"
    @physical_http.Delete => return Err(@physical_http.InvalidRequest)
  }
  let reply = self.exchange_input(url, wire_verb, headers, body).wait() catch {
      _ => return Err(@physical_http.Transport("placed-file-direct-exchange"))
    }
  Ok({ status: reply.status(), body: reply.body(), headers: [], })
}

///|
/// Convert JS Promises before lending the transport to the cooperative DAG.
/// An interrupted observation stays unresolved and cannot issue another send.
fn NodePlacedFileSitePortsInput::original(
  self : Self,
  destination : @remote.RemoteRetainedInputDestination,
) -> @installed_host.NativeLocalFileSitePorts {
  let transport = self.transport()
  {
    physical: {
      synchronous: {
        now_unix_ms: node_placed_file_epoch_ms,
        destination_current: selected => {
          selected == destination && transport.is_open()
        },
      },
      exchange_input: async fn(request) noraise {
        self.original_http_exchange(
          request.url,
          request.verb,
          request.headers,
          request.body,
        )
      },
      send: async fn(wire, receive, current) noraise {
        let reply = transport.send(wire, receive, current).wait() catch {
            _ => return None
          }
        reply.borrow(None, observation => Some(observation))
      },
      observe: async fn(request, receive, current) noraise {
        let reply = transport.observe(request, receive, current).wait() catch {
            _ => return None
          }
        reply.borrow(None, observation => Some(observation))
      },
      prepare_cleanup: (request, release, receive, confirmed) => {
        let cleanup = transport.prepare_cleanup(
          request, release, receive, confirmed,
        )
        async fn(already_retired) noraise {
          cleanup(already_retired).wait() catch {
            _ => false
          }
        }
      },
      seal_stored_output: transport.borrow_store_output(None, seal => Some(seal)),
      plan_output: async fn(poll) noraise {
        Ok(transport.plan_output(poll).wait()) catch {
          _ => Err(@installed_host.TransferUnavailable)
        }
      },
      report_output: async fn(poll) noraise {
        Ok(transport.report_output(poll).wait()) catch {
          _ => Err(@installed_host.TransferUnavailable)
        }
      },
    },
  }
}
