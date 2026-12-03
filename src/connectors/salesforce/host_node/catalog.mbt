///|
pub(all) suberror SalesforceCatalogBridgeIssue {
  Listing(@catalog.ListingIssue)
  Sync(@catalog.CatalogSyncIssue)
  Observation(@catalog.CatalogObservationIssue)
  ObservationRecovery(@catalog.CatalogObservationRecoveryIssue)
  ReadProjection(@catalog.ReadProjectionIssue)
  WriteProjection(@catalog.WriteProjectionIssue)
  WriteBody(@catalog.WriteBodyIssue)
  WriteRequest(@catalog.WriteRequestIssue)
  WriteCapability(@catalog.WriteCapabilityIssue)
  RecoveredWriteRequest(@catalog.RecoveredWriteRequestIssue)
  RecoveryPreview(@publication.EffectPreviewIdentityIssue)
  ForeignRecoveredRequest
  TargetObservation(@catalog.TargetObservationIssue)
  WriteSingleResponse(@catalog.WriteSingleResponseIssue)
  WriteCollectionRequest(@catalog.WriteCollectionRequestIssue)
  WriteCollectionResponse(@catalog.WriteCollectionResponseIssue)
  QueryRead(@catalog.QueryReadIssue)
  ManagedQuery(@salesforce_host.ManagedQueryIssue)
  InvalidResource
  PreviewRows
}

///|
#export_name("salesforceProjectListing")
pub fn salesforce_project_listing(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_resources : Int32,
  max_selected : Int32,
  max_name_units : Int32,
) -> @catalog.ResourceListing raise SalesforceCatalogBridgeIssue {
  match
    @catalog.project_resource_listing(bytes, {
      max_bytes,
      max_nodes,
      max_depth,
      max_resources,
      max_selected,
      max_name_units,
    }) {
    Ok(value) => value
    Err(issue) => raise Listing(issue)
  }
}

///|
/// The listing with only the named resources selected for description; a
/// targeted selection is always marked truncated unless it is the whole
/// visible listing.
pub fn salesforce_project_listing_for(
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_resources : Int32,
  max_selected : Int32,
  max_name_units : Int32,
  names : Array[String],
) -> @catalog.ResourceListing raise SalesforceCatalogBridgeIssue {
  match
    @catalog.project_resource_listing_for(
      bytes,
      {
        max_bytes,
        max_nodes,
        max_depth,
        max_resources,
        max_selected,
        max_name_units,
      },
      names,
    ) {
    Ok(value) => value
    Err(issue) => raise Listing(issue)
  }
}

///|
#export_name("salesforceCatalogBegin")
pub fn salesforce_catalog_begin(
  listing : @catalog.ResourceListing,
) -> @catalog.CatalogSync {
  @catalog.begin_catalog_sync(listing)
}

///|
#export_name("salesforceCatalogNext")
pub fn salesforce_catalog_next(sync : @catalog.CatalogSync) -> String? {
  @catalog.catalog_sync_next(sync)
}

///|
#export_name("salesforceCatalogDescribe")
pub fn salesforce_catalog_describe(
  sync : @catalog.CatalogSync,
  name : String,
  bytes : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_fields : Int32,
  max_name_units : Int32,
) -> Bool raise SalesforceCatalogBridgeIssue {
  match
    @catalog.catalog_sync_describe(sync, name, bytes, {
      max_bytes,
      max_nodes,
      max_depth,
      max_fields,
      max_name_units,
    }) {
    Ok(_) => true
    Err(Describe(_)) => false
    Err(issue) => raise Sync(issue)
  }
}

///|
#export_name("salesforceCatalogUnavailable")
pub fn salesforce_catalog_unavailable(
  sync : @catalog.CatalogSync,
  name : String,
  reason : Int32,
) -> Bool raise SalesforceCatalogBridgeIssue {
  let failure = match reason {
    0 => @catalog.DescribeFailure::PermissionDenied
    1 => RateLimited
    2 => ProviderUnavailable
    3 => TransportInterrupted
    4 => InvalidMetadata
    5 => Cancelled
    6 => NotFound
    _ => raise InvalidResource
  }
  match @catalog.catalog_sync_unavailable(sync, name, failure) {
    Ok(_) => true
    Err(issue) => raise Sync(issue)
  }
}

