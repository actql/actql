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
/// Advance only after the current read was consumed and acknowledged. A
/// caller whose physical child already checks and charges a response can
/// perform that work in visit without adding a separate charge here.
pub async fn[Request, Issue] drive_http_pages_noraise(
  next : (Int32) -> Result[Request?, Issue],
  visit : async (Request, Int32) -> Result[Unit, Issue] noraise,
) -> Result[Unit, Issue] noraise {
  let mut index = 0
  while true {
    let request = match next(index) {
      Ok(Some(request)) => request
      Ok(None) => break
      Err(issue) => return Err(issue)
    }
    match visit(request, index) {
      Ok(_) => index += 1
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
priv enum HttpPageFailure[Issue] {
  Refused(Issue)
  Raised(Error)
}

///|
pub async fn[Request, Issue] drive_http_pages(
  next : (Int32) -> Result[Request?, Issue],
  visit : async (Request, Int32) -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  let result = drive_http_pages_noraise(
    index => next(index).map_err(issue => Refused(issue)),
    async fn(request, index) noraise {
      try visit(request, index) catch {
        error => Err(Raised(error))
      } noraise {
        result => result.map_err(issue => Refused(issue))
      }
    },
  )
  match result {
    Ok(_) => Ok(())
    Err(Refused(issue)) => Err(issue)
    Err(Raised(error)) => raise error
  }
}

///|
async fn[Response, Charge, Completion, Issue] read_query_http_pages(
  ports : QueryHttpPorts[Response, Charge, Completion, Issue],
) -> Result[Completion, QueryHttpIssue[Issue]] {
  let next = _ => {
    (ports.next_path)().map_err(issue => QueryHttpIssue::Host(issue))
  }
  let visit = async fn(path : String, index : Int32) {
    let position = if index == 0 { Initial } else { Next(index) }
    let response = match (ports.send)(path, position) {
      Ok(response) => response
      Err(issue) => return Err(QueryHttpIssue::Host(issue))
    }
    // One observed HTTP response is charged before any provider decoding,
    // even if the HTTP observation itself was rejected.
    let accepted = match (ports.accepted)(response) {
      Ok(accepted) => accepted
      Err(issue) => return Err(QueryHttpIssue::Host(issue))
    }
    let charge = match (ports.charge)(response) {
      Ok(charge) => charge
      Err(issue) => return Err(QueryHttpIssue::Host(issue))
    }
    if !accepted {
      return Err(QueryHttpIssue::Rejected)
    }
    (ports.consume)(path, index, response, charge).map_err(issue => {
      QueryHttpIssue::Host(issue)
    })
  }
  match drive_http_pages(next, visit) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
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
