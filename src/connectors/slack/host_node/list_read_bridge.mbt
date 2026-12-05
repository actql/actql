///|
priv enum SlackListKind {
  Users
  Channels
  MessageChannels
}

///|
priv enum SlackListRefusal {
  Sequence(@read_sequence.Refusal)
  ChannelPage(@catalog.SlackChannelListIssue)
}

///|
pub struct SlackListRead {
  priv kind : SlackListKind
  priv sequence : @read_sequence.ReadSequence
  priv ids : Map[String, Bool]
  priv max_page_size : Int32
  priv mut next_size : Int32
}

///|
fn slack_list_refusal_code(
  kind : SlackListKind,
  refusal : SlackListRefusal,
) -> String {
  match (kind, refusal) {
    (Users, Sequence(RequestLimit)) => "SlackUserListPageLimit"
    (_, Sequence(RequestLimit)) => "SlackChannelListPageLimit"
    (Users, Sequence(RowLimit)) => "SlackUserListRowLimit"
    (_, Sequence(RowLimit)) => "SlackChannelListRowLimit"
    (Users, Sequence(RepeatedCursor)) => "SlackUserListRepeatedCursor"
    (_, Sequence(RepeatedCursor)) => "SlackChannelListRepeatedCursor"
    (_, ChannelPage(MissingScope)) => "SlackConversationListMissingScope"
    (_, ChannelPage(_)) => "MoonBitHostFailure"
  }
}

///|
fn slack_channel_page_failure(
  issue : @catalog.SlackChannelListIssue,
) -> (String, @catalog.SlackChannelListIssue) {
  (slack_list_refusal_code(Channels, ChannelPage(issue)), issue)
}

///|
fn slack_start_list_read(
  kind : SlackListKind,
  max_pages : Int32,
  max_rows : Int32,
  page_size : Int32,
) -> SlackListRead {
  // The installed profile reserves one workspace identity call before listing.
  let sequence = @read_sequence.start({
    max_requests: max_pages + 1,
    max_rows: max_rows.to_int64(),
  })
  {
    kind,
    sequence,
    ids: {},
    max_page_size: page_size,
    next_size: @cmp.minimum(max_rows, page_size),
  }
}

///|
#export_name("slackStartUserListRead")
pub fn slack_start_user_list_read(
  max_pages : Int32,
  max_rows : Int32,
  page_size : Int32,
) -> SlackListRead {
  slack_start_list_read(Users, max_pages, max_rows, page_size)
}

///|
#export_name("slackStartChannelListRead")
pub fn slack_start_channel_list_read(
  max_pages : Int32,
  max_rows : Int32,
  page_size : Int32,
) -> SlackListRead {
  slack_start_list_read(Channels, max_pages, max_rows, page_size)
}

///|
#export_name("slackStartMessageChannelListRead")
pub fn slack_start_message_channel_list_read(
  max_pages : Int32,
  max_rows : Int32,
  page_size : Int32,
) -> SlackListRead {
  slack_start_list_read(MessageChannels, max_pages, max_rows, page_size)
}

///|
#export_name("slackSpendListRequest")
pub fn slack_spend_list_request(read : SlackListRead) -> Result[Unit, String] {
  read.sequence
  .spend_requests()
  .map(_ => ())
  .map_err(reason => slack_list_refusal_code(read.kind, Sequence(reason)))
}

///|
#export_name("slackListRequestSize")
pub fn slack_list_request_size(read : SlackListRead) -> Result[Int32, String] {
  if read.next_size == 0 {
    Err(slack_list_refusal_code(read.kind, Sequence(RowLimit)))
  } else {
    Ok(read.next_size)
  }
}

///|
#export_name("slackPlanFirstListRequest")
pub fn slack_plan_first_list_request(
  read : SlackListRead,
) -> Result[Int32, String] {
  match slack_list_request_size(read) {
    Ok(size) => slack_spend_list_request(read).map(_ => size)
    Err(code) => Err(code)
  }
}

///|
fn slack_accept_list_page(
  read : SlackListRead,
  rows : Int32,
  next_cursor : String?,
  ids : Array[String],
) -> Result[String?, String] {
  let step = read.sequence.accept_page(rows~, next_cursor~)
  if step is Refused(RowLimit) {
    return Err(slack_list_refusal_code(read.kind, Sequence(RowLimit)))
  }
  // Duplicate IDs precede cursor and request refusals in Slack's public errors.
  for id in ids {
    if read.ids.contains(id) {
      return Err(
        match read.kind {
          Users => "SlackUserListDuplicateUser"
          Channels | MessageChannels => "SlackChannelListDuplicateChannel"
        },
      )
    }
    read.ids[id] = true
  }
  match step {
    Finished => Ok(None)
    Refused(reason) => Err(slack_list_refusal_code(read.kind, Sequence(reason)))
    Continue(cursor~, remaining_rows~) =>
      // A continuing page is delivered only if the next list request fits.
      slack_spend_list_request(read).map(_ => {
        read.next_size = @cmp.minimum(
          remaining_rows,
          read.max_page_size.to_int64(),
        ).to_int()
        Some(cursor)
      })
  }
}

///|
#export_name("slackAcceptUserListPage")
pub fn slack_accept_user_list_page(
  read : SlackListRead,
  page : @catalog.SlackUserListPage,
) -> Result[String?, String] {
  slack_accept_list_page(
    read,
    @catalog.slack_user_list_row_count(page),
    page.next_cursor,
    @catalog.slack_user_list_ids(page),
  )
}

///|
#export_name("slackAcceptChannelListPage")
pub fn slack_accept_channel_list_page(
  read : SlackListRead,
  page : @catalog.SlackChannelListPage,
) -> Result[String?, String] {
  slack_accept_list_page(
    read,
    @catalog.slack_channel_list_row_count(page),
    page.next_cursor,
    @catalog.slack_channel_list_ids(page),
  )
}

///|
#export_name("slackAcceptMessageChannelListPage")
pub fn slack_accept_message_channel_list_page(
  read : SlackListRead,
  page : @catalog.SlackChannelListPage,
) -> Result[(String?, FixedArray[String]), String] {
  let ids = @catalog.slack_channel_list_ids(page)
  slack_accept_list_page(read, ids.length(), page.next_cursor, ids).map(next_cursor => {
    (next_cursor, FixedArray::from_array(ids))
  })
}