///|
/// A describe-only sync of exactly these named Resources.
pub fn salesforce_catalog_begin_named(
  names : Array[String],
) -> @catalog.CatalogSync raise SalesforceCatalogBridgeIssue {
  match @catalog.begin_named_catalog_sync(names) {
    Ok(value) => value
    Err(issue) => raise Listing(issue)
  }
}

///|
#export_name("salesforceCatalogCancel")
pub fn salesforce_catalog_cancel(
  sync : @catalog.CatalogSync,
) -> Bool raise SalesforceCatalogBridgeIssue {
  match @catalog.cancel_catalog_sync(sync) {
    Ok(_) => true
    Err(issue) => raise Sync(issue)
  }
}

///|
#export_name("salesforceCatalogFinish")
pub fn salesforce_catalog_finish(
  sync : @catalog.CatalogSync,
) -> Bool raise SalesforceCatalogBridgeIssue {
  match @catalog.finish_catalog_sync(sync) {
    Ok(_) => @catalog.catalog_sync_is_complete(sync)
    Err(issue) => raise Sync(issue)
  }
}

///|
#export_name("salesforceCatalogResourceState")
pub fn salesforce_catalog_resource_state(
  sync : @catalog.CatalogSync,
  name : String,
) -> Int32 {
  match @catalog.catalog_sync_outcome(sync, name) {
    Some(@catalog.ResourceDescribeOutcome::Pending) => 0
    Some(Described(_)) => 1
    Some(Unavailable(failure)) =>
      match failure {
        PermissionDenied => 2
        RateLimited => 3
        ProviderUnavailable => 4
        TransportInterrupted => 5
        InvalidMetadata => 6
        Cancelled => 7
        NotFound => 8
      }
    None => -1
  }
}

///|
pub fn salesforce_catalog_resource_names(
  listing : @catalog.ResourceListing,
) -> Array[String] {
  let names = []
  for resource in listing.selected {
    names.push(resource.name)
  }
  names
}

///|
#export_name("salesforceCatalogHttpFailure")
pub fn salesforce_catalog_http_failure(
  status : Int32,
  body : Bytes,
  max_body_bytes : Int32,
) -> Int32 {
  match @catalog.catalog_http_failure(status, body, max_body_bytes) {
    PermissionDenied => 0
    RateLimited => 1
    ProviderUnavailable => 2
    TransportInterrupted => 3
    InvalidMetadata => 4
    Cancelled => 5
    NotFound => 6
  }
}

///|
pub fn salesforce_prepare_catalog_observation(
  sync : @catalog.CatalogSync,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_bytes : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.prepare_catalog_observation(
      sync, binding, list_use_cid, describe_use_cids, describe_response_sha256, max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise Observation(issue)
  }
}

///|
/// Restore only the exact retained metadata observation. Current authority
/// and a fresh Catalog recheck remain separate before any Effect dispatch.
pub fn salesforce_recover_catalog_observation(
  expected_body : String,
  listing_bytes : Bytes,
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  list_use_cid : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_list_bytes : Int32,
  max_list_nodes : Int32,
  max_list_depth : Int32,
  max_resources : Int32,
  max_selected : Int32,
  max_list_name_units : Int32,
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.recover_catalog_observation(
      expected_body,
      listing_bytes,
      describe_bytes,
      outcomes,
      binding,
      list_use_cid,
      describe_use_cids,
      describe_response_sha256,
      {
        max_bytes: max_list_bytes,
        max_nodes: max_list_nodes,
        max_depth: max_list_depth,
        max_resources,
        max_selected,
        max_name_units: max_list_name_units,
      },
      {
        max_bytes: max_describe_bytes,
        max_nodes: max_describe_nodes,
        max_depth: max_describe_depth,
        max_fields,
        max_name_units: max_describe_name_units,
      },
      max_observation_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise ObservationRecovery(issue)
  }
}

