///|
pub let installed_gcs_effect_profile_version : String = "actql-installed-gcs-effect/0.1"

///|
pub struct GcsInstalledEffectMember {
  kind : ObjectMutationKind
  target : String
  mapping_ref : String
  mapping_cid : String
}

///|
pub struct GcsInstalledEffectOriginal {
  connection : String
  authority : String
  secret_path : String
  resource_origin : String
  site_cid : String
  scope_cid : String
  catalog_cid : String
  members : ArrayView[GcsInstalledEffectMember]
  priv bucket : String
  priv prefix : String
}

///|
fn installed_gcs_mutation_permissions(
  kind : ObjectMutationKind,
) -> Array[String] {
  match kind {
    DeleteObject => ["storage.objects.delete", "storage.objects.get"]
    PatchMetadata => ["storage.objects.get", "storage.objects.update"]
  }
}

///|
/// Prepare the one DELETE binding selected by the checked member. The caller
/// supplies the current Host installation CID and funds the request phase.
/// This admits neither an observation, credential use, nor a dispatch claim.
pub fn GcsInstalledEffectOriginal::delete_binding(
  self : Self,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  installation_cid : String,
  limits : ObjectRequestLimits,
) -> Result[ObjectMutationBinding, ObjectRequestIssue] {
  guard self.members
    .iter()
    .any(mapping => {
      mapping.kind is DeleteObject &&
      mapping.target == target &&
      mapping.mapping_ref == mapping_ref &&
      mapping.mapping_cid == mapping_cid
    }) else {
    return Err(ForeignBinding)
  }
  prepare_object_mutation_binding(
    DeleteObject,
    self.bucket,
    self.prefix,
    self.catalog_cid,
    installation_cid,
    mapping_cid,
    installed_gcs_mutation_permissions(DeleteObject),
    limits,
  )
}

///|
#derive(Eq, Debug)
pub(all) enum GcsInstalledEffectOriginalIssue {
  InvalidProfile
  ForeignSite
  InvalidPublication
  ForeignCatalog
  ForeignScope
  ForeignMapping
  ConstructionLimit
}

///|
fn gcs_effect_text(cursor : @decode.Cursor, key : String) -> String? {
  @decode.lookup_original_field(cursor, key).bind(value => {
    @decode.text(value).to_option()
  })
}

///|
fn gcs_effect_token(text : String, limit : Int32) -> Bool {
  !text.is_empty() &&
  @scalar.admit_utf8_length(text, limit) is Ok(_) &&
  text.iter().all(character => character >= ' ' && character != '\u{007f}')
}

///|
pub fn installed_gcs_site_text_field_valid(
  field : String,
  value : String,
  max_path_bytes : Int32,
) -> Bool {
  match field {
    "credentialAuthorityId"
    | "credentialKeyId"
    | "environment"
    | "namespaceId"
    | "siteKey" => gcs_effect_token(value, 256)
    "credentialPrivateKeyPath" | "journalRoot" =>
      value.has_prefix("/") && gcs_effect_token(value, max_path_bytes)
    "tokenEnvironment" =>
      @credential.installed_credential_environment_name(value)
    _ => false
  }
}

///|
fn gcs_effect_site_issuer(
  wire : Bytes,
  expected_cid : String,
  limits : @environment.Limits,
) -> (String, String)? {
  guard expected_cid == "sha256:" + @sha.hex(wire) &&
    @source.parse_json_bytes_preserving(wire, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(node) &&
    @decode.admit(node, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "version", "credentialAuthorityId", "credentialKeyId", "credentialPrivateKeyPath",
      "environment", "journalRoot", "namespaceId", "siteGeneration", "siteKey", "tokenEnvironment",
    ])
    is Ok(fields) &&
    gcs_effect_text(cursor, "version") == Some("actql-installed-gcs-site/0.1") &&
    @credential.InstalledCredentialSite::admit(fields, path => {
      path.has_prefix("/")
    })
    is Some(site) else {
    return None
  }
  for
    key in [
      "credentialAuthorityId", "credentialKeyId", "environment", "namespaceId", "siteKey",
      "credentialPrivateKeyPath", "journalRoot", "tokenEnvironment",
    ] {
    guard gcs_effect_text(cursor, key) is Some(value) &&
      installed_gcs_site_text_field_valid(key, value, limits.max_bytes) else {
      return None
    }
  }
  guard gcs_effect_text(cursor, "tokenEnvironment") is Some(token) else {
    return None
  }
  Some((site.issuer, token))
}

