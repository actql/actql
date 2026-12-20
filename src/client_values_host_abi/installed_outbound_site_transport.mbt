///|
/// These callbacks and handles are issued by the common Host and forwarded by
/// Node. Node's Promise functions live on a separate physical transport port.
pub struct NodePlacedFileSiteSynchronous {
  producer : @host.ClientRemoteTaskPlacementOffer
  offer : (@installed_host.NativeClientRelationFileWork, Int32) -> @installed_host.NativeLocalFileSiteOffer?
  registration_at : (@remote.RemoteRetainedInputDestination) -> @connector.CapabilityRegistration?
  physical : @installed_host.NativePlacedFileSynchronousPhysical
  refuse : (@installed_host.NativeLocalFileTransferIssue) -> @client.LocalValuesExecutionIssue
}

///|
#external
pub type NodePlacedFileSiteTransport

///|
extern "js" fn NodePlacedFileSitePortsInput::synchronous(
  self : Self,
) -> NodePlacedFileSiteSynchronous = "ports => ports.synchronous"

///|
extern "js" fn NodePlacedFileSitePortsInput::transport(
  self : Self,
) -> NodePlacedFileSiteTransport = "ports => ports.transport"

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
pub type NodePlacedFileTransferContinuation

///|
extern "js" fn NodePlacedFileTransferContinuation::borrow(
  self : Self,
  complete : Result[
    @installed_host.NativePlacedFileTransferProgress[Unit],
    @installed_host.NativeLocalFileTransferIssue,
  ],
  accept : (
    () -> @js_async.Promise[
      Result[Bool, @installed_host.NativeLocalFileTransferIssue],
    ],
  ) -> Result[
    @installed_host.NativePlacedFileTransferProgress[Unit],
    @installed_host.NativeLocalFileTransferIssue,
  ],
  invalid : Result[
    @installed_host.NativePlacedFileTransferProgress[Unit],
    @installed_host.NativeLocalFileTransferIssue,
  ],
) -> Result[
  @installed_host.NativePlacedFileTransferProgress[Unit],
  @installed_host.NativeLocalFileTransferIssue,
] =
  #| (value, complete, accept, invalid) => value === undefined ? complete :
  #|   typeof value === "function" ? accept(value) : invalid

///|
fn NodePlacedFileTransferContinuation::original(
  self : Self,
) -> Result[
  @installed_host.NativePlacedFileTransferProgress[Unit],
  @installed_host.NativeLocalFileTransferIssue,
] {
  self.borrow(
    Ok(@installed_host.TransferReceived(())),
    observe => {
      Ok(
        @installed_host.TransferWaiting(async fn() noraise {
          let result = observe().wait() catch {
            _ => return Err(@installed_host.TransferUnavailable)
          }
          result.map(ready => if ready { Some(()) } else { None })
        }),
      )
    },
    Err(@installed_host.TransferUnavailable),
  )
}

///|
extern "js" fn NodePlacedFileSiteTransport::publish_producer(
  self : Self,
  envelope : String,
  prepare : @installed_host.NativePlacedFileProducerOutput,
  receive : @installed_host.NativePlacedFileReceive,
) -> @js_async.Promise[NodePlacedFileTransportObservation] = "(port, envelope, prepare, receive) => port.publishProducer(envelope, prepare, receive)"

///|
extern "js" fn NodePlacedFileSiteTransport::plan_transfer(
  self : Self,
  poll : @installed_host.NativePlacedFilePoll[@remote.RemoteRetainedInputPlan],
) -> @js_async.Promise[
  Result[
    @remote.RemoteRetainedInputPlan,
    @installed_host.NativeLocalFileTransferIssue,
  ],
] = "(port, poll) => port.planTransfer(poll)"

///|
extern "js" fn NodePlacedFileSiteTransport::transfer_retained_input(
  self : Self,
  poll : @installed_host.NativePlacedFilePoll[@remote.RemoteRetainedInputResult],
  current : (String) -> Result[
    @installed_host.NativePlacedFileTransferCurrentPoll,
    @installed_host.NativeLocalFileTransferIssue,
  ],
  receive : (@host.ClientRetainedTransferReceipt) -> Result[
    Unit,
    @installed_host.NativeLocalFileTransferIssue,
  ],
  charge : (Int64) -> Result[Unit, @resources.LedgerIssue],
) -> @js_async.Promise[
  Result[
    NodePlacedFileTransferContinuation,
    @installed_host.NativeLocalFileTransferIssue,
  ],
] = "(port, poll, current, receive, charge) => port.transfer(poll, current, receive, charge)"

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
extern "js" fn NodePlacedFileSiteTransport::prepare_output(
  self : Self,
  journal : @transfer_journal.Journal,
  request : @remote.DispatchRequest,
  output : @remote_completion.RemoteManagedOutputProof,
  inputs : FixedArray[@execution.ManagedInputBinding],
) -> @js_async.Promise[
  Result[
    @installed_host.NativePlacedFileOutputReceiver[NodePlacedFileOutputMaterial],
    @installed_host.NativeLocalFileTransferIssue,
  ],
] = "(port, journal, request, output, inputs) => port.prepareOutput(journal, request, output, inputs)"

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
/// Convert JS Promises before lending the transport to the cooperative DAG.
/// An interrupted observation stays unresolved and cannot issue another send.
fn NodePlacedFileSitePortsInput::original(
  self : Self,
) -> @installed_host.NativeLocalFileSitePorts[NodePlacedFileOutputMaterial] {
  let ports = self.synchronous()
  let transport = self.transport()
  {
    producer: ports.producer,
    offer: ports.offer,
    registration_at: ports.registration_at,
    refuse: ports.refuse,
    physical: {
      synchronous: ports.physical,
      publish_producer: async fn(wire, prepare, receive) noraise {
        let reply = transport.publish_producer(wire, prepare, receive).wait() catch {
            _ => return None
          }
        reply.borrow(None, observation => Some(observation))
      },
      plan_transfer: async fn(poll) noraise {
        transport.plan_transfer(poll).wait() catch {
          _ => Err(@installed_host.TransferUnavailable)
        }
      },
      transfer: async fn(poll, current, receive, charge) noraise {
        let reply = transport
          .transfer_retained_input(poll, current, receive, charge)
          .wait() catch {
            _ => return Err(@installed_host.TransferUnavailable)
          }
        reply.bind(NodePlacedFileTransferContinuation::original)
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
      prepare_output: async fn(journal, request, output, inputs) noraise {
        transport
        .prepare_output(
          journal,
          request,
          output,
          FixedArray::from_array(inputs[:]),
        )
        .wait() catch {
          _ => Err(@installed_host.TransferUnavailable)
        }
      },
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
