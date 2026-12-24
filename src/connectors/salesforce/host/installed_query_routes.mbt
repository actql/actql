///|
let salesforce_describe_operation = "salesforce:catalog:describe"

///|
pub struct InstalledSalesforceQueryRoutes {
  operations : FixedArray[@local.InstalledHttpSourceOperation]
  priv describe_paths : Map[String, String]
}

///|
pub fn installed_salesforce_query_routes(
  original : InstalledSalesforceDeclaration,
  api_version : String,
) -> Result[InstalledSalesforceQueryRoutes, InstalledSalesforceIssue] {
  guard @catalog.prepare_catalog_http_endpoint(api_version) is Some(catalog) &&
    @catalog.salesforce_query_path(api_version) is Some(query) else {
    return Err(InvalidInput)
  }
  let describe_paths = Map([])
  for view in original.declaration.views {
    guard @catalog.catalog_http_path(catalog, Some(view.resource)) is Some(path) else {
      return Err(InvalidInput)
    }
    describe_paths[view.resource] = path
  }
  Ok({
    describe_paths,
    operations: [
      {
        name: salesforce_describe_operation,
        route: SelectedExactPath(describe_paths),
        verb: Get,
        metadata: SelectedMetadataResource,
        request_headers: [],
        response_headers: [],
      },
      {
        name: @catalog.salesforce_query_read_operation,
        route: FixedPath(query, ExactOrChildPath),
        verb: Get,
        metadata: NoMetadataAuthorization,
        request_headers: [],
        response_headers: [],
      },
    ],
  })
}

///|
pub fn InstalledSalesforceQueryRoutes::describe_request(
  self : Self,
  selection : @local.InstalledHttpSourceReadSelection,
) -> Result[@local.InstalledHttpSourceRequest, InstalledSalesforceIssue] {
  guard selection
    .target_resource()
    .bind(resource => self.describe_paths.get(resource))
    is Some(path) else {
    return Err(UndeclaredSource)
  }
  Ok({ operation: salesforce_describe_operation, path, body: b"", })
}

///|
/// Describe the selected adopted View before preparing its query.
pub fn installed_salesforce_query_preparation(
  original : InstalledSalesforceDeclaration,
  routes : InstalledSalesforceQueryRoutes,
  selection : @local.InstalledHttpSourceReadSelection,
  api_version : String,
  describe_limits : @catalog.DescribeLimits,
  max_soql_bytes : Int32,
) -> Result[
  @local.InstalledHttpListPreparation,
  @local.InstalledHttpSourceCodecIssue,
] {
  let request = match routes.describe_request(selection) {
    Ok(request) => request
    Err(_) => return Err(InvalidResponse)
  }
  Ok({
    observations: [],
    verification: None,
    request,
    pagination: DeclaredTarget,
    keys: NormalizeKeys,
    binding: ProjectResponse((reply, bounds) => {
      let describe_limits = {
        ..describe_limits,
        max_bytes: describe_limits.max_bytes.min(bounds.max_input_bytes),
        max_nodes: describe_limits.max_nodes.min(bounds.max_nodes),
        max_depth: describe_limits.max_depth.min(bounds.max_depth),
      }
      project_installed_salesforce_source_read(
        original, selection, reply, api_version, describe_limits, max_soql_bytes,
      ).map_err(issue => {
        match issue {
          Projection(Describe(BudgetExceeded) | QueryLimit) =>
            @local.InstalledHttpSourceCodecIssue::ResponseCapacity
          _ => @local.InstalledHttpSourceCodecIssue::InvalidResponse
        }
      })
    }),
  })
}
