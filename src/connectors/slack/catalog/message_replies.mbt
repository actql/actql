///|
pub(all) struct SlackMessageRepliesLimits {
  page : @list.DecodeLimits
  comparison : @admitted.Limits
}

///|
// Reply decoding retains the selected history row’s thread identity.
pub struct SlackMessageReplies {
  priv source_ts : String
  priv channel : String
  priv target_ts : String
  priv limits : SlackMessageRepliesLimits
  priv mut completed : Bool
  priv pages : Array[SlackMessageRepliesPage]
  priv seen_cursors : Map[String, Bool]
  priv seen_rows : Map[String, Array[@admitted.CheckedValue]]
  priv mut root_ts : String?
  priv mut source_seen : Bool
  priv mut parent_seen : Bool
}

///|
pub struct SlackMessageRepliesRequest {
  priv channel : String
  priv target_ts : String
  priv cursor : String?
  priv oldest : String?
}

///|
pub struct SlackMessageRepliesPage {
  priv request : SlackMessageRepliesRequest
  priv original : SlackMessagePage
  priv rows : Array[Array[@admitted.CheckedValue]]
}

///|
pub fn prepare_slack_message_replies(
  source_page : SlackMessagePage,
  source_index : Int32,
  limits : SlackMessageRepliesLimits,
) -> Result[SlackMessageReplies, SlackMessagePageIssue] {
  guard source_page.history_request is Some(source) &&
    source_index >= 0 &&
    source_index < source_page.rows.length() else {
    return Err(InvalidSelection("original history row"))
  }
  let row = source_page.rows[source_index]
  guard row[2].value is @admitted.Text(source_ts) else {
    return Err(InvalidCell("ts"))
  }
  let root_ts = match row[5].value {
    @admitted.Text(thread) => Some(thread)
    _ => None
  }
  let target_ts = match root_ts {
    Some(value) => value
    None => source_ts
  }
  Ok({
    source_ts,
    channel: source.channel,
    target_ts,
    limits,
    completed: false,
    pages: [],
    seen_cursors: Map([]),
    seen_rows: Map([]),
    root_ts,
    source_seen: false,
    parent_seen: false,
  })
}

///|
pub fn begin_slack_message_replies(
  replies : SlackMessageReplies,
) -> SlackMessageRepliesRequest {
  {
    channel: replies.channel,
    target_ts: replies.target_ts,
    cursor: None,
    oldest: None,
  }
}

///|
pub fn slack_message_replies_request_channel(
  request : SlackMessageRepliesRequest,
) -> String {
  request.channel
}

///|
pub fn slack_message_replies_request_ts(
  request : SlackMessageRepliesRequest,
) -> String {
  request.target_ts
}

///|
pub fn slack_message_replies_request_cursor(
  request : SlackMessageRepliesRequest,
) -> String? {
  request.cursor
}

///|
pub fn slack_message_replies_request_oldest(
  request : SlackMessageRepliesRequest,
) -> String? {
  request.oldest
}

///|
fn replies_row_equal(
  replies : SlackMessageReplies,
  left : Array[@admitted.CheckedValue],
  right : Array[@admitted.CheckedValue],
) -> Result[Bool, SlackMessagePageIssue] {
  if left.length() != right.length() {
    return Ok(false)
  }
  for index in 0..<left.length() {
    let equality = match
      @admitted.start_complete_equality(
        left[index],
        right[index],
        replies.limits.comparison,
      ) {
      Ok(value) => value
      Err(_) => return Err(BudgetExceeded)
    }
    while true {
      match @admitted.advance_complete_equality(equality, 1) {
        EqualityContinue(work=_) => ()
        EqualityComplete(equal~, work=_) => {
          if !equal {
            return Ok(false)
          }
          break
        }
        EqualityFailed(_, work=_) => return Err(BudgetExceeded)
      }
    }
  }
  Ok(true)
}

