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
fn users_definition() -> SlackListDefinition {
  let (spec, resource_kind, target_version, error_prefix, duplicate_error) = slack_users_list()
  { spec, resource_kind, target_version, error_prefix, duplicate_error, }
}

///|
let slack_channels : SlackListDefinition = {
  let (spec, resource_kind, target_version, error_prefix, duplicate_error) = slack_channels_list(
    channel_member_count,
    channel_created_at,
    check_row=Some(public_or_private),
  )
  { spec, resource_kind, target_version, error_prefix, duplicate_error, }
}

///|
let slack_conversations : SlackListDefinition = {
  let (spec, resource_kind, target_version, error_prefix, duplicate_error) = slack_conversations_list(
    channel_member_count,
    channel_created_at,
    conversation_kind_value,
    conversation_user,
    check_row=Some(check_direct_flags),
  )
  { spec, resource_kind, target_version, error_prefix, duplicate_error, }
}

///|
// History enumerates all four conversation kinds and checks the shared
// channel columns before retaining the original channel row.
let history_channels : SlackListDefinition = {
  ..slack_channels,
  spec: {
    ..slack_channels.spec,
    resource: "messages",
    request: slack_conversations.spec.request,
    check_row: Some(check_direct_flags),
  },
}

///|
let slack_lists : Array[SlackListDefinition] = [
  users_definition(),
  slack_channels,
  slack_conversations,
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
  @http.rest_check_success_fields(root, "ok", "error").map_err(issue => {
    match issue {
      ProviderError(code) => ProviderError(code)
      _ => InvalidResponse
    }
  })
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
  guard index >= 0 && page.operation == slack_channels.spec.request.operation else {
    return None
  }
  @list.page_keys(page.data).get(index)
}
