///|
pub let gcs_source_profile_version : String = "actql-installed-gcs-source/0.1"

///|
pub let gcs_source_origin : String = "https://storage.googleapis.com"

///|
let gcs_max_provider_page_items : Int32 = 1000

///|
let gcs_max_object_name_bytes : Int32 = 1024

///|
fn gcs_adopted_source_scope(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[GcsSourceScope, @local.InstalledHttpSourceInstallationIssue] {
  guard profile.fields([
      "connectorId", "project", "bucket", "prefix", "mediaType", "queryAliases",
    ])
    is Ok(fields) else {
    return Err(Profile)
  }
  let text = name => {
    @decode.lookup(fields, name).bind(value => @decode.text(value).to_option())
  }
  guard text("connectorId") is Some(connector) &&
    gcs_effect_token(connector, 128) &&
    text("project") is Some(project) &&
    gcs_effect_token(project, 128) &&
    text("bucket") is Some(bucket) &&
    gcs_effect_token(bucket, 222) &&
    text("prefix") is Some(prefix) &&
    @scalar.admit_utf8_length(prefix, 1024) is Ok(_) &&
    text("mediaType") is Some(media_type) &&
    !media_type.contains(";") &&
    !media_type.contains(" ") &&
    !media_type.contains("\t") &&
    @contract.admit_content_media_type_descriptor(media_type, 1024) is Ok(_) else {
    return Err(Profile)
  }
  Ok({ connector, project, bucket, prefix, media_type, })
}

///|
fn gcs_keyed_http_codec(
  catalog : GcsAdoptedReadCatalog,
  limits : @local.InstalledHttpSourceDimensions,
  list_path : String,
) -> @local.InstalledHttpKeyedContent {
  let response_headers = [
    "content-encoding", "content-range", "x-goog-generation", "x-goog-metageneration",
  ]
  {
    resource: "contents",
    operation: {
      name: "gcs:file:read",
      route: FixedPath(list_path, ChildPath),
      verb: Get,
      metadata: SelectedMetadataResource,
      request_headers: [("accept-encoding", "identity"), ("range", "")],
      response_headers,
    },
    reference_scope: {
      provider_namespace: "gcs",
      resource_kind: "file",
      provider_identity_cid: catalog.provider_cid,
      authority_scope_cid: catalog.scope_cid,
      boundary_cid: catalog.catalog_cid,
    },
    prepare: (key, path) => {
      guard catalog.check_file_locator(key, path) &&
        prepare_gcs_versioned_content_target(
          catalog.scope.bucket,
          catalog.scope.prefix,
          path,
          key.version,
          limits.request_bytes,
        )
        is Some(target) &&
        target.metadata_request(limits.response_bytes) is Some(request) else {
        return Err(IdentityMismatch)
      }
      Ok({
        request,
        accept: receipt => {
          let metadata = match
            target.admit_metadata_response(
              receipt,
              limits.response_bytes.to_int64(),
              gcs_source_object_limits(limits),
            ) {
            Ok(value) => value
            Err(issue) => return Err(gcs_keyed_http_response_issue(issue))
          }
          guard metadata.media_type == catalog.scope.media_type &&
            target.media_request(metadata) is Some(request) else {
            return Err(InvalidResponse)
          }
          Ok({
            request,
            accept: async fn(receipt, charge, current, yield_turn) noraise {
              if metadata.check_media_response(receipt) is Err(issue) {
                return Err(gcs_keyed_http_response_issue(issue))
              }
              verify_gcs_stored_content(
                metadata,
                receipt.response.body,
                charge,
                current,
                yield_turn,
              )
              .map_err(_ => {
                @local.InstalledHttpSourceCodecIssue::InvalidResponse
              })
              .map(digest => {
                name: metadata.object_name,
                media_type: metadata.media_type,
                digest,
              })
            },
          })
        },
      })
    },
  }
}

///|
fn gcs_keyed_http_response_issue(
  issue : GcsStoredResponseIssue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    VersionMismatch | Metadata(VersionMismatch) => IdentityMismatch
    _ => InvalidResponse
  }
}

