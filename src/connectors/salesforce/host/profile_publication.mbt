///|
let salesforce_publication_describe_limits : @catalog.DescribeLimits = {
  max_bytes: 4000000,
  max_nodes: 400000,
  max_depth: 32,
  max_fields: 1000,
  max_name_units: 200000,
}

///|
let salesforce_publication_observation_bytes : Int32 = 8000000

///|
pub fn publish_installed_salesforce_profile(
  input : @local.InstalledHttpProfilePublicationInput,
) -> Result[@local.InstalledHttpProfilePublication, String] {
  let invalid = if input.effect {
    "InvalidInstalledEffectProfile"
  } else {
    "InvalidInstalledSourceProfile"
  }
  let field = name => @decode.nonempty_text_field(input.site_fields, name)
  let credential = input.site.credential
  let classify = resource => {
    if input.effect {
      @environment.Unknown
    } else {
      input.site.resource_classification(resource)
    }
  }
  guard field("orgId") is Some(org_id) &&
    field("connectionRevision") is Some(revision) &&
    field("apiVersion").bind(@catalog.prepare_catalog_http_endpoint)
    is Some(endpoint) &&
    installed_salesforce_site(
      credential.namespace_id,
      input.principal,
      credential.environment,
      revision,
      org_id,
      credential.site_key,
      credential.site_generation,
      input.site.origin,
      classify~,
    )
    is Ok(site) else {
    return Err("InvalidInstalledPublicationSite")
  }
  let command = match
    (
      @decode.field(input.site_fields, "cliAlias"),
      @decode.field(input.site_fields, "cliUsername"),
    ) {
    (Missing, Missing) => None
    (Present(cli_alias), Present(username)) => {
      guard @decode.text(cli_alias) is Ok(cli_alias) &&
        @decode.text(username) is Ok(username) &&
        salesforce_query_command_credential(site, cli_alias, username)
        is Some(command) else {
        return Err("InvalidInstalledPublicationSite")
      }
      Some(command)
    }
    _ => return Err("InvalidInstalledPublicationSite")
  }
  let resources = []
  let writes = []
  let declaration_limits : @catalog.DeclarationLimits = if input.effect {
    guard @decode.lookup_original_field(input.profile, "writes") is Some(wire) &&
      salesforce_catalog_effect_writes(wire) &&
      @decode.elements(wire) is Ok(entries) else {
      return Err(invalid)
    }
    for entry in entries {
      let (resource, write) = effect_publication_write(entry) catch {
        _ => return Err(invalid)
      }
      guard !writes.contains((resource, write)) else { return Err(invalid) }
      writes.push((resource, write))
      if !resources.contains(resource) {
        resources.push(resource)
      }
    }
    { max_bytes: 4000000, max_nodes: 400000, max_depth: 64, }
  } else {
    let profile = @local.installed_http_source_profile(
      input.profile,
      origin_units=input.site.origin.length(),
    )
    guard salesforce_query_profile(profile) is Ok((fields, _)) &&
      @decode.lookup(fields, "resources") is Some(wire) &&
      profile.dimensions is Some(size) else {
      return Err(invalid)
    }
    if @decode.lookup_original_field(input.profile, "metadataResources")
      is Some(metadata) &&
      @decode.object_length(metadata) != Some(0) {
      return Err(invalid)
    }
    let names = effect_publication_texts(wire) catch {
      _ => return Err(invalid)
    }
    guard !names.is_empty() else { return Err(invalid) }
    resources.append(names)
    {
      max_bytes: size.declaration_bytes,
      max_nodes: size.declaration_nodes,
      max_depth: 64,
    }
  }
  let seen : Set[String] = Set([])
  let reads = []
  for resource in resources {
    guard !seen.contains(resource) &&
      @catalog.catalog_http_path(endpoint, Some(resource)) is Some(path) else {
      return Err(invalid)
    }
    seen.insert(resource)
    reads.push(@local.InstalledHttpProfilePublicationRead::{
      resource,
      request: {
        operation: "salesforce:catalog:describe",
        verb: Get,
        path,
        headers: [("accept", "application/json")],
        response_headers: [],
        body: b"",
        max_request_bytes: 0,
        max_response_bytes: salesforce_publication_describe_limits.max_bytes,
      },
    })
  }
  Ok({
    connection: "salesforce:" + org_id,
    revision: connector_revision,
    command,
    reads: FixedArray::from_array(reads),
    max_retained_response_bytes: salesforce_publication_observation_bytes.to_int64(),
    observe: (occurrence, receipts) => {
      observe_salesforce_profile_publication(
        site,
        input.connector_id,
        resources,
        writes,
        declaration_limits,
        occurrence,
        receipts,
      )
    },
  })
}

