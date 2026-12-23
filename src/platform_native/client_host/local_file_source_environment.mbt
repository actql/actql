///|
// Canonical DATA assembly only. Every entry is still admitted by the same
// ordinary Environment/Catalog owner; exact duplicate bodies coalesce, while
// conflicting selectors remain present for its original typed refusal.
fn local_project_mock_members(
  values : Array[Json],
) -> Json raise LocalFilePreparationStop {
  let members : Array[(String, String, Json)] = []
  for value in values {
    let wire = match local_project_mock_relation_wire(value) {
      Ok(value) => value
      Err(_) => raise FilePreparationStop(Environment)
    }
    if !members.any(entry => entry.1 == wire) {
      members.push(("sha256:" + @sha.hex(@utf8.encode(wire)), wire, value))
    }
  }
  members.sort_by((left, right) => {
    if left.0 < right.0 {
      -1
    } else if left.0 == right.0 {
      0
    } else {
      1
    }
  })
  Json::array(members.map(entry => entry.2))
}

///|
fn native_local_file_environment_json(
  wire : String,
) -> Json raise LocalFilePreparationStop {
  @json.parse(wire) catch {
    _ => raise FilePreparationStop(Environment)
  }
}

///|
fn native_local_file_environment_array(
  value : Json,
  key : String,
) -> Array[Json] raise LocalFilePreparationStop {
  guard value is Object(fields) && fields.get(key) is Some(Array(values)) else {
    raise FilePreparationStop(Environment)
  }
  values.copy()
}

///|
pub fn native_local_file_source_lookup_policy(
  sources : Array[LocalProjectMockFileSource],
) -> Json? {
  if sources.is_empty() {
    return None
  }
  let limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let total = Int64::min(limits.retained_bytes, limits.execution_bytes)
  let mut request = 0L
  for source in sources {
    request = Int64::max(request, source.lookup_request_bytes)
  }
  Some({
    "version": "actql-lookup-execution-policy/0.1",
    "max_network_attempts_per_request": 1,
    "max_request_bytes_per_attempt": Json::number(request.to_double()),
    "max_total_request_bytes": Json::number(total.to_double()),
    "max_total_response_bytes": Json::number(total.to_double()),
    "max_total_decoded_response_bytes": Json::number(total.to_double()),
    "max_total_duration_ms": Json::number(
      local_project_mock_file_duration_ms().to_double(),
    ),
  })
}

