///|
priv struct SlackConversationSelection {
  page : @catalog.SlackListPage
  index : Int32
  key : String
}

///|
priv struct SlackConversationRead {
  history : @catalog.SlackMessageHistory
  originals : Array[@catalog.SlackMessagePage]
  replies : Array[@catalog.SlackMessageReplies]
  mut page : Int32
  mut row : Int32
}

///|
priv enum SlackMessagesPhase {
  InitialIdentity
  Listing
  ChannelIdentity(Bool)
  History(SlackConversationRead, @catalog.SlackMessageHistoryRequest)
  Replies(
    SlackConversationRead,
    @catalog.SlackMessageReplies,
    @catalog.SlackMessageRepliesRequest,
  )
  Finished
}

///|
priv struct SlackMessagesCodec {
  read : @local.InstalledProjectedHttpRead
  identity : @local.InstalledHttpIdentityList
  conversations : @catalog.SlackListDefinition
  limits : @catalog.SlackMessageRepliesLimits
  channels : Array[SlackConversationSelection]
  channel_keys : Set[String]
  mut next_channel : Int32
  mut phase : SlackMessagesPhase
}

///|
fn slack_message_page_issue(
  issue : @catalog.SlackMessagePageIssue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    BudgetExceeded => ResponseCapacity
    DuplicateMessage => DuplicateIdentity
    _ => InvalidResponse
  }
}

///|
fn slack_messages_codec(
  read : @local.InstalledProjectedHttpRead,
  workspace : String,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let identity = slack_workspace_list("conversations", workspace)
  let conversations = @catalog.slack_list_definition("messages")
  guard (identity, conversations) is (Ok(identity), Ok(conversations)) else {
    return Err(InvalidResponse)
  }
  let limits = read.decode_limits()
  let state : SlackMessagesCodec = {
    read,
    identity,
    conversations,
    limits: {
      page: {
        max_bytes: limits.max_bytes,
        max_nodes: limits.max_nodes,
        max_depth: limits.max_depth,
        max_rows: limits.max_rows,
        max_cursor_bytes: limits.max_cursor_bytes,
        max_value_nodes: limits.max_value_nodes,
        max_value_text_bytes: limits.max_value_text_bytes,
      },
      comparison: {
        max_nodes: limits.max_nodes,
        max_depth: limits.max_depth,
        max_text_bytes: limits.max_value_text_bytes,
      },
      max_pages: read.bounds.max_requests,
      max_total_rows: read.bounds.max_rows,
      max_total_bytes: read.total_response_bytes(),
      max_work: limits.max_nodes,
    },
    channels: [],
    channel_keys: Set([]),
    next_channel: 0,
    phase: InitialIdentity,
  }
  Ok({
    request: (cursor, remaining) => {
      match state.phase {
        InitialIdentity | ChannelIdentity(false) =>
          Ok(Some(state.identity.request))
        Listing =>
          read
          .list_request(state.conversations.spec.request, cursor, remaining)
          .map(request => Some(request))
        Finished => Ok(None)
        _ => Err(InvalidResponse)
      }
    },
    retire: Some(() => {
      state.phase = Finished
      state.channels.clear()
      state.channel_keys.clear()
      true
    }),
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, _) => state.accept(reply),
  })
}

///|
fn SlackMessagesCodec::accept(
  self : Self,
  reply : @local.InstalledHttpSourceAcceptedReply,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  match self.phase {
    InitialIdentity =>
      self.read
      .check_identity(reply, self.identity)
      .map(_ => {
        self.phase = Listing
        @local.installed_http_source_consumed(Observation)
      })
    Listing => self.accept_conversations(reply)
    ChannelIdentity(in_child) =>
      self.read
      .check_identity(reply, self.identity)
      .bind(_ => self.begin_conversation(in_child))
      .map(@local.installed_http_source_consumed)
    History(conversation, original) =>
      self.accept_history(conversation, original, reply.body())
    Replies(conversation, replies, original) =>
      self.accept_replies(conversation, replies, original, reply.body())
    Finished => Err(InvalidResponse)
  }
}

///|
fn SlackMessagesCodec::accept_conversations(
  self : Self,
  reply : @local.InstalledHttpSourceAcceptedReply,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  let decoded = @catalog.project_slack_list(
    self.conversations,
    reply.body(),
    self.read.decode_limits(),
  )
  guard decoded is Ok(page) else { return Err(InvalidResponse) }
  let keys = @list.page_keys(page.data)
  for index, key in keys {
    guard !self.channel_keys.contains(key) else {
      return Err(DuplicateIdentity)
    }
    self.channel_keys.insert(key)
    self.channels.push({ page, index, key, })
  }
  let projection = match page.data.next_cursor {
    Some(cursor) =>
      @local.InstalledHttpSourceProjection::Followups([], Cursor(cursor))
    None if self.channels.is_empty() => {
      self.phase = Finished
      return self.read
        .checked_rows(@catalog.slack_message_column_names(), [], [])
        .map(projection => { projection, observed_rows: keys.length(), })
    }
    None => {
      self.phase = ChannelIdentity(true)
      Followups(
        [{ request: self.identity.request, key: self.channels[0].key, }],
        More,
      )
    }
  }
  Ok({ projection, observed_rows: keys.length(), })
}