///|
#export_name("salesforceCatalogObservationJson")
pub fn salesforce_catalog_observation_json(
  observation : @catalog.CatalogObservation,
) -> String {
  @catalog.catalog_observation_json(observation)
}

///|
#export_name("salesforceCatalogObservationCid")
pub fn salesforce_catalog_observation_cid(
  observation : @catalog.CatalogObservation,
) -> String {
  @catalog.catalog_observation_identity(observation)
}

///|
#export_name("salesforceCatalogObservationMatchesBinding")
pub fn salesforce_catalog_observation_matches_binding(
  observation : @catalog.CatalogObservation,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
) -> Bool {
  @catalog.catalog_observation_matches_binding(observation, {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  })
}

///|
#export_name("salesforceCatalogObservationIsComplete")
pub fn salesforce_catalog_observation_is_complete(
  observation : @catalog.CatalogObservation,
) -> Bool {
  @catalog.catalog_observation_is_complete(observation)
}

///|
#export_name("salesforceCatalogResourceSummaryJson")
pub fn salesforce_catalog_resource_summary_json(
  observation : @catalog.CatalogObservation,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  resource_name : String,
  max_bytes : Int32,
) -> String raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.catalog_observation_resource_summary_json(
      observation, binding, resource_name, max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise Observation(issue)
  }
}

///|
/// Inspect one retained observation under its exact original binding. This
/// reports metadata completeness, not current disclosure or execution rights.
#export_name("salesforceCatalogObservedResourceState")
pub fn salesforce_catalog_observed_resource_state(
  observation : @catalog.CatalogObservation,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  name : String,
) -> Int32 raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.catalog_observation_resource_outcome(observation, binding, name) {
    Ok(@catalog.ResourceDescribeOutcome::Pending) => 0
    Ok(Described(_)) => 1
    Ok(Unavailable(reason)) =>
      match reason {
        PermissionDenied => 2
        RateLimited => 3
        ProviderUnavailable => 4
        TransportInterrupted => 5
        InvalidMetadata => 6
        Cancelled => 7
        NotFound => 8
      }
    Err(Resource(NotVisible)) => -1
    Err(Resource(ListingTruncated)) => -2
    Err(issue) => raise Observation(issue)
  }
}

///|
pub fn salesforce_catalog_first_unconfirmed_field(
  observation : @catalog.CatalogObservation,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  resource_name : String,
  field_names : Array[String],
) -> String? raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.catalog_observation_first_unconfirmed_field(
      observation, binding, resource_name, field_names,
    ) {
    Ok(value) => value
    Err(issue) => raise Observation(issue)
  }
}

///|
#export_name("salesforceCatalogResponseSha256")
pub fn salesforce_catalog_response_sha256(bytes : Bytes) -> String {
  @catalog.catalog_response_sha256(bytes)
}

///|
pub fn salesforce_prepare_read_projection(
  observation : @catalog.CatalogObservation,
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  resource_name : String,
  field_names : Array[String],
  max_soql_bytes : Int32,
) -> @catalog.ReadProjection raise SalesforceCatalogBridgeIssue {
  let current : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.prepare_read_projection(
      observation, current, resource_name, field_names, max_soql_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise ReadProjection(issue)
  }
}

///|
#export_name("salesforceReadProjectionSoql")
pub fn salesforce_read_projection_soql(
  plan : @catalog.ReadProjection,
) -> String {
  @catalog.read_projection_soql(plan)
}

///|
/// The same read projection in ascending record Id order where the described
/// Resource reports a sortable `id` field; otherwise the plan is returned
/// unchanged and stays in unspecified provider order. It fails rather than
/// dropping the order when the query budget cannot hold it.
#export_name("salesforceReadProjectionWithIdOrderIfSortable")
pub fn salesforce_read_projection_with_id_order_if_sortable(
  plan : @catalog.ReadProjection,
) -> @catalog.ReadProjection raise SalesforceCatalogBridgeIssue {
  match @catalog.with_id_order(plan) {
    Some(value) => value
    None =>
      if @catalog.read_projection_id_sortable(plan) {
        raise ReadProjection(@catalog.QueryLimit)
      } else {
        plan
      }
  }
}

