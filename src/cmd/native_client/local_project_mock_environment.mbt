///|
// Canonical DATA assembly only. Every entry is still admitted by the same
// ordinary Environment/Catalog owner; exact duplicate bodies coalesce, while
// conflicting selectors remain present for its original typed refusal.
fn local_project_mock_members(
  values : Array[Json],
) -> Result[Json, LocalProjectMockModelIssue] {
  let members : Array[(String, String, Json)] = []
  for value in values {
    let wire = match local_project_mock_relation_wire(value) {
      Ok(value) => value
      Err(issue) => return Err(Source(issue))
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
  Ok(Json::array(members.map(entry => entry.2)))
}

///|
fn local_project_mock_json(wire : String) -> Json raise ClientStop {
  @json.parse(wire) catch {
    _ => stop("InvalidProjectBindings")
  }
}

///|
// Trusted local Mock Host decision over the complete original static Request.
// No values, or literal null optional listing selectors, contain no user
// payload. Verify their actual origins and SAME installed view before selecting
// its admitted policy. Parameter values, paths, other fields, unknown policies
// and retired/foreign environments remain declined. This is not Source access,
// Model egress approval, or a classification default for authored literals.
fn LocalProjectMockDeclarations::verify_static_request_policy(
  self : Self,
  environment : @checked.CheckEnvironment,
  wire : String,
) -> String? {
  if self.closing || self.retired || !self.sources_started {
    return None
  }
  let same_environment = match self.model_environment {
    Some((_, original)) if physical_equal(original, environment) => true
    _ =>
      match self.source_environment {
        Some((_, original)) => physical_equal(original, environment)
        None => false
      }
  }
  if !same_environment {
    return None
  }
  self.verify_restored_static_request_policy(wire)
}

///|
// The Saved consumer owns its current original Read and obtains this wire
// only from Core's SAME checked static Request subject. Reuse the original
// installed Source/view/origin verifier without constructing a second current
// Environment. No saved policy CID is accepted as Host verification.
fn LocalProjectMockDeclarations::verify_restored_static_request_policy(
  self : Self,
  wire : String,
) -> String? {
  if self.closing || self.retired || !self.sources_started {
    return None
  }
  local_verify_file_source_request_policy(self.sources, wire)
}

///|
fn local_verify_file_source_request_policy(
  sources : Array[LocalProjectMockSourceDeclaration],
  wire : String,
) -> String? {
  if wire.length() > 2147483519 / 3 {
    return None
  }
  let bytes = wire.length() * 3 + 128
  // These are the closed verifier's nine header fields and at most two null
  // selectors/origins. Core's subject preparation already funds the original
  // descriptor parse. Unknown/deeper shapes decline instead of being trusted.
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: bytes,
      max_nodes: 32,
      max_depth: 3,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  let cursor = match
    @decode.admit(source, {
      max_nodes: 32,
      max_depth: 3,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  guard @decode.closed_object(cursor, [
      "input", "origins", "parameters_cid", "program_cid", "request", "request_cid",
      "source_ref", "source_view_contract_cid", "stage",
    ])
    is Ok(fields) &&
    @decode.lookup(fields, "source_ref") is Some(ref_cursor) &&
    @decode.text(ref_cursor) is Ok(source_ref) &&
    @decode.lookup(fields, "source_view_contract_cid") is Some(view_cursor) &&
    @decode.text(view_cursor) is Ok(view_cid) &&
    @decode.lookup(fields, "request") is Some(request) &&
    @decode.lookup(fields, "origins") is Some(origins) &&
    @decode.object_length(request) is Some(count) &&
    @decode.object_length(origins) == Some(count) else {
    return None
  }
  let listing_selectors = if count == 0 {
    false
  } else {
    if count != 2 {
      return None
    }
    guard @decode.closed_object(request, ["paths", "glob"]) is Ok(values) &&
      @decode.closed_object(origins, ["paths", "glob"]) is Ok(provenance) else {
      return None
    }
    for name in ["paths", "glob"] {
      guard @decode.lookup(values, name) is Some(value) &&
        @decode.is_null(value) &&
        @decode.lookup(provenance, name) is Some(origin) &&
        @decode.text(origin) == Ok("literal") else {
        return None
      }
    }
    true
  }
  for source in sources {
    for view in source._retained_declaration.views {
      if view.view_cid == view_cid &&
        view.source_ref == source_ref &&
        view.classification != "unknown" &&
        (
          !listing_selectors ||
          source._retained_files.any(binding => {
            binding.listing.resource == view.resource
          })
        ) {
        return Some(view.data_policy_cid)
      }
    }
  }
  None
}

///|
fn local_project_mock_array(
  value : Json,
  key : String,
) -> Array[Json] raise ClientStop {
  guard value is Object(fields) && fields.get(key) is Some(Array(values)) else {
    stop("InvalidProjectBindings")
  }
  values.copy()
}

///|
fn LocalProjectMockDeclarations::prepare_source_environment(
  self : Self,
  base : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, LocalProjectMockModelIssue] {
  if self.closing || self.retired || !self.sources_started {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.source_environment is Some((original, prepared)) {
    return if physical_equal(original, base) {
      Ok(prepared)
    } else {
      Err(ForeignOriginal)
    }
  }
  let result = local_project_file_check_environment(
    base,
    self.sources,
    self.file_lookup_policy(),
  )
  match result {
    Ok(prepared) => self.source_environment = Some((base, prepared))
    Err(issue) => self.model_failure = Some(issue)
  }
  result
}

///|
fn local_project_file_check_environment(
  base : @checked.CheckEnvironment,
  sources : Array[LocalProjectMockSourceDeclaration],
  lookup_policy : Json?,
) -> Result[@checked.CheckEnvironment, LocalProjectMockModelIssue] {
  try {
    let writer = @encode.writer(4000000, 400000, 64)
    @compiler_environment.emit(@checked.checking_environment_wire(base), writer)
    guard local_project_mock_json(@encode.finish(writer)) is Object(body) else {
      stop("InvalidProjectBindings")
    }
    if lookup_policy is Some(lookup) {
      guard body.get("host_policy_profile") is Some(Object(policy)) else {
        stop("InvalidProjectBindings")
      }
      // Keep an explicitly selected original Host policy unchanged. The
      // Native implementation supplies its missing component, never an Allow
      // or a replacement for the same Request's physical lookup admission.
      if !policy.contains("lookup_execution") {
        policy["lookup_execution"] = lookup
      }
    }
    let original = Json::object(body)
    let catalogs = local_project_mock_array(original, "connector_catalogs")
    let contracts = local_project_mock_array(original, "contract_registry")
    let views = local_project_mock_array(original, "source_views")
    let schemas = local_project_mock_array(original, "schema_snapshots")
    let capabilities = local_project_mock_array(
      original, "connector_capabilities",
    )
    let mappings = local_project_mock_array(original, "mapping_contracts")
    let manifest = match body.get("connector_manifest") {
      Some(Object(fields)) => fields
      None =>
        Map([
          ("version", Json::string("actql-connectors/0.1")),
          ("connectors", Json::array([])),
        ])
      _ => stop("InvalidProjectBindings")
    }
    let entries = local_project_mock_array(Json::object(manifest), "connectors")
    for source in sources {
      let declaration = source._retained_declaration
      catalogs.push(local_project_mock_json(declaration.catalog))
      for wire in declaration.contracts {
        contracts.push(local_project_mock_json(wire))
      }
      for wire in declaration.view_bodies {
        views.push(local_project_mock_json(wire))
      }
      let (source_schemas, source_capabilities) = @row_host.row_declaration_evidence_members(
        declaration,
      )
      for wire in source_schemas {
        schemas.push(local_project_mock_json(wire))
      }
      for wire in source_capabilities {
        let capability = local_project_mock_json(wire)
        guard capability is Object(fields) else {
          stop("InvalidProjectBindings")
        }
        for binding in source._retained_files {
          if fields.get("source_ref") ==
            Some(Json::string(binding.content.source_ref)) {
            guard fields.get("capability_contract_cids")
              is Some(Array(contracts)) else {
              stop("InvalidProjectBindings")
            }
            let profile = binding._retained_read_profile.contract()
            // The original bound implementation, not a profile advertised for
            // unrelated listing/row Sources or inferred from a resource name.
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
        capabilities.push(capability)
      }
      entries.push(local_project_mock_json(declaration.manifest_entry))
      for write in source._retained_writes {
        mappings.push(local_project_mock_json(write.mapping.body))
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
      body[key] = local_project_mock_members(values).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      })
    }
    manifest["connectors"] = local_project_mock_members(entries).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    body["connector_manifest"] = Json::object(manifest)
    ignore(body.remove("evidence_bundle_cid"))
    let preimage = local_project_mock_relation_wire(Json::object(body)).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    let cid = "sha256:" + @sha.hex(@utf8.encode(preimage))
    body["evidence_bundle_cid"] = Json::string(cid)
    let wire = local_project_mock_relation_wire(Json::object(body)).unwrap_or_else(() => {
        stop("InvalidProjectBindings")
      },
    )
    match local_admitted_check_environment(wire, cid) {
      Some(prepared) => Ok(prepared)
      None => Err(Environment)
    }
  } catch {
    _ => Err(Environment)
  }
}

///|
// Project only names/requests onto SAME restored view originals. The existing
// publication owner checks path syntax, complete schema and request contracts.
fn LocalProjectMockDeclarations::source_aliases(
  self : Self,
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Array[Json] raise ClientStop {
  local_project_file_source_aliases(self.sources, visible)
}

///|
fn local_project_file_source_aliases(
  sources : Array[LocalProjectMockSourceDeclaration],
  visible : ((LocalProjectMockSourceDeclaration, String) -> Bool)?,
) -> Array[Json] raise ClientStop {
  let result = []
  for source in sources {
    for
      entry in local_project_mock_array(source._retained_entry, "query_aliases") {
      guard entry is Object(fields) &&
        fields.get("resource") is Some(String(resource)) else {
        stop("InvalidProjectBindings")
      }
      let mut selected = None
      for view in source._retained_declaration.views {
        if view.resource == resource {
          selected = Some(view)
        }
      }
      let view = selected.unwrap_or_else(() => stop("InvalidProjectBindings"))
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
fn LocalProjectMockDeclarations::prepare_source_publication(
  self : Self,
  environment : @checked.CheckEnvironment,
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  LocalProjectMockModelIssue,
] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  guard self.model_environment is Some((_, original)) &&
    physical_equal(original, environment) else {
    return Err(ForeignOriginal)
  }
  if visible is None && self.publication is Some((original, wire, prepared)) {
    return if physical_equal(original, environment) {
      Ok((prepared, wire))
    } else {
      Err(ForeignOriginal)
    }
  }
  let result = local_project_file_publication(
    environment,
    self.source_aliases(visible~),
    self.update_aliases(visible~),
  ) catch {
    _ => Err(Environment)
  }
  match result {
    Ok((prepared, wire)) =>
      if visible is None {
        self.publication = Some((environment, wire, prepared))
      }
    Err(issue) => self.model_failure = Some(issue)
  }
  result
}

///|
fn local_project_file_publication(
  environment : @checked.CheckEnvironment,
  aliases : Array[Json],
  updates : Array[Json],
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  LocalProjectMockModelIssue,
] raise ClientStop {
  let body : Json = {
    "environmentCid": Json::string(
      @checked.checking_environment_cid(environment),
    ),
    "aliases": Json::array(aliases),
    "updateTargets": Json::array(updates),
  }
  let wire = local_project_mock_relation_wire(body).unwrap_or_else(() => {
    stop("InvalidProjectBindings")
  })
  match
    @source_publication.prepare_published_query_environment(environment, wire) {
    Ok(value) => Ok((value, wire))
    Err(issue) => Err(Publication(issue))
  }
}

///|
fn local_command_project_publication(
  environment : @checked.CheckEnvironment,
  checking~ : (@local_host.NativeLocalJournalCapture, String)? = None,
) -> (@source_publication.PreparedPublishedQueryEnvironment, String) raise ClientStop {
  if command_preparation_invocation.val is Some(original) {
    if original.project_file_check is Some(check) &&
      physical_equal(check.environment, environment) &&
      !original.closing &&
      !original.closed {
      return (check.prepared, check.publication)
    }
    let mock = original.project.bind(project => project.mock_declarations)
    if mock is Some(_) || original.declared_file_sources is Some(_) {
      if original.closing || original.closed {
        stop("LocalBusinessOriginalUnavailable")
      }
      let visible = checking.map(pair => {
        let (capture, principal) = pair
        fn(
          source : LocalProjectMockSourceDeclaration,
          resource : String,
        ) -> Bool {
          !original.closing &&
          !original.closed &&
          capture.authorize_in_original_read({
            principal,
            connection: source._retained_connection,
            resource,
            operation: "read",
          })
          is Ok(@authorization.Allow(_))
        }
      })
      let result = match original.declared_file_sources {
        Some((sources, _)) =>
          local_project_file_publication(
            environment,
            local_project_file_source_aliases(sources, visible),
            [],
          )
        None => mock.unwrap().prepare_source_publication(environment, visible~)
      }
      match result {
        Ok(value) => return value
        Err(issue) => {
          original.retain_primary(CommandProjectMock(issue))
          stop("InvalidProjectBindings")
        }
      }
    }
  }
  let wire = "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}"
  let prepared = @source_publication.prepare_published_query_environment(
    environment, wire,
  ).unwrap_or_else(() => stop("InvalidLocalQueryContext"))
  (prepared, wire)
}
