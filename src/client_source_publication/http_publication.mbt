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
/// The declared targets and the generation builder belong to the selected
/// connector. The Host authorizes the full target set and saves once.
pub(all) struct HttpDeclarationPublicationPorts[Target, Grant, Receipt, Observed, Output, Cause] {
  authorize : async (Target) -> Result[Grant?, Cause]
  send : async (Target, Grant) -> Result[Receipt, Cause]
  observe : async (Target, Receipt) -> Result[Observed, Cause]
  current : async () -> Result[Unit, Cause]
  save : async (ArrayView[Observed]) -> Result[Output, Cause]
  close : async () -> Result[Unit, Cause]
  retain : async (Cause) -> Result[Cause, Cause]
}

///|
async fn[Target, Grant, Receipt, Observed, Output, Cause] send_http_declaration_publication(
  targets : ArrayView[Target],
  ports : HttpDeclarationPublicationPorts[
    Target,
    Grant,
    Receipt,
    Observed,
    Output,
    Cause,
  ],
  refused : () -> Cause,
) -> Result[Output, Cause] {
  let grants = Array(capacity=targets.length())
  for target in targets {
    match (ports.authorize)(target) {
      Ok(Some(grant)) => grants.push(grant)
      Ok(None) => return Err(refused())
      Err(cause) => return Err(cause)
    }
  }
  let observed = Array(capacity=targets.length())
  for index in 0..<targets.length() {
    let target = targets[index]
    let reply = match (ports.send)(target, grants[index]) {
      Ok(reply) => reply
      Err(cause) => return Err(cause)
    }
    match (ports.observe)(target, reply) {
      Ok(value) => observed.push(value)
      Err(cause) => return Err(cause)
    }
  }
  match (ports.current)() {
    Ok(_) => (ports.save)(observed[:])
    Err(cause) => Err(cause)
  }
}

///|
/// Publish a Source or Effect declaration generation through its original
/// Site. A failed release keeps custody of the same attempt.
pub async fn[Target, Grant, Receipt, Observed, Output, Cause] publish_http_declaration(
  targets : ArrayView[Target],
  ports : HttpDeclarationPublicationPorts[
    Target,
    Grant,
    Receipt,
    Observed,
    Output,
    Cause,
  ],
  refused : () -> Cause,
  primary_failure : (Cause, Cause) -> Cause,
) -> Result[Output, Cause] {
  let outcome = send_http_declaration_publication(targets, ports, refused)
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

///|
/// A connector with a single metadata request uses the same publication owner.
pub async fn[Grant, Reply, Prepared, Output, Cause] publish_http_source(
  ports : HttpSourcePublicationPorts[Grant, Reply, Prepared, Output, Cause],
  refused : () -> Cause,
  primary_failure : (Cause, Cause) -> Cause,
) -> Result[Output, Cause] {
  publish_http_declaration(
    [()][:],
    {
      authorize: _ => (ports.authorize)(),
      send: (_, grant) => (ports.send)(grant),
      observe: (_, reply) => (ports.observe)(reply).map(value => (reply, value)),
      current: () => Ok(()),
      save: observed => {
        let (reply, value) = observed[0]
        (ports.save)(reply, value)
      },
      close: ports.close,
      retain: ports.retain,
    },
    refused,
    primary_failure,
  )
}