///|
#export_name("salesforceReadProjectionOrderedById")
pub fn salesforce_read_projection_ordered_by_id(
  plan : @catalog.ReadProjection,
) -> Bool {
  @catalog.read_projection_ordered_by_id(plan)
}

///|
/// A row-limited preview of one read projection. It fails rather than
/// dropping the limit when the query budget cannot hold it.
#export_name("salesforceReadProjectionWithRowLimit")
pub fn salesforce_read_projection_with_row_limit(
  plan : @catalog.ReadProjection,
  limit : Int32,
) -> @catalog.ReadProjection raise SalesforceCatalogBridgeIssue {
  match @catalog.with_row_limit(plan, limit) {
    Some(value) => value
    None => raise ReadProjection(@catalog.QueryLimit)
  }
}

///|
/// The admitted rows of one page as a JSON array of objects keyed by the
/// projected field names, within the given budget. This is display material
/// for an authorized preview, not an Acquisition receipt or Result evidence.
#export_name("salesforceQueryPageRowsJson")
pub fn salesforce_query_page_rows_json(
  page : @catalog.QueryPage,
  max_bytes : Int32,
  max_nodes : Int32,
) -> String raise SalesforceCatalogBridgeIssue {
  let names = @catalog.query_page_field_names(page)
  try {
    let writer = @encode.writer(max_bytes, max_nodes, 8)
    @encode.begin_array(writer)
    for row in 0..<@catalog.query_page_row_count(page) {
      @encode.begin_object(writer)
      for column in 0..<names.length() {
        @encode.key(writer, names[column])
        match @catalog.query_page_cell(page, row, column) {
          Some(value) => @admitted.emit_checked_wire_value(value, writer)
          None => @encode.null_value(writer)
        }
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.finish(writer)
  } catch {
    _ => raise PreviewRows
  }
}

///|
#export_name("salesforceReadProjectionObservationCid")
pub fn salesforce_read_projection_observation_cid(
  plan : @catalog.ReadProjection,
) -> String {
  @catalog.read_projection_observation(plan)
}

///|
#export_name("salesforceRecheckReadProjection")
pub fn salesforce_recheck_read_projection(
  plan : @catalog.ReadProjection,
  current : @catalog.CatalogObservation,
) -> Unit raise SalesforceCatalogBridgeIssue {
  match @catalog.recheck_read_projection(plan, current) {
    Ok(_) => ()
    Err(issue) => raise ReadProjection(issue)
  }
}

///|
#export_name("salesforceReadProjectionScopeMatches")
pub fn salesforce_read_projection_scope_matches(
  plan : @catalog.ReadProjection,
  namespace_id : String,
  principal : String,
  environment : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
) -> Bool {
  @catalog.read_projection_matches_site_scope(
    plan, namespace_id, principal, environment, site_key, site_generation, connector_registration,
    connector_revision, resource_origin, run_invocation_cid, dispatch_request_cid,
  )
}

///|
#export_name("salesforceBeginQueryRead")
pub fn salesforce_begin_query_read(
  plan : @catalog.ReadProjection,
  api_version : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_locator_units : Int32,
  max_pages : Int32,
  max_total_rows : Int64,
) -> @catalog.QueryRead raise SalesforceCatalogBridgeIssue {
  match
    @catalog.begin_query_read(
      plan,
      api_version,
      { max_bytes, max_nodes, max_depth, max_rows, max_locator_units, },
      max_pages,
      max_total_rows,
    ) {
    Ok(value) => value
    Err(issue) => raise QueryRead(issue)
  }
}

///|
#export_name("salesforceQueryReadNextPath")
pub fn salesforce_query_read_next_path(
  read : @catalog.QueryRead,
) -> String? raise SalesforceCatalogBridgeIssue {
  match @catalog.query_read_next_path(read) {
    Ok(path) => path
    Err(issue) => raise QueryRead(issue)
  }
}

///|
#export_name("salesforceQueryReadAcceptPage")
pub fn salesforce_query_read_accept_page(
  read : @catalog.QueryRead,
  path : String,
  body : Bytes,
) -> @catalog.QueryPage raise SalesforceCatalogBridgeIssue {
  match @catalog.query_read_accept_page(read, path, body) {
    Ok(value) => value
    Err(issue) => raise QueryRead(issue)
  }
}

///|
/// The typed value violation behind a refused page, as canonical JSON, or
/// `None` when the refusal is not a value violation (budget, response or
/// sequencing). It names the Resource, field, declared type and kind, never
/// the value.
#export_name("salesforceQueryReadValueViolation")
pub fn salesforce_query_read_value_violation(
  plan : @catalog.ReadProjection,
  issue : SalesforceCatalogBridgeIssue,
) -> String? {
  match issue {
    QueryRead(Page(issue)) =>
      @catalog.query_page_value_violation(issue, plan).map(value => {
        @catalog.query_value_violation_json(value)
      })
    _ => None
  }
}

///|
#export_name("salesforceQueryReadAcknowledgePage")
pub fn salesforce_query_read_acknowledge_page(
  read : @catalog.QueryRead,
  page : @catalog.QueryPage,
) -> Unit raise SalesforceCatalogBridgeIssue {
  match @catalog.acknowledge_query_page(read, page) {
    Ok(_) => ()
    Err(issue) => raise QueryRead(issue)
  }
}

///|
#export_name("salesforceQueryReadInterrupt")
pub fn salesforce_query_read_interrupt(read : @catalog.QueryRead) -> Bool {
  @catalog.interrupt_query_read(read)
}

///|
#export_name("salesforceQueryReadComplete")
pub fn salesforce_query_read_complete(read : @catalog.QueryRead) -> Bool {
  @catalog.query_read_complete(read)
}

///|
#export_name("salesforceQueryReadPageCount")
pub fn salesforce_query_read_page_count(read : @catalog.QueryRead) -> Int32 {
  @catalog.query_read_page_count(read)
}

///|
#export_name("salesforceQueryReadRowCount")
pub fn salesforce_query_read_row_count(read : @catalog.QueryRead) -> Int64 {
  @catalog.query_read_row_count(read)
}

///|
#export_name("salesforceQueryPageRowCount")
pub fn salesforce_query_page_row_count(page : @catalog.QueryPage) -> Int32 {
  @catalog.query_page_row_count(page)
}

///|
#export_name("salesforceQueryPageResponseSha256")
pub fn salesforce_query_page_response_sha256(
  page : @catalog.QueryPage,
) -> String {
  @catalog.query_page_response_sha256(page)
}

///|
#export_name("salesforcePrepareManagedQuery")
pub fn salesforce_prepare_managed_query(
  plan : @catalog.ReadProjection,
  api_version : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  max_locator_units : Int32,
  max_pages : Int32,
  max_total_rows : Int64,
  values : @execution.ManagedOutputValues,
) -> @salesforce_host.ManagedQuery raise SalesforceCatalogBridgeIssue {
  match
    @salesforce_host.prepare_managed_query(
      plan,
      api_version,
      { max_bytes, max_nodes, max_depth, max_rows, max_locator_units, },
      max_pages,
      max_total_rows,
      values,
    ) {
    Ok(value) => value
    Err(issue) => raise ManagedQuery(issue)
  }
}

///|
#export_name("salesforceManagedQueryNextPath")
pub fn salesforce_managed_query_next_path(
  query : @salesforce_host.ManagedQuery,
) -> String? raise SalesforceCatalogBridgeIssue {
  match @salesforce_host.managed_query_next_path(query) {
    Ok(path) => path
    Err(issue) => raise ManagedQuery(issue)
  }
}

///|
#export_name("salesforceManagedQueryAcceptPage")
pub fn salesforce_managed_query_accept_page(
  query : @salesforce_host.ManagedQuery,
  path : String,
  body : Bytes,
) -> @catalog.QueryPage raise SalesforceCatalogBridgeIssue {
  match @salesforce_host.accept_managed_query_page(query, path, body) {
    Ok(value) => value
    Err(issue) => raise ManagedQuery(issue)
  }
}

///|
#export_name("salesforceManagedQueryCancel")
pub fn salesforce_managed_query_cancel(
  query : @salesforce_host.ManagedQuery,
) -> Bool {
  @salesforce_host.cancel_managed_query(query)
}

///|
#export_name("salesforceManagedQueryComplete")
pub fn salesforce_managed_query_complete(
  query : @salesforce_host.ManagedQuery,
) -> Bool {
  @salesforce_host.managed_query_complete(query)
}

///|
#export_name("salesforceManagedQueryRowCount")
pub fn salesforce_managed_query_row_count(
  query : @salesforce_host.ManagedQuery,
) -> Int64 {
  @salesforce_host.managed_query_row_count(query)
}

///|
#export_name("salesforceManagedQueryFinish")
pub fn salesforce_managed_query_finish(
  query : @salesforce_host.ManagedQuery,
) -> @execution.ManagedOutputValueReceipt raise SalesforceCatalogBridgeIssue {
  match @salesforce_host.finish_managed_query(query) {
    Ok(value) => value
    Err(issue) => raise ManagedQuery(issue)
  }
}

///|
/// Reproject a retained describe-only observation of named Resources. The
/// result stays incomplete and must reproduce `expected_body` exactly.
pub fn salesforce_recover_named_catalog_observation(
  expected_body : String,
  names : Array[String],
  describe_bytes : Array[Bytes?],
  outcomes : Array[Int32],
  namespace_id : String,
  principal : String,
  environment : String,
  connection_revision : String,
  org_id : String,
  site_key : String,
  site_generation : Int32,
  connector_registration : String,
  connector_revision : String,
  resource_origin : String,
  run_invocation_cid : String,
  dispatch_request_cid : String,
  sync_occurrence : String,
  describe_use_cids : Array[String?],
  describe_response_sha256 : Array[String?],
  max_describe_bytes : Int32,
  max_describe_nodes : Int32,
  max_describe_depth : Int32,
  max_fields : Int32,
  max_describe_name_units : Int32,
  max_observation_bytes : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let binding : @catalog.CatalogObservationBinding = {
    namespace_id,
    principal,
    environment,
    connection_revision,
    org_id,
    site_key,
    site_generation,
    connector_registration,
    connector_revision,
    resource_origin,
    run_invocation_cid,
    dispatch_request_cid,
    sync_occurrence,
  }
  match
    @catalog.recover_named_catalog_observation(
      expected_body,
      names,
      describe_bytes,
      outcomes,
      binding,
      describe_use_cids,
      describe_response_sha256,
      {
        max_bytes: max_describe_bytes,
        max_nodes: max_describe_nodes,
        max_depth: max_describe_depth,
        max_fields,
        max_name_units: max_describe_name_units,
      },
      max_observation_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise ObservationRecovery(issue)
  }
}

///|
pub fn salesforce_observation_construction_dimensions(
  observation : @catalog.CatalogObservation,
) -> Array[Int32] {
  @catalog.catalog_observation_construction_dimensions(observation)
}

///|
#export_name("salesforceProjectListingFor")
pub fn salesforce_project_listing_for__js(
  js_arg_0 : Bytes,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
  js_arg_7 : FixedArray[String],
) -> @catalog.ResourceListing raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_project_listing_for(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    Array::from_fixed_array(js_arg_7),
  )
  js_boundary_export_result
}

///|
#export_name("salesforceCatalogBeginNamed")
pub fn salesforce_catalog_begin_named__js(
  js_arg_0 : FixedArray[String],
) -> @catalog.CatalogSync raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_catalog_begin_named(
    Array::from_fixed_array(js_arg_0),
  )
  js_boundary_export_result
}