///|
pub fn admit_slack_message_replies_page(
  replies : SlackMessageReplies,
  request : SlackMessageRepliesRequest,
  bytes : Bytes,
) -> Result[SlackMessageRepliesPage, SlackMessagePageIssue] {
  let original = match
    project_slack_message_page(bytes, replies.channel, replies.limits.page) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let rows = []
  for row in original.rows {
    guard row[0].value is @admitted.Text(id) &&
      row[2].value is @admitted.Text(ts) else {
      return Err(InvalidCell("ts"))
    }
    if replies.root_ts is None {
      replies.root_ts = match row[5].value {
        @admitted.Text(root) => Some(root)
        _ => Some(ts)
      }
    }
    let root = replies.root_ts.unwrap()
    if ts == root {
      match row[5].value {
        @admitted.Text(thread) =>
          if thread != root {
            return Err(InconsistentThread)
          }
        @admitted.Null => ()
        _ => return Err(InconsistentThread)
      }
      replies.parent_seen = true
    } else {
      guard row[5].value is @admitted.Text(thread) && thread == root else {
        return Err(InconsistentThread)
      }
    }
    if ts == replies.source_ts {
      replies.source_seen = true
    }
    match replies.seen_rows.get(id) {
      Some(previous) =>
        match replies_row_equal(replies, previous, row) {
          Ok(true) => ()
          Ok(false) => return Err(InconsistentThread)
          Err(issue) => return Err(issue)
        }
      None => {
        replies.seen_rows[id] = row
        rows.push(row)
      }
    }
  }
  let page = { request, original, rows, }
  replies.pages.push(page)
  Ok(page)
}

///|
pub fn next_slack_message_replies_request(
  replies : SlackMessageReplies,
  page : SlackMessageRepliesPage,
) -> Result[SlackMessageRepliesRequest?, SlackMessagePageIssue] {
  if page.original.history_limited {
    return Err(HistoryUnavailable)
  }
  if page.original.next_cursor is None && !page.original.has_more {
    if !replies.parent_seen || !replies.source_seen {
      return Err(InconsistentThread)
    }
    replies.completed = true
    return Ok(None)
  }
  let previous = page.request
  let cursor = page.original.next_cursor
  let oldest = match cursor {
    Some(value) => {
      if replies.seen_cursors.contains(value) {
        return Err(InvalidPagination)
      }
      replies.seen_cursors[value] = true
      previous.oldest
    }
    None => {
      // Replies are ascending. Advance the documented exclusive lower bound,
      // preserving the exact token rather than ordering mixed-fraction text.
      if page.rows.is_empty() {
        return Err(InvalidPagination)
      }
      let mut preceding = previous.oldest
      for row in page.rows {
        guard row[2].value is @admitted.Text(ts) &&
          message_epoch_timestamp(ts) is Some(instant) else {
          return Err(InvalidPagination)
        }
        if preceding is Some(before) {
          guard message_epoch_timestamp(before) is Some(before_instant) &&
            @admitted.compare_timestamp_text(instant, before_instant) == Some(1) else {
            return Err(InvalidPagination)
          }
        }
        preceding = Some(ts)
      }
      preceding
    }
  }
  Ok(
    Some({
      channel: replies.channel,
      target_ts: replies.target_ts,
      cursor,
      oldest,
    }),
  )
}

///|
pub fn slack_message_replies_page_row_count(
  page : SlackMessageRepliesPage,
) -> Int32 {
  page.rows.length()
}

///|
pub fn slack_message_replies_page_has_next(
  page : SlackMessageRepliesPage,
) -> Bool {
  page.original.next_cursor is Some(_) || page.original.has_more
}

///|
pub fn slack_message_replies_page_response_sha256(
  page : SlackMessageRepliesPage,
) -> String {
  page.original.response_sha256
}

///|
pub fn slack_message_replies_retained_page_count(
  replies : SlackMessageReplies,
) -> Int32 {
  replies.pages.length()
}
