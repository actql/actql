///|
// A bounded Catalog protocol original. Its construction, request parameters
// and terminal state do not issue an Account use, physical observation,
// complete Source capture, custody acknowledgement or Resource capacity.
pub struct SlackMessageHistory {
  priv channel : String
  priv limits : @list.DecodeLimits
  priv fields : Array[(String, @contract.Contract)]
  priv pages : Array[SlackMessagePage]
  priv mut completed : Bool
  priv seen_cursors : Map[String, Bool]
  priv seen_ids : Map[String, Bool]
}

///|
// Provider pagination parameters for the current conversation.
pub struct SlackMessageHistoryRequest {
  priv channel : String
  priv cursor : String?
  priv latest : String?
}

///|
pub fn prepare_slack_message_history(
  channel : String,
  limits : @list.DecodeLimits,
  field_contract~ : (String) -> @contract.Contract? = _ => None,
) -> Result[SlackMessageHistory, SlackMessagePageIssue] {
  if channel.is_empty() ||
    @scalar.admit_utf8_length(channel, limits.max_value_text_bytes) is Err(_) {
    return Err(InvalidCell("channel"))
  }
  Ok({
    channel,
    limits,
    fields: slack_message_column_names().map(name => {
      let contract = match field_contract(name) {
        Some(original) => original
        None => message_field_contract(name)
      }
      (name, contract)
    }),
    pages: [],
    completed: false,
    seen_cursors: Map([]),
    seen_ids: Map([]),
  })
}

///|
pub fn begin_slack_message_history(
  history : SlackMessageHistory,
) -> SlackMessageHistoryRequest {
  { channel: history.channel, cursor: None, latest: None, }
}

///|
pub fn slack_message_history_request_channel(
  request : SlackMessageHistoryRequest,
) -> String {
  request.channel
}

///|
pub fn slack_message_history_request_cursor(
  request : SlackMessageHistoryRequest,
) -> String? {
  request.cursor
}

///|
pub fn slack_message_history_request_latest(
  request : SlackMessageHistoryRequest,
) -> String? {
  request.latest
}

///|
pub fn admit_slack_message_history_page(
  history : SlackMessageHistory,
  request : SlackMessageHistoryRequest,
  bytes : Bytes,
) -> Result[SlackMessagePage, SlackMessagePageIssue] {
  let page = match
    project_message_page(
      bytes,
      history.channel,
      history.limits,
      Some(request),
      history.fields,
    ) {
    Ok(page) => page
    Err(issue) => return Err(issue)
  }
  // Time pagination may only tighten the upper bound. Compare exact instants.
  let latest_instant = match request.latest {
    Some(token) => message_epoch_timestamp(token)
    None => None
  }
  for row in page.rows {
    guard row[10].value is @admitted.Timestamp(instant) else {
      return Err(InvalidPagination)
    }
    if latest_instant is Some(upper) &&
      @admitted.compare_timestamp_text(instant, upper) != Some(-1) {
      return Err(InvalidPagination)
    }
  }
  for id in slack_message_page_ids(page) {
    if history.seen_ids.contains(id) {
      return Err(DuplicateMessage)
    }
    history.seen_ids[id] = true
  }
  history.pages.push(page)
  Ok(page)
}

///|
fn message_page_last_timestamp(page : SlackMessagePage) -> String? {
  if page.rows.is_empty() {
    return None
  }
  match page.rows[page.rows.length() - 1][2].value {
    @admitted.Text(text) => Some(text)
    _ => None
  }
}

///|
pub fn next_slack_message_history_request(
  history : SlackMessageHistory,
  page : SlackMessagePage,
) -> Result[SlackMessageHistoryRequest?, SlackMessagePageIssue] {
  // A retention-limited observation is valid DATA but cannot silently establish
  // complete history. The caller still owns its raw response and actual charge.
  if page.history_limited {
    return Err(HistoryUnavailable)
  }
  guard page.history_request is Some(previous) else {
    return Err(InvalidPagination)
  }
  if page.next_cursor is None && !page.has_more {
    history.completed = true
    return Ok(None)
  }
  let cursor = page.next_cursor
  let latest = match cursor {
    Some(cursor) => {
      if history.seen_cursors.contains(cursor) {
        return Err(InvalidPagination)
      }
      history.seen_cursors[cursor] = true
      previous.latest
    }
    None => {
      // Time pagination excludes the exact last token on the next request.
      // Prove strict instant progress; variable-fraction String order is wrong.
      guard message_page_last_timestamp(page) is Some(last) &&
        message_epoch_timestamp(last) is Some(last_instant) else {
        return Err(InvalidPagination)
      }
      let mut preceding = previous.latest
      for row in page.rows {
        guard row[2].value is @admitted.Text(ts) &&
          message_epoch_timestamp(ts) is Some(instant) else {
          return Err(InvalidPagination)
        }
        if preceding is Some(before) {
          guard message_epoch_timestamp(before) is Some(before_instant) &&
            @admitted.compare_timestamp_text(instant, before_instant) ==
            Some(-1) else {
            return Err(InvalidPagination)
          }
        }
        preceding = Some(ts)
      }
      if previous.latest is Some(before) {
        guard message_epoch_timestamp(before) is Some(before_instant) &&
          @admitted.compare_timestamp_text(last_instant, before_instant) ==
          Some(-1) else {
          return Err(InvalidPagination)
        }
      }
      Some(last)
    }
  }
  Ok(Some({ channel: history.channel, cursor, latest, }))
}