///|
fn observe_salesforce_profile_publication(
  site : InstalledSalesforceSite,
  connector_id : String,
  resources : Array[String],
  writes : Array[(String, @catalog.ExecutionWrite)],
  declaration_limits : @catalog.DeclarationLimits,
  occurrence : @local.InstalledHttpProfilePublicationOccurrence,
  receipts : FixedArray[@http.Receipt],
) -> Result[@local.InstalledHttpProfilePublicationGeneration, String] {
  let unavailable = "InstalledSourcePublicationUnavailable"
  let limits = salesforce_publication_describe_limits
  let max_observation_bytes = salesforce_publication_observation_bytes
  guard receipts.length() == resources.length() &&
    @catalog.begin_named_catalog_sync(resources) is Ok(sync) else {
    return Err(unavailable)
  }
  let uses = []
  let hashes = []
  let bodies = []
  let described = []
  let outcomes = []
  let states = []
  for index, name in resources {
    let receipt = receipts[index]
    let response = receipt.response
    match
      @catalog.accept_catalog_http_describe(
        sync,
        name,
        response.accepted && response.status == 200,
        response.status,
        response.body,
        limits,
        RecordUnavailable,
      ) {
      Ok(_) | Err(Sync(Describe(_))) => ()
      Err(_) => return Err(unavailable)
    }
    let (outcome, state) = match @catalog.catalog_sync_outcome(sync, name) {
      Some(Described(_)) => {
        described.push(name)
        (1, "described")
      }
      Some(Unavailable(PermissionDenied)) => (2, "permission_denied")
      Some(Unavailable(RateLimited)) => (3, "rate_limited")
      Some(Unavailable(ProviderUnavailable)) => (4, "provider_unavailable")
      Some(Unavailable(TransportInterrupted)) => (5, "transport_interrupted")
      Some(Unavailable(InvalidMetadata)) => (6, "invalid_metadata")
      Some(Unavailable(Cancelled)) => (7, "cancelled")
      Some(Unavailable(NotFound)) => (8, "not_found")
      _ => return Err(unavailable)
    }
    outcomes.push(outcome)
    states.push(
      Json::object({ "name": Json::string(name), "state": Json::string(state) }),
    )
    uses.push(receipt.use_cid)
    hashes.push(@catalog.catalog_response_sha256(response.body))
    bodies.push(@base64.encode(response.body))
  }
  let binding = installed_salesforce_catalog_binding(
    site,
    occurrence.run_invocation_cid,
    occurrence.dispatch_request_cid,
    occurrence.occurrence,
  )
  guard @catalog.finish_catalog_sync(sync) is Ok(_) &&
    @catalog.prepare_catalog_observation(
      sync,
      binding,
      "",
      uses.map(value => Some(value)),
      hashes.map(value => Some(value)),
      max_observation_bytes,
    )
    is Ok(observation) &&
    @catalog.salesforce_implementation(connector_revision)
    is Some(implementation) &&
    @catalog.generate_static_declaration(
      observation,
      binding,
      implementation,
      connector_id,
      described,
      declaration_limits,
      classify=site.classify,
    )
    is Ok(declaration) &&
    salesforce_row_declaration(declaration) is Ok(rows) else {
    return Err(unavailable)
  }
  let observation_wire = @catalog.catalog_observation_json(observation)
  let observation_json = @json.parse(observation_wire) catch {
    _ => return Err(unavailable)
  }
  guard observation_json is Object(fields) &&
    fields.get("binding") is Some(binding) else {
    return Err(unavailable)
  }
  let observation_cid = @catalog.catalog_observation_identity(observation)
  let evidence : Json = {
    "version": "actql-salesforce-named-evidence/0.1",
    "names": Json::array(resources.map(Json::string)),
    "outcomes": Json::array(
      outcomes.map(value => Json::number(value.to_double())),
    ),
    "describeBodyBase64": Json::array(bodies.map(Json::string)),
    "describeUseCids": Json::array(uses.map(Json::string)),
    "describeResponseSha256": Json::array(hashes.map(Json::string)),
    "describeLimits": {
      "maxBytes": Json::number(limits.max_bytes.to_double()),
      "maxNodes": Json::number(limits.max_nodes.to_double()),
      "maxDepth": Json::number(limits.max_depth.to_double()),
      "maxFields": Json::number(limits.max_fields.to_double()),
      "maxNameUnits": Json::number(limits.max_name_units.to_double()),
    },
    "maxObservationBytes": Json::number(max_observation_bytes.to_double()),
    "observationJson": Json::string(observation_wire),
  }
  let source : Json = {
    "version": "actql-salesforce-publication/0.1",
    "complete": false,
    "binding": binding,
    "connector_id": Json::string(connector_id),
    "catalog_cid": Json::string(declaration.catalog_cid),
    "observation_cid": Json::string(observation_cid),
    "resources": Json::array(resources.map(Json::string)),
    "resource_states": Json::array(states),
    "evidence": evidence,
  }
  let entries : Array[Json] = []
  let summaries : Array[Json] = []
  let mapping_bodies = []
  for pair in writes {
    let (resource, write) = pair
    guard @catalog.prepare_execution_mapping(declaration, resource, write, {
        max_bytes: 400000,
        max_nodes: 40000,
        max_depth: 64,
      })
      is Ok(mapping) else {
      return Err("RowSourceMappingInvalidSpecification")
    }
    let (kind, write) = salesforce_publication_write_json(resource, write)
    entries.push({
      "mapping_cid": Json::string(mapping.mapping_cid),
      "mapping_ref": Json::string(mapping.mapping_ref),
      "write": write,
    })
    summaries.push({
      "resource": Json::string(resource),
      "kind": Json::string(kind),
      "mappingCid": Json::string(mapping.mapping_cid),
      "mappingRef": Json::string(mapping.mapping_ref),
    })
    mapping_bodies.push(mapping.body)
  }
  Ok({
    declaration: rows,
    mappings: mapping_bodies,
    seal: environment => {
      let record : Json = match environment {
        Some(cid) if !entries.is_empty() =>
          {
            "environment_cid": Json::string(cid),
            "mappings": Json::array(entries),
            "source": source,
            "version": "actql-salesforce-effect-publication/0.1",
          }
        None if entries.is_empty() => source
        _ => return Err(unavailable)
      }
      let original = @utf8.encode(record.stringify())
      guard original.length() <= 16000000 else { return Err(unavailable) }
      let generation = "sha256:" + @sha.hex(original)
      let document : Json = match environment {
        Some(cid) =>
          {
            "generationCid": Json::string(generation),
            "environmentCid": Json::string(cid),
            "mappings": Json::array(summaries),
          }
        None => {
          let (schemas, capabilities) = @rows.row_declaration_evidence_members(
            rows,
          ) catch {
            _ => return Err(unavailable)
          }
          {
            "generationCid": Json::string(generation),
            "declared": {
              "catalog_cid": Json::string(declaration.catalog_cid),
              "catalog": Json::string(declaration.catalog),
              "source_views": Json::array(
                declaration.view_bodies.map(Json::string),
              ),
              "contracts": Json::array(declaration.contracts.map(Json::string)),
              "manifest_entry": Json::string(declaration.manifest_entry),
              "evidence_schemas": Json::array(schemas.map(Json::string)),
              "evidence_capabilities": Json::array(
                capabilities.map(Json::string),
              ),
              "observationCid": Json::string(observation_cid),
              "evidence": evidence,
            },
          }
        }
      }
      Ok({ original, document, })
    },
  })
}

///|
fn salesforce_publication_write_json(
  resource : String,
  write : @catalog.ExecutionWrite,
) -> (String, Json) {
  let (kind, fields) = match write {
    UpdateById(fields) =>
      ("update", [("fields", Json::array(fields.map(Json::string)))])
    UpsertByExternalId(key, fields) =>
      (
        "upsert",
        [
          ("key", Json::string(key)),
          ("fields", Json::array(fields.map(Json::string))),
        ],
      )
    CreateFromResult(sources) => {
      let wire : Array[Json] = sources.map(source => {
        "target": Json::string(source.target),
        "field": Json::string(source.source),
        "nullBehavior": Json::string(source.null_behavior),
      })
      ("createFromResult", [("sources", Json::array(wire))])
    }
    CreatePayload(fields) =>
      ("create", [("fields", Json::array(fields.map(Json::string)))])
  }
  fields.push(("resource", Json::string(resource)))
  fields.push(("kind", Json::string(kind)))
  (kind, Json::object(Map::from_array(fields)))
}