///|
// Check the scoped listing fact and the object target on the very same checked
// Catalog. An equal scope string in another Catalog cannot supply this link.
fn gcs_effect_catalog_matches(
  catalog : @environment.Catalog,
  policies : @environment.SourceDataPolicies,
  connector : String,
  scope_cid : String,
  max_views : Int32,
) -> Bool {
  let target = "connector://" + connector
  let mut listing = false
  let mut objects = false
  for index in 0..<max_views {
    guard @environment.catalog_view_at(catalog, index) is Some(view) else {
      break
    }
    guard @environment.source_view_policy(policies, view) is Some(selected) else {
      return false
    }
    let source = @environment.data_policy_source(
      @environment.source_view_data_policy(selected),
    )
    let resource = if source == target + "/files#records" {
      "files"
    } else if source == target + "/objects#records" {
      "objects"
    } else {
      continue
    }
    let id = connector + "/" + resource + "/records/facts"
    let body = @environment.member_body(view)
    guard @decode.lookup_original_field(body, "output").bind(output => {
        @decode.lookup_original_field(output, "facts")
      })
      is Some(facts) &&
      gcs_effect_text(facts, "id") == Some(id) else {
      return false
    }
    guard gcs_effect_text(body, "view_id") == Some("records") &&
      gcs_effect_text(body, "resource_kind") == Some("file") &&
      @decode.lookup_original_field(body, "acquisition") is Some(acquisition) &&
      gcs_effect_text(acquisition, "kind") == Some("scan") &&
      gcs_effect_text(acquisition, "authority") == Some("read_metadata") &&
      gcs_effect_text(facts, "version") == Some("gcs/0.1") &&
      gcs_effect_text(facts, "cid") is Some(cid) &&
      @environment.resolve_catalog_contract(
        catalog, id, "gcs/0.1", cid, "carrier_facts",
      )
      is Ok(resolved) else {
      return false
    }
    if resource == "files" {
      guard !listing &&
        @decode.lookup_original_field(
          @environment.contract_body(resolved),
          "file_listing",
        )
        is Some(scope) &&
        gcs_effect_text(scope, "version") == Some("actql-file-list/0.1") &&
        gcs_effect_text(scope, "kind") == Some("file_listing") &&
        gcs_effect_text(scope, "admitted_scope_contract_cid") == Some(scope_cid) else {
        return false
      }
      listing = true
    } else {
      guard !objects else { return false }
      objects = true
    }
  }
  listing && objects
}

///|
/// Decode originals lent by the adopted installation reader. The caller owns
/// the selected file custody and funds this bounded construction before entry.
/// This verifies static identities and issues no current or credential grant.
pub fn read_installed_gcs_effect_original(
  profile : @decode.Cursor,
  current_account : Bytes,
  selected_site : (String, Bytes, String),
  selected_publication : (String, Bytes),
  limits : @environment.Limits,
  max_work : Int32,
) -> Result[GcsInstalledEffectOriginal, GcsInstalledEffectOriginalIssue] {
  read_installed_gcs_effect_original_with_funding(
    profile,
    current_account,
    selected_site,
    selected_publication,
    limits,
    max_work,
    None,
  )
}

///|
/// Reuse the selected-original validator on the enclosing Read's reservation.
/// The callback retains returned parser/catalog/index quantities during this
/// Read and reserves each new constructor's workspace before it is entered.
pub fn read_funded_installed_gcs_effect_original(
  profile : @decode.Cursor,
  current_account : Bytes,
  selected_site : (String, Bytes, String),
  selected_publication : (String, Bytes),
  limits : @environment.Limits,
  max_work : Int32,
  fund : (Int64, Int64) -> Bool,
) -> Result[GcsInstalledEffectOriginal, GcsInstalledEffectOriginalIssue] {
  read_installed_gcs_effect_original_with_funding(
    profile,
    current_account,
    selected_site,
    selected_publication,
    limits,
    max_work,
    Some(fund),
  )
}

