///|
pub(all) struct PageReadLimits {
  max_pages : Int32
  max_requests : Int32
  max_rows : Int32
  page_size : Int32
}

///|
pub(all) enum PageReadIssue {
  InvalidBounds
  PageLimit
  RequestLimit
  RowLimit
  DuplicateKey
  RepeatedCursor
  RejectedResponse
}

///|
pub(all) enum PageReadResponseIssue[Issue] {
  Read(PageReadIssue)
  Codec(Issue)
}

///|
pub struct PageRead {
  priv limits : PageReadLimits
  priv sequence : @read_sequence.ReadSequence
  priv keys : Set[String]
  priv mut cursor : String?
}

///|
/// Convert host-supplied limits without allowing a rounded or saturated Int.
pub fn page_read_positive_limits(values : FixedArray[Double]) -> Array[Int32]? {
  let limits = []
  for value in values {
    if !(value >= 1.0 &&
      value < 2147483647.0 &&
      value == value.to_int().to_double()) {
      return None
    }
    limits.push(value.to_int())
  }
  Some(limits)
}

///|
pub fn start_page_read(
  limits : PageReadLimits,
) -> Result[PageRead, PageReadIssue] {
  if limits.max_pages < 1 ||
    limits.max_requests < limits.max_pages ||
    limits.max_rows < 1 ||
    limits.page_size < 1 {
    return Err(InvalidBounds)
  }
  Ok({
    limits,
    sequence: @read_sequence.start({
      max_requests: limits.max_requests,
      max_rows: limits.max_rows.to_int64(),
    }),
    keys: Set([]),
    cursor: None,
  })
}

///|
fn PageRead::check_remaining(
  self : Self,
  page_index : Int32,
  row_count : Int32,
) -> Result[Unit, PageReadIssue] {
  if page_index >= self.limits.max_pages {
    return Err(PageLimit)
  }
  if page_index >= self.limits.max_requests {
    return Err(RequestLimit)
  }
  if row_count >= self.limits.max_rows {
    return Err(RowLimit)
  }
  Ok(())
}

///|
fn PageRead::page_size(self : Self, row_count : Int32) -> Int32 {
  Int32::min(self.limits.page_size, self.limits.max_rows - row_count)
}

///|
pub fn PageRead::request(
  self : Self,
  page_index : Int32,
  row_count : Int32,
) -> Result[(Int32, String?), PageReadIssue] {
  self
  .check_remaining(page_index, row_count)
  .map(_ => (self.page_size(row_count), self.cursor))
}

///|
fn PageRead::accept(
  self : Self,
  page_index : Int32,
  row_count : Int32,
  rows : Int32,
  keys : ArrayView[String],
  next : String?,
) -> Result[Bool, PageReadIssue] {
  if rows > self.limits.max_rows - row_count {
    return Err(RowLimit)
  }
  for key in keys {
    if self.keys.contains(key) {
      return Err(DuplicateKey)
    }
    self.keys.insert(key)
  }
  match self.sequence.accept_page(rows~, next_cursor=next) {
    Finished => {
      self.cursor = None
      Ok(true)
    }
    Continue(cursor~, ..) =>
      // A continuation at a bound is refused before the current page is
      // delivered. The transport remains responsible for its response charge.
      self
      .check_remaining(page_index + 1, row_count + rows)
      .map(_ => {
        self.cursor = Some(cursor)
        false
      })
    Refused(RepeatedCursor) => Err(RepeatedCursor)
    Refused(_) => Err(RowLimit)
  }
}

///|
/// Consume the original charged HTTP response. The connector codec owns only
/// its envelope and cells; the shared reader owns admission and continuation.
pub fn[Page, Issue] PageRead::consume_http_page(
  self : Self,
  page_index : Int32,
  row_count : Int32,
  accepted : Bool,
  status : () -> Double,
  decode : (Int32) -> Result[Page, Issue],
  facts : (Page) -> (Int32, ArrayView[String], String?),
  encode : (Page) -> Result[String, Issue],
) -> Result[(String, Int32, Bool), PageReadResponseIssue[Issue]] {
  if !@http.accepted_credential_http_status(accepted, status, false) {
    return Err(Read(RejectedResponse))
  }
  let page = match decode(self.page_size(row_count)) {
    Ok(value) => value
    Err(issue) => return Err(Codec(issue))
  }
  let (rows, keys, next) = facts(page)
  let done = match self.accept(page_index, row_count, rows, keys, next) {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  encode(page).map(wire => (wire, rows, done)).map_err(issue => Codec(issue))
}
