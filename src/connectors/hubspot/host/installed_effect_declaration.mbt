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
    @local.prepare_installed_http_relation_declaration(
      profile.connector_id,
      "hubspot",
      "hubspot/0.1",
      hubspot_relation_views(originals),
      fund,
      retain_preparation=true,
    ) {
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
  selection : @installed_effect.InstalledEffectMappingSelection,
  binding_units : Int32,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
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
    let binding : @installed_effect.InstalledEffectMutationBinding = {
      connector_id: profile.connector_id,
      origin,
      selection,
    }
    Ok({
      revision: "hubspot/0.1",
      site_scope: profile.portal_id,
      binding,
      describe,
      commit_policy: AccountDecision,
      target_read_recipes: [
        describe[0].recipe(),
        describe[1].recipe(),
        {
          resource: selection.resource,
          operation: "hubspot:objects:batch-read",
          max_request_bytes: read.max_request_bytes,
          max_response_bytes: properties.max_bytes,
          role: Target,
          input: None,
          capacity: target_capacity,
        },
        describe[1].recipe(),
      ],
      candidate: (value_wire, selector_wire, reserve) => {
        target_checks(selector_wire, reserve).bind(checks => {
          guard @installed_effect.installed_http_effect_value_cid(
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
            is Some(logical_cid) else {
            return Err(InvalidConfiguration)
          }
          Ok({ logical_cid, footprint, checks, })
        })
      },
      recovery: {
        site_binding_version: "actql-installed-hubspot-binding/0.1",
        generation_version: "actql-installed-hubspot-effect-generation/0.1",
        envelope_version: "actql-installed-hubspot-update-recovery/0.1",
        kind: "hubspot-update-requests",
        binding_fields: {
          "connectorId": Json(profile.connector_id),
          "origin": Json(origin),
          "portalId": Json(profile.portal_id),
        },
        writes: prepared.mappings.map(mapping => {
          "resource": Json(mapping.resource),
          "mappingRef": Json(mapping.execution.mapping_ref),
          "mappingCid": Json(mapping.execution.mapping_cid),
          "markerProperty": Json(mapping.shape.marker_field),
        }),
      },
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
        writes: [
          {
            operation: "hubspot:objects:batch-update",
            verb: Post,
            max_request_bytes: request.max_body_bytes,
            max_response_bytes: response.max_input_bytes,
            response: response_capacity,
          },
        ],
      },
      prepare: (row, reserve) => {
        guard reserve(capacity.retained_bytes, capacity.execution_bytes) else {
          return Err(ConfigurationCapacity)
        }
        match
          @catalog.prepare_registered_update_delivery(
            mapping.shape,
            mapping.execution,
            binding,
            profile.portal_id,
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
