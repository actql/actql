///|
pub struct CalendarInstalledList {
  declaration : @rows.RowDeclaration
  capacity : @execution.ExecutionCapacity
  bounds : @local.InstalledHttpSourceReadBounds
  input_limits : @rows.RowInputLimits
  config : CalendarListReadLimits
  target_bytes : Int32
}

///|
/// Use the connector's declared schema and the original installed JSON
/// construction and response capacity laws, independently of transport.
pub fn CalendarInstalledList::prepare(
  profile : CalendarSourceProfile,
  site : CalendarSourceSite,
) -> Result[CalendarInstalledList, @local.InstalledHttpSourceInstallationIssue] {
  let read = profile.read
  let page = read.response
  let progress = read.progress
  let total = page.max_bytes.to_int64() * progress.max_pages.to_int64()
  let cursor = 4L * page.max_cursor_units.to_int64()
  guard @local.installed_json_source_reader_profile(0, site.origin.length())
    is Some(policy) &&
    total <= policy[1].to_int64() &&
    cursor <= policy[8].to_int64() &&
    profile.max_declaration_bytes <= policy[20] &&
    profile.max_declaration_nodes <= policy[21] else {
    return Err(Limits)
  }
  let target_bytes = policy[10]
  let max_page_rows = Int32::min(progress.page_size, progress.max_rows)
  let limits = [
    page.max_bytes,
    total.to_int(),
    page.max_nodes,
    page.max_depth,
    max_page_rows,
    progress.max_rows,
    progress.max_pages,
    progress.page_size,
    cursor.to_int(),
    page.max_value_text_bytes,
    target_bytes,
    page.max_value_nodes,
    page.max_value_text_bytes,
    read.wire_bytes,
    read.wire_nodes,
    read.wire_depth,
  ]
  let columns = @catalog.calendar_list_column_names().length()
  guard limits.iter().zip(policy.iter()).all(pair => pair.0 <= pair.1) &&
    columns <= policy[16] &&
    profile.max_secret_bytes <= policy[22] &&
    profile.max_secret_bytes <= @local.installed_source_reader_policy()[0] &&
    @local.installed_json_source_reader_capacity(
      limits,
      columns,
      profile.max_secret_bytes,
    )
    is Some(capacity) else {
    return Err(Limits)
  }
  guard @catalog.calendar_list_schema_wire(
      profile.max_declaration_bytes,
      profile.max_declaration_nodes,
      page.max_depth,
    )
    is Ok(schema_wire) &&
    @rows.generate_relation_row_declaration(
      profile.connector_id,
      "calendar",
      "calendar/0.1",
      [
        {
          resource: "calendars",
          resource_kind: "calendar_list",
          schema_wire,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
          request_schema_wire: None,
          facts_wire: Some(@catalog.calendar_list_facts_wire()),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: profile.max_declaration_bytes,
        max_nodes: profile.max_declaration_nodes,
        max_depth: page.max_depth,
        max_views: 1,
        max_fields: columns,
      },
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let input_limits = @local.installed_row_input_policy(
    progress.max_rows,
    page.max_bytes,
    page.max_nodes,
    page.max_depth,
    max_page_rows,
  )
  Ok({
    declaration,
    capacity,
    input_limits,
    config: read,
    target_bytes,
    bounds: {
      page: input_limits.page,
      max_rows: progress.max_rows,
      max_pages: progress.max_pages,
      max_responses: progress.max_requests,
      transfer_bytes: total,
      execution_bytes: page.max_bytes.to_int64(),
    },
  })
}

///|
pub fn CalendarInstalledList::codec(
  self : Self,
  selected : @local.ClientInstalledOriginalSourceRead,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let names = match selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      @rows.row_acquisition_columns(acquisition)
    OriginalWholeRead(_, _, acquisition, _) =>
      @rows.row_input_acquisition_columns(acquisition)
    SourceOccurrenceMismatch => return Err(InvalidResponse)
  }
  let columns = @catalog.calendar_list_column_names()
  guard @list.select_columns(columns[:], names[:]) is Ok(_) else {
    return Err(InvalidResponse)
  }
  Ok(self.list_codec(names))
}

///|
fn CalendarInstalledList::list_codec(
  self : Self,
  columns : Array[String],
) -> @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue] {
  let config = self.config
  {
    request: (cursor, remaining) => {
      guard remaining > 0L else { return Err(InvalidResponse) }
      let size = Int64::min(remaining, config.progress.page_size.to_int64())
      match
        calendar_list_page_request(size.to_int(), cursor).http_request(
          self.target_bytes,
          config.response.max_bytes,
        ) {
        Some(request) => Ok(request)
        None => Err(InvalidResponse)
      }
    },
    consume: (_, response, _) => {
      guard @http.accepted_credential_http_status(
        response.accepted,
        () => response.status.to_double(),
        false,
      ) else {
        return Err(HttpStatus(response.status))
      }
      @catalog.decode_calendar_list_page(response.body, config.response)
      .bind(page => {
        @catalog.calendar_list_rows_wire(
          page,
          columns,
          config.wire_bytes,
          config.wire_nodes,
          config.wire_depth,
        ).map(rows_wire => {
          @local.InstalledHttpSourceProjection::Rows({
            rows_wire,
            row_count: @catalog.calendar_list_row_count(page),
            row_keys: @catalog.calendar_list_ids(page),
            next_cursor: page.next_page_token,
          })
        })
      })
      .map_err(issue => {
        match issue {
          BudgetExceeded => ResponseCapacity
          _ => InvalidResponse
        }
      })
    },
  }
}

///|
pub let calendar_source_profile_version : String = "actql-installed-calendar-source/0.1"

///|
pub fn admit_calendar_source_definition(
  profile : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = admit_calendar_source_profile(profile)
  let site = admit_calendar_source_site(site)
  profile.bind(profile => {
    site.bind(site => {
      CalendarInstalledList::prepare(profile, site).map(list => {
        let route = calendar_list_operation_route()
        @local.InstalledHttpSourceDefinition::{
          site: site.credential,
          origin: site.origin,
          public_key_path: site.public_key_path,
          ca_path: site.ca_path,
          secret_path: site.secret_path,
          connection: "calendar:" + profile.connector_id,
          registration: "calendar",
          revision: "calendar/0.1",
          profile_site_path: profile.site_path,
          account_wire: profile.account,
          declaration: list.declaration,
          capacity: list.capacity,
          input_limits: list.input_limits,
          bounds: list.bounds,
          max_secret_bytes: profile.max_secret_bytes,
          max_ca_bytes: profile.max_ca_bytes,
          operations: [
            {
              name: route.operation,
              path: route.path,
              route: ExactPath,
              verb: Get,
              max_responses: list.bounds.max_responses,
            },
          ],
          codec: selected => list.codec(selected),
        }
      })
    })
  })
}
