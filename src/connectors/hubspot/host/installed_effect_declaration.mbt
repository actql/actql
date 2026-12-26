///|
fn hubspot_effect_declaration_issue(
  issue : @local.InstalledHttpSourceInstallationIssue,
) -> @installed_effect.InstalledHttpEffectDeclarationIssue {
  match issue {
    Limits => ConfigurationCapacity
    _ => InvalidConfiguration
  }
}

///|
fn hubspot_effect_field(value : @decode.Cursor) -> String? {
  @decode.text(value)
  .to_option()
  .filter(value => {
    !value.is_empty() &&
    value.length() <= 256 &&
    value.iter().all(unit => unit >= '\u{0020}' && unit != '\u{007f}')
  })
}

///|
pub fn installed_hubspot_update_declaration(
  effect : @decode.Cursor,
  source : @decode.Cursor,
  metadata : @decode.Cursor,
  origin : String,
  visible : (String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (@rows.RowDeclaration, Array[String])?,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  prepare_hubspot_update_declaration(
    effect, source, metadata, origin, visible, fund,
  ).map(prepared => {
    if prepared.mappings.is_empty() {
      None
    } else {
      Some(
        (
          prepared.declaration,
          prepared.mappings.map(mapping => {
            @catalog.execution_mapping_body(mapping.execution)
          }),
        ),
      )
    }
  })
}

///|
priv struct HubSpotUpdateMapping {
  resource : String
  shape : @installed_effect.InstalledLinkedEffectMapping
  catalog : @catalog.PropertyCatalog
  execution : @catalog.ExecutionMapping
}

///|
priv struct HubSpotUpdateDeclaration {
  profile : HubSpotInstalledProfile
  declaration : @rows.RowDeclaration
  mappings : Array[HubSpotUpdateMapping]
}

///|
fn prepare_hubspot_update_declaration(
  effect : @decode.Cursor,
  source : @decode.Cursor,
  metadata : @decode.Cursor,
  origin : String,
  visible : (String) -> Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  HubSpotUpdateDeclaration,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard @catalog.installed_update_source_reference(effect) is Ok(reference) &&
    @decode.lookup_original_field(effect, "writes") is Some(writes) &&
    @decode.array_length(writes) is Some(count) &&
    count <= 16 else {
    return Err(InvalidConfiguration)
  }
  let profile = match
    read_hubspot_source_profile(
      @local.installed_http_source_profile(source, origin_units=origin.length()),
    ) {
    Ok(profile) => profile
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  guard profile.connector_id == reference.connector_id else {
    return Err(InvalidConfiguration)
  }
  let originals = match load_hubspot_metadata(profile, metadata, origin, fund) {
    Ok(originals) => originals
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  let declaration = match
    hubspot_row_declaration(profile, hubspot_relation_views(originals), fund) {
    Ok(declaration) => declaration
    Err(issue) => return Err(hubspot_effect_declaration_issue(issue))
  }
  let limits : @catalog.MappingLimits = {
    max_properties: profile.metadata_limits.max_properties,
    max_fields: 100,
    max_name_bytes: 256,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 64,
  }
  guard @execution.preparation_array_representation(2L, count.to_int64(), false).bind(
      @execution.preparation_representation_cost,
    )
    is Some(bytes) &&
    fund(bytes, bytes) else {
    return Err(ConfigurationCapacity)
  }
  let mappings = Array(capacity=count)
  let seen = Array(capacity=count)
  for index in 0..<count {
    guard @decode.element_at(writes, index).bind(value => {
        @decode.closed_object(value, ["resource", "fields", "markerProperty"]).to_option()
      })
      is Some(write) &&
      @decode.nonempty_text_field(write, "resource") is Some(resource) &&
      !seen.contains(resource) &&
      originals.iter().find_first(original => original.resource == resource)
      is Some(original) &&
      @decode.lookup(write, "markerProperty").bind(hubspot_effect_field)
      is Some(marker) &&
      marker != "id" &&
      @decode.lookup(write, "fields") is Some(fields) &&
      @decode.array_length(fields) is Some(field_count) &&
      field_count > 0 &&
      field_count < limits.max_fields else {
      return Err(InvalidConfiguration)
    }
    seen.push(resource)
    let mut units = profile.connector_id.length().to_int64() +
      resource.length().to_int64() +
      declaration.manifest_entry_cid.length().to_int64()
    for field in 0..<field_count {
      guard @decode.element_at(fields, field).bind(hubspot_effect_field)
        is Some(name) &&
        name != marker &&
        name != "id" else {
        return Err(InvalidConfiguration)
      }
      units += name.length().to_int64()
    }
    guard @catalog.execution_mapping_construction_capacity(
        field_count, 0, units, limits,
      )
      is Some(capacity) &&
      fund(capacity.retained_bytes, capacity.execution_bytes) else {
      return Err(ConfigurationCapacity)
    }
    let names = Array::makei(field_count, index => {
      @decode.element_at(fields, index).bind(hubspot_effect_field).unwrap()
    })
    match
      @catalog.prepare_execution_mapping(
        original.catalog,
        profile.connector_id,
        declaration.manifest_entry_cid,
        resource,
        Update,
        names,
        [],
        limits,
      ) {
      Ok(mapping) =>
        if visible(resource) {
          mappings.push({
            resource,
            shape: {
              resource_type: original.catalog.object_type,
              marker_field: marker,
            },
            catalog: original.catalog,
            execution: mapping,
          })
        }
      Err(BudgetExceeded) => return Err(ConfigurationCapacity)
      Err(_) => return Err(InvalidConfiguration)
    }
  }
  Ok({ profile, declaration, mappings, })
}

///|
pub fn installed_hubspot_update_delivery_codec(
  effect : @decode.Cursor,
  source : @decode.Cursor,
  metadata : @decode.Cursor,
  origin : String,
  selection : @installed_effect.InstalledLinkedEffectMember,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledLinkedEffectDeliveryCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  prepare_hubspot_update_declaration(
    effect,
    source,
    metadata,
    origin,
    _ => true,
    fund,
  ).bind(prepared => {
    guard prepared.mappings
      .iter()
      .find_first(mapping => {
        mapping.execution.mapping_ref == selection.mapping_ref &&
        mapping.execution.mapping_cid == selection.mapping_cid &&
        mapping.resource == selection.resource
      })
      is Some(mapping) else {
      return Err(InvalidConfiguration)
    }
    let profile = prepared.profile
    let original = @local.installed_http_source_profile(
      source,
      origin_units=origin.length(),
    )
    guard @catalog.installed_update_source_reference(effect) is Ok(reference) &&
      @catalog.read_installed_update_site_reference(reference, source)
      is Ok(site) else {
      return Err(InvalidConfiguration)
    }
    let properties = profile.metadata_limits
    let body : @catalog.WriteBodyLimits = {
      max_input_bytes: 8192,
      max_nodes: 2000,
      max_depth: 24,
      max_fields: 100,
      max_name_bytes: 256,
      max_value_nodes: 2000,
      max_value_text_bytes: 8192,
      max_comparison_work: 20000,
      max_output_bytes: 8192,
      max_output_nodes: 2000,
      max_output_depth: 24,
    }
    let request : @catalog.RecordRequestLimits = {
      max_rows: 100,
      max_properties: properties.max_properties,
      max_trace_bytes: 128,
      max_body_bytes: 20000,
      max_body_nodes: 3000,
      max_body_depth: 24,
    }
    let response : @source.ParseLimits = {
      max_input_bytes: properties.max_bytes,
      max_nodes: properties.max_nodes,
      max_depth: properties.max_depth,
    }
    let read : @catalog.RecordReadLimits = {
      max_rows: 1,
      max_properties: properties.max_properties,
      max_columns: profile.max_columns,
      max_request_bytes: 20000,
      max_request_nodes: 3000,
      max_request_depth: 24,
    }
    let fields = @catalog.execution_mapping_fields(mapping.execution)
    let mut field_units = 0
    for field in fields {
      field_units += field.length()
    }
    let binding_units = 12 * 71 +
      1024 +
      mapping.shape.resource_type.length() +
      origin.length() +
      profile.portal_id.length() +
      profile.connector_id.length() +
      selection.resource.length() +
      selection.mapping_ref.length() +
      selection.mapping_cid.length() +
      field_units
    guard @catalog.effect_request_construction_capacity(
        body,
        request,
        read,
        fields.length(),
        field_units,
        binding_units,
      )
      is Some(capacity) else {
      return Err(ConfigurationCapacity)
    }
    guard @catalog.effect_response_construction_capacity(
        response.max_input_bytes,
        response.max_nodes,
        response.max_depth,
      )
      is Some(response_capacity) &&
      @catalog.effect_finalization_construction_capacity(
        body,
        request,
        read,
        fields.length(),
        field_units,
        binding_units,
      )
      is Some(finalization) else {
      return Err(ConfigurationCapacity)
    }
    let (describe, target_checks, target_capacity) = match
      hubspot_update_read_operations(
        original,
        profile,
        mapping,
        selection,
        site.read_resources,
        body,
        read,
        fields,
        field_units,
        binding_units,
        capacity,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @installed_effect.installed_http_effect_value_cid({
        "origin": Json(origin),
        "portalId": Json(profile.portal_id),
        "objectType": Json(mapping.shape.resource_type),
      })
      is Some(boundary) &&
      @installed_effect.installed_opaque_row_effect_footprint(
        "hubspot",
        selection.resource,
        "object",
        boundary,
        "id",
      )
      is Some(footprint) else {
      return Err(InvalidConfiguration)
    }
    Ok({
      revision: "hubspot/0.1",
      describe,
      target_read_recipes: [
        hubspot_update_read_recipe(describe[0]),
        hubspot_update_read_recipe(describe[1]),
        {
          operation: "hubspot:objects:batch-read",
          max_request_bytes: read.max_request_bytes,
          max_response_bytes: properties.max_bytes,
          checks_target: true,
        },
        hubspot_update_read_recipe(describe[1]),
      ],
      logical_cid: (value_wire, selector_wire) => {
        @installed_effect.installed_http_effect_value_cid(
          @catalog.registered_update_logical_value(
            mapping.shape,
            selection,
            profile.connector_id,
            origin,
            profile.portal_id,
            value_wire,
            selector_wire,
          ),
        )
      },
      footprint,
      recovery_binding: (
        context_cid,
        runtime_cid,
        metadata_cid,
        site,
        environment_cid,
      ) => {
        hubspot_update_recovery_binding(
          profile,
          origin,
          prepared.mappings,
          context_cid,
          runtime_cid,
          metadata_cid,
          site,
          environment_cid,
        )
      },
      recovery_envelope: (binding, descriptor, requests) => {
        "version": "actql-installed-hubspot-update-recovery/0.1",
        "binding": binding,
        "member": descriptor,
        "requests": Json::array(requests),
      },
      target_checks,
      recipe: {
        operation: "hubspot:objects:batch-update",
        max_rows: request.max_rows,
        max_recovery_bytes: 1000000,
        row_input: {
          max_input_bytes: body.max_input_bytes,
          max_nodes: body.max_nodes,
          max_depth: body.max_depth,
        },
        request: capacity,
        finalization,
        target: target_capacity,
        response: response_capacity,
        max_request_bytes: request.max_body_bytes,
        max_response_bytes: response.max_input_bytes,
        max_target_request_bytes: read.max_request_bytes,
        metadata_units: binding_units.to_int64(),
      },
      prepare: (row, reserve) => {
        guard row.resource == selection.resource &&
          row.connector_id == profile.connector_id &&
          row.origin == origin &&
          row.site_scope == profile.portal_id else {
          return Err(InvalidConfiguration)
        }
        guard reserve(capacity.retained_bytes, capacity.execution_bytes) else {
          return Err(ConfigurationCapacity)
        }
        match
          @catalog.prepare_registered_update_delivery(
            mapping.shape,
            mapping.execution,
            row,
            body,
            request,
            response,
          ) {
          Some(delivery) => Ok(delivery)
          None => Err(InvalidConfiguration)
        }
      },
    })
  })
}

///|
fn hubspot_update_recovery_binding(
  profile : HubSpotInstalledProfile,
  origin : String,
  mappings : Array[HubSpotUpdateMapping],
  context_cid : String,
  runtime_cid : String,
  metadata_cid : String,
  site : Json,
  environment_cid : String,
) -> Json? {
  guard @installed_effect.installed_http_effect_value_cid({
      "version": "actql-installed-hubspot-binding/0.1",
      "contextCid": Json(context_cid),
      "runtimeBundleCid": Json(runtime_cid),
      "metadataCid": Json(metadata_cid),
      "site": site,
    })
    is Some(binding_cid) else {
    return None
  }
  let writes : Array[Json] = mappings.map(mapping => {
    "resource": Json(mapping.resource),
    "mappingRef": Json(mapping.execution.mapping_ref),
    "mappingCid": Json(mapping.execution.mapping_cid),
    "markerProperty": Json(mapping.shape.marker_field),
  })
  guard @installed_effect.installed_http_effect_value_cid({
      "version": "actql-installed-hubspot-effect-generation/0.1",
      "siteBindingCid": Json(binding_cid),
      "environmentCid": Json(environment_cid),
      "writes": Json::array(writes),
    })
    is Some(generation_cid) else {
    return None
  }
  Some({
    "connectorId": Json(profile.connector_id),
    "origin": Json(origin),
    "portalId": Json(profile.portal_id),
    "siteBindingCid": Json(binding_cid),
    "generationCid": Json(generation_cid),
  })
}
