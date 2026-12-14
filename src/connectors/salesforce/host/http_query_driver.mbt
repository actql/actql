///|
pub(all) enum QueryRequestPosition {
  Initial
  Next(Int32)
}

///|
pub(all) enum QueryHttpIssue[Issue] {
  Host(Issue)
  Rejected
  Incomplete
}

///|
pub(all) struct QueryHttpPorts[Response, Charge, Completion, Issue] {
  next_path : () -> Result[String?, Issue]
  send : async (String, QueryRequestPosition) -> Result[Response, Issue]
  accepted : (Response) -> Result[Bool, Issue]
  charge : async (Response) -> Result[Charge, Issue]
  consume : async (String, Int32, Response, Charge) -> Result[Unit, Issue]
  complete : () -> Result[Bool, Issue]
  finish : () -> Result[Completion, Issue]
  interrupt : () -> Result[Unit, Issue]
}

///|
async fn[Response, Charge, Completion, Issue] read_query_http_pages(
  ports : QueryHttpPorts[Response, Charge, Completion, Issue],
) -> Result[Completion, QueryHttpIssue[Issue]] {
  let mut page_index = 0
  while true {
    let path = match (ports.next_path)() {
      Ok(Some(path)) => path
      Ok(None) => break
      Err(issue) => return Err(Host(issue))
    }
    let position = if page_index == 0 { Initial } else { Next(page_index) }
    let response = match (ports.send)(path, position) {
      Ok(response) => response
      Err(issue) => return Err(Host(issue))
    }
    // One observed HTTP response is charged before any provider decoding,
    // even if the HTTP observation itself was rejected.
    let accepted = match (ports.accepted)(response) {
      Ok(accepted) => accepted
      Err(issue) => return Err(Host(issue))
    }
    let charge = match (ports.charge)(response) {
      Ok(charge) => charge
      Err(issue) => return Err(Host(issue))
    }
    if !accepted {
      return Err(Rejected)
    }
    match (ports.consume)(path, page_index, response, charge) {
      Ok(_) => page_index += 1
      Err(issue) => return Err(Host(issue))
    }
  }
  match (ports.complete)() {
    Ok(true) => ()
    Ok(false) => return Err(Incomplete)
    Err(issue) => return Err(Host(issue))
  }
  (ports.finish)().map_err(issue => Host(issue))
}

///|
/// One query advances only after the current response was charged, consumed
/// and acknowledged. Failure interrupts the same read, with no second send.
pub async fn[Response, Charge, Completion, Issue] drive_query_http(
  ports : QueryHttpPorts[Response, Charge, Completion, Issue],
) -> Result[Completion, QueryHttpIssue[Issue]] {
  let result = read_query_http_pages(ports)
  if result is Err(_) {
    match (ports.interrupt)() {
      Err(issue) => return Err(Host(issue))
      Ok(_) => ()
    }
  }
  result
}
