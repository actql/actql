///|
pub struct SlackListDefinition {
  spec : @list.ListSpec[Unit]
  resource_kind : String
  target_version : String
  error_prefix : String
  duplicate_error : String
}

///|
pub struct SlackListPage {
  data : @list.Page
  priv operation : String
}

///|
fn column(
  name : String,
  primitive : @contract.Primitive,
  path : Array[String],
  nullable~ : Bool = true,
) -> @list.Column {
  {
    name,
    contract: @contract.primitive(primitive, nullable~),
    source: At(path),
    text_limit: None,
  }
}

///|
fn users_definition() -> SlackListDefinition {
  {
    spec: {
      resource: "users",
      request: {
        path: "/api/users.list",
        operation: "slack:users:list",
        fixed: [],
        size_arg: "limit",
        cursor_arg: "cursor",
      },
      rows_at: ["members"],
      cursor: TokenAt(["response_metadata", "next_cursor"]),
      columns: users_columns(),
      unique_key: Some("id"),
      errors: Map([]),
      check_page: None,
      check_row: None,
    },
    resource_kind: "slack_users",
    target_version: "actql-installed-slack-users-target/0.1",
    error_prefix: "SlackUserList",
    duplicate_error: "SlackUserListDuplicateUser",
  }
}

///|
let channel_list_operation : String = "slack:channels:list"

///|
fn channels_definition() -> SlackListDefinition {
  {
    spec: {
      resource: "channels",
      request: {
        path: "/api/conversations.list",
        operation: channel_list_operation,
        fixed: [
          ("types", "public_channel,private_channel"),
          ("exclude_archived", "false"),
        ],
        size_arg: "limit",
        cursor_arg: "cursor",
      },
      rows_at: ["channels"],
      cursor: TokenAt(["response_metadata", "next_cursor"]),
      columns: channel_columns(),
      unique_key: Some("id"),
      errors: { "missing_scope": "SlackConversationListMissingScope" },
      check_page: None,
      check_row: Some(public_or_private),
    },
    resource_kind: "slack_channels",
    target_version: "actql-installed-slack-channels-target/0.1",
    error_prefix: "SlackChannelList",
    duplicate_error: "SlackChannelListDuplicateChannel",
  }
}

///|
// History enumerates all four conversation kinds and retains the original
// channel row. Its admission checks the eight shared columns.
let history_channels : SlackListDefinition = {
  let channels = channels_definition()
  {
    ..channels,
    spec: {
      ..channels.spec,
      resource: "messages",
      request: {
        ..channels.spec.request,
        fixed: [
          ("types", "public_channel,private_channel,mpim,im"),
          ("exclude_archived", "false"),
        ],
      },
      check_row: Some(check_direct_flags),
    },
  }
}

///|
fn conversations_definition() -> SlackListDefinition {
  {
    ..history_channels,
    spec: {
      ..history_channels.spec,
      resource: "conversations",
      columns: conversation_columns(),
    },
    resource_kind: "slack_conversations",
    target_version: "actql-installed-slack-conversations-target/0.1",
  }
}

///|
let slack_lists : Array[SlackListDefinition] = [
  users_definition(),
  channels_definition(),
  conversations_definition(),
]

///|
pub fn slack_list_definitions() -> ArrayView[SlackListDefinition] {
  slack_lists[:]
}

///|
pub fn slack_list_definition(
  resource : String,
) -> Result[SlackListDefinition, @list.ListIssue] {
  if resource == "messages" {
    return Ok(history_channels)
  }
  for definition in slack_lists {
    if definition.spec.resource == resource {
      return Ok(definition)
    }
  }
  Err(InvalidSelection("resource"))
}

///|
// Interpret the Slack envelope once, including for auth.test. An ok:true
// response carrying an error is malformed.
fn slack_response_envelope(
  root : @decode.ObjectView,
) -> Result[Unit, @list.ListIssue] {
  guard @decode.lookup(root, "ok") is Some(ok) else {
    return Err(InvalidResponse)
  }
  let error = @decode.lookup(root, "error")
  match @decode.boolean(ok) {
    Ok(true) if error is None => Ok(())
    Ok(false) if error is Some(error) && @decode.text(error) is Ok(code) =>
      Err(ProviderError(code))
    _ => Err(InvalidResponse)
  }
}

///|
pub fn project_slack_list(
  definition : SlackListDefinition,
  bytes : Bytes,
  limits : @list.DecodeLimits,
) -> Result[SlackListPage, @list.ListIssue] {
  @list.admit_response(
    bytes,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).bind(input => {
    slack_response_envelope(input.root).bind(_ => {
      @list.read_page(definition.spec, (), input, limits).map(data => {
        data,
        operation: definition.spec.request.operation,
      })
    })
  })
}

///|
fn channel_list_key(page : SlackListPage, index : Int32) -> String? {
  guard index >= 0 && page.operation == channel_list_operation else {
    return None
  }
  @list.page_keys(page.data).get(index)
}
