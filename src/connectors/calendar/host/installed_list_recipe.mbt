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
  site : @local.InstalledHttpSourceSite,
) -> Result[CalendarInstalledList, @local.InstalledHttpSourceInstallationIssue] {
  let read = profile.read
  let page = read.response
  let progress = read.progress
  let columns = @catalog.calendar_list_column_names().length()
  guard @local.installed_json_source_reader_policy(0, site.origin.length())
    is Some(policy) else {
    return Err(Limits)
  }
  let target_bytes = policy.limits.target_bytes
  let sizing : @local.InstalledHttpSourceReaderSizing = {
    limits: {
      response_bytes: page.max_bytes,
      total_response_bytes: page.max_bytes.to_int64() *
      progress.max_pages.to_int64(),
      response_nodes: page.max_nodes,
      response_depth: page.max_depth,
      page_rows: Int32::min(progress.page_size, progress.max_rows),
      max_rows: progress.max_rows,
      quoted_responses: progress.max_pages,
      page_size: progress.page_size,
      cursor_bytes: 4L * page.max_cursor_units.to_int64(),
      identity_bytes: page.max_value_text_bytes,
      target_bytes,
      value_nodes: page.max_value_nodes,
      value_text_bytes: page.max_value_text_bytes,
      wire_bytes: read.wire_bytes,
      wire_nodes: read.wire_nodes,
      wire_depth: read.wire_depth,
    },
    columns,
    declaration_bytes: profile.max_declaration_bytes,
    declaration_nodes: profile.max_declaration_nodes,
    secret_bytes: profile.max_secret_bytes,
    max_pages: progress.max_pages,
    max_responses: progress.max_requests,
    followups: None,
  }
  guard policy.plan(sizing) is Ok(plan) else { return Err(Limits) }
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
  Ok({
    declaration,
    capacity: plan.capacity,
    input_limits: plan.input_limits,
    config: read,
    target_bytes,
    bounds: plan.bounds,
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
            position: match page.next_page_token {
              Some(token) => Cursor(token)
              None => Done
            },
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
  let site = @local.admit_installed_http_source_site(
    site, "actql-installed-calendar-site/0.1",
  )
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
              retry: RetryAfter,
              request_headers: [("accept", "application/json")],
              response_headers: [],
            },
          ],
          codec: selection => list.codec(selection.selected),
        }
      })
    })
  })
}