///|
pub fn admit_installed_gcs_saved_effect(
  profile : @decode.Cursor,
  account : Bytes,
  site : @installed_effect.InstalledHttpEffectOriginalDocument,
  publication : @installed_effect.InstalledHttpEffectOriginalDocument,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @installed_effect.InstalledHttpEffectSavedOriginal,
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  read_funded_installed_gcs_effect_original(
    profile,
    account,
    (site.path, site.body, site.content_cid),
    (publication.path, publication.body),
    { max_bytes: 65536, max_nodes: 8192, max_depth: 64, max_members: 1024, },
    100000,
    fund,
  )
  .map_err(issue => {
    match issue {
      ConstructionLimit => @installed_effect.ConfigurationCapacity
      _ => @installed_effect.InvalidConfiguration
    }
  })
  .map(original => {
    authority: original.authority,
    matches_target: target => {
      target.kind == "delete" &&
      target.resource == "objects" &&
      target.connection == original.connection &&
      target.authority == original.authority &&
      target.credential_file == Some(original.secret_path) &&
      target.origin == original.resource_origin &&
      target.operation == "gcs:object:delete" &&
      target.request_operation == target.operation &&
      target.request_method == "DELETE" &&
      target.request_body_empty &&
      original.members
      .iter()
      .any(mapping => {
        mapping.kind is DeleteObject &&
        mapping.target == target.target &&
        mapping.mapping_ref == target.mapping_ref &&
        mapping.mapping_cid == target.mapping_cid
      })
    },
  })
}

