///|
priv struct NativeLocalHttpSourceBudget {
  bounds : @local.InstalledHttpSourceReadBounds
  input : @rows.RowInputLimits
  max_request_bytes : Int32
}

///|
fn native_local_http_source_operation_policy(
  profile : @decode.Cursor,
  registration : @http_sources.InstalledHttpSourceRegistration,
  bounds : @local.InstalledHttpSourceReadBounds,
) -> Map[String, NativeLocalHttpSourceOperationPolicy]? {
  let selected = Map([])
  for operation, policy in registration.operation_policy {
    let metadata_resource = match policy.metadata {
      None => None
      Some(field) => {
        let original = match field {
          Field(name) => @decode.lookup_original_field(profile, name)
          Member(object, name) =>
            @decode.lookup_original_field(profile, object).bind(field => {
              @decode.lookup_original_field(field, name)
            })
        }
        guard original.bind(value => @decode.text(value).to_option())
          is Some(resource) &&
          !resource.is_empty() else {
          return None
        }
        Some(resource)
      }
    }
    let max_responses = match policy.budget {
      All => bounds.max_responses
      Fixed(limit) => limit
      Pages => bounds.max_pages
      Rows => bounds.max_rows
    }
    selected[operation] = { metadata_resource, max_responses, }
  }
  Some(selected)
}

///|
/// Project the original installed profile into Host-owned limits. The
/// registration describes which existing profile shape the Host will read.
fn admit_native_local_http_source_budget(
  profile : @decode.Cursor,
  limits : @decode.Cursor,
  layout : @http_sources.InstalledHttpSourceBudgetLayout,
) -> NativeLocalHttpSourceBudget? {
  let positive = name => {
    guard @decode.lookup_original_field(limits, name).bind(value => {
        @decode.int32(value).to_option()
      })
      is Some(value) &&
      value > 0 else {
      return None
    }
    Some(value)
  }
  guard positive("maxResponseBytes") is Some(body) &&
    positive("maxNodes") is Some(nodes) &&
    positive("maxDepth") is Some(depth) else {
    return None
  }
  let selected = match layout {
    PageAndRequestLimits =>
      match
        (
          positive("maxRows"),
          positive("maxPages"),
          positive("maxRequests"),
          positive("perPage"),
        ) {
        (Some(rows), Some(pages), Some(requests), Some(per_page)) =>
          Some(
            (
              rows,
              pages,
              requests,
              Int32::min(rows, per_page),
              body.to_int64() * pages.to_int64(),
            ),
          )
        _ => None
      }
    PageAndTotalLimits =>
      match
        (
          positive("maxTotalRows"),
          positive("maxPages"),
          positive("maxRows"),
          positive("pageSize"),
          positive("maxTotalResponseBytes"),
        ) {
        (Some(rows), Some(pages), Some(page_rows), Some(page_size), Some(total)) =>
          Some(
            (
              rows,
              pages,
              pages,
              Int32::min(page_rows, page_size),
              total.to_int64(),
            ),
          )
        _ => None
      }
    CollectionWithDetails =>
      if @decode.lookup_original_field(profile, "resource").bind(value => {
          @decode.text(value).to_option()
        }) ==
        Some("threads") {
        match
          (
            positive("maxThreads"),
            positive("maxPages"),
            positive("maxTotalResponseBytes"),
          ) {
          (Some(rows), Some(pages), Some(total)) if pages <= 2147483647 - rows =>
            Some((rows, pages, pages + rows, 1, total.to_int64()))
          _ => None
        }
      } else {
        positive("maxRows").map(rows => (rows, 1, 1, rows, body.to_int64()))
      }
    TypedPagesWithMetadata =>
      match
        (
          positive("maxRows"),
          positive("maxPages"),
          positive("maxRequests"),
          positive("perPage"),
        ) {
        (Some(rows), Some(pages), Some(requests), Some(per_page)) =>
          Some(
            (
              rows,
              pages,
              requests,
              per_page,
              body.to_int64() * requests.to_int64(),
            ),
          )
        _ => None
      }
  }
  guard selected is Some((rows, pages, requests, page_rows, transfer_bytes)) else {
    return None
  }
  let input = @local.installed_row_input_policy(
    rows, body, nodes, depth, page_rows,
  )
  let input = match layout {
    TypedPagesWithMetadata => {
      guard positive("maxColumns") is Some(columns) else { return None }
      { ..input, wire: { ..input.wire, max_columns: columns, }, }
    }
    _ => input
  }
  Some({
    bounds: {
      page: input.page,
      max_rows: rows,
      max_pages: pages,
      max_responses: requests,
      transfer_bytes,
      execution_bytes: body.to_int64(),
    },
    input,
    max_request_bytes: positive("maxRequestBytes").unwrap_or(0),
  })
}