///|
fn SlackMessagesCodec::begin_conversation(
  self : Self,
  in_child : Bool,
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  guard self.channels.get(self.next_channel) is Some(selection) else {
    return Err(InvalidResponse)
  }
  let plan = @catalog.prepare_slack_message_history_from_channel(
    selection.page,
    selection.index,
    self.limits.page,
    self.limits.max_pages,
  ).bind(history => {
    @catalog.begin_slack_message_history(history).bind(original => {
      slack_history_followup_request(
        history,
        original,
        self.read.bounds.page_size,
        self.read.target_bytes(),
      ).map(request => (history, original, request))
    })
  })
  plan
  .map_err(slack_message_page_issue)
  .map(start => {
    let (history, original, request) = start
    self.phase = History(
      { history, originals: [], replies: [], page: 0, row: 0, },
      original,
    )
    if in_child {
      ContinueFollowup(Next(request))
    } else {
      Followups([{ request, key: selection.key, }], More)
    }
  })
}

///|
fn SlackMessagesCodec::accept_history(
  self : Self,
  conversation : SlackConversationRead,
  original : @catalog.SlackMessageHistoryRequest,
  body : Bytes,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  slack_accept_history_followup(
    conversation.history,
    original,
    body,
    self.read.bounds.page_size,
    self.read.target_bytes(),
  )
  .map_err(slack_message_page_issue)
  .bind(value => {
    let (page, next) = value
    conversation.originals.push(page)
    let observed_rows = @catalog.slack_message_page_row_count(page)
    if next is Some((original, projection)) {
      self.phase = History(conversation, original)
      Ok({ projection, observed_rows, })
    } else {
      self
      .next_replies(conversation)
      .map(projection => { projection, observed_rows, })
    }
  })
}

///|
fn SlackMessagesCodec::next_replies(
  self : Self,
  conversation : SlackConversationRead,
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  while conversation.originals.get(conversation.page) is Some(page) {
    let index = conversation.row
    if index >= @catalog.slack_message_page_row_count(page) {
      conversation.page += 1
      conversation.row = 0
      continue
    }
    conversation.row += 1
    if @catalog.slack_message_history_row_is_history_only(page, index) {
      continue
    }
    return @catalog.prepare_slack_message_replies(page, index, self.limits)
      .bind(replies => {
        @catalog.begin_slack_message_replies(replies).bind(original => {
          slack_replies_followup_request(
            replies,
            original,
            self.read.bounds.page_size,
            self.read.target_bytes(),
          ).map(request => {
            conversation.replies.push(replies)
            self.phase = Replies(conversation, replies, original)
            @local.InstalledHttpSourceProjection::ContinueFollowup(
              Next(request),
            )
          })
        })
      })
      .map_err(slack_message_page_issue)
  }
  let completed = @catalog.coalesce_slack_message_originals(
    conversation.history,
    conversation.replies,
    {
      max_rows: self.limits.max_total_rows,
      max_occurrences: self.limits.max_total_rows,
      max_work: self.limits.max_work,
      comparison: self.limits.comparison,
    },
  )
  completed
  .map_err(slack_message_page_issue)
  .bind(projection => {
    let (rows, keys) = @catalog.slack_message_projection_values(projection)
    self.read
    .checked_rows(@catalog.slack_message_column_names(), rows, keys)
    .map(projected => {
      self.next_channel += 1
      self.phase = if self.next_channel == self.channels.length() {
        Finished
      } else {
        ChannelIdentity(false)
      }
      projected
    })
  })
}

///|
fn SlackMessagesCodec::accept_replies(
  self : Self,
  conversation : SlackConversationRead,
  replies : @catalog.SlackMessageReplies,
  original : @catalog.SlackMessageRepliesRequest,
  body : Bytes,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  slack_accept_replies_followup(
    replies,
    original,
    body,
    self.read.bounds.page_size,
    self.read.target_bytes(),
  )
  .map_err(slack_message_page_issue)
  .bind(value => {
    let (page, next) = value
    let observed_rows = @catalog.slack_message_replies_page_row_count(page)
    if next is Some((original, projection)) {
      self.phase = Replies(conversation, replies, original)
      Ok({ projection, observed_rows, })
    } else {
      self
      .next_replies(conversation)
      .map(projection => { projection, observed_rows, })
    }
  })
}
