///|
fn notion_user_list_headers() -> Array[(String, String)] {
  [("accept", "application/json"), @catalog.notion_user_list_version_header()]
}

///|
fn notion_user_list_codec(
  profile : NotionInstalledProfile,
  columns : Array[String],
) -> @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue] {
  let route = @catalog.notion_user_list_request()
  {
    request: (cursor, remaining) => {
      guard remaining > 0L else { return Err(InvalidResponse) }
      let size = Int64::min(remaining, profile.page_size.to_int64()).to_int()
      let query = @list.request_query(route, size, cursor)
      guard @http.credential_query_target(
          route.path,
          query[:],
          profile.target_bytes,
        )
        is Some(target) else {
        return Err(InvalidResponse)
      }
      Ok({ operation: route.operation, path: target.text(), body: b"", })
    },
    response_capacity: None,
    consume: (_, reply, _) => {
      notion_user_list_page(reply.body(), profile, columns)
    },
  }
}

///|
fn notion_user_list_page(
  body : Bytes,
  profile : NotionInstalledProfile,
  columns : Array[String],
) -> Result[
  @local.InstalledHttpSourceProjection,
  @local.InstalledHttpSourceCodecIssue,
] {
  @catalog.project_notion_user_list(body, profile.response)
  .bind(page => {
    @catalog.notion_user_list_checked_metadata(
      page,
      profile.wire_bytes,
      profile.wire_nodes,
      profile.wire_depth,
    ).bind(metadata => {
      let (row_count, next_cursor) = metadata
      @catalog.notion_user_list_rows_wire(
        page,
        columns,
        profile.wire_bytes,
        profile.wire_nodes,
        profile.wire_depth,
      ).map(rows_wire => {
        @local.InstalledHttpSourceProjection::Rows({
          rows_wire,
          row_count,
          position: match next_cursor {
            Some(cursor) => Cursor(cursor)
            None => Done
          },
          row_keys: @list.page_keys(page).iter().collect(),
        })
      })
    })
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      _ => InvalidResponse
    }
  })
}

///|
pub fn admit_notion_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  read_notion_source_profile(adoption.profile).bind(profile => {
    prepare_notion_source(profile, adoption.origin)
  })
}

///|
fn prepare_notion_source(
  profile : NotionInstalledProfile,
  origin : String,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let columns = @catalog.notion_user_list_column_names()
  let response = profile.response
  let sizing : @local.InstalledHttpSourceReaderSizing = {
    limits: {
      response_bytes: response.max_bytes,
      total_response_bytes: profile.total_response_bytes,
      response_nodes: response.max_nodes,
      response_depth: response.max_depth,
      page_rows: response.max_rows,
      max_rows: profile.max_rows,
      quoted_responses: profile.max_requests,
      page_size: profile.page_size,
      cursor_bytes: response.max_cursor_bytes.to_int64(),
      identity_bytes: response.max_identity_bytes,
      target_bytes: profile.target_bytes,
      value_nodes: response.max_value_nodes,
      value_text_bytes: response.max_value_text_bytes,
      wire_bytes: profile.wire_bytes,
      wire_nodes: profile.wire_nodes,
      wire_depth: profile.wire_depth,
    },
    columns: columns.length(),
    declaration_bytes: profile.declaration_bytes,
    declaration_nodes: profile.declaration_nodes,
    followups: None,
  }
  guard @local.installed_json_source_reader_policy(0, origin.length())
    is Some(policy) &&
    policy.capacity(sizing) is Ok(capacity) else {
    return Err(Limits)
  }
  guard @catalog.notion_user_list_schema_wire(
      profile.declaration_bytes,
      profile.declaration_nodes,
      response.max_depth,
    )
    is Ok(schema_wire) &&
    @rows.generate_relation_row_declaration(
      profile.connector_id,
      "notion",
      "notion/0.1",
      [
        {
          resource: "users",
          resource_kind: "notion_users",
          schema_wire,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
          request_schema_wire: None,
          facts_wire: Some(@catalog.notion_user_list_facts_wire()),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: profile.declaration_bytes,
        max_nodes: profile.declaration_nodes,
        max_depth: response.max_depth,
        max_views: 1,
        max_fields: columns.length(),
      },
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let route = @catalog.notion_user_list_request()
  Ok({
    connector_id: profile.connector_id,
    authentication: @http.rest_bearer_auth(),
    declaration,
    capacity,
    operations: [
      {
        name: route.operation,
        route: FixedPath(route.path, ExactPath),
        verb: Get,
        metadata: false,
        request_headers: notion_user_list_headers(),
        response_headers: [],
      },
    ],
    codec: selection => {
      guard selection.columns() is Some(names) &&
        @list.select_columns(columns[:], names[:]) is Ok(_) else {
        return Err(InvalidResponse)
      }
      Ok(notion_user_list_codec(profile, names))
    },
  })
}
