///|
pub(all) enum HttpReadBudgetIssue {
  RequestLimit
  PageLimit
  RowLimit
  DuplicateRecord
  CursorCycle
}

///|
pub struct HttpReadBudget {
  max_requests : Int32
  max_pages : Int32
  max_rows : Int32
  per_page : Int32
  mut requests : Int32
  mut pages : Int32
  mut rows : Int32
  mut cursor : String?
  ids : @hashset.HashSet[String]
  cursors : @hashset.HashSet[String]
}

///|
pub fn HttpReadBudget::new(
  max_requests : Int32,
  max_pages : Int32,
  max_rows : Int32,
  per_page : Int32,
) -> HttpReadBudget {
  {
    max_requests,
    max_pages,
    max_rows,
    per_page,
    requests: 0,
    pages: 0,
    rows: 0,
    cursor: None,
    ids: @hashset.HashSet([]),
    cursors: @hashset.HashSet([]),
  }
}

///|
pub fn HttpReadBudget::take_request(
  self : Self,
) -> Result[Int32, HttpReadBudgetIssue] {
  if self.requests >= self.max_requests {
    return Err(RequestLimit)
  }
  let index = self.requests
  self.requests += 1
  Ok(index)
}

///|
pub fn HttpReadBudget::request_count(self : Self) -> Int32 {
  self.requests
}

///|
pub fn HttpReadBudget::page_request(
  self : Self,
) -> Result[(Int32, String?), HttpReadBudgetIssue] {
  if self.pages >= self.max_pages {
    return Err(PageLimit)
  }
  let remaining = self.max_rows - self.rows
  let rows = if self.per_page < remaining { self.per_page } else { remaining }
  guard rows > 0 else { return Err(RowLimit) }
  Ok((rows, self.cursor))
}

///|
pub fn HttpReadBudget::observe_record(
  self : Self,
  id : String,
) -> Result[Unit, HttpReadBudgetIssue] {
  if self.ids.contains(id) {
    return Err(DuplicateRecord)
  }
  self.ids.insert(id)
  Ok(())
}

///|
pub fn HttpReadBudget::check_page(
  self : Self,
  rows : Int32,
) -> Result[Unit, HttpReadBudgetIssue] {
  if rows > self.max_rows - self.rows {
    Err(RowLimit)
  } else {
    Ok(())
  }
}

///|
/// Call only after the current page was consumed. The following cursor cannot
/// be used until that page's acknowledgement has returned.
pub fn HttpReadBudget::advance(
  self : Self,
  rows : Int32,
  cursor : String?,
) -> Result[Bool, HttpReadBudgetIssue] {
  self.pages += 1
  self.rows += rows
  self.cursor = cursor
  guard cursor is Some(cursor) else { return Ok(false) }
  if self.cursors.contains(cursor) {
    return Err(CursorCycle)
  }
  self.cursors.insert(cursor)
  if self.rows >= self.max_rows {
    return Err(RowLimit)
  }
  Ok(true)
}

///|
pub fn HttpReadBudget::retire(self : Self) -> Unit {
  self.ids.clear()
  self.cursors.clear()
  self.cursor = None
}

///|
/// Consume each bounded page before advancing to its continuation.
pub async fn[Page, Issue] drive_bounded_http_read_pages(
  budget : HttpReadBudget,
  send : async (Int32, String?) -> Result[Page, Issue],
  row_count : (Page) -> Int32,
  next_cursor : (Page) -> String?,
  acknowledge : async (Page) -> Result[Unit, Issue],
  refused : (HttpReadBudgetIssue) -> Issue,
) -> Result[Unit, Issue] {
  let done = Ref(false)
  drive_http_pages(
    _ => {
      if done.val {
        Ok(None)
      } else {
        budget.page_request().map(page => Some(page)).map_err(refused)
      }
    },
    async fn(request, _) {
      let (size, cursor) = request
      let page = match send(size, cursor) {
        Ok(page) => page
        Err(issue) => return Err(issue)
      }
      let rows = row_count(page)
      match budget.check_page(rows) {
        Err(issue) => return Err(refused(issue))
        Ok(_) => ()
      }
      match acknowledge(page) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      budget
      .advance(rows, next_cursor(page))
      .map(more => done.val = !more)
      .map_err(refused)
    },
  )
}
