///|
pub struct NodePlacedDirectBody {
  exact_bytes : Double
  receive : (Bytes) -> NodePlacedDirectBodyReply
}

///|
pub struct NodePlacedDirectBodyReply {
  status : Int32
  body : Bytes
}

///|
/// The physical listener lends the peer and bounded body. Only the original
/// Work can authorize an operation or issue a durable Transfer reply.
#export_name("clientBorrowPlacedDirectBody")
pub fn client_borrow_placed_direct_body(
  delivery : @installed_host.NativePlacedFileOutputDelivery,
  transport_cid : String,
  peer_site : String,
  peer_generation : Int32,
  verb : String,
  path : String,
  request_cid : String,
  manifest_cid : String,
  observe_material : Bool,
  observation_only : Bool,
) -> Result[NodePlacedDirectBody, Int32] {
  guard delivery.direct_ingress is Some(ingress) &&
    ingress.matches_transfer(transport_cid) &&
    ingress.borrow_http_body(
      peer_site,
      peer_generation,
      verb,
      path,
      request_cid,
      manifest_cid,
      observe_material,
      observation_only~,
    )
    is Some(body) else {
    return Err(404)
  }
  Ok({
    exact_bytes: body.bytes.to_double(),
    receive: bytes => {
      match (body.receive)(bytes) {
        Ok(@transfer_client.DirectDestinationBody(body)) =>
          { status: 200, body, }
        Ok(@transfer_client.DirectDestinationReleased(body)) =>
          { status: 410, body, }
        Err(@installed_host.ForeignAcquisition)
        | Err(@installed_host.Placement(@client.TaskNotCurrent))
        | Err(
          @installed_host.DirectOutputIngress(
            @transfer_client.DirectDestinationUnavailable,
          ),
        ) => { status: 404, body: b"{\"error\":\"not_found\"}", }
        Err(
          @installed_host.DirectOutputIngress(
            @transfer_client.DirectDestinationOperation(
              @transfer_client.Durable(
                @transfer_journal.TransactionCommit(_)
                | @transfer_journal.TransactionStop(_, _)
                | @transfer_journal.TransactionFenced
                | @transfer_journal.RecoveryRequired
                | @transfer_journal.CleanupPending,
              )
              | @transfer_client.Destination(_)
              | @transfer_client.ReconciliationRequired,
            ),
          ),
        ) => { status: 503, body: b"{\"error\":\"transfer_unavailable\"}", }
        Err(@installed_host.DirectOutputIngress(_)) =>
          { status: 409, body: b"{\"error\":\"transfer_rejected\"}", }
        Err(_) =>
          { status: 503, body: b"{\"error\":\"transfer_unavailable\"}", }
      }
    },
  })
}
