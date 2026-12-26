///|
fn hubspot_update_page_limits(
  original : @local.InstalledHttpSourceProfile,
  profile : HubSpotInstalledProfile,
) -> (@catalog.ObjectPageLimits, @source.ParseLimits)? {
  guard original.dimensions is Some(dimensions) else { return None }
  let (cursor, bytes, nodes, depth) = match original.reader_defaults() {
    Some(policy) =>
      (
        policy.limits.cursor_bytes.to_int(),
        policy.limits.wire_bytes,
        policy.limits.wire_nodes,
        policy.limits.wire_depth,
      )
    None => {
      guard original.list_limits(hubspot_metadata_limit_fields) is Ok(fields) &&
        @local.installed_http_source_positive_int(fields, "maxCursorBytes")
        is Some(cursor) &&
        @local.installed_http_source_positive_int(fields, "maxRowsWireBytes")
        is Some(bytes) &&
        @local.installed_http_source_positive_int(fields, "maxRowsWireNodes")
        is Some(nodes) &&
        @local.installed_http_source_positive_int(fields, "maxRowsWireDepth")
        is Some(depth) else {
        return None
      }
      (cursor, bytes, nodes, depth)
    }
  }
  Some(
    (
      {
        max_bytes: dimensions.response_bytes,
        max_nodes: dimensions.response_nodes,
        max_depth: dimensions.response_depth,
        max_rows: 1,
        max_columns: profile.max_columns,
        max_cursor_units: cursor,
        max_value_nodes: dimensions.value_nodes,
        max_value_text_bytes: dimensions.value_text_bytes,
      },
      { max_input_bytes: bytes, max_nodes: nodes, max_depth: depth, },
    ),
  )
}

