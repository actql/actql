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
  priv definition : SlackListDefinition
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
      cursor_at: ["response_metadata", "next_cursor"],
      columns: users_columns(),
      unique_key: Some("id"),
      errors: Map([]),
      // The email field additionally needs users:read.email when returned.
      scopes: ["users:read", "users:read.email"],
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
          ("types", Text("public_channel,private_channel")),
          ("exclude_archived", Text("false")),
        ],
        size_arg: "limit",
        cursor_arg: "cursor",
      },
      rows_at: ["channels"],
      cursor_at: ["response_metadata", "next_cursor"],
      columns: channel_columns(),
      unique_key: Some("id"),
      errors: { "missing_scope": "SlackConversationListMissingScope" },
      scopes: ["channels:read", "groups:read"],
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
fn conversations_definition() -> SlackListDefinition {
  let channels = channels_definition()
  {
    ..channels,
    spec: {
      ..channels.spec,
      resource: "conversations",
      request: {
        ..channels.spec.request,
        fixed: [
          ("types", Text("public_channel,private_channel,mpim,im")),
          ("exclude_archived", Text("false")),
        ],
      },
      columns: conversation_columns(),
      scopes: ["channels:read", "groups:read", "im:read", "mpim:read"],
      check_row: Some(check_direct_flags),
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
// History uses the four conversation kinds and retains the original
// channel row. Its existing admission checks the eight shared columns.
let history_channels : SlackListDefinition = {
  let conversations = conversations_definition()
  {
    ..conversations,
    spec: {
      ..conversations.spec,
      resource: "messages",
      columns: channel_columns(),
    },
  }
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
// response carrying an error is malformed. Scopes are declaration metadata.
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
  guard limits.max_rows > 0 &&
    limits.max_cursor_bytes > 0 &&
    limits.max_value_nodes > 0 &&
    limits.max_value_text_bytes > 0 else {
    return Err(InvalidLimits)
  }
  @list.admit_response(
    bytes,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).bind(input => {
    slack_response_envelope(input.root)
    .map_err(issue => {
      match issue {
        ProviderError(code) if !definition.spec.errors.contains(code) =>
          @list.InvalidResponse
        _ => issue
      }
    })
    .bind(_ => {
      @list.read_page(definition.spec, (), input, limits).map(data => {
        data,
        definition,
      })
    })
  })
}

///|
fn channel_list_key(page : SlackListPage, index : Int32) -> String? {
  guard index >= 0 &&
    page.definition.spec.request.operation == channel_list_operation else {
    return None
  }
  @list.page_keys(page.data).get(index)
}

///|
pub fn slack_list_page_matches_definition(
  page : SlackListPage,
  definition : SlackListDefinition,
) -> Bool {
  physical_equal(page.definition, definition)
}
