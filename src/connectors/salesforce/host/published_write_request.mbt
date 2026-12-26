///|
/// One approved record request, projected under the original published
/// Catalog. The Host owns authorization, transport and the write claim.
pub struct SalesforcePublishedWriteRequest {
  priv original : @catalog.SingleWriteRequest
  request : @http.Request
  request_cid : String
  describe : @http.Request
  recheck_catalog : (@http.Response, String) -> Bool?
  target : (@http.Request, (@http.Response) -> SalesforcePublishedTarget?)?
  project : (String, @http.Response) -> String?
}

///|
pub(all) enum SalesforcePublishedTarget {
  Existing(String, String, String)
  Absent
}

///|
let salesforce_published_max_rows : Int32 = 200

///|
let salesforce_published_identity_bytes : Int32 = 4096

///|
pub fn published_salesforce_member_footprint(
  rows : Array[SalesforcePublishedWriteRequest],
) -> Json? {
  guard @catalog.single_write_member_footprint(
      rows.map(row => row.original),
      salesforce_published_max_rows,
      salesforce_published_identity_bytes,
    )
    is Ok((kind, provider, boundary, scheme, resource, targets)) else {
    return None
  }
  Some({
    "kind": Json(kind),
    "provider_namespace": Json(provider),
    "provider_boundary_cid": Json(boundary),
    "resource_identity_scheme_cid": Json(scheme),
    "resource_kind": Json(resource),
    "provider_object_identity_cids": Json::array(targets.map(Json::string)),
  })
}