///|
pub fn native_local_file_check_environment(
  base : @checked.CheckEnvironment,
  sources : Array[LocalProjectMockSourceDeclaration],
  lookup_policy : Json?,
  before_admit~ : () -> Unit = () => (),
  registered~ : Array[(@rows.RowDeclaration, Array[@rows.RowMapping])] = [],
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  try {
    let writer = @encode.writer(4000000, 400000, 64)
    @environment.emit(@checked.checking_environment_wire(base), writer)
    guard native_local_file_environment_json(@encode.finish(writer))
      is Object(body) else {
      raise FilePreparationStop(Environment)
    }
    if lookup_policy is Some(lookup) {
      guard body.get("host_policy_profile") is Some(Object(policy)) else {
        raise FilePreparationStop(Environment)
      }
      // Keep an explicitly selected original Host policy unchanged. The
      // Native implementation supplies its missing component, never an Allow
      // or a replacement for the same Request's physical lookup admission.
      if !policy.contains("lookup_execution") {
        policy["lookup_execution"] = lookup
      }
    }
    let original = Json::object(body)
    let catalogs = native_local_file_environment_array(
      original, "connector_catalogs",
    )
    let contracts = native_local_file_environment_array(
      original, "contract_registry",
    )
    let views = native_local_file_environment_array(original, "source_views")
    let schemas = native_local_file_environment_array(
      original, "schema_snapshots",
    )
    let capabilities = native_local_file_environment_array(
      original, "connector_capabilities",
    )
    let mappings = native_local_file_environment_array(
      original, "mapping_contracts",
    )
    let manifest = match body.get("connector_manifest") {
      Some(Object(fields)) => fields
      None =>
        Map([
          ("version", Json::string("actql-connectors/0.1")),
          ("connectors", Json::array([])),
        ])
      _ => raise FilePreparationStop(Environment)
    }
    let entries = native_local_file_environment_array(
      Json::object(manifest),
      "connectors",
    )
    let append_declaration = fn(
      declaration : @rows.RowDeclaration,
      prepare_capability : (Json) -> Json raise LocalFilePreparationStop,
    ) raise {
      catalogs.push(native_local_file_environment_json(declaration.catalog))
      for wire in declaration.contracts {
        contracts.push(native_local_file_environment_json(wire))
      }
      for wire in declaration.view_bodies {
        views.push(native_local_file_environment_json(wire))
      }
      let (source_schemas, source_capabilities) = @rows.row_declaration_evidence_members(
        declaration,
      )
      for wire in source_schemas {
        schemas.push(native_local_file_environment_json(wire))
      }
      for wire in source_capabilities {
        capabilities.push(
          prepare_capability(native_local_file_environment_json(wire)),
        )
      }
      entries.push(
        native_local_file_environment_json(declaration.manifest_entry),
      )
    }
    for source in sources {
      append_declaration(source._retained_declaration, fn(
        capability,
      ) -> Json raise LocalFilePreparationStop {
        guard capability is Object(fields) else {
          raise FilePreparationStop(Environment)
        }
        for binding in source._retained_files {
          if fields.get("source_ref") ==
            Some(Json::string(binding.content.source_ref)) {
            guard fields.get("capability_contract_cids")
              is Some(Array(contracts)) else {
              raise FilePreparationStop(Environment)
            }
            let profile = binding._retained_read_profile.contract()
            contracts.push(
              Json::string(@publication.publication_contract_identity(profile)),
            )
            contracts.sort_by((a, b) => {
              match (a, b) {
                (String(a), String(b)) => a.compare(b)
                _ => 0
              }
            })
          }
        }
        capability
      })
      for write in source._retained_writes {
        mappings.push(native_local_file_environment_json(write.mapping.body))
      }
    }
    for (declaration, writes) in registered {
      append_declaration(declaration, value => value)
      for mapping in writes {
        mappings.push(native_local_file_environment_json(mapping.body))
      }
    }
    for
      (key, values) in [
        ("connector_catalogs", catalogs),
        ("contract_registry", contracts),
        ("source_views", views),
        ("schema_snapshots", schemas),
        ("connector_capabilities", capabilities),
        ("mapping_contracts", mappings),
      ] {
      body[key] = local_project_mock_members(values)
    }
    manifest["connectors"] = local_project_mock_members(entries)
    body["connector_manifest"] = Json::object(manifest)
    ignore(body.remove("evidence_bundle_cid"))
    let preimage = local_project_mock_relation_wire(Json::object(body)).unwrap_or_else(() => {
        raise FilePreparationStop(Environment)
      },
    )
    let cid = "sha256:" + @sha.hex(@utf8.encode(preimage))
    body["evidence_bundle_cid"] = Json::string(cid)
    let wire = local_project_mock_relation_wire(Json::object(body)).unwrap_or_else(() => {
        raise FilePreparationStop(Environment)
      },
    )
    before_admit()
    match @host.admit_local_relation_check_environment(wire, cid) {
      Some(prepared) => Ok(prepared)
      None => Err(Environment)
    }
  } catch {
    _ => Err(Environment)
  }
}

///|
pub fn NativeLocalDeclaredFileSources::prepare_check_environment(
  self : Self,
  base : @checked.CheckEnvironment,
  before_admit~ : () -> Unit = () => (),
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  let lookup = self.listings.bind(native_local_file_source_lookup_policy)
  native_local_file_check_environment(
    base,
    self.declarations,
    lookup,
    before_admit~,
  )
}

///|
fn collect_native_local_file_source_aliases(
  sources : Array[LocalProjectMockSourceDeclaration],
  visible : ((LocalProjectMockSourceDeclaration, String) -> Bool)?,
) -> Array[Json] raise LocalFilePreparationStop {
  let result = []
  for source in sources {
    for
      entry in native_local_file_environment_array(
        source._retained_entry,
        "query_aliases",
      ) {
      guard entry is Object(fields) &&
        fields.get("resource") is Some(String(resource)) else {
        raise FilePreparationStop(Environment)
      }
      let mut selected = None
      for view in source._retained_declaration.views {
        if view.resource == resource {
          selected = Some(view)
        }
      }
      let view = selected.unwrap_or_else(() => {
        raise FilePreparationStop(Environment)
      })
      if visible is Some(disclose) && !disclose(source, view.resource) {
        continue
      }
      let projected : Map[String, Json] = Map([
        ("sourceRef", Json::string(view.source_ref)),
        ("sourceViewContractCid", Json::string(view.view_cid)),
        ("schemaContractCid", Json::string(view.carrier_schema_cid)),
      ])
      for key, value in fields {
        match key {
          "resource" => ()
          "name" | "request" => projected[key] = value
          _ => projected["public_input_field:" + key] = value
        }
      }
      result.push(Json::object(projected))
    }
  }
  result
}

