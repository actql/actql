///|
pub struct ReadSequence {
  priv max_requests : Int32
  priv mut remaining_requests : Int32
  priv mut remaining_rows : Int64
  priv seen : Map[String, Bool]
}

///|
pub(all) struct Limits {
  max_requests : Int32
  max_rows : Int64
}

///|
#derive(Eq, Debug)
pub(all) enum Refusal {
  RequestLimit
  RowLimit
  RepeatedCursor
}

///|
#derive(Eq, Debug)
pub(all) struct RequestSpend {
  first_ordinal : Int32
  remaining_requests : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum Step {
  Continue(cursor~ : String, remaining_rows~ : Int64)
  Finished
  Refused(Refusal)
}

///|
pub fn start(limits : Limits) -> ReadSequence {
  {
    max_requests: limits.max_requests,
    remaining_requests: limits.max_requests,
    remaining_rows: limits.max_rows,
    seen: {},
  }
}

///|
/// Rows the current read may still deliver. The provider chooses its request size.
pub fn ReadSequence::remaining_rows(self : Self) -> Int64 {
  self.remaining_rows
}

///|
/// Reserve physical requests before sending them. The ordinal is zero based.
pub fn ReadSequence::spend_requests(
  self : Self,
) -> Result[RequestSpend, Refusal] {
  if self.remaining_requests <= 0 {
    return Err(RequestLimit)
  }
  let first_ordinal = self.max_requests - self.remaining_requests
  self.remaining_requests -= 1
  Ok({ first_ordinal, remaining_requests: self.remaining_requests, })
}

///|
/// Update the remaining rows and cursor history only after admitting the page.
pub fn ReadSequence::accept_page(
  self : Self,
  rows~ : Int32,
  next_cursor~ : String?,
) -> Step {
  let rows = rows.to_int64()
  if rows > self.remaining_rows {
    return Refused(RowLimit)
  }
  match next_cursor {
    Some(cursor) => {
      if self.seen.contains(cursor) {
        return Refused(RepeatedCursor)
      }
      self.seen[cursor] = true
      self.remaining_rows -= rows
      Continue(cursor~, remaining_rows=self.remaining_rows)
    }
    None => {
      self.remaining_rows -= rows
      Finished
    }
  }
}
