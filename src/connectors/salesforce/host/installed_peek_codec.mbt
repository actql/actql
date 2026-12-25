///|
let salesforce_peek_max_display_bytes = 4000000

///|
pub fn installed_salesforce_peek_codec(
  site : InstalledSalesforceSite,
  api_version : String,
  describe_limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  input : @local.InstalledDiscoveryQueryRequest,
  subject : @local.InstalledDiscoveryQuerySubject,
) -> Result[
  @local.InstalledDiscoveryQueryCodec,
  @local.InstalledDiscoveryQueryCodecIssue,
] {
  guard input.fields.length() >= 1 &&
    input.fields.length() <= 100 &&
    input.max_rows >= 1 &&
    input.max_rows <= 200 &&
    input.max_bytes >= 1 &&
    input.max_bytes <= salesforce_peek_max_display_bytes &&
    input.max_nodes >= 1 &&
    input.max_nodes <= 1000000 &&
    @catalog.prepare_catalog_http_endpoint(api_version) is Some(endpoint) &&
    @catalog.catalog_http_path(endpoint, Some(input.resource)) is Some(path) else {
    return Err(BadRequest)
  }
  let selected = Set([])
  for field in input.fields {
    guard !field.is_empty() && !selected.contains(field) else {
      return Err(BadRequest)
    }
    selected.insert(field)
  }
  let observe = (receipt : @http.Receipt, occurrence : String) => {
    @catalog.project_named_catalog_http_observation(
      SiteCatalog(
        installed_salesforce_catalog_binding(
          site,
          subject.invocation_cid,
          subject.dispatch_cid,
          occurrence,
        ),
      ),
      input.resource,
      receipt.response.status,
      receipt.response.body,
      receipt.use_cid,
      describe_limits,
      max_observation_bytes,
    ).map_err(_ => @local.InstalledDiscoveryQueryCodecIssue::InvalidDescribe)
  }
  Ok({
    rejection_code: "SalesforceQueryResourceRejected",
    describe: { operation: salesforce_describe_operation, path, body: b"", },
    prepare: receipt => {
      observe(receipt, "plan").bind(original => {
        @catalog.prepare_peek_query(
          original,
          input.resource,
          input.fields,
          input.max_rows,
        )
        .map_err(_ => @local.InstalledDiscoveryQueryCodecIssue::InvalidQuery)
        .map(plan => @local.InstalledDiscoveryQueryPlan::{
          recheck: receipt => {
            observe(receipt, "recheck").bind(current => {
              guard @catalog.recheck_read_projection(plan, current) is Ok(_) else {
                return Err(ForeignDescribe)
              }
              installed_salesforce_peek_page(plan, current, api_version, input)
            })
          },
        })
      })
    },
  })
}

///|
fn installed_salesforce_peek_page(
  plan : @catalog.ReadProjection,
  current : @catalog.CatalogObservation,
  api_version : String,
  input : @local.InstalledDiscoveryQueryRequest,
) -> Result[
  @local.InstalledDiscoveryQueryPage,
  @local.InstalledDiscoveryQueryCodecIssue,
] {
  guard @catalog.begin_query_read(
      plan,
      api_version,
      {
        max_bytes: input.max_bytes,
        max_nodes: input.max_nodes,
        max_depth: 16,
        max_rows: input.max_rows,
        max_locator_units: 2048,
      },
      1,
      input.max_rows.to_int64(),
    )
    is Ok(read) &&
    @catalog.query_read_next_path(read) is Ok(Some(path)) else {
    return Err(InvalidQuery)
  }
  Ok({
    query: {
      operation: @catalog.salesforce_query_read_operation,
      path,
      body: b"",
    },
    display: reply => {
      let page = match
        @catalog.query_read_accept_page(read, path, reply.response.body) {
        Ok(page) => page
        Err(Page(issue)) =>
          match @catalog.query_page_value_violation(issue, plan) {
            Some(value) =>
              return Err(
                InvalidValue(
                  code="SalesforceValueViolation",
                  wire=@catalog.query_value_violation_json(value),
                ),
              )
            None => return Err(InvalidPage)
          }
        Err(_) => return Err(InvalidPage)
      }
      let rows_json = @catalog.query_page_display_json(
        page,
        input.max_bytes,
        input.max_nodes,
      ) catch {
        _ => return Err(DisplayLimit)
      }
      guard @catalog.acknowledge_query_page(read, page) is Ok(_) &&
        @catalog.query_read_complete(read) else {
        return Err(InvalidPage)
      }
      Ok({
        observation_cid: @catalog.catalog_observation_identity(current),
        rows_json,
        limited: @catalog.query_read_row_count(read) ==
        input.max_rows.to_int64(),
      })
    },
  })
}
