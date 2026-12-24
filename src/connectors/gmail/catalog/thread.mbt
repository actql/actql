///|
#derive(Eq, Debug)
pub(all) enum GmailThreadIssue {
  InvalidLimits
  BudgetExceeded
  InvalidResponse
  InvalidCell(String)
  ForeignThread
  DuplicateMessage
  UnsupportedDate
  InvalidSelection(String)
}

///|
pub fn gmail_thread_columns() -> Array[(String, @contract.Contract)] {
  let text = @contract.primitive(@contract.StringType, nullable=false)
  [
    ("id", text),
    ("labels", @contract.array_contract(text, nullable=false).unwrap()),
    (
      "last_message_date",
      @contract.primitive(@contract.TimestampType, nullable=true),
    ),
    (
      "message_count",
      @contract.primitive(@contract.Signed64Type, nullable=false),
    ),
    ("subject", @contract.primitive(@contract.StringType, nullable=true)),
  ]
}

///|
fn gmail_thread_text(
  object : @decode.ObjectView,
  name : String,
) -> Result[String, GmailThreadIssue] {
  guard @decode.field(object, name) is Present(value) &&
    @decode.text(value) is Ok(text) else {
    return Err(InvalidCell(name))
  }
  Ok(text)
}

///|
fn gmail_thread_message_date(
  date : String?,
  internal_date : Int64?,
  budget : @list.ContentBudget,
) -> Result[String, GmailThreadIssue] {
  if date is Some(text) {
    match
      gmail_header_date(text, units => budget.fits("maxHeaderUnits", units), depth => {
        budget.fits("maxCommentDepth", depth)
      }) {
      Ok(utc) => return Ok(utc)
      Err(Unsupported) => return Err(UnsupportedDate)
      Err(BudgetExceeded) => return Err(BudgetExceeded)
      Err(Malformed) => ()
    }
  }
  guard internal_date is Some(milliseconds) else {
    return Err(InvalidCell("internalDate"))
  }
  guard @admitted.epoch_milliseconds_timestamp(milliseconds) is Some(utc) else {
    return Err(UnsupportedDate)
  }
  Ok(utc)
}

///|
pub fn project_gmail_thread(
  root : @decode.ObjectView,
  id : String,
  budget : @list.ContentBudget,
) -> Result[Array[@admitted.Value], GmailThreadIssue] {
  guard @decode.field(root, "messages") is Present(messages) &&
    @decode.array_length(messages) is Some(count) else {
    return Err(InvalidCell("messages"))
  }
  if !budget.take("maxMessages", count) {
    return Err(BudgetExceeded)
  }
  let ids : Map[String, Bool] = Map([])
  let labels : Array[@admitted.Value] = []
  let label_ids : Map[String, Bool] = Map([])
  let mut subject : String? = None
  let mut latest : String? = None
  for index in 0..<count {
    guard @decode.open_object(@decode.element_at(messages, index).unwrap())
      is Ok(message) else {
      return Err(InvalidResponse)
    }
    let message_id = match gmail_thread_text(message, "id") {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if message_id.is_empty() {
      return Err(InvalidCell("id"))
    }
    if ids.contains(message_id) {
      return Err(DuplicateMessage)
    }
    ids[message_id] = true
    let thread_id = match gmail_thread_text(message, "threadId") {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if thread_id != id {
      return Err(ForeignThread)
    }
    // Retain exact supplied int64 even when a valid Date wins. A malformed
    // known internalDate field is not hidden by the selected header.
    let internal_date = match @decode.field(message, "internalDate") {
      Missing => None
      ExplicitNull => return Err(InvalidCell("internalDate"))
      Present(value) =>
        match @decode.decimal_int64(value) {
          Ok(value) => Some(value)
          Err(_) => return Err(InvalidCell("internalDate"))
        }
    }
    let message_labels = match @decode.field(message, "labelIds") {
      Present(value) => Some(value)
      Missing => None
      _ => return Err(InvalidCell("labelIds"))
    }
    let label_count = match message_labels {
      None => 0
      Some(value) =>
        match @decode.array_length(value) {
          Some(count) => count
          None => return Err(InvalidCell("labelIds"))
        }
    }
    if !budget.take("maxLabels", label_count) {
      return Err(BudgetExceeded)
    }
    for label_index in 0..<label_count {
      guard @decode.text(
          @decode.element_at(message_labels.unwrap(), label_index).unwrap(),
        )
        is Ok(label) &&
        !label.is_empty() else {
        return Err(InvalidCell("labelIds"))
      }
      if !label_ids.contains(label) {
        label_ids[label] = true
        labels.push(@admitted.text_value(label, 0x7fffffff).unwrap())
      }
    }
    guard @decode.field(message, "payload") is Present(payload) &&
      @decode.open_object(payload) is Ok(payload) else {
      return Err(InvalidCell("payload.headers"))
    }
    let headers = match @decode.field(payload, "headers") {
      Present(value) => Some(value)
      Missing => None
      _ => return Err(InvalidCell("payload.headers"))
    }
    let header_count = match headers {
      None => 0
      Some(value) =>
        match @decode.array_length(value) {
          Some(count) => count
          None => return Err(InvalidCell("payload.headers"))
        }
    }
    if !budget.take("maxHeaders", header_count) {
      return Err(BudgetExceeded)
    }
    let mut date : String? = None
    let mut found_subject = false
    for header_index in 0..<header_count {
      guard @decode.open_object(
          @decode.element_at(headers.unwrap(), header_index).unwrap(),
        )
        is Ok(header) else {
        return Err(InvalidCell("payload.headers"))
      }
      let name = match gmail_thread_text(header, "name") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let value = match gmail_thread_text(header, "value") {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if name.is_empty() {
        return Err(InvalidCell("payload.headers.name"))
      }
      for unit in name.iter() {
        if unit.to_int() < 33 || unit.to_int() > 126 || unit == ':' {
          return Err(InvalidCell("payload.headers.name"))
        }
      }
      match name.to_lower() {
        "subject" if index == 0 => {
          if found_subject {
            return Err(InvalidCell("subject"))
          }
          found_subject = true
          subject = Some(value)
        }
        "date" => {
          if date is Some(_) {
            return Err(InvalidCell("date"))
          }
          date = Some(value)
        }
        _ => ()
      }
    }
    let utc = match gmail_thread_message_date(date, internal_date, budget) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match latest {
      None => latest = Some(utc)
      Some(previous) => {
        guard @admitted.compare_timestamp_text(utc, previous) is Some(order) else {
          return Err(UnsupportedDate)
        }
        if order > 0 {
          latest = Some(utc)
        }
      }
    }
  }
  let date_value = match latest {
    None => @admitted.null_value()
    Some(utc) => {
      // The generated scalar constructor requires a non-null Timestamp.
      // The ordinary final recheck below binds it to this nullable column.
      guard @admitted.checked_timestamp_value(
          utc,
          @contract.primitive(@contract.TimestampType, nullable=false),
        )
        is Some(checked) else {
        return Err(UnsupportedDate)
      }
      checked.value
    }
  }
  let subject_value = match subject {
    None => @admitted.null_value()
    Some(text) => @admitted.text_value(text, 0x7fffffff).unwrap()
  }
  Ok([
    @admitted.text_value(id, 0x7fffffff).unwrap(),
    @admitted.array_value(labels),
    date_value,
    @admitted.signed64_value(count.to_int64()),
    subject_value,
  ])
}