///|
fn gcs_source_object_limits(
  limits : @local.InstalledHttpSourceDimensions,
) -> ObjectMetadataLimits {
  {
    max_bytes: limits.response_bytes,
    max_nodes: limits.response_nodes,
    max_depth: limits.response_depth,
    max_metadata_entries: limits.response_nodes,
  }
}

///|
fn gcs_source_list_response(
  catalog : GcsAdoptedReadCatalog,
  limits : @local.InstalledHttpSourceDimensions,
  prefix : String,
  is_objects : Bool,
  reply : @local.InstalledHttpSourceAcceptedReply,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  let status = reply.receipt.response
  guard status.headers.all(header => {
    header.0 != "content-encoding" || header.1 == "identity"
  }) else {
    return Err(InvalidResponse)
  }
  let object_limits = gcs_source_object_limits(limits)
  if !is_objects {
    guard metadata_cursor(status.body, object_limits) is Ok(original) &&
      admit_gcs_file_listing_page(
        original,
        catalog.scope.bucket,
        prefix,
        limits.page_size,
        path => catalog.file_reference(path),
      )
      is Ok(projected) else {
      return Err(InvalidResponse)
    }
    return Ok(@local.installed_http_source_consumed(FileListing(projected)))
  }
  let page_size = remaining.min(limits.page_size.to_int64()).to_int()
  guard admit_object_metadata_page(
      status.body,
      catalog.scope.bucket,
      prefix,
      page_size,
      object_limits,
    )
    is Ok(page) else {
    return Err(InvalidResponse)
  }
  let rows = []
  let keys = []
  for index in 0..<object_metadata_page_count(page) {
    guard object_metadata_page_at(page, index) is Some(item) &&
      object_metadata_source_row(item) is Ok(row) &&
      catalog.file_reference(item.name) is Some(reference) else {
      return Err(InvalidResponse)
    }
    row["resource"] = reference
    rows.push(Json::object(row))
    keys.push(item.name)
  }
  let rows_wire = Json::array(rows).stringify()
  guard @scalar.admit_utf8_length(rows_wire, limits.response_bytes) is Ok(_) else {
    return Err(ResponseCapacity)
  }
  Ok({
    observed_rows: rows.length(),
    projection: Rows({
      rows_wire,
      row_count: rows.length(),
      row_keys: Some(keys),
      position: page.next_token
      .map(value => @local.InstalledHttpSourcePosition::Cursor(value))
      .unwrap_or(Done),
    }),
  })
}

