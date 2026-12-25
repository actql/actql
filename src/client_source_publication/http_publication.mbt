///|
/// The selected original Site supplies each operation and its release.
pub(all) struct HttpSourcePublicationPorts[Grant, Reply, Prepared, Output, Cause] {
  authorize : async () -> Result[Grant?, Cause]
  send : async (Grant) -> Result[Reply, Cause]
  observe : async (Reply) -> Result[Prepared, Cause]
  save : async (Reply, Prepared) -> Result[Output, Cause]
  close : async () -> Result[Unit, Cause]
  retain : async (Cause) -> Result[Cause, Cause]
}

///|
async fn[Grant, Reply, Prepared, Output, Cause] send_http_source_publication(
  ports : HttpSourcePublicationPorts[Grant, Reply, Prepared, Output, Cause],
  refused : () -> Cause,
) -> Result[Output, Cause] {
  let grant = match (ports.authorize)() {
    Ok(Some(grant)) => grant
    Ok(None) => return Err(refused())
    Err(cause) => return Err(cause)
  }
  let reply = match (ports.send)(grant) {
    Ok(reply) => reply
    Err(cause) => return Err(cause)
  }
  let value = match (ports.observe)(reply) {
    Ok(value) => value
    Err(cause) => return Err(cause)
  }
  (ports.save)(reply, value)
}

///|
/// Send one authorized discovery request, publish its binding, and release the
/// original Site. A release retry retains custody without repeating discovery.
pub async fn[Grant, Reply, Prepared, Output, Cause] publish_http_source(
  ports : HttpSourcePublicationPorts[Grant, Reply, Prepared, Output, Cause],
  refused : () -> Cause,
  primary_failure : (Cause, Cause) -> Cause,
) -> Result[Output, Cause] {
  let outcome = send_http_source_publication(ports, refused)
  match (ports.close)() {
    Ok(_) => outcome
    Err(close) => {
      let primary = match outcome {
        Ok(_) => close
        Err(cause) => primary_failure(cause, close)
      }
      match (ports.retain)(primary) {
        Ok(cause) | Err(cause) => Err(cause)
      }
    }
  }
}
