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
  let mut request = 0L
  for source in sources {
    request = Int64::max(request, source.lookup_request_bytes)
  }
  Some(local_file_lookup_policy(request, local_project_mock_file_duration_ms()))
}

///|
fn local_file_lookup_policy(request : Int64, duration_ms : Int64) -> Json {
  let limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let total = Int64::min(limits.retained_bytes, limits.execution_bytes)
  {
    "version": "actql-lookup-execution-policy/0.1",
    "max_network_attempts_per_request": 1,
    "max_request_bytes_per_attempt": Json::number(request.to_double()),
    "max_total_request_bytes": Json::number(total.to_double()),
    "max_total_response_bytes": Json::number(total.to_double()),
    "max_total_decoded_response_bytes": Json::number(total.to_double()),
    "max_total_duration_ms": Json::number(duration_ms.to_double()),
  }
}

///|
pub fn native_local_file_check_environment(
  base : @checked.CheckEnvironment,
  sources : Array[LocalProjectMockSourceDeclaration],
  lookup_policy : Json?,
  before_admit~ : () -> Unit = () => (),
  registered~ : Array[(@rows.RowDeclaration, Array[@rows.RowMapping])] = [],
  linked~ : Array[(@rows.RowDeclaration, Array[String])] = [],
  observe_linked_mapping~ : ((Int32, String, String) -> Unit)? = None,
  observe_registered_command~ : ((String, String) -> Bool)? = None,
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
    let commands = native_local_file_environment_array(
      original, "command_contracts",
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
      registered_effect : Bool,
      prepare_capability : (Json) -> Json raise LocalFilePreparationStop,
    ) raise {
      let catalog = native_local_file_environment_json(declaration.catalog)
      catalogs.push(catalog)
      let selected = native_local_file_environment_array(catalog, "commands")
      if registered_effect && observe_registered_command is Some(observe) {
        for command in selected {
          guard command is Object(fields) &&
            fields.get("command_id") is Some(String(reference)) &&
            fields.get("contract_cid") is Some(String(cid)) else {
            raise FilePreparationStop(Environment)
          }
          guard observe(reference, cid) else {
            raise FilePreparationStop(Funding)
          }
        }
      }
      commands.append(selected)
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
      append_declaration(source._retained_declaration, false, fn(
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
      append_declaration(declaration, true, value => value)
      for mapping in writes {
        mappings.push(native_local_file_environment_json(mapping.body))
      }
    }
    for index, (declaration, writes) in linked {
      append_declaration(declaration, true, value => value)
      for wire in writes {
        let mapping = native_local_file_environment_json(wire)
        if observe_linked_mapping is Some(observe) {
          guard mapping is Object(fields) &&
            fields.get("mapping_contract_cid") is Some(String(cid)) &&
            fields.get("target_ref") is Some(String(target)) else {
            raise FilePreparationStop(Environment)
          }
          observe(index, cid, target)
        }
        mappings.push(mapping)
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
        ("command_contracts", commands),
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
    match
      @host.admit_client_check_environment_wire(wire, cid).bind(wire => {
        @checked.checking_environment_with_extended_wire(base, wire)
      }) {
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
  native_local_source_publication_from_members(
    environment,
    aliases,
    Some(updates),
  )
}

///|
fn native_local_source_publication_from_members(
  environment : @checked.CheckEnvironment,
  aliases : Array[Json],
  updates : Array[Json]?,
  original_catalog? : @environment.CatalogContents,
  store_targets~ : Array[Json]? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  native_local_file_publication_wire(
    environment,
    aliases,
    updates,
    store_targets~,
  ).bind(wire => {
    let prepared = match original_catalog {
      Some(catalog) =>
        @source_publication.prepare_published_query_environment_with_original_catalog(
          environment, wire, catalog,
        )
      None =>
        @source_publication.prepare_published_query_environment(
          environment, wire,
        )
    }
    prepared.map(value => (value, wire)).map_err(issue => Publication(issue))
  })
}

///|
fn native_local_file_publication_wire(
  environment : @checked.CheckEnvironment,
  aliases : Array[Json],
  updates : Array[Json]?,
  store_targets~ : Array[Json]? = None,
) -> Result[String, NativeLocalFilePreparationIssue] {
  let fields = {
    "environmentCid": Json::string(
      @checked.checking_environment_cid(environment),
    ),
    "aliases": Json::array(aliases),
  }
  if updates is Some(targets) {
    fields["updateTargets"] = Json::array(targets)
  }
  if store_targets is Some(targets) {
    fields["storeTargets"] = Json::array(targets)
  }
  let body = Json::object(fields)
  guard local_project_mock_relation_wire(body) is Ok(wire) else {
    return Err(Environment)
  }
  Ok(wire)
}

///|
fn collect_native_local_https_source_aliases(
  source : NativeLocalHttpsSiteSourceOriginal,
  aliases : Array[Json],
  journal : NativeLocalJournalCapture?,
  checking : Bool,
  visible : (String, String) -> Bool,
  describe : ((String) -> NativeLocalSiteProfile?)?,
  registered : (NativeLocalRegisteredEffectCheck, NativeLocalPackagedRuntime)?,
  updates : Array[Json],
) -> Result[Unit, NativeLocalFilePreparationIssue] {
  let identities : Map[Int32, (String, String)] = Map([])
  for site in source.sites {
    if !site.query_aliases.is_empty() && journal is Some(read) {
      let units = site.query_aliases.fold(
        (size, entry) => {
          size +
          100L +
          6L *
          (
            entry.name.length().to_int64() +
            entry.source_ref.length().to_int64() +
            entry.view_cid.length().to_int64() +
            entry.schema_cid.length().to_int64()
          )
        },
        init=0L,
      )
      guard read.fund_saved_result_read_metadata(2L * units, 3L * units) else {
        return Err(Environment)
      }
    }
    for entry in site.query_aliases {
      if checking {
        guard describe is Some(describe) &&
          describe(entry.source_ref) is Some(profile) &&
          @rows.row_declaration_view(profile.declaration, entry.source_ref)
          is Some(view) &&
          visible(profile.connection, view.resource) else {
          continue
        }
      }
      aliases.push(entry.publication_member())
      guard registered is Some((effect, runtime)) else { continue }
      for index, original in effect.linked {
        guard entry.linked_target(
            site,
            original.site_file,
            original.declaration,
            original.targets,
          )
          is Some(target) else {
          continue
        }
        guard journal is Some(read) else { return Err(OriginalUnavailable) }
        let (binding, owner) = match identities.get(index) {
          Some(identity) => identity
          None =>
            match original.identity(read, runtime) {
              Err(issue) => return Err(issue)
              Ok(identity) => {
                identities[index] = identity
                identity
              }
            }
        }
        let units = 256L +
          6L * (entry.name.length().to_int64() + target.length().to_int64())
        guard read.fund_saved_result_read_metadata(2L * units, 3L * units) else {
          return Err(Funding)
        }
        updates.push(
          native_local_update_alias(entry.name, target, binding, owner),
        )
      }
    }
  }
  Ok(())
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
    Some(native_local_file_effect_update_aliases(writes, visible)),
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
      updates.push(
        native_local_update_alias(
          name,
          installation.target,
          installation.binding,
          installation.owner.0,
        ),
      )
    }
  }
  updates
}

///|
fn NativeLocalSourceQueryAlias::publication_member(self : Self) -> Json {
  {
    "name": Json::string(self.name),
    "sourceRef": Json::string(self.source_ref),
    "sourceViewContractCid": Json::string(self.view_cid),
    "schemaContractCid": Json::string(self.schema_cid),
  }
}

///|
fn append_native_local_source_aliases(
  aliases : Array[Json],
  entries : Array[NativeLocalSourceQueryAlias],
  visible : (NativeLocalSourceQueryAlias) -> Bool,
) -> Unit {
  for entry in entries {
    if visible(entry) {
      aliases.push(entry.publication_member())
    }
  }
}

///|
/// The Request supplies the adopted originals and one visibility policy.
/// Collect every exposed alias as data before writing the publication.
pub fn native_local_request_source_publication(
  environment : @checked.CheckEnvironment,
  sources : NativeLocalDeclaredFileSources?,
  installed~ : NativeLocalInstalledSources? = None,
  journal~ : NativeLocalJournalCapture? = None,
  checking~ : (NativeLocalJournalCapture, String, String)? = None,
  https_visibility~ : ((String, String) -> Bool)? = None,
  describe_site~ : ((String) -> NativeLocalSiteProfile?)? = None,
  project? : (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  project_file~ : (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )? = None,
  registered~ : (NativeLocalRegisteredEffectCheck, NativeLocalPackagedRuntime)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  NativeLocalFilePreparationIssue,
] {
  if project is Some((_, prepared, wire)) {
    guard @source_publication.prepared_published_query_environment_publication_matches(
      prepared, environment, wire,
    ) else {
      return Err(Environment)
    }
    if project_file is None &&
      sources is None &&
      installed.map(source => source.originals.is_empty()).unwrap_or(true) {
      return Ok((prepared, wire))
    }
  }
  let visible = https_visibility.unwrap_or((connection, resource) => {
    guard checking is Some((capture, principal, _)) else { return true }
    capture.authorize_in_original_read({
      principal,
      connection,
      resource,
      operation: "read",
    })
    is Ok(@authorization.Allow(_))
  })
  let file_visible = if checking is Some(_) || https_visibility is Some(_) {
    Some((source : LocalProjectMockSourceDeclaration, resource) => {
      visible(source._retained_connection, resource)
    })
  } else {
    None
  }
  let aliases = if sources is Some(files) {
    let installed = files.site_rows()
    let published_reader = (
      source : LocalProjectMockSourceDeclaration,
      resource,
    ) => {
      if !visible(source._retained_connection, resource) {
        return false
      }
      // Ordinary rows use the same adopted registration as the Run. The
      // existing keyed content and Effect declarations keep their own
      // publication contracts.
      if source._retained_rows.any(row => row.view.resource == resource) ||
        source._retained_files.any(file => file.listing.resource == resource) {
        source._retained_declaration.views
        .iter()
        .find_first(view => view.resource == resource)
        is Some(view) &&
        installed_site_checked_profile(
          installed,
          view.source_ref,
          view.view_cid,
        )
        is Some(_)
      } else {
        true
      }
    }
    collect_native_local_file_source_aliases(
      files.declarations,
      Some(published_reader),
    ) catch {
      FilePreparationStop(issue) => return Err(issue)
    }
  } else {
    []
  }
  if project is Some((_, _, wire)) {
    aliases.append(
      native_local_file_environment_array(
        native_local_file_environment_json(wire),
        "aliases",
      ),
    ) catch {
      FilePreparationStop(issue) => return Err(issue)
    }
  }
  let store_targets = if project_file
    is Some((file_environment, prepared, wire)) {
    guard @source_publication.prepared_published_query_environment_publication_matches(
      prepared, file_environment, wire,
    ) else {
      return Err(Environment)
    }
    let file = native_local_file_environment_json(wire) catch {
      FilePreparationStop(issue) => return Err(issue)
    }
    aliases.append(native_local_file_environment_array(file, "aliases")) catch {
      FilePreparationStop(issue) => return Err(issue)
    }
    match file {
      Object(fields) =>
        match fields.get("storeTargets") {
          Some(Array(targets)) => Some(targets)
          None => None
          _ => return Err(Environment)
        }
      _ => return Err(Environment)
    }
  } else {
    None
  }
  let mut updates = sources.map(files => {
    native_local_file_effect_update_aliases(files.effect_writes, file_visible)
  })
  let linked_updates = []
  if installed is Some(installed) {
    for source in installed.originals {
      match source {
        DeclaredFile(_) => ()
        Resident(original) => {
          if !original.settings.query_aliases.is_empty() && updates is None {
            updates = Some([])
          }
          append_native_local_source_aliases(
            aliases,
            original.settings.query_aliases,
            entry => {
              checking is None ||
              (
                checking is Some((_, _, connection)) &&
                visible(connection, entry.source_ref)
              )
            },
          )
        }
        HttpsSite(original) =>
          match
            collect_native_local_https_source_aliases(
              original,
              aliases,
              journal,
              checking is Some(_),
              visible,
              describe_site,
              registered,
              linked_updates,
            ) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
      }
    }
  }
  if !linked_updates.is_empty() {
    if updates is Some(existing) {
      existing.append(linked_updates)
    } else {
      updates = Some(linked_updates)
    }
  }
  let selected_catalog = match (journal, installed) {
    (Some(journal), Some(_)) =>
      journal.installed_source_catalog_in_original_read(environment)
    _ => Ok(None)
  }
  selected_catalog
  .map_err(issue => NativeLocalFilePreparationIssue::Authority(issue))
  .bind(original_catalog => {
    native_local_source_publication_from_members(
      environment,
      aliases,
      updates,
      original_catalog?,
      store_targets~,
    )
  })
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