///|
/// Select the exact Mapping checked by the Run and reproduce its request
/// through the existing Salesforce constructors. The current Describe must
/// still admit the prepared request at physical execution.
pub fn SalesforceEffectPublication::prepare_record_request(
  self : Self,
  mapping_ref : String,
  mapping_cid : String,
  resource : String,
  kind : String,
  api_version : String,
  value_wire : String,
  correlation_wire : String,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> Result[
  SalesforcePublishedWriteRequest,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard self.mapping(mapping_ref, mapping_cid) is Some(mapping) &&
    mapping.resource == resource &&
    self.observation.binding is @catalog.SiteCatalog(binding) &&
    @catalog.prepare_catalog_http_endpoint(api_version) is Some(endpoint) &&
    @catalog.catalog_http_path(endpoint, Some(resource)) is Some(describe_path) else {
    return Err(InvalidConfiguration)
  }
  guard salesforce_effect_operation(kind, mapping.operation) else {
    return Err(InvalidConfiguration)
  }
  let expected_operation = mapping.operation
  let body_limits = salesforce_effect_body_limits
  let request_limits = salesforce_effect_request_limits
  let max_identity_bytes = salesforce_published_identity_bytes
  let response_limits = salesforce_effect_response_limits
  let fields = mapping.fields
  let field_units = fields
    .iter()
    .fold(init=0, (units, field) => units + field.length())
  guard effect_request_construction_capacity(
      body_limits,
      request_limits,
      fields.length(),
      field_units,
      api_version.length(),
      resource.length(),
    )
    is Some(capacity) &&
    fund(capacity) else {
    return Err(ConfigurationCapacity)
  }
  guard @catalog.prepare_write_projection(
      self.observation,
      binding,
      resource,
      expected_operation,
      fields,
      fields.length(),
    )
    is Ok(projection) &&
    @catalog.recover_single_write_request(
      projection,
      value_wire,
      correlation_wire,
      api_version,
      body_limits,
      request_limits,
      mapping=Some(mapping),
    )
    is Ok(write) &&
    @catalog.single_write_request_cid(
      write,
      binding.resource_origin,
      max_identity_bytes,
    )
    is Ok(request_cid) else {
    return Err(InvalidConfiguration)
  }
  let verb = match expected_operation {
    @catalog.WriteCreate => @http.Post
    @catalog.WriteUpdateById | @catalog.WriteUpsertByExternalId(_) =>
      @http.Patch
  }
  let headers = [("accept", "application/json")]
  let describe = self.describe_limits
  let target_limits = salesforce_effect_target_limits
  let request : @http.Request = {
    operation: @catalog.single_write_request_grant_operation(write),
    verb,
    path: @catalog.single_write_request_path(write),
    headers: [
      ("accept", "application/json"),
      ("content-type", "application/json"),
    ],
    response_headers: [],
    body: @utf8.encode(@catalog.single_write_request_body(write)),
    max_request_bytes: request_limits.max_body_bytes,
    max_response_bytes: response_limits.max_bytes,
  }
  let target = if kind == "create" {
    None
  } else {
    Some(
      (
        @http.Request::{
          operation: @catalog.target_observation_grant_operation,
          verb: Get,
          path: request.path,
          headers,
          response_headers: [],
          body: b"",
          max_request_bytes: 0,
          max_response_bytes: target_limits.max_bytes,
        },
        (response : @http.Response) => {
          match
            @catalog.project_target_http(
              write,
              response.status,
              response.body,
              target_limits,
              true,
            ) {
            Ok(None) if kind == "upsert" && response.status == 404 =>
              Some(Absent)
            Ok(Some(record)) =>
              @catalog.prepare_observed_target_preview_row(
                write, record, max_identity_bytes,
              )
              .to_option()
              .map(row => {
                Existing(
                  @catalog.target_preview_row_target_wire(row),
                  @catalog.target_preview_row_before_wire(row),
                  @catalog.target_preview_row_guard_cid(row),
                )
              })
            _ => None
          }
        },
      ),
    )
  }
  Ok({
    original: write,
    request,
    request_cid,
    describe: {
      operation: "salesforce:catalog:describe",
      verb: Get,
      path: describe_path,
      headers,
      response_headers: [],
      body: b"",
      max_request_bytes: 0,
      max_response_bytes: describe.max_bytes,
    },
    recheck_catalog: (response, use_cid) => {
      guard @catalog.refresh_named_catalog_http_observation(
          self.observation,
          resource,
          response.status,
          response.body,
          use_cid,
          describe,
          self.max_observation_bytes,
        )
        is Ok(current) else {
        return None
      }
      Some(@catalog.recheck_single_write_request(write, current) is Ok(_))
    },
    target,
    project: (row_preview_cid, response) => {
      guard @catalog.classify_single_write_observation(
          write,
          response.status,
          response.body,
          response_limits,
        )
        is Classified(typed) else {
        return None
      }
      @catalog.project_single_effect_outcome(
        typed,
        row_preview_cid,
        response_limits.max_bytes,
        response_limits.max_nodes,
        response_limits.max_depth,
      )
      .to_option()
      .map(@catalog.write_row_effect_projection_wire)
    },
  })
}

///|
let salesforce_effect_body_limits : @catalog.WriteBodyLimits = {
  max_bytes: 100000,
  max_nodes: 10000,
  max_depth: 16,
}

///|
let salesforce_effect_request_limits : @catalog.WriteRequestLimits = {
  max_path_bytes: 2048,
  max_target_bytes: 1024,
  max_body_bytes: 100000,
}

///|
let salesforce_effect_response_limits : @catalog.WriteCollectionResponseLimits = {
  max_bytes: 100000,
  max_nodes: 1000,
  max_depth: 16,
  max_rows: 1,
}

///|
let salesforce_effect_target_limits : @catalog.TargetObservationLimits = {
  max_bytes: 100000,
  max_nodes: 10000,
  max_depth: 16,
  max_identity_bytes: salesforce_published_identity_bytes,
}

///|
fn salesforce_effect_operation(
  kind : String,
  operation : @catalog.WriteOperation,
) -> Bool {
  match (kind, operation) {
    ("create", @catalog.WriteCreate)
    | ("update", @catalog.WriteUpdateById)
    | ("upsert", @catalog.WriteUpsertByExternalId(_)) => true
    _ => false
  }
}
