///|
fn gmail_read_codec(
  read : GmailReadProfile,
  path : String,
  wire : GmailSourceProjectionLimits,
  selection : @local.InstalledHttpSourceReadSelection,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  guard selection.columns() is Some(names) else { return Err(InvalidResponse) }
  let columns = match read {
    Labels(_) => @catalog.gmail_label_list_column_names()
    Threads(_) => @catalog.gmail_thread_column_names()
  }
  let unique : Set[String] = Set([])
  for name in names {
    if !columns.contains(name) || unique.contains(name) {
      return Err(InvalidResponse)
    }
    unique.insert(name)
  }
  match read {
    Labels(limits) => Ok(gmail_labels_codec(path, names, limits, wire))
    Threads(list, detail, page_size) =>
      Ok(
        GmailThreadRead::{
          collection: path,
          columns: names,
          page_size,
          list,
          detail,
          wire,
        }.codec(),
      )
  }
}

///|
priv struct GmailInstalledReadShape {
  resource : String
  resource_kind : String
  response_bytes : Int32
  response_nodes : Int32
  response_depth : Int32
  page_rows : Int32
  page_size : Int32
  cursor_bytes : Int32
  identity_bytes : Int32
  value_nodes : Int32
  value_text_bytes : Int32
}

///|
pub fn admit_gmail_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = match read_gmail_source_profile(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let read = profile.read
  let wire = profile.wire
  let metadata_responses = match read {
    Labels(_) => 0
    Threads(_) => profile.max_rows
  }
  let requests = profile.max_requests
  let columns = match read {
    Labels(_) => @catalog.gmail_label_list_column_names().length()
    Threads(_) => @catalog.gmail_thread_column_names().length()
  }
  let shape : GmailInstalledReadShape = match read {
    Labels(limits) =>
      {
        resource: "labels",
        resource_kind: "gmail_labels",
        response_bytes: limits.max_bytes,
        response_nodes: limits.max_nodes,
        response_depth: limits.max_depth,
        page_rows: limits.max_rows,
        page_size: limits.max_rows,
        cursor_bytes: 1,
        identity_bytes: limits.max_value_text_bytes,
        value_nodes: limits.max_value_nodes,
        value_text_bytes: limits.max_value_text_bytes,
      }
    Threads(list, detail, page_size) =>
      {
        resource: "threads",
        resource_kind: "gmail_threads",
        response_bytes: list.max_bytes,
        response_nodes: list.max_nodes,
        response_depth: list.max_depth,
        page_rows: 1,
        page_size,
        cursor_bytes: list.max_token_bytes,
        identity_bytes: list.max_id_bytes,
        value_nodes: detail.max_value_nodes,
        value_text_bytes: Int32::max(1, detail.max_value_text_bytes),
      }
  }
  let sizing : @local.InstalledHttpSourceReaderSizing = {
    limits: {
      response_bytes: shape.response_bytes,
      total_response_bytes: profile.total_response_bytes,
      response_nodes: shape.response_nodes,
      response_depth: shape.response_depth,
      page_rows: shape.page_rows,
      max_rows: profile.max_rows,
      quoted_responses: requests,
      page_size: shape.page_size,
      cursor_bytes: shape.cursor_bytes.to_int64(),
      identity_bytes: shape.identity_bytes,
      target_bytes: wire.target_bytes,
      value_nodes: shape.value_nodes,
      value_text_bytes: shape.value_text_bytes,
      wire_bytes: wire.wire_bytes,
      wire_nodes: wire.wire_nodes,
      wire_depth: wire.wire_depth,
    },
    columns,
    declaration_bytes: profile.max_declaration_bytes,
    declaration_nodes: profile.max_declaration_nodes,
    followups: match read {
      Labels(_) => None
      Threads(_) =>
        Some({
          max_children_per_page: Int32::min(shape.page_size, profile.max_rows),
          max_body_bytes: 0,
        })
    },
  }
  guard @local.installed_json_source_reader_policy(
      metadata_responses,
      adoption.origin.length(),
    )
    is Some(policy) &&
    policy.capacity(sizing) is Ok(capacity) &&
    @http.encode_async_query_component(profile.mailbox, wire.target_bytes)
    is Some(mailbox) else {
    return Err(Limits)
  }
  let { resource, resource_kind, response_depth: max_depth, .. } = shape
  let schema = match read {
    Labels(_) =>
      @catalog.gmail_label_list_schema_wire(
        profile.max_declaration_bytes,
        profile.max_declaration_nodes,
        max_depth,
      ).to_option()
    Threads(_) =>
      @catalog.gmail_thread_schema_wire(
        profile.max_declaration_bytes,
        profile.max_declaration_nodes,
        max_depth,
      ).to_option()
  }
  guard schema is Some(schema_wire) else { return Err(Profile) }
  let facts_wire = match read {
    Labels(_) => @catalog.gmail_label_list_facts_wire()
    Threads(_) => @catalog.gmail_thread_facts_wire()
  }
  guard @rows.generate_relation_row_declaration(
      profile.connector_id,
      "gmail",
      "gmail/0.1",
      [
        {
          resource,
          resource_kind,
          schema_wire,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
          request_schema_wire: None,
          facts_wire: Some(facts_wire),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: profile.max_declaration_bytes,
        max_nodes: profile.max_declaration_nodes,
        max_depth,
        max_views: 1,
        max_fields: columns,
      },
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let path = "/gmail/v1/users/\{mailbox}/\{resource}"
  let operations : FixedArray[@local.InstalledHttpSourceOperation] = match
    read {
    Labels(_) =>
      [
        {
          name: label_list_operation,
          route: FixedPath(path, ExactPath),
          verb: Get,
          metadata: false,
          request_headers: [("accept", "application/json")],
          response_headers: [],
        },
      ]
    Threads(_) =>
      [
        {
          name: thread_list_operation,
          route: FixedPath(path, ExactPath),
          verb: Get,
          metadata: false,
          request_headers: [("accept", "application/json")],
          response_headers: [],
        },
        {
          name: thread_read_operation,
          route: FixedPath(path, ChildPath),
          verb: Get,
          metadata: false,
          request_headers: [("accept", "application/json")],
          response_headers: [],
        },
      ]
  }
  Ok({
    connector_id: profile.connector_id,
    authentication: @http.rest_bearer_auth(),
    declaration,
    capacity,
    operations,
    codec: selection => gmail_read_codec(read, path, wire, selection),
  })
}