///|
fn gcs_source_catalog_scope(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[
  (GcsSourceScope, @local.InstalledHttpSourceDimensions, GcsSourceReadLimits),
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard gcs_adopted_source_scope(profile) is Ok(scope) else {
    return Err(Profile)
  }
  guard profile.dimensions is Some(size) &&
    profile.file_listing_duration_ms() is Ok(duration_ms) else {
    return Err(Limits)
  }
  let page_size = Int32::min(size.page_size, gcs_max_provider_page_items)
  let limits = { ..size, page_size, }
  let catalog_limits : GcsSourceReadLimits = {
    listing_items: limits.rows,
    examined_items: Int32::max(limits.rows, page_size),
    pages: size.pages,
    attempts: limits.requests,
    listing_bytes: limits.total_response_bytes,
    duration_ms,
    path_bytes: gcs_max_object_name_bytes,
    page_bytes: limits.response_bytes,
  }
  Ok((scope, limits, catalog_limits))
}

///|
pub fn prepare_gcs_source_catalog(
  profile : @local.InstalledHttpSourceProfile,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  (GcsAdoptedReadCatalog, @local.InstalledHttpSourceDimensions),
  @local.InstalledHttpSourceInstallationIssue,
] {
  let (scope, limits, catalog_limits) = match
    gcs_source_catalog_scope(profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard restore_gcs_read_catalog(scope, catalog_limits, true, fund)
    is Some(catalog) else {
    return Err(Profile)
  }
  Ok((catalog, limits))
}

///|
pub fn admit_gcs_registered_http_source(
  adoption : @local.InstalledHttpSourceAdoption,
  original : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard adoption.origin == gcs_source_origin &&
    original.site.secret is Environment(_) else {
    return Err(Site)
  }
  let (scope, limits, catalog_limits) = match
    gcs_source_catalog_scope(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard gcs_restore_declared_read_catalog(
      scope,
      catalog_limits,
      true,
      adoption.fund,
    )
    is Some(declared) else {
    return Err(Profile)
  }
  guard adoption.project_store_command is Some(project) else {
    return Err(Profile)
  }
  let collection = match
    gcs_adopted_store_command(declared, project, adoption.fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let catalog = { ..declared, catalog_cid: collection.catalog_cid(), }
  admit_gcs_http_read(adoption, catalog, limits).map(read => {
    ..read,
    collection: Some(collection),
  })
}

///|
fn admit_gcs_http_read(
  adoption : @local.InstalledHttpSourceAdoption,
  catalog : GcsAdoptedReadCatalog,
  limits : @local.InstalledHttpSourceDimensions,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let scope = catalog.scope
  guard @http.encode_async_query_component(scope.bucket, 3 * 222)
    is Some(bucket) else {
    return Err(Profile)
  }
  let list_path = "/storage/v1/b/" + bucket + "/o"
  let projected : @local.InstalledProjectedHttpSource = {
    catalog: AdoptedDeclaration(catalog.declaration),
    authentication: @http.rest_bearer_auth(),
    quota_refusal: None,
    max_page_size: Some(gcs_max_provider_page_items),
    operations: [
      {
        name: "gcs:file:list",
        route: FixedPath(list_path, ExactPath),
        verb: Get,
        metadata: NoMetadataAuthorization,
        request_headers: [("accept-encoding", "identity")],
        response_headers: ["content-encoding"],
      },
    ],
  }
  let admission = match
    @local.admit_installed_projected_http_file_listing(
      adoption,
      projected,
      (selection, read) => {
        guard selection.target_resource()
          is Some("files" | "objects" as resource) else {
          return Err(InvalidResponse)
        }
        let objects = resource == "objects"
        let prefix = if objects {
          guard selection.request_wire() is Some(wire) &&
            object_listing_prefix(
              scope.prefix,
              @utf8.encode(wire),
              gcs_source_object_limits(limits),
            )
            is Ok(prefix) else {
            return Err(InvalidResponse)
          }
          prefix
        } else {
          scope.prefix
        }
        let codec : @local.InstalledHttpSourceCodec[
          @local.InstalledHttpSourceCodecIssue,
        ] = {
          request: (cursor, remaining) => {
            let size = if objects {
              remaining.min(limits.page_size.to_int64()).to_int()
            } else {
              limits.page_size
            }
            guard @http.credential_query_target(
                list_path,
                gcs_listing_query(prefix, size, cursor)[:],
                read.target_bytes(),
              )
              is Some(target) else {
              return Err(InvalidResponse)
            }
            Ok(
              Some({
                operation: "gcs:file:list",
                path: target.text(),
                body: b"",
              }),
            )
          },
          consume: (_, accepted, remaining) => {
            gcs_source_list_response(
              catalog, limits, prefix, objects, accepted, remaining,
            )
          },
          response_capacity: None,
          quota_refusal: None,
          retire: None,
        }
        Ok(codec)
      },
      resource="files",
      version_bytes=gcs_file_generation_bytes,
      media_type_bytes=gcs_file_listing_media_type_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    ..admission,
    published_catalog_cid: catalog.catalog_cid,
    keyed_content: Some(gcs_keyed_http_codec(catalog, limits, list_path)),
  })
}
