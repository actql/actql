///|
priv struct NativeLocalHttpSourceBudget {
  bounds : @local.InstalledHttpSourceReadBounds
  input : @rows.RowInputLimits
  max_request_bytes : Int32
}

///|
fn native_local_http_source_metadata_resources(
  profile : @decode.Cursor,
  definition : @local.InstalledHttpSourceDefinition,
) -> Map[String, String]? {
  let operations = definition.operations
    .iter()
    .filter(operation => {
      operation.metadata && !(operation.route is SelectedMetadataPath(_))
    })
  let expected : Array[String] = operations
    .map(operation => operation.name)
    .collect()
  let resources = Map([])
  let names : Set[String] = Set([])
  match @decode.lookup_original_field(profile, "metadataResources") {
    None => if !expected.is_empty() { return None }
    Some(original) => {
      guard @decode.closed_object(original, expected) is Ok(fields) else {
        return None
      }
      for operation in expected {
        guard @decode.nonempty_text_field(fields, operation) is Some(resource) &&
          !names.contains(resource) &&
          !definition.declaration.views.any(view => view.resource == resource) else {
          return None
        }
        names.insert(resource)
        resources[operation] = resource
      }
    }
  }
  Some(resources)
}

///|
fn native_local_http_source_budget(
  dimensions : @local.InstalledHttpSourceDimensions,
  columns : Int32,
) -> NativeLocalHttpSourceBudget {
  let page : @rows.RowPageLimits = {
    max_bytes: dimensions.response_bytes,
    max_nodes: dimensions.response_nodes,
    max_depth: dimensions.response_depth,
    max_rows: Int32::min(dimensions.rows, dimensions.page_size),
  }
  let input = @local.installed_materialized_row_input_policy(page)
  let rows = Int32::min(dimensions.rows, input.max_rows)
  let page = { ..page, max_rows: Int32::min(page.max_rows, rows), }
  {
    bounds: {
      page,
      max_rows: rows,
      max_pages: dimensions.pages,
      max_responses: dimensions.requests,
      transfer_bytes: dimensions.total_response_bytes,
      execution_bytes: dimensions.response_bytes.to_int64(),
    },
    input: {
      ..input,
      max_rows: rows,
      page,
      wire: { ..input.wire, max_columns: columns, },
    },
    max_request_bytes: dimensions.request_bytes,
  }
}