///|
#export_name("salesforceCatalogResourceNames")
pub fn salesforce_catalog_resource_names__js(
  js_arg_0 : @catalog.ResourceListing,
) -> FixedArray[String] {
  let js_boundary_export_result = salesforce_catalog_resource_names(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("salesforcePrepareCatalogObservation")
pub fn salesforce_prepare_catalog_observation__js(
  js_arg_0 : @catalog.CatalogSync,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : String,
  js_arg_15 : FixedArray[String?],
  js_arg_16 : FixedArray[String?],
  js_arg_17 : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_prepare_catalog_observation(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    Array::from_fixed_array(js_arg_15),
    Array::from_fixed_array(js_arg_16),
    js_arg_17,
  )
  js_boundary_export_result
}

///|
#export_name("salesforceRecoverCatalogObservation")
pub fn salesforce_recover_catalog_observation__js(
  js_arg_0 : String,
  js_arg_1 : Bytes,
  js_arg_2 : FixedArray[Bytes?],
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : Int32,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : String,
  js_arg_15 : String,
  js_arg_16 : String,
  js_arg_17 : String,
  js_arg_18 : FixedArray[String?],
  js_arg_19 : FixedArray[String?],
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
  js_arg_24 : Int32,
  js_arg_25 : Int32,
  js_arg_26 : Int32,
  js_arg_27 : Int32,
  js_arg_28 : Int32,
  js_arg_29 : Int32,
  js_arg_30 : Int32,
  js_arg_31 : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_recover_catalog_observation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
    js_arg_17,
    Array::from_fixed_array(js_arg_18),
    Array::from_fixed_array(js_arg_19),
    js_arg_20,
    js_arg_21,
    js_arg_22,
    js_arg_23,
    js_arg_24,
    js_arg_25,
    js_arg_26,
    js_arg_27,
    js_arg_28,
    js_arg_29,
    js_arg_30,
    js_arg_31,
  )
  js_boundary_export_result
}

///|
#export_name("salesforceCatalogFirstUnconfirmedField")
pub fn salesforce_catalog_first_unconfirmed_field__js(
  js_arg_0 : @catalog.CatalogObservation,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : String,
  js_arg_15 : FixedArray[String],
) -> String? raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_catalog_first_unconfirmed_field(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    Array::from_fixed_array(js_arg_15),
  )
  js_boundary_export_result
}

