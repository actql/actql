///|
fn installed_declared_http_list_limits(
  profile : InstalledHttpSourceProfile,
  size : InstalledHttpSourceDimensions,
  max_page_size : Int32,
) -> Result[
  InstalledJsonSourceReaderLimits,
  InstalledHttpSourceInstallationIssue,
] {
  guard size.page_size <= max_page_size &&
    profile.limits([
      "maxCursorBytes", "maxIdentityBytes", "maxTargetBytes", "maxRowsWireBytes",
      "maxRowsWireNodes", "maxRowsWireDepth",
    ])
    is Ok(fields) else {
    return Err(Limits)
  }
  let positive = installed_http_source_positive_int
  guard positive(fields, "maxCursorBytes") is Some(cursor_bytes) &&
    positive(fields, "maxIdentityBytes") is Some(identity_bytes) &&
    positive(fields, "maxTargetBytes") is Some(target_bytes) &&
    positive(fields, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(fields, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(fields, "maxRowsWireDepth") is Some(wire_depth) else {
    return Err(Limits)
  }
  Ok({
    response_bytes: size.response_bytes,
    total_response_bytes: size.total_response_bytes,
    response_nodes: size.response_nodes,
    response_depth: size.response_depth,
    page_rows: Int32::min(size.rows, size.page_size),
    max_rows: size.rows,
    quoted_responses: size.requests,
    page_size: size.page_size,
    cursor_bytes: cursor_bytes.to_int64(),
    identity_bytes,
    target_bytes,
    value_nodes: size.value_nodes,
    value_text_bytes: size.value_text_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
  })
}

///|
pub fn[B] admit_installed_declared_http_list(
  adoption : InstalledHttpSourceAdoption,
  definition : @list.HttpListDefinition[B],
  binding : B,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  let profile = adoption.profile
  guard profile.fields(["connectorId", "queryAliases"]) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) else {
    return Err(Profile)
  }
  guard profile.dimensions is Some(size) &&
    installed_json_source_reader_policy(0, adoption.origin.length())
    is Some(policy) else {
    return Err(Limits)
  }
  let limits = match
    installed_declared_http_list_limits(profile, size, definition.max_page_size) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let list = definition.list
  let columns = @list.column_names(list)
  guard policy.capacity({
      limits,
      columns: columns.length(),
      declaration_bytes: size.declaration_bytes,
      declaration_nodes: size.declaration_nodes,
      followups: None,
    })
    is Ok(capacity) else {
    return Err(Limits)
  }
  guard @list.schema_wire(
      list,
      size.declaration_bytes,
      size.declaration_nodes,
      size.response_depth,
    )
    is Ok(schema_wire) &&
    @row_source_host.generate_relation_row_declaration(
      connector_id,
      definition.registration,
      definition.revision,
      [
        {
          resource: list.resource,
          resource_kind: definition.resource_kind,
          schema_wire,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
          request_schema_wire: None,
          facts_wire: Some(@list.facts_wire(list)),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: size.declaration_bytes,
        max_nodes: size.declaration_nodes,
        max_depth: size.response_depth,
        max_views: 1,
        max_fields: columns.length(),
      },
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let route = list.request
  Ok({
    connector_id,
    authentication: definition.authentication,
    declaration,
    capacity,
    operations: [
      {
        name: route.operation,
        route: FixedPath(route.path, ExactPath),
        verb: Get,
        metadata: false,
        request_headers: definition.request_headers,
        response_headers: definition.response_headers,
      },
    ],
    codec: selection => {
      guard selection.columns() is Some(names) &&
        @list.select_columns(columns[:], names[:]) is Ok(_) else {
        return Err(InvalidResponse)
      }
      Ok(installed_declared_http_list_codec(definition, binding, limits, names))
    },
  })
}

///|
fn[B] installed_declared_http_list_codec(
  definition : @list.HttpListDefinition[B],
  binding : B,
  limits : InstalledJsonSourceReaderLimits,
  columns : Array[String],
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  let route = definition.list.request
  {
    request: (cursor, remaining) => {
      guard remaining > 0L else { return Err(InvalidResponse) }
      let size = Int64::min(remaining, limits.page_size.to_int64()).to_int()
      let query = @list.request_query(route, size, cursor)
      guard @http.credential_query_target(
          route.path,
          query[:],
          limits.target_bytes,
        )
        is Some(target) else {
        return Err(InvalidResponse)
      }
      Ok({ operation: route.operation, path: target.text(), body: b"", })
    },
    response_capacity: None,
    consume: (_, reply, _) => {
      installed_declared_http_list_page(
        definition,
        binding,
        limits,
        columns,
        reply.body(),
      )
    },
  }
}

///|
fn[B] installed_declared_http_list_page(
  definition : @list.HttpListDefinition[B],
  binding : B,
  limits : InstalledJsonSourceReaderLimits,
  columns : Array[String],
  body : Bytes,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  let flagged = definition.list.cursor is FlaggedToken(..)
  @list.read_response(
    definition.list,
    binding,
    body,
    {
      max_bytes: limits.response_bytes,
      max_nodes: limits.response_nodes,
      max_depth: limits.response_depth,
      max_rows: limits.page_rows,
      max_cursor_bytes: limits.cursor_bytes.to_int(),
      max_value_nodes: limits.value_nodes,
      max_value_text_bytes: limits.value_text_bytes,
    },
    max_key_text_bytes=Some(limits.identity_bytes),
    provider_page_limit=if flagged {
      Some(definition.max_page_size)
    } else {
      None
    },
  )
  .bind(page => {
    if flagged &&
      @list.checked_page_metadata(
        page,
        limits.wire_bytes,
        limits.wire_nodes,
        limits.wire_depth,
      )
      is Err(issue) {
      return Err(issue)
    }
    @list.rows_wire(
      page,
      columns[:],
      limits.wire_bytes,
      limits.wire_nodes,
      limits.wire_depth,
    ).map(rows_wire => {
      InstalledHttpSourceProjection::Rows({
        rows_wire,
        row_count: @list.row_count(page),
        row_keys: @list.page_keys(page).to_owned(),
        position: page.next_cursor.map_or(Done, cursor => Cursor(cursor)),
      })
    })
  })
  .map_err(issue => {
    match issue {
      BudgetExceeded => ResponseCapacity
      DuplicateKey(_) if !flagged => DuplicateIdentity
      _ => InvalidResponse
    }
  })
}