///|
pub fn native_local_file_publication(
  environment : @checked.CheckEnvironment,
  aliases : Array[Json],
  updates : Array[Json],
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  native_local_file_publication_wire(environment, aliases, updates).bind(wire => {
    @source_publication.prepare_published_query_environment(environment, wire)
    .map(value => (value, wire))
    .map_err(issue => Publication(issue))
  })
}

///|
fn native_local_file_publication_wire(
  environment : @checked.CheckEnvironment,
  aliases : Array[Json],
  updates : Array[Json],
) -> Result[String, NativeLocalFilePreparationIssue] {
  let body : Json = {
    "environmentCid": Json::string(
      @checked.checking_environment_cid(environment),
    ),
    "aliases": Json::array(aliases),
    "updateTargets": Json::array(updates),
  }
  guard local_project_mock_relation_wire(body) is Ok(wire) else {
    return Err(Environment)
  }
  Ok(wire)
}

///|
fn native_local_https_site_source_publication(
  environment : @checked.CheckEnvironment,
  source : NativeLocalHttpsSiteSourceOriginal,
  journal~ : NativeLocalJournalCapture? = None,
  checking~ : (
    NativeLocalJournalCapture,
    (String, String) -> Bool,
    ((String) -> NativeLocalSiteProfile?)?,
  )? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  let aliases = match checking {
    Some((journal, allowed, Some(describe))) => {
      let output = StringBuilder()
      output.write_char('[')
      let mut separated = false
      for site in source.sites {
        let original = native_local_operator_settings_cursor(
          Some((retained, working) => {
            journal.fund_saved_result_read_metadata(retained, working)
          }),
          site.query_aliases_wire,
          max_input_bytes=65536,
        ) catch {
          _ => return Err(Environment)
        }
        guard @decode.array_length(original) is Some(count) else {
          return Err(Environment)
        }
        let units = site.query_aliases_wire.length().to_int64()
        // The projection copies selected spans out of the admitted UTF-8 wire.
        guard journal.fund_saved_result_read_metadata(2L * units, 3L * units) else {
          return Err(Environment)
        }
        let wire = @utf8.encode(site.query_aliases_wire)
        for index in 0..<count {
          guard @decode.element_at(original, index) is Some(entry) &&
            @decode.lookup_original_field(entry, "sourceRef") is Some(field) &&
            @decode.text(field) is Ok(reference) else {
            return Err(Environment)
          }
          guard describe(reference) is Some(profile) &&
            @rows.row_declaration_view(profile.declaration, reference)
            is Some(view) &&
            allowed(profile.connection, view.resource) else {
            continue
          }
          let span = @decode.cursor_span(entry)
          let item = @utf8.decode(wire[span.start_byte:span.end_byte]) catch {
            _ => return Err(Environment)
          }
          if separated {
            output.write_char(',')
          }
          output.write_string(item)
          separated = true
        }
      }
      output.write_char(']')
      output.to_string()
    }
    Some(_) => "[]"
    None =>
      match source.sites {
        [site] => site.query_aliases_wire
        _ => {
          let units = source.sites.fold(
            (total, site) => total + site.query_aliases_wire.length().to_int64(),
            init=2L,
          )
          if journal is Some(read) &&
            !read.fund_saved_result_read_metadata(2L * units, 6L * units) {
            return Err(Environment)
          }
          let output = StringBuilder()
          output.write_char('[')
          let mut separated = false
          for site in source.sites {
            let wire = site.query_aliases_wire
            if wire != "[]" {
              if separated {
                output.write_char(',')
              }
              output.write_string(wire[1:wire.length() - 1].to_owned())
              separated = true
            }
          }
          output.write_char(']')
          output.to_string()
        }
      }
  }
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":" +
    aliases +
    "}"
  @source_publication.prepare_published_query_environment(environment, wire)
  .map(value => (value, wire))
  .map_err(issue => Publication(issue))
}

///|
pub fn NativeLocalHttpsSiteSourceOriginal::prepare_publication(
  self : Self,
  journal : NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
) -> Result[
  @source_publication.PreparedPublishedQueryEnvironment,
  NativeLocalFilePreparationIssue,
] {
  native_local_https_site_source_publication(
    environment,
    self,
    journal=Some(journal),
  ).map(pair => pair.0)
}

