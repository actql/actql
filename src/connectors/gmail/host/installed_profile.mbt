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
  site_path : String
  account : String
  read : GmailReadProfile
  wire : GmailSourceProjectionLimits
  max_rows : Int32
  max_pages : Int32
  total_response_bytes : Int32
  max_declaration_bytes : Int32
  max_declaration_nodes : Int32
  max_secret_bytes : Int32
  max_ca_bytes : Int32
}

///|
fn read_gmail_source_profile(
  profile : @decode.Cursor,
) -> Result[GmailSourceProfile, @local.InstalledHttpSourceInstallationIssue] {
  let text = @credential.installed_credential_site_text
  guard @decode.closed_object(profile, [
      "version", "connectorId", "mailbox", "siteProfilePath", "accountConfigurationWire",
      "limits", "resource", "queryAliases",
    ])
    is Ok(fields) &&
    text(fields, "version") == Some(gmail_source_profile_version) &&
    text(fields, "connectorId") is Some(connector_id) &&
    text(fields, "mailbox") is Some(mailbox) &&
    mailbox.contains("@") &&
    !mailbox
    .iter()
    .any(character => character.is_whitespace() || character == '\u{FEFF}') &&
    @local.installed_http_source_absolute_path(fields, "siteProfilePath")
    is Some(site_path) &&
    @decode.required(fields, "accountConfigurationWire").bind(@decode.text)
    is Ok(account) &&
    @decode.lookup(fields, "limits") is Some(limits) else {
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
    "maxResponseBytes", "maxNodes", "maxDepth", "maxMailboxBytes", "maxTargetBytes",
    "maxValueNodes", "maxValueTextBytes", "maxRowsWireBytes", "maxRowsWireNodes",
    "maxRowsWireDepth", "maxDeclarationBytes", "maxDeclarationNodes", "maxSecretBytes",
    "maxCaBytes",
  ]
  let extras = if threads {
    [
      "maxTotalResponseBytes", "pageSize", "maxPages", "maxThreads", "maxIdBytes",
      "maxTokenBytes", "maxMessages", "maxLabels", "maxHeaders", "maxHeaderUnits",
      "maxCommentDepth",
    ]
  } else {
    ["maxRows"]
  }
  guard @decode.closed_object(limits, base + extras) is Ok(limits) else {
    return Err(Limits)
  }
  let minimum_zero = [
    "maxMessages", "maxLabels", "maxHeaders", "maxHeaderUnits", "maxCommentDepth",
    "maxValueTextBytes",
  ]
  let mut values = []
  for key in base {
    guard @decode.required(limits, key).bind(@decode.int32) is Ok(value) &&
      (value > 0 || (value == 0 && threads && minimum_zero.contains(key))) else {
      return Err(Limits)
    }
    values.push(value)
  }
  guard values
    is [
      max_bytes,
      max_nodes,
      max_depth,
      max_mailbox,
      target_bytes,
      max_value_nodes,
      max_value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
      max_declaration_bytes,
      max_declaration_nodes,
      max_secret_bytes,
      max_ca_bytes,
    ] &&
    @utf8.encode(mailbox).length() <= max_mailbox else {
    return Err(Limits)
  }
  values = []
  for key in extras {
    guard @decode.required(limits, key).bind(@decode.int32) is Ok(value) &&
      (value > 0 || (value == 0 && minimum_zero.contains(key))) else {
      return Err(Limits)
    }
    values.push(value)
  }
  let (read, max_rows, max_pages, total_response_bytes) = match values {
    [max_rows] =>
      (
        Labels({
          max_bytes,
          max_nodes,
          max_depth,
          max_rows,
          max_value_nodes,
          max_value_text_bytes,
        }),
        max_rows,
        1,
        max_bytes,
      )
    [
      total,
      page_size,
      pages,
      rows,
      max_id_bytes,
      max_token_bytes,
      max_messages,
      max_labels,
      max_headers,
      max_header_units,
      max_comment_depth,
    ] if page_size <= 500 && pages <= 2147483647 - rows =>
      (
        Threads(
          {
            max_bytes,
            max_nodes,
            max_depth,
            max_rows: page_size,
            max_id_bytes,
            max_token_bytes,
          },
          {
            max_bytes,
            max_nodes,
            max_depth,
            max_messages,
            max_labels,
            max_headers,
            max_header_units,
            max_comment_depth,
            max_value_nodes,
            max_value_text_bytes,
          },
          page_size,
        ),
        rows,
        pages,
        total,
      )
    _ => return Err(Limits)
  }
  Ok({
    connector_id,
    mailbox,
    site_path,
    account,
    read,
    wire: { target_bytes, wire_bytes, wire_nodes, wire_depth, },
    max_rows,
    max_pages,
    total_response_bytes,
    max_declaration_bytes,
    max_declaration_nodes,
    max_secret_bytes,
    max_ca_bytes,
  })
}
