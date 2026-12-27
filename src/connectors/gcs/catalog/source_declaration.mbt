///|
pub(all) struct GcsSourceReadLimits {
  listing_items : Int32
  examined_items : Int32
  pages : Int32
  attempts : Int32
  listing_bytes : Int64
  duration_ms : Int64?
  path_bytes : Int32
  page_bytes : Int32
}

///|
pub(all) struct GcsSourceScope {
  connector : String
  project : String
  bucket : String
  prefix : String
  media_type : String
}

///|
pub struct GcsAdoptedReadCatalog {
  scope : GcsSourceScope
  declaration : @local.RowDeclaration
  catalog_cid : String
  priv scope_cid : String
  priv provider_cid : String
  priv path_bytes : Int32
  priv upload_declaration : String?
}

///|
pub struct GcsAdoptedUploadCollection {
  binding : ObjectCollectionBinding
  connector : String
  catalog : String
  mapping : String
}

///|
let gcs_catalog_json_limits : ObjectCollectionLimits = {
  max_bytes: 4000000,
  max_nodes: 400000,
  max_depth: 64,
}

///|
priv suberror GcsSourceWireFailure

///|
fn gcs_source_wire(value : Json) -> String raise GcsSourceWireFailure {
  guard collection_json(value, gcs_catalog_json_limits) is Ok(wire) else {
    raise GcsSourceWireFailure
  }
  wire
}

///|
fn gcs_source_string(nullable : Bool) -> Json {
  { "type": "string", "nullable": Json(nullable) }
}

///|
fn gcs_source_type(name : String, nullable : Bool) -> Json {
  { "type": Json(name), "nullable": Json(nullable) }
}

///|
fn gcs_source_request(fields : Json) -> Json {
  {
    "type": "object",
    "nullable": false,
    "additional_properties": false,
    "fields": fields,
  }
}

///|
fn gcs_source_view(
  name : String,
  schema : Json,
  request : Json,
  acquisition : Json,
) -> @local.RowRelationViewSpec raise GcsSourceWireFailure {
  let schema_wire = gcs_source_wire(schema)
  {
    resource: name,
    resource_kind: "file",
    schema_wire,
    schema_cid: collection_cid(schema_wire),
    request_schema_wire: Some(gcs_source_wire(request)),
    facts_wire: Some("{}"),
    acquisition_wire: Some(gcs_source_wire(acquisition)),
  }
}

///|
fn gcs_source_views(
  original : GcsSourceScope,
  limits : GcsSourceReadLimits,
  objects : Bool,
) -> Array[@local.RowRelationViewSpec] raise GcsSourceWireFailure {
  let resource : Json = {
    "type": "resource_ref",
    "resource_kind": "file",
    "nullable": false,
  }
  let version = gcs_source_string(false)
  let scan : Json = { "kind": "scan", "authority": "read_metadata" }
  let file_request = gcs_source_request({
    "paths": {
      "type": "array",
      "nullable": true,
      "max_items": Json(limits.listing_items),
      "items": version,
    },
    "glob": gcs_source_string(true),
  })
  let contents = Map([
    ("resource", resource),
    ("version", version),
    (
      "content",
      {
        "type": "content_ref",
        "media_type": Json(original.media_type),
        "nullable": false,
      },
    ),
  ])
  if objects {
    contents["name"] = version
    contents["media_type"] = version
  }
  let views = [
    gcs_source_view(
      "files",
      {
        "resource": resource,
        "version": version,
        "name": version,
        "path": gcs_source_string(true),
        "media_type": gcs_source_string(true),
        "size_bytes": gcs_source_type("number", true),
        "modified_at": gcs_source_type("timestamp", true),
      },
      file_request,
      scan,
    ),
    gcs_source_view(
      "contents",
      Json::object(contents),
      gcs_source_request({ "resource": resource, "version": version }),
      {
        "kind": "fetch",
        "authority": "read_content",
        "correlation": {
          "request_fields": ["resource", "version"],
          "response_fields": ["resource", "version"],
          "identity": ["resource", "version"],
          "cardinality": "one",
        },
      },
    ),
  ]
  if objects {
    let signed = gcs_source_type("int64", false)
    let optional = gcs_source_string(true)
    views.push(
      gcs_source_view(
        "objects",
        {
          "resource": resource,
          "version": version,
          "name": version,
          "size": signed,
          "content_type": optional,
          "generation": signed,
          "metageneration": signed,
          "storage_class": optional,
          "updated": gcs_source_type("timestamp", true),
          "md5": optional,
          "crc32c": optional,
          "metadata": gcs_source_type("json", true),
        },
        gcs_source_request({ "prefix": optional }),
        scan,
      ),
    )
  }
  views
}

