///|
/// Restore the selected write from the same adopted Catalog and Mapping used
/// by Check. This codec describes only the provider's physical operations.
pub fn installed_salesforce_effect_mutation(
  input : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  environment : @environment.WireEnvironment,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  delivery : @installed_effect.InstalledEffectMutationDeliveryLimits,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let (restored, _) = match verified_salesforce_effect_publication(input) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard restored.mapping(selection.mapping_ref, selection.mapping_cid)
    is Some(mapping) &&
    effect_environment_contains(
      environment,
      @environment.ConnectorCatalogs,
      restored.declaration.declaration.catalog,
    ) &&
    effect_environment_contains(
      environment,
      @environment.MappingContracts,
      mapping.body,
    ) else {
    return Err(InvalidConfiguration)
  }
  restored.write_mutation_codec(
    input.site,
    input.connector_id,
    kind,
    selection,
    delivery.binding_units,
  )
}

///|
fn SalesforceEffectPublication::write_mutation_codec(
  restored : Self,
  site : @installed_effect.InstalledHttpEffectPublishedSite,
  connector_id : String,
  kind : String,
  selection : @installed_effect.InstalledEffectMappingSelection,
  binding_units : Int32,
) -> Result[
  @installed_effect.InstalledEffectMutationCodec,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  guard restored.mapping(selection.mapping_ref, selection.mapping_cid)
    is Some(mapping) &&
    mapping.resource == selection.resource &&
    salesforce_effect_operation(kind, mapping.operation) &&
    restored.observation.binding is @catalog.SiteCatalog(binding) &&
    site.fields.get("apiVersion").bind(value => @decode.text(value).to_option())
    is Some(api_version) &&
    @catalog.prepare_catalog_http_endpoint(api_version) is Some(endpoint) &&
    @catalog.catalog_http_path(endpoint, Some(selection.resource))
    is Some(describe_path) &&
    restored.prepare_record_projection(binding, mapping) is Ok(projection) else {
    return Err(InvalidConfiguration)
  }
  let fields = mapping.fields
  let field_units = fields
    .iter()
    .fold(init=0, (units, field) => units + field.length())
  let body = salesforce_effect_body_limits
  let request = salesforce_effect_request_limits
  let response = salesforce_effect_response_limits
  let target = salesforce_effect_target_limits
  let resource = selection.resource
  guard effect_request_construction_capacity(
      body,
      request,
      fields.length(),
      field_units,
      api_version.length(),
      resource.length(),
    )
    is Some(request_capacity) &&
    effect_target_construction_capacity(target, fields.length())
    is Some(target_capacity) &&
    effect_response_construction_capacity(
      response,
      salesforce_published_identity_bytes,
      fields.length(),
    )
    is Some(response_capacity) &&
    named_describe_construction_capacity(
      restored.describe_limits,
      restored.max_observation_bytes,
      binding_units,
      resource.length(),
    )
    is Some(describe_maximum) &&
    @execution.json_source_preflight_capacity(
      restored.describe_limits.max_bytes,
    )
    is Some(describe_preflight) else {
    return Err(ConfigurationCapacity)
  }
  let describe : @installed_effect.InstalledEffectMutationRead = {
    resource,
    role: Metadata,
    input: Some({
      maximum: describe_maximum,
      measure: body => {
        // A rejected lexical scan cannot justify a smaller parse. The
        // original grammar and projection remain authoritative in either case.
        guard named_describe_response_geometry(body, restored.describe_limits)
          is Some(geometry) else {
          return Some(describe_maximum)
        }
        sf_effect_describe_input_capacity(
          restored.describe_limits,
          restored.max_observation_bytes,
          binding_units,
          resource.length(),
          body.length(),
          Some(geometry),
        )
      },
    }),
    request: {
      operation: "salesforce:catalog:describe",
      verb: Get,
      path: describe_path,
      headers: [("accept", "application/json")],
      response_headers: [],
      body: b"",
      max_request_bytes: 0,
      max_response_bytes: restored.describe_limits.max_bytes,
    },
    capacity: describe_preflight,
    project: receipt => {
      let response = receipt.response
      guard @catalog.refresh_named_catalog_http_observation(
          restored.observation,
          resource,
          response.status,
          response.body,
          receipt.use_cid,
          restored.describe_limits,
          restored.max_observation_bytes,
        )
        is Ok(current) else {
        return None
      }
      match @catalog.recheck_write_projection(projection, current) {
        Ok(_) => Some(Verified)
        Err(Requirement(ResourceNotCreateable | ResourceNotUpdateable))
        | Err(Requirement(FieldNotCreateable(_) | FieldNotUpdateable(_))) =>
          Some(WriteDenied)
        Err(_) => None
      }
    },
  }
  let observe_recipe : @installed_effect.InstalledEffectMutationReadRecipe = {
    resource,
    operation: @catalog.target_observation_grant_operation,
    max_request_bytes: 0,
    max_response_bytes: target.max_bytes,
    role: if kind == "upsert" {
      TargetOrNotFound
    } else {
      Target
    },
    input: None,
    capacity: target_capacity,
  }
  let checks : FixedArray[@installed_effect.InstalledEffectMutationReadRecipe] = if kind ==
    "create" {
    []
  } else {
    [observe_recipe]
  }
  let prepare = (value, selector, reserve) => {
    restored.prepare_record_request(
      selection.mapping_ref,
      selection.mapping_cid,
      resource,
      kind,
      api_version,
      value,
      selector,
      capacity => reserve(capacity.retained_bytes, capacity.execution_bytes),
    )
  }
  Ok({
    revision: connector_revision,
    site_scope: binding.org_id,
    binding: { connector_id, origin: site.original.origin, selection, },
    describe: [describe],
    commit_policy: AccountDecision,
    target_read_recipes: checks,
    recipe: {
      operation: @catalog.write_grant_operation(mapping.operation),
      max_rows: salesforce_published_max_rows,
      max_recovery_bytes: restored.max_observation_bytes,
      row_input: {
        max_input_bytes: body.max_bytes,
        max_nodes: body.max_nodes,
        max_depth: body.max_depth,
      },
      request: request_capacity,
      finalization: request_capacity,
      target: target_capacity,
      writes: [
        {
          operation: @catalog.write_grant_operation(mapping.operation),
          verb: if kind == "create" {
            Post
          } else {
            Patch
          },
          max_request_bytes: request.max_body_bytes,
          max_response_bytes: response.max_bytes,
          response: response_capacity,
        },
      ],
    },
    recovery: {
      kind: "salesforce-record-requests",
      site_binding_version: "actql-installed-salesforce-binding/0.1",
      generation_version: "actql-installed-salesforce-effect-generation/0.1",
      envelope_version: "actql-installed-salesforce-record-recovery/0.1",
      binding_fields: {
        "connectorId": Json(connector_id),
        "origin": Json(site.original.origin),
        "orgId": Json(binding.org_id),
        "apiVersion": Json(api_version),
      },
      writes: restored.mappings.map(mapping => {
        "resource": Json(mapping.resource),
        "mappingRef": Json(mapping.mapping_ref),
        "mappingCid": Json(mapping.mapping_cid),
      }),
    },
    candidate: (value, selector, reserve) => {
      prepare(value, selector, reserve).bind(planned => {
        guard reserve(
          target_capacity.retained_bytes,
          target_capacity.execution_bytes,
        ) else {
          return Err(ConfigurationCapacity)
        }
        guard published_salesforce_member_footprint([planned])
          is Some(footprint) else {
          return Err(InvalidConfiguration)
        }
        let reads : FixedArray[@installed_effect.InstalledEffectMutationRead] = match
          planned.target {
          None => []
          Some((request, project)) =>
            [
              {
                resource,
                role: match
                  @catalog.registered_missing_target_read(
                    planned.request.operation,
                    planned.request.path,
                  ) {
                  Some(read) if read.operation == request.operation &&
                    read.path == request.path => TargetOrNotFound
                  _ => Target
                },
                input: None,
                request,
                capacity: target_capacity,
                project: receipt => {
                  match project(receipt.response) {
                    Some(Existing(_, before, version)) =>
                      Some(Before(before, version, None))
                    Some(Absent) => Some(Absent(None))
                    None => None
                  }
                },
              },
            ]
        }
        Ok({ logical_cid: planned.request_cid, footprint, checks: reads, })
      })
    },
    prepare: (row, reserve) => {
      prepare(row.value_wire, row.selector_wire, reserve).map(planned => {
        original: {
          logical_cid: planned.request_cid,
          request_cid: planned.request_cid,
          body: @catalog.single_write_request_body(planned.original),
        },
        recovery_wire: row.dispatch_key_cid + "/" + planned.request_cid,
        request: planned.request,
        project: (identity, reply) => {
          (planned.project)(identity, reply).bind(wire => {
            Some(@json.parse(wire)) catch {
              _ => None
            }
          })
        },
      })
    },
  })
}
