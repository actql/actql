///|
/// The existing lookup owns preparation and request order through each yield.
pub(all) enum ClientKeyedLookupReadTurn {
  LookupFinished
  LookupYield
  LookupPlanProgress
  LookupRead(ClientKeyedRequest, Int32)
  LookupRequestFailed(ClientKeyedRequestIssue)
}

///|
/// Select one actual request or cached response on the original occurrence.
/// The caller performs the selected I/O or rechecks authority for reuse.
/// A planned lookup closes its inventory before permitting either operation.
pub fn next_client_keyed_lookup_read(
  lookup : ClientKeyedLookupInput,
  quantum : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientKeyedLookupReadTurn, ClientKeyedRequestIssue] {
  if quantum <= 0 || lookup.closed || lookup.copying is Some(_) {
    return Err(Assembly("unavailable_request"))
  }
  let row = match lookup.planned_requests {
    Some(requests) if lookup.planned_order is None => {
      if requests.length() == lookup.rows {
        match
          finish_client_keyed_capture_request_plan(
            lookup, max_bytes, max_nodes, max_depth,
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      } else {
        let next = prepare_client_keyed_lookup_read_turn(
          lookup,
          requests.length(),
          quantum,
        )
        return next.bind(turn => {
          match turn {
            LookupRead(request, _) =>
              retain_client_keyed_lookup_planned_request(lookup, request).map(_ => {
                LookupPlanProgress
              })
            _ => Ok(turn)
          }
        })
      }
      lookup.accepted
    }
    _ => lookup.accepted
  }
  if row == lookup.rows {
    return Ok(LookupFinished)
  }
  let selected = if lookup.planned_order is Some(_) {
    guard client_keyed_lookup_next_planned_row(lookup) is Some(original_row) else {
      return Err(Assembly("unavailable_planned_request"))
    }
    client_keyed_lookup_planned_request(lookup, original_row).map(request => {
      LookupRead(request, -1)
    })
  } else {
    prepare_client_keyed_lookup_read_turn(lookup, row, quantum)
  }
  selected.bind(turn => {
    match turn {
      LookupRead(request, _) =>
        find_client_keyed_lookup_response(lookup, request).map(index => {
          LookupRead(request, index)
        })
      _ => Ok(turn)
    }
  })
}

///|
fn prepare_client_keyed_lookup_read_turn(
  lookup : ClientKeyedLookupInput,
  row : Int32,
  quantum : Int32,
) -> Result[ClientKeyedLookupReadTurn, ClientKeyedRequestIssue] {
  let preparation = match lookup.preparation {
    Some(value) => value
    None =>
      match start_client_keyed_lookup_request(lookup, row) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  for _ in 0..<quantum {
    match advance_client_keyed_lookup_request(lookup, preparation) {
      ClientKeyedRequestContinue(..) => ()
      ClientKeyedRequestComplete(request, ..) =>
        return Ok(LookupRead(request, -1))
      ClientKeyedRequestFailed(issue, ..) =>
        return Ok(LookupRequestFailed(issue))
    }
  }
  Ok(LookupYield)
}
