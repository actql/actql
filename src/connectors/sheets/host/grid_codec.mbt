///|
let sheets_grid_read_name : String = "sheets:grid:read"

///|
pub fn sheets_grid_read_operation(
  spreadsheet_id : String,
) -> @local.InstalledHttpSourceOperation {
  {
    name: sheets_grid_read_name,
    route: FixedPath(@catalog.grid_http_read_path(spreadsheet_id), ExactPath),
    verb: JsonPost,
    metadata: NoMetadataAuthorization,
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}

///|
/// Read the adopted grid once, preserving the API's coordinate order.
pub fn sheets_grid_read_codec(
  spreadsheet_id : String,
  range : @catalog.GridRange,
  columns : Array[@catalog.Column],
  projection : @local.InstalledProjectedHttpRead,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let limits = projection.decode_limits()
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) else {
    return Err(InvalidResponse)
  }
  let grid_limits : @catalog.Limits = {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_cells: sheets_read_cell_limit(limits.max_rows, columns.length()),
  }
  let (_, path, query) = @catalog.grid_http_read(spreadsheet_id)
  guard @http.credential_query_target(path, query, projection.target_bytes())
    is Some(target) else {
    return Err(InvalidResponse)
  }
  let request_limits = {
    ..grid_limits,
    max_bytes: projection.bounds.max_request_bytes,
  }
  let body = match @catalog.read_request(range, columns, request_limits) {
    Ok(body) => @utf8.encode(body)
    Err(issue) => return Err(sheets_grid_codec_issue(issue))
  }
  Ok({
    request: (after, _) => {
      if after is Some(_) {
        Err(InvalidResponse)
      } else {
        Ok(
          Some({ operation: sheets_grid_read_name, path: target.text(), body, }),
        )
      }
    },
    retire: None,
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, remaining) => {
      @catalog.project_grid(
        reply.body(),
        spreadsheet_id,
        range,
        columns,
        grid_limits,
      )
      .map_err(sheets_grid_codec_issue)
      .bind(page => {
        projection.project_keyless_rows(
          reply,
          @catalog.page_rows(page),
          remaining,
        )
      })
      .map(@local.installed_http_source_consumed)
    },
  })
}

///|
pub fn sheets_source_grid_limits(
  original : @decode.Cursor,
  origin : String,
) -> (Int32, @catalog.Limits)? {
  @local.installed_http_source_profile(original, origin_units=origin.length()).dimensions.map(size => {
      (
        Int32::min(size.rows, size.page_size),
        {
          max_bytes: size.declaration_bytes,
          max_nodes: size.declaration_nodes,
          max_depth: size.response_depth,
          max_cells: 2147483647,
        },
      )
    },
  )
}

///|
pub fn sheets_read_cell_limit(rows : Int32, columns : Int32) -> Int32 {
  Int64::min(rows.to_int64() * columns.to_int64(), 2147483647L).to_int()
}

///|
fn sheets_grid_codec_issue(
  issue : @catalog.Issue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    BudgetExceeded => ResponseCapacity
    _ => InvalidResponse
  }
}

///|
fn sheets_range_target_operation(
  spreadsheet_id : String,
) -> @local.InstalledHttpSourceOperation {
  {
    name: sheets_grid_read_name,
    route: FixedPath(
      @catalog.range_target_http_read_path(spreadsheet_id),
      ExactPath,
    ),
    verb: Get,
    metadata: NoMetadataAuthorization,
    request_headers: [("accept", "application/json")],
    response_headers: [],
  }
}

///|
fn sheets_range_target_codec(
  publication : @catalog.SheetsSourcePublication,
  selection : @local.InstalledHttpSourceReadSelection,
  projection : @local.InstalledProjectedHttpRead,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let limits = projection.decode_limits()
  let grid_limits : @catalog.Limits = {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_cells: sheets_read_cell_limit(
      limits.max_rows,
      publication.columns.length(),
    ),
  }
  let (_, path, _) = @catalog.range_target_http_read(publication.spreadsheet_id)
  guard @http.credential_query_target(path, [], projection.target_bytes())
    is Some(target) else {
    return Err(InvalidResponse)
  }
  Ok({
    request: (after, _) => {
      if after is Some(_) {
        Err(InvalidResponse)
      } else {
        Ok(
          Some({
            operation: sheets_grid_read_name,
            path: target.text(),
            body: b"",
          }),
        )
      }
    },
    retire: None,
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, remaining) => {
      @catalog.check_target(
        reply.body(),
        publication.spreadsheet_id,
        publication.range,
        publication.range.sheet_id,
        publication.columns,
        grid_limits,
      )
      .map_err(sheets_grid_codec_issue)
      .bind(_ => {
        projection.project_installed_reference(reply, selection, remaining)
      })
      .map(@local.installed_http_source_consumed)
    },
  })
}