///|
fn gcs_source_version_cid() -> String raise GcsSourceWireFailure {
  gcs_source_wire({
    "version": "actql-gcs-exact-version/0.1",
    "representation": "exact_stored_bytes",
    "generation": "opaque_decimal_string",
    "metadata_preconditions": ["generation", "ifGenerationMatch"],
    "media_preconditions": [
      "generation", "ifGenerationMatch", "ifMetagenerationMatch",
    ],
  })
  |> collection_cid
}

///|
fn gcs_source_facts(
  originals : Array[@local.RowRelationViewSpec],
  initial : @local.RowDeclaration,
  limits : GcsSourceReadLimits,
  scope_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> Array[@local.RowRelationViewSpec]? {
  guard initial.views.iter().find_first(view => view.resource == "files")
    is Some(file_view) &&
    initial.views.iter().find_first(view => view.resource == "contents")
    is Some(content_view) else {
    return None
  }
  let files = file_view.carrier_schema_cid
  let contents = content_view.carrier_schema_cid
  let version_cid = gcs_source_version_cid() catch { _ => return None }
  // The same published representation preflights the carrier CIDs and facts
  // before constructing them. Fund the retained and scratch axes together.
  guard source_facts_construction_capacity(
      originals.length(),
      scope_cid,
      version_cid,
      files,
      contents,
      [
        limits.listing_items.to_int64(),
        limits.examined_items.to_int64(),
        limits.pages.to_int64(),
        limits.attempts.to_int64(),
        limits.listing_bytes,
        limits.duration_ms.unwrap_or(0L),
        limits.path_bytes.to_int64(),
        limits.page_bytes.to_int64(),
      ],
    )
    is Some(quote) &&
    fund(
      @execution.execution_capacity_retained_bytes(quote),
      @execution.execution_capacity_execution_bytes(quote),
    ) else {
    return None
  }
  let listing_facts : Map[String, Json] = {
    "version": Json("actql-file-list/0.1"),
    "kind": Json("file_listing"),
    "selectable": Json::array([Json("paths"), Json("glob")]),
    "allow_unfiltered_listing": Json(true),
    "admitted_scope_contract_cid": Json(scope_cid),
    "listing_schema_contract_cid": Json(files),
    "version_capability": {
      "contract_cid": Json(version_cid),
      "required_nonnull": true,
    },
    "max_listing_items": Json(limits.listing_items),
    "max_examined_items": Json(limits.examined_items),
    "max_listing_pages": Json(limits.pages),
    "max_request_attempts": Json(limits.attempts),
    "max_listing_bytes": Json::number(limits.listing_bytes.to_double()),
    "maximum_path_length": Json(limits.path_bytes),
  }
  if limits.duration_ms is Some(duration) {
    listing_facts["max_listing_duration_ms"] = Json::number(
      duration.to_double(),
    )
  }
  let listing = gcs_source_wire({ "file_listing": Json::object(listing_facts) }) catch {
    _ => return None
  }
  let content = gcs_source_wire({
    "file_content": {
      "version": "actql-file-content/0.1",
      "kind": "file_content",
      "admitted_scope_contract_cid": Json(scope_cid),
      "content_schema_contract_cid": Json(contents),
      "version_capability": {
        "contract_cid": Json(version_cid),
        "required_nonnull": true,
      },
      "representation": "exact_stored_bytes",
    },
    "lookup_capacity": {
      "version": "actql-lookup-capacity/0.1",
      "completeness": "complete_per_requested_key",
      "max_rows_per_key": 1,
      "max_pages_per_request": 2,
      "max_response_bytes_per_page": Json(limits.page_bytes),
    },
  }) catch {
    _ => return None
  }
  originals[0] = { ..originals[0], facts_wire: Some(listing), }
  originals[1] = { ..originals[1], facts_wire: Some(content), }
  Some(originals)
}

///|
/// Rebuild the published read views under the caller's original adopted Read.
/// A registered Host still has to match the result against its Catalog.
pub fn restore_gcs_read_catalog(
  scope : GcsSourceScope,
  limits : GcsSourceReadLimits,
  objects : Bool,
  fund : (Int64, Int64) -> Bool,
) -> GcsAdoptedReadCatalog? {
  guard gcs_restore_declared_read_catalog(scope, limits, objects, fund)
    is Some(original) else {
    return None
  }
  if !objects {
    return Some(original)
  }
  guard gcs_source_published_catalog(original.declaration, fund)
    is Some((catalog_cid, wire)) else {
    return None
  }
  Some({ ..original, catalog_cid, upload_declaration: Some(wire), })
}

///|
fn gcs_restore_declared_read_catalog(
  scope : GcsSourceScope,
  limits : GcsSourceReadLimits,
  objects : Bool,
  fund : (Int64, Int64) -> Bool,
) -> GcsAdoptedReadCatalog? {
  let originals = gcs_source_views(scope, limits, objects) catch {
    _ => return None
  }
  let generate = (views, prepare) => {
    @local.prepare_installed_http_relation_declaration(
      scope.connector,
      "gcs",
      "gcs/0.1",
      views,
      prepare,
    ).to_option()
  }
  // The initial declaration and facts only supply inputs to the final
  // declaration. Their live storage overlaps each constructor for this Site.
  let temporary = Ref(0L)
  let fund_temporary = (retained, execution) => {
    guard @execution.checked_preparation_add_product(
        temporary.val,
        Int64::max(retained, execution),
        1L,
      )
      is Some(peak) &&
      @execution.checked_preparation_add_product(temporary.val, retained, 1L)
      is Some(live) &&
      fund(0L, peak) else {
      return false
    }
    temporary.val = live
    true
  }
  let fund_declaration = (retained, execution) => {
    @execution.checked_preparation_add_product(
      temporary.val,
      Int64::max(retained, execution),
      1L,
    )
    is Some(peak) &&
    fund(retained, peak)
  }
  guard object_collection_scope_cid(
      scope.project,
      scope.bucket,
      scope.prefix,
      gcs_catalog_json_limits,
    )
    is Ok(scope_cid) &&
    gcs_object_provider_cid(
      scope.project,
      scope.bucket,
      gcs_catalog_json_limits,
    )
    is Ok(provider_cid) &&
    generate(originals, fund_temporary) is Some(initial) &&
    gcs_source_facts(originals, initial, limits, scope_cid, fund_temporary)
    is Some(views) &&
    generate(views, fund_declaration) is Some(declaration) else {
    return None
  }
  Some({
    scope,
    declaration,
    catalog_cid: declaration.catalog_cid,
    scope_cid,
    provider_cid,
    path_bytes: limits.path_bytes,
    upload_declaration: None,
  })
}

///|
/// The path is the locator of the original File Listing row. The returned
/// reference binds the exact spelling, provider, admitted scope and Catalog.
pub fn GcsAdoptedReadCatalog::file_reference(
  self : Self,
  path : String,
) -> Json? {
  guard !path.is_empty() &&
    !path.contains("\r") &&
    !path.contains("\n") &&
    @scalar.admit_utf8_length(path, self.path_bytes) is Ok(_) &&
    path.has_prefix(self.scope.prefix) &&
    collection_json(
      {
        "version": "actql-gcs-object-identity/0.1",
        "provider_identity_cid": Json(self.provider_cid),
        "object_name": Json(path),
      },
      gcs_catalog_json_limits,
    )
    is Ok(identity) else {
    return None
  }
  Some({
    "$actql_ref": "resource",
    "version": "actql-resource-ref/0.1",
    "provider_namespace": "gcs",
    "resource_kind": "file",
    "provider_identity_cid": Json(self.provider_cid),
    "authority_scope_cid": Json(self.scope_cid),
    "boundary_cid": Json(self.catalog_cid),
    "identity_cid": Json(collection_cid(identity)),
  })
}

///|
pub fn GcsAdoptedReadCatalog::check_file_locator(
  self : Self,
  key : @reader.KeyedFileContentKey,
  path : String,
) -> Bool {
  gcs_file_generation(key.version) &&
  self.file_reference(path) == Some(key.resource)
}

///|
/// Reproduce the existing command-bearing Catalog solely for its adopted
/// identity. The common Host keeps the read declaration and separately
/// verifies the original publication including the command Catalog.
fn gcs_source_published_catalog(
  declaration : @local.RowDeclaration,
  fund : (Int64, Int64) -> Bool,
) -> (String, String)? {
  let limits : ObjectUploadDeclarationLimits = {
    max_bytes: gcs_catalog_json_limits.max_bytes,
    max_nodes: gcs_catalog_json_limits.max_nodes,
    max_depth: gcs_catalog_json_limits.max_depth,
  }
  let wire = Json::object(
    Map([
      ("connector_id", Json(declaration.connector_id)),
      ("connector_registration", Json(declaration.connector_registration)),
      ("connector_version", Json(declaration.connector_version)),
      ("catalog_cid", Json(declaration.catalog_cid)),
      ("catalog", Json(declaration.catalog)),
      ("contracts", Json(declaration.contracts)),
      ("manifest_entry", Json(declaration.manifest_entry)),
      ("manifest_entry_cid", Json(declaration.manifest_entry_cid)),
    ]),
  ).stringify()
  guard object_upload_catalog_construction_capacity(
      wire,
      declaration.connector_id.length(),
      limits,
    )
    is Some(quote) &&
    fund(
      @execution.execution_capacity_retained_bytes(quote),
      @execution.execution_capacity_execution_bytes(quote),
    ) &&
    object_upload_catalog_json(wire, declaration.connector_id, limits)
    is Ok(projected) else {
    return None
  }
  let document = @json.parse(projected) catch { _ => return None }
  match document {
    Object(fields) =>
      match fields.get("catalog_cid") {
        Some(String(cid)) => Some((cid, projected))
        _ => None
      }
    _ => None
  }
}

///|
/// Prepare the exact collection and Mapping from the adopted Catalog. The
/// caller lends the installation CID and authorizes the original checked pair.
pub fn GcsAdoptedReadCatalog::prepare_upload_collection(
  self : Self,
  installation_cid : String,
  fund : (Int64, Int64) -> Bool,
) -> GcsAdoptedUploadCollection? {
  guard mutation_cid(installation_cid) &&
    self.upload_publication(fund) is Some(publication) else {
    return None
  }
  let binding = publication.collection.bind_installation(installation_cid)
  Some({
    binding,
    connector: self.scope.connector,
    catalog: publication.catalog,
    mapping: publication.mapping,
  })
}

///|
/// The Catalog and Mapping are authored before adoption. Only the Host binds
/// their collection to a live installation and issues a ResourceRef.
pub fn GcsAdoptedReadCatalog::upload_publication_data(
  self : Self,
  fund : (Int64, Int64) -> Bool,
) -> (String, String)? {
  self.upload_publication(fund).map(value => (value.declaration, value.mapping))
}

///|
priv struct GcsUploadPublication {
  collection : ObjectCollectionData
  declaration : String
  catalog : String
  mapping : String
}

///|
fn GcsAdoptedReadCatalog::upload_publication(
  self : GcsAdoptedReadCatalog,
  fund : (Int64, Int64) -> Bool,
) -> GcsUploadPublication? {
  guard self.upload_declaration is Some(declared) else { return None }
  let document = @json.parse(declared) catch { _ => return None }
  guard document is Object(fields) &&
    fields.get("catalog") is Some(String(catalog)) else {
    return None
  }
  let { connector, project, bucket, prefix, .. } = self.scope
  let target = "connector://" + connector + "/objects"
  let limits : ObjectUploadDeclarationLimits = {
    max_bytes: gcs_catalog_json_limits.max_bytes,
    max_nodes: gcs_catalog_json_limits.max_nodes,
    max_depth: gcs_catalog_json_limits.max_depth,
  }
  guard object_collection_mapping_construction_capacity(
      declared,
      project.length(),
      bucket.length(),
      prefix.length(),
      target.length(),
      connector.length(),
      limits,
    )
    is Some(quote) &&
    fund(
      @execution.execution_capacity_retained_bytes(quote),
      @execution.execution_capacity_execution_bytes(quote),
    ) &&
    prepare_object_collection_data(
      project,
      bucket,
      prefix,
      target,
      "file_collection",
      self.catalog_cid,
      gcs_catalog_json_limits,
    )
    is Ok(original) &&
    object_upload_mapping_from_catalog(
      original.target_ref,
      original.identity_cid,
      original.resource_wire,
      declared,
      connector,
      limits,
    )
    is Ok(mapping) else {
    return None
  }
  Some({ collection: original, declaration: declared, catalog, mapping, })
}

///|
/// Admission checks the original upload publication without constructing a
/// replacement Catalog. The common projector owns the selected StoreCommand.
fn gcs_adopted_store_command(
  catalog : GcsAdoptedReadCatalog,
  project : @local.InstalledHttpSourceStoreCommandProjector,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @local.AdoptedPublishedStoreCommand,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let scope = catalog.scope
  let target_ref = "connector://" + scope.connector + "/objects"
  let mapping_ref = "mapping:" + scope.connector + ".gcs.objects.upload.v1"
  let limits : ObjectUploadDeclarationLimits = {
    max_bytes: gcs_catalog_json_limits.max_bytes,
    max_nodes: gcs_catalog_json_limits.max_nodes,
    max_depth: gcs_catalog_json_limits.max_depth,
  }
  match
    project(target_ref, mapping_ref, original => {
      guard gcs_adopted_upload_projection_capacity(catalog, target_ref, limits)
        is Some(quote) &&
        fund(
          @execution.execution_capacity_retained_bytes(quote),
          @execution.execution_capacity_execution_bytes(quote),
        ) else {
        return Err(Limit)
      }
      guard upload_command_bundle(scope.connector, limits) is Ok(Object(bundle)) &&
        bundle["command"] is Object(command) &&
        bundle["contracts"] is Array(contracts) &&
        upload_declaration_json(Json::object(command), limits)
        is Ok(command_wire) else {
        return Err(Publication)
      }
      let expected_contracts : Set[String] = Set([])
      for wire in catalog.declaration.contracts {
        expected_contracts.insert(collection_cid(wire))
      }
      for contract in contracts {
        guard upload_declaration_json(contract, limits) is Ok(wire) else {
          return Err(Publication)
        }
        expected_contracts.insert(collection_cid(wire))
      }
      let expected_views : Set[String] = Set([])
      for wire in catalog.declaration.view_bodies {
        expected_views.insert(collection_cid(wire))
      }
      let (connector, revision, catalog_cid) = @environment.catalog_identity(
        original,
      )
      let command_cid = collection_cid(command_wire)
      guard connector == scope.connector &&
        revision == catalog.declaration.connector_version &&
        @environment.catalog_matches_member_cids(
          original,
          views=(expected_views.length(), cid => expected_views.contains(cid)),
          commands=(1, cid => cid == command_cid),
          contracts=(
            expected_contracts.length(),
            cid => expected_contracts.contains(cid),
          ),
        ) &&
        prepare_object_collection_data(
          scope.project,
          scope.bucket,
          scope.prefix,
          target_ref,
          "file_collection",
          catalog_cid,
          gcs_catalog_json_limits,
        )
        is Ok(collection) &&
        object_upload_mapping_projection(
          target_ref,
          collection.identity_cid,
          scope.connector,
          catalog_cid,
          catalog.declaration.manifest_entry_cid,
          command,
          limits,
        )
        is Ok(mapping) else {
        return Err(Publication)
      }
      Ok(@local.AdoptedStoreCommandProjection::{
        command_ref: "command:" + scope.connector + ".gcs.upload.v1",
        mapping_member_cid: collection_cid(mapping),
        resource_kind: "file_collection",
        resource_wire: collection.resource_wire,
      })
    }) {
    Ok(value) => Ok(value)
    Err(Limit) => Err(Limits)
    Err(_) => Err(Profile)
  }
}