///|
pub fn native_local_file_source_publication(
  environment : @checked.CheckEnvironment,
  sources : Array[LocalProjectMockSourceDeclaration],
  writes : Array[LocalProjectMockWriteInstallation],
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  native_local_file_source_publication_wire(
    environment, sources, writes, visible,
  ).bind(wire => {
    @source_publication.prepare_published_query_environment(environment, wire)
    .map(value => (value, wire))
    .map_err(issue => Publication(issue))
  })
}

///|
fn native_local_file_source_publication_wire(
  environment : @checked.CheckEnvironment,
  sources : Array[LocalProjectMockSourceDeclaration],
  writes : Array[LocalProjectMockWriteInstallation],
  visible : ((LocalProjectMockSourceDeclaration, String) -> Bool)?,
) -> Result[String, NativeLocalFilePreparationIssue] {
  let aliases = collect_native_local_file_source_aliases(sources, visible) catch {
    FilePreparationStop(issue) => return Err(issue)
  }
  native_local_file_publication_wire(
    environment,
    aliases,
    native_local_file_effect_update_aliases(writes, visible),
  )
}

///|
pub fn native_local_file_effect_update_aliases(
  writes : Array[LocalProjectMockWriteInstallation],
  visible : ((LocalProjectMockSourceDeclaration, String) -> Bool)?,
) -> Array[Json] {
  let updates : Array[Json] = []
  for installation in writes {
    if visible is Some(disclose) &&
      !disclose(
        installation._retained_source,
        installation.write.mapping.resource,
      ) {
      continue
    }
    for name in installation.write.aliases {
      updates.push({
        "name": Json::string(name),
        "targetRef": Json::string(installation.target),
        "installationBindingCid": Json::string(installation.binding),
        "installationOwnerCid": Json::string(installation.owner.0),
      })
    }
  }
  updates
}

///|
fn native_local_resident_source_publication(
  environment : @checked.CheckEnvironment,
  originals : Array[NativeLocalResidentSourceQueryAlias],
  visible : ((String) -> Bool)?,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  let aliases : Array[Json] = []
  for original in originals {
    if visible is Some(allowed) && !allowed(original.source_ref) {
      continue
    }
    aliases.push({
      "name": Json::string(original.name),
      "sourceRef": Json::string(original.source_ref),
      "sourceViewContractCid": Json::string(original.view_cid),
      "schemaContractCid": Json::string(original.schema_cid),
    })
  }
  native_local_file_publication(environment, aliases, [])
}

///|
/// Metadata for a Local check or submission. The static caller may disclose
/// only aliases that its original Read authorizes without opening a Source.
pub fn native_local_request_source_publication(
  environment : @checked.CheckEnvironment,
  sources : NativeLocalDeclaredFileSources?,
  resident~ : NativeLocalResidentSourceSettingsOriginal? = None,
  checking~ : (NativeLocalJournalCapture, String, String)? = None,
  https_visibility~ : ((String, String) -> Bool)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  if sources is Some(sources) {
    let visible : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = match
      https_visibility {
      Some(allowed) =>
        Some((source, resource) => {
          allowed(source._retained_connection, resource)
        })
      None =>
        checking.map(pair => {
          let (capture, principal, _) = pair
          (source, resource) => {
            capture.file_source_alias_visible_in_original_read(
              principal, source, resource,
            )
          }
        })
    }
    return native_local_file_source_publication(
      environment,
      sources.declarations,
      sources.effect_writes,
      visible~,
    )
  }
  if resident is Some(original) && !original.settings.query_aliases.is_empty() {
    let visible = checking.map(pair => {
      let (journal, principal, connection) = pair
      match https_visibility {
        Some(authorize) => source_ref => authorize(connection, source_ref)
        None =>
          source_ref => {
            journal.authorize_in_original_read({
              principal,
              connection,
              resource: source_ref,
              operation: "read",
            })
            is Ok(@authorization.Allow(_))
          }
      }
    })
    return native_local_resident_source_publication(
      environment,
      original.settings.query_aliases,
      visible,
    )
  }
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  @source_publication.prepare_published_query_environment(environment, wire)
  .map(value => (value, wire))
  .map_err(issue => Publication(issue))
}

///|
pub fn NativeLocalJournalCapture::file_source_alias_visible_in_original_read(
  self : Self,
  principal : String,
  source : LocalProjectMockSourceDeclaration,
  resource : String,
) -> Bool {
  self.authorize_in_original_read({
    principal,
    connection: source._retained_connection,
    resource,
    operation: "read",
  })
  is Ok(@authorization.Allow(_))
}