///|
#export_name("salesforcePrepareReadProjection")
pub fn salesforce_prepare_read_projection__js(
  js_arg_0 : @catalog.CatalogObservation,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : String,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : String,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : String,
  js_arg_15 : FixedArray[String],
  js_arg_16 : Int32,
) -> @catalog.ReadProjection raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_prepare_read_projection(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    Array::from_fixed_array(js_arg_15),
    js_arg_16,
  )
  js_boundary_export_result
}

///|
#export_name("salesforceRecoverNamedCatalogObservation")
pub fn salesforce_recover_named_catalog_observation__js(
  js_arg_0 : String,
  js_arg_1 : FixedArray[String],
  js_arg_2 : FixedArray[Bytes?],
  js_arg_3 : FixedArray[Int32],
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : String,
  js_arg_8 : String,
  js_arg_9 : String,
  js_arg_10 : Int32,
  js_arg_11 : String,
  js_arg_12 : String,
  js_arg_13 : String,
  js_arg_14 : String,
  js_arg_15 : String,
  js_arg_16 : String,
  js_arg_17 : FixedArray[String?],
  js_arg_18 : FixedArray[String?],
  js_arg_19 : Int32,
  js_arg_20 : Int32,
  js_arg_21 : Int32,
  js_arg_22 : Int32,
  js_arg_23 : Int32,
  js_arg_24 : Int32,
) -> @catalog.CatalogObservation raise SalesforceCatalogBridgeIssue {
  let js_boundary_export_result = salesforce_recover_named_catalog_observation(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
    js_arg_12,
    js_arg_13,
    js_arg_14,
    js_arg_15,
    js_arg_16,
    Array::from_fixed_array(js_arg_17),
    Array::from_fixed_array(js_arg_18),
    js_arg_19,
    js_arg_20,
    js_arg_21,
    js_arg_22,
    js_arg_23,
    js_arg_24,
  )
  js_boundary_export_result
}

///|
#export_name("salesforceObservationConstructionDimensions")
pub fn salesforce_observation_construction_dimensions__js(
  js_arg_0 : @catalog.CatalogObservation,
) -> FixedArray[Int32] {
  let js_boundary_export_result = salesforce_observation_construction_dimensions(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