///|
fn hubspot_update_target_observation(
  target : @catalog.RecordReadRequest,
  response : @http.Response,
  page : @catalog.ObjectPageLimits,
  limits : @source.ParseLimits,
  portal_id : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
) -> @installed_effect.InstalledEffectTargetObservation? {
  guard hubspot_update_read_accepted(response) &&
    @catalog.project_record_read_observation(
      target,
      response.body,
      page,
      limits.max_input_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(observation) else {
    return None
  }
  let wire = @catalog.record_read_observation_wire(observation)
  guard @installed_effect.installed_http_effect_value_cid({
      "portalId": Json(portal_id),
      "objectType": Json(@catalog.record_read_request_object_type(target)),
      "mappingCid": Json(selection.mapping_cid),
      "mappingRef": Json(selection.mapping_ref),
      "wire": Json(wire),
    })
    is Some(version) &&
    @source.parse_json(wire, limits) is Ok(value) else {
    return None
  }
  try {
    guard @identity.from_source(
        value,
        limits.max_nodes,
        limits.max_depth,
        limits.max_input_bytes,
        data_keys=true,
      )
      is Array(rows) &&
      @identity.array_count(rows) == 1 &&
      @identity.array_at(rows, 0).bind(row => {
        @identity.object_field(row, "properties")
      })
      is Some(before) else {
      return None
    }
    Some(
      Before(
        @identity.stringify_value(
          before,
          limits.max_input_bytes,
          limits.max_nodes,
          limits.max_depth,
        ),
        version,
      ),
    )
  } catch {
    _ => None
  }
}

///|
fn hubspot_update_read_accepted(response : @http.Response) -> Bool {
  response.accepted && response.status >= 200 && response.status < 300
}

///|
fn hubspot_update_read_recipe(
  read : @installed_effect.InstalledEffectMutationRead,
) -> @installed_effect.InstalledEffectMutationReadRecipe {
  {
    operation: read.request.operation,
    max_request_bytes: read.request.max_request_bytes,
    max_response_bytes: read.request.max_response_bytes,
    checks_target: read.checks_target,
  }
}

///|
fn hubspot_update_read_operations(
  original : @local.InstalledHttpSourceProfile,
  profile : HubSpotInstalledProfile,
  mapping : HubSpotUpdateMapping,
  selection : @installed_effect.InstalledEffectMappingSelection,
  resources : (String, String),
  body : @catalog.WriteBodyLimits,
  read : @catalog.RecordReadLimits,
  fields : Array[String],
  field_units : Int32,
  binding_units : Int32,
  request_capacity : @execution.ExecutionCapacity,
) -> Result[
  (
    FixedArray[@installed_effect.InstalledEffectMutationRead],
    (String, (Int64, Int64) -> Bool) -> Result[
      FixedArray[@installed_effect.InstalledEffectMutationRead],
      @installed_effect.InstalledHttpEffectDeclarationIssue,
    ],
    @execution.ExecutionCapacity,
  ),
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let metadata = profile.metadata_limits
  let catalog = mapping.catalog
  guard @local.installed_http_source_route_component(
      original,
      catalog.object_type,
    )
    is Ok(segment) &&
    hubspot_update_page_limits(original, profile) is Some((page, output)) &&
    @catalog.effect_account_construction_capacity(
      metadata.max_bytes,
      profile.portal_id.length(),
      metadata.max_bytes,
      metadata.max_nodes,
      metadata.max_depth,
    )
    is Some(account_capacity) &&
    @catalog.effect_metadata_construction_capacity(
      metadata.max_bytes,
      catalog.object_type.length(),
      metadata,
    )
    is Some(properties_capacity) &&
    @catalog.effect_target_construction_capacity(
      page,
      output,
      fields.length(),
      field_units,
      binding_units,
    )
    is Some(target_capacity) else {
    return Err(ConfigurationCapacity)
  }
  let account : @installed_effect.InstalledEffectMutationRead = {
    resource: resources.0,
    checks_target: false,
    request: {
      operation: "hubspot:account:details",
      verb: Get,
      path: @catalog.account_details_http_read_path(),
      headers: hubspot_read_headers(),
      response_headers: [],
      body: b"",
      max_request_bytes: @http.CREDENTIAL_MAX_REQUEST_BYTES,
      max_response_bytes: metadata.max_bytes,
    },
    capacity: account_capacity,
    project: response => {
      guard hubspot_update_read_accepted(response) &&
        @catalog.project_account_identity(
          response.body,
          hubspot_account_parse_limits(profile),
        )
        is Ok(account) &&
        @catalog.recheck_account_identity(account, profile.portal_id) is Ok(_) else {
        return None
      }
      Some(Verified)
    },
  }
  let properties : @installed_effect.InstalledEffectMutationRead = {
    resource: resources.1,
    checks_target: false,
    request: {
      operation: "hubspot:properties:read",
      verb: Get,
      path: @catalog.object_properties_http_read_path(segment),
      headers: hubspot_read_headers(),
      response_headers: [],
      body: b"",
      max_request_bytes: @http.CREDENTIAL_MAX_REQUEST_BYTES,
      max_response_bytes: metadata.max_bytes,
    },
    capacity: properties_capacity,
    project: response => {
      guard hubspot_update_read_accepted(response) &&
        @catalog.project_properties(
          response.body,
          catalog.object_type,
          metadata,
        )
        is Ok(observed) &&
        @catalog.recheck_property_catalog(
          catalog,
          observed,
          metadata.max_properties,
        )
        is Ok(_) else {
        return None
      }
      Some(Verified)
    },
  }
  Ok(
    (
      [account, properties],
      (selector, fund) => {
        guard fund(
          request_capacity.retained_bytes,
          request_capacity.execution_bytes,
        ) else {
          return Err(ConfigurationCapacity)
        }
        guard @catalog.prepare_record_target(
            catalog,
            "id",
            @utf8.encode(selector),
            body,
          )
          is Ok(target) &&
          @catalog.prepare_record_read_request(catalog, [target], fields, read)
          is Ok(target) else {
          return Err(InvalidConfiguration)
        }
        let target_read : @installed_effect.InstalledEffectMutationRead = {
          resource: selection.resource,
          checks_target: true,
          request: {
            operation: "hubspot:objects:batch-read",
            verb: Post,
            path: @catalog.object_batch_read_http_read_path(segment),
            headers: hubspot_read_headers(),
            response_headers: [],
            body: @utf8.encode(@catalog.record_read_request_body(target)),
            max_request_bytes: read.max_request_bytes,
            max_response_bytes: metadata.max_bytes,
          },
          capacity: target_capacity,
          project: response => {
            hubspot_update_target_observation(
              target,
              response,
              page,
              output,
              profile.portal_id,
              selection,
            )
          },
        }
        Ok([account, properties, target_read, properties])
      },
      target_capacity,
    ),
  )
}
