///|
pub let gmail_source_profile_version : String = "actql-installed-gmail-source/0.1"

///|
priv enum GmailReadProfile {
  Labels(@catalog.GmailLabelListLimits)
  Threads(@catalog.GmailThreadListLimits, @catalog.GmailThreadLimits, Int32)
}

///|
priv struct GmailSourceProfile {
  connector_id : String
  mailbox : String
  read : GmailReadProfile
  wire : GmailSourceProjectionLimits
  max_rows : Int32
  max_requests : Int32
  total_response_bytes : Int64
  max_declaration_bytes : Int32
  max_declaration_nodes : Int32
}

///|
fn read_gmail_source_profile(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[GmailSourceProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @decode.nonempty_text_field
  guard profile.fields(["connectorId", "mailbox", "resource", "queryAliases"])
    is Ok(fields) &&
    text(fields, "connectorId") is Some(connector_id) &&
    text(fields, "mailbox") is Some(mailbox) &&
    mailbox.contains("@") &&
    !mailbox
    .iter()
    .any(character => character.is_whitespace() || character == '\u{FEFF}') else {
    return Err(Profile)
  }
  let threads = match @decode.field(fields, "resource") {
    Missing => false
    Present(value) =>
      match @decode.text(value) {
        Ok("threads") => true
        Ok("labels") => false
        _ => return Err(Profile)
      }
    ExplicitNull => return Err(Profile)
  }
  let base = [
    "maxMailboxBytes", "maxTargetBytes", "maxRowsWireBytes", "maxRowsWireNodes",
    "maxRowsWireDepth",
  ]
  let extras = if threads {
    [
      "maxIdBytes", "maxTokenBytes", "maxMessages", "maxLabels", "maxHeaders", "maxHeaderUnits",
      "maxCommentDepth",
    ]
  } else {
    []
  }
  guard profile.dimensions is Some(size) &&
    profile.limits(base + extras) is Ok(limits) else {
    return Err(Limits)
  }
  let positive = name => @local.installed_http_source_positive_int(limits, name)
  let count = name => {
    @decode.required(limits, name)
    .bind(@decode.int32)
    .to_option()
    .filter(value => value >= 0)
  }
  guard positive("maxMailboxBytes") is Some(max_mailbox) &&
    @utf8.encode(mailbox).length() <= max_mailbox &&
    positive("maxTargetBytes") is Some(target_bytes) &&
    positive("maxRowsWireBytes") is Some(wire_bytes) &&
    positive("maxRowsWireNodes") is Some(wire_nodes) &&
    positive("maxRowsWireDepth") is Some(wire_depth) else {
    return Err(Limits)
  }
  let read = if threads {
    guard size.page_size <= 500 &&
      positive("maxIdBytes") is Some(max_id_bytes) &&
      positive("maxTokenBytes") is Some(max_token_bytes) &&
      count("maxMessages") is Some(max_messages) &&
      count("maxLabels") is Some(max_labels) &&
      count("maxHeaders") is Some(max_headers) &&
      count("maxHeaderUnits") is Some(max_header_units) &&
      count("maxCommentDepth") is Some(max_comment_depth) else {
      return Err(Limits)
    }
    Threads(
      {
        max_bytes: size.response_bytes,
        max_nodes: size.response_nodes,
        max_depth: size.response_depth,
        max_rows: size.page_size,
        max_id_bytes,
        max_token_bytes,
      },
      {
        max_bytes: size.response_bytes,
        max_nodes: size.response_nodes,
        max_depth: size.response_depth,
        max_messages,
        max_labels,
        max_headers,
        max_header_units,
        max_comment_depth,
        max_value_nodes: size.value_nodes,
        max_value_text_bytes: size.value_text_bytes,
      },
      size.page_size,
    )
  } else {
    Labels({
      max_bytes: size.response_bytes,
      max_nodes: size.response_nodes,
      max_depth: size.response_depth,
      max_rows: Int32::min(size.rows, size.page_size),
      max_value_nodes: size.value_nodes,
      max_value_text_bytes: size.value_text_bytes,
    })
  }
  Ok({
    connector_id,
    mailbox,
    read,
    wire: { target_bytes, wire_bytes, wire_nodes, wire_depth, },
    max_rows: size.rows,
    max_requests: size.requests,
    total_response_bytes: size.total_response_bytes,
    max_declaration_bytes: size.declaration_bytes,
    max_declaration_nodes: size.declaration_nodes,
  })
}