///|
fn read_installed_gcs_effect_original_with_funding(
  profile : @decode.Cursor,
  current_account : Bytes,
  selected_site : (String, Bytes, String),
  selected_publication : (String, Bytes),
  limits : @environment.Limits,
  max_work : Int32,
  fund : GcsEffectOriginalFunding?,
) -> Result[GcsInstalledEffectOriginal, GcsInstalledEffectOriginalIssue] {
  let (site_path, site, site_cid) = selected_site
  let (publication_path, publication) = selected_publication
  guard limits.max_bytes > 0 &&
    limits.max_bytes <= 65536 &&
    limits.max_nodes > 0 &&
    limits.max_depth > 0 &&
    limits.max_members > 0 &&
    max_work > 0 &&
    site.length() <= limits.max_bytes &&
    site_path.has_prefix("/") &&
    publication_path.has_prefix("/") &&
    site_path != publication_path else {
    return Err(InvalidProfile)
  }
  guard gcs_effect_fund_profile(fund, profile) else {
    return Err(ConstructionLimit)
  }
  guard @decode.closed_object(profile, [
      "version", "connectorId", "accountConfigurationWire", "siteProfilePath", "publicationPath",
      "publicationEvidenceCid", "catalogCid", "project", "bucket", "prefix",
    ])
    is Ok(_) &&
    gcs_effect_text(profile, "version") ==
    Some(installed_gcs_effect_profile_version) &&
    gcs_effect_text(profile, "siteProfilePath") == Some(site_path) &&
    gcs_effect_text(profile, "publicationPath") == Some(publication_path) &&
    gcs_effect_text(profile, "accountConfigurationWire") is Some(account) &&
    @scalar.admit_utf8_length(account, limits.max_bytes) is Ok(account_bytes) &&
    account_bytes == current_account.length() &&
    gcs_effect_text(profile, "connectorId") is Some(connector) &&
    gcs_effect_token(connector, 128) &&
    gcs_effect_text(profile, "project") is Some(project) &&
    gcs_effect_token(project, 128) &&
    gcs_effect_text(profile, "bucket") is Some(bucket) &&
    gcs_effect_token(bucket, 222) &&
    gcs_effect_text(profile, "prefix") is Some(prefix) &&
    @scalar.admit_utf8_length(prefix, 1024) is Ok(_) &&
    gcs_effect_text(profile, "catalogCid") is Some(catalog_cid) &&
    gcs_effect_text(profile, "publicationEvidenceCid") is Some(environment_cid) else {
    return Err(InvalidProfile)
  }
  guard gcs_effect_fund_account(fund, account_bytes) else {
    return Err(ConstructionLimit)
  }
  guard @utf8.encode(account) == current_account else {
    return Err(InvalidProfile)
  }
  guard site.length() > 0 else { return Err(ForeignSite) }
  guard gcs_effect_fund_site(fund, site, limits) else {
    return Err(ConstructionLimit)
  }
  guard gcs_effect_site_issuer(site, site_cid, limits)
    is Some((authority, secret_path)) else {
    return Err(ForeignSite)
  }
  let geometry : ObjectUploadDeclarationLimits = {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  }
  let scope_bytes = "{\"version\":\"actql-gcs-resource-scope/0.1\",\"project\":\"\",\"bucket\":\"\",\"prefix\":\"\"}".length() +
    6 * (project.length() + bucket.length() + prefix.length())
  guard gcs_effect_fund_emission(fund, 5, scope_bytes, 1, 1L, 71L) else {
    return Err(ConstructionLimit)
  }
  guard object_collection_scope_cid(project, bucket, prefix, {
      max_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(scope_cid) else {
    return Err(InvalidPublication)
  }
  match gcs_effect_fund_publication(fund, publication, limits) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @environment.read(publication, environment_cid, limits)
    is Ok(environment) else {
    return Err(InvalidPublication)
  }
  guard @environment.member_count(environment, ConnectorCatalogs) == 1 else {
    return Err(ForeignCatalog)
  }
  let registry_shape = @environment.observe_registry_construction_geometry(
    environment,
  )
  guard gcs_effect_fund_environment_phase(
    fund,
    @environment.registry_retained_construction_extent(registry_shape.members),
    @environment.registry_construction_extent(registry_shape),
  ) else {
    return Err(ConstructionLimit)
  }
  guard @environment.check_contract_registry(environment, limits)
    is Ok(registry) else {
    return Err(ForeignCatalog)
  }
  let catalog_shape = @environment.observe_catalog_construction_geometry(
    registry,
  )
  guard gcs_effect_fund_environment_phase(
    fund,
    @environment.catalog_contents_retained_extent(catalog_shape),
    @environment.catalog_contents_construction_extent(catalog_shape),
  ) else {
    return Err(ConstructionLimit)
  }
  guard @environment.check_catalog_contents(registry, limits) is Ok(catalogs) else {
    return Err(ForeignCatalog)
  }
  let reference_shape = @environment.observe_reference_construction_geometry(
    catalogs,
  )
  guard gcs_effect_fund_environment_phase(
    fund,
    @environment.catalog_reference_retained_extent(reference_shape),
    @environment.catalog_reference_construction_extent(reference_shape),
  ) else {
    return Err(ConstructionLimit)
  }
  guard @environment.check_catalog_references(catalogs, {
      max_work,
      max_references: limits.max_members,
    })
    is Ok(references) else {
    return Err(ForeignCatalog)
  }
  let policy_shape = @environment.observe_data_policy_construction_geometry(
    references,
  )
  guard gcs_effect_fund_environment_phase(
    fund,
    @environment.data_policy_retained_extent(policy_shape),
    @environment.data_policy_construction_extent(policy_shape),
  ) else {
    return Err(ConstructionLimit)
  }
  guard @environment.check_source_data_policies(references, {
      max_work,
      max_policies: limits.max_members,
    })
    is Ok(policies) &&
    @environment.catalog_at(catalogs, 0) is Some(catalog) &&
    @environment.catalog_identity(catalog) ==
    (connector, "gcs/0.1", catalog_cid) else {
    return Err(ForeignCatalog)
  }
  guard gcs_effect_fund_catalog_selection(
    fund,
    reference_shape.members,
    connector.length(),
  ) else {
    return Err(ConstructionLimit)
  }
  guard gcs_effect_catalog_matches(
    catalog,
    policies,
    connector,
    scope_cid,
    limits.max_members,
  ) else {
    return Err(ForeignScope)
  }
  let count = @environment.member_count(environment, MappingContracts)
  guard count > 0 &&
    count <= 2 &&
    @environment.connector_manifest(environment) is Some(manifest) &&
    @decode.lookup_original_field(manifest, "connectors") is Some(declarations) &&
    @decode.array_length(declarations) == Some(1) &&
    @decode.element_at(declarations, 0) is Some(entry) &&
    gcs_effect_text(entry, "connector") == Some("gcs") &&
    gcs_effect_text(entry, "connector_id") == Some(connector) &&
    gcs_effect_text(entry, "connector_version") == Some("gcs/0.1") else {
    return Err(ForeignMapping)
  }
  // The WireEnvironment already checked the original manifest and all member
  // bytes. Compare each complete Mapping to the exact connector-produced
  // body, including its self CID, rather than re-reading shape/field aliases.
  let manifest_bytes = "{\"connector\":\"gcs\",\"connector_id\":\"\",\"connector_version\":\"gcs/0.1\"}".length() +
    6 * connector.length()
  guard gcs_effect_fund_emission(fund, 4, manifest_bytes, 1, 1L, 71L) else {
    return Err(ConstructionLimit)
  }
  guard upload_declaration_json(
      {
        "connector": "gcs",
        "connector_id": Json(connector),
        "connector_version": "gcs/0.1",
      },
      geometry,
    )
    is Ok(manifest_wire) else {
    return Err(ForeignMapping)
  }
  let manifest_cid = collection_cid(manifest_wire)
  // The schema, identity and Mapping seal/final body are four sequential
  // writers. The fixed Mapping has 18 top-level fields, three schema fields
  // and at most three permission alternatives. Two String slots vary with
  // connector ID (target and Mapping ref); the CIDs are each 71 bytes.
  let mapping_bytes = Int32::min(
    limits.max_bytes,
    2048 + 12 * connector.length(),
  )
  guard gcs_effect_fund_emission(
    fund,
    192,
    mapping_bytes,
    8,
    8L,
    4L * 71L +
    4L * connector.length().to_int64() +
    128L +
    project.length().to_int64() +
    bucket.length().to_int64(),
  ) else {
    return Err(ConstructionLimit)
  }
  let target = "connector://" + connector + "/objects"
  let members = Array(capacity=2)
  let mut mapping_work = 0
  for kind in [DeleteObject, PatchMetadata] {
    let mapping_ref = object_mutation_mapping_ref(connector, kind)
    let mut matched = None
    for index in 0..<count {
      let mapping = @environment.member_at(environment, MappingContracts, index).unwrap()
      if gcs_effect_text(@environment.member_body(mapping), "mapping_ref") !=
        Some(mapping_ref) {
        continue
      }
      guard matched is None else { return Err(ForeignMapping) }
      matched = Some(mapping)
    }
    if matched is Some(mapping) {
      let permissions = installed_gcs_mutation_permissions(kind)
      permissions.sort()
      // The same Common shape work for these exact scalar-primary Mappings:
      // one member and each writable name. Both have empty required/Store.
      mapping_work += if kind is PatchMetadata { 3 } else { 1 }
      guard @reference.valid_mapping_ref(mapping_ref) &&
        mapping_work <= max_work &&
        object_mutation_mapping_body(
          kind, permissions, mapping_ref, target, manifest_cid, geometry,
        )
        is Ok(body) &&
        upload_member_cid(body, "mapping_contract_cid") is Some(mapping_cid) &&
        upload_declaration_json(body, geometry) is Ok(wire) &&
        @environment.member_cid(mapping) == collection_cid(wire) else {
        return Err(ForeignMapping)
      }
      members.push({ kind, target, mapping_ref, mapping_cid, })
    }
  }
  guard !members.is_empty() && members.length() == count else {
    return Err(ForeignMapping)
  }
  Ok({
    connection: "gcs:" + project + "/" + bucket,
    authority,
    secret_path,
    resource_origin: "https://storage.googleapis.com",
    site_cid,
    scope_cid,
    catalog_cid,
    members: members[:],
    bucket,
    prefix,
  })
}
